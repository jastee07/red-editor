"""Compare a keyframed lower third before and after a mid-wipe split."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def evaluate(red, root, shape):
    project = root / shape

    def cli(verb, *args):
        # Keep a user's saved template of the same name out of the fixture.
        subprocess.run([red, verb, project, *args], env={**os.environ, "HOME": str(root)},
                       check=True, stdout=subprocess.PIPE, timeout=120)

    def frames(path):
        pixels = subprocess.check_output([
            "ffmpeg", "-loglevel", "error", "-i", path, "-vf",
            "scale=240:180:flags=area,format=gray", "-f", "rawvideo", "-"
        ], timeout=60)
        size = 240 * 180
        return [pixels[i:i + size] for i in range(0, len(pixels), size)]

    def compare(a, b, i):
        # Normalize by the artwork, so a black background cannot hide a missing title.
        delta = sum(abs(x - y) for x, y in zip(a, b))
        assert delta <= max(2000, sum(a) * 0.12), (shape, i, delta, sum(a), sum(b))

    cli("new")
    cli("edit", json.dumps([{"do": "format", "format": shape},
                            {"do": "graphic", "template": "Wipe lower third",
                             "start": 0, "duration": 2}]))
    edit = json.loads((project / ".red/project.json").read_text())["edit"]
    clip, = [c for t in edit["tracks"] for c in t["clips"]]
    movie = root / f"{shape}.mp4"
    cli("export", movie)
    original = frames(movie)
    assert len(original) == 60
    # The name starts at 0.18s, rounded down to frame 5. Only the dark panel
    # and amber accent should be visible then, with no flash of white letters.
    assert max(original[5]) < 220, (shape, max(original[5]))
    # The leading edge of the panel should advance before the text appears.
    def edge(i):
        return max(n % 240 for n, value in enumerate(original[i]) if value > 15)

    assert edge(2) < edge(5) < edge(30)
    assert sum(original[0]) < sum(original[9]) < sum(original[30])
    assert max(original[30]) > 180 and sum(original[59]) < sum(original[30]) / 3

    cli("edit", json.dumps([{"do": "split", "clip": clip["id"], "at": 0.4}]))
    split = root / f"{shape}-split.mp4"
    cli("export", split)
    actual = frames(split)
    assert len(actual) == len(original)
    for i, frame in enumerate(original):
        compare(frame, actual[i], i)
    for i in (0, 5, 11, 12, 13, 30, 59):
        still = root / f"{shape}-{i}.jpg"
        cli("frame", f"{i / 30:.6f}", still)
        preview, = frames(still)
        compare(original[i], preview, i)
    print(f"Passed {shape} lower third, all 60 split frames and seven stills.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        for shape in ("youtube", "portrait"):
            evaluate(sys.argv[1], Path(temp), shape)
