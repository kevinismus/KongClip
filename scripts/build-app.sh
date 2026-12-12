#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

BUNDLE_ID="com.kevinismus.KongClip"
APP="$ROOT/dist/KongClip.app"
WORK="$ROOT/.build/app-icon"

BUILD_ARGS=(-c release)
if [[ "${KONGCLIP_UNIVERSAL:-0}" == "1" ]]; then
    BUILD_ARGS+=(--arch arm64 --arch x86_64)
fi

swift build "${BUILD_ARGS[@]}"
BIN_DIR="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"

rm -rf "$APP" "$WORK"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$WORK"

cp "$BIN_DIR/KongClip" "$APP/Contents/MacOS/KongClip"

swift "$ROOT/scripts/make-icon.swift" "$WORK/AppIcon.iconset"
iconutil -c icns "$WORK/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"

VERSION="${KONGCLIP_VERSION:-1.1.0}"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>KongClip</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>KongClip</string>
    <key>CFBundleDisplayName</key><string>KongClip</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>KongClip</string>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null

# Pick a signing identity. A stable certificate keeps macOS privacy grants (Accessibility)
# across rebuilds; ad-hoc signatures change every build. Override with KONGCLIP_SIGN_IDENTITY.
find_identity() {
    security find-identity -v -p codesigning 2>/dev/null \
        | awk -v kind="$1" 'index($0, "\"" kind ":") { print $2; exit }' || true
}

SIGN_FLAGS=()
if [[ -n "${KONGCLIP_SIGN_IDENTITY:-}" ]]; then
    IDENTITY="$KONGCLIP_SIGN_IDENTITY"
    if [[ "$IDENTITY" != "-" ]]; then
        if [[ "$IDENTITY" == "Developer ID Application:"* ]] || \
           (security find-identity -v -p codesigning 2>/dev/null | grep -F -- "$IDENTITY" | grep -Fq '"Developer ID Application:'); then
            SIGN_FLAGS=(--options runtime)
        fi
    fi
    echo "Signing with identity from KONGCLIP_SIGN_IDENTITY"
elif IDENTITY="$(find_identity "Developer ID Application")" && [[ -n "$IDENTITY" ]]; then
    SIGN_FLAGS=(--options runtime)
    echo "Signing with certificate (Developer ID Application)"
elif IDENTITY="$(find_identity "Apple Development")" && [[ -n "$IDENTITY" ]]; then
    echo "Signing with certificate (Apple Development)"
else
    IDENTITY="-"
    echo "Signing ad-hoc (no code-signing certificate found; Accessibility must be re-granted after each rebuild)"
fi

codesign --force --deep ${SIGN_FLAGS[@]+"${SIGN_FLAGS[@]}"} --sign "$IDENTITY" --identifier "$BUNDLE_ID" "$APP"
codesign --verify --deep --strict "$APP"
echo "Built $APP"
