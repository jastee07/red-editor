"""Prototype compact undo on a disposable project. Never reads a user's project.

Compare the bytes of Red's real snapshots with a full checkpoint and reversible
track splices. Peak memory covers Python replay allocations only, not the app.
"""
import argparse
import json
from pathlib import Path
import tempfile
import tracemalloc

from test_recovery import calls, check_history, run, saved, text


def splice(old, new):
    """Keep a common prefix and a suffix that only moved in time."""
    limit = min(len(old), len(new))
    first = 0
    while first < limit and old[first] == new[first]:
        first += 1
    shift = new[-1]["start"] - old[-1]["start"] if first < limit else 0
    tail = 0
    while tail < limit - first:
        a, b = old[-1 - tail], new[-1 - tail]
        if dict(a, start=a["start"] + shift) != b:
            break
        tail += 1
    return [first, old[first:len(old)-tail], new[first:len(new)-tail], shift if tail else 0]


def between(old, new):
    if [t["id"] for t in old["tracks"]] != [t["id"] for t in new["tracks"]]:
        return {"replace": [old, new]}
    fields = {k: [v, new[k]] for k, v in old.items() if k != "tracks" and new[k] != v}
    tracks = []
    for i, (a, b) in enumerate(zip(old["tracks"], new["tracks"])):
        if a == b:
            continue
        if any(a[k] != b[k] for k in a if k != "clips"):
            return {"replace": [old, new]}
        tracks.append([i, *splice(a["clips"], b["clips"])])
    return {"fields": fields, "tracks": tracks}


def apply(state, patch, undo):
    if "replace" in patch:
        return patch["replace"][int(not undo)]
    for key, values in patch["fields"].items():
        assert state[key] == values[int(undo)]
        state[key] = values[int(not undo)]
    for index, first, removed, added, shift in patch["tracks"]:
        if undo:
            removed, added, shift = added, removed, -shift
        clips = state["tracks"][index]["clips"]
        assert clips[first:first + len(removed)] == removed
        clips[first:first + len(removed)] = added
        if shift:
            for i in range(first + len(added), len(clips)):
                clips[i]["start"] += shift
    return state


def make_history(red, project, count, rounds):
    run(red, "new", project)
    run(red, "edit", project, json.dumps([text(f"Title {i}", i) for i in range(count)]))
    # Alternate human and agent actions. Group a split with a title change,
    # then remove a fifth of a second across the join and shift the entire tail.
    for i in range(rounds):
        state = saved(project)
        clip = state["edit"]["tracks"][2]["clips"][i*2]
        start = clip["start"] / 30
        batch = [{"do": "split", "clip": clip["id"], "at": start + 0.5},
                 {"do": "set", "clip": clip["id"], "text": f"Take {i}"}]
        args = dict(actions=batch, summary="Split and rename", expected_revision=state["revision"])
        [(error, message)] = calls(red, project, [("edit", args)])
        assert not error, message
        if i == 0:
            snapshot = saved(project)
            assert calls(red, project, [("edit", args)])[0][0]
            assert saved(project) == snapshot
        run(red, "edit", project, json.dumps([{"do": "cut", "from": start + 0.4, "to": start + 0.6}]))
    # Walk the real undo stack too. Red keeps its highest issued ID on undo.
    check_history(red, project)
    return [project / f".red/history/{step['id']}.json" for step in saved(project)["steps"][1:]]


def benchmark(files):
    patches = []
    last = json.loads(files[0].read_bytes())
    for path in files[1:]:
        current = json.loads(path.read_bytes())
        patches.append(json.dumps(between(last, current), separators=(",", ":")).encode())
        last = current

    def replay(compact, verify=False):
        state = json.loads(files[-1].read_bytes())
        for undo in (True, False):
            for i in (reversed(range(len(patches))) if undo else range(len(patches))):
                target = files[i if undo else i+1]
                if compact:
                    state = apply(state, json.loads(patches[i]), undo)
                else:
                    state = json.loads(target.read_bytes())
                if verify:
                    assert state == json.loads(target.read_bytes()), (target, undo)

    replay(True, verify=True)
    result = {"steps": len(files), "snapshot_bytes": sum(p.stat().st_size for p in files),
              "compact_bytes": files[0].stat().st_size + sum(map(len, patches))}
    for compact, label in [(False, "snapshot"), (True, "compact")]:
        tracemalloc.start()
        replay(compact)
        result[label + "_replay_peak_bytes"] = tracemalloc.get_traced_memory()[1]
        tracemalloc.stop()
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("red")
    parser.add_argument("--clips", type=int, default=200)
    parser.add_argument("--rounds", type=int, default=30)
    args = parser.parse_args()
    if not 1 <= args.rounds <= min(149, args.clips):
        parser.error("Use 1–149 rounds and at least one original title per round.")
    with tempfile.TemporaryDirectory() as folder:
        print(json.dumps(benchmark(make_history(args.red, Path(folder) / "project",
                                                args.clips, args.rounds)), indent=2))
