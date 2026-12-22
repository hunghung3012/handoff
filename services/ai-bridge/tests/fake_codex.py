"""C5 [2]: CLI JSONL giả chạy trong tiến trình con, không kết nối mạng."""

import json
import os
import sys
import time
from pathlib import Path


def send(**message):
    print(json.dumps(message, ensure_ascii=False), flush=True)


def run():
    """C5 [2]: trả phản hồi RPC và sự kiện theo kịch bản do test chọn."""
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
                send(id=rid, result={"thread": {"id": f"thread-{turns}"}})
            elif method in ("thread/unsubscribe", "turn/interrupt"):
                send(id=rid, result={})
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
                send(id=rid, result={"turn": {"id": turn}})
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
                if scenario == "rate":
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
                if scenario == "wait":
                    while not Path(trace).with_suffix(".go").exists():
                        time.sleep(0.01)
                text = "Chào bạn"
                if scenario in ("tool", "bad_args", "unknown"):
                    names = params["outputSchema"]["properties"]["calls"]["items"]["properties"]["name"]["enum"]
                    text = json.dumps({"calls": [{
                        "name": "unknown" if scenario == "unknown" else names[0],
                        "args_json": "[]" if scenario == "bad_args" else '{"q":"gạch"}',
                    }]})
                elif scenario == "auto":
                    text = json.dumps({"calls": [], "text": text})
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
