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
    voiced = folder / "voiced.mp4"
    ffmpeg("-i", source, "-f", "lavfi", "-i", "sine=frequency=440:duration=0.67",
           "-c:v", "copy", "-c:a", "aac", voiced)
    for speed in (50, 125, 150):
        project = folder / f"speed-{speed}"
        cli("new", "square")
        media = int(cli("ingest", voiced).split()[0])
        cli("edit", json.dumps([{"do": "place", "media": media, "to": 0.5,
                                 "style": {"speed": speed}}]))
        original = folder / f"before-{speed}.mp4"
        cli("export", original)
        reference = brightness(original)
        assert len(reference) == 1500 // speed, (speed, len(reference))
        # Two odd-length pieces force remainders to carry into the next source frame.
        cli("edit", json.dumps([{"do": "split", "clip": media + 1, "at": 0.1},
                                {"do": "split", "clip": media + 2, "at": 0.2}]))
        split = folder / f"split-{speed}.mp4"
        cli("export", split)
        for path in (original, split):
            duration = subprocess.check_output([
                "ffprobe", "-v", "error", "-select_streams", "a:0", "-show_entries",
                "stream=duration", "-of", "csv=p=0", path], timeout=30)
            assert abs(float(duration) - len(reference) / 30) < 1 / 30, (speed, duration)
        actual = brightness(split)
        assert len(actual) == len(reference)
        for i, target in enumerate(reference):
            assert abs(actual[i] - target) <= 6, (speed, i, target, actual[i])
        for i in (1, 3, 5, 6, len(reference) - 1):
            still = folder / f"preview-{speed}-{i}.jpg"
            cli("frame", f"{i / 30:.6f}", still)
            preview, = brightness(still)
            assert abs(preview - reference[i]) <= 6, (speed, i, reference[i], preview)
        print(f"Passed split and seek comparisons at {speed}%.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        evaluate(sys.argv[1], Path(temp))
