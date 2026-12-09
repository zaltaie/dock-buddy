#!/bin/bash
# Take A: the welcome, from a crowded Dock to Apply, then the main window.
source "$(dirname "$0")/lib.sh"
OUT=$T/work/a.mov; LOG=$T/work/a.marks; : > "$LOG"
defaults delete local.dockbuddy.test onboarded >/dev/null 2>&1    # the welcome shows on first launch only
python3 "$REPO/Tools/store-screenshots/seed.py" messy "$V/messy" >/dev/null
launch messy light
pointer_on; echo "at $((LEFT + 1160)) 640" >&3
rec_on "$OUT"; mark start
sleep 1.8
tap onboarding-start;            sleep 3.6    # your Dock folds into folders, favorites left out
tap pick-Reading;                sleep 1.4    # leave a folder out
tap pick-Reading;                sleep 1.4    # and back in
tap onboarding-favorites;        sleep 2.0    # sort the favorites too
tap onboarding-favorites;        sleep 1.8    # keep them out again
tap onboarding-continue;         sleep 2.2
tap onboarding-look-Ocean;       sleep 1.3
tap onboarding-look-Mint;        sleep 1.3
tap onboarding-look-Sunrise;     sleep 1.6
tap onboarding-apply;            sleep 4.2
tap onboarding-done;             sleep 3.2
mark end
rec_off "$OUT"; pointer_off
cat "$OUT.log"; cat "$LOG"
