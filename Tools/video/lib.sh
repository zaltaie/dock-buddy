#!/bin/bash
# Shared by the takes: launch the sandboxed test copy on the hidden display, a drawn pointer,
# the recorder, and presses through accessibility. Nothing here moves the real pointer or types.
T="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # Tools/video, with the built tools in work/
REPO="$(cd "$T/../.." && pwd)"
V=${DOCKBUDDY_VIDEO_DIR:-$HOME/.dockbuddy-video}    # the test copy and its sandboxes: a hidden folder at the top of home
# No apostrophes inside a ${...:?...} message: bash reads one as an open quote and swallows the lines after it.
DISPLAY_ID=${DOCKBUDDY_VIDEO_DISPLAY:?set DOCKBUDDY_VIDEO_DISPLAY to the ID that vdisplay16x9 prints}
LEFT=${DOCKBUDDY_VIDEO_LEFT:--1920}                 # left edge of the virtual display, in global points
BIN="$V/Dock Buddy.app/Contents/MacOS/DockBuddy"
[ -x "$BIN" ] || { echo "no test copy at $BIN" >&2; exit 1; }   # an empty pattern would make pkill -f match everything
stamp() { perl -MTime::HiRes=time -e 'printf "%.3f", time'; }
mark() { echo "$(stamp) $*" >> "$LOG"; }
launch() { # sandbox appearance
  pkill -f "$BIN" 2>/dev/null; sleep 1
  for try in 1 2 3; do
    open -g -n "$V/Dock Buddy.app" --env DOCKBUDDY_SANDBOX="$V/$1" --env DOCKBUDDY_APPEARANCE="$2" --env DYLD_INSERT_LIBRARIES="$V/stage.dylib"
    sleep 3; PID=$(pgrep -f "$BIN" | head -1); [ -n "$PID" ] && break
  done
  echo "$PID" > "$T/work/pid.txt"; "$T/work/ui" setframe "$PID" $((LEFT + 370)) 190 1180 760 >/dev/null; sleep 0.8
}
pointer_on() { rm -f "$T/work/cur.fifo"; mkfifo "$T/work/cur.fifo"; ("$T/work/pointer" "$DISPLAY_ID" < "$T/work/cur.fifo" 2>>"$T/work/pointer.log" &); exec 3> "$T/work/cur.fifo"; sleep 0.8; }
pointer_off() { echo quit >&3; exec 3>&-; }
rec_on() { # out.mov
  rm -f "$1" "$1.stop"; ("$T/work/record" "$DISPLAY_ID" "$1" --fps 60 > "$1.log" 2>&1 &)
  for i in $(seq 1 50); do grep -q first_frame_unix "$1.log" 2>/dev/null && break; sleep 0.1; done
}
rec_off() { touch "$1.stop"; for i in $(seq 1 80); do grep -q "^frames" "$1.log" 2>/dev/null && break; sleep 0.1; done; rm -f "$1.stop"; }
goto() { # id [dx dy] [seconds]: the pointer glides to the control's middle, or to dx,dy from its top left
  local P=($("$T/work/ui" find "$PID" "$1")); [ -z "${P[0]}" ] && { echo "missing $1" >&2; return 1; }
  local x=${P[0]} y=${P[1]} d=${4:-0.55}
  if [ -n "$2" ] && [ "$2" != "-" ]; then x=$(echo "${P[2]} + $2" | bc); y=$(echo "${P[3]} + $3" | bc); fi
  echo "move $x $y $d" >&3; sleep "$d"; sleep 0.1
}
tap() { goto "$@" || return 1; echo click >&3; mark "click $1"; "$T/work/ui" press "$PID" "$1" || echo "press failed: $1" >&2; }
