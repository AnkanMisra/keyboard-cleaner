#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

install_app=1
if (( $# > 1 )) || [[ ${1:-} != "" && ${1:-} != "--no-install" ]]; then
  echo "usage: ./build.sh [--no-install]" >&2
  exit 2
fi
if [[ ${1:-} == "--no-install" ]]; then
  install_app=0
fi

APP="KeyboardCleaner.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cargo build --release --manifest-path Core/Cargo.toml

ICON_SRC="Resources/AppIcon.png"
ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
sips -z 16 16 "$ICON_SRC" --out "$ICONSET/icon_16x16.png" >/dev/null
sips -z 32 32 "$ICON_SRC" --out "$ICONSET/icon_16x16@2x.png" >/dev/null
sips -z 32 32 "$ICON_SRC" --out "$ICONSET/icon_32x32.png" >/dev/null
sips -z 64 64 "$ICON_SRC" --out "$ICONSET/icon_32x32@2x.png" >/dev/null
sips -z 128 128 "$ICON_SRC" --out "$ICONSET/icon_128x128.png" >/dev/null
sips -z 256 256 "$ICON_SRC" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
sips -z 256 256 "$ICON_SRC" --out "$ICONSET/icon_256x256.png" >/dev/null
sips -z 512 512 "$ICON_SRC" --out "$ICONSET/icon_256x256@2x.png" >/dev/null
sips -z 512 512 "$ICON_SRC" --out "$ICONSET/icon_512x512.png" >/dev/null
sips -z 1024 1024 "$ICON_SRC" --out "$ICONSET/icon_512x512@2x.png" >/dev/null
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$(dirname "$ICONSET")"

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

echo "built $PWD/$APP"
if (( install_app )); then
  INSTALLED="/Applications/Keyboard Cleaner.app"
  rm -rf "$INSTALLED"
  ditto "$APP" "$INSTALLED"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$INSTALLED"
  echo "installed $INSTALLED"
fi
