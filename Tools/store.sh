#!/bin/zsh
# Makes the App Store edition, which is in English only: a copy of the sources with one language (Tools/edition.py), an archive of it
# for both kinds of Mac, then a search for anything Apple's rules leave no room for and for anything in another language.
#   Tools/store.sh [FOLDER]           copy, archive and scan; signed for this Mac only, nothing leaves it
#   Tools/store.sh --debug [FOLDER]   copy and build the variant with the checks in it, see Docs/DEVELOPMENT.md
#   Tools/store.sh --scan APP         only the scan, of an app that is already there
# FOLDER is for derived data, /private/tmp/makista-store unless named. The copy is in FOLDER/source.
# Exporting and uploading are at the end, as steps you take yourself.
set -e
cd "${0:A:h}/.."; OUT=$PWD/build/store; ARCHIVE=$OUT/Makista.xcarchive; EDITION=$PWD/Tools/edition.py

scan() {
  local app=$1 x=$1/Contents/MacOS/Makista bad=0 found arch
  say() { echo "FOUND  $1"; bad=1 }
  [ -x "$x" ] || { echo "No app at $app"; return 1 }
  for arch in $(lipo -archs "$x"); do
    # Words that only the left-out parts use: private frameworks, symbols looked up by name, other programs, the Mac's Dock.
    found=$(strings -a -arch $arch "$x" | grep -E 'PrivateFrameworks|/usr/s?bin/|/usr/libexec|/usr/local/|/opt/homebrew|^/s?bin/|osascript|pmset|killall|system_profiler|xcode-select|xcrun|simctl|docker\.sock|com\.apple\.dock([^a-z]|$)|/\.Trash|spotify|DisplayServices|CoreBrightness|KeyboardBrightness|MultitouchSupport|MTDevice|MTActuator|CGSGetSymbolicHotKey|CGSIsSymbolicHotKey|CoreDockSendNotification|SACLockScreen|IOPSCopyPowerSourcesByType|IOHIDEventSystemClient|IOHIDServiceClient|IOHIDEventGetFloat|Privacy_Accessibility|\.claude/|codex/sessions' | sort -u || true)
    [ -z "$found" ] || say "$arch, text: ${found//$'\n'/ | }"
    # Calls the edition must not make: accessibility, event taps, other apps' windows, starting programs, a terminal.
    found=$(nm -u -arch $arch "$x" | grep -E '_AXUIElement|_AXIsProcessTrusted|_AXValue|_CGEventTap|_CGEventPost|_CGEventCreate|_CGWindowListC|_dlopen|OBJC_CLASS_\$_(NSTask|NSUserUnixTask|NSAppleScript)|_posix_spawn|_forkpty|_openpty|_execv|_popen|_system$' | sort -u || true)
    [ -z "$found" ] || say "$arch, call: ${found//$'\n'/ | }"
    # Left out by choice: lyrics, which need a licence, names Apple doesn't document that have a public stand-in, and a button that steers the answer to macOS's question.
    found=$(strings -a -arch $arch "$x" | grep -E '[Ll]yric|lrclib|screenIsLocked|screenIsUnlocked|memorystatus_vm_pressure|ical://|Allow Camera' | sort -u || true)
    [ -z "$found" ] || say "$arch, left out by choice: ${found//$'\n'/ | }"
    # App Review looks for these two in the app itself.
    for found in https://abolfazlirani.github.io/makista-site/privacy/ https://abolfazlirani.github.io/makista-site/support/; do
      strings -a -arch $arch "$x" | grep -F "$found" > /dev/null || say "$arch, no link to $found"
    done
    # Test code has no place in it either.
    found=$(nm -a -arch $arch "$x" 2>/dev/null | grep -E 'SelfTest|StoreTest|StoreChecks|StoreStage|WidgetShots|IslandCheck|DockTest|WakeNetwork|WakeData|WakeMenu|remoteDesktopQuestion' | head -3 || true)
    [ -z "$found" ] || say "$arch, test code: ${found//$'\n'/ | }"
  done
  # Only Apple's own libraries, and none of the private ones.
  found=$(otool -L "$x" | tail -n +2 | awk '/^\t/{print $1}' | grep -vE '^(/usr/lib/|/System/Library/Frameworks/)' | sort -u || true)
  [ -z "$found" ] || say "library: ${found//$'\n'/ | }"
  local rights=$(codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -convert xml1 -o - - 2>/dev/null | tr -d '\n\t')
  [[ $rights == *'<key>com.apple.security.app-sandbox</key><true/>'* ]] || say "the sandbox entitlement is missing"
  [[ $rights != *temporary-exception* ]] || say "a temporary exception to the sandbox"
  [[ $rights != *get-task-allow* ]] || say "the build can be debugged by others"
  # The sandbox lets Music be asked through scripting-targets; the hardened runtime refuses it all the same without the other key, and macOS never asks the user.
  if [[ $rights == *scripting-targets* && $(codesign -dv "$app" 2>&1) == *flags=*runtime* && $rights != *'<key>com.apple.security.automation.apple-events</key><true/>'* ]]; then say "Music can't be asked: no automation entitlement beside the hardened runtime"; fi
  [[ $(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist") == [1-9]* ]] || say "a version below 1"
  [ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = app.makista.store ] || say "another bundle identifier"
  [ -f "$app/Contents/Resources/PrivacyInfo.xcprivacy" ] || say "no privacy manifest"
  codesign --verify --deep --strict "$app" || say "the signature is broken"
  # One language. Short strings hide inside the instructions, where no search finds them: the check of the sources is what rules those out.
  python3 "$EDITION" scan "$app" || bad=1
  [ $bad = 0 ] && echo "SCAN: clean, $(lipo -archs "$x")" || { echo "SCAN: not fit for the App Store"; return 1 }
}

if [ "$1" = --scan ]; then scan "$2"; exit; fi
if [ "$1" = --debug ]; then DEBUG=1; shift; fi
D=${1:-/private/tmp/makista-store}; SOURCE=$D/source; mkdir -p "$D"
python3 "$EDITION" copy "$SOURCE"
if [ -n "$DEBUG" ]; then
  xcodebuild -project "$SOURCE/Makista.xcodeproj" -scheme "Makista App Store" -configuration AppStoreDebug -derivedDataPath "$D" -jobs 4 build -quiet > "$D/debug.txt" 2>&1 \
    || { grep -E "error:" "$D/debug.txt" | sort -u | cut -c1-260 | head -40; tail -6 "$D/debug.txt" | cut -c1-260; exit 1 }
  echo "$D/Build/Products/AppStoreDebug/Makista.app"; exit
fi

rm -rf "$ARCHIVE"; mkdir -p "$OUT"
xcodebuild archive -project "$SOURCE/Makista.xcodeproj" -scheme "Makista App Store" -configuration AppStore -archivePath "$ARCHIVE" -derivedDataPath "$D" -destination generic/platform=macOS \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO CODE_SIGN_IDENTITY=- OTHER_CODE_SIGN_FLAGS=--timestamp=none -quiet > "$D/log.txt" 2>&1 \
  || { grep -E "error:" "$D/log.txt" | sort -u | cut -c1-260 | head -20; tail -6 "$D/log.txt" | cut -c1-260; exit 1 }
scan "$ARCHIVE/Products/Applications/Makista.app"
# The archive also takes the names for crash reports to Apple.
python3 "$EDITION" scan "$ARCHIVE"
echo "$ARCHIVE"

# The next steps need your Apple Developer team, a signed-in Xcode and an app record in App Store Connect. Take them one at a time.
#
#   export MAKISTA_TEAM=XXXXXXXXXX          # the team identifier, from developer.apple.com, Membership
#
# 1. The same archive, signed by the team. It is made from the copy, never from Makista.xcodeproj itself:
#   xcodebuild archive -project /private/tmp/makista-store/source/Makista.xcodeproj -scheme "Makista App Store" -configuration AppStore -archivePath build/store/Makista.xcarchive \
#     -destination generic/platform=macOS ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
#     CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development" DEVELOPMENT_TEAM="$MAKISTA_TEAM" -allowProvisioningUpdates
#
# 2. A package for the App Store, still only on this Mac:
#   plutil -create xml1 build/store/Export.plist
#   plutil -insert method -string app-store-connect build/store/Export.plist
#   plutil -insert destination -string export build/store/Export.plist
#   plutil -insert signingStyle -string automatic build/store/Export.plist
#   plutil -insert teamID -string "$MAKISTA_TEAM" build/store/Export.plist
#   xcodebuild -exportArchive -archivePath build/store/Makista.xcarchive -exportPath build/store/export -exportOptionsPlist build/store/Export.plist -allowProvisioningUpdates
#   Look at it once more. Unpack the package and run:  Tools/store.sh --scan <Makista.app>
#
# 3. The upload. After this Apple has the build:
#   plutil -replace destination -string upload build/store/Export.plist
#   xcodebuild -exportArchive -archivePath build/store/Makista.xcarchive -exportPath build/store/upload -exportOptionsPlist build/store/Export.plist -allowProvisioningUpdates
