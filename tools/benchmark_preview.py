"""Time desktop Player.still_of without a window. Requires Blood, FFmpeg and fetched packages."""
import argparse
import os
from pathlib import Path
import shlex
import shutil
import statistics
import subprocess
import tempfile


def build(folder):
    repo = Path(__file__).resolve().parents[1]
    for name in ("workspace.blood", "package.lock"):
        shutil.copy(repo / name, folder)
    shutil.copytree(repo / ".blood/pkgs", folder / ".blood/pkgs")
    shutil.copytree(repo / "core", folder / "core")
    app = folder / "app"
    app.mkdir()
    for name in ("package", "kid", "player", "preview_cache"):
        shutil.copy(repo / "app" / f"{name}.blood", app)
    shutil.copy(repo / "tools/preview_probe.blood", app)
    probe = folder / "probe"
    subprocess.run(["blood", "build", "red.preview_probe.main", "-o", probe],
                   cwd=folder, check=True)
    return probe


def evaluate(probe, folder):
    real = shutil.which("ffmpeg")
    subprocess.run([real, "-loglevel", "error", "-f", "lavfi", "-i",
                    "testsrc2=size=1280x720:rate=30:duration=3", "-c:v", "libx264",
                    "-threads", "2", "-preset", "ultrafast", folder / "screen.mp4"],
                   check=True, timeout=60)
    launches = folder / "launches"
    wrapper = folder / "ffmpeg"
    wrapper.write_text(f'#!/bin/sh\necho run >> {shlex.quote(str(launches))}\n'
                       f'exec {shlex.quote(real)} "$@"\n')
    wrapper.chmod(0o700)
    env = dict(os.environ, PATH=str(folder) + os.pathsep + os.environ["PATH"])
    output = subprocess.check_output([probe, folder], text=True, env=env, timeout=120)
    elapsed = {name: int(ns)/1e6 for name, ns in (line.split() for line in output.splitlines())}

    def pixels(name):
        data = (folder / f"{name}.rgba").read_bytes()
        assert len(data) == 1280 * 720 * 4
        return data

    for at in (3, 17, 36, 54):
        for n in range(1, 4):
            assert pixels(f"pass0-{at}") == pixels(f"pass{n}-{at}")
    assert pixels("pass0-3") != pixels("pass0-17")
    assert pixels("pass0-17") == pixels("audio") == pixels("later")
    assert pixels("visible") != pixels("later")
    assert pixels("scrub") == pixels("visible")
    count = len(launches.read_text().splitlines())
    # Four initial seeks, one visible edit, one superseded seek.
    assert count == 6, (count, elapsed)
    cold = [ms for key, ms in elapsed.items() if key.startswith("pass0")]
    warm = [ms for key, ms in elapsed.items() if key.startswith(("pass1", "pass2", "pass3"))]
    print(f"2,000 lookups on 3,600 captions: scan {elapsed['scan']:.3f} ms, indexed {elapsed['indexed']:.3f} ms.")
    print(f"1280x720 median first seek {statistics.median(cold):.2f} ms, "
          f"repeat {statistics.median(warm):.2f} ms. {count} FFmpeg launches.")
    print("Verified repeated pixels, audio-only and later edits, visible title and superseded seek.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--probe", type=Path, help="reuse an existing probe executable")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)
        evaluate(args.probe.resolve() if args.probe else build(folder), folder)
