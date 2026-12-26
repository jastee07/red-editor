"""Report loudness and true peak by section of the first audio stream.

Run python3 tools/audio_sections.py exports/movie.mp4 --seconds 10
Times are relative to the first decoded sample. Null means below the meter's
gate or too short for integrated loudness, or no measurable true peak.
"""
import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

RATE = 48000
FRAME_BYTES = 8  # Two 32-bit float samples
FFMPEG = ["ffmpeg", "-nostdin", "-hide_banner", "-nostats", "-xerror"]


def measure(data):
    result = subprocess.run([
        *FFMPEG, "-f", "f32le", "-ar", str(RATE), "-ac", "2", "-i", "-",
        "-af", "ebur128=peak=true:framelog=verbose", "-f", "null", "-"
    ], input=data, stderr=subprocess.PIPE)
    log = result.stderr.decode(errors="replace")
    if result.returncode:
        raise ValueError(log[-1000:])
    summary = log.rsplit("Summary:", 1)[-1]
    loud = re.search(r"I:\s+(-?[\d.]+) LUFS", summary)
    peak = re.search(r"Peak:\s+(-?[\d.]+|-inf) dB", summary)
    if not loud or not peak:
        raise ValueError("Missing FFmpeg ebur128 summary")
    value = float(loud[1])
    return (value if value > -70 else None,
            None if peak[1] == "-inf" else float(peak[1]))


def sections(path, seconds=10):
    if not 1 <= seconds <= 60:
        raise ValueError("Section length must be between 1 and 60 seconds")
    command = [
        *FFMPEG, "-loglevel", "error", "-i", str(Path(path).resolve()),
        "-map", "0:a:0", "-ar", str(RATE), "-ac", "2", "-f", "f32le", "-"
    ]
    rows = []
    start = 0
    with subprocess.Popen(command, stdout=subprocess.PIPE) as decoder:
        try:
            while data := decoder.stdout.read(seconds * RATE * FRAME_BYTES):
                end = start + len(data) // FRAME_BYTES
                loud, peak = measure(data)
                rows.append(dict(start_s=start / RATE, end_s=end / RATE,
                                 integrated_lufs=loud, true_peak_dbtp=peak))
                start = end
        finally:
            decoder.stdout.close()
        if decoder.wait() or not rows:
            raise ValueError("Could not decode audio")
    return rows


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("file")
    parser.add_argument("--seconds", type=int, default=10)
    args = parser.parse_args()
    try:
        print(json.dumps(sections(args.file, args.seconds), indent=2, allow_nan=False))
    except (OSError, ValueError) as error:
        sys.exit(str(error))
