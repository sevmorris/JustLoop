#!/bin/bash
set -euo pipefail

# Distribution script for JustLoop
# Builds the app and creates a distributable package

readonly APP_NAME="JustLoop"
readonly PROJECT="${APP_NAME}.xcodeproj"
readonly BUILD_DIR="build"
readonly DIST_DIR="dist"

# Extract version from project file
VERSION=$(grep MARKETING_VERSION "$PROJECT/project.pbxproj" | head -1 | sed 's/.*MARKETING_VERSION = \([^;]*\);.*/\1/' | xargs)
readonly VERSION
readonly DMG_NAME="${APP_NAME}-v${VERSION}.dmg"
readonly ZIP_NAME="${APP_NAME}-v${VERSION}.zip"

echo "=========================================="
echo "Building ${APP_NAME} v${VERSION} for distribution"
echo "=========================================="
echo ""

# Clean previous builds
echo "Cleaning previous builds..."
rm -rf "${BUILD_DIR}" "${DIST_DIR}"
mkdir -p "${DIST_DIR}"

# Build the app
echo "Building Release configuration..."
if ! xcodebuild -project "$PROJECT" \
                -scheme "$APP_NAME" \
                -configuration Release \
                -derivedDataPath "${BUILD_DIR}" \
                CODE_SIGN_IDENTITY="" \
                CODE_SIGNING_ALLOWED=NO; then
    echo ""
    echo "✗ Build failed!"
    exit 1
fi

APP_PATH="${BUILD_DIR}/Build/Products/Release/${APP_NAME}.app"

if [ ! -d "${APP_PATH}" ]; then
    echo "✗ App not found at ${APP_PATH}"
    exit 1
fi

echo ""
echo "✓ Build successful!"
echo ""

# Create distribution package
echo "Creating distribution package..."

# Update README download link
echo "Updating README download link to v${VERSION}..."
sed -i '' "s|JustLoop-v[0-9][0-9.]*\.dmg|JustLoop-v${VERSION}.dmg|g" README.md
sed -i '' "s|JustLoop v[0-9][0-9.]*|JustLoop v${VERSION}|g" README.md

# Copy app to dist folder
cp -R "${APP_PATH}" "${DIST_DIR}/"

# Sign with ad-hoc signature (doesn't require Apple Developer account)
# This helps with Gatekeeper, though users may still need to remove quarantine
echo "Signing app with ad-hoc signature..."
codesign --force --deep --sign - "${DIST_DIR}/${APP_NAME}.app" 2>/dev/null || {
    echo "Warning: Could not sign app. Users will need to remove quarantine attribute."
}

# Create a simple README for end users
cat > "${DIST_DIR}/README.txt" << EOF
JustLoop v${VERSION}

INSTALLATION:
1. Extract this ZIP file
2. If you see "damaged and can't be opened" error, see FIXING SECURITY ERROR below
3. Drag JustLoop.app to your Applications folder
4. Open JustLoop from Applications

FIXING SECURITY ERROR:
If macOS says the app is "damaged and can't be opened":

Option 1 (Recommended):
1. Open Terminal (Applications > Utilities > Terminal)
2. Run this command (replace ~/Downloads with where you extracted the app):
   xattr -cr ~/Downloads/JustLoop.app
3. Try opening the app again

Option 2:
1. Right-click JustLoop.app and select "Open"
2. Click "Open" in the security dialog
3. If that doesn't work, use Option 1

USAGE:
- Drag audio files onto the window to load and play
- Use the Play/Stop button or press Spacebar
- Adjust gain with the slider (0-200%)
- Access quick controls from the menu bar icon

REQUIREMENTS:
- macOS 13.0 (Ventura) or later

For support or issues, contact the developer.
EOF

# Create a helper script to remove quarantine
cat > "${DIST_DIR}/fix-security.sh" << 'FIXSCRIPT'
#!/bin/bash
# Script to remove quarantine attribute from JustLoop.app
# Run this if you get "damaged and can't be opened" error

APP_PATH="JustLoop.app"

if [ ! -d "$APP_PATH" ]; then
    echo "Error: JustLoop.app not found in current directory"
    echo "Please run this script from the folder containing JustLoop.app"
    exit 1
fi

echo "Removing quarantine attribute from JustLoop.app..."
xattr -cr "$APP_PATH"

if [ $? -eq 0 ]; then
    echo "✓ Success! You can now open JustLoop.app"
    echo ""
    echo "To open the app:"
    echo "  1. Double-click JustLoop.app, or"
    echo "  2. Right-click and select 'Open'"
else
    echo "✗ Failed to remove quarantine attribute"
    exit 1
fi
FIXSCRIPT
chmod +x "${DIST_DIR}/fix-security.sh"

# Create ZIP archive
echo "Creating ZIP archive..."
cd "${DIST_DIR}"
zip -r "../${ZIP_NAME}" "${APP_NAME}.app" README.txt fix-security.sh > /dev/null
cd ..

# Try to create DMG (requires hdiutil)
if command -v hdiutil &> /dev/null; then
    echo "Creating DMG archive..."
    hdiutil create -volname "${APP_NAME}" \
                   -srcfolder "${DIST_DIR}" \
                   -ov \
                   -format UDZO \
                   "${DMG_NAME}" > /dev/null
    echo ""
    echo "✓ DMG created: ${DMG_NAME}"
fi

echo ""
echo "=========================================="
echo "✓ Distribution package ready!"
echo "=========================================="
echo ""
echo "Files created:"
echo "  📦 ${ZIP_NAME}"
if [ -f "${DMG_NAME}" ]; then
    echo "  💿 ${DMG_NAME}"
fi
echo ""
echo "Distribution folder:"
echo "  📁 ${DIST_DIR}/"
echo ""
echo "To distribute:"
echo "  1. Share the ZIP or DMG file"
echo "  2. Users can extract and drag the app to Applications"
echo ""

