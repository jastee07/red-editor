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


def pcm_bytes(path):
    return subprocess.check_output(
        ["ffmpeg", "-loglevel", "error", "-i", path, "-map", "0:a", "-ac", "2",
         "-ar", "48000", "-f", "s16le", "-"], timeout=60)


def click_at(data, sample):
    """Abrupt step on a stereo s16 frame, matching the core click test."""
    frame = 4
    if sample < 2 or sample + 1 >= len(data) // frame:
        return False

    def pcm16(i):
        raw = data[i] + 256 * data[i + 1]
        return raw - 65536 if raw >= 32768 else raw

    start = sample * frame
    for i in (start, start + 2):
        left, right = pcm16(i - frame), pcm16(i)
        jump = abs(left - right)
        if jump > 8192 and jump > 4 * abs(left - pcm16(i - 2 * frame)) and jump > 4 * abs(right - pcm16(i + frame)):
            return True
    return False


def evaluate_crossfade(red, folder):
    project = folder / "crossfade"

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

    talk = folder / "jump.wav"
    ffmpeg("-f", "lavfi", "-i",
           "aevalsrc=if(lt(t\\,2)\\,0.4*sin(2*PI*440*t)\\,0.4*sin(2*PI*880*t)):s=48000:d=6",
           talk)
    cli("new", "square")
    media = int(cli("ingest", talk).split()[0])
    cli("edit", json.dumps([
        {"do": "place", "media": media, "from": 0.5, "to": 2.0},
        {"do": "place", "media": media, "from": 3.0, "to": 4.5},
    ]))
    look = json.loads(cli("look"))
    clips = [c for t in look["tracks"] for c in t["clips"] if c.get("media") == media]
    left, right = clips[0]["id"], clips[1]["id"]
    hard = pcm_bytes(cli("mix"))
    assert abs(len(hard) // 4 - 3 * 48000) <= 2
    revision = json.loads((project / ".red/project.json").read_text())["revision"]
    call("edit", actions=[{"do": "set", "clip": left, "style": {"crossfade": 0.4}}],
         summary="Crossfade the join", expected_revision=revision)
    faded = pcm_bytes(cli("mix"))
    assert abs(len(faded) // 4 - 3 * 48000) <= 2
    join = int(1.5 * 48000)
    assert not click_at(faded, join) and not click_at(faded, join - 1) and not click_at(faded, join + 1)
    mid = array.array("h")
    mid.frombytes(faded[join * 4:join * 4 + 4])
    assert abs(mid[0]) > 200
    call("undo", expected_revision=json.loads((project / ".red/project.json").read_text())["revision"])
    restored = json.loads((project / ".red/project.json").read_text())
    restored_clips = [c for t in restored["edit"]["tracks"] for c in t["clips"] if c.get("media") == media]
    assert restored_clips[0].get("crossfade", 0) == 0
    # A clip that starts at the file origin has no earlier handle, and the
    # outgoing clip that ends at the file origin has no later handle.
    cli("edit", json.dumps([
        {"do": "remove", "clip": left},
        {"do": "remove", "clip": right},
        {"do": "place", "media": media, "from": 4.5, "to": 6.0},
        {"do": "place", "media": media, "from": 0.0, "to": 1.5},
    ]))
    look = json.loads(cli("look"))
    clips = [c for t in look["tracks"] for c in t["clips"] if c.get("media") == media]
    revision = json.loads((project / ".red/project.json").read_text())["revision"]
    call("edit", actions=[{"do": "set", "clip": clips[0]["id"], "style": {"crossfade": 0.5}}],
         summary="Clamp a crossfade", expected_revision=revision)
    clamped = pcm_bytes(cli("mix"))
    assert abs(len(clamped) // 4 - 3 * 48000) <= 2
    print("Passed crossfade length, equal-power join, handle clamp and undo.")


def evaluate_ducking(red, folder):
    def ffmpeg(*args):
        return subprocess.check_output(["ffmpeg", "-loglevel", "error", *args], timeout=60)

    def samples(path, af=None):
        args = ["-i", path, "-map", "0:a"]
        if af:
            args += ["-af", af]
        args += ["-ac", "1", "-ar", "48000", "-f", "s16le", "-"]
        pcm = array.array("h", ffmpeg(*args))
        if sys.byteorder != "little":
            pcm.byteswap()
        return pcm

    def music_band(path):
        return samples(path, "bandpass=f=220:width_type=h:w=30")

    def rms(pcm, start, end):
        block = pcm[round(48000 * start):round(48000 * end)]
        return math.sqrt(sum(x * x for x in block) / len(block))

    music = folder / "bed.wav"
    ffmpeg("-f", "lavfi", "-i", "sine=frequency=220:sample_rate=48000:duration=4", music)
    speech = folder / "speech.wav"
    ffmpeg("-f", "lavfi", "-i",
           "aevalsrc=if(between(t\\,1\\,2)\\,0.3*sin(2*PI*440*t)\\,0):s=48000:d=4", speech)
    thump = folder / "thump.wav"
    ffmpeg("-f", "lavfi", "-i",
           "aevalsrc=if(between(t\\,1\\,2)\\,0.3*sin(2*PI*60*t)\\,0):s=48000:d=4", thump)
    held = folder / "held.wav"
    ffmpeg("-f", "lavfi", "-i", "aevalsrc=0.04*sin(2*PI*440*t):s=48000:d=4", held)

    def mix_with(name, voice, words=None):
        project = folder / name

        def cli(verb, *args, request=None):
            return subprocess.check_output([red, verb, project, *args], input=request,
                                           text=True, timeout=90).strip()

        def call(tool, **args):
            req = {"jsonrpc": "2.0", "method": "tools/call", "id": 1,
                   "params": {"name": tool, "arguments": args}}
            reply = json.loads(cli("mcp", request=json.dumps(req) + "\n"))["result"]
            assert not reply["isError"], reply
            return reply["content"][0]["text"]

        cli("new", "square")
        ids = [int(cli("ingest", path).split()[0]) for path in (voice, music)]
        cli("edit", json.dumps([{"do": "add_track", "name": "Voice", "kind": "audio"}]))
        look = json.loads(cli("look"))
        voice_track = next(t["id"] for t in look["tracks"] if t["name"] == "Voice")
        cli("edit", json.dumps([
            {"do": "place", "media": ids[0], "track": voice_track},
            {"do": "place", "media": ids[1]},
        ]))
        mixed = cli("mix")
        before = music_band(mixed)
        if words is not None:
            call("save_transcript", media=ids[0], words=words)
            mixed = cli("mix")
        return before, music_band(mixed)

    _, speech_mix = mix_with("speech", speech)
    _, thump_mix = mix_with("thump", thump)
    # Speech-band energy ducks the music; a 60 Hz thump should not.
    assert rms(speech_mix, 1.2, 1.8) < rms(thump_mix, 1.2, 1.8) * 0.8
    # Outside the burst both mixes are music alone.
    assert abs(rms(speech_mix, 0.3, 0.8) - rms(thump_mix, 0.3, 0.8)) < rms(speech_mix, 0.3, 0.8) * 0.08

    ungated, gated = mix_with("gated", held, [{"text": "hello", "from": 1.0, "to": 2.0}])
    # The spoken second still ducks; the later gap leaves the music up.
    assert rms(gated, 1.2, 1.8) < rms(gated, 2.6, 3.2) * 0.9
    assert rms(ungated, 2.6, 3.2) < rms(gated, 2.6, 3.2) * 0.95
    print("Passed speech-band ducking, ignored thumps and transcript gaps.")


if __name__ == "__main__":
    red = sys.argv[1]
    with tempfile.TemporaryDirectory() as tmp:
        evaluate(red, Path(tmp))
    with tempfile.TemporaryDirectory() as tmp:
        evaluate_crossfade(red, Path(tmp))
    with tempfile.TemporaryDirectory() as tmp:
        evaluate_ducking(red, Path(tmp))
