"""Run the Linux Talk window with a local Claude fixture and no provider credentials."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from benchmark_desktop import display, running, wait_until

FAKE = '''#!/usr/bin/env python3
import json, pathlib, sys, time
prompt = sys.stdin.read()
with pathlib.Path("../requests").open("a") as output:
    print(json.dumps([sys.argv, prompt]), file=output)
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


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp, display(Path(tmp)) as environment:
        test_window(Path(sys.argv[1]).resolve(), Path(tmp), environment)
    print("Passed model, instructions, retry, cancellation and usage checks.")
