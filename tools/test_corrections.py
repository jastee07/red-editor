"""Check caption corrections across MCP sessions, recuts, subtitle export and undo."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile


def evaluate(red, folder):
    project = folder / "project"
    source = folder / "talk.mp4"

    def cli(verb, *args, request=None):
        return subprocess.check_output([red, verb, project, *args], input=request,
                                       text=True, timeout=30)

    def call(tool, error=False, **args):
        req = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
               "params": {"name": tool, "arguments": args}}
        reply = json.loads(cli("mcp", request=json.dumps(req) + "\n"))["result"]
        assert reply["isError"] == error, reply
        return reply["content"][0]["text"]

    def tracks():
        return json.loads(cli("look"))["tracks"]

    subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i",
                    "color=blue:s=96x96:r=30:d=4", "-f", "lavfi", "-i",
                    "anullsrc=r=48000:cl=mono:d=4", "-c:v", "libx264", "-c:a", "aac", source],
                   check=True)
    cli("new")
    media = int(cli("ingest", source).split()[0])
    words = [{"text": w, "from": i, "to": i + 0.9}
             for i, w in enumerate(["Hi", "there", "I'm", "Jon"])]
    call("save_transcript", media=media, words=words)
    call("edit", summary="Add two takes", actions=[{"do": "place", "media": media}] * 2)
    call("captions", words_per_caption=2)
    clip = tracks()[-1]["clips"][-1]["id"]
    call("edit", summary="Correct second name and trim opening", actions=[
        {"do": "set", "clip": clip, "text": "I'm John"},
        {"do": "cut", "from": 0, "to": 1}])
    prior = tracks()
    call("captions", words_per_caption=1)
    rebuilt = tracks()
    assert rebuilt[-1]["clips"][-1]["start"] == 150
    out = folder / "result.srt"
    cli("subtitles", out)
    assert out.read_text().count("I'm John") == 1 and "\nJon\n" in out.read_text()
    words[-1]["text"] = "Jane"
    call("save_transcript", media=media, words=words)
    assert "corrected caption" in call("captions", error=True)
    assert tracks() == rebuilt
    call("undo")
    assert tracks() == prior
    print("Passed repeat, recut, regroup, subtitle export, changed speech and undo.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        evaluate(sys.argv[1], Path(tmp))
