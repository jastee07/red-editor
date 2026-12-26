"""Check selectable captions, matching sidecars and repeat exports. Requires FFmpeg."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile


def evaluate(red, folder):
    project = folder / "My edit"
    exports = project / "exports"

    def cli(verb, *args, request=None, error=False, env=None):
        p = subprocess.run([red, verb, project, *args], text=True, capture_output=True,
                           input=request, timeout=120, env=env)
        assert (p.returncode != 0) == error, p
        return p.stderr if error else p.stdout

    cli("new", "square")
    assert "visible captions" in cli("package", error=True)
    cli("edit", json.dumps([
        {"do": "text", "text": "My title", "start": 0, "duration": 1},
        {"do": "text", "text": "Café & tea\nfor two", "look": "caption", "start": 1,
         "duration": 1}]))
    file = project / ".red/project.json"
    before = file.read_bytes()
    sentinel = exports / "My edit - package.txt"
    sentinel.write_text("keep")
    cli("package", error=True, env={"PATH": str(folder)})
    assert list(exports.iterdir()) == [sentinel]
    movie = Path(cli("package").splitlines()[-1])
    assert movie.parent == exports and movie.stem == "My edit - package 2"
    assert sentinel.read_text() == "keep"
    assert movie.with_suffix(".txt").read_text() == "Café & tea for two\n"
    for ext in (".srt", ".vtt"):
        reference = folder / ("original" + ext)
        cli("subtitles", reference)
        assert movie.with_suffix(ext).read_bytes() == reference.read_bytes()
    normal = folder / "default.mp4"
    cli("export", normal)

    def lit(path, at):
        data = subprocess.check_output([
            "ffmpeg", "-loglevel", "error", "-ss", str(at), "-i", path, "-frames:v", "1",
            "-vf", "scale=320:320,format=gray", "-f", "rawvideo", "-"], timeout=30)
        assert len(data) == 320 * 320
        return max(data) > 50

    assert lit(movie, 0.5) and not lit(movie, 1.5) and lit(normal, 1.5)
    original = {p: p.read_bytes() for p in exports.iterdir()}
    req = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
           "params": {"name": "export_package", "arguments": {}}}
    reply = json.loads(cli("mcp", request=json.dumps(req) + "\n"))["result"]
    assert not reply["isError"] and "package 3.mp4" in reply["content"][0]["text"], reply
    for ext in (".mp4", ".txt", ".srt", ".vtt"):
        assert (exports / ("My edit - package 3" + ext)).stat().st_size
    assert all(path.read_bytes() == data for path, data in original.items())
    assert file.read_bytes() == before
    print("Passed export cleanup, visible titles, separate captions, transcript and repeat packages.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        evaluate(Path(sys.argv[1]).resolve(), Path(folder))
