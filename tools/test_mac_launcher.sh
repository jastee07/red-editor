#!/bin/sh
# Exercise the actual packaged launcher without requiring Homebrew on CI.
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp "$1/Contents/MacOS/red" "$tmp/red"
cat > "$tmp/red-engine" <<'ENGINE'
#!/bin/sh
set -eu
test "$#" = 2
test "$1" = "new"
test "$2" = "My first video"
case ":$PATH:" in *:/usr/local/bin:*) ;; *) exit 1 ;; esac
case ":$PATH:" in *:/opt/homebrew/bin:*) ;; *) exit 1 ;; esac
test "${PATH%%:*}" = "$expected"
ENGINE
chmod +x "$tmp/red-engine"
for first in /usr/bin "/custom tools"; do
  expected="$first" PATH="$first:/bin:/usr/sbin:/sbin" "$tmp/red" new "My first video"
done
