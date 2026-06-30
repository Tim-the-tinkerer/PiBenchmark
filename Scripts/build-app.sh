#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Pi Benchmark"
BUILD_DIR="$ROOT/.build/arm64-apple-macosx/release"
APP_DIR="$ROOT/dist/Pi Benchmark.app"

echo "Building Pi Benchmark..."
cd "$ROOT"

if [ ! -f "Resources/AppIcon.icns" ]; then
  echo "Generating app icon..."
  swift Scripts/generate-app-icon.swift
fi

if [ -x ".venv312/bin/python" ] && [ ! -f "Sources/PiBenchmark/Resources/PiNPU.mlpackage/Manifest.json" ]; then
  echo "Generating Core ML NPU model..."
  .venv312/bin/python Scripts/generate-npu-model.py Sources/PiBenchmark/Resources
fi

swift build -c release

echo "Creating app bundle..."
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

cp "$BUILD_DIR/PiBenchmarkApp" "$APP_DIR/Contents/MacOS/PiBenchmark"
chmod +x "$APP_DIR/Contents/MacOS/PiBenchmark"

if [ -d "$BUILD_DIR/PiBenchmark_PiBenchmark.bundle" ]; then
    cp -R "$BUILD_DIR/PiBenchmark_PiBenchmark.bundle" "$APP_DIR/Contents/Resources/"
fi

if [ -d "$BUILD_DIR/PiBenchmark_PiBenchmarkApp.bundle" ]; then
    cp -R "$BUILD_DIR/PiBenchmark_PiBenchmarkApp.bundle" "$APP_DIR/Contents/Resources/"
fi

if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/"
fi

if [ -f "$ROOT/Sources/PiBenchmarkApp/Resources/PiBenchmarkHelp.html" ]; then
    cp "$ROOT/Sources/PiBenchmarkApp/Resources/PiBenchmarkHelp.html" "$APP_DIR/Contents/Resources/"
fi

cat > "$APP_DIR/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>PiBenchmark</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.pibenchmark.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Pi Benchmark</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

echo "Built: $APP_DIR"
echo "Run with: open \"$APP_DIR\""