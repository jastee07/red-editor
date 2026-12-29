"""Time desktop Player.still_of without a window. Requires Blood, FFmpeg and fetched packages."""
import argparse
import os
from pathlib import Path
import shlex
import shutil
import statistics
import subprocess
import sys
import tempfile
import time


def build(folder):
    repo = Path(__file__).resolve().parents[1]
    # On Linux the window package only links from the workspace that tools/build-linux.sh
    # prepares, so take the workspace and packages from there once it exists.
    linux = repo / "build/linux"
    base = linux if sys.platform == "linux" and (linux / "pkg").is_dir() else repo
    shutil.copy(base / "workspace.blood", folder)
    if base == linux:
        shutil.copytree(base / "pkg", folder / "pkg")
    for name in ("package.lock", ".blood/pkgs"):
        if (base / name).is_dir():
            shutil.copytree(base / name, folder / name)
        elif (base / name).exists():
            shutil.copy(base / name, folder)
    shutil.copytree(base / "core", folder / "core")
    app = folder / "app"
    app.mkdir()
    shutil.copy(base / "app/package.blood", app)
    for name in ("kid", "player", "preview_cache"):
        shutil.copy(repo / "app" / f"{name}.blood", app)
    shutil.copy(repo / "tools/preview_probe.blood", app)
    probe = folder / "probe"
    subprocess.run(["blood", "build", "red.preview_probe.main", "-o", probe],
                   cwd=folder, check=True)
    return probe


def playback(probe, folder, env, source):
    # ps reports KiB on Linux and macOS. Sample Red and its direct FFmpeg
    # children together. A sum of RSS can count shared pages more than once.
    peak = combined = 0
    deadline = time.monotonic() + 90
    with subprocess.Popen([probe, folder, "play", source], stdout=subprocess.PIPE,
                          text=True, env=env) as player:
        try:
            while player.poll() is None:
                if time.monotonic() >= deadline:
                    raise TimeoutError("Playback probe timed out")
                rows = subprocess.check_output(["ps", "-axo", "pid=,ppid=,rss="],
                                               text=True, timeout=5)
                total = 0
                for line in rows.splitlines():
                    pid, parent, rss = map(int, line.split())
                    if pid == player.pid:
                        peak = max(peak, rss)
                    if pid == player.pid or parent == player.pid:
                        total += rss
                combined = max(combined, total)
                time.sleep(0.05)
        finally:
            if player.poll() is None:
                player.kill()
        output = player.stdout.read()
        if player.returncode:
            raise RuntimeError(output)
    stats = {key: int(value) for key, value in (line.split() for line in output.splitlines())}
    span = stats.get("span", 90)
    assert 0 < stats["frames"] <= span and combined >= peak > 0, stats
    print(f"Hour-long timeline, final {span/30:g} s: first seek {stats['long']/1e6:.2f} ms, "
          f"repeat {stats['again']/1e6:.2f} ms, playback startup {stats['startup']/1e6:.2f} ms, "
          f"{stats['frames']}/{span} pictures delivered.")
    print(f"Sampled peak RSS: player {peak/1024:.1f} MiB, "
          f"player plus helpers {combined/1024:.1f} MiB.")


def recovery(probe, folder):
    # Each case starts with one RGBA frame and a decoder that then stops progressing.
    # The replacement withholds its first frame until the probe releases it.
    wrapper = folder / "ffmpeg"
    wrapper.write_text(r"""#!/usr/bin/env python3
import os
from pathlib import Path
import sys
import time

root = Path(os.environ["RED_RECOVERY_TEST_ROOT"])
launches = root / "launches"
first = not launches.exists()
with launches.open("a") as record:
    record.write("decoder\n")
if not first:
    (root / "waiting").touch()
    deadline = time.monotonic() + 15
    while not (root / "release").exists():
        if time.monotonic() >= deadline:
            sys.exit(1)
        time.sleep(0.005)
    if root.name == "exit":
        sys.exit(0)
sys.stdout.buffer.write(bytes(640 * 360 * 4))
sys.stdout.buffer.flush()
time.sleep(15)
""")
    wrapper.chmod(0o700)
    for mode in ("recover", "timeout", "exit"):
        project = folder / mode
        project.mkdir()
        env = dict(os.environ, PATH=str(folder) + os.pathsep + os.environ["PATH"],
                   RED_RECOVERY_TEST_ROOT=str(project))
        result = subprocess.run([probe, project, "recovery", mode],
                                text=True, capture_output=True, env=env, timeout=20)
        launched = (project / "launches").read_text().splitlines() if (project / "launches").exists() else []
        if result.returncode:
            raise RuntimeError(f"Recovery case {mode}, {len(launched)} decoder launches: "
                               f"{result.stdout}{result.stderr}")
        expected = 3 if mode == "exit" and sys.platform == "darwin" else 2
        assert len(launched) == expected, (mode, launched)
    print("Verified delayed replacement, recovery timeout and decoder exit without repeated launches.")


def evaluate(probe, folder, uhd=False):
    source = "uhd" if uhd else "hd"
    size = "3840x2160" if uhd else "1280x720"
    print(f"Input footage: {size}")
    real = shutil.which("ffmpeg")
    subprocess.run([real, "-loglevel", "error", "-f", "lavfi", "-i",
                    f"testsrc2=size={size}:rate=30:duration=3", "-c:v", "libx264",
                    "-threads", "2", "-preset", "ultrafast", folder / "screen.mp4"],
                   check=True, timeout=60)
    launches = folder / "launches"
    wrapper = folder / "ffmpeg"
    wrapper.write_text(f'#!/bin/sh\necho run >> {shlex.quote(str(launches))}\n'
                       f'exec {shlex.quote(real)} "$@"\n')
    wrapper.chmod(0o700)
    env = dict(os.environ, PATH=str(folder) + os.pathsep + os.environ["PATH"])
    output = subprocess.check_output([probe, folder, source], text=True, env=env, timeout=120)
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
    # Four initial seeks, one visible edit, one superseded seek and one failed decode.
    assert count == 7, (count, elapsed)
    cold = [ms for key, ms in elapsed.items() if key.startswith("pass0")]
    warm = [ms for key, ms in elapsed.items() if key.startswith(("pass1", "pass2", "pass3"))]
    print(f"2,000 lookups on 3,600 captions: scan {elapsed['scan']:.3f} ms, indexed {elapsed['indexed']:.3f} ms.")
    print(f"1280x720 median first seek {statistics.median(cold):.2f} ms, "
          f"repeat {statistics.median(warm):.2f} ms. {count} FFmpeg launches.")
    playback(probe, folder, env, source)
    assert pixels("long") == pixels("again")
    print("Verified repeated pixels, audio-only and later edits, visible title and superseded seek.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--probe", type=Path, help="reuse an existing probe executable")
    parser.add_argument("--uhd", action="store_true", help="decode 3840×2160 source footage")
    parser.add_argument("--recovery", action="store_true", help="test recovery with a controlled decoder")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)
        probe = args.probe.resolve() if args.probe else build(folder)
        if args.recovery:
            recovery(probe, folder)
        else:
            evaluate(probe, folder, args.uhd)
