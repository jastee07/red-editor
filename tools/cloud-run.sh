#!/bin/sh
# Run a command with the workspace-local Blood and native Linux dependencies.
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd)
prefix="$repo/build/cloud"
if [ ! -f "$prefix/usr/lib/llvm-19/bin/clang.cfg" ] || [ ! -f "$prefix/wgpu/lib/libwgpu_native.so" ]; then
    echo "Run tools/setup-cloud.sh first." >&2
    exit 1
fi
libs="$prefix/usr/lib/x86_64-linux-gnu:$prefix/wgpu/lib"
export PATH="$prefix/usr/bin:$HOME/.blood/toolchains/v0.0.26:$PATH"
export BLOOD_CC="$prefix/usr/lib/llvm-19/bin/clang"
export LIBRARY_PATH="$libs${LIBRARY_PATH:+:$LIBRARY_PATH}"
export LD_LIBRARY_PATH="$libs${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
if [ ! -d /dev/dri ] && [ -z "${VK_DRIVER_FILES:-}${VK_ICD_FILENAMES:-}" ]; then
    export VK_DRIVER_FILES="$prefix/usr/share/vulkan/icd.d/lvp_icd.json"
fi
exec "$@"
