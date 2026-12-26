"""Exercise Draw zoom, nonzero seeks, edge clamping, undo, splits and export."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import time


def evaluate(red, root):
    project = root / "zoom"
    source = root / "screen.mp4"

    def cli(verb, *args, request=None):
        return subprocess.check_output([red, verb, project, *args], input=request,
                                       text=True, timeout=120).strip()

    def call(name, error=False, **args):
        req = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
               "params": {"name": name, "arguments": args}}
        reply = json.loads(cli("mcp", request=json.dumps(req) + "\n"))["result"]
        assert reply["isError"] == error, reply
        return reply["content"][0]["text"]

    def ffmpeg(*args):
        return subprocess.check_output(["ffmpeg", "-loglevel", "error", *args], timeout=90)

    def pixels(path):
        raw = ffmpeg("-i", path, "-vf", "scale=200:200:flags=area,format=rgb24",
                     "-f", "rawvideo", "-")
        size = 200 * 200 * 3
        return [raw[i:i + size] for i in range(0, len(raw), size)]

    def position(frame, channel):
        indices = [i // 3 for i in range(0, len(frame), 3)
                   if frame[i + channel] > 135 and frame[i + channel] - frame[i + 1] > 90]
        assert indices
        return (sum(i % 200 for i in indices)/len(indices),
                sum(i // 200 for i in indices)/len(indices), len(indices))

    def export(name):
        path = root / (name + ".mp4")
        start = time.perf_counter()
        cli("export", path)
        print(name, round(time.perf_counter() - start, 3), "seconds", flush=True)
        return pixels(path), ffmpeg("-i", path, "-map", "0:a", "-f", "s16le", "-")

    ffmpeg("-f", "lavfi", "-i",
           "color=0x303030:s=400x400:r=30:d=1.4,drawgrid=w=40:h=40:t=1:c=gray,"
           "drawbox=x=310:y=110:w=20:h=20:c=red:t=fill",
           "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=1.4",
           "-c:v", "libx264", "-c:a", "aac", source)
    cli("new", "square")
    media = int(cli("ingest", source).split()[0])
    layer = {"kind": "box", "w": 8, "h": 8, "color": "#0000FF",
             "enter": "none", "leave": "none", "x": -30, "y": 30}
    cli("edit", json.dumps([{"do": "place", "media": media},
                            {"do": "graphic", "start": 0, "duration": 1.4,
                             "design": {"name": "Fixed", "layers": [layer]}}]))
    note = {"id": 1, "who": "you", "at": 6, "strokes": [{"points": [
        {"x": 7750, "y": 2750}, {"x": 8250, "y": 3250}]}]}
    (project / ".red/talk.json").write_text(json.dumps({"notes": [note], "next_id": 2}))
    file = project / ".red/project.json"
    before = file.read_bytes()
    baseline, sound = export("plain")
    call("zoom_point", note=1, duration=3, error=True)
    plan = json.loads(call("zoom_point", note=1, duration=1, ramp=0.3, percent=200))
    assert file.read_bytes() == before
    action = plan["action"]
    assert action["x"] == 80 and action["y"] == 30 and action["at"] == 0.2, plan
    call("edit", actions=[action], summary="Enlarge the button", expected_revision=plan["revision"])
    frames, audio = export("zoom")
    assert len(frames) == len(baseline) == 42 and audio == sound
    for i, frame in enumerate(frames):
        x, y, area = position(frame, 0)
        t = min(1, max(0, min(i-6, 35-i)/9))
        scale = 1 + t*t*(3-2*t)
        # At 2x the horizontal crop touches the right edge, leaving the button
        # at 60% instead of centering it and exposing empty space.
        assert abs(x - (200 - 40*scale)) < 2 and abs(y - (20 + 40*scale)) < 2, (i, x, y)
        assert abs(area - 100*scale*scale) < 65, (i, area)
        bx, by, _ = position(frame, 2)
        assert abs(bx - 40) < 2 and abs(by - 160) < 2
    cli("edit", json.dumps([{"do": "split", "clip": action["clip"], "at": 0.4}]))
    split, _ = export("split")
    for i, frame in enumerate(split):
        x, y, _ = position(frame, 0)
        a, b, _ = position(frames[i], 0)
        assert abs(x-a) < 1 and abs(y-b) < 1, i
    for i in (5, 10, 12, 21, 31, 36):
        path = root / f"{i}.jpg"
        cli("frame", str(i/30), path)
        x, y, _ = position(pixels(path)[0], 0)
        a, b, _ = position(frames[i], 0)
        assert abs(x-a) < 1 and abs(y-b) < 1, i
    call("undo")
    call("undo")
    assert json.loads(file.read_bytes())["edit"]["tracks"] == json.loads(before)["edit"]["tracks"]
    print("Passed zoom framing, graphic, audio, split, seek and undo.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        evaluate(sys.argv[1], Path(tmp))
