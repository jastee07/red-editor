"""Exercise the recording workflow against the headless CLI with deterministic Whisper output."""
import array
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def evaluate(red, folder):
    project = folder / "project"
    env = dict(os.environ, PATH=str(folder) + os.pathsep + os.environ["PATH"],
               RED_WHISPER_MODEL=str(folder / "fixture"), FIXTURE=str(folder))

    def cli(verb, *args, request=None):
        return subprocess.check_output([red, verb, project, *args], text=True,
                                       input=request, env=env, timeout=30)

    def call(tool, error=False, **params):
        req = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
               "params": {"name": tool, "arguments": params}}
        result = json.loads(cli("mcp", request=json.dumps(req) + "\n"))["result"]
        assert result["isError"] == error, result
        return result["content"][0]["text"]

    def heard(words, start):
        return [{"text": word, "offsets": {"from": start + 160 * i,
                                           "to": start + 160 * i + 130}}
                for i, word in enumerate(words.split())]

    # No network, real model or speech needed. Require Red to prepare the WAV.
    stub = folder / "whisper-cli"
    stub.write_text("""#!/bin/sh
set -eu
while [ "$1" != "-of" ]; do shift; done
test -s "$2.wav"
cp "$FIXTURE/words.json" "$2.json"
echo "$2" >> "$FIXTURE/calls"
""")
    stub.chmod(0o700)
    cli("new")
    ids = []
    intro = "Today I will show you how"
    for index, words in enumerate([heard("Welcome", 0) + heard(intro, 1000),
                                   heard(intro + " to bake", 100)]):
        path = folder / f"camera {index}.mp4"
        subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i",
                        "color=red:s=160x90:r=30:d=1[a];color=blue:s=160x90:r=30:d=1[b];[a][b]concat=n=2:v=1:a=0",
                        "-f", "lavfi", "-i", f"sine=frequency={440*(index+1)}:sample_rate=48000", "-t", "2",
                        "-c:v", "libx264", "-c:a", "aac", path], check=True)
        (folder / "words.json").write_text(json.dumps({"transcription": words}))
        ids.append(int(cli("add", path).split()[0]))
        assert (folder / "calls").read_text().count("\n") == index + 1
        assert (project / f".red/cache/scenes-{ids[-1]}.json").exists()
        report = json.loads(call("analyze_media", media=ids[-1]))
        assert report["scene_seconds"] == [0, 1] and not report["warnings"], report
        assert report["words"] == len(words)
        assert report["keyframe_seconds"] == [0.5, 1.5], report
        assert report["pauses"] == ([{"from": 0.13, "to": 1}] if index == 0 else []), report
        assert json.loads(call("analyze_media", media=ids[-1])) == report
        matches = call("find_moments", query="Today I")
        assert f"media {ids[-1]} [" in matches, matches
        assert call("find_moments", query="Today I") == matches
        assert (folder / "calls").read_text().count("\n") == index + 1

    plan = json.loads(call("plan_first_cut", media_ids=ids))
    assert len(plan["restarts"]) == 1 and plan["restarts"][0]["words"] == intro
    assert [a["media"] for a in plan["actions"]] == ids
    call("edit", actions=plan["actions"], summary="First cut",
         expected_revision=plan["expected_revision"])
    transcript = call("transcript", words=True)
    revision = int(transcript.splitlines()[0].split()[1])
    assert len(transcript.splitlines()) == 10 and transcript.count("Today") == 1, transcript
    args = dict(first=2, last=3, expected_revision=revision)
    call("cut_words", error=True, quote="Wrong words", **args)
    call("cut_words", quote="Today I", **args)
    call("cut_words", error=True, quote="Today I", **args)
    edited = call("transcript", words=True)
    assert "Today" not in edited and "Welcome" in edited and "bake" in edited, edited
    report = json.loads(call("validate_edit"))
    assert not report["findings"], report
    call("undo", expected_revision=report["revision"])
    assert call("transcript", words=True).splitlines()[1:] == transcript.splitlines()[1:]
    assert (folder / "calls").read_text().count("\n") == 2
    output = folder / "draft.mp4"
    cli("export", output)
    frames = subprocess.check_output(["ffprobe", "-v", "error", "-select_streams", "v:0",
                                      "-count_frames", "-show_entries", "stream=nb_read_frames",
                                      "-of", "csv=p=0", output], text=True)
    assert int(frames.strip()) == round(plan["duration"] * 30), frames
    info = path.stat()
    os.utime(path, ns=(info.st_atime_ns, info.st_mtime_ns + 2_000_000_000))
    cli("analyze", str(ids[-1]))
    assert (folder / "calls").read_text().count("\n") == 3
    # A second brief uses the same two recordings in reverse narrative order.
    current = json.loads(call("validate_edit"))
    call("undo", expected_revision=current["revision"])
    def supply(media, lines):
        call("save_transcript", media=media, words=[
            {"text": quote, "from": start, "to": end} for quote, start, end in lines])
    supply(ids[0], [("Um, the bread rises...", 0, 0.6),
                    ("Yeast makes gas", 0.75, 1.0),
                    ("because it eats sugar.", 1.6, 1.95)])
    supply(ids[1], [("Why does bread rise?", 0.1, 1.0),
                    ("The bread is ready!", 1.1, 1.9)])
    brief = dict(media_ids=ids, brief="Explain how yeast makes bread rise", sections=[
        dict(purpose="Hook", keywords="bread", seconds=1),
        dict(purpose="Explain the process", keywords="yeast sugar", seconds=1.2)])
    original = call("look")
    story = json.loads(call("plan_story", **brief))
    assert story["outline"][0]["choices"][0]["quote"] == "Why does bread rise?", story
    assert [a["media"] for a in story["actions"]] == ids[::-1]
    assert story["checks"]["total"] == 0
    explanation = story["outline"][1]["choices"][0]
    assert explanation["from"] <= 0.75 and explanation["to"] >= 1.95
    assert abs(story["duration"] - story["target_seconds"]) < 0.35
    brief["sections"][0]["pick"] = 2
    alternate = json.loads(call("plan_story", **brief))
    assert alternate["actions"][0] != story["actions"][0]
    brief["sections"][1]["keywords"] = "chocolate"
    missing = json.loads(call("plan_story", **brief))
    assert not missing["actions"] and missing["warnings"]
    assert call("look") == original
    call("edit", actions=story["actions"], summary="Question then answer",
         expected_revision=story["expected_revision"])
    # Audition a source range even after making the draft. Cache the take
    # separately so returning to the draft never remixes an hour-long edit.
    revision = json.loads(call("validate_edit"))["revision"]
    draft_file = project / ".red/project.json"
    saved = draft_file.read_bytes()
    draft_mix = Path(cli("mix").strip())
    for section in story["outline"]:
        for choice in section["choices"]:
            source = {"revision": revision, "media": choice["media"],
                      "from": choice["from_frame"], "to": choice["to_frame"]}
            assert source["from"] == round(choice["from"]*30)
            assert source["to"] == round(choice["to"]*30)
            path = cli("mix", "source", json.dumps(source)).strip()
            raw = subprocess.check_output(["ffmpeg", "-loglevel", "error", "-i", path,
                                           "-ac", "1", "-f", "s16le", "-"], timeout=30)
            pcm = array.array("h", raw)
            if sys.byteorder != "little":
                pcm.byteswap()
            assert len(pcm) == (source["to"] - source["from"]) * 1600
            tone = sum(x < 0 <= y for x, y in zip(pcm, pcm[1:])) * 48000 / len(pcm)
            assert abs(tone - 440*(ids.index(source["media"])+1)) < 12, tone
            assert draft_mix.exists() and draft_file.read_bytes() == saved
    assert not list((project / "exports").glob("*.mp4"))
    final = call("transcript", words=True)
    assert final.index("Why") < final.index("Yeast") and "Um," not in final
    call("undo", expected_revision=json.loads(call("validate_edit"))["revision"])
    assert json.loads(call("validate_edit"))["findings"][0]["code"] == "empty_timeline"
    stale = subprocess.run([red, "mix", project, "source", json.dumps(source)],
                           capture_output=True, text=True, timeout=30)
    assert stale.returncode and "unavailable" in stale.stderr
    print("Passed source audio, playback bounds, draft cache and stale review guards.")
    print("Passed hook comparison, missing coverage, story order and undo.")
    print("Passed import, scene boundaries, cache reuse, multi-take edit, quote guards, undo, exported frame count and invalidation.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        evaluate(sys.argv[1], Path(temp))
