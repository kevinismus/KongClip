#!/usr/bin/env bash
# Builds KongClip and installs it safely to /Applications with rollback on failure.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="KongClip"
SOURCE="$ROOT/dist/$APP_NAME.app"
DEST="/Applications/$APP_NAME.app"
STAGING="/Applications/.${APP_NAME}.staging.$$.app"
BACKUP="/Applications/.${APP_NAME}.backup.$$.app"

installed_moved=0

cleanup() {
    rm -rf "$STAGING"
    if [[ -d "$BACKUP" ]]; then
        rm -rf "$DEST"
        mv "$BACKUP" "$DEST"
    elif [[ "$installed_moved" -eq 1 && -d "$DEST" ]]; then
        rm -rf "$DEST"
    fi
}
trap cleanup EXIT

"$ROOT/scripts/build-app.sh"

ditto "$SOURCE" "$STAGING"
codesign --verify --deep --strict "$STAGING"

if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
    echo "Quitting running $APP_NAME gracefully"
    osascript -e "tell application \"$APP_NAME\" to quit" >/dev/null 2>&1 || true
    for _ in {1..20}; do
        pgrep -x "$APP_NAME" >/dev/null 2>&1 || break
        sleep 0.25
    done
    if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
        echo "Error: existing $APP_NAME process did not quit gracefully; aborting install." >&2
        exit 1
    fi
fi

if [[ -d "$DEST" ]]; then
    mv "$DEST" "$BACKUP"
fi
mv "$STAGING" "$DEST"
installed_moved=1

if ! open "$DEST"; then
    echo "Error: failed to launch $DEST; rolling back." >&2
    exit 1
fi

app_pid=""
for _ in {1..20}; do
    app_pid="$(pgrep -f "^${DEST}/Contents/MacOS/${APP_NAME}$" | head -n 1 || true)"
    if [[ -n "$app_pid" ]]; then
        break
    fi
    sleep 0.25
done
if [[ -z "$app_pid" ]]; then
    echo "Error: $APP_NAME did not start after install; rolling back." >&2
    exit 1
fi

# Verify the process stays alive past initial startup before discarding the backup.
sleep 1
if ! kill -0 "$app_pid" >/dev/null 2>&1; then
    echo "Error: $APP_NAME exited during startup; rolling back." >&2
    exit 1
fi

rm -rf "$BACKUP"
trap - EXIT
echo "Installed and launched $DEST (PID $app_pid)"
