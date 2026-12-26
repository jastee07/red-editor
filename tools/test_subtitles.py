"""Exercise subtitle import, export and undo with a real project."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile


def evaluate(red, folder):
    project = folder / "project"

    def cli(verb, *args, request=None, error=False):
        result = subprocess.run([red, verb, project, *args], input=request,
                                capture_output=True, text=True, timeout=30)
        assert (result.returncode != 0) == error, result
        return result.stdout

    cli("new")
    cli("edit", json.dumps([{"do": "text", "start": 0, "duration": 1, "text": "Title"}]))
    tracks = json.loads(cli("look"))["tracks"]
    srt = folder / "source file.srt"
    cue = "1\n00:00:00,033 --> 00:00:01,067\nCafé &amp; tea\n東京\n\n"
    srt.write_text(cue + "2\n00:00:20,000 --> 00:00:19,000\nBad\n")
    file = project / ".red/project.json"
    before = file.read_bytes()
    cli("import-subtitles", srt, error=True)
    assert file.read_bytes() == before
    srt.write_text(cue)
    vtt = folder / "converted.vtt"
    for source, dest in [(srt, vtt), (vtt, folder / "result.srt")]:
        cli("import-subtitles", source)
        current = json.loads(cli("look"))["tracks"]
        assert current[:-1] == tracks
        assert current[-1]["clips"][0]["text"] == "Café & tea\n東京"
        cli("subtitles", dest)
        req = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
               "params": {"name": "undo", "arguments": {}}}
        reply = json.loads(cli("mcp", request=json.dumps(req) + "\n"))
        assert not reply["result"]["isError"], reply
        assert json.loads(cli("look"))["tracks"] == tracks
    assert (folder / "result.srt").read_text() == cue
    print("Passed subtitle round trip, failed import and undo.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        evaluate(sys.argv[1], Path(tmp))
