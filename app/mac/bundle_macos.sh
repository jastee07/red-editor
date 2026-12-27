#!/bin/sh
# Wrap a built `red` binary in Red.app with the macOS icon and Info.plist.
# Usage: app/mac/bundle_macos.sh <binary_path> [output_app_path]
set -eu

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
  echo "usage: $0 <binary_path> [output_app_path]" >&2
  exit 1
fi

binary_path=$1
output_app_path=${2:-Red.app}

if [ ! -f "$binary_path" ]; then
  echo "bundle_macos.sh: binary not found: $binary_path" >&2
  exit 1
fi

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
icon_png="$script_dir/AppIcon.png"
info_plist="$script_dir/Info.plist"

if [ ! -f "$icon_png" ]; then
  echo "bundle_macos.sh: missing $icon_png" >&2
  exit 1
fi
if [ ! -f "$info_plist" ]; then
  echo "bundle_macos.sh: missing $info_plist" >&2
  exit 1
fi

if ! command -v sips >/dev/null 2>&1; then
  echo "bundle_macos.sh: sips is required (macOS)" >&2
  exit 1
fi
if ! command -v iconutil >/dev/null 2>&1; then
  echo "bundle_macos.sh: iconutil is required (macOS)" >&2
  exit 1
fi

tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/red-iconset.XXXXXX")
cleanup() {
  rm -rf "$tmpdir"
}
trap cleanup EXIT

iconset="$tmpdir/AppIcon.iconset"
mkdir "$iconset"

# 16, 32, 64, 128, 256, 512, 1024 and the matching @2x names iconutil expects.
sips -z 16 16 "$icon_png" --out "$iconset/icon_16x16.png" >/dev/null
sips -z 32 32 "$icon_png" --out "$iconset/icon_16x16@2x.png" >/dev/null
sips -z 32 32 "$icon_png" --out "$iconset/icon_32x32.png" >/dev/null
sips -z 64 64 "$icon_png" --out "$iconset/icon_32x32@2x.png" >/dev/null
sips -z 128 128 "$icon_png" --out "$iconset/icon_128x128.png" >/dev/null
sips -z 256 256 "$icon_png" --out "$iconset/icon_128x128@2x.png" >/dev/null
sips -z 256 256 "$icon_png" --out "$iconset/icon_256x256.png" >/dev/null
sips -z 512 512 "$icon_png" --out "$iconset/icon_256x256@2x.png" >/dev/null
sips -z 512 512 "$icon_png" --out "$iconset/icon_512x512.png" >/dev/null
sips -z 1024 1024 "$icon_png" --out "$iconset/icon_512x512@2x.png" >/dev/null

icns="$tmpdir/AppIcon.icns"
iconutil -c icns "$iconset" -o "$icns"

rm -rf "$output_app_path"
mkdir -p "$output_app_path/Contents/MacOS" "$output_app_path/Contents/Resources"
cp "$info_plist" "$output_app_path/Contents/Info.plist"
cp "$icns" "$output_app_path/Contents/Resources/AppIcon.icns"
cp "$binary_path" "$output_app_path/Contents/MacOS/red"
chmod +x "$output_app_path/Contents/MacOS/red"

if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$output_app_path"
fi
