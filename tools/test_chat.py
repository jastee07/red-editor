"""Run `red chat`, which Red Cuts uses, with a local Claude fixture and no provider credentials."""
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

FAKE = '''#!/usr/bin/env python3
import json, pathlib, subprocess, sys
prompt = sys.stdin.read()
with pathlib.Path("../requests").open("a") as output:
    print(json.dumps([sys.argv, prompt]), file=output)
def say(**line):
    print(json.dumps(line), flush=True)
if prompt.startswith("Signed out"):
    print("Please run /login", file=sys.stderr)
    sys.exit(1)
if prompt.startswith("Again") and "--resume" in sys.argv:
    say(type="result", is_error=True, result="No conversation found")
    sys.exit(1)
server = json.loads(sys.argv[sys.argv.index("--mcp-config") + 1])["mcpServers"]["red"]
req = dict(jsonrpc="2.0", id=1, method="tools/call", params=dict(name="versions", arguments={"show": 1}))
raw = subprocess.check_output([server["command"], *server["args"]], input=json.dumps(req) + "\\n", text=True, timeout=15)
assert json.loads(raw)["result"]["isError"] is False, raw
say(type="assistant", message=dict(content=[dict(type="tool_use", name="mcp__red__versions")]))
say(type="result", result="Mixed them.", session_id="fake-session",
    usage=dict(input_tokens=17, output_tokens=5), total_cost_usd=0.04)
'''


def main(red):
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)
        fake = folder / "claude"
        fake.write_text(FAKE)
        fake.chmod(0o700)
        env = dict(os.environ, PATH=f"{folder}:{os.environ['PATH']}", HOME=str(folder),
                   RED_SETTINGS_FILE=str(folder / "settings.json"))
        project = folder / "project"
        subprocess.run([red, "new", project], env=env, check=True)
        subprocess.run([red, "edit", project, json.dumps([dict(do="text", text="Hi", start=0, duration=3)])],
                       env=env, check=True)
        call = dict(jsonrpc="2.0", id=1, method="tools/call",
                    params=dict(name="versions", arguments={"new": "Tighter"}))
        subprocess.run([red, "mcp", project], input=json.dumps(call) + "\n", text=True, env=env, check=True,
                       stdout=subprocess.DEVNULL)

        def chat(**request):
            done = subprocess.run([red, "chat", project], input=json.dumps(request), env=env, text=True,
                                  capture_output=True, timeout=60)
            assert done.returncode == 0, done.stderr
            return [json.loads(line) for line in done.stdout.splitlines()]

        def talk():
            return json.loads((project / ".red/talk.json").read_text())

        def requests():
            return [json.loads(line) for line in (folder / "requests").read_text().splitlines()]

        said = chat(message="Use the start of Original", playhead=45,
                    view=dict(version=1, **{"from": 0, "to": 60}))
        assert [line["kind"] for line in said] == ["doing", "doing", "done"], said
        assert said[1]["text"] == "Checking versions" and said[2]["text"] == "Mixed them."
        argv, prompt = requests()[-1]
        assert "--resume" not in argv
        assert "1.5 seconds" in prompt and 'version 1 "Version 1" on screen' in prompt, prompt
        assert [n["text"] for n in talk()["notes"]] == ["Use the start of Original", "Mixed them."]
        assert talk()["session"] == "fake-session"

        # The next message continues the same conversation, and a lost one is started again.
        assert chat(message="Again")[-1]["kind"] == "done"
        assert "--resume" in requests()[-2][0] and "--resume" not in requests()[-1][0]
        assert [n["who"] for n in talk()["notes"]] == ["you", "editor", "you", "editor"]

        chat(fresh=True)
        assert talk()["notes"] == [] and talk()["chat_name"] == "Chat 2"

        out = chat(message="Signed out")
        assert out[-1]["kind"] == "failed" and "not signed in" in out[-1]["text"], out
        usage = json.loads((project / ".red/usage.json").read_text())
        assert [u["status"] for u in usage] == ["ok", "retry", "ok", "failed"], usage
    print("chat: ok")


if __name__ == "__main__":
    main(sys.argv[1])
