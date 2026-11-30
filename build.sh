#!/bin/bash
# Builds PullTimer.app (Apple Silicon + Intel) with the Sparkle update framework.
#
#   bash build.sh               build, install to /Applications and launch
#   bash build.sh --no-install  build only, into ./build   (used by GitHub Actions)
#
# Optional environment variables:
#   PULLTIMER_VERSION        version to stamp into the app, e.g. 1.2 or 1.2.3 (default: Info.plist)
#   PULLTIMER_SIGN_IDENTITY  code-signing identity name or SHA-1 (default "-" = ad-hoc).
#                            Releases are signed with the "PullTimer Signing" certificate.
set -euo pipefail
cd "$(dirname "$0")"

SPARKLE_VERSION="2.10.1"
SPARKLE_SHA256="1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27"
SPARKLE_DIR="vendor/Sparkle-$SPARKLE_VERSION"

INSTALL=1
[[ "${1:-}" == "--no-install" ]] && INSTALL=0

BUILD="build"
APP="$BUILD/PullTimer.app"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Swift compiler not found — opening Apple's Command Line Tools installer."
  xcode-select --install || true
  echo "Run 'bash build.sh' again when the install finishes."
  exit 1
fi

# --- Sparkle (downloaded once, checksum-verified) -----------------------------------------
if [[ ! -d "$SPARKLE_DIR/Sparkle.framework" ]]; then
  echo "→ Downloading Sparkle ${SPARKLE_VERSION}…"
  mkdir -p "$SPARKLE_DIR"
  TARBALL="vendor/Sparkle-$SPARKLE_VERSION.tar.xz"
  curl -fsSL -o "$TARBALL" \
    "https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/Sparkle-$SPARKLE_VERSION.tar.xz"
  echo "$SPARKLE_SHA256  $TARBALL" | shasum -a 256 -c - >/dev/null \
    || { echo "Sparkle download failed its checksum — aborting."; rm -f "$TARBALL"; exit 1; }
  tar -xJf "$TARBALL" -C "$SPARKLE_DIR"
  rm -f "$TARBALL"
fi

# --- Compile -----------------------------------------------------------------------------------
echo "→ Compiling…"
rm -rf "$BUILD"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
for arch in arm64 x86_64; do
  xcrun swiftc -O -swift-version 5 -target "${arch}-apple-macos13.0" \
    -F "$SPARKLE_DIR" -framework Sparkle \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    PullTimer.swift -o "$BUILD/PullTimer-$arch"
done
lipo -create -output "$APP/Contents/MacOS/PullTimer" "$BUILD/PullTimer-arm64" "$BUILD/PullTimer-x86_64"
rm -f "$BUILD/PullTimer-arm64" "$BUILD/PullTimer-x86_64"

ditto "$SPARKLE_DIR/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"

# --- Bundle contents -----------------------------------------------------------------------
PLIST="$APP/Contents/Info.plist"
cp Info.plist "$PLIST"
iconutil -c icns AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

if [[ -n "${PULLTIMER_VERSION:-}" ]]; then
  if [[ ! "$PULLTIMER_VERSION" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]; then
    echo "PULLTIMER_VERSION must look like 1.2 or 1.2.3 (got '$PULLTIMER_VERSION')"; exit 1
  fi
  IFS=. read -r V_MAJOR V_MINOR V_PATCH <<< "$PULLTIMER_VERSION"
  BUILD_NUMBER=$(( 10#$V_MAJOR * 10000 + 10#$V_MINOR * 100 + 10#${V_PATCH:-0} ))
  plutil -replace CFBundleShortVersionString -string "$PULLTIMER_VERSION" "$PLIST"
  plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$PLIST"
fi
echo "→ Version $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST") (build $(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST"))"

# --- Sign ----------------------------------------------------------------------------------------
# Sparkle.framework keeps its own signature from the Sparkle project; only the app is (re)signed.
echo "→ Signing…"
codesign --force --sign "${PULLTIMER_SIGN_IDENTITY:--}" "$APP"
codesign --verify "$APP"

if [[ "$INSTALL" == "0" ]]; then
  echo "✓ Built $APP"
  exit 0
fi

echo "→ Installing to /Applications (replaces any older copy; settings and timers are kept)…"
pkill -x PullTimer 2>/dev/null || true
sleep 0.5
rm -rf "/Applications/PullTimer.app"
ditto "$APP" "/Applications/PullTimer.app"
open "/Applications/PullTimer.app"
echo "✓ PullTimer is running — look for the dot in your menu bar."
