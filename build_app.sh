#!/bin/zsh
set -euo pipefail

APP_NAME="Codex Continuity"
EXECUTABLE="CodexContinuity"
BUILD_NUMBER="$(date +%Y%m%d%H%M%S)"
ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$ROOT_DIR/dist/${APP_NAME}.app"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS" "$RESOURCES"

MODULE_CACHE="${TMPDIR:-/tmp}/codex-continuity-module-cache"
BUILD_WORK="${TMPDIR:-/tmp}/codex-continuity-build-${BUILD_NUMBER}"
SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
mkdir -p "$MODULE_CACHE" "$BUILD_WORK"

compile_slice() {
  local arch="$1"
  local target="$2"
  local out="$BUILD_WORK/${EXECUTABLE}-${arch}"
  mkdir -p "$MODULE_CACHE/$arch"
  xcrun swiftc \
    -module-cache-path "$MODULE_CACHE/$arch" \
    -target "$target" \
    -sdk "$SDK_PATH" \
    -parse-as-library \
    "$ROOT_DIR/Sources/CodexContinuityApp.swift" \
    -o "$out"
  echo "$out"
}

X86_BINARY="$(compile_slice x86_64 x86_64-apple-macos12.0)"
ARM_BINARY="$(compile_slice arm64 arm64-apple-macos12.0)"
lipo -create -output "$MACOS/$EXECUTABLE" "$X86_BINARY" "$ARM_BINARY"
chmod +x "$MACOS/$EXECUTABLE"

if [ -f "$ROOT_DIR/assets/logo.png" ]; then
  ICONSET="$ROOT_DIR/dist/AppIcon.iconset"
  rm -rf "$ICONSET"
  mkdir -p "$ICONSET"
  sips -z 16 16     "$ROOT_DIR/assets/logo.png" --out "$ICONSET/icon_16x16.png" >/dev/null
  sips -z 32 32     "$ROOT_DIR/assets/logo.png" --out "$ICONSET/icon_16x16@2x.png" >/dev/null
  sips -z 32 32     "$ROOT_DIR/assets/logo.png" --out "$ICONSET/icon_32x32.png" >/dev/null
  sips -z 64 64     "$ROOT_DIR/assets/logo.png" --out "$ICONSET/icon_32x32@2x.png" >/dev/null
  sips -z 128 128   "$ROOT_DIR/assets/logo.png" --out "$ICONSET/icon_128x128.png" >/dev/null
  sips -z 256 256   "$ROOT_DIR/assets/logo.png" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
  sips -z 256 256   "$ROOT_DIR/assets/logo.png" --out "$ICONSET/icon_256x256.png" >/dev/null
  sips -z 512 512   "$ROOT_DIR/assets/logo.png" --out "$ICONSET/icon_256x256@2x.png" >/dev/null
  sips -z 512 512   "$ROOT_DIR/assets/logo.png" --out "$ICONSET/icon_512x512.png" >/dev/null
  sips -z 1024 1024 "$ROOT_DIR/assets/logo.png" --out "$ICONSET/icon_512x512@2x.png" >/dev/null
  if ! iconutil -c icns "$ICONSET" -o "$RESOURCES/AppIcon.icns" >/dev/null 2>&1; then
    /usr/bin/perl - "$ICONSET" "$RESOURCES/AppIcon.icns" <<'PERL'
use strict;
use warnings;
my ($iconset, $out) = @ARGV;
my @entries = (
  ['icp4', 'icon_16x16.png'],
  ['icp5', 'icon_32x32.png'],
  ['icp6', 'icon_32x32@2x.png'],
  ['ic07', 'icon_128x128.png'],
  ['ic08', 'icon_256x256.png'],
  ['ic09', 'icon_512x512.png'],
  ['ic10', 'icon_512x512@2x.png'],
);
my $body = '';
for my $entry (@entries) {
  my ($type, $name) = @$entry;
  open my $fh, '<:raw', "$iconset/$name" or die "open $name: $!";
  local $/;
  my $data = <$fh>;
  close $fh;
  $body .= $type . pack('N', length($data) + 8) . $data;
}
open my $outfh, '>:raw', $out or die "write $out: $!";
print {$outfh} 'icns' . pack('N', length($body) + 8) . $body;
close $outfh;
PERL
  fi
fi

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>${EXECUTABLE}</string>
  <key>CFBundleIdentifier</key>
  <string>com.qiufengawa.codex-continuity</string>
  <key>CFBundleName</key>
  <string>${APP_NAME}</string>
  <key>CFBundleDisplayName</key>
  <string>${APP_NAME}</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0.0</string>
  <key>CFBundleVersion</key>
  <string>${BUILD_NUMBER}</string>
  <key>LSMinimumSystemVersion</key>
  <string>12.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
PLIST

if command -v lipo >/dev/null 2>&1; then
  lipo -info "$MACOS/$EXECUTABLE"
fi

echo "$APP_DIR"
