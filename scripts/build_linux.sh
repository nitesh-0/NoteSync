#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="localvault"
APP_VERSION="${APP_VERSION:-1.0.0}"
ARCH="amd64"
BUILD_DIR="${PROJECT_ROOT}/build/linux/x64/release/bundle"
DIST_DIR="${PROJECT_ROOT}/build/dist"

cd "$PROJECT_ROOT"

echo "Building NoteSync Linux release bundle..."
flutter build linux --release

mkdir -p "$DIST_DIR"

if command -v dpkg-deb >/dev/null 2>&1; then
  PKG_DIR="${DIST_DIR}/${APP_NAME}_${APP_VERSION}_${ARCH}"
  rm -rf "$PKG_DIR"
  mkdir -p \
    "${PKG_DIR}/DEBIAN" \
    "${PKG_DIR}/opt/${APP_NAME}" \
    "${PKG_DIR}/usr/local/bin" \
    "${PKG_DIR}/usr/share/applications"

  cp -a "${BUILD_DIR}/." "${PKG_DIR}/opt/${APP_NAME}/"

  # Bundle RAM-only Temp Screenshot helper scripts inside the .deb so users
  # don't have to download or copy scripts manually.
  mkdir -p "${PKG_DIR}/opt/${APP_NAME}/ubuntu"
  cp "${PROJECT_ROOT}/scripts/ubuntu/capture_ephemeral.sh" \
    "${PROJECT_ROOT}/scripts/ubuntu/capture_ephemeral_full.sh" \
    "${PROJECT_ROOT}/scripts/ubuntu/capture_portal.py" \
    "${PKG_DIR}/opt/${APP_NAME}/ubuntu/"
  chmod 755 \
    "${PKG_DIR}/opt/${APP_NAME}/ubuntu/capture_ephemeral.sh" \
    "${PKG_DIR}/opt/${APP_NAME}/ubuntu/capture_ephemeral_full.sh"
  chmod 644 "${PKG_DIR}/opt/${APP_NAME}/ubuntu/capture_portal.py"

  APP_ID="com.localvault.localvault"

  for SZ in 48 128 256 512; do
    ICON_SRC="${PROJECT_ROOT}/linux/runner/icons/${APP_NAME}_${SZ}.png"
    if [ -f "$ICON_SRC" ]; then
      ICON_DEST="${PKG_DIR}/usr/share/icons/hicolor/${SZ}x${SZ}/apps"
      mkdir -p "$ICON_DEST"
      cp "$ICON_SRC" "${ICON_DEST}/${APP_NAME}.png"
      cp "$ICON_SRC" "${ICON_DEST}/${APP_ID}.png"
    fi
  done

  cat > "${PKG_DIR}/usr/local/bin/${APP_NAME}" <<'EOF'
#!/usr/bin/env bash
exec /opt/localvault/localvault "$@"
EOF
  chmod 755 "${PKG_DIR}/usr/local/bin/${APP_NAME}"

  cat > "${PKG_DIR}/usr/local/bin/notesync-shot" <<'EOF'
#!/usr/bin/env bash
exec /opt/localvault/ubuntu/capture_ephemeral.sh "$@"
EOF
  chmod 755 "${PKG_DIR}/usr/local/bin/notesync-shot"

  cat > "${PKG_DIR}/usr/local/bin/notesync-shot-full" <<'EOF'
#!/usr/bin/env bash
exec /opt/localvault/ubuntu/capture_ephemeral_full.sh "$@"
EOF
  chmod 755 "${PKG_DIR}/usr/local/bin/notesync-shot-full"

  cat > "${PKG_DIR}/usr/share/applications/${APP_ID}.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=NoteSync
Comment=Offline-first private notes, files, and local LAN sync
Exec=/usr/local/bin/${APP_NAME}
Icon=${APP_ID}
StartupWMClass=${APP_ID}
Terminal=false
Categories=Utility;Office;
EOF

  cat > "${PKG_DIR}/DEBIAN/postinst" <<'EOF'
#!/usr/bin/env bash
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -f -t /usr/share/icons/hicolor >/dev/null 2>&1 || true
fi
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database /usr/share/applications >/dev/null 2>&1 || true
fi
EOF
  chmod 755 "${PKG_DIR}/DEBIAN/postinst"

  cat > "${PKG_DIR}/DEBIAN/control" <<EOF
Package: ${APP_NAME}
Version: ${APP_VERSION}
Section: utils
Priority: optional
Architecture: ${ARCH}
Maintainer: NoteSync <local@localhost>
Recommends: python3, python3-dbus, python3-gi, wl-clipboard, xclip, libnotify-bin
Description: Offline-first notes, files, and local HTTPS sync across Linux and Android.
EOF

  DEB_PATH="${DIST_DIR}/${APP_NAME}_${APP_VERSION}_${ARCH}.deb"
  dpkg-deb --root-owner-group --build "$PKG_DIR" "$DEB_PATH"
  echo "Packaged Debian installer: ${DEB_PATH}"
  echo "Install with: sudo dpkg -i ${DEB_PATH}"
else
  TAR_PATH="${DIST_DIR}/${APP_NAME}_${APP_VERSION}_linux_x64.tar.gz"
  tar -czf "$TAR_PATH" -C "$BUILD_DIR" .
  echo "dpkg-deb not found; packaged release archive: ${TAR_PATH}"
fi
