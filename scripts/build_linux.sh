#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="localvault"
APP_VERSION="${APP_VERSION:-1.0.0}"
ARCH="amd64"
BUILD_DIR="${PROJECT_ROOT}/build/linux/x64/release/bundle"
DIST_DIR="${PROJECT_ROOT}/build/dist"

cd "$PROJECT_ROOT"

echo "Building LocalVault Linux release bundle..."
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

  cat > "${PKG_DIR}/usr/local/bin/${APP_NAME}" <<'EOF'
#!/usr/bin/env bash
exec /opt/localvault/localvault "$@"
EOF
  chmod 755 "${PKG_DIR}/usr/local/bin/${APP_NAME}"

  cat > "${PKG_DIR}/usr/share/applications/${APP_NAME}.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=LocalVault
Comment=Offline-first private notes, files, and local LAN sync
Exec=/usr/local/bin/${APP_NAME}
Terminal=false
Categories=Utility;Office;
EOF

  cat > "${PKG_DIR}/DEBIAN/control" <<EOF
Package: ${APP_NAME}
Version: ${APP_VERSION}
Section: utils
Priority: optional
Architecture: ${ARCH}
Maintainer: LocalVault User <local@localhost>
Description: Offline-first cross-platform notes and pure HTTP LAN sync vault.
EOF

  DEB_PATH="${DIST_DIR}/${APP_NAME}_${APP_VERSION}_${ARCH}.deb"
  dpkg-deb --build "$PKG_DIR" "$DEB_PATH"
  echo "Packaged Debian installer: ${DEB_PATH}"
  echo "Install with: sudo dpkg -i ${DEB_PATH}"
else
  TAR_PATH="${DIST_DIR}/${APP_NAME}_${APP_VERSION}_linux_x64.tar.gz"
  tar -czf "$TAR_PATH" -C "$BUILD_DIR" .
  echo "dpkg-deb not found; packaged release archive: ${TAR_PATH}"
fi
