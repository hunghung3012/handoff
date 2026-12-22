"""C5 [2]: CLI JSONL giả chạy trong tiến trình con, không kết nối mạng."""

import json
import os
import sys
import time
from pathlib import Path


def send(**message):
    print(json.dumps(message, ensure_ascii=False), flush=True)


def delta(ids, text, item="answer"):
    """C5 [3]: mô phỏng từng mảnh văn bản trong pipe."""
    send(method="item/agentMessage/delta", params={**ids, "itemId": item, "delta": text})


def generated_image(scenario, ids, item):
    """C5 [4]: mô phỏng CLI lưu PNG theo thread, có hoặc không có savedPath."""
    root = Path(os.environ["CODEX_HOME"]) / "generated_images"
    folder = root / ids["threadId"]
    folder.mkdir(parents=True, exist_ok=True)
    first = folder / "exec-a.png"
    second = folder / "exec-b.png"
    other = root / "other-thread" / "exec-a.png"
    other.parent.mkdir(exist_ok=True)
    other.write_bytes(b"\x89PNG\r\n\x1a\nother")
    if scenario == "image_other":
        item["savedPath"] = str(other)
    elif scenario == "image_hardlink":
        first.hardlink_to(other)
    elif scenario == "image_bad_signature":
        first.write_bytes(b"not a PNG")
        item["savedPath"] = str(first)
    elif scenario != "image_stale":
        first.write_bytes(b"\x89PNG\r\n\x1a\nfirst")
        time.sleep(0.04)
        second.write_bytes(b"\x89PNG\r\n\x1a\nsecond")
        if scenario in ("image_saved", "image_turn_saved"):
            Path("out.png").write_bytes(b"\x89PNG\r\n\x1a\nlocal")
            item["savedPath"] = str(first)
        if scenario == "image_latest":
            send(method="item/completed", params={**ids, "turnId": "other", "item": {
                **item, "savedPath": str(first),
            }})


def image_output(scenario, ids):
    """C5 [4]: mô phỏng cả thư mục thread và out.png trong cwd."""
    item = {"id": "img", "type": "imageGeneration"}
    send(method="item/started", params={**ids, "item": {**item, "status": "in_progress"}})
    item["status"] = "completed"
    output = Path("out.png")
    assert not output.exists()
    if scenario == "image_bad":
        output.write_bytes(b"not a PNG file")
    elif scenario == "image_folder":
        output.mkdir()
    elif scenario == "image":
        output.write_bytes(b"\x89PNG\r\n\x1a\nfake")
    elif scenario not in ("image_missing", "image_delayed"):
        generated_image(scenario, ids, item)
    if scenario != "image_turn_saved":
        send(method="item/completed", params={**ids, "item": item})
    send(method="turn/completed", params={"threadId": ids["threadId"], "turn": {
        "id": ids["turnId"], "status": "completed", "error": None,
        "items": [item] if scenario == "image_turn_saved" else [],
    }})


def assistant_reply(scenario, params):
    """C5 [5]: C5 tra nhóm trước khi trả lời, C6 trả cách ghép cột cho bảng thử."""
    name = "reply"
    enum = (((params.get("outputSchema") or {}).get("properties") or {}).get("calls") or {}).get("items", {})
    if "scope_check" in ((enum.get("properties") or {}).get("name") or {}).get("enum", []):
        # C6 [2b]: lớp 1 phân loại phạm vi của assistant.
        name, args = "scope_check", {"scope": "in", "reason": "hỏi về vật liệu"}
    elif scenario == "importer":
        args = {"scope": "in", "message": "Đã ghép cột", "ready": False, "mappings": [
            {"sheet": "BG", "first_row": 2, "columns": {"name": 0, "unit": 1}},
        ]}
    elif json.loads(params["input"][-1]["text"])["role"] == "tool":
        args = {"scope": "in", "stage": "gather", "message": "Bạn muốn chọn loại gạch nào?"}
    else:
        name, args = "list_material_categories", {}
    return json.dumps({"calls": [{"name": name, "args_json": json.dumps(args, ensure_ascii=False)}]},
                      ensure_ascii=False)


def run():
    """C5 [3]: phát delta trước và sau phản hồi RPC theo kịch bản do test chọn."""
    _, scenario, trace, command = sys.argv
    assert command == "app-server"
    assert not list(Path.cwd().iterdir())
    assert "INTERNAL_KEY" not in os.environ
    turns = 0
    with Path(trace).open("a", encoding="utf-8") as log:
        for line in sys.stdin:
            req = json.loads(line)
            method, rid = req.get("method"), req.get("id")
            print(json.dumps({**req, "pid": os.getpid()}), file=log, flush=True)
            if method == "initialize":
                if scenario == "auth":
                    send(id=rid, error={"code": -1, "message": "Please run codex login private@example.test"})
                else:
                    send(id=rid, result={})
            elif method == "thread/start":
                assert Path(req["params"]["cwd"]).samefile(Path.cwd())
                turns += 1
                if req["params"]["sandbox"] == "workspace-write":
                    assert Path(os.environ["CODEX_HOME"]).resolve().is_relative_to(Path(trace).parent.resolve())
                send(id=rid, result={"thread": {"id": f"thread-{turns}"}})
            elif method in ("thread/unsubscribe", "turn/interrupt"):
                send(id=rid, result={})
                if method == "thread/unsubscribe" and scenario == "image_delayed":
                    time.sleep(0.15)
                    Path("out.png").write_bytes(b"\x89PNG\r\n\x1a\nfake")
            elif method == "turn/start":
                params = req["params"]
                thread, turn = params["threadId"], f"turn-{turns}"
                ids = {"threadId": thread, "turnId": turn}
                send(method="turn/started", params={"threadId": thread, "turn": {"id": turn}})
                if scenario == "bad_request":
                    send(id=rid, error={"code": -32602, "message": "private@example.test"})
                    continue
                if scenario == "early":
                    send(method="item/completed", params={**ids, "item": {"type": "agentMessage", "text": "Sớm"}})
                if scenario == "stream_text":
                    send(method="item/started", params={**ids, "item": {
                        "id": "note", "type": "agentMessage", "phase": "commentary",
                    }})
                    delta(ids, "Ghi chú riêng", "note")
                    delta({**ids, "turnId": "other"}, "Lượt khác")
                    delta(ids, "Chào")
                send(id=rid, result={"turn": {"id": turn}})
                if scenario.startswith("image") and params["sandboxPolicy"]["type"] == "workspaceWrite":
                    image_output(scenario, ids)
                    continue
                if scenario == "image_in_chat":
                    send(method="item/started", params={**ids, "item": {"type": "imageGeneration"}})
                    continue
                if scenario == "stream_disconnect":
                    delta(ids, "Đang trả lời")
                    continue
                if scenario == "timeout":
                    continue
                if scenario == "crash":
                    return
                if scenario == "blocked":
                    send(method="item/started", params={**ids, "item": {"type": "commandExecution"}})
                    continue
                if scenario == "approval":
                    send(id=91, method="item/commandExecution/requestApproval", params=ids)
                    continue
                if scenario == "stream_error":
                    delta(ids, "Đang trả lời")
                if scenario in ("rate", "stream_error"):
                    send(method="error", params={**ids, "willRetry": False, "error": {
                        "message": "private@example.test", "codexErrorInfo": "rateLimitExceeded",
                        "data": {"retryAfterSeconds": 17},
                    }})
                    continue
                if scenario == "quota":
                    send(method="turn/completed", params={"threadId": thread, "turn": {
                        "id": turn, "status": "failed",
                        "error": {"message": "private@example.test", "codexErrorInfo": "usageLimitExceeded"},
                    }})
                    continue
                if scenario in ("wait", "stream_text"):
                    while not Path(trace).with_suffix(".go").exists():
                        time.sleep(0.01)
                text = "Chào bạn"
                if scenario in ("advisor", "importer"):
                    text = assistant_reply(scenario, params)
                    for start in range(0, len(text), 5):
                        delta(ids, text[start:start + 5])
                elif scenario == "stream_text":
                    delta(ids, " b")
                elif scenario == "stream_tools":
                    text = json.dumps({"calls": [
                        {"name": "search", "args_json": json.dumps({"q": 'Gạch "mờ"\n60×60'}, ensure_ascii=False)},
                        {"name": "reply", "args_json": json.dumps({"message": "A\\B 👍"}, ensure_ascii=False)},
                    ]})
                    for char in text:
                        delta(ids, char)
                elif scenario == "stream_changed":
                    delta(ids, "Nội dung cũ")
                elif scenario in ("tool", "bad_args", "unknown"):
                    names = params["outputSchema"]["properties"]["calls"]["items"]["properties"]["name"]["enum"]
                    text = json.dumps({"calls": [{
                        "name": "unknown" if scenario == "unknown" else names[0],
                        "args_json": "[]" if scenario == "bad_args" else '{"q":"gạch"}',
                    }]})
                elif scenario == "auto":
                    text = json.dumps({"calls": [], "text": text})
                    for char in text:
                        delta(ids, char)
                elif scenario == "json":
                    text = '{"ok":true}'
                elif scenario == "json_auto":
                    text = '{"calls":[],"text":{"ok":true}}'
                elif scenario == "invalid_json":
                    text = "[]"
                if scenario != "early":
                    send(method="item/completed", params={**ids, "item": {"type": "agentMessage", "text": text}})
                send(method="thread/tokenUsage/updated", params={**ids, "tokenUsage": {
                    "last": {"inputTokens": 7, "outputTokens": 4, "totalTokens": 11},
                }})
                send(method="turn/completed", params={"threadId": thread, "turn": {
                    "id": turn, "status": "completed", "error": None,
                }})


if __name__ == "__main__":
    run()
