#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SYSTEMD_USER_DIR="${HOME}/.config/systemd/user"

chmod +x "${SCRIPT_DIR}/capture_ephemeral.sh"

mkdir -p /tmp/ephemeral_screenshots
chmod 700 /tmp/ephemeral_screenshots

mkdir -p "$SYSTEMD_USER_DIR"
cp "${SCRIPT_DIR}/ephemeral-screenshot-cleanup.service" "$SYSTEMD_USER_DIR/"
cp "${SCRIPT_DIR}/ephemeral-screenshot-cleanup.timer" "$SYSTEMD_USER_DIR/"

systemctl --user daemon-reload
systemctl --user enable --now ephemeral-screenshot-cleanup.timer

echo "Installed ephemeral-screenshot-cleanup.timer (user-level systemd)."
echo "Missing capture tools check:"
for tool in gnome-screenshot spectacle grim slurp wl-copy xclip notify-send python3 curl; do
  if command -v "$tool" >/dev/null 2>&1; then
    echo "  [OK] $tool"
  else
    echo "  [--] $tool (not installed)"
  fi
done
echo ""
echo "Bind a GNOME keyboard shortcut to:"
echo "  ${SCRIPT_DIR}/capture_ephemeral.sh"
