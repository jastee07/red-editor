"""Projects from older and newer versions, damaged ones, and saves killed half-way, against a
headless Red binary. Give an older Red as a second argument to also open what it really writes."""
import json
import random
import subprocess
import sys
import tempfile
import time
from pathlib import Path


def text(words, start):
    return {"do": "text", "start": start, "duration": 1, "text": words}


def run(red, *args, bad=False):
    done = subprocess.run([red, *map(str, args)], text=True, capture_output=True, timeout=15)
    assert (done.returncode != 0) == bad, (args, done.stdout, done.stderr)
    return done.stderr if bad else done.stdout


def edit(red, project, words, start):
    return run(red, "edit", project, json.dumps([text(words, start)]))


def calls(red, project, requests):
    """Sends (tool, arguments) pairs in one go. Each answer is (refused, text)."""
    lines = [json.dumps({"jsonrpc": "2.0", "id": i, "method": "tools/call",
                         "params": {"name": tool, "arguments": args}}) + "\n"
             for i, (tool, args) in enumerate(requests)]
    raw = subprocess.check_output([red, "mcp", str(project)], text=True, input="".join(lines), timeout=30)
    results = [json.loads(line)["result"] for line in raw.splitlines()]
    return [(r["isError"], r["content"][0]["text"]) for r in results]


def shown(red, project):
    tracks = json.loads(run(red, "look", project))["tracks"]
    return [c["text"] for t in tracks for c in t["clips"]]


def saved(project):
    return json.loads((project / ".red/project.json").read_text())


def check_history(red, project):
    """Every step can be undone and done again, and the edit ends up as it was."""
    p, before = saved(project), shown(red, project)
    for step in p["steps"]:
        assert (project / f".red/history/{step['id']}.json").exists(), f"step {step['id']} is gone"
    back, forward = p["at"] - 1, len(p["steps"]) - 1
    moves = [("undo", {})] * back + [("undo", {"redo": True})] * forward
    moves += [("undo", {})] * (len(p["steps"]) - p["at"])
    assert not any(refused for refused, _ in calls(red, project, moves))
    assert shown(red, project) == before
    assert saved(project)["revision"] == p["revision"] + len(moves)


def old_project(project):
    """As written before there was a `schema`, with one step undone."""
    def cut(*words):
        clips = [{"id": 5 + i, "start": 30 * i, "len": 30, "text": w, "look": "title"} for i, w in enumerate(words)]
        return {"format": "youtube", "media": [], "next_id": 5 + len(words), "tracks": [
            {"id": 1, "name": "Main", "kind": "video", "clips": []},
            {"id": 3, "name": "Text", "kind": "text", "clips": clips}]}
    (project / ".red/history").mkdir(parents=True)
    edits = [cut(), cut("One"), cut("One", "Two")]
    for i, e in enumerate(edits):
        (project / f".red/history/{i + 1}.json").write_text(json.dumps(e))
    steps = [{"id": i + 1, "who": "you", "what": f"Step {i + 1}"} for i in range(3)]
    (project / ".red/project.json").write_text(json.dumps(
        {"revision": 3, "edit": {**edits[1], "next_id": 7}, "steps": steps, "at": 2, "next_step": 4}))


def older(red, project):
    file = project / ".red/project.json"
    before = file.read_bytes()
    assert saved(project).get("schema", 0) < 9
    assert shown(red, project) == ["One"]
    assert not calls(red, project, [("look", {})])[0][0]
    assert file.read_bytes() == before, "opening rewrote the file"
    check_history(red, project)
    edit(red, project, "Three", 1)
    assert saved(project)["schema"] == 14 and shown(red, project) == ["One", "Three"]
    check_history(red, project)


def newer(red, project):
    run(red, "new", project)
    edit(red, project, "One", 0)
    file = project / ".red/project.json"
    file.write_text(json.dumps({**saved(project), "schema": 99, "mood": "blue"}))
    before = {f: f.read_bytes() for f in (project / ".red").rglob("*.json")}
    assert "newer Red" in edit_refused(red, project)
    assert "newer Red" in run(red, "recover", project, bad=True)
    run(red, "new", project)
    for refused, said in calls(red, project, [("look", {}), ("undo", {}), ("edit", {"summary": "x", "actions": [text("x", 5)]})]):
        assert refused and "newer Red" in said, said
    assert before == {f: f.read_bytes() for f in (project / ".red").rglob("*.json")}


def edit_refused(red, project):
    return run(red, "edit", project, json.dumps([text("x", 5)]), bad=True)


def damaged(red, project):
    run(red, "new", project)
    for i, words in enumerate(["One", "Two"]):
        edit(red, project, words, i)
    assert "nothing to recover" in run(red, "recover", project, bad=True)
    file = project / ".red/project.json"
    whole = saved(project)
    broken = file.read_bytes()[:-40]
    file.write_bytes(broken)
    assert "red recover" in edit_refused(red, project)
    assert file.read_bytes() == broken
    assert "damaged-1.json" in run(red, "recover", project)
    assert (project / ".red/project.damaged-1.json").read_bytes() == broken
    assert saved(project)["edit"] == whole["edit"] and saved(project)["steps"] == whole["steps"]
    assert saved(project)["revision"] > whole["revision"]
    check_history(red, project)
    file.unlink()
    assert "red recover" in run(red, "new", project, bad=True)
    run(red, "recover", project)
    assert shown(red, project) == ["One", "Two"]
    check_history(red, project)


def killed(red, project, rounds=30):
    """Stops Red at a random moment while it saves changes, undoes and changes again."""
    run(red, "new", project)
    dice = random.Random(8)
    for n in range(rounds):
        work = []
        for i in range(300):
            at = 2 * (n * 300 + i)
            work += [("edit", {"summary": "a", "actions": [text("a", at)]}), ("undo", {}),
                     ("edit", {"summary": "b", "actions": [text("b", at)]}), ("undo", {})]
        lines = "".join(json.dumps({"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                                    "params": {"name": t, "arguments": a}}) + "\n" for t, a in work)
        jobs = project / "jobs.txt"
        jobs.write_text(lines)
        with jobs.open() as given:
            p = subprocess.Popen([red, "mcp", str(project)], stdin=given, stdout=subprocess.DEVNULL)
            time.sleep(dice.uniform(0.01, 0.12))
            p.kill()
            p.wait()
        check_history(red, project)
        edit(red, project, "kept", 2 * n * 300 + 1)
    assert shown(red, project).count("kept") == rounds


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        red, folder = str(Path(sys.argv[1]).resolve()), Path(tmp)
        old_project(folder / "old")
        older(red, folder / "old")
        if len(sys.argv) > 2:
            was, project = str(Path(sys.argv[2]).resolve()), folder / "really old"
            run(was, "new", project)
            for i, words in enumerate(["One", "Two"]):
                edit(was, project, words, i)
            calls(was, project, [("undo", {})])
            older(red, project)
        newer(red, folder / "newer")
        damaged(red, folder / "damaged one")
        killed(red, folder / "killed")
