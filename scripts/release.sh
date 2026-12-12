#!/usr/bin/env bash
# Builds universal (arm64 + x86_64) release archives (DMG + ZIP) and SHA256SUMS.txt.
# Public release builds never sign with an Apple Development certificate (which embeds
# a personal email and fails Gatekeeper on other Macs). Pass KONGCLIP_SIGN_IDENTITY
# with a Developer ID Application identity (and optional KONGCLIP_NOTARY_PROFILE) to
# sign and notarize; otherwise builds a clean ad-hoc signed release.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

UPDATE_CASK=0
for arg in "$@"; do
    case "$arg" in
        --update-cask) UPDATE_CASK=1 ;;
        *)
            echo "Usage: $0 [--update-cask]" >&2
            exit 64
            ;;
    esac
done

VERSION="${KONGCLIP_VERSION:-1.1.0}"
APP="$ROOT/dist/KongClip.app"
ZIP="$ROOT/dist/KongClip-${VERSION}-universal.zip"
DMG="$ROOT/dist/KongClip-${VERSION}-universal.dmg"
SUMS="$ROOT/dist/SHA256SUMS.txt"
DMG_STAGE="$ROOT/.build/dmg-stage"

DIST_IDENTITY="${KONGCLIP_SIGN_IDENTITY:--}"
if [[ "$DIST_IDENTITY" == "Apple Development"* ]]; then
    echo "Error: refusing to sign a public release with an Apple Development certificate." >&2
    exit 1
fi

KONGCLIP_UNIVERSAL=1 \
KONGCLIP_VERSION="$VERSION" \
KONGCLIP_SIGN_IDENTITY="$DIST_IDENTITY" \
    "$ROOT/scripts/build-app.sh"

BIN="$APP/Contents/MacOS/KongClip"
ARCHS="$(lipo -archs "$BIN")"
if [[ "$ARCHS" != *"arm64"* || "$ARCHS" != *"x86_64"* ]]; then
    echo "Error: expected universal binary (arm64 + x86_64), got: $ARCHS" >&2
    exit 1
fi

for arch in arm64 x86_64; do
    non_system="$(otool -L -arch "$arch" "$BIN" | tail -n +2 | grep -v -E '^[[:space:]]*(/System/Library/|/usr/lib/)' || true)"
    if [[ -n "$non_system" ]]; then
        echo "Error: unexpected non-system dylibs in $arch slice:" >&2
        echo "$non_system" >&2
        exit 1
    fi
done

codesign --verify --deep --strict "$APP"

rm -f "$ZIP" "$DMG" "$SUMS"
rm -rf "$DMG_STAGE"
mkdir -p "$DMG_STAGE"
cp -R "$APP" "$DMG_STAGE/KongClip.app"
ln -s /Applications "$DMG_STAGE/Applications"

hdiutil create -volname "KongClip" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$DMG_STAGE"

if [[ -n "${KONGCLIP_NOTARY_PROFILE:-}" ]]; then
    if [[ "$DIST_IDENTITY" == "-" ]]; then
        echo "Error: KONGCLIP_NOTARY_PROFILE requires a Developer ID Application KONGCLIP_SIGN_IDENTITY." >&2
        exit 1
    fi
    xcrun notarytool submit "$DMG" --keychain-profile "$KONGCLIP_NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
    xcrun stapler staple "$APP"
fi

ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

(
    cd "$ROOT/dist"
    shasum -a 256 "$(basename "$DMG")" "$(basename "$ZIP")" > "$SUMS"
)

DMG_SHA="$(awk -v f="$(basename "$DMG")" '$2 == f { print $1 }' "$SUMS")"
if [[ "$UPDATE_CASK" -eq 1 && -f "$ROOT/Casks/kongclip.rb" ]]; then
    python3 - "$ROOT/Casks/kongclip.rb" "$VERSION" "$DMG_SHA" <<'PY'
import re, sys
path, version, sha = sys.argv[1], sys.argv[2], sys.argv[3]
text = open(path, "r", encoding="utf-8").read()
text = re.sub(r'version "[^"]+"', f'version "{version}"', text, count=1)
text = re.sub(r'sha256 "[^"]+"', f'sha256 "{sha}"', text, count=1)
open(path, "w", encoding="utf-8").write(text)
PY
    echo "Updated Casks/kongclip.rb (version $VERSION, sha256 $DMG_SHA)"
fi

echo "Release artifacts ready:"
ls -lh "$DMG" "$ZIP" "$SUMS"
cat "$SUMS"
