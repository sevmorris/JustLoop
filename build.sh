#!/bin/bash
set -euo pipefail

# Build script for JustLoop
# Builds the app in Release configuration

readonly PROJECT="JustLoop.xcodeproj"
readonly SCHEME="JustLoop"
readonly BUILD_DIR="build"

echo "Building JustLoop..."
echo ""

# Clean previous build
echo "Cleaning previous build..."
xcodebuild clean -project "$PROJECT" -scheme "$SCHEME" -configuration Release 2>/dev/null || true

# Build the app
echo "Building Release configuration..."
if xcodebuild -project "$PROJECT" \
              -scheme "$SCHEME" \
              -configuration Release \
              -derivedDataPath "$BUILD_DIR"; then
    echo ""
    echo "✓ Build successful!"
    echo ""
    echo "App location:"
    echo "  ${BUILD_DIR}/Build/Products/Release/JustLoop.app"
    echo ""
    echo "To install, copy the app to your Applications folder:"
    echo "  cp -R ${BUILD_DIR}/Build/Products/Release/JustLoop.app /Applications/"
else
    echo ""
    echo "✗ Build failed!"
    exit 1
fi

