"""Measure warm playback startup in a Linux virtual display using Red's desktop trace."""

import argparse
from contextlib import contextmanager
import json
import math
import os
from pathlib import Path
import re
import secrets
import shutil
import signal
import statistics
import subprocess
import tempfile
import time


TRACE_PREFIX = "red.playback "
STARTUP = ("play_requested", "mix_ready", "decoder_started",
           "picture_decoded", "picture_submitted")
TERMINAL = {"play_replaced", "play_stop_requested", "play_ended", "window_closed"}
FAILURE = {"mix_unavailable", "play_failed", "picture_submission_failed"}


@contextmanager
def running(command, **options):
    process = subprocess.Popen(command, start_new_session=True, **options)
    try:
        yield process
    finally:
        try:
            os.killpg(process.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGKILL)
            process.wait()


def wait_until(check, description, process, timeout=25):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if process.poll() is not None:
            raise RuntimeError(f"{description}: {process.args[0]} exited with {process.returncode}")
        result = check()
        if result:
            return result
        time.sleep(0.03)
    raise TimeoutError(f"Timed out waiting for {description}")


@contextmanager
def display(folder):
    authority = folder / "Xauthority"
    authority.touch(mode=0o600)
    cookie = secrets.token_hex(16)

    def authorize(name):
        subprocess.run(["xauth", "-f", authority],
                       input=f"add {name} MIT-MAGIC-COOKIE-1 {cookie}\n",
                       text=True, check=True, timeout=5)

    authorize(":0")
    number = folder / "display"
    with number.open("w") as output, running(
        ["Xvfb", "-displayfd", "1", "-screen", "0", "1440x1000x24",
         "-nolisten", "tcp", "-auth", authority], stdout=output,
    ) as server:
        address = ":" + wait_until(lambda: number.read_text().strip(), "the Xvfb display", server)
        authorize(address)
        runtime = folder / "runtime"
        runtime.mkdir(mode=0o700)
        config = folder / "config"
        config.mkdir()
        yield dict(os.environ, DISPLAY=address, XAUTHORITY=str(authority),
                   XDG_RUNTIME_DIR=str(runtime), XDG_CONFIG_HOME=str(config),
                   RED_SETTINGS_FILE=str(config / "settings.json"),
                   RED_STYLE_DIR=str(config / "style"),
                   SDL_AUDIODRIVER="dummy", RED_PLAYBACK_TRACE="1")


def wait_event(log, name, process, events):
    def read():
        while True:
            offset = log.tell()
            line = log.readline()
            if not line.endswith("\n"):
                log.seek(offset)
                return None
            if not line.startswith(TRACE_PREFIX):
                continue
            event = json.loads(line[len(TRACE_PREFIX):])
            events.append(event)
            kind = event["event"]
            if kind == name:
                return event
            if kind in FAILURE or kind in TERMINAL:
                raise RuntimeError(f"Waiting for {name}, received {kind} on attempt {event['attempt']}")

    return wait_until(read, name, process)


def startup_times(events, frame):
    stages = {name: next(row for row in events if row["event"] == name) for name in STARTUP}
    request = stages["play_requested"]
    if any(row["attempt"] != request["attempt"] for row in events):
        raise RuntimeError("Events from multiple playback attempts")
    stamps = [stages[name]["time_ns"] for name in STARTUP]
    if stamps != sorted(stamps):
        raise RuntimeError("Startup timestamps are out of order")
    if any(stages[name]["frame"] != frame for name in STARTUP):
        raise RuntimeError(f"Expected playback to start on frame {frame}, got "
                           f"{[stages[name]['frame'] for name in STARTUP]}")
    return {
        "request_to_mix_ms": (stamps[1] - stamps[0]) / 1_000_000,
        "decoder_to_picture_ms": (stamps[3] - stamps[2]) / 1_000_000,
        "picture_to_submission_ms": (stamps[4] - stamps[3]) / 1_000_000,
        "request_to_submission_ms": (stamps[4] - stamps[0]) / 1_000_000,
    }


def measure_variant(red, project, env, frame, trials, output):
    subprocess.run([red, "mix", project], env=env, stdout=subprocess.DEVNULL, check=True, timeout=90)
    stderr = project.parent / "red.stderr"
    with stderr.open("wb") as sink, stderr.open() as log, running(
        [red, project], env=env, stdout=subprocess.DEVNULL, stderr=sink,
    ) as process:
        def find_window():
            result = subprocess.run(
                ["xdotool", "search", "--onlyvisible", "--name", f"^{re.escape(project.name)}$"],
                capture_output=True, text=True, env=env, timeout=5,
            )
            return result.stdout.split()[:1] if result.returncode == 0 else None

        window, = wait_until(find_window, "the project window", process)
        if not Path(env["RED_SETTINGS_FILE"]).is_file():
            raise RuntimeError("Use a Red build that supports RED_SETTINGS_FILE for isolated settings")
        subprocess.run(["xdotool", "windowfocus", "--sync", window], env=env, check=True, timeout=5)

        def keys(*args):
            subprocess.run(["xdotool", "key", *args], env=env, check=True, timeout=5)

        # Clicking the monitor in Red's default window focuses its transport shortcuts.
        subprocess.run(["xdotool", "mousemove", "--window", window, "800", "300", "click", "1"],
                       env=env, check=True, timeout=5)
        focus_events = []
        wait_event(log, "play_requested", process, focus_events)
        keys("space")
        wait_event(log, "play_stop_requested", process, focus_events)

        samples = []
        for trial in range(trials + 1):
            # Home then two next-cut jumps reaches the B-roll and caption start.
            keys("Home", "Down", "Down")
            keys("space")
            events = []
            wait_event(log, "picture_submitted", process, events)
            keys("space")
            wait_event(log, "play_stop_requested", process, events)
            timing = startup_times(events, frame)
            if trial:
                samples.append(timing)
                output.write(json.dumps({"variant": project.name, "trial": trial,
                                         "timings_ms": timing, "events": events}) + "\n")
                output.flush()
        subprocess.run(["xdotool", "windowclose", window], env=env, timeout=5,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            pass  # The process group is stopped when leaving the context.
        return samples


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("red", type=Path, help="Red desktop executable with playback tracing")
    parser.add_argument("fixture", type=Path, help="folder created by playback_fixture.py")
    parser.add_argument("trace", type=Path, help="new JSONL file for trials and raw events")
    parser.add_argument("--trials", type=int, default=30, help="measured starts per variant")
    args = parser.parse_args()
    if args.trials < 1:
        parser.error("--trials must be positive")
    for tool in ("Xvfb", "xauth", "xdotool"):
        if not shutil.which(tool):
            parser.error(f"{tool} is required")
    fixture = args.fixture.resolve()
    manifest = json.loads((fixture / "fixture.json").read_text())
    frame = manifest["cut_frames"][1]
    with args.trace.open("x") as trace, tempfile.TemporaryDirectory(
        prefix=".desktop-trials-", dir=fixture,
    ) as folder, display(Path(folder)) as env:
        for variant in manifest["projects"]:
            project = Path(folder) / variant
            shutil.copytree(fixture / variant, project, ignore=shutil.ignore_patterns("cache"))
            try:
                samples = measure_variant(args.red.resolve(), project, env, frame, args.trials, trace)
            except (RuntimeError, TimeoutError) as error:
                stderr = project.parent / "red.stderr"
                details = stderr.read_text(errors="replace")[-2500:] if stderr.exists() else ""
                raise RuntimeError(f"{variant}: {error}\n{details}") from error
            print(f"{variant:<14} Stage                       Median ms    p95 ms   Worst ms", flush=True)
            for field in samples[0]:
                values = sorted(row[field] for row in samples)
                p95 = values[math.ceil(0.95 * len(values)) - 1]
                print(f"{'':14} {field:<26} {statistics.median(values):>9.2f} "
                      f"{p95:>9.2f} {values[-1]:>10.2f}", flush=True)


if __name__ == "__main__":
    main()
