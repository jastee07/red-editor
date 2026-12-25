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


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        smoke(sys.argv[1], Path(tmp))
