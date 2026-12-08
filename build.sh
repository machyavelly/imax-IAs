#!/bin/bash
# Builds "iMax IA.app" from the Swift sources in ./Sources
# Requirements: macOS 13+ and Xcode Command Line Tools (xcode-select --install)
#
#   ./build.sh              -> build for this Mac's architecture
#   ./build.sh --universal  -> build a universal (Apple Silicon + Intel) binary

set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="iMax IA"
BUNDLE="$APP_NAME.app"
BUNDLE_ID="com.machyavelly.imaxia"
VERSION="2.1.11"
BUILD_NUMBER="2111"
COPYRIGHT="Machyavelly Inc. 2026"
MIN_OS="13.0"
SOURCES=(Sources/*.swift)

if ! command -v swiftc >/dev/null 2>&1; then
  echo "swiftc not found. Run: xcode-select --install"
  exit 1
fi

echo "==> Cleaning"
rm -rf "$BUNDLE" build
mkdir -p build "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"

compile() {  # $1 = arch, $2 = output path
  echo "==> Compiling for $1"
  swiftc -O -whole-module-optimization \
    -target "$1-apple-macos$MIN_OS" \
    -framework AppKit -framework WebKit -framework SwiftUI \
    -framework Security -framework LocalAuthentication -framework Quartz -framework QuickLookThumbnailing -framework PDFKit -framework AVKit -framework ServiceManagement \
    -o "$2" "${SOURCES[@]}"
}

if [[ "${1:-}" == "--universal" ]]; then
  compile arm64   build/app-arm64
  compile x86_64  build/app-x86_64
  lipo -create build/app-arm64 build/app-x86_64 -output "$BUNDLE/Contents/MacOS/$APP_NAME"
else
  compile "$(uname -m)" "$BUNDLE/Contents/MacOS/$APP_NAME"
fi

echo "==> Copying translations"
for lproj in Resources/*.lproj; do
  [[ -d "$lproj" ]] && cp -R "$lproj" "$BUNDLE/Contents/Resources/"
done

if [[ -d Resources/icons ]]; then
  echo "==> Copying service icons"
  cp -R Resources/icons "$BUNDLE/Contents/Resources/"
fi

if [[ -f Resources/AppIcon.icns ]]; then
  echo "==> Using supplied AppIcon.icns"
  cp Resources/AppIcon.icns "$BUNDLE/Contents/Resources/AppIcon.icns"
elif [[ -f Resources/AppIcon.png ]]; then
  echo "==> Building app icon from AppIcon.png"
  ICONSET="build/AppIcon.iconset"
  mkdir -p "$ICONSET"
  for size in 16 32 64 128 256 512; do
    sips -z $size $size Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z $double $double Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$BUNDLE/Contents/Resources/AppIcon.icns"
fi

# Artwork kept inside the bundle (About window, future use)
for art in Resources/logo-imax.png Resources/AppIcon.png; do
  [[ -f "$art" ]] && cp "$art" "$BUNDLE/Contents/Resources/"
done

echo "==> Writing Info.plist"
cat > "$BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleExecutable</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key>
  <array>
    <string>en</string>
    <string>en-GB</string>
    <string>de</string>
    <string>fr</string>
    <string>es</string>
    <string>it</string>
    <string>pt-BR</string>
  </array>
  <key>NSHumanReadableCopyright</key><string>$COPYRIGHT</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_OS</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticTermination</key><true/>
  <key>NSSupportsSuddenTermination</key><true/>
  <key>NSMicrophoneUsageDescription</key>
  <string>Used when an assistant's web page records voice input.</string>
  <key>NSCameraUsageDescription</key>
  <string>Used when an assistant's web page asks for the camera.</string>
</dict>
</plist>
PLIST

# Signing with the same identity every time keeps the Keychain's "Always Allow"
# answers valid across rebuilds. Ad-hoc signatures change with every build, so
# macOS asks again each time (WhatsApp's "WebCrypto Master Key", saved passwords).
IDENTITY="${SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
  IDENTITIES="$(security find-identity -p codesigning 2>/dev/null || true)"
  if grep -q '"iMax IA Signing"' <<<"$IDENTITIES"; then
    IDENTITY="iMax IA Signing"
  else
    IDENTITY="$(grep -m1 -o '"Apple Development: [^"]*"' <<<"$IDENTITIES" | tr -d '"' || true)"
  fi
fi

if [[ -n "$IDENTITY" ]]; then
  echo "==> Signing with \"$IDENTITY\""
  codesign --force --sign "$IDENTITY" --timestamp=none "$BUNDLE" >/dev/null
else
  echo "==> Signing (ad-hoc)"
  codesign --force --sign - --timestamp=none "$BUNDLE" >/dev/null
  echo ""
  echo "    Note: ad-hoc signatures change with every build, so macOS will ask for"
  echo "    your Keychain password again (WhatsApp, saved passwords). Run"
  echo "    ./make-signing-identity.sh once to stop that."
fi

echo "==> Done: $(pwd)/$BUNDLE"
echo "    Run it with:  open \"$BUNDLE\""
echo "    Install with: cp -R \"$BUNDLE\" /Applications/"
