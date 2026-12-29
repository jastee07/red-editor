#!/bin/sh
# Video only. The viewer always reads the source audio on its original clock.
set -eu
source_file=$1
cache=${RED_PROXY_DIR:-"$HOME/Library/Caches/Red/Proxies"}
fingerprint() {
  stat -L -f '%d-%i-%z-%m-%c' "$source_file"
}
key=$(fingerprint)
dest="$cache/v1-$key.mp4"
if [ "${2:-}" = path ]; then printf '%s\n' "$dest"; exit; fi
mkdir -p "$cache"
if [ -s "$dest" ]; then exit; fi
tmp="$dest.$$.mp4"
trap 'rm -f "$tmp"' EXIT
probe() {
  ffprobe -v error -select_streams v:0 -show_entries stream="$2" -of csv=p=0 "$1" | head -1 | cut -d, -f1
}
filter="scale=w='min(1280,iw)':h='min(720,ih)':force_original_aspect_ratio=decrease:force_divisible_by=2:flags=fast_bilinear"
# Stop the encoder as well as the shell when switching projects.
trap 'kill "$job" 2>/dev/null || true; exit 1' TERM INT
nice -n 8 ffmpeg -nostdin -v error -xerror -threads 6 -i "$source_file" -map 0:v:0 -an -sn -dn \
  -filter_threads 2 -vf "$filter" -fps_mode passthrough -c:v libx264 -threads 3 -preset ultrafast \
  -crf 20 -pix_fmt yuv420p -g 8 -bf 0 -map_metadata -1 -progress pipe:1 "$tmp" &
job=$!
wait "$job"
trap - TERM INT
[ "$(fingerprint)" = "$key" ]
count=$(probe "$source_file" nb_frames)
[ "$count" = N/A ] || [ "$count" = "$(probe "$tmp" nb_frames)" ]
awk -v a="$(probe "$source_file" duration)" -v b="$(probe "$tmp" duration)" 'BEGIN {exit !(a>0 && b>0 && a-b<0.034 && b-a<0.034)}'
# Reject a shifted start or changed presentation timestamps, even if
# frame count and duration happen to agree. Sort out decode reordering.
timestamps() {
  ffprobe -v error -select_streams v:0 -show_entries packet=pts_time -of csv=p=0 "$1" |
    cut -d, -f1 | grep -E '^-?[0-9]+[.]' | LC_ALL=C sort -n
}
trap 'rm -f "$tmp" "$tmp.a" "$tmp.b"' EXIT
timestamps "$source_file" > "$tmp.a"
timestamps "$tmp" > "$tmp.b"
paste "$tmp.a" "$tmp.b" | awk 'NF!=2 || ($1-$2)>0.001 || ($2-$1)>0.001 {bad=1} END {exit bad || !NR}'
[ "$(fingerprint)" = "$key" ]
mv -f "$tmp" "$dest"
