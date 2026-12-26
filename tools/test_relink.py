"""Reconnect a moved recording without changing trims, words or comments."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

from mcp_fixture import caller


def evaluate(red, folder):
    project = folder / "project"
    source = folder / "original.mp4"
    call = caller(red, project)

    def cli(command, *args, error=False):
        result = subprocess.run([red, command, project, *args], capture_output=True,
                                text=True, timeout=60)
        assert (result.returncode != 0) == error, result
        return result.stderr if error else result.stdout

    def video(name, size="160x90", duration=2, audio=True):
        sound = ["-f", "lavfi", "-i", "sine=frequency=440", "-c:a", "aac"] if audio else []
        subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i",
                        f"testsrc2=size={size}:rate=30", *sound, "-t", str(duration),
                        "-c:v", "libx264", name], check=True, timeout=20)
        return name

    cli("new", "square")
    media = int(cli("ingest", video(source)).split()[0])
    call("save_transcript", media=media, words=[{"text": "Hello", "from": 0.6, "to": 0.9}])
    cli("edit", json.dumps([{"do": "place", "media": media, "from": 0.5, "to": 1.5}] * 2))
    notes = project / ".red/talk.json"
    notes.write_text(json.dumps({"notes": [{"id": 1, "who": "you", "text": "Keep",
                                             "at": 5, "media": media, "src": 20}], "next_id": 2}))
    talk = notes.read_bytes()
    file = project / ".red/project.json"
    before = file.read_bytes()
    original = json.loads(cli("look"))
    cli("frame", "0.25", folder / "before.jpg")
    assert "already connected" in cli("relink", str(media), source, error=True)
    moved = source.rename(project / "new name.mp4")
    issues = json.loads(call("validate_edit"))
    assert sum(i["code"] == "missing_media" for i in issues["findings"]) == 2
    for reason, candidate in [("duration", video(folder / "short.mp4", duration=1)),
                              ("picture dimensions", video(folder / "large.mp4", size="320x180")),
                              ("audio", video(folder / "mute.mp4", audio=False))]:
        assert reason in cli("relink", str(media), candidate, error=True)
    cli("relink", "9999", moved, error=True)
    cli("relink", str(media), moved, "0", error=True)
    cli("relink", str(media), folder, error=True)
    cli("relink", str(media), source, error=True)
    assert file.read_bytes() == before
    cli("relink", str(media), moved)
    expected = json.loads(cli("look"))
    assert expected["media"][0]["path"] == expected["media"][0]["name"] == moved.name
    assert expected["tracks"] == original["tracks"]
    assert "missing_media" not in call("validate_edit")
    assert "Hello" in call("transcript") and "comment 1" in call("look")
    assert notes.read_bytes() == talk
    call("undo")
    assert json.loads(cli("look")) == original
    call("undo", redo=True)
    assert json.loads(cli("look")) == expected
    cli("frame", "0.25", folder / "after.jpg")
    assert (folder / "before.jpg").read_bytes() == (folder / "after.jpg").read_bytes()
    cli("export", folder / "finished.mp4")
    assert (folder / "finished.mp4").stat().st_size > 0
    print("Passed relink guards, two trims, imported words, comment, undo, redo, pixels and export.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        evaluate(sys.argv[1], Path(tmp))
