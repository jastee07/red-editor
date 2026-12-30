"""Exercise disjoint Talk selections in the Linux editor with a local provider."""
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

from benchmark_desktop import display, running, wait_until

FAKE = '''#!/usr/bin/env python3
import json, pathlib, sys
pathlib.Path("../request").write_text(json.dumps([sys.argv, sys.stdin.read()]))
if pathlib.Path(sys.argv[0]).name == "codex":
    print(json.dumps(dict(type="turn.completed")))
else:
    print(json.dumps(dict(type="result", result="Checked")))
'''


def exercise(red, folder, env, codex=None):
    project = folder / "SectionsCheck"
    provider = "codex" if codex else "claude"
    stub = folder / provider
    stub.write_text(FAKE)
    stub.chmod(0o700)
    if codex:
        (folder / "claude").symlink_to(stub)
    env.update(PATH=f"{folder}:{env['PATH']}", HOME=str(folder), RED_PLAYBACK_TRACE="0")
    subprocess.run([red, "new", project], env=env, check=True)
    titles = [dict(do="text", text=t, start=i, duration=1)
              for i, t in enumerate(["Intro", "Middle", "Outro"])]
    subprocess.run([red, "edit", project, json.dumps(titles)], env=env, check=True)
    Path(env["RED_SETTINGS_FILE"]).write_text(json.dumps(dict(provider=provider.title(), model="fixture")))
    state = project / ".red/project.json"
    sections = project / ".red/sections.json"
    before = state.read_bytes()

    def x(*args):
        return subprocess.check_output(["xdotool", *args], env=env, text=True, timeout=6).strip()

    def window():
        try:
            return x("search", "--onlyvisible", "--name", "^SectionsCheck$")
        except subprocess.CalledProcessError:
            return None

    with running([red, project], env=env) as process:
        w = wait_until(window, "sections window", process)
        x("windowfocus", "--sync", w)
        time.sleep(4)

        def click(left, top):
            x("mousemove", "--window", w, str(left), str(top), "click", "1")
            time.sleep(0.85)

        def save(name, count):
            click(105, 440)
            x("type", "--delay", "50", name)
            click(286, 442)
            wait_until(lambda: sections.exists() and len(json.loads(sections.read_text())) == count,
                       f"save {name}", process)

        click(94, 710)  # Suggest
        click(513, 704)  # First title
        click(60, 94)  # Sessions
        save("Opening", 1)
        click(307, 140)  # Dismiss confirmation
        click(854, 704)  # Last title
        save("Ending", 2)
        click(303, 532)  # Include first section, clearing the individual clip selection
        click(304, 554)  # Include the other section
        click(111, 277)  # Review added context
        click(62, 94)  # Back to Talk
        click(110, 790)
        x("type", "--delay", "50", "Variations")
        x("key", "Return")
        wait_until(lambda: (project / ".red/usage.json").exists(), "provider response", process)
        argv, prompt = json.loads((folder / "request").read_text())
        if codex:
            import tomllib
            # Validate the real CLI syntax offline. Only parse flags, never send a prompt.
            assert argv[1] == "exec" and argv[-1] == "-" and "resume" not in argv
            subprocess.run([codex, *argv[1:-1], "--help"], env=env, check=True,
                           stdout=subprocess.DEVNULL, timeout=10)
            config = tomllib.loads("\n".join(argv[i + 1] for i, arg in enumerate(argv) if arg == "-c"))
            assert config["web_search"] == "disabled" and config["sandbox_mode"] == "read-only"
            command, root, scope = config["mcp_servers"]["red"]["args"]
        else:
            servers = json.loads(argv[argv.index("--mcp-config") + 1])["mcpServers"]
            command, root, scope = servers["red"]["args"]
        assert command == "propose" and Path(root) == project and "--resume" not in argv
        assert json.loads(scope)["windows"] == [
            {"track": 3, "from": 0, "to": 30}, {"track": 3, "from": 60, "to": 90}]
        assert "Opening" in prompt and "Ending" in prompt and "Middle" not in prompt
        assert state.read_bytes() == before


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp, display(Path(tmp)) as environment:
        codex = None
        if "--codex" in sys.argv:
            codex = shutil.which("codex")
            if not codex:
                raise SystemExit("--codex needs Codex CLI and Python 3.11 or later")
        exercise(Path(sys.argv[1]).resolve(), Path(tmp), environment, codex)
    print("Passed disjoint section selection, provider scope and timeline isolation.")
