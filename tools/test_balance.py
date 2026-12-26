"""Test timeline audio checks, gain changes and lookahead with real FFmpeg."""
import array
import json
import math
from pathlib import Path
import subprocess
import sys
import tempfile


def evaluate(red, folder):
    project = folder / "project"

    def cli(verb, *args, request=None):
        return subprocess.check_output([red, verb, project, *args], input=request,
                                       text=True, timeout=90).strip()

    def ffmpeg(*args):
        return subprocess.check_output(["ffmpeg", "-loglevel", "error", *args], timeout=60)

    def call(name, **args):
        req = {"jsonrpc": "2.0", "method": "tools/call", "id": 1,
               "params": {"name": name, "arguments": args}}
        reply = json.loads(cli("mcp", request=json.dumps(req) + "\n"))["result"]
        assert not reply["isError"], reply
        return reply["content"][0]["text"]

    def meter(at, seconds=1):
        return json.loads(call("check_audio", **{"from": at, "seconds": seconds}))

    def samples(path):
        pcm = array.array("h", ffmpeg("-i", path, "-map", "0:a", "-ac", "1",
                                     "-ar", "48000", "-f", "s16le", "-"))
        if sys.byteorder != "little":
            pcm.byteswap()
        return pcm

    def rms(pcm, start, end):
        block = pcm[round(48000*start):round(48000*end)]
        return math.sqrt(sum(x*x for x in block) / len(block))

    video, music = folder / "takes.mkv", folder / "bed.wav"
    ffmpeg("-f", "lavfi", "-i", "color=blue:s=96x96:r=30:d=3", "-f", "lavfi", "-i",
           "aevalsrc=if(lt(t\\,1)\\,0\\,if(lt(t\\,2)\\,0.08*sin(2*PI*440*t)\\,0.32*sin(2*PI*660*t))):s=48000:d=3",
           "-c:v", "libx264", "-c:a", "pcm_s16le", video)
    ffmpeg("-f", "lavfi", "-i", "sine=frequency=220:sample_rate=48000:duration=3", music)
    cli("new", "square")
    take, bed = [int(cli("ingest", path).split()[0]) for path in (video, music)]
    cli("edit", json.dumps([{"do": "place", "media": take, "from": i, "to": i+1}
                            for i in range(3)] + [{"do": "place", "media": bed}]))
    file = project / ".red/project.json"
    original = file.read_bytes()
    silent, quiet, loud = [meter(i) for i in range(3)]
    assert not silent.get("suggested_volume") and not silent["voice"].get("lufs"), silent
    assert quiet["suggested_volume"] > 100 > loud["suggested_volume"], (quiet, loud)
    assert abs(loud["voice"]["lufs"] - quiet["voice"]["lufs"] - 12) < 1
    assert abs(loud["music"]["lufs"] - quiet["music"]["lufs"]) < 0.5
    assert not meter(1, 2).get("suggested_volume")
    assert file.read_bytes() == original
    actions = [{"do": "set", "clip": r["voice_clip"], "style": {"volume": r["suggested_volume"]}}
               for r in (quiet, loud)]
    call("edit", actions=actions, summary="Match voice levels", expected_revision=quiet["revision"])
    matched = meter(1)
    assert abs(matched["voice"]["lufs"] - meter(2)["voice"]["lufs"]) < 0.5
    before = samples(cli("mix"))
    call("edit", actions=[{"do": "duck", "lookahead_ms": 25}],
         summary="Duck before speech", expected_revision=matched["revision"])
    preview = samples(cli("mix"))
    assert len(preview) == len(before) == 144000
    assert rms(preview, 0.99, 1) < rms(before, 0.99, 1) * 0.95
    movie = folder / "mix.mp4"
    cli("export", movie)
    exported = samples(movie)
    assert abs(len(exported) - len(preview)) <= 1024
    for pcm in (preview, exported):
        assert rms(pcm, 0.99, 1) < rms(pcm, 0.6, 0.9) * 0.95
        assert abs(20 * math.log10(rms(pcm, 1.2, 1.8) / rms(pcm, 2.2, 2.8))) < 2
    for _ in range(2):
        call("undo", expected_revision=meter(1)["revision"])
    assert json.loads(file.read_bytes())["edit"] == json.loads(original)["edit"]
    print("Passed stem levels, silence, gain matching, lookahead, preview/export and undo.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        evaluate(sys.argv[1], Path(tmp))
