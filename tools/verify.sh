#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
blood check
blood test core
blood build red.cli.main -o "$tmp/red-cli"
for test in tools/test_agent.py tools/test_compare.py "$@"; do
    python3 "$test" "$tmp/red-cli"
done
