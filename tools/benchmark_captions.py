"""Compare caption generation time and exact output from two Red CLI builds."""
import hashlib
import json
from pathlib import Path
import statistics
import subprocess
import sys
import tempfile
import time


def measure(red, folder, count=3600):
    project = folder / "project"
    source = folder / "voice.wav"

    def cli(verb, *args, request=None):
        return subprocess.check_output([red, verb, project, *args], input=request,
                                       text=True, timeout=180)

    def call(tool, **args):
        request = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                   "params": {"name": tool, "arguments": args}}
        result = json.loads(cli("mcp", request=json.dumps(request) + "\n"))["result"]
        assert not result["isError"], result

    subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i",
                    f"anullsrc=r=8000:cl=mono:d={count}", source], check=True)
    cli("new")
    media = int(cli("ingest", source).split()[0])
    call("edit", summary="Place voice", actions=[{"do": "place", "media": media}])
    tracks = json.loads(cli("look"))["tracks"]
    for track in tracks:
        if track.get("music") and track["clips"]:
            call("edit", summary="Use as dialogue", actions=[
                {"do": "set_track", "track": track["id"], "music": False}])
    words = [{"text": f"word{i}", "from": i / 4, "to": (i + 1) / 4}
             for i in range(count * 4)]
    call("save_transcript", media=media, words=words)
    prior = json.loads(cli("look"))["tracks"]
    times = []
    for _ in range(3):
        start = time.perf_counter()
        call("captions", words_per_caption=4)
        times.append(time.perf_counter() - start)
        cues = json.loads(cli("look"))["tracks"][-1]["clips"]
        assert len(cues) == count, len(cues)
        for i, c in enumerate(cues):
            assert c["start"] == i * 30 and c["len"] == 30
            assert c["text"] == " ".join(w["text"] for w in words[i*4:i*4+4])
            del c["id"]
            assert not c.pop("caption_original", "")
        call("undo")
        assert json.loads(cli("look"))["tracks"] == prior
    digest = hashlib.sha256(json.dumps(cues, sort_keys=True).encode()).hexdigest()
    print(red, count, times, "median", statistics.median(times), digest, flush=True)
    return digest


if __name__ == "__main__":
    results = set()
    for binary in sys.argv[1:]:
        with tempfile.TemporaryDirectory() as tmp:
            results.add(measure(binary, Path(tmp)))
    assert len(results) == 1, "Caption output changed"
