"""Compare saved cuts through a headless Red binary. Requires ffmpeg and ffprobe."""
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path


def smoke(red, folder):
    project = folder / "project"
    video = folder / "source.mp4"
    subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i",
                    "color=blue:s=320x240:d=6", "-f", "lavfi", "-i", "sine=d=6",
                    "-shortest", str(video)], check=True)
    subprocess.run([red, "new", project], check=True)
    subprocess.run([red, "add", project, video], check=True)

    def call(tool, error=False, **args):
        request = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                   "params": {"name": tool, "arguments": args}}
        raw = subprocess.check_output([red, "mcp", project], text=True,
                                      input=json.dumps(request) + "\n", timeout=15)
        result = json.loads(raw)["result"]
        assert result["isError"] == error, result
        return result["content"][0]["text"]

    def revision():
        return json.loads(call("validate_edit"))["revision"]

    def edit(*actions):
        call("edit", actions=list(actions), summary="Change", expected_revision=revision())

    def compare(**args):
        saved = (project / ".red" / "project.json").read_bytes()
        report = json.loads(call("compare_versions", **args))
        assert (project / ".red" / "project.json").read_bytes() == saved
        return report

    def kinds(report):
        return [c["kind"] for c in report["changes"]]

    listed = subprocess.check_output([red, "mcp", project], text=True, input=json.dumps(
        {"jsonrpc": "2.0", "id": 1, "method": "tools/list"}) + "\n", timeout=15)
    tool = next(t for t in json.loads(listed)["result"]["tools"] if t["name"] == "compare_versions")
    assert tool["inputSchema"]["required"] == ["from"]

    media = int(re.search(r"media (\d+)", call("look"))[1])
    call("save_transcript", media=media, words=[
        {"text": f"word{i}.", "from": i * 0.5, "to": i * 0.5 + 0.3} for i in range(12)])
    edit({"do": "place", "media": media})
    call("captions", expected_revision=revision())
    call("save_version", name="First cut", expected_revision=revision())

    same = compare(**{"from": "First cut"})
    assert same["changes"] == [] and same["total"] == 0
    assert same["revision"] == revision() and same["from"]["seconds"] == same["to"]["seconds"] == 6

    call("captions", expected_revision=revision())
    assert compare(**{"from": "First cut"})["changes"] == []

    edit({"do": "cut", "from": 1, "to": 2})
    now = compare(**{"from": "First cut"})
    assert now["to"]["seconds"] == 5 and "cut" not in now["to"]
    assert kinds(now) == ["trimmed", "split", "removed", "removed", "shifted"], now
    assert now["changes"][-1]["by"] == -1 and now["changes"][-1]["count"] == 8
    assert now["changes"][1]["before"]["source_from"] == 2

    call("captions", expected_revision=revision())
    assert kinds(compare(**{"from": "First cut"})) == kinds(now)

    call("save_version", name="Short", expected_revision=revision())
    edit({"do": "format", "format": "vertical"})
    two = compare(**{"from": "First cut", "to": "Short"})
    assert "revision" not in two and two["to"]["cut"] == "Short" and not two["format_changed"]
    assert compare(**{"from": "Short"})["format_changed"]
    back = compare(**{"from": "Short", "to": "First cut"})
    assert kinds(back).count("added") == 2 and "joined" in kinds(back)
    page = compare(**{"from": "First cut", "to": "Short", "offset": 4})
    assert page["total"] == 5 and page["changes"] == two["changes"][4:]

    assert "No cut named" in call("compare_versions", error=True, **{"from": "Nope"})
    call("compare_versions", error=True, **{"from": "a\nb"})
    call("compare_versions", error=True)
    source = video.read_bytes()
    current = revision()
    branch = {"from": "First cut", "keep_as": "Vertical"}
    call("branch_version", error=True, expected_revision=current - 1, **branch)
    call("branch_version", error=True, expected_revision=current,
         **{"from": "First cut", "keep_as": "Short"})
    assert revision() == current and "Vertical" not in call("list_versions")
    call("branch_version", expected_revision=current, **branch)
    assert revision() == current + 1
    assert compare(**{"from": "First cut"})["total"] == 0
    assert compare(**{"from": "Vertical"})["format_changed"]
    call("undo", expected_revision=revision())
    assert compare(**{"from": "Vertical"})["total"] == 0
    assert video.read_bytes() == source

    for saved in (project / ".red" / "versions").glob("*.json"):
        saved.write_text("{")
    assert "damaged" in call("compare_versions", error=True, **{"from": "Short"})
    return now


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        report = smoke(sys.argv[1], Path(tmp))
        if "-v" in sys.argv:
            print(json.dumps(report, indent=1))
