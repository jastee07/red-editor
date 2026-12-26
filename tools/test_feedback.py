"""Apply one note from a saved conversation and check the rest of the edit."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

from mcp_fixture import caller


def evaluate(red, folder, events=None):
    fixture = json.loads((Path(__file__).parent / "fixtures/feedback.json").read_text())
    project = folder / "project"

    def cli(verb, *args):
        return subprocess.check_output([red, verb, project, *args], text=True, timeout=15)

    cli("new")
    cli("edit", json.dumps([{"do": "text", "start": 2 * i, "duration": 1, "text": title}
                            for i, title in enumerate(fixture["titles"])]))
    talk = project / ".red/talk.json"
    talk.write_text(json.dumps({"notes": fixture["notes"], "next_id": 3}))
    call = caller(red, project, events)
    overview = call("look")
    assert "comment 1 at 2.5" in overview and "comment 2 at 4.5" in overview
    before = json.loads(cli("look"))
    target = next(c for t in before["tracks"] for c in t["clips"]
                  if c.get("text") == fixture["titles"][1])
    revision = json.loads(call("validate_edit"))["revision"]
    args = dict(expected_revision=revision, summary="Correct the middle title",
                actions=[{"do": "set", "clip": target["id"], "text": fixture["replacement"]}])
    assert json.loads(call("plan_edit", **args))["ready_to_apply"]
    assert json.loads(cli("look")) == before
    call("edit", **args)
    target["text"] = fixture["replacement"]
    # Compare the entire edit including all other clips, tracks and settings.
    assert json.loads(cli("look")) == before
    call("answer_comment", comment=1, text="Corrected the spelling.")
    notes = json.loads(talk.read_text())["notes"]
    assert notes[0]["done"] and not notes[1].get("done", False)
    assert notes[1]["text"] == fixture["notes"][1]["text"]
    assert len(notes) == 3 and notes[2]["about"] == 1 and notes[2]["who"] == "editor"
    after = call("look")
    assert "comment 1 at" not in after and "comment 2 at 4.5" in after
    assert json.loads(cli("look")) == before
    call("undo")
    target["text"] = fixture["titles"][1]
    assert json.loads(cli("look")) == before
    print("Passed targeted feedback, unrelated edit preservation, reply routing and undo.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        evaluate(sys.argv[1], Path(tmp))
