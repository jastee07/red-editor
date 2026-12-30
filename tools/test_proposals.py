"""Exercise proposal-only MCP and review against a synthetic Red project."""
import json
import select
import subprocess
import sys
import tempfile
from pathlib import Path

from mcp_fixture import caller


def exercise(red, folder):
    root = folder / "cut"
    state = root / ".red/project.json"

    def cli(verb, *args, error=False, stdin=None):
        result = subprocess.run([red, verb, root, *map(str, args)], input=stdin,
                                text=True, capture_output=True, timeout=90)
        assert (result.returncode != 0) == error, (result.stdout, result.stderr)
        return result.stderr if error else result.stdout

    cli("new")
    video = folder / "blue.mp4"
    subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i",
                    "color=blue:s=320x240:d=3", "-an", video], check=True)
    cli("ingest", video)
    media = json.loads(state.read_text())["edit"]["media"][0]["id"]
    cli("edit", json.dumps([dict(do="place", media=media)] + [
        dict(do="text", start=i, duration=1, text=title)
        for i, title in enumerate(["Opening", "Middle", "Closing"])]))
    original = state.read_bytes()
    project = json.loads(original)
    rev = project["revision"]
    first, middle, last = [c["id"] for c in project["edit"]["tracks"][2]["clips"]]
    scope = dict(version=project["version"], revision=rev,
                 windows=[dict(track=3, **{"from": 0, "to": 30}),
                          dict(track=3, **{"from": 60, "to": 90})])

    def rpc(method, params, limits=scope):
        req = dict(jsonrpc="2.0", id=1, method=method, params=params)
        return json.loads(cli("propose", json.dumps(limits), stdin=json.dumps(req) + "\n"))["result"]

    def call(name, error=False, limits=scope, **args):
        reply = rpc("tools/call", dict(name=name, arguments=args), limits)
        assert reply["isError"] == error, reply
        return reply["content"][0]["text"]

    def rename(clip, text):
        return dict(do="set", clip=clip, text=text)

    assert {t["name"] for t in rpc("tools/list", {})["tools"]} == {"look", "plan_edit", "propose_edit"}
    assert "transcript" in {t["name"] for t in rpc("tools/list", {}, dict(scope, transcript=True))["tools"]}
    request = dict(jsonrpc="2.0", id=1, method="tools/list", params={})
    ask = json.loads(cli("ask", stdin=json.dumps(request) + "\n"))["result"]
    assert {t["name"] for t in ask["tools"]} == {"look", "transcript", "see", "filmstrip", "validate_edit"}
    assert "Opening" in call("look")
    for name in ["edit", "undo", "transcript", "see", "save_transcript", "export"]:
        assert "unavailable" in call(name, error=True)
    a = rename(first, "A")
    for actions in [[a, rename(middle, "Outside")], [dict(do="cut", **{"from": 0, "to": 1})],
                    [dict(do="set_track", track=3, hidden=True)], [rename(first, "Opening")]]:
        call("propose_edit", error=True, expected_revision=rev, summary="Bad", actions=actions)
    partial = dict(scope, windows=[{"track": 3, "from": 1, "to": 30}])
    call("propose_edit", error=True, limits=partial, expected_revision=rev, summary="Partial", actions=[a])
    plan = json.loads(call("plan_edit", expected_revision=rev, summary="Two", actions=[a, rename(last, "Z")]))
    assert len(plan["changed_clips"]) == 2 and not json.loads(cli("proposals"))
    # Stop a live server after one complete proposal and half another request.
    # The saved ID and remaining allowance must survive a new server process.
    batch = dict(scope, batch=42, limit=3)
    with subprocess.Popen([red, "propose", root, json.dumps(batch)], stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as server:
        try:
            request = dict(jsonrpc="2.0", id=1, method="tools/call", params=dict(
                name="propose_edit", arguments=dict(expected_revision=rev, summary="A", actions=[a])))
            server.stdin.write(json.dumps(request) + "\n")
            server.stdin.flush()
            assert select.select([server.stdout], [], [], 20)[0], "No response to first proposal"
            first_reply = json.loads(server.stdout.readline())["result"]
            assert not first_reply["isError"]
            saved = json.loads(first_reply["content"][0]["text"])
            assert saved["id"] == 1 and saved["plan"]["duration_after"] == 3
            server.stdin.write(json.dumps(request)[:30])
            server.stdin.flush()
        finally:
            server.terminate()
            server.wait(timeout=5)
    assert [item["name"] for item in json.loads(cli("proposals"))] == ["A"]
    assert state.read_bytes() == original
    for i, name in enumerate(["B", "C"], 2):
        saved = json.loads(call("propose_edit", limits=batch, expected_revision=rev, summary=name,
                                actions=[rename(first, name)]))
        assert saved["id"] == i and saved["plan"]["duration_after"] == 3
    call("propose_edit", limits=batch, error=True, expected_revision=rev, summary="D", actions=[rename(first, "D")])
    call("propose_edit", error=True, expected_revision=rev, summary="Duplicate", actions=[a])
    assert len(json.loads(cli("proposals"))) == 3
    assert json.loads(cli("proposals", 2))["summary"] == "B"
    cli("mix", "proposal", 2)
    # Decode a frame in the opening and another from the unchanged middle.
    openings, middles = set(), set()
    for i in range(1, 4):
        out = folder / f"preview-{i}.mp4"
        cli("proposals", i, out)
        for position, seen in [(0.5, openings), (1.5, middles)]:
            frame = subprocess.check_output([
                "ffmpeg", "-v", "error", "-ss", str(position), "-i", out, "-frames:v", "1",
                "-vf", "scale=160:90", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"
            ])
            assert len(frame) == 160 * 90 * 3
            seen.add(frame)
    assert len(openings) == 3
    reference = next(iter(middles))
    # H.264 rate control can vary a little with the preceding title.
    for frame in middles:
        assert sum(abs(a - b) for a, b in zip(frame, reference)) / len(frame) < 1.0
    assert "unused" in cli("proposals", 2, out, error=True)
    assert state.read_bytes() == original
    cli("proposals", 2, "apply")
    applied = json.loads(state.read_text())
    assert applied["revision"] == rev + 1
    assert [c["text"] for c in applied["edit"]["tracks"][2]["clips"]] == ["B", "Middle", "Closing"]
    assert "revision" in cli("proposals", 1, "apply", error=True)
    assert "revision" in cli("propose", json.dumps(scope), error=True)
    caller(red, root)("undo", expected_revision=rev + 1)
    assert json.loads(state.read_text())["edit"] == project["edit"]
    print("Passed scope checks, three alternatives, preview, stale rejection and one-step undo.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        exercise(sys.argv[1], Path(tmp))
