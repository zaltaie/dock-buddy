#!/bin/zsh
# Renders the app icons for the scroll story (website/public/assets/apps) from this Mac.
# Light icons come from each app's own icon file; dark icons from the system, so run it while
# the Mac is in Dark Mode with the icon style on Default (System Settings → Appearance).
# Only Apple's own apps, so no other company's logo appears on the site. Needs cwebp (brew install webp).
#
# Usage: website/tools/icons.sh            (all the icons dock.js uses)
#        website/tools/icons.sh maps=/System/Applications/Maps.app   (add or replace one)
set -euo pipefail
cd "${0:A:h}"
OUT=../public/assets/apps
TMP=$(mktemp -d)
A=/System/Applications
DEFAULT=(
  finder=/System/Library/CoreServices/Finder.app safari=/System/Cryptexes/App/System/Applications/Safari.app photos=$A/Photos.app
  messages=$A/Messages.app mail=$A/Mail.app facetime=$A/FaceTime.app contacts=$A/Contacts.app
  calendar=$A/Calendar.app notes=$A/Notes.app reminders=$A/Reminders.app freeform=$A/Freeform.app textedit=$A/TextEdit.app preview=$A/Preview.app
  music=$A/Music.app tv=$A/TV.app podcasts=$A/Podcasts.app news=$A/News.app games=$A/Games.app
  "settings=$A/System Settings.app" calculator=$A/Calculator.app clock=$A/Clock.app weather=$A/Weather.app
  terminal=$A/Utilities/Terminal.app "activity=$A/Utilities/Activity Monitor.app"
)
APPS=("${@:-${DEFAULT[@]}}")
TRASH=/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/TrashIcon.icns

light=("trash=$TRASH"); dark=("trash=$TRASH")
for pair in "${APPS[@]}"; do
  name=${pair%%=*}; app=${pair#*=}
  icon=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$app/Contents/Info.plist")
  light+=("$name=$app/Contents/Resources/${icon%.icns}.icns"); dark+=("$name=$app")
done
mkdir -p $TMP/light $TMP/dark $OUT/light $OUT/dark
swift render-icon.swift $TMP/light 160 "${light[@]}"
swift render-icon.swift $TMP/dark 160 "${dark[@]}"
for mode in light dark; do
  for f in $TMP/$mode/*.png; do cwebp -quiet -q 88 -alpha_q 100 "$f" -o "$OUT/$mode/${${f:t}%.png}.webp"; done
done
rm -rf $TMP
echo "Icons in website/public/assets/apps. Look at them before you push: a few apps' icon files draw badly in light mode."
