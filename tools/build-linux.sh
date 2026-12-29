#!/bin/sh
# Builds Red on Linux: tools/build-linux.sh [OUT]
#
# Blood 0.0.26 cannot build its own window package for Linux as a downloaded dependency (its C code
# names libraries with inline assembly, which the compiler refuses in downloaded packages). Packages
# in your own workspace are not limited that way, so this copies the released source of those
# packages beside Red's and builds them together. On a Mac, use `blood build red.main -o red`.
#
# BLOOD_SRC can name a checkout of github.com/anomalyco/blood at the tag below, to skip the download.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
out=${1:-"$here/red"}
case "$out" in /*) ;; *) out="$PWD/$out" ;; esac
tag=v0.0.26
work="$here/build/linux"
src=${BLOOD_SRC:-"$here/build/blood-$tag"}
if [ ! -d "$src/pkg/ui" ]; then
    git clone --quiet --depth 1 --branch "$tag" https://github.com/anomalyco/blood "$src"
fi
mkdir -p "$work/pkg"
for p in ui abi image verify color gpu motion; do [ -d "$work/pkg/$p" ] || cp -R "$src/pkg/$p" "$work/pkg/"; done
rm -rf "$work/core" "$work/app"
cp -R "$here/core" "$here/app" "$work/"
sed -i 's/, source: \.Blood//; s/, allow_callbacks: \[[^]]*\]//' "$work/core/package.blood" "$work/app/package.blood"
cat > "$work/workspace.blood" <<'W'
Workspace {
    members: ["core", "app", "pkg/abi", "pkg/image", "pkg/color", "pkg/gpu", "pkg/motion", "pkg/verify", "pkg/ui", "pkg/ui/app", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens"]
    toolchain: "0.0.26"
}
W
cd "$work"
blood build red.main -o "$out"
