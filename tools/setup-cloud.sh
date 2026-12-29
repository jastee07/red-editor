#!/bin/sh
# Prepare a Debian 13 x86_64 Codex Cloud workspace without system installs.
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd)
. /etc/os-release
if [ "$ID:$VERSION_ID:$(uname -m)" != "debian:13:x86_64" ]; then
    echo "This setup targets Debian 13 x86_64. See README.md for other Linux hosts." >&2
    exit 1
fi
for tool in curl git python3 ffmpeg ffprobe ffplay apt-get dpkg-deb unzip flock; do
    command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }
done

prefix="$repo/build/cloud"
mkdir -p "$prefix"
exec 9>"$prefix/setup.lock"
flock 9
blood_version=0.0.26
if [ ! -x "$HOME/.blood/toolchains/v$blood_version/blood" ]; then
    curl -fsSL "https://raw.githubusercontent.com/anomalyco/blood/v$blood_version/tools/install/install.sh" \
        -o "$prefix/install-blood.sh"
    sh "$prefix/install-blood.sh" --version "$blood_version" --no-default
fi

if [ ! -f "$prefix/debian-tools-v2.ready" ]; then
    apt="$prefix/apt"
    mkdir -p "$apt/lists/partial" "$apt/archives/partial"
    printf '%s\n' 'deb https://deb.debian.org/debian trixie main' > "$apt/sources.list"
    printf '%s\n' '#clear APT::Update::Post-Invoke;' > "$apt/local.conf"
    apt_local() {
        apt-get -c "$apt/local.conf" -o Debug::NoLocking=1 -o "Dir::Etc::sourcelist=$apt/sources.list" \
            -o Dir::Etc::sourceparts=- -o "Dir::State::lists=$apt/lists" \
            -o "Dir::Cache::archives=$apt/archives" "$@"
    }
    apt_local update
    apt_local -y --no-install-recommends --download-only install \
        clang-19 libx11-dev libxcb1-dev libxcb-randr0-dev libxkbcommon-dev \
        libxkbcommon-x11-dev libwayland-dev libfontconfig-dev libfreetype-dev \
        libharfbuzz-dev libvulkan-dev mesa-vulkan-drivers xvfb xauth xdotool
    for package in "$apt"/archives/*.deb; do
        dpkg-deb -x "$package" "$prefix"
    done
    # APT leaves installed runtimes in place. Resolve extracted development symlinks
    # against those runtimes when their targets were not part of the download.
    libdir=/usr/lib/x86_64-linux-gnu
    for library in "$prefix$libdir"/*.so; do
        if [ -L "$library" ] && [ ! -e "$library" ]; then
            target=$(readlink "$library")
            if [ -f "$libdir/$target" ]; then
                ln -sfn "$libdir/$target" "$library"
            fi
        fi
    done
    ln -sfn ../lib/llvm-19/bin/clang "$prefix/usr/bin/clang"
    touch "$prefix/debian-tools-v2.ready"
fi

wgpu_version=v29.0.1.1
if [ ! -f "$prefix/wgpu-$wgpu_version.ready" ]; then
    curl -fsSL "https://github.com/gfx-rs/wgpu-native/releases/download/$wgpu_version/wgpu-linux-x86_64-release.zip" \
        -o "$prefix/wgpu.zip"
    (cd "$prefix" && printf '%s  wgpu.zip\n' 95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a | sha256sum -c -)
    unzip -oq "$prefix/wgpu.zip" -d "$prefix/wgpu"
    touch "$prefix/wgpu-$wgpu_version.ready"
fi

# Blood scrubs ambient include variables before native compilation.
clang_config="$prefix/usr/lib/llvm-19/bin/clang.cfg"
cat > "$clang_config.new" <<'CFG'
-isystem "<CFGDIR>/../../../include"
-isystem "<CFGDIR>/../../../include/x86_64-linux-gnu"
-isystem "<CFGDIR>/../../../include/freetype2"
-isystem "<CFGDIR>/../../../include/harfbuzz"
-isystem "<CFGDIR>/../../../../wgpu/include"
CFG
mv "$clang_config.new" "$clang_config"

cd "$repo"
tools/cloud-run.sh blood --version
tools/cloud-run.sh blood pkg fetch
