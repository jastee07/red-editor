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

# Match the built binary, including Intel builds packaged on Apple Silicon.
archs=$(lipo -archs "$binary_path")
set --
for arch in $archs; do
  set -- "$@" -arch "$arch"
done
clang "$@" -mmacosx-version-min=15.0 -Wall -Wextra -Os "$script_dir/launcher.c" -o "$tmpdir/red"

# Sign in temporary storage before Finder can add metadata to the bundle.
bundle="$tmpdir/Red.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp -X "$info_plist" "$bundle/Contents/Info.plist"
if [ -n "${RED_CUTS_ID:-}" ]; then
  plutil -replace CFBundleIdentifier -string "$RED_CUTS_ID" "$bundle/Contents/Info.plist"
  plutil -replace CFBundleName -string 'Red Cuts' "$bundle/Contents/Info.plist"
  plutil -replace CFBundleDisplayName -string 'Red Cuts' "$bundle/Contents/Info.plist"
fi
cp -X "$icns" "$bundle/Contents/Resources/AppIcon.icns"
cp -X "$binary_path" "$bundle/Contents/MacOS/red-engine"
cp -X "$tmpdir/red" "$bundle/Contents/MacOS/red"
chmod +x "$bundle/Contents/MacOS/red-engine"

# The Mac cutting workspace shares the same project and CLI as the full editor.
for arch in $archs; do
  swiftc -swift-version 5 -target "$arch-apple-macosx15.0" -O -module-name RedCuts \
    "$script_dir"/Cuts/*.swift -o "$tmpdir/cuts-$arch"
done
lipo -create "$tmpdir"/cuts-* -output "$bundle/Contents/MacOS/red-cuts"
cp -X "$script_dir/proxy.sh" "$bundle/Contents/Resources/proxy.sh"
if [ -n "${RED_FFMPEG_PREFIX:-}" ]; then
  mkdir -p "$bundle/Contents/Helpers" "$bundle/Contents/Frameworks"
  for tool in ffmpeg ffprobe; do
    cp -X "$RED_FFMPEG_PREFIX/bin/$tool" "$bundle/Contents/Helpers/$tool"
  done
  for lib in libvidstab.1.2.dylib libzimg.2.dylib; do
    cp -X "$RED_FFMPEG_PREFIX/lib/$lib" "$bundle/Contents/Frameworks/"
    for tool in ffmpeg ffprobe; do
      install_name_tool -change "@executable_path/../lib/$lib" "@executable_path/../Frameworks/$lib" "$bundle/Contents/Helpers/$tool"
    done
  done
fi

if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$bundle"
fi

rm -rf "$output_app_path"
ditto "$bundle" "$output_app_path"
