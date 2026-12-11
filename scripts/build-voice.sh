#!/bin/bash
# Builds "Hostwatch Voice.app", the assistant's speech to text: a GPL program of its own (voice/README.md, ADR 0038).
#   build-voice.sh [folder]     leaves it there unsigned, .build/voice without a folder
# UNIVERSAL=1 for both architectures. tinyasr comes from one commit, every file checked before it is compiled.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${1:-$PWD/.build/voice}"
WORK="$PWD/.build/voice"
VERSION="$(tr -d '[:space:]' < VERSION)"
COMMIT="$(tr -d '[:space:]' < voice/tinyasr.commit)"
SRC="$WORK/tinyasr-$COMMIT"
# Homebrew's rustup keeps cargo out of the PATH.
export PATH="$PATH:$HOME/.cargo/bin:/opt/homebrew/opt/rustup/bin:/usr/local/opt/rustup/bin"
command -v cargo >/dev/null || { echo "error: Hostwatch Voice needs Rust (https://rustup.rs)" >&2; exit 1; }

mkdir -p "$SRC"
if ! (cd "$SRC" && shasum -a 256 -c "$OLDPWD/voice/tinyasr.sha256" --status 2>/dev/null); then
  echo "Getting tinyasr $COMMIT…"
  while read -r _ file; do
    mkdir -p "$SRC/$(dirname "$file")"
    curl -fsSL --retry 3 --proto '=https' -o "$SRC/$file" "https://raw.githubusercontent.com/dkaraush/tinyasr/$COMMIT/$file"
  done < voice/tinyasr.sha256
  (cd "$SRC" && shasum -a 256 -c "$OLDPWD/voice/tinyasr.sha256" --quiet) || { rm -rf "$SRC"; echo "error: tinyasr isn't what it was when it was checked" >&2; exit 1; }
fi

ARCHS=("$(uname -m)")
if [ "${UNIVERSAL:-0}" = 1 ]; then ARCHS=(arm64 x86_64); fi
BINARIES=()
for arch in "${ARCHS[@]}"; do
  target="${arch/arm64/aarch64}-apple-darwin"
  # No network and no dependencies: what was checked above is all that is compiled.
  RUSTFLAGS="--remap-path-prefix=$PWD=." MACOSX_DEPLOYMENT_TARGET=26.0 CARGO_TARGET_DIR="$WORK/target" \
    cargo build --offline --quiet --release --features c-api --target "$target" --manifest-path "$SRC/Cargo.toml" \
    || { echo "error: tinyasr didn't build for $target (rustup target add $target)" >&2; exit 1; }
  swiftc -O -swift-version 5 -target "$arch-apple-macos26.0" -file-prefix-map "$PWD=." -import-objc-header "$SRC/include/tinyasr.h" \
    voice/Sources/main.swift "$WORK/target/$target/release/libtinyasr.a" -o "$WORK/voice-$arch"
  BINARIES+=("$WORK/voice-$arch")
done

APP="$OUT/Hostwatch Voice.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "${BINARIES[@]}" -output "$APP/Contents/MacOS/Hostwatch Voice"
strip -S -x "$APP/Contents/MacOS/Hostwatch Voice"
gunzip -c "$SRC/models/en-ru-uk.tzf.gz" > "$APP/Contents/Resources/speech.tzf"
gunzip -c "$SRC/models/silero_vad.onnx.gz" > "$APP/Contents/Resources/silero_vad.onnx"
cp voice/LICENSE voice/NOTICE.txt "$APP/Contents/Resources/"
[ -f assets/AppIcon.icns ] && cp assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>tech.hostwatch.voice</string>
  <key>CFBundleName</key><string>Hostwatch Voice</string>
  <key>CFBundleExecutable</key><string>Hostwatch Voice</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>© 2026 everythings-gonna-be-alright. GNU GPL 3.0 or later.</string>
  <key>NSMicrophoneUsageDescription</key><string>So you can speak to Hostwatch's assistant. It listens only after you press the microphone button, and your voice never leaves this Mac.</string>
</dict>
</plist>
PLIST
echo "Built: $APP ($(lipo -archs "$APP/Contents/MacOS/Hostwatch Voice"))"
