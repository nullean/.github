#!/bin/sh
# A stand-in for a native CLI, copied per RID by make-artifacts.sh. Prints a version, echoes its arguments, and exits with
# the code in FAKE_EXIT, so the launcher's argument and exit-status handling can be checked.
case "${1:-}" in
  --version) echo "fake-tool 1.2.3"; exit 0 ;;
esac
echo "args: $*"
exit "${FAKE_EXIT:-0}"
