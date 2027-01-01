#!/bin/zsh
# Makes the copy other people can open: a Release build for both kinds of Mac, signed with a Developer ID, checked by Apple, in a disk image.
#   MAKISTA_TEAM=<team> Tools/release.sh   everything; Xcode must be signed in to that team, and makes the certificate if there is none
#   Tools/release.sh --local               the same without Apple's part, signed for testing on this Mac only
set -e
cd "${0:A:h}/.."; OUT=$PWD/build/release; D=/private/tmp/makista-release; rm -rf "$OUT" $D/image; mkdir -p "$OUT" $D
VERSION=$(awk -F' = ' '/^MARKETING_VERSION/{print $2}' Config/Makista.xcconfig)
run() { "$@" > $D.log 2>&1 || { grep -E "error:" $D.log | sort -u | head -20; tail -6 $D.log; exit 1 } }
XC=(xcodebuild -project Makista.xcodeproj -scheme Makista -configuration Release -derivedDataPath $D -destination generic/platform=macOS ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO)

if [ "$1" = --local ]; then
  ID=$(awk -F' = ' '/^CODE_SIGN_IDENTITY/{print $2}' Config/Local.xcconfig 2>/dev/null) || true; ID=${ID:--}
  run $XC CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO CODE_SIGN_IDENTITY="$ID" OTHER_CODE_SIGN_FLAGS=--timestamp=none build -quiet
  APP=$D/Build/Products/Release/Makista.app
else
  [ -n "$MAKISTA_TEAM" ] || { echo "Set MAKISTA_TEAM to your team identifier."; exit 2 }
  ARCHIVE=$OUT/Makista.xcarchive
  options() { cat > "$OUT/$1.plist" <<< "<?xml version=\"1.0\" encoding=\"UTF-8\"?><!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\"><plist version=\"1.0\"><dict><key>method</key><string>developer-id</string><key>destination</key><string>$1</string><key>signingStyle</key><string>automatic</string><key>teamID</key><string>$MAKISTA_TEAM</string></dict></plist>" }
  run $XC -archivePath "$ARCHIVE" -allowProvisioningUpdates CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM="$MAKISTA_TEAM" CODE_SIGN_IDENTITY="Apple Development" archive -quiet
  # Sends it to Apple's check and waits for the answer, usually a few minutes.
  options upload; run xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUT/upload" -exportOptionsPlist "$OUT/upload.plist" -allowProvisioningUpdates
  for i in {1..240}; do
    xcodebuild -exportNotarizedApp -archivePath "$ARCHIVE" -exportPath "$OUT/app" > $D.log 2>&1 && break
    [ $i = 240 ] && { echo "No answer from Apple yet."; tail -4 $D.log; exit 1 }; sleep 30
  done
  APP=$OUT/app/Makista.app; xcrun stapler validate -q "$APP"; spctl --assess --type execute "$APP"
fi

codesign --verify --deep --strict "$APP"
# Nothing meant only for testing may be in it.
if nm -a "$APP/Contents/MacOS/Makista" 2>/dev/null | grep -qE "SelfTest|LiveTest|DockTest"; then echo "Test code is in the release build"; exit 1; fi
if codesign -d --entitlements - "$APP" 2>/dev/null | grep -q get-task-allow; then echo "The build can be debugged by others"; exit 1; fi

IMAGE="$OUT/Makista.dmg"; ROOM=$D/image; mkdir -p $ROOM; ditto "$APP" $ROOM/Makista.app; ln -s /Applications $ROOM/Applications
hdiutil create -quiet -volname "Makista $VERSION" -srcfolder $ROOM -fs APFS -format ULFO "$IMAGE"
(cd "$OUT" && shasum -a 256 *.dmg > SHA256.txt)
echo "$VERSION | $(lipo -archs "$APP/Contents/MacOS/Makista") | $(du -h "$IMAGE" | cut -f1) | $IMAGE"
