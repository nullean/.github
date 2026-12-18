#!/usr/bin/env bash
# Lays out fake binaries the way actions/download-artifact does for `binary-cli-*` artifacts.
# Usage: make-artifacts.sh <dir> <binary name> <rid>...
#   make-artifacts.sh binaries Fake.Cli linux-x64 win-x64
set -euo pipefail
[ "$#" -ge 3 ] || { echo "usage: $0 <dir> <binary name> <rid>..." >&2; exit 2; }
here="$(cd "$(dirname "$0")" && pwd)"
dir="$1"; binary="$2"; shift 2
for rid in "$@"; do
  exe="$binary"
  case "$rid" in win-*) exe="$binary.exe" ;; esac
  mkdir -p "$dir/binary-cli-$rid"
  cp "$here/fake-tool.sh" "$dir/binary-cli-$rid/$exe"
  chmod 644 "$dir/binary-cli-$rid/$exe" # download-artifact drops the executable bit, so npm-pack must restore it
done
