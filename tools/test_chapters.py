"""Verify draft chapters against a real export. Requires FFmpeg."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile


def evaluate(red, folder):
    project = folder / "project"

    def cli(verb, *args, request=None):
        return subprocess.check_output([red, verb, project, *args], text=True,
                                       input=request, timeout=180)

    cli("new", "square")
    titles = [{"do": "text", "start": at, "duration": 1, "text": title}
              for at, title in [(0, "Welcome"), (10, "Prepare"), (20, "Bake")]]
    titles.append({"do": "text", "start": 30, "duration": 1, "text": "End", "look": "label"})
    cli("edit", json.dumps(titles))
    assert cli("chapters").strip().endswith("00:20 Bake")
    bake = next(c for t in json.loads(cli("look"))["tracks"]
                for c in t["clips"] if c.get("text") == "Bake")
    cli("edit", json.dumps([{"do": "move", "clip": bake["id"], "start": 21}]))
    file = project / ".red/project.json"
    before = file.read_bytes()
    lines = cli("chapters").strip()
    assert lines == "00:00 Welcome\n00:10 Prepare\n00:21 Bake", lines
    request = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
               "params": {"name": "chapters", "arguments": {}}}
    result = json.loads(cli("mcp", request=json.dumps(request) + "\n"))["result"]
    assert not result["isError"] and result["content"][0]["text"] == lines, result
    assert file.read_bytes() == before

    movie = folder / "cut.mp4"
    cli("export", movie)

    def visible(at):
        pixels = subprocess.check_output([
            "ffmpeg", "-loglevel", "error", "-ss", str(at), "-i", movie,
            "-frames:v", "1", "-vf", "scale=320:320,format=gray",
            "-f", "rawvideo", "-"], timeout=20)
        assert len(pixels) == 320 * 320
        return max(pixels) > 50

    for line in lines.splitlines():
        minutes, seconds = map(int, line.split()[0].split(":"))
        at = 60 * minutes + seconds
        if at:
            assert not visible(at - 0.5), line
        assert visible(at + 0.5), line
    print("Passed chapter updates, read-only CLI and MCP, and exported title timing.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        evaluate(sys.argv[1], Path(folder))
