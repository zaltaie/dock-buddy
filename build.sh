#!/bin/zsh
# Builds "Dock Buddy.app".
#   ./build.sh             build/Dock Buddy.app, for use on this Mac or outside the store
#   ./build.sh --install   and copy it to /Applications
#   ./build.sh --store     build/store/Dock Buddy.app: the Mac App Store edition (App Sandbox)
#   ./build.sh --testflight  archive the Mac App Store edition with Xcode and upload it to App Store
#                          Connect for TestFlight (signs with the account in Xcode → Settings → Accounts).
#                          Raise CURRENT_PROJECT_VERSION in Resources/Version.xcconfig first.
#   ./build.sh --dmg       build/Dock-Buddy.dmg to share: the full edition (no sandbox, no helper),
#                          signed with the team's Developer ID and notarized by Apple, so it opens on
#                          any Mac with macOS 26 without a warning. Publish it with
#                          gh release create v<version> build/Dock-Buddy.dmg
#
# The store edition reads these from the environment:
#   BUNDLE_ID        the app's identifier in App Store Connect (default: the one in Info.plist)
#   TEAM_ID          your Apple Developer team, for the identifiers App Store Connect checks
#   SIGN_APP         "Apple Distribution: Name (TEAM)"; default is ad-hoc, which runs on this Mac only
#   SIGN_INSTALLER   "3rd Party Mac Developer Installer: Name (TEAM)"; set it to also make the .pkg to upload
#   PROFILE          path to the Mac App Store provisioning profile to embed
set -euo pipefail
cd "${0:A:h}"

STORE=0; INSTALL=0; TESTFLIGHT=0; DMG=0
for arg in "$@"; do
  case "$arg" in
    --store) STORE=1 ;;
    --install) INSTALL=1 ;;
    --testflight) TESTFLIGHT=1 ;;
    --dmg) DMG=1 ;;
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

if (( DMG )); then
  # The same Xcode project, minus the App Sandbox: this edition writes the Dock's settings itself.
  command -v xcodegen >/dev/null || { echo "Needs XcodeGen: brew install xcodegen" >&2; exit 1; }
  xcodegen generate --quiet
  ARCHIVE="build/DockBuddy-$VERSION-$BUILD-direct.xcarchive"
  rm -rf "$ARCHIVE" build/direct build/notarized build/dmg
  xcodebuild -project DockBuddy.xcodeproj -scheme DockBuddy -configuration Release \
    -destination 'generic/platform=macOS' -archivePath "$ARCHIVE" -allowProvisioningUpdates -quiet archive \
    CODE_SIGN_ENTITLEMENTS="" ENABLE_APP_SANDBOX=NO
  # Xcode signs it with Developer ID (it makes the certificate if it's missing, using the account in
  # Xcode → Settings → Accounts) and sends it to Apple's notary service.
  xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist Resources/ExportOptions-DeveloperID.plist \
    -exportPath build/direct -allowProvisioningUpdates
  echo "Waiting for Apple to notarize it (usually a few minutes)…"
  for try in {1..60}; do
    xcodebuild -exportNotarizedApp -archivePath "$ARCHIVE" -exportPath build/notarized >/dev/null 2>&1 && break
    (( try == 60 )) && { echo "Not notarized after 30 minutes. Check Xcode → Window → Organizer." >&2; exit 1; }
    sleep 30
  done
  NOTARIZED="build/notarized/Dock Buddy.app"
  xcrun stapler validate "$NOTARIZED"
  spctl --assess --type execute "$NOTARIZED"
  # The app and a link to Applications, to drag it onto.
  mkdir -p build/dmg
  cp -R "$NOTARIZED" build/dmg/
  ln -s /Applications build/dmg/Applications
  hdiutil create -volname "Dock Buddy" -srcfolder build/dmg -fs HFS+ -format ULFO -ov build/Dock-Buddy.dmg >/dev/null
  echo "Built build/Dock-Buddy.dmg (Dock Buddy $VERSION, notarized)"
  exit 0
fi

# Universal: macOS 26 still runs on some Intel Macs.
ARCHS=(--arch arm64 --arch x86_64)
swift build -c release $ARCHS
BIN="$(swift build -c release $ARCHS --show-bin-path)/DockBuddy"

OUT=build; (( STORE )) && OUT=build/store
APP="$OUT/Dock Buddy.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/DockBuddy"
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
