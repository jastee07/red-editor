"""One fresh headless MCP session per tool call, with optional evaluation metrics."""
import json
import subprocess
import time


def caller(red, project, events=None, *, timeout=30, env=None):
    def call(tool, error=False, **args):
        request = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                   "params": {"name": tool, "arguments": args}}
        start = time.monotonic()
        outcome = "failed"
        try:
            raw = subprocess.check_output([red, "mcp", project], text=True, env=env,
                                          input=json.dumps(request) + "\n", timeout=timeout)
            result = json.loads(raw)["result"]
            if result["isError"] != error:
                raise AssertionError((tool, result))
            text = result["content"][0]["text"]
            outcome = "expected_refusal" if error else "ok"
            return text
        finally:
            if events is not None:
                events.append({"tool": tool, "outcome": outcome,
                               "ms": round((time.monotonic() - start) * 1000, 2)})

    return call
