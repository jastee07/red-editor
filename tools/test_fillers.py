"""Find fillers on a timeline with the headless CLI, cut one as listed, and undo. Requires ffmpeg."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile


def evaluate(red, folder):
    project = folder / "project"
    video = folder / "talk.mp4"
    subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i", "color=blue:s=160x90:r=30:d=12",
                    "-f", "lavfi", "-i", "anullsrc=r=48000:cl=mono", "-t", "12",
                    "-c:v", "libx264", "-c:a", "aac", video], check=True)
    subprocess.run([red, "new", project], check=True, stdout=subprocess.DEVNULL)

    def call(tool, error=False, **args):
        request = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                   "params": {"name": tool, "arguments": args}}
        raw = subprocess.check_output([red, "mcp", project], text=True,
                                      input=json.dumps(request) + "\n", timeout=15)
        result = json.loads(raw)["result"]
        assert result["isError"] == error, result
        return result["content"][0]["text"]

    def say(text):
        return [{"text": word, "from": round(i * 0.3, 2), "to": round(i * 0.3 + 0.25, 2)}
                for i, word in enumerate(text.split())]

    def find(**args):
        return json.loads(call("find_fillers", **args))

    def cut(item, revision, **args):
        return call("cut_words", first=item["first"], last=item["last"], quote=item["quote"],
                    expected_revision=revision, **args)

    def heard():
        return [line.split(" ", 2) for line in call("transcript", words=True).splitlines()[1:]]

    subprocess.run([red, "add", project, video], check=True, stdout=subprocess.DEVNULL)
    listing = subprocess.check_output([red, "mcp", project], text=True, timeout=15, input=json.dumps(
        {"jsonrpc": "2.0", "id": 1, "method": "tools/list"}) + "\n")
    assert "find_fillers" in [t["name"] for t in json.loads(listing)["result"]["tools"]]
    media = int(call("look").split("media ")[1].split()[0])

    # The same clean sentence twice from one recording is a choice, not a slip.
    call("save_transcript", media=media, words=say("I like how the red car turns here."))
    place = {"do": "place", "media": media, "from": 0, "to": 2.4}
    call("edit", summary="Twice", actions=[place, place])
    assert find()["items"] == [], find()
    call("undo")

    call("edit", summary="Talk", actions=[{"do": "place", "media": media}])
    call("save_transcript", media=media, words=say(
        "Um, today I will show you. Today I will show you how the the car is, like, fast."))
    before = call("look")
    found = find()
    assert [(i["kind"], i["first"], i["last"], i["quote"]) for i in found["items"]] == [
        ("filler", 1, 1, "Um,"),
        ("repeated_sentence", 2, 6, "today I will show you."),
        ("repeated_word", 13, 13, "the"),
        ("maybe_filler", 17, 17, "like,")], found
    assert found["total"] == 4 and "again" in found["note"]
    assert found["items"][1]["again"]["quote"].startswith("Today I will show you how")
    assert found["items"][1]["again"]["from"] == 1.8
    assert len(find(offset=3)["items"]) == 1 and find(offset=9)["total"] == 4
    assert call("look") == before

    # The player mixes a proposed cut without saving it. Once applied, the
    # saved timeline should use the same cached audio.
    project_file = project / ".red" / "project.json"
    original = project_file.read_bytes()
    item = found["items"][0]
    pending = {k: item[k] for k in ("first", "last", "quote")}
    pending["expected_revision"] = found["revision"]
    mix_cmd = [red, "mix", project]
    preview = Path(subprocess.check_output([*mix_cmd, json.dumps(pending)], text=True, timeout=30).strip())
    assert preview.is_file() and project_file.read_bytes() == original
    cut(item, found["revision"])
    assert Path(subprocess.check_output(mix_cmd, text=True, timeout=30).strip()) == preview
    stale = subprocess.run([*mix_cmd, json.dumps(pending)], text=True, capture_output=True, timeout=30)
    assert stale.returncode != 0 and "changed from revision" in stale.stderr, stale
    call("undo")
    found = find()

    # Work through the list, asking again after each cut. What was cut is what was listed.
    words = heard()
    first = found
    cuts = 0
    while found["items"]:
        item = found["items"][0]
        now = heard()
        assert " ".join(w[2] for w in now[item["first"] - 1:item["last"]]) == item["quote"]
        cut(item, found["revision"])
        assert [w[2] for w in heard()] == [w[2] for w in now[:item["first"] - 1] + now[item["last"]:]]
        cut(item, found["revision"], error=True)
        found = find()
        cuts += 1
    assert cuts == 4 and " ".join(w[2] for w in heard()) == "Today I will show you how the car is, fast."
    for _ in range(cuts):
        call("undo")
    assert heard() == words and find()["items"] == first["items"]
    call("find_fillers", error=True, media=media)
    print("Passed kinds, evidence, reused footage, paging, cutting each item as listed, stale lists and undo.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        evaluate(sys.argv[1], Path(temp))
