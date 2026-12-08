#!/bin/zsh
# Builds "Dock Buddy.app".
#   ./build.sh             build/Dock Buddy.app, for use on this Mac or outside the store
#   ./build.sh --install   and copy it to /Applications
#   ./build.sh --store     build/store/Dock Buddy.app: the Mac App Store edition (App Sandbox)
#   ./build.sh --testflight  archive the Mac App Store edition with Xcode and upload it to App Store
#                          Connect for TestFlight (signs with the account in Xcode → Settings → Accounts).
#                          Raise CURRENT_PROJECT_VERSION in Resources/Version.xcconfig first.
#   ./build.sh --dmg       build/Dock-Buddy.dmg to share: the edition people download (no sandbox, no
#                          helper, updates itself with Sparkle), signed with the team's Developer ID
#                          and notarized by Apple, so it opens on any Mac with macOS 26 without a warning.
#                          It opens to a window with the app, Applications and art (Tools/dmg).
#   ./build.sh --release   publish build/Dock-Buddy.dmg as GitHub release v<version>, with the signed
#                          appcast.xml that tells everyone's copy about it. Steps: Documentation/RELEASING.md
#
# The store edition reads these from the environment:
#   BUNDLE_ID        the app's identifier in App Store Connect (default: the one in Info.plist)
#   TEAM_ID          your Apple Developer team, for the identifiers App Store Connect checks
#   SIGN_APP         "Apple Distribution: Name (TEAM)"; default is ad-hoc, which runs on this Mac only
#   SIGN_INSTALLER   "3rd Party Mac Developer Installer: Name (TEAM)"; set it to also make the .pkg to upload
#   PROFILE          path to the Mac App Store provisioning profile to embed
set -euo pipefail
cd "${0:A:h}"

STORE=0; INSTALL=0; TESTFLIGHT=0; DMG=0; RELEASE=0
for arg in "$@"; do
  case "$arg" in
    --store) STORE=1 ;;
    --install) INSTALL=1 ;;
    --testflight) TESTFLIGHT=1 ;;
    --dmg) DMG=1 ;;
    --release) RELEASE=1 ;;
    *) echo "Unknown option $arg" >&2; exit 1 ;;
  esac
done

# The version, from the one file both builds read.
setting() { sed -n "s/^$1 *= *//p" Resources/Version.xcconfig; }
VERSION="$(setting MARKETING_VERSION)"; BUILD="$(setting CURRENT_PROJECT_VERSION)"

if (( TESTFLIGHT )); then
  # Xcode signs with your team's Apple Distribution certificate and a Mac App Store profile
  # (it makes both if they're missing), builds the .pkg and uploads it.
  command -v xcodegen >/dev/null || { echo "Needs XcodeGen: brew install xcodegen" >&2; exit 1; }
  xcodegen generate --quiet
  ARCHIVE="build/DockBuddy-$VERSION-$BUILD.xcarchive"
  rm -rf "$ARCHIVE" build/export
  xcodebuild -project DockBuddy.xcodeproj -scheme DockBuddy -configuration Release \
    -destination 'generic/platform=macOS' -archivePath "$ARCHIVE" -allowProvisioningUpdates -quiet archive
  xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist Resources/ExportOptions.plist \
    -exportPath build/export -allowProvisioningUpdates
  echo "Uploaded Dock Buddy $VERSION ($BUILD). It shows in TestFlight once App Store Connect has processed it."
  exit 0
fi

REPO=zaltaie/dock-buddy
SPARKLE_BIN=build/SourcePackages/artifacts/sparkle/Sparkle/bin

if (( DMG )); then
  # DockBuddyDirect (project.yml): the same code without the App Sandbox, plus Sparkle.
  command -v xcodegen >/dev/null || { echo "Needs XcodeGen: brew install xcodegen" >&2; exit 1; }
  xcodegen generate --quiet
  ARCHIVE="build/DockBuddy-$VERSION-$BUILD-direct.xcarchive"
  rm -rf "$ARCHIVE" build/direct build/notarized build/dmg build/Dock-Buddy.dmg
  xcodebuild -project DockBuddy.xcodeproj -scheme DockBuddyDirect -configuration Release \
    -destination 'generic/platform=macOS' -archivePath "$ARCHIVE" \
    -clonedSourcePackagesDirPath build/SourcePackages -allowProvisioningUpdates -quiet archive
  # Xcode signs it with Developer ID (it makes the certificate if it's missing, using the account in
  # Xcode → Settings → Accounts) and sends it to Apple's notary service.
  xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist Resources/ExportOptions-DeveloperID.plist \
    -exportPath build/direct -allowProvisioningUpdates
  echo "Waiting for Apple to notarize it (usually a few minutes, longer the first time)…"
  for try in {1..120}; do
    xcodebuild -exportNotarizedApp -archivePath "$ARCHIVE" -exportPath build/notarized >/dev/null 2>&1 && break
    (( try == 120 )) && { echo "Not notarized after an hour. Check Xcode → Window → Organizer." >&2; exit 1; }
    sleep 30
  done
  NOTARIZED="build/notarized/Dock Buddy.app"
  xcrun stapler validate "$NOTARIZED"
  spctl --assess --type execute "$NOTARIZED"
  # The window people see: the app, a link to Applications to drag it onto, and the art between
  # them (Tools/dmg).
  Tools/dmg/make-dmg.sh "$NOTARIZED" build/Dock-Buddy.dmg >/dev/null
  echo "Built build/Dock-Buddy.dmg (Dock Buddy $VERSION, build $BUILD, notarized). Publish it: ./build.sh --release"
  exit 0
fi

if (( RELEASE )); then
  DMG_FILE=build/Dock-Buddy.dmg; TAG="v$VERSION"; NOTES=Documentation/RELEASE_NOTES.md
  [[ -f "$DMG_FILE" ]] || { echo "No $DMG_FILE yet: run ./build.sh --dmg first" >&2; exit 1; }
  # The DMG must hold this version, or everyone's copy would be told about the wrong one.
  MOUNT="$(mktemp -d)"
  hdiutil attach -nobrowse -readonly -mountpoint "$MOUNT" "$DMG_FILE" >/dev/null
  INSIDE="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$MOUNT/Dock Buddy.app/Contents/Info.plist")"
  FEED="$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' "$MOUNT/Dock Buddy.app/Contents/Info.plist" 2>/dev/null || true)"
  hdiutil detach "$MOUNT" >/dev/null
  [[ "$INSIDE" == "$BUILD" ]] || { echo "The DMG holds build $INSIDE, not $BUILD: run ./build.sh --dmg again" >&2; exit 1; }
  [[ -n "$FEED" ]] || { echo "The app in the DMG has no update feed: build it with ./build.sh --dmg" >&2; exit 1; }
  gh release view "$TAG" -R "$REPO" >/dev/null 2>&1 && {
    echo "$TAG is already released. Raise MARKETING_VERSION and CURRENT_PROJECT_VERSION in Resources/Version.xcconfig" >&2; exit 1; }
  [[ -s "$NOTES" ]] || { echo "Write what's new in $NOTES first" >&2; exit 1; }
  # Sparkle offers an update only when its build number is higher than the one installed.
  LIVE="$(curl -fsSL "https://github.com/$REPO/releases/latest/download/appcast.xml" 2>/dev/null \
    | sed -n 's/.*<sparkle:version>\([0-9]*\)<.*/\1/p' | head -1)"
  [[ -z "$LIVE" ]] || (( BUILD > LIVE )) || {
    echo "Build $BUILD isn't newer than the released build $LIVE: raise CURRENT_PROJECT_VERSION in Resources/Version.xcconfig" >&2; exit 1; }
  [[ -x "$SPARKLE_BIN/sign_update" ]] || { echo "No Sparkle tools: run ./build.sh --dmg first" >&2; exit 1; }

  # The appcast: one item, the version in this DMG, signed with the key in the login keychain
  # (its public half is SUPublicEDKey in Resources/Updates.plist).
  SIGNATURE="$("$SPARKLE_BIN/sign_update" --account dock-buddy "$DMG_FILE")"
  NOTES_HTML="$(sed -E -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/^- (.*)$/<li>\1<\/li>/' -e 's/^([^<].*)$/<p>\1<\/p>/' "$NOTES")"
  cat > build/appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Dock Buddy</title>
    <link>https://github.com/$REPO</link>
    <item>
      <title>Dock Buddy $VERSION</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>https://github.com/$REPO/releases</sparkle:fullReleaseNotesLink>
      <description><![CDATA[<ul>$NOTES_HTML</ul>]]></description>
      <enclosure url="https://github.com/$REPO/releases/download/$TAG/Dock-Buddy.dmg" $SIGNATURE type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML
  xmllint --noout build/appcast.xml
  gh release create "$TAG" "$DMG_FILE" build/appcast.xml -R "$REPO" --target main \
    --title "Dock Buddy $VERSION" --notes-file "$NOTES"
  echo "Released $TAG: https://github.com/$REPO/releases/latest/download/Dock-Buddy.dmg"
  exit 0
fi

# Universal: macOS 26 still runs on some Intel Macs. Optimized for size: the app waits on the
# disk and SwiftUI, not on its own code, and -Osize makes the binary a tenth smaller.
ARCHS=(--arch arm64 --arch x86_64 -Xswiftc -Osize)
swift build -c release $ARCHS
BIN="$(swift build -c release $ARCHS --show-bin-path)/DockBuddy"

OUT=build; (( STORE )) && OUT=build/store
APP="$OUT/Dock Buddy.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/DockBuddy"
strip "$APP/Contents/MacOS/DockBuddy"   # symbols are for the debugger: 8.8 MB → 3 MB, as Xcode's archive strips
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/PrivacyInfo.xcprivacy "$APP/Contents/Resources/"   # collects nothing, tracks no one
# Info.plist names Xcode build settings; fill them in. local.dockbuddy keeps the settings of the
# copy you've been running; the store's identifier is com.zaltaie.dockbuddy (project.yml).
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier ${BUNDLE_ID:-local.dockbuddy}" \
  -c "Set :CFBundleExecutable DockBuddy" -c "Set :CFBundleShortVersionString $VERSION" \
  -c "Set :CFBundleVersion $BUILD" "$APP/Contents/Info.plist"

# The icon is an Icon Composer document (open Resources/AppIcon.icon in Icon Composer to edit it).
# actool turns it into the Liquid Glass icon (Assets.car) plus an .icns.
# Absolute paths: actool runs in a helper that doesn't share this folder.
xcrun actool "$PWD/Resources/AppIcon.icon" --compile "$PWD/$APP/Contents/Resources" --platform macosx \
  --minimum-deployment-target 26.0 --app-icon AppIcon \
  --output-partial-info-plist "$PWD/build/icon-info.plist" >/dev/null
[[ -f "$APP/Contents/Resources/Assets.car" ]] || { echo "actool didn't build the icon" >&2; exit 1; }

if (( STORE )); then
  # The App Sandbox, plus the two identifiers App Store Connect matches against the profile.
  ENT="$OUT/Store.entitlements"
  cp Resources/Store.entitlements "$ENT"
  if [[ -n "${TEAM_ID:-}" ]]; then
    ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")"
    /usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $TEAM_ID.$ID" \
                            -c "Add :com.apple.developer.team-identifier string $TEAM_ID" "$ENT"
  fi
  [[ -n "${PROFILE:-}" ]] && cp "$PROFILE" "$APP/Contents/embedded.provisionprofile"
  codesign --force --sign "${SIGN_APP:--}" --entitlements "$ENT" "$APP"
  echo "Built $APP (App Sandbox)"
  if [[ -n "${SIGN_INSTALLER:-}" ]]; then
    productbuild --component "$APP" /Applications --sign "$SIGN_INSTALLER" "$OUT/Dock Buddy.pkg"
    echo "Built $OUT/Dock Buddy.pkg: upload it with Transporter or xcrun altool"
  fi
else
  codesign --force --sign - "$APP"
  echo "Built $APP"
fi

if (( INSTALL )); then
  pkill -x DockBuddy 2>/dev/null || true
  rm -rf "/Applications/Dock Buddy.app"
  cp -R "$APP" /Applications/
  echo "Installed /Applications/Dock Buddy.app"
fi
