#!/usr/bin/env bash
# The fixture's smoke script, shaped like a repository's: it receives the command that runs the tool, changes directory
# (so a relative launcher path would break) and checks the version, the arguments and the exit status.
# Usage: smoke.sh <command that runs the tool>...
set -euo pipefail
[ "$#" -gt 0 ] || { echo "usage: $0 <command that runs the tool>..." >&2; exit 2; }
cd "$(mktemp -d)"
fail() { echo "SMOKE FAILED: $*" >&2; exit 1; }

out="$("$@" --version)" || fail "--version exited non-zero"
[ "$out" = "fake-tool 1.2.3" ] || fail "--version printed '$out'"

out="$("$@" one "two words")" || fail "arguments run exited non-zero"
[ "$out" = "args: one two words" ] || fail "arguments printed '$out'"

set +e
FAKE_EXIT=3 "$@" x > /dev/null
code=$?
set -e
[ "$code" -eq 3 ] || fail "exit status was $code, not 3"
echo "smoke ok"
