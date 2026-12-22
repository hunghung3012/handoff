"""C5 [3]: app-server JSONL giả, chỉ chạy với transcript tổng hợp của test."""

import json
import sys
from pathlib import Path


def send(**msg):
    print(json.dumps(msg, ensure_ascii=False), flush=True)


def run():
    """C5 [3]: dựng cả trường hợp sự kiện đến trước kết quả turn/start."""
    _, scenario, trace, command = sys.argv
    assert command == "app-server"
    threads = turns = 0
    with Path(trace).open("a", encoding="utf-8") as log:
        for line in sys.stdin:
            req = json.loads(line)
            print(line.strip(), file=log, flush=True)
            method, rid = req.get("method"), req.get("id")
            if method == "initialize":
                assert not list(Path.cwd().iterdir())
                send(method="mcpServer/startupStatus/updated", params={})
                if scenario == "auth":
                    send(id=rid, error={"code": -1, "message": "Please run codex login (private@example.test)"})
                    continue
                send(id=rid, result={})
            elif method == "thread/start":
                assert Path(req["params"]["cwd"]).samefile(Path.cwd())
                threads += 1
                send(id=rid, result={"thread": {"id": f"thread{threads}"}})
            elif method == "turn/interrupt":
                send(id=rid, result={})
            elif method == "turn/start":
                turns += 1
                thread, turn = req["params"]["threadId"], f"turn{turns}"
                ids = {"threadId": thread, "turnId": turn}
                send(method="turn/started", params={"threadId": thread, "turn": {"id": turn}})
                if scenario == "crash" and turns == 2:
                    return
                if scenario == "stream":
                    send(method="item/agentMessage/delta", params={**ids, "itemId": "a", "delta": '{"cal'})
                send(id=rid, result={"turn": {"id": turn}})
                if scenario == "timeout":
                    continue
                if scenario == "rate_limit":
                    send(method="error", params={**ids, "willRetry": False, "error": {
                        "message": "Too many requests for private@example.test",
                    }})
                    continue
                if scenario == "retry":
                    send(method="error", params={**ids, "willRetry": True, "error": {
                        "message": "Retrying", "codexErrorInfo": "serverOverloaded",
                    }})
                if scenario == "approval":
                    send(id=91, method="item/commandExecution/requestApproval", params=ids)
                    continue
                if scenario.startswith("block:"):
                    send(method="item/started", params={**ids, "item": {"type": scenario.split(":")[1]}})
                    continue
                if scenario.startswith("error:"):
                    error = {"message": "private@example.test", "codexErrorInfo": scenario.split(":")[1]}
                    send(method="turn/completed", params={"threadId": thread, "turn": {
                        "id": turn, "status": "failed", "error": error,
                    }})
                    continue
                if scenario == "interrupted":
                    send(method="turn/completed", params={"threadId": thread, "turn": {
                        "id": turn, "status": "interrupted",
                    }})
                    continue
                args = json.dumps({"message": 'Chọn "gạch" nhé!', "items": []}, ensure_ascii=False)
                calls = [{"name": "reply", "args_json": args}]
                if scenario == "bad_args":
                    calls[0]["args_json"] = "{"
                elif scenario == "array_args":
                    calls[0]["args_json"] = "[]"
                elif scenario == "unknown":
                    calls[0]["name"] = "no_such_tool"
                elif scenario == "stream" or (scenario == "reuse" and turns == 1):
                    calls.insert(0, {"name": "search", "args_json": '{"q":"gạch"}'})
                    if scenario == "reuse":
                        calls.pop()
                response = {"text": "Chào"} if scenario == "text" else {"calls": calls}
                text = json.dumps(response, ensure_ascii=False)
                if scenario == "stream":
                    for char in text[5:]:
                        send(method="item/agentMessage/delta", params={**ids, "itemId": "a", "delta": char})
                send(method="item/completed", params={**ids, "item": {
                    "type": "agentMessage", "id": "a", "text": text,
                }})
                send(method="turn/completed", params={"threadId": thread, "turn": {
                    "id": turn, "status": "completed", "error": None,
                }})


if __name__ == "__main__":
    run()
