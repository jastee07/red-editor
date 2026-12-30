"""Make a standalone, read-only screening page for proposals on one selection."""
import argparse
import base64
import json
import subprocess
import tempfile
from pathlib import Path


def compare(red, project, output, ids, handles):
    def run(*args):
        return subprocess.check_output([red, args[0], project, *map(str, args[1:])], text=True)

    if output.exists():
        raise FileExistsError(output)
    proposals = json.loads(run("proposals"))
    if any(i < 1 or i > len(proposals) for i in ids) or len(set(ids)) != len(ids):
        raise ValueError("Choose distinct saved proposal IDs.")
    choices = [proposals[i - 1] for i in ids]
    scope = choices[0]["scope"]
    if any(p["scope"][key] != scope[key] for p in choices for key in ("version", "revision", "windows")):
        raise ValueError("Compare proposals for the same version, revision and selection.")
    start = min(w["from"] for w in scope["windows"]) / 30
    end = max(w["to"] for w in scope["windows"]) / 30
    left = max(0, start - handles)
    right = end + handles
    reports = [json.loads(run("proposals", i)) for i in ids]
    durations = [reports[0]["duration_before"]] + [r["duration_after"] for r in reports]
    items = []
    with tempfile.TemporaryDirectory() as tmp:
        for index, proposal_id in enumerate([0, *ids]):
            full = Path(tmp) / f"{index}.mp4"
            if proposal_id:
                run("proposals", proposal_id, full)
            else:
                run("export", full)
            clip = Path(tmp) / f"clip-{index}.mp4"
            subprocess.run([
                "ffmpeg", "-nostdin", "-v", "error", "-ss", str(left), "-i", full, "-t", str(right - left),
                "-vf", "scale=1280:720:force_original_aspect_ratio=decrease:force_divisible_by=2",
                "-c:v", "libx264", "-preset", "veryfast", "-pix_fmt", "yuv420p",
                "-c:a", "aac", "-movflags", "+faststart", clip
            ], check=True)
            full.unlink()
            items.append(dict(id=proposal_id, duration=durations[index],
                              name=proposals[proposal_id - 1]["name"] if proposal_id else "Original",
                              src=base64.b64encode(clip.read_bytes()).decode("ascii")))
    # Reject any edit made while rendering, including a version switch or undo.
    run("proposals", ids[0])
    data = json.dumps(dict(items=items, start=start, end=end, left=left, revision=scope["revision"]))
    template = Path(__file__).with_name("compare_proposals.html").read_text(encoding="utf-8")
    with output.open("x", encoding="utf-8") as stream:
        stream.write(template.replace("/*DATA*/", data.replace("<", r"\u003c")))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("red", type=Path)
    parser.add_argument("project", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("ids", type=int, nargs="+")
    parser.add_argument("--handles", type=float, default=2, help="Seconds of lead-in and lead-out")
    args = parser.parse_args()
    if not 0 <= args.handles < float("inf"):
        parser.error("Use a finite, nonnegative number of seconds.")
    compare(args.red.resolve(), args.project.resolve(), args.output, args.ids, args.handles)
