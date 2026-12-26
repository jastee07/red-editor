"""Run against a headless Red binary. Requires ffmpeg and ffprobe."""
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path


def smoke(red, folder):
    project = folder / "project"
    video = folder / "source.mp4"
    subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i",
                    "color=blue:s=320x240:d=2", "-an", str(video)], check=True)
    subprocess.run([red, "new", project], check=True)
    subprocess.run([red, "add", project, video], check=True)

    def call(tool, error=False, **args):
        request = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                   "params": {"name": tool, "arguments": args}}
        raw = subprocess.check_output([red, "mcp", project], text=True,
                                      input=json.dumps(request) + "\n", timeout=15)
        result = json.loads(raw)["result"]
        assert result["isError"] == error, result
        return result["content"][0]["text"]

    before = call("look")
    revision = int(re.search(r"Revision (\d+)", before)[1])
    media = int(re.search(r"media (\d+)", before)[1])
    call("save_transcript", media=media, words=[
        {"text": "Hello", "from": 0, "to": 0.4},
        {"text": "world!", "from": 0.4, "to": 1}])
    assert f"media {media} [0-1]" in call("find_moments", query="hello world")
    title = [{"do": "text", "start": 0, "duration": 1, "text": "Opening"}]
    subprocess.run([red, "edit", project, json.dumps(title)], check=True)
    manual = call("look")
    for name, args in [("edit", {"summary": "Stale", "actions": title}),
                       ("undo", {}), ("captions", {}), ("tighten", {})]:
        assert "look" in call(name, error=True, expected_revision=revision, **args)
    report = json.loads(call("validate_edit"))
    assert report["revision"] > revision
    assert any(f["code"] == "picture_gap" for f in report["findings"])
    assert call("look") == manual
    call("undo", expected_revision=report["revision"])
    empty = json.loads(call("validate_edit"))
    assert empty["findings"][0]["code"] == "empty_timeline"

    call("save_transcript", media=media, words=[
        {"text": "This is my first", "from": 0, "to": 0.4},
        {"text": "This is my first video.", "from": 1, "to": 1.9}])
    plan = json.loads(call("plan_first_cut", media=media))
    assert plan["expected_revision"] == empty["revision"]
    assert len(plan["restarts"]) == 1
    assert set(plan["actions"][0]) == {"do", "media", "from", "to"}
    assert json.loads(call("validate_edit")) == empty
    call("edit", actions=plan["actions"], summary="Keep finished take",
         expected_revision=plan["expected_revision"])
    draft = json.loads(call("validate_edit"))
    assert draft["total"] == 0
    offline = video.rename(folder / "offline.mp4")
    missing = json.loads(call("validate_edit"))
    assert missing["revision"] == draft["revision"] and missing["total"] == 1
    finding = missing["findings"][0]
    assert finding["code"] == "missing_media" and finding["clip"] > 0
    assert finding["from"] == 0 and finding["to"] > 0
    offline.rename(video)
    assert json.loads(call("validate_edit")) == draft
    call("plan_first_cut", media=media, error=True)
    call("save_version", name="First cut", expected_revision=draft["revision"])
    assert "First cut" in call("list_versions")
    call("undo", expected_revision=draft["revision"])
    cleared = json.loads(call("validate_edit"))
    assert cleared["findings"][0]["code"] == "empty_timeline"
    call("restore_version", name="First cut", expected_revision=cleared["revision"])
    restored = json.loads(call("validate_edit"))
    assert restored["total"] == 0
    call("undo", expected_revision=restored["revision"])
    assert json.loads(call("validate_edit"))["findings"][0]["code"] == "empty_timeline"


def bounded(red, folder):
    project = folder / "project"
    video = folder / "talk.mp4"
    subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i",
                    "color=blue:s=160x90:r=30:d=8", "-f", "lavfi", "-i",
                    "anullsrc=r=48000:cl=mono", "-t", "8", "-c:v", "libx264",
                    "-c:a", "aac", str(video)], check=True)
    subprocess.run([red, "new", project], check=True)
    subprocess.run([red, "add", project, video], check=True)

    def call(tool, error=False, **args):
        request = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                   "params": {"name": tool, "arguments": args}}
        raw = subprocess.check_output([red, "mcp", project], text=True,
                                      input=json.dumps(request) + "\n", timeout=15)
        result = json.loads(raw)["result"]
        assert result["isError"] == error, result
        return result["content"][0]["text"]

    listing = json.loads(subprocess.check_output(
        [red, "mcp", project], text=True, timeout=15,
        input=json.dumps({"jsonrpc": "2.0", "id": 1, "method": "tools/list"}) + "\n"))
    names = [t["name"] for t in listing["result"]["tools"]]
    assert "plan_edit" in names and "look" in names

    look = call("look")
    assert look.startswith("Revision ") and "Clips " not in look
    media = int(re.search(r"media (\d+)", look)[1])
    revision = int(re.search(r"Revision (\d+)", look)[1])
    titles = [{"do": "text", "text": f"T{i}", "start": i, "duration": 0.4} for i in range(6)]
    call("edit", summary="Titles", actions=titles, expected_revision=revision)
    whole = call("look")
    assert "T0" in whole and "T5" in whole and "Next: look" not in whole
    window = call("look", **{"from": 2, "to": 4})
    assert "T2" in window and "T3" in window and "T0" not in window and "T5" not in window
    assert "Clips 2, comments 0" in window
    page = call("look", limit=2)
    assert "Showing clips 1-2 of 6" in page and "Next: look with offset 2, limit 2" in page
    rest = call("look", offset=4, limit=2)
    assert "T4" in rest and "T5" in rest and "T0" not in rest

    words = [{"text": f"w{i}", "from": i * 0.25, "to": i * 0.25 + 0.2} for i in range(12)]
    call("save_transcript", media=media, words=words)
    placed = json.loads(call("validate_edit"))["revision"]
    call("edit", summary="Talk", actions=[{"do": "place", "media": media, "from": 0, "to": 3}],
         expected_revision=placed)
    spoken = call("transcript", words=True)
    assert spoken.startswith("Revision ") and "1 " in spoken and "Words " not in spoken
    paged = call("transcript", words=True, offset=4, limit=3)
    assert "5 " in paged and "w4" in paged and "7 " in paged and "w6" in paged
    assert "Words 12. Showing 5-7" in paged
    windowed = call("transcript", words=True, **{"from": 1.0, "to": 1.5})
    assert "w4" in windowed and "w0" not in windowed
    rev = int(re.search(r"Revision (\d+)", call("look"))[1])
    call("cut_words", first=5, last=7, quote="w4 w5 w6", expected_revision=rev)
    left = call("transcript", words=True)
    assert "w4" not in left and "w3" in left and "w7" in left

    before = (project / ".red" / "project.json").read_bytes()
    current = json.loads(call("validate_edit"))["revision"]
    plan = json.loads(call("plan_edit", expected_revision=current, summary="Drop a title",
                           actions=[{"do": "cut", "from": 0, "to": 0.4}]))
    assert plan["revision"] == current and plan["ready_to_apply"] is True
    assert plan["duration_after"] < plan["duration_before"]
    assert plan["delta_seconds"] == plan["duration_after"] - plan["duration_before"]
    assert plan["steps"][0]["kind"] == "cut"
    assert (project / ".red" / "project.json").read_bytes() == before
    assert json.loads(call("validate_edit"))["revision"] == current
    stale = call("plan_edit", error=True, expected_revision=revision, summary="Stale",
                 actions=[{"do": "cut", "from": 0, "to": 0.4}])
    assert "look" in stale
    subprocess.run([red, "protect", project, "0", "0.4"], check=True)
    guarded = json.loads(call("validate_edit"))["revision"]
    blocked = call("plan_edit", error=True, expected_revision=guarded, summary="Protected",
                   actions=[{"do": "cut", "from": 0, "to": 0.4}])
    assert "protected" in blocked
    assert json.loads(call("validate_edit"))["revision"] == guarded


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        smoke(sys.argv[1], Path(tmp))
    with tempfile.TemporaryDirectory() as tmp:
        bounded(sys.argv[1], Path(tmp))
