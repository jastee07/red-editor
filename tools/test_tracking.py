"""Track a growing target, stop at loss and cuts, and check actual rendered ring centers."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile


def evaluate(red, folder):
    project = folder / "project"
    source = folder / "take.mkv"

    def cli(verb, *args, request=None):
        return subprocess.check_output([red, verb, project, *args], input=request,
                                       text=True, timeout=90).strip()

    def call(name, error=False, **args):
        request = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                   "params": {"name": name, "arguments": args}}
        reply = json.loads(cli("mcp", request=json.dumps(request) + "\n"))["result"]
        assert reply["isError"] == error, reply
        return reply["content"][0]["text"]

    def ffmpeg(*args, raw=None):
        return subprocess.check_output(["ffmpeg", "-loglevel", "error", *args],
                                       input=raw, timeout=90)

    def center(i):
        return 60 + 3*i, 96 + i

    video = bytearray()
    for i in range(42):
        frame = bytearray([24 if i < 35 else 140]) * (240 * 240)
        if i < 18 or i >= 24:
            x, y = center(i)
            r = 7 + min(i // 5, 3)
            for dy in range(-r, r+1):
                for dx in range(-r, r+1):
                    if dx*dx + dy*dy <= r*r:
                        frame[(y+dy)*240+x+dx] = 235 if dx < 0 or dy < 0 else 110
        video.extend(frame)
    ffmpeg("-f", "rawvideo", "-pix_fmt", "gray", "-s", "240x240", "-r", "30", "-i", "-",
           "-c:v", "ffv1", source, raw=video)
    cli("new", "square")
    media = int(cli("ingest", source).split()[0])
    cli("edit", json.dumps([{"do": "place", "media": media}]))
    file = project / ".red/project.json"
    before = file.read_bytes()
    note = {"id": 1, "who": "you", "at": 0, "strokes": [{"points": [
        {"x": 2000, "y": 3500}, {"x": 3000, "y": 4500}]}]}
    (project / ".red/talk.json").write_text(json.dumps({"notes": [note], "next_id": 2}))
    report = json.loads(call("track_point", note=1))
    assert report["stop"] == "lost" and report["next_frame"] == 18, report
    action = report["action"]
    keys = action["design"]["layers"][0]["keys"]
    assert len(keys) == 18 and keys[-1]["scale"] > 110
    for i, k in enumerate(keys):
        x, y = center(i)
        assert 0 < k["confidence"] <= 100
        assert abs(k.get("x", 0)*2.4 + 120 - x) <= 2 and abs(k.get("y", 0)*2.4 + 120 - y) <= 2, (i, k)
    again = json.loads(call("track_point", **{"from": 0.8, "x": 55, "y": 50}))
    assert again["stop"] == "cut" and again["next_frame"] == 35, again
    call("track_point", error=True, **{"from": 0, "x": 80, "y": 80})
    call("track_point", error=True, note=1, seconds=6)
    assert file.read_bytes() == before
    call("edit", summary="Circle the target", actions=[action], expected_revision=report["revision"])
    saved = json.loads(file.read_bytes())["edit"]
    graphic = next(c for t in saved["tracks"] for c in t["clips"] if c.get("graphic"))
    assert graphic["graphic"]["layers"][0]["keys"][-1]["confidence"] == keys[-1]["confidence"]
    keys[8].update(x=1, confidence=-1)
    call("edit", summary="Correct a point", actions=[
        {"do": "set", "clip": graphic["id"], "design": action["design"]}])
    changed = json.loads(file.read_bytes())["edit"]
    adjusted = next(c for t in changed["tracks"] for c in t["clips"] if c.get("graphic"))
    key = adjusted["graphic"]["layers"][0]["keys"][8]
    assert key["x"] == 1 and key["confidence"] == -1
    call("undo")
    assert json.loads(file.read_bytes())["edit"]["tracks"] == saved["tracks"]
    movie = folder / "ring.mp4"
    cli("export", movie)

    def pixels(path):
        return ffmpeg("-i", path, "-vf", "scale=240:240:flags=area,format=rgb24", "-f", "rawvideo", "-")

    def ring(pix, i):
        hits = [j // 3 for j in range(0, len(pix), 3)
                if pix[j] > 145 and pix[j+1] > 100 and pix[j] - pix[j+2] > 80]
        if i >= 18:
            assert not hits, i
            return
        assert len(hits) > 60, (i, len(hits))
        x, y = center(i)
        assert abs(sum(p % 240 for p in hits)/len(hits) - x) < 2.5, i
        assert abs(sum(p // 240 for p in hits)/len(hits) - y) < 2.5, i

    frames = pixels(movie)
    size = 240 * 240 * 3
    for i in range(20):
        ring(frames[i*size:(i+1)*size], i)
    for i in (0, 8, 17, 18):
        still = folder / f"{i}.jpg"
        cli("frame", str(i/30), still)
        ring(pixels(still), i)
    call("undo")
    cli("edit", json.dumps([{"do": "split", "clip": saved["tracks"][0]["clips"][0]["id"], "at": 0.3}]))
    cut = json.loads(call("track_point", note=1))
    assert cut["stop"] == "cut" and cut["next_frame"] == 9
    # Cross the 32-frame decode boundary without resetting the seed or time.
    project = folder / "slow"
    cli("new", "square")
    media = int(cli("ingest", source).split()[0])
    curve = [{"frame": 0, "speed": 50}, {"frame": 36, "speed": 50}]
    cli("edit", json.dumps([{"do": "place", "media": media, "style": {"speed_keys": curve}}]))
    slow = json.loads(call("track_point", **{"from": 0, "x": 25, "y": 40}))
    assert slow["next_frame"] == 36, slow["next_frame"]
    last = slow["action"]["design"]["layers"][0]["keys"][-1]
    assert abs(last["x"]*2.4 + 120 - center(17)[0]) <= 2
    print("Passed drawing, scale, loss, reseeding, cuts, saved confidence, preview, export and undo.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        evaluate(sys.argv[1], Path(tmp))
