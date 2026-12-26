"""Check clean and flawed cuts through the headless CLI. Requires ffmpeg and ffprobe."""
import json
import subprocess
import sys
import tempfile
from pathlib import Path


def evaluate(red, folder):
    project = folder / "project"
    video = folder / "talk.mp4"
    subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i", "color=blue:s=160x90:r=30:d=6",
                    "-f", "lavfi", "-i", "anullsrc=r=48000:cl=mono", "-t", "6",
                    "-c:v", "libx264", "-c:a", "aac", str(video)], check=True)
    subprocess.run([red, "new", project], check=True)
    media = int(subprocess.check_output([red, "add", project, video], text=True).split()[0])

    def call(tool, **args):
        request = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                   "params": {"name": tool, "arguments": args}}
        raw = subprocess.check_output([red, "mcp", project], text=True,
                                      input=json.dumps(request) + "\n", timeout=30)
        result = json.loads(raw)["result"]
        assert not result["isError"], result
        return result["content"][0]["text"]

    def check():
        """Findings as (code, from, to, whether a clip is named, whether a second one is)."""
        first = call("validate_edit")
        assert call("validate_edit") == first
        report = json.loads(first)
        assert report["total"] == len(report["findings"])
        return [(f["code"], f["from"], f["to"], f["clip"] > 0, f["other"] > 0) for f in report["findings"]]

    def edit(*actions):
        call("edit", summary="Test", actions=list(actions),
             expected_revision=json.loads(call("validate_edit"))["revision"])

    def undo():
        call("undo", expected_revision=json.loads(call("validate_edit"))["revision"])

    # Four words a second apart, each half a second long.
    call("save_transcript", media=media, words=[
        {"text": word, "from": i + 0.25, "to": i + 0.75} for i, word in enumerate(["Good", "bread", "takes", "time"])])
    edit({"do": "place", "media": media, "from": 0, "to": 5})
    found = check()
    assert found == [], found

    # Half of "bread" and half of "takes" are gone.
    edit({"do": "cut", "from": 1.5, "to": 2.5})
    found = check()
    assert found == [("cut_word", 38, 45, True, False), ("cut_word", 45, 53, True, False)], found
    undo()
    edit({"do": "cut", "from": 1, "to": 2})
    found = check()
    assert found == [], found
    undo()

    # Keyframes use seconds within the graphic. Findings use timeline frames.
    keys = [{"at": 29 / 30}, {"at": 1, "opacity": 0}, {"at": 31 / 30}]
    layer = {"kind": "text", "text": "Ada", "size": 8, "keys": keys}
    edit({"do": "graphic", "start": 1, "duration": 3,
          "design": {"name": "Blink", "layers": [layer]}})
    saved = project / ".red" / "project.json"
    before = saved.read_bytes()
    assert check() == [("graphic_flicker", 60, 61, True, False)]
    assert saved.read_bytes() == before
    undo()
    assert check() == []

    call("captions")
    # A graphic in the middle is out of the captions' way, and a title there is not out of its way.
    look = call("look")
    edit({"do": "graphic", "template": "Big number", "start": 0, "duration": 5})
    found = check()
    assert found == [], found
    # Everything has arrived at 2.1 s and starts to leave 0.3 s before the end.
    edit({"do": "text", "text": "In the way", "start": 3, "duration": 1})
    found = check()
    assert found == [("graphic_over_text", 90, 120, True, True)], found
    undo()
    undo()
    assert call("look").splitlines()[1:-1] == look.splitlines()[1:-1]

    # A second layer of captions.
    edit({"do": "text", "text": "Twice", "start": 1, "duration": 2, "look": "caption", "style": {"y": 20}})
    twice = check()
    assert twice and {f[0] for f in twice} == {"overlapping_captions"} and all(f[4] for f in twice), twice
    undo()

    kept = video.rename(folder / "moved.mp4")
    found = check()
    assert found == [("missing_media", 0, 150, True, False)], found
    kept.rename(video)
    found = check()
    assert found == [], found
    print("Passed cut words, overlapping captions, keyframe flicker, graphics over text and missing files.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        evaluate(sys.argv[1], Path(temp))
