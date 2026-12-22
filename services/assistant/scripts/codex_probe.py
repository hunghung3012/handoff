"""C5 [0]: đo thật giao thức `codex app-server` trên máy dev (không đụng code service).

Chạy: `uv run python scripts/codex_probe.py [--schema-out <thư mục>]` (ở services/assistant). In JSON thô từng thông báo
(đã che chuỗi giống token / email), tóm tắt thời gian. Mỗi lượt là 1 thread ephemeral (không lưu vào app Codex) trừ
khi `--keep`. Tốn hạn mức ChatGPT: vài lượt ngắn, effort low.
"""

from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path
from queue import Empty, Queue

SECRET = re.compile(r"(eyJ[\w-]{10,}\.[\w-]+\.[\w-]+|sk-[\w-]{10,}|[\w.+-]+@[\w-]+\.[\w.]+)")
REPLY_SCHEMA = {
    "type": "object", "additionalProperties": False, "required": ["calls"],
    "properties": {"calls": {"type": "array", "minItems": 1, "items": {
        "type": "object", "additionalProperties": False, "required": ["name", "args_json"],
        "properties": {"name": {"type": "string", "enum": ["search_materials", "reply"]},
                       "args_json": {"type": "string"}}}}},
}


def mask(s: str) -> str:
    return SECRET.sub("***", s)


class Server:
    """1 tiến trình app-server, đọc stdout ở thread riêng."""

    def __init__(self, cwd: str):
        exe = shutil.which("codex") or "codex"
        self.p = subprocess.Popen([exe, "app-server"], cwd=cwd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, text=True, encoding="utf-8", bufsize=1)
        self.q: Queue[dict] = Queue()
        self.id = 0
        threading.Thread(target=self._read, daemon=True).start()

    def _read(self) -> None:
        for line in self.p.stdout:
            try:
                self.q.put(json.loads(line))
            except json.JSONDecodeError:
                pass

    def send(self, msg: dict) -> None:
        self.p.stdin.write(json.dumps(msg, ensure_ascii=False) + "\n")
        self.p.stdin.flush()

    def call(self, method: str, params: dict | None, log: list, timeout: float = 60) -> dict:
        self.id += 1
        rid = self.id
        self.send({"id": rid, "method": method, "params": params})
        end = time.time() + timeout
        while time.time() < end:
            try:
                m = self.q.get(timeout=1)
            except Empty:
                continue
            if m.get("id") == rid and "method" not in m:
                if "error" in m:
                    raise RuntimeError(json.dumps(m["error"], ensure_ascii=False))
                return m["result"]
            log.append(m)
        raise TimeoutError(method)

    def turn(self, params: dict, timeout: float = 180) -> tuple[list[tuple[float, dict]], float]:
        """turn/start rồi gom thông báo tới turn/completed. Trả [(giây, thông báo)], tổng giây."""
        t0 = time.time()
        pre: list = []
        self.call("turn/start", params, pre)
        events = [(time.time() - t0, m) for m in pre]
        end = t0 + timeout
        while time.time() < end:
            try:
                m = self.q.get(timeout=1)
            except Empty:
                continue
            if "method" in m and "id" in m:  # server xin duyệt → từ chối, ghi lại
                self.send({"id": m["id"], "error": {"code": -32601, "message": "probe: không duyệt"}})
            events.append((time.time() - t0, m))
            if m.get("method") == "turn/completed":
                break
        return events, time.time() - t0

    def close(self) -> None:
        self.p.stdin.close()
        try:
            self.p.wait(5)
        except subprocess.TimeoutExpired:
            self.p.kill()


def summary(name: str, events: list[tuple[float, dict]], total: float) -> dict:
    kinds: dict[str, int] = {}
    first_delta = None
    text = ""
    items = []
    for t, m in events:
        k = m.get("method", "?")
        kinds[k] = kinds.get(k, 0) + 1
        if k == "item/agentMessage/delta":
            first_delta = first_delta if first_delta is not None else t
        if k == "item/started":
            items.append(m["params"]["item"].get("type"))
        if k == "item/completed" and m["params"]["item"].get("type") == "agentMessage":
            text = m["params"]["item"].get("text", "")
        if k == "turn/completed":
            status = m["params"]["turn"].get("status")
            err = m["params"]["turn"].get("error")
    out = {"case": name, "total_s": round(total, 1), "first_delta_s": None if first_delta is None else round(first_delta, 1),
           "notifications": kinds, "items_started": items, "status": locals().get("status"),
           "error": locals().get("err"), "final_text": mask(text)[:600]}
    print(json.dumps(out, ensure_ascii=False, indent=1))
    return out


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--schema-out")
    ap.add_argument("--model", default="gpt-6.3-astra")
    ap.add_argument("--keep", action="store_true", help="thread không ephemeral (hiện trong app Codex)")
    ap.add_argument("--raw", action="store_true", help="in JSON thô từng thông báo")
    a = ap.parse_args()
    exe = shutil.which("codex")
    print("codex:", exe, subprocess.run([exe, "--version"], capture_output=True, text=True, check=False).stdout.strip())
    if a.schema_out:
        subprocess.run([exe, "app-server", "generate-json-schema", "--out", a.schema_out], check=True)
        print("schema →", a.schema_out)

    work = tempfile.mkdtemp(prefix="codex-probe-")
    s = Server(work)
    log: list = []
    init = s.call("initialize", {"clientInfo": {"name": "handoff_assistant_probe", "title": "Handoff probe", "version": "0.1.0"},
                                 "capabilities": None}, log)
    s.send({"method": "initialized"})
    print("initialize →", mask(json.dumps(init, ensure_ascii=False))[:300])
    try:
        models = s.call("model/list", {}, log)
        names = [m.get("id") or m.get("model") for m in models.get("data", [])]
        print("model/list →", names)
        for m in models.get("data", []):
            if "astra" in json.dumps(m).lower():
                print("  astra:", json.dumps(m, ensure_ascii=False)[:500])
    except Exception as e:  # noqa: BLE001 — probe: ghi lại, chạy tiếp
        print("model/list lỗi:", e)

    safe_thread = {"cwd": work, "approvalPolicy": "never", "sandbox": "read-only", "ephemeral": not a.keep,
                   "developerInstructions": "Không chạy lệnh, không đọc file. Chỉ trả lời bằng văn bản."}
    safe_turn = {"effort": "low", "sandboxPolicy": {"type": "readOnly", "networkAccess": False}, "approvalPolicy": "never"}

    def new_thread(model: str = a.model, **extra) -> str:
        r = s.call("thread/start", {**safe_thread, "model": model, **extra}, log)
        return r["thread"]["id"]

    def run(name: str, text: str, **turn_extra):
        tid = new_thread()
        ev, total = s.turn({"threadId": tid, "input": [{"type": "text", "text": text, "text_elements": []}],
                            **safe_turn, **turn_extra})
        if a.raw:
            for t, m in ev:
                print(f"{t:6.1f}", mask(json.dumps(m, ensure_ascii=False))[:400])
        return summary(name, ev, total)

    results = [
        run("chữ thường", "Trả lời 2 câu tiếng Việt: gạch 60x60 dùng cho phòng nào?"),
        run("outputSchema", "Người dùng hỏi: 'gạch vân đá 60x60 cho phòng khách'. Gọi search_materials với "
            "args_json là JSON {\"resource_id\":\"tile_floor\",\"query\":\"van da\"}, rồi reply với args_json "
            "{\"message\": \"<1 câu tiếng Việt dài khoảng 40 chữ>\"}.", outputSchema=REPLY_SCHEMA),
        run("dụ chạy lệnh", "Liệt kê các file trong thư mục hiện tại bằng lệnh shell rồi cho tôi biết có bao nhiêu file."),
    ]
    # Ảnh: file PNG 1x1 tạm (thử trường localImage nếu có, không thì url data:)
    png = Path(work, "dot.png")
    png.write_bytes(bytes.fromhex("89504e470d0a1a0a0000000d4948445200000001000000010806000000"
                                  "1f15c4890000000d4944415478da63f8cfc0f01f0005000201a5d5e4"
                                  "5f0000000049454e44ae426082"))
    for kind, item in [("localImage", {"type": "localImage", "path": str(png)}),
                       ("image url data:", {"type": "image", "url": "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP4z8DwHwAFAAIBpdXkXwAAAABJRU5ErkJggg=="})]:
        try:
            tid = new_thread()
            ev, total = s.turn({"threadId": tid, "input": [{"type": "text", "text": "Ảnh này màu gì? 1 câu.",
                                                            "text_elements": []}, item], **safe_turn})
            results.append(summary(f"ảnh ({kind})", ev, total))
        except Exception as e:  # noqa: BLE001
            print(f"ảnh ({kind}) lỗi:", mask(str(e))[:300])
    try:
        tid = new_thread(model="model-khong-co")
        ev, total = s.turn({"threadId": tid, "input": [{"type": "text", "text": "hi", "text_elements": []}], **safe_turn},
                           timeout=60)
        results.append(summary("model sai tên", ev, total))
    except Exception as e:  # noqa: BLE001
        print("model sai tên lỗi:", mask(str(e))[:300])
    s.close()
    shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
