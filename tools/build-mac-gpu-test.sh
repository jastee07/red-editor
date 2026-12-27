#!/bin/sh
# Test build only: Red with a switch to draw on the low-power GPU (RED_LOW_POWER_GPU=1).
# Copies Blood's window packages beside Red's, as build-linux.sh does, so they can be patched.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
work="$here/build/mac"
src="$here/build/blood-v0.0.22"
git clone --quiet --depth 1 --branch v0.0.22 https://github.com/anomalyco/blood "$src"
mkdir -p "$work/pkg"
cp -R "$src/pkg/ui" "$src/pkg/abi" "$src/pkg/image" "$work/pkg/"
cp -R "$here/core" "$here/app" "$work/"
sed -i '' 's/, source: \.Blood//; s/, allow_callbacks: \[[^]]*\]//' "$work/core/package.blood" "$work/app/package.blood"
python3 - "$work/pkg/ui/mac/metal_mac.m" <<'P'
import sys
p = sys.argv[1]
s = open(p).read()
head = "static id<MTLDevice> ui_default_device(void) {\n"
assert s.count(head) == 1
s = s.replace(head, head + '''    if (getenv("RED_LOW_POWER_GPU")) {
        for (id<MTLDevice> d in MTLCopyAllDevices()) {
            if (d.isLowPower) {
                fprintf(stderr, "red test: drawing on %s\\n", d.name.UTF8String);
                return d;
            }
        }
    }
    fprintf(stderr, "red test: drawing on the default GPU, %s\\n", MTLCreateSystemDefaultDevice().name.UTF8String);
''')
open(p, "w").write(s)
P
cat > "$work/workspace.blood" <<'W'
Workspace {
    members: ["core", "app", "pkg/abi", "pkg/image", "pkg/ui", "pkg/ui/app", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens"]
    toolchain: "0.0.22"
}
W
cd "$work"
blood build red.main --release --target x86_64-apple-macosx15.0 --lto full -o "$here/red"
