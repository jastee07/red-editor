"""Test ranking, sampling limits and CLI/MCP sheet parity. Requires FFmpeg."""
import base64
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys
import tempfile


def evaluate(red, folder):
    project = folder / "project"
    source = folder / "shots.mp4"
    real = shutil.which("ffmpeg")
    blank = bytes(96 * 96)
    bright = bytes([240]) * (96 * 48) + blank[:96 * 48]
    dim = blank[:96 * 48] + bytes([100]) * (96 * 48)
    subprocess.run([real, "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "gray",
                    "-s", "96x96", "-r", "30", "-i", "-", "-c:v", "libx264", "-crf", "0",
                    "-pix_fmt", "yuv420p", source], check=True,
                   input=blank * 12 + dim * 12 + bright * 24)
    log = folder / "launches"
    wrapper = folder / "ffmpeg"
    wrapper.write_text(f'#!/bin/sh\necho run >> {shlex.quote(str(log))}\n'
                       f'exec {shlex.quote(real)} "$@"\n')
    wrapper.chmod(0o700)
    env = dict(os.environ, PATH=str(folder) + os.pathsep + os.environ["PATH"])

    def cli(command, *args, request=None, error=False):
        p = subprocess.run([red, command, project, *args], input=request, env=env,
                           capture_output=True, timeout=90, text=True)
        assert (p.returncode != 0) == error, p
        return p.stderr if error else p.stdout.strip()

    cli("new", "square")
    sheet = folder / "choices.jpg"
    assert "visible track" in cli("thumbnails", sheet, error=True)
    media = int(cli("ingest", source).split()[0])
    cli("edit", json.dumps([{"do": "place", "media": media, "start": 30}]))
    file = project / ".red/project.json"
    before = file.read_bytes()
    log.write_text("")
    text = cli("thumbnails", sheet)
    assert len(log.read_text().splitlines()) == 12
    choices = re.findall(r"([\d.]+)s \(frame (\d+)\)", text)
    assert len(choices) == 2, text
    for (seconds, frame), start in zip(choices, [924, 912]):
        assert start <= int(frame) < start + 12, text
        assert round(float(seconds) * 30) == int(frame)
    assert "already exists" in cli("thumbnails", sheet, error=True)
    pixels = subprocess.check_output([real, "-loglevel", "error", "-i", sheet,
                                      "-pix_fmt", "gray", "-f", "rawvideo", "-"])
    assert len(pixels) == 806 * 400
    assert pixels[100 * 806 + 200] > 200 and pixels[300 * 806 + 200] < 10
    assert pixels[100 * 806 + 606] < 10 and 80 < pixels[300 * 806 + 606] < 120
    req = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
           "params": {"name": "thumbnails", "arguments": {}}}
    result = json.loads(cli("mcp", request=json.dumps(req) + "\n"))["result"]
    assert not result["isError"] and result["content"][0]["text"] == text
    assert base64.b64decode(result["content"][1]["data"]) == sheet.read_bytes()
    assert file.read_bytes() == before
    print("Passed bounded sampling, blank rejection, ranking, deduplication and CLI/MCP parity.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        evaluate(sys.argv[1], Path(tmp))
