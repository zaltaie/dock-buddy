#!/bin/bash
# Take B: the main window. A folder's look changes, and the Dock preview follows.
source "$(dirname "$0")/lib.sh"
OUT=$T/work/b.mov; LOG=$T/work/b.marks; : > "$LOG"
defaults write local.dockbuddy.test onboarded -bool true   # straight to the main window
python3 "$REPO/Tools/store-screenshots/seed.py" tidy "$V/tidy" >/dev/null
launch tidy light
"$T/work/ui" tree "$PID" | grep -i "look-\|AXRadioButton\|AXStaticText \[\"=.* apps\"\]" | cut -c1-110 > "$T/work/b.tree"
pointer_on; echo "at $((LEFT + 1100)) 560" >&3
rec_on "$OUT"; mark start
sleep 1.6
tap look-Grape;    sleep 1.3
tap look-Mint;     sleep 1.3
tap look-Lemon;    sleep 1.3
tap look-Ocean;    sleep 1.6
P=($("$T/work/ui" find "$PID" Stack AXRadioButton)); echo "move ${P[0]} ${P[1]} 0.55" >&3; sleep 0.65; echo click >&3; mark "click Stack"; "$T/work/ui" press "$PID" Stack AXRadioButton; sleep 1.8
P=($("$T/work/ui" find "$PID" Folder AXRadioButton)); echo "move ${P[0]} ${P[1]} 0.4" >&3; sleep 0.5; echo click >&3; mark "click Folder"; "$T/work/ui" press "$PID" Folder AXRadioButton; sleep 2.2
mark end
rec_off "$OUT"; pointer_off
cat "$OUT.log"; cat "$LOG"; cat "$T/work/b.tree"
