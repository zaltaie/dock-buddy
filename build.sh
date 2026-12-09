#!/bin/zsh
# Builds "Dock Buddy.app".
#   ./build.sh             build/Dock Buddy.app, for use on this Mac or outside the store
#   ./build.sh --install   and copy it to /Applications
#   ./build.sh --store     build/store/Dock Buddy.app: the Mac App Store edition (App Sandbox)
#   ./build.sh --testflight  archive the Mac App Store edition with Xcode and upload it to App Store
#                          Connect for TestFlight (signs with the account in Xcode → Settings → Accounts).
#                          Raise CURRENT_PROJECT_VERSION in Resources/Version.xcconfig first.
#   ./build.sh --dmg       the two downloads to share, one for each kind of Mac:
#                            build/Dock-Buddy.dmg        Apple silicon (M1 and later)
#                            build/Dock-Buddy-Intel.dmg  Intel
#                          Each holds only its Mac's code. The edition people download (no sandbox, no
#                          helper, updates itself with Sparkle), signed with the team's Developer ID
#                          and notarized by Apple, so it opens on macOS 13 or later without a warning.
#                          Each opens to a window with the app, Applications and art (Tools/dmg).
#   ./build.sh --release   publish both DMGs as GitHub release v<version>, with the signed appcast.xml
#                          that tells everyone's copy about the one for their Mac. Steps: Documentation/RELEASING.md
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

# The two downloads: Apple silicon keeps the name every link already uses; Intel has its own.
ARCHS_BUILT=(arm64 x86_64)
dmg_for() { [[ "$1" == arm64 ]] && echo build/Dock-Buddy.dmg || echo build/Dock-Buddy-Intel.dmg; }
kind_of() { [[ "$1" == arm64 ]] && echo "Apple silicon" || echo "Intel"; }

if (( DMG )); then
  # DockBuddyDirect (project.yml): the same code without the App Sandbox, plus Sparkle. Built once
  # for each kind of Mac, so each download carries half the code (project.yml thins Sparkle too).
  command -v xcodegen >/dev/null || { echo "Needs XcodeGen: brew install xcodegen" >&2; exit 1; }
  xcodegen generate --quiet
  rm -rf build/direct build/notarized build/dmg build/Dock-Buddy.dmg build/Dock-Buddy-Intel.dmg
  for arch in $ARCHS_BUILT; do
    ARCHIVE="build/DockBuddy-$VERSION-$BUILD-direct-$arch.xcarchive"
    rm -rf "$ARCHIVE"
    echo "Building for $(kind_of $arch)…"
    xcodebuild -project DockBuddy.xcodeproj -scheme DockBuddyDirect -configuration Release \
      -destination 'generic/platform=macOS' -archivePath "$ARCHIVE" \
      -clonedSourcePackagesDirPath build/SourcePackages -allowProvisioningUpdates -quiet archive \
      ARCHS="$arch" ONLY_ACTIVE_ARCH=NO
    # Xcode signs it with Developer ID (it makes the certificate if it's missing, using the account in
    # Xcode → Settings → Accounts) and sends it to Apple's notary service. Both go before waiting
    # on either, so Apple checks them side by side.
    xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist Resources/ExportOptions-DeveloperID.plist \
      -exportPath "build/direct/$arch" -allowProvisioningUpdates
  done
  echo "Waiting for Apple to notarize both (usually a few minutes, longer the first time)…"
  for arch in $ARCHS_BUILT; do
    ARCHIVE="build/DockBuddy-$VERSION-$BUILD-direct-$arch.xcarchive"
    for try in {1..120}; do
      xcodebuild -exportNotarizedApp -archivePath "$ARCHIVE" -exportPath "build/notarized/$arch" >/dev/null 2>&1 && break
      (( try == 120 )) && { echo "Not notarized after an hour. Check Xcode → Window → Organizer." >&2; exit 1; }
      sleep 30
    done
    NOTARIZED="build/notarized/$arch/Dock Buddy.app"
    xcrun stapler validate "$NOTARIZED"
    spctl --assess --type execute "$NOTARIZED"
    # Every binary inside, Sparkle's included, holds this Mac's code and nothing else.
    find "$NOTARIZED" -type f -print0 | while IFS= read -r -d '' f; do
      archs="$(lipo -archs "$f" 2>/dev/null)" || continue
      [[ "$archs" == "$arch" ]] || { echo "$f is built for $archs, not just $arch" >&2; exit 1; }
    done
    # The window people see: the app, a link to Applications to drag it onto, and the art between
    # them (Tools/dmg).
    Tools/dmg/make-dmg.sh "$NOTARIZED" "$(dmg_for $arch)" >/dev/null
    echo "Built $(dmg_for $arch) for $(kind_of $arch) Macs ($(du -h "$(dmg_for $arch)" | cut -f1))"
  done
  echo "Dock Buddy $VERSION, build $BUILD, notarized. Publish both: ./build.sh --release"
  exit 0
fi

if (( RELEASE )); then
  TAG="v$VERSION"; NOTES=Documentation/RELEASE_NOTES.md
  for arch in $ARCHS_BUILT; do
    DMG_FILE="$(dmg_for $arch)"
    [[ -f "$DMG_FILE" ]] || { echo "No $DMG_FILE yet: run ./build.sh --dmg first" >&2; exit 1; }
    # Each DMG must hold this version, for its own kind of Mac, or copies would be told about the wrong one.
    MOUNT="$(mktemp -d)"
    hdiutil attach -nobrowse -readonly -mountpoint "$MOUNT" "$DMG_FILE" >/dev/null
    INSIDE="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$MOUNT/Dock Buddy.app/Contents/Info.plist")"
    FEED="$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' "$MOUNT/Dock Buddy.app/Contents/Info.plist" 2>/dev/null || true)"
    CODE="$(lipo -archs "$MOUNT/Dock Buddy.app/Contents/MacOS/Dock Buddy")"
    hdiutil detach "$MOUNT" >/dev/null
    [[ "$INSIDE" == "$BUILD" ]] || { echo "$DMG_FILE holds build $INSIDE, not $BUILD: run ./build.sh --dmg again" >&2; exit 1; }
    [[ -n "$FEED" ]] || { echo "The app in $DMG_FILE has no update feed: build it with ./build.sh --dmg" >&2; exit 1; }
    [[ "$CODE" == "$arch" ]] || { echo "$DMG_FILE is built for $CODE, not $arch: run ./build.sh --dmg again" >&2; exit 1; }
  done
  gh release view "$TAG" -R "$REPO" >/dev/null 2>&1 && {
    echo "$TAG is already released. Raise MARKETING_VERSION and CURRENT_PROJECT_VERSION in Resources/Version.xcconfig" >&2; exit 1; }
  [[ -s "$NOTES" ]] || { echo "Write what's new in $NOTES first" >&2; exit 1; }
  # Sparkle offers an update only when its build number is higher than the one installed.
  LIVE="$(curl -fsSL "https://github.com/$REPO/releases/latest/download/appcast.xml" 2>/dev/null \
    | sed -n 's/.*<sparkle:version>\([0-9]*\)<.*/\1/p' | head -1)"
  [[ -z "$LIVE" ]] || (( BUILD > LIVE )) || {
    echo "Build $BUILD isn't newer than the released build $LIVE: raise CURRENT_PROJECT_VERSION in Resources/Version.xcconfig" >&2; exit 1; }
  [[ -x "$SPARKLE_BIN/sign_update" ]] || { echo "No Sparkle tools: run ./build.sh --dmg first" >&2; exit 1; }

  # The appcast: one item for each kind of Mac, each signed with the key in the login keychain
  # (its public half is SUPublicEDKey in Resources/Updates.plist). Every copy reads this one feed.
  # Sparkle skips an item an Intel Mac can't run (hardwareRequirements arm64) and, between two of
  # the same version, takes the first: Apple silicon Macs get the Apple silicon item, Intel Macs
  # the Intel one. Copies from before the split (both kinds in one app) move to their own.
  SIGNATURE_ARM="$("$SPARKLE_BIN/sign_update" --account dock-buddy "$(dmg_for arm64)")"
  SIGNATURE_INTEL="$("$SPARKLE_BIN/sign_update" --account dock-buddy "$(dmg_for x86_64)")"
  PUBDATE="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"
  NOTES_HTML="$(sed -E -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/^- (.*)$/<li>\1<\/li>/' -e 's/^([^<].*)$/<p>\1<\/p>/' "$NOTES")"
  cat > build/appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Dock Buddy</title>
    <link>https://github.com/$REPO</link>
    <item>
      <title>Dock Buddy $VERSION</title>
      <pubDate>$PUBDATE</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
      <sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>
      <sparkle:fullReleaseNotesLink>https://github.com/$REPO/releases</sparkle:fullReleaseNotesLink>
      <description><![CDATA[<ul>$NOTES_HTML</ul>]]></description>
      <enclosure url="https://github.com/$REPO/releases/download/$TAG/Dock-Buddy.dmg" $SIGNATURE_ARM type="application/octet-stream"/>
    </item>
    <item>
      <title>Dock Buddy $VERSION</title>
      <pubDate>$PUBDATE</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>https://github.com/$REPO/releases</sparkle:fullReleaseNotesLink>
      <description><![CDATA[<ul>$NOTES_HTML</ul>]]></description>
      <enclosure url="https://github.com/$REPO/releases/download/$TAG/Dock-Buddy-Intel.dmg" $SIGNATURE_INTEL type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML
  xmllint --noout build/appcast.xml
  gh release create "$TAG" "$(dmg_for arm64)" "$(dmg_for x86_64)" build/appcast.xml -R "$REPO" --target main \
    --title "Dock Buddy $VERSION" --notes-file "$NOTES"
  echo "Released $TAG:"
  echo "  Apple silicon  https://github.com/$REPO/releases/latest/download/Dock-Buddy.dmg"
  echo "  Intel          https://github.com/$REPO/releases/latest/download/Dock-Buddy-Intel.dmg"
  exit 0
fi

# Universal, for Apple silicon and Intel, back to macOS 13 Ventura. Optimized for size: the app waits on the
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
  --minimum-deployment-target 13.0 --app-icon AppIcon \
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
