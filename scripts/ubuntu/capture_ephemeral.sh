#!/usr/bin/env bash
set -euo pipefail

# Restrict default file permissions so temp screenshots in RAM are private.
umask 077

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHOT_DIR="${XDG_RUNTIME_DIR:-/tmp}/localvault_temp_shots"

# Ensure directory exists and is owned by current user with 0700 permissions.
if [ -L "$SHOT_DIR" ]; then
  echo "Refusing to use symlinked screenshot directory: $SHOT_DIR" >&2
  exit 1
fi
mkdir -p "$SHOT_DIR"
chmod 700 "$SHOT_DIR"

FULL_MODE=0
if [ "${1:-}" = "--full" ]; then
  FULL_MODE=1
fi

TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
SHOT_PATH="${SHOT_DIR}/shot_${TIMESTAMP}.png"

# Prefer the native Wayland XDG Desktop Portal (works on Ubuntu 25.10 / GNOME 49
# where legacy `gnome-screenshot -a` silently no-ops).
CAPTURED=0
if [ -f "${SCRIPT_DIR}/capture_portal.py" ] && \
   python3 -c "import dbus, gi" >/dev/null 2>&1; then
  if [ "$FULL_MODE" -eq 1 ]; then
    if python3 "${SCRIPT_DIR}/capture_portal.py" "$SHOT_PATH" --full; then
      CAPTURED=1
    fi
  else
    if python3 "${SCRIPT_DIR}/capture_portal.py" "$SHOT_PATH"; then
      CAPTURED=1
    fi
  fi
fi

if [ "$CAPTURED" -eq 0 ]; then
  if command -v spectacle >/dev/null 2>&1; then
    if [ "$FULL_MODE" -eq 1 ]; then
      spectacle -f -b -n -o "$SHOT_PATH"
    else
      spectacle -r -b -n -o "$SHOT_PATH"
    fi
  elif command -v grim >/dev/null 2>&1; then
    if [ "$FULL_MODE" -eq 1 ]; then
      grim "$SHOT_PATH"
    elif command -v slurp >/dev/null 2>&1; then
      GEOM="$(slurp)"
      [ -n "$GEOM" ] || exit 0
      grim -g "$GEOM" "$SHOT_PATH"
    fi
  elif command -v gnome-screenshot >/dev/null 2>&1; then
    if [ "$FULL_MODE" -eq 1 ]; then
      gnome-screenshot -f "$SHOT_PATH"
    else
      gnome-screenshot -a -f "$SHOT_PATH"
    fi
  else
    notify-send "NoteSync Screenshot" "No working screenshot tool found."
    exit 1
  fi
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

# Show a quick non-blocking notification (actions live in NoteSync's drawer).
if command -v notify-send >/dev/null 2>&1; then
  notify-send \
    --app-name="NoteSync" \
    "Temp screenshot saved in RAM" \
    "Copied to clipboard. Cleared automatically on shutdown." >/dev/null 2>&1 || true
fi
