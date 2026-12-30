"""Run the Linux Talk window with a local Claude fixture and no provider credentials."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from benchmark_desktop import display, running, wait_until

FAKE = '''#!/usr/bin/env python3
import json, pathlib, subprocess, sys, time
prompt = sys.stdin.read()
with pathlib.Path("../requests").open("a") as output:
    print(json.dumps([sys.argv, prompt]), file=output)
if prompt.startswith(("Inspect", "Options", "Shorter")):
    assert "--resume" not in sys.argv and "one `edit`" not in prompt
    server = json.loads(sys.argv[sys.argv.index("--mcp-config") + 1])["mcpServers"]["red"]
    cmd = [server["command"], *server["args"]]
    def call(name, error=False, **args):
        req = dict(jsonrpc="2.0", id=1, method="tools/call", params=dict(name=name, arguments=args))
        raw = subprocess.check_output(cmd, input=json.dumps(req) + "\\n", text=True, timeout=15)
        result = json.loads(raw)["result"]
        assert result["isError"] == error, result
        return result["content"][0]["text"]
    assert "Original" in call("look")
    assert "unavailable" in call("edit", True) or cmd[1] == "ask"
    if prompt.startswith("Inspect"):
        assert cmd[1] == "ask" and "cannot" in call("propose_edit", True)
    else:
        assert cmd[1] == "propose"
        scope = json.loads(cmd[-1])
        assert scope["limit"] == 3 and scope["windows"] == [{"track":3,"from":0,"to":90}]
        p = json.loads(pathlib.Path(".red/project.json").read_text())
        clip = p["edit"]["tracks"][2]["clips"][0]["id"]
        titles = ["On the road", "A weekend on the road", "Where next?", "Extra"]
        if prompt.startswith("Shorter"):
            assert "Refine option 1" in prompt and "On the road" in prompt
            assert "A weekend on the road" not in prompt and "Where next?" not in prompt
            titles = ["Road trip"]
        for i, title in enumerate(titles):
            call("propose_edit", i == 3, expected_revision=p["revision"], summary=title,
                 actions=[dict(do="set", clip=clip, text=title)])
    pathlib.Path("../" + cmd[1]).touch()
if prompt.startswith("Wait"):
    time.sleep(60)
elif prompt.startswith("Retry") and "--resume" in sys.argv:
    print(json.dumps(dict(type="result", is_error=True, result="No conversation found")))
else:
    print(json.dumps(dict(type="result", result="Checked", session_id="fake-id",
                         usage=dict(input_tokens=17, output_tokens=5), total_cost_usd=0.04)))
'''


def test_window(red, folder, env):
    project = folder / "AgentCheck"
    mock = folder / "claude"
    mock.write_text(FAKE)
    mock.chmod(0o700)
    env.update(PATH=f"{folder}:{env['PATH']}", HOME=str(folder), RED_PLAYBACK_TRACE="0")
    subprocess.run([red, "new", project], env=env, check=True)
    subprocess.run([red, "edit", project, json.dumps([dict(do="text", text="Original", start=0, duration=3)])],
                   env=env, check=True)
    settings = Path(env["RED_SETTINGS_FILE"])
    settings.write_text(json.dumps(dict(model="fixture", editorial=dict(
        preference="Keep breaks", preset=2, pacing="Mind the rhythm"))))
    (project / ".red/editorial.json").write_text('"Preserve dialogue"')
    log = project / ".red/usage.json"

    def x(*args):
        return subprocess.check_output(["xdotool", *args], text=True, env=env, timeout=5).strip()

    def window():
        try:
            return x("search", "--onlyvisible", "--name", "^AgentCheck$")
        except subprocess.CalledProcessError:
            return None

    with running([red, project], env=env) as process:
        w = wait_until(window, "project window", process)
        x("windowfocus", "--sync", w)
        time.sleep(2)

        def send(word):
            x("mousemove", "--window", w, "120", "790", "click", "1")
            x("type", "--delay", "50", word)
            x("key", "Return")

        def recorded(n):
            wait_until(lambda: log.exists() and len(json.loads(log.read_text())) >= n,
                       f"usage record {n}", process)
            time.sleep(0.5)

        send("Review")
        recorded(1)
        send("Retry")
        recorded(3)
        send("Wait")
        wait_until(lambda: len((folder / "requests").read_text().splitlines()) == 4, "last request", process)
        x("mousemove", "--window", w, "310", "834", "click", "1")
        recorded(4)
        requests = [json.loads(line) for line in (folder / "requests").read_text().splitlines()]
        for argv, prompt in requests:
            assert argv[argv.index("--model") + 1] == "fixture"
            assert all(text in prompt for text in ("Keep breaks", "Mind the rhythm", "Preserve dialogue"))
        assert "--resume" in requests[1][0] and "--resume" not in requests[2][0]
        assert requests[1][1] == requests[2][1]
        rows = json.loads(log.read_text())
        assert [r["status"] for r in rows] == ["ok", "retry", "ok", "cancelled"], rows
        assert rows[0]["input"] == 17 and rows[0]["output"] == 5 and rows[0]["usd"] == 0.04
        assert rows[-1]["usd"] is None and rows[-1]["elapsed_ms"] >= 0
        assert not any(x in log.read_text() for x in ["Review", "Keep breaks", "Checked", "fake-id"])


        def click(left, top):
            x("mousemove", "--window", w, str(left), str(top), "click", "1")
            time.sleep(0.7)

        state = project / ".red/project.json"
        before = state.read_bytes()
        click(35, 710)  # Ask
        send("Inspect")
        recorded(5)
        assert (folder / "ask").exists()
        click(610, 703)  # Select the title, which moves the mode picker up.
        click(96, 631)
        send("Options")
        recorded(6)
        assert (folder / "propose").exists()
        click(250, 93)  # Choices
        click(46, 226)  # Preview first choice
        time.sleep(3)
        assert state.read_bytes() == before
        saved = project / ".red/proposals.json"
        original = json.loads(saved.read_text())
        click(176, 226)  # Refine first choice
        send("Shorter")
        recorded(7)
        revised = json.loads(saved.read_text())
        assert len(revised) == 4 and revised[:3] == original and revised[3]["name"] == "Road trip"
        assert revised[0]["scope"]["batch"] != revised[3]["scope"]["batch"]
        assert state.read_bytes() == before
        click(250, 93)
        click(46, 226)  # The original option can still be previewed and applied.
        click(110, 226)  # Apply
        wait_until(lambda: state.read_bytes() != before, "apply preview", process)
        assert json.loads(state.read_text())["edit"]["tracks"][2]["clips"][0]["text"] == "On the road"
        click(1158, 24)  # Undo
        wait_until(lambda: json.loads(state.read_text())["edit"] == json.loads(before)["edit"],
                   "restore original", process)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp, display(Path(tmp)) as environment:
        test_window(Path(sys.argv[1]).resolve(), Path(tmp), environment)
    print("Passed model, instructions, retry, cancellation, usage, restricted modes, refinement, preview and undo checks.")
