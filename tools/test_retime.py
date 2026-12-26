"""Check a speed ramp, freeze, reverse, splits, undo and cross-window seeks."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile


def evaluate(red, root):
    project = root / "project"

    def cli(verb, *args, request=None):
        return subprocess.check_output([red, verb, project, *args], text=True,
                                       input=request, timeout=120)

    def ffmpeg(*args, data=None):
        return subprocess.check_output(["ffmpeg", "-loglevel", "error", *args],
                                       input=data, timeout=60)

    def edit(*actions):
        cli("edit", json.dumps(actions))

    def call(name, **args):
        req = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
               "params": {"name": name, "arguments": args}}
        result = json.loads(cli("mcp", request=json.dumps(req) + "\n"))["result"]
        assert not result["isError"], result
        return result["content"][0]["text"]

    def brightness(path):
        return ffmpeg("-i", path, "-vf", "format=gray,crop=1:1",
                      "-pix_fmt", "gray", "-f", "rawvideo", "-")

    levels = [20 + (i * 73 % 216) for i in range(80)]
    source = root / "source.mp4"
    ffmpeg("-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "96x96", "-r", "30",
           "-i", "-", "-f", "lavfi", "-i", "sine=frequency=440:duration=3",
           "-c:v", "libx264", "-crf", "0", "-pix_fmt", "yuv420p", "-shortest", source,
           data=b"".join(bytes([v]) * (96 * 96 * 3) for v in levels))
    cli("new", "square")
    media = int(cli("ingest", source).split()[0])
    keys = [{"frame": 0, "speed": 200}, {"frame": 12, "speed": 0, "hold": True},
            {"frame": 18, "speed": -100}, {"frame": 30, "speed": -100}]
    edit({"do": "place", "media": media, "style": {"speed_keys": keys}})
    expected = [2*i - (i*i + 11)//12 for i in range(12)] + [12]*6 + list(range(12, 0, -1))

    def verify(name, order):
        path = root / f"{name}.mp4"
        cli("export", path)
        actual = brightness(path)
        assert len(actual) == len(order), (name, len(actual), len(order))
        for i, index in enumerate(order):
            assert abs(actual[i] - levels[index]) <= 6, (name, i, index, actual[i], levels[index])
        samples = ffmpeg("-i", path, "-map", "0:a", "-ac", "1", "-ar", "48000", "-f", "s16le", "-")
        assert len(order)*3200 - 2048 <= len(samples) <= len(order)*3200 + 2048
        assert not any(samples), "Source tone leaked into silent retime"

    verify("ramp", expected)
    edit({"do": "split", "clip": media + 1, "at": 5/30},
         {"do": "split", "clip": media + 2, "at": 16/30})
    verify("split", expected)
    for i in (29, 5, 0, 16, 11, 18, 4, 22, 12):
        still = root / f"{i}.jpg"
        cli("frame", f"{i / 30:.6f}", still)
        value, = brightness(still)
        assert abs(value - levels[expected[i]]) <= 6, (i, value, expected[i])
    edit({"do": "cut", "from": 3/30, "to": 20/30})
    verify("cut", expected[:3] + expected[20:])
    call("undo", expected_revision=json.loads(call("validate_edit"))["revision"])
    verify("undo", expected)
    # This crosses two bounded decode windows and discards skipped input frames.
    edit({"do": "place", "media": media, "from": 2.4, "style": {"speed_keys": [
        {"frame": 0, "speed": -200}, {"frame": 36, "speed": -200}]}})
    verify("fast", expected + list(range(72, 0, -2)))
    # At 24 fps, a seek can land between native frames. Compare against
    # continuous conversion, including a freeze and a seek past one second.
    project = root / "project24"
    source24 = root / "24.mp4"
    ffmpeg("-i", source, "-an", "-vf", "fps=24", "-crf", "0", source24)
    reference = ffmpeg("-i", source24, "-vf", "fps=30:start_time=0,format=gray,crop=1:1",
                       "-pix_fmt", "gray", "-f", "rawvideo", "-")
    cli("new", "square")
    media = int(cli("ingest", source24).split()[0])
    edit({"do": "place", "media": media, "from": 2.4, "style": {"speed_keys": [
        {"frame": 0, "speed": -100}, {"frame": 40, "speed": -100}]}},
        {"do": "place", "media": media, "from": 2/30, "style": {"speed_keys": [
        {"frame": 0, "speed": 0}, {"frame": 5, "speed": 0}]}})
    movie = root / "converted.mp4"
    cli("export", movie)
    actual = brightness(movie)
    order = list(range(72, 32, -1)) + [2]*5
    assert len(actual) == len(order)
    for i, index in enumerate(order):
        assert abs(actual[i] - reference[index]) <= 6, (i, index, actual[i], reference[index])
    for i in (0, 2, 31, 32, 39, 44):
        still = root / f"native-{i}.jpg"
        cli("frame", f"{i / 30:.6f}", still)
        value, = brightness(still)
        assert abs(value - actual[i]) <= 6, (i, value, actual[i])
    print("Passed 24 fps conversion, reverse window boundaries and freeze.")
    print("Passed speed ramp, hold, reverse, random seeks, cuts, undo and silent audio.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        evaluate(sys.argv[1], Path(folder))
