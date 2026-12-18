#!/bin/sh
# A stand-in for a native CLI, copied per RID by make-artifacts.sh. Prints a version, echoes its arguments, and exits with
# the code in FAKE_EXIT, so the launcher's argument and exit-status handling can be checked. More modes, for signals.js:
#   FAKE_STDIN=1       print what arrives on stdin, and write a line to stderr
#   FAKE_SELF_KILL=SIG kill itself with SIG (TERM, KILL)
#   FAKE_STATE_DIR=dir wait up to 30 s, like a long-lived tool. Writes its pid to dir/pid once its traps are set, appends
#                      the name of every INT, TERM and HUP it receives to dir/signals, keeps running on INT, and exits
#                      7 on TERM or HUP.
case "${1:-}" in
  --version) echo "fake-tool 1.2.3"; exit 0 ;;
esac
if [ -n "${FAKE_SELF_KILL:-}" ]; then
  kill -s "$FAKE_SELF_KILL" $$
  sleep 5 # a signal that does not end the shell would otherwise fall through to the exit below
  exit 99
fi
if [ -n "${FAKE_STATE_DIR:-}" ]; then
  nap=""
  trap 'echo INT >> "$FAKE_STATE_DIR/signals"' INT
  trap 'echo TERM >> "$FAKE_STATE_DIR/signals"; [ -z "$nap" ] || kill "$nap" 2>/dev/null; exit 7' TERM
  trap 'echo HUP >> "$FAKE_STATE_DIR/signals"; [ -z "$nap" ] || kill "$nap" 2>/dev/null; exit 7' HUP
  : > "$FAKE_STATE_DIR/signals"
  echo $$ > "$FAKE_STATE_DIR/pid.tmp"
  mv "$FAKE_STATE_DIR/pid.tmp" "$FAKE_STATE_DIR/pid"
  n=0
  while [ "$n" -lt 30 ]; do # a signal ends one wait, so INT is recorded and the loop goes on
    sleep 1 &
    nap=$!
    wait "$nap"
    n=$((n + 1))
  done
  exit 0
fi
if [ -n "${FAKE_STDIN:-}" ]; then
  echo "stdin: $(cat)"
  echo "to stderr" >&2
fi
echo "args: $*"
exit "${FAKE_EXIT:-0}"
