"""Export a small project with the headless CLI, then check it and deliberately damaged copies of it."""
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def evaluate(red, folder):
    project = folder / "project"
    exports = project / "exports"

    def cli(verb, *args, request=None):
        return subprocess.run([red, verb, project, *args], text=True, check=True, input=request,
                              stdout=subprocess.PIPE, timeout=60).stdout

    def call(tool, error=False, **params):
        req = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
               "params": {"name": tool, "arguments": params}}
        result = json.loads(cli("mcp", request=json.dumps(req) + "\n"))["result"]
        assert result["isError"] == error, result
        return result["content"][0]["text"]

    def strict(value):
        raise AssertionError(f"{value} is not JSON")

    def check(**params):
        return json.loads(call("check_export", **params), parse_constant=strict)

    def codes(report):
        assert report["total"] == len(report["findings"]), report
        return [f["code"] for f in report["findings"]]

    def ffmpeg(*args):
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", *args], check=True, timeout=60)

    # A fade up from black, a title over a gap and a fade out: all black the timeline explains.
    source = folder / "source.mp4"
    ffmpeg("-f", "lavfi", "-i", "testsrc=s=160x90:r=30:d=2", "-f", "lavfi", "-i", "sine=f=440:r=48000:d=2",
           "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", source)
    cli("new", "square")
    assert "no exported video" in call("check_export", error=True)
    cli("add", source)
    media = int(re.search(r"media (\d+)", call("look"))[1])
    cli("edit", json.dumps([
        {"do": "place", "media": media, "from": 0, "to": 1, "start": 0, "style": {"fade_in": 0.4}},
        {"do": "place", "media": media, "from": 0, "to": 1.5, "start": 1.5, "style": {"fade_out": 0.5}},
        {"do": "text", "text": "Later", "start": 1, "duration": 0.5}]))
    clean = Path(re.search(r"Saved (.*\.mp4)", call("export"))[1])
    report = check()
    assert report["file"] == clean.name and not codes(report), report
    assert report["timeline_frames"] == report["file_frames"] == 90
    assert report["has_sound"] and not report["project_changed_since"]
    assert -20 < report["loudness_lufs"] < -8 and report["true_peak_dbtp"] < -1, report

    # Copies with one thing wrong each.
    whole = clean.read_bytes()
    (exports / "short.mp4").write_bytes(whole[:len(whole) * 6 // 10])
    (exports / "junk.mp4").write_bytes(whole[:40])
    middle = bytearray(whole)
    for i in range(len(whole) // 2, len(whole) // 2 + 2000):
        middle[i] = middle[i] * 7 + 13 & 255
    (exports / "damaged.mp4").write_bytes(middle)
    picture = ["-c:a", "copy", "-c:v", "libx264", "-preset", "ultrafast", "-vf"]
    sound = ["-c:v", "copy", "-c:a", "aac", "-af"]
    copies = {
        "black.mp4": picture + ["drawbox=color=black:t=fill:enable='between(n,55,64)'"],
        "night.mp4": picture + ["lutyuv=y=16+(val-16)*0.12"],
        "loud.mp4": sound + ["volume=20dB"],
        "quiet.mp4": sound + ["volume=-20dB"],
        "silent.mp4": sound + ["volume=0"],
        "mute.mp4": ["-c:v", "copy", "-an"],
        "sound only.mp4": ["-vn", "-c:a", "copy"],
    }
    with ThreadPoolExecutor(3) as pool:
        list(pool.map(lambda c: ffmpeg("-i", clean, *c[1], exports / c[0]), copies.items()))
        names = ["short.mp4", "junk.mp4", "damaged.mp4", "gone.mp4", *copies]
        before = (project / ".red/project.json").read_bytes(), sorted(os.listdir(exports))
        found = dict(zip(names, pool.map(lambda n: check(file=n), names)))
    assert before == ((project / ".red/project.json").read_bytes(), sorted(os.listdir(exports)))
    expected = {
        "short.mp4": ["decode_errors", "wrong_length"], "junk.mp4": ["unreadable"], "gone.mp4": ["missing_file"],
        "damaged.mp4": ["decode_errors"], "black.mp4": ["unexpected_black"], "night.mp4": [],
        "loud.mp4": ["clipping", "too_loud"], "quiet.mp4": ["too_quiet"], "silent.mp4": ["silent"],
        "mute.mp4": ["silent"], "sound only.mp4": ["no_picture"],
    }
    for name, want in expected.items():
        got = codes(found[name])
        # What else a damaged stream shows depends on ffmpeg's version.
        assert (got[:1] == want if name == "damaged.mp4" else got == want), (name, found[name])
    black = found["black.mp4"]["findings"][0]
    assert (black["from"], black["to"]) == (55, 65), black
    assert found["silent.mp4"]["has_sound"] and not found["mute.mp4"]["has_sound"]
    assert found["silent.mp4"]["loudness_lufs"] is found["silent.mp4"]["true_peak_dbtp"] is None

    # Only plain names, and nothing a link leads to elsewhere.
    (exports / "link.mp4").symlink_to(source)
    (exports / "folder.mp4").mkdir()
    for name in ["../footage/source.mp4", "..", str(clean), "a\\b.mp4", "link.mp4", "folder.mp4"]:
        call("check_export", error=True, file=name)

    # The newest finished file is the default, and an export still being written is not one.
    now = clean.stat().st_mtime_ns
    for name, later in [("quiet.mp4", 60), ("junk.mp4", -60)]:
        os.utime(exports / name, ns=(now, now + later * 10**9))
    (exports / "next.mp4.part.mp4").write_bytes(b"")
    os.utime(exports / "next.mp4.part.mp4", ns=(now, now + 90 * 10**9))
    assert check()["file"] == "quiet.mp4"

    # An edit after the export leaves it out of date.
    cli("edit", json.dumps([{"do": "cut", "from": 2, "to": 2.5}]))
    stale = check(file=clean.name)
    assert "wrong_length" in codes(stale) and stale["project_changed_since"], stale
    assert "out of date" in stale["findings"][0]["detail"]
    call("undo")
    track = int(re.search(r"track (\d+) \"Main\"", call("look"))[1])
    cli("edit", json.dumps([{"do": "set_track", "track": track, "muted": True}]))
    assert not codes(check(file="mute.mp4"))
    print("Passed a clean export, damage, length, black, sound, file names and stale exports.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        evaluate(sys.argv[1], Path(temp))
