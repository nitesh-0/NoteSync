#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KEY_PROPS="${PROJECT_ROOT}/android/key.properties"

cd "$PROJECT_ROOT"

if [ ! -f "$KEY_PROPS" ]; then
  cat <<'EOF'
Missing android/key.properties for signed release APK builds.

1. Generate a persistent keystore ONCE (keep it backed up & OUT of git):
   keytool -genkey -v \
     -keystore "$HOME/localvault-release.jks" \
     -keyalg RSA -keysize 2048 -validity 10000 \
     -alias localvault

2. Create android/key.properties:
   storePassword=<YOUR_STORE_PASSWORD>
   keyPassword=<YOUR_KEY_PASSWORD>
   keyAlias=localvault
   storeFile=/home/<user>/localvault-release.jks

3. Configure android/app/build.gradle.kts to read key.properties for the
   release signingConfig, then re-run this script so future
   `adb install -r` updates preserve user data.
EOF
  exit 1
fi

echo "Building signed Android release APK..."
flutter build apk --release

APK_PATH="${PROJECT_ROOT}/build/app/outputs/flutter-apk/app-release.apk"
echo "Built: ${APK_PATH}"
echo "Install/update preserving user data: adb install -r ${APK_PATH}"
