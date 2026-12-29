"""Create local Red playback baseline projects with synthetic flash/click markers."""

import argparse
import json
import os
from pathlib import Path
import subprocess


FPS = 30
SAMPLE_RATE = 48_000
DURATION = 22
MARKERS = (10, 20)


def ffmpeg(*args):
    subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", *args],
                   check=True, timeout=180)


def generate_media(folder, uhd):
    camera = folder / "camera.mp4"
    mic = folder / "mic.wav"
    broll = folder / "broll.mp4"
    bed = folder / "bed.wav"

    # One flash frame and one short pulse begin at the same source instant.
    # Reserve the top left of the picture for the capture marker.
    flash = "+".join(f"eq(n,{second * FPS})" for second in MARKERS)
    pulse = "+".join(f"between(n,{second * SAMPLE_RATE},{second * SAMPLE_RATE + 239})"
                     for second in MARKERS)
    ffmpeg("-f", "lavfi", "-i",
           f"aevalsrc='0.75*sin(2*PI*1000*t)*({pulse})':s={SAMPLE_RATE}:d={DURATION}",
           "-c:a", "pcm_s16le", mic)
    resolution = "3840x2160" if uhd else "1920x1080"
    ffmpeg("-f", "lavfi", "-i", f"testsrc2=size={resolution}:rate={FPS}:duration={DURATION}",
           "-i", mic, "-vf",
           f"drawbox=x=0:y=0:w=iw/8:h=ih/8:color=black:t=fill,"
           f"drawbox=x=0:y=0:w=iw/8:h=ih/8:color=white:t=fill:enable='{flash}',"
           r"drawtext=text='%{pts\:hms}':x=(w-tw)/2:y=h/10:fontsize=h/16:fontcolor=white:"
           "box=1:boxcolor=black",
           "-c:v", "libx264", "-preset", "ultrafast", "-threads", "2", "-g", "120",
           "-c:a", "aac", "-ar", str(SAMPLE_RATE), camera)
    ffmpeg("-f", "lavfi", "-i", f"smptebars=size=1280x720:rate={FPS}:duration=1",
           "-c:v", "libx264", "-preset", "ultrafast", "-threads", "2", broll)
    ffmpeg("-f", "lavfi", "-i",
           f"anoisesrc=color=pink:amplitude=0.015:seed=88:r={SAMPLE_RATE}:d={DURATION}",
           "-c:a", "pcm_s16le", bed)
    return camera, mic, broll, bed


def make_projects(red, folder, uhd):
    camera, mic, broll, bed = generate_media(folder, uhd)
    cuts = set(range(0, DURATION * FPS + 1, 2 * FPS))
    for second in MARKERS:
        cuts.update((second * FPS - 1, second * FPS + 1))
    cuts = sorted(cuts)
    projects = []
    env = dict(os.environ, RED_STYLE_DIR=str(folder / "fixture-style"))

    for name in ("camera", "overlays", "external-mic"):
        project = folder / name

        def cli(command, *args):
            return subprocess.check_output([red, command, project, *args],
                                           text=True, timeout=90, env=env)

        def ingest(path):
            return int(cli("ingest", path).split()[0])

        cli("new", "youtube")
        main = ingest(camera)
        actions = [{"do": "place", "media": main, "start": start / FPS,
                    "from": start / FPS, "to": end / FPS}
                   for start, end in zip(cuts, cuts[1:])]
        if name == "external-mic":
            # Replace camera sound with the same markers on an independent audio track.
            for action in actions:
                action["style"] = {"volume": 0}
        if name != "camera":
            overlay = ingest(broll)
            for second in (4, 8, 14, 18):
                actions.extend([
                    {"do": "place", "media": overlay, "track": 2, "start": second},
                    {"do": "text", "look": "caption", "text": f"Overlay at {second} s",
                     "start": second, "duration": 1},
                ])
        if name == "external-mic":
            cli("edit", json.dumps([{"do": "add_track", "name": "External mic", "kind": "audio"}]))
            tracks = json.loads(cli("look"))["tracks"]
            mic_track = next(track["id"] for track in tracks if track["name"] == "External mic")
            actions.extend([{"do": "place", "media": ingest(mic), "track": mic_track},
                            {"do": "place", "media": ingest(bed), "track": 4}])
        cli("edit", json.dumps(actions))
        projects.append(name)
    (folder / "fixture.json").write_text(json.dumps({
        "fps": FPS, "sample_rate": SAMPLE_RATE, "duration_seconds": DURATION,
        "marker_frames": [second * FPS for second in MARKERS],
        "marker_samples": [second * SAMPLE_RATE for second in MARKERS],
        "cut_frames": cuts[1:-1], "projects": projects,
        "camera_resolution": [3840, 2160] if uhd else [1920, 1080],
    }, indent=2) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("red", type=Path, help="Red CLI or desktop executable")
    parser.add_argument("output", type=Path, help="new folder for media and projects")
    parser.add_argument("--uhd", action="store_true", help="use 4K camera footage")
    args = parser.parse_args()
    output = args.output.resolve()
    output.mkdir(parents=True)
    make_projects(args.red.resolve(), output, args.uhd)
    print(output / "fixture.json")


if __name__ == "__main__":
    main()
