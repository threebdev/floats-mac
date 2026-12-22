#!/bin/zsh
# Builds Floats.app into build/. Command Line Tools are enough. ./build.sh install also copies it to /Applications.
set -e; cd "$(dirname "$0")"; APP="build/Floats.app"; A="$APP/Contents"
rm -rf "$APP"; mkdir -p "$A/MacOS" "$A/Resources"
swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos14 Sources/*.swift -o "build/Floats-arm64"
swiftc -O -swift-version 5 -parse-as-library -target x86_64-apple-macos14 Sources/*.swift -o "build/Floats-x86_64"
lipo -create build/Floats-arm64 build/Floats-x86_64 -output "$A/MacOS/Floats"; rm build/Floats-arm64 build/Floats-x86_64
[[ -f build/Floats.icns ]] || swift Icon/make_icon.swift build
cp build/Floats.icns "$A/Resources/Floats.icns"
cat > "$A/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Floats</string><key>CFBundleIdentifier</key><string>dev.threeb.floats</string>
<key>CFBundleName</key><string>Floats</string><key>CFBundleDisplayName</key><string>Floats</string>
<key>CFBundleIconFile</key><string>Floats</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>1.0.1</string><key>CFBundleVersion</key><string>2</string>
<key>LSMinimumSystemVersion</key><string>14.0</string><key>LSUIElement</key><true/>
<key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict></plist>
P
# Signed with a personal "Floats Local" certificate if there is one (macOS then keeps Accessibility across
# rebuilds), or with a Developer ID; otherwise ad hoc.
ID=-
security find-identity -v -p codesigning | grep -q "Developer ID Application" && ID="$(security find-identity -v -p codesigning | grep -m1 'Developer ID Application' | sed 's/.*"\(.*\)"/\1/')"
[[ $ID == - ]] && security find-certificate -c "Floats Local" >/dev/null 2>&1 && ID="Floats Local"
TS=--timestamp=none; [[ $ID == Developer\ ID* ]] && TS=--timestamp  # Apple's notary service needs a real timestamp
codesign -f -o runtime $TS -s "$ID" "$APP"; echo "built: $PWD/$APP (signed: $ID)"
if [[ $1 == install ]]; then
  pkill -x Floats || true; sleep 0.5
  rm -rf /Applications/Floats.app; cp -R "$APP" /Applications/; echo "installed: /Applications/Floats.app"
fi
