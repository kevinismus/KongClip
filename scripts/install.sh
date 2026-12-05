#!/usr/bin/env bash
# Builds KongClip and installs it safely to /Applications with rollback on failure.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="KongClip"
SOURCE="$ROOT/dist/$APP_NAME.app"
DEST="/Applications/$APP_NAME.app"
STAGING="/Applications/.${APP_NAME}.staging.$$.app"
BACKUP="/Applications/.${APP_NAME}.backup.$$.app"

cleanup() {
    rm -rf "$STAGING"
    if [[ -d "$BACKUP" && ! -d "$DEST" ]]; then
        mv "$BACKUP" "$DEST"
    fi
}
trap cleanup EXIT

"$ROOT/scripts/build-app.sh"

ditto "$SOURCE" "$STAGING"
codesign --verify --deep --strict "$STAGING"

if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
    echo "Quitting running $APP_NAME"
    pkill -x "$APP_NAME" >/dev/null 2>&1 || true
    for _ in {1..20}; do
        pgrep -x "$APP_NAME" >/dev/null 2>&1 || break
        sleep 0.25
    done
fi

if [[ -d "$DEST" ]]; then
    mv "$DEST" "$BACKUP"
fi
mv "$STAGING" "$DEST"
rm -rf "$BACKUP"
trap - EXIT
echo "Installed $DEST"

open "$DEST"
