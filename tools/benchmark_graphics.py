"""Compare two Red binaries on identical graphics. Requires FFmpeg and Python 3."""
import argparse
import json
import os
from pathlib import Path
import resource
import statistics
import subprocess
import sys
import tempfile
import time


def measure(red, folder, seconds, runs):
    project = folder / "project"
    env = dict(os.environ, HOME=str(folder))

    def cli(verb, *args):
        subprocess.run([red, verb, project, *args], check=True, stdout=subprocess.DEVNULL,
                       stderr=subprocess.PIPE, timeout=180, env=env)

    cli("new", "square")
    cli("edit", json.dumps([
        {"do": "graphic", "template": name, "start": 0, "duration": seconds,
         "style": {"y": y, "scale": 65}}
        for name, y in [("Wipe lower third", 76), ("Big number", 35)]
    ]))
    times = []
    for i in range(runs):
        start = time.perf_counter()
        cli("frame", str(seconds / 2), folder / "still.jpg")
        times.append(time.perf_counter() - start)
    exports = []
    for i in range(runs):
        path = folder / f"cut-{i}.mp4"
        start = time.perf_counter()
        cli("export", path)
        exports.append(time.perf_counter() - start)
    # Hash decoded frames so differences in MP4 metadata are immaterial.
    hashes = subprocess.check_output([
        "ffmpeg", "-loglevel", "error", "-i", path, "-map", "0:v", "-f", "framemd5", "-"
    ], text=True, timeout=90)
    frames = [line.split(",")[-1].strip() for line in hashes.splitlines() if not line.startswith("#")]
    assert len(frames) == seconds * 30, len(frames)
    rss = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss
    return dict(seek_ms=round(1000 * statistics.median(times), 1),
                export_fps=round(len(frames) / statistics.median(exports), 2),
                export_seconds=[round(v, 3) for v in exports],
                peak_child_mib=round(rss / (1048576 if sys.platform == "darwin" else 1024), 1),
                frames=frames)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("red", nargs="+")
    parser.add_argument("--seconds", type=int, default=5)
    parser.add_argument("--runs", type=int, default=3)
    parser.add_argument("--worker", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.worker:
        with tempfile.TemporaryDirectory() as d:
            print(json.dumps(measure(args.red[0], Path(d), args.seconds, args.runs)))
    else:
        reference = None
        for red in args.red:
            # A fresh child keeps the peak memory measurement local to each binary.
            data = json.loads(subprocess.check_output([
                sys.executable, __file__, red, "--worker", "--seconds", str(args.seconds),
                "--runs", str(args.runs)]))
            frames = data.pop("frames")
            if reference is None:
                reference = frames
            data["different_frames"] = sum(a != b for a, b in zip(reference, frames))
            print(red, json.dumps(data), flush=True)
