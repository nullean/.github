#!/usr/bin/env bash
# The signal smoke script: like smoke.sh it receives the command that runs the tool (node <launcher>). The checks are in
# signals.js, which needs the fake tool's modes, so it runs only against the fixture.
# Usage: signals.sh <command that runs the tool>...
set -euo pipefail
[ "$#" -gt 0 ] || { echo "usage: $0 <command that runs the tool>..." >&2; exit 2; }
here="$(cd "$(dirname "$0")" && pwd)"
exec node "$here/signals.js" "$here/pty-run.py" "$@"
