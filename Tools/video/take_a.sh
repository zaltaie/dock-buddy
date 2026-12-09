#!/bin/bash
# Take A: the welcome, from a crowded Dock to Apply, then the main window.
source "$(dirname "$0")/lib.sh"
OUT=$T/work/a.mov; LOG=$T/work/a.marks; : > "$LOG"
python3 "$REPO/Tools/store-screenshots/seed.py" messy "$V/messy" >/dev/null
launch messy light
pointer_on; echo "at $((LEFT + 1160)) 640" >&3
rec_on "$OUT"; mark start
sleep 1.8
tap onboarding-start;            sleep 3.4
tap tidy-fewer 150 38;           sleep 1.9
tap tidy-favorites 150 38;       sleep 1.9
tap tidy-byKind 150 38;          sleep 1.7
tap onboarding-continue;         sleep 2.4
tap pick-Reading;                sleep 1.3
tap pick-Reading;                sleep 1.2
tap onboarding-continue;         sleep 2.2
tap onboarding-look-Ocean;       sleep 1.3
tap onboarding-look-Mint;        sleep 1.3
tap onboarding-look-Sunrise;     sleep 1.6
tap onboarding-apply;            sleep 4.2
tap onboarding-done;             sleep 3.2
mark end
rec_off "$OUT"; pointer_off
cat "$OUT.log"; cat "$LOG"
