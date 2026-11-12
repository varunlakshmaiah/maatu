#!/usr/bin/env bash
# Builds Maatu.app into mac/build/. Usage: mac/build.sh [--run]
# Signs with the "Maatu Dev" identity when it exists (override with MAATU_SIGN_ID), so macOS keeps the
# Accessibility and Microphone grants across rebuilds. Without it the build is ad-hoc signed and the
# grants reset on every build.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
bin="$(swift build -c release --show-bin-path)"
app="build/Maatu.app"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Maatu" "$app/Contents/MacOS/Maatu"
# Resource bundles of the Swift package dependencies.
find "$bin" -maxdepth 1 -name '*.bundle' -exec cp -R {} "$app/Contents/Resources/" \;
# Translations (see strings.sh).
find Localizations -maxdepth 1 -name '*.lproj' -exec cp -R {} "$app/Contents/Resources/" \; 2>/dev/null || true

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>app.maatu</string>
  <key>CFBundleName</key><string>Maatu</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>Maatu</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.6.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>Maatu records your voice while you hold the dictation key.</string>
  <key>NSAppleEventsUsageDescription</key><string>Maatu asks your browser which site is open, to pick the right mode and tone.</string>
  <key>CFBundleURLTypes</key>
  <array><dict>
    <key>CFBundleURLName</key><string>app.maatu</string>
    <key>CFBundleURLSchemes</key><array><string>maatu</string></array>
  </dict></array>
</dict>
</plist>
PLIST

# Release builds pass the tag's version.
plutil -replace CFBundleShortVersionString -string "${MAATU_VERSION:-0.7.0}" "$app/Contents/Info.plist"

identity="${MAATU_SIGN_ID:-Maatu Dev}"
if security find-identity -p codesigning | grep -q "\"$identity\""; then
  codesign --force --deep --sign "$identity" "$app"
  echo "Signed with \"$identity\"."
else
  codesign --force --deep --sign - "$app"
  echo "WARNING: no \"$identity\" signing identity. Ad-hoc signed: macOS will ask for Accessibility again after every build." >&2
fi

echo "Built $app"
if [ "${1:-}" = "--run" ]; then
  pkill -x Maatu 2>/dev/null || true
  open "$app"
fi
