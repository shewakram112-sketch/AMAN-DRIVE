#!/usr/bin/env bash
set -euo pipefail
umask 077
[[ ${GITHUB_REF:-} == refs/heads/aman-drive-cloud-verified && ${GITHUB_EVENT_NAME:-} == workflow_dispatch ]]
[[ ${#ARCHIVE_PASSWORD} -ge 24 && -n "$ADMIN_STORE_PASSWORD" && -n "$APP_KEY" && -n "$ADMIN_KEY" ]]
keys=$(mktemp -d "$RUNNER_TEMP/keys.XXXXXXXX")
trap 'rm -f "$keys/app.jks" "$keys/admin.p12"; rmdir "$keys"' EXIT
[[ "$BUILD_NUMBER" =~ ^[1-9][0-9]{0,9}$ ]] && (( BUILD_NUMBER <= 2100000000 )) || exit 2
export AMAN_ANDROID_KEYSTORE="$keys/app.jks" ADMIN_KEYSTORE="$keys/admin.p12"
printf '%s' "$APP_KEY" | base64 -d > "$AMAN_ANDROID_KEYSTORE"
printf '%s' "$ADMIN_KEY" | base64 -d > "$ADMIN_KEYSTORE"
unset APP_KEY ADMIN_KEY
export ANDROID_BUILD_TOOLS="$(dirname "$(find "$ANDROID_HOME/build-tools" -name apksigner | sort -V | tail -1)")"
export ADMIN_FLUTTER="$(command -v flutter)"
env -u ARCHIVE_PASSWORD bash tools/release_android.sh
tar -C "build/distribution-$BUILD_NUMBER" -cf - AMAN-DRIVE.apk AMAN-ADMIN.apk AMAN-DRIVE.aab SHA256SUMS |
  gpg --batch --pinentry-mode loopback --passphrase-fd 3 --symmetric --cipher-algo AES256 -o release.tar.gpg 3<<<"$ARCHIVE_PASSWORD"
