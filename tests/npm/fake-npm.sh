#!/bin/sh
# A stand-in for npm in the publish test: logs what npm-publish asks for and publishes nothing.
# FAKE_NPM_LOG is the log file. FAKE_NPM_EXISTING lists the name@version pairs the "registry" already has.
case "$1" in
  --version) echo 11.6.0 ;;
  view)
    echo "view $2" >> "$FAKE_NPM_LOG"
    case " ${FAKE_NPM_EXISTING:-} " in *" $2 "*) echo 1.2.3; exit 0 ;; esac
    exit 1
    ;;
  publish) echo "publish $(basename "$2") $3 $4 $5" >> "$FAKE_NPM_LOG" ;;
  *) echo "fake npm: unexpected '$*'" >&2; exit 99 ;;
esac
