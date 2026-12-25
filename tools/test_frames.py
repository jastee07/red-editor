"""Compare CLI stills and exported frames against a known edit at 30 fps."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile


def evaluate(red, folder):
    project = folder / "project"

    def cli(command, *args):
        return subprocess.check_output([red, command, project, *args], timeout=90, text=True)

    def ffmpeg(*args, data=None):
        return subprocess.check_output(["ffmpeg", "-loglevel", "error", *args], input=data, timeout=60)

    # Alternate dark and light frames so a one-frame slip is easy to detect.
    levels = [30 + (i % 2) * 120 + (i // 2) * 10 for i in range(20)]
    source = folder / "levels.mp4"
    ffmpeg("-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "96x96", "-r", "30", "-i", "-",
           "-c:v", "libx264", "-crf", "0", "-pix_fmt", "yuv420p", source,
           data=b"".join(bytes([v]) * (96 * 96 * 3) for v in levels))
    cli("new", "square")
    media = int(cli("ingest", source).split()[0])
    # Reorder the source, leave a two-frame gap, then reuse part of the first shot.
    shots = [(10, 16, 0), (2, 7, 6), (12, 15, 13)]
    cli("edit", json.dumps([
        {"do": "place", "media": media, "from": a / 30, "to": b / 30, "start": start / 30}
        for a, b, start in shots]))
    expected = levels[10:16] + levels[2:7] + [0, 0] + levels[12:15]
    movie = folder / "cut.mp4"
    cli("export", movie)

    def brightness(path):
        return ffmpeg("-i", path, "-vf", "format=gray,crop=1:1", "-pix_fmt", "gray",
                      "-f", "rawvideo", "-")

    actual = brightness(movie)
    assert len(actual) == len(expected), list(actual)
    for i, target in enumerate(expected):
        assert abs(actual[i] - target) <= 6, (i, target, actual[i])
        still = folder / f"{i}.jpg"
        cli("frame", f"{i / 30:.2f}", still)
        preview, = brightness(still)
        assert abs(preview - target) <= 6 and abs(preview - actual[i]) <= 6, (i, target, actual[i], preview)
    print("Passed preview and export comparison for all 16 frames, including cuts, gap and reuse.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        evaluate(sys.argv[1], Path(temp))
