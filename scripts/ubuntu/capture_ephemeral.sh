#!/usr/bin/env bash
set -euo pipefail

# Restrict default file permissions so temp screenshots in /tmp are private.
umask 077

SHOT_DIR="/tmp/ephemeral_screenshots"
KEEP_DIR="${HOME}/Pictures/Screenshots"
IMPORT_URL="http://127.0.0.1:8081/local/import-screenshot"

# Ensure directory exists and is owned by current user with 0700 permissions.
if [ -L "$SHOT_DIR" ]; then
  echo "Refusing to use symlinked screenshot directory: $SHOT_DIR" >&2
  exit 1
fi
mkdir -p "$SHOT_DIR"
chmod 700 "$SHOT_DIR"

TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
SHOT_PATH="${SHOT_DIR}/shot_${TIMESTAMP}.png"

# Capture interactive area screenshot (X11/Wayland fallbacks).
if command -v gnome-screenshot >/dev/null 2>&1; then
  gnome-screenshot -a -f "$SHOT_PATH"
elif command -v spectacle >/dev/null 2>&1; then
  spectacle -r -b -n -o "$SHOT_PATH"
elif command -v grim >/dev/null 2>&1 && command -v slurp >/dev/null 2>&1; then
  GEOM="$(slurp)"
  [ -n "$GEOM" ] || exit 0
  grim -g "$GEOM" "$SHOT_PATH"
else
  notify-send "LocalVault Screenshot" "No screenshot tool found. Install gnome-screenshot, spectacle, or grim+slurp."
  exit 1
fi

# Exit silently if user cancelled the area selection.
if [ ! -s "$SHOT_PATH" ]; then
  rm -f "$SHOT_PATH"
  exit 0
fi

chmod 600 "$SHOT_PATH"

# Copy screenshot image to clipboard so user can paste immediately.
if [ "${XDG_SESSION_TYPE:-}" = "wayland" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; then
  if command -v wl-copy >/dev/null 2>&1; then
    wl-copy --type image/png < "$SHOT_PATH"
  elif command -v xclip >/dev/null 2>&1; then
    xclip -selection clipboard -t image/png -i "$SHOT_PATH"
  fi
elif command -v xclip >/dev/null 2>&1; then
  xclip -selection clipboard -t image/png -i "$SHOT_PATH"
fi

# Show interactive notification with Keep Permanently / Save & Sync actions.
ACTION=""
if command -v notify-send >/dev/null 2>&1; then
  ACTION="$(notify-send \
    --app-name="LocalVault" \
    --wait \
    --action="keep=Keep Permanently" \
    --action="sync=Save & Sync to Phone" \
    "Temp screenshot copied" \
    "Auto-deletes after 24h or reboot." || true)"
fi

case "$ACTION" in
  keep)
    mkdir -p "$KEEP_DIR"
    DEST="${KEEP_DIR}/$(basename "$SHOT_PATH")"
    if [ -e "$DEST" ]; then
      DEST="${KEEP_DIR}/shot_${TIMESTAMP}_$$.png"
    fi
    mv "$SHOT_PATH" "$DEST"
    notify-send --app-name="LocalVault" "Saved permanently" "$DEST" || true
    ;;
  sync)
    JSON_PAYLOAD="$(python3 -c 'import json,sys; print(json.dumps({"path": sys.argv[1]}))' "$SHOT_PATH")"
    if HTTP_CODE="$(curl -s -o /dev/null -w '%{http_code}' \
      -X POST "$IMPORT_URL" \
      -H "Content-Type: application/json" \
      -d "$JSON_PAYLOAD")"; then
      if [ "$HTTP_CODE" = "200" ]; then
        notify-send --app-name="LocalVault" "Synced to /Screenshots" "Added to LocalVault for phone sync." || true
      else
        notify-send --app-name="LocalVault" "Import failed (HTTP $HTTP_CODE)" "You can promote it from the Temp Screenshots drawer." || true
      fi
    else
      notify-send --app-name="LocalVault" "LocalVault not running" "Open LocalVault and promote from Temp Screenshots drawer." || true
    fi
    ;;
esac
