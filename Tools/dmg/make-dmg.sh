#!/bin/zsh
# Packs an app into the DMG people download: a window with the art from background.swift,
# the app on the left and Applications on the right.
#   Tools/dmg/make-dmg.sh "build/notarized/Dock Buddy.app" build/Dock-Buddy.dmg
# Needs Python 3 and swiftc (Xcode). dmgbuild goes in a venv under build/, made on first use.
set -euo pipefail
APP="${1:?usage: make-dmg.sh <Dock Buddy.app> <out.dmg>}"; OUT="${2:?usage: make-dmg.sh <Dock Buddy.app> <out.dmg>}"
HERE="${0:A:h}"; ROOT="${HERE:h:h}"
[[ -d "$APP" ]] || { echo "No app at $APP" >&2; exit 1; }
[[ "$APP" = /* ]] || APP="$PWD/$APP"

TOOLS="$ROOT/build/dmgtools"
DMGBUILD_VERSION=1.6.5
if [[ ! -x "$TOOLS/bin/dmgbuild" ]] || [[ "$("$TOOLS/bin/pip" show dmgbuild 2>/dev/null | sed -n 's/^Version: //p')" != "$DMGBUILD_VERSION" ]]; then
  echo "Setting up dmgbuild $DMGBUILD_VERSION in $TOOLS"
  python3 -m venv "$TOOLS"
  "$TOOLS/bin/pip" install --quiet --disable-pip-version-check "dmgbuild==$DMGBUILD_VERSION"
fi

# The art, drawn fresh at 1x and 2x, then one TIFF holding both so Retina screens get the sharp one.
ART="$ROOT/build/dmg-art"; mkdir -p "$ART"
xcrun swiftc -O "$HERE/background.swift" -o "$TOOLS/background"
"$TOOLS/background" "$ART" >/dev/null
tiffutil -cathidpicheck "$ART/background.png" "$ART/background@2x.png" -out "$ART/background.tiff" >/dev/null 2>&1

rm -f "$OUT"
# (dmgbuild calls hdiutil, which on macOS 27 warns that it's deprecated; those lines are dropped.)
"$TOOLS/bin/dmgbuild" -s "$HERE/settings.py" -D app="$APP" -D background="$ART/background.tiff" "Dock Buddy" "$OUT" \
  2> >(grep -v 'is deprecated' >&2)
# The app must come out exactly as it went in: signed, stapled, nothing added to the bundle.
M="$(mktemp -d)"
hdiutil attach -nobrowse -readonly -mountpoint "$M" "$OUT" >/dev/null 2>&1
codesign --verify --deep --strict "$M/${APP:t}" || { hdiutil detach "$M" >/dev/null 2>&1; echo "The app in $OUT fails codesign --verify" >&2; exit 1; }
hdiutil detach "$M" >/dev/null 2>&1; rmdir "$M"
echo "Built $OUT"
