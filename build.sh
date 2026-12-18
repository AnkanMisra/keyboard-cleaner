#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

APP="KeyboardCleaner.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cargo build --release --manifest-path Core/Cargo.toml

swiftc -O -framework AppKit "Scripts/make-icon.swift" -o "/tmp/keyboard-cleaner-make-icon"
/tmp/keyboard-cleaner-make-icon "$PWD/$APP/Contents/Resources/AppIcon.icns"

swiftc \
  -parse-as-library \
  -O \
  -swift-version 6 \
  -default-isolation MainActor \
  -strict-concurrency=complete \
  -framework AppKit \
  -framework ApplicationServices \
  -framework CoreGraphics \
  Sources/*.swift \
  Core/target/release/libkc_core.a \
  -o "$APP/Contents/MacOS/KeyboardCleaner"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>KeyboardCleaner</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>com.ankan.keyboardcleaner</string>
  <key>CFBundleDisplayName</key>
  <string>Keyboard Cleaner</string>
  <key>CFBundleName</key>
  <string>Keyboard Cleaner</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSApplicationCategoryType</key>
  <string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSSupportsAutomaticTermination</key>
  <false/>
  <key>NSSupportsSuddenTermination</key>
  <false/>
  <key>NSAccessibilityUsageDescription</key>
  <string>Keyboard Cleaner blocks keyboard input while you wipe the keys. The block stops when you click Unlock or when the timer ends. The pointer keeps working. Key presses are not recorded.</string>
</dict>
</plist>
PLIST

plutil -lint "$APP/Contents/Info.plist"
codesign --force --sign - --identifier "com.ankan.keyboardcleaner" "$APP"
"$APP/Contents/MacOS/KeyboardCleaner" --self-test

INSTALLED="/Applications/Keyboard Cleaner.app"
rm -rf "$INSTALLED"
ditto "$APP" "$INSTALLED"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$INSTALLED"
echo "built $PWD/$APP"
echo "installed $INSTALLED"
