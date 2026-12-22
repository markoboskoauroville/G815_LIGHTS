#!/bin/sh
# f3_claude.sh (v44): Finder in front, a real F3 through the Macro Recorder guard, then Claude must be the front app.
# usage: tests/f3_claude.sh        (takes the guard itself; his app and caret come back after)
front() { lsappinfo info -only bundleid "$(lsappinfo front)" | sed 's/.*="\(.*\)"/\1/'; }
if [ "$1" = inside ]; then
  open -b com.apple.finder; sleep 1
  B=$(front); macro do 'Send "{F3}"' >/dev/null; sleep 2; A=$(front)
  echo "before F3: $B   after F3: $A"
  [ "$B" != com.anthropic.claudefordesktop ] && [ "$A" = com.anthropic.claudefordesktop ]
  exit $?
fi
exec guard run --what "G815 Lights: testing F3" --estimate 8 --spotlight Finder -- "$0" inside
