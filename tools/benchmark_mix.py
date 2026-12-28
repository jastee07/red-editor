"""Measure draft WAV preparation on disposable copies of playback fixtures."""

import argparse
from collections import defaultdict
import json
import math
from pathlib import Path
import shutil
import statistics
import subprocess
import tempfile
import time


def measure(red, fixture, trials, trace):
    manifest = json.loads((fixture / "fixture.json").read_text())
    timings = defaultdict(list)
    for trial in range(1, trials + 1):
        for variant in manifest["projects"]:
            with tempfile.TemporaryDirectory(prefix=".mix-trial-", dir=fixture) as folder:
                project = Path(folder) / "project"
                shutil.copytree(fixture / variant, project, ignore=shutil.ignore_patterns("cache"))

                def cli(command, *args):
                    return subprocess.check_output([red, command, project, *args],
                                                   text=True, timeout=90).strip()

                def mix(phase, before=None, hit=False):
                    requested = time.monotonic_ns()
                    path = Path(cli("mix"))
                    ready = time.monotonic_ns()
                    identity = (path, path.stat().st_mtime_ns)
                    if before is not None and ((identity == before) != hit):
                        raise RuntimeError(f"{variant}, trial {trial}: unexpected cache result for {phase}")
                    elapsed = (ready - requested) / 1_000_000
                    timings[variant, phase].append(elapsed)
                    trace.write(json.dumps({"variant": variant, "trial": trial, "phase": phase,
                                            "mix_request_ns": requested, "mix_ready_ns": ready,
                                            "cache_hit": hit}) + "\n")
                    trace.flush()
                    return identity

                cli("edit", json.dumps([{"do": "text", "text": "Mix cache control",
                                         "start": 0, "duration": 1}]))
                tracks = json.loads(cli("look"))["tracks"]
                title = next(track["clips"][0] for track in tracks if track["name"] == "Text")
                audio_track = "External mic" if variant == "external-mic" else "Main"
                clip = next(track["clips"][0] for track in tracks if track["name"] == audio_track)
                first = mix("cold")
                mix("warm", before=first, hit=True)
                cli("edit", json.dumps([{"do": "set", "clip": title["id"],
                                         "text": "Updated mix cache control"}]))
                mix("title_only", before=first, hit=True)
                end = (clip["start"] + clip["len"] - 3) / manifest["fps"]
                cli("edit", json.dumps([{"do": "trim", "clip": clip["id"], "end": end}]))
                mix("after_trim", before=first)
    print("Variant        Phase         Median ms   p95 ms   Worst ms")
    for (variant, phase), values in timings.items():
        p95 = sorted(values)[math.ceil(0.95 * len(values)) - 1]
        print(f"{variant:<14} {phase:<13} {statistics.median(values):>9.2f} "
              f"{p95:>8.2f} {max(values):>10.2f}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("red", type=Path, help="Red CLI or desktop executable")
    parser.add_argument("fixture", type=Path, help="folder created by playback_fixture.py")
    parser.add_argument("trace", type=Path, help="new JSONL file for raw timings")
    parser.add_argument("--trials", type=int, default=30)
    args = parser.parse_args()
    if args.trials < 1:
        parser.error("--trials must be positive")
    with args.trace.open("x") as trace:
        measure(args.red.resolve(), args.fixture.resolve(), args.trials, trace)


if __name__ == "__main__":
    main()
