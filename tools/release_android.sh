#!/usr/bin/env bash
# یہ عمل صرف مقامی فائلیں تیار کرتا ہے۔ سرور یا اسٹور پر کچھ شائع نہیں کرتا۔
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
for name in AMAN_APPLICATION_ID AMAN_ANDROID_KEYSTORE AMAN_ANDROID_STORE_PASSWORD \
    AMAN_ANDROID_KEY_ALIAS AMAN_ANDROID_KEY_PASSWORD ADMIN_KEYSTORE ADMIN_KEY_ALIAS \
    API_BASE_URL MAP_TILE_URL MAP_TILE_ATTRIBUTION BUILD_NUMBER ANDROID_BUILD_TOOLS; do
    [[ -n "${!name:-}" ]] || { echo "معلومات درکار ہیں $name" >&2; exit 2; }
done
[[ $AMAN_APPLICATION_ID =~ ^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$ ]]
[[ $AMAN_APPLICATION_ID != com.example.* && $AMAN_APPLICATION_ID != com.amandrive.admin ]]
[[ $BUILD_NUMBER =~ ^[1-9][0-9]*$ && $API_BASE_URL == https://* && $MAP_TILE_URL == https://* ]]
[[ $MAP_TILE_URL == *'{x}'* && $MAP_TILE_URL == *'{y}'* && $MAP_TILE_URL == *'{z}'* ]]
[[ $AMAN_ANDROID_KEYSTORE == /* && -f $AMAN_ANDROID_KEYSTORE && $ADMIN_KEYSTORE == /* && -f $ADMIN_KEYSTORE ]]
tools=$ANDROID_BUILD_TOOLS
for bin in apksigner zipalign aapt; do test -x "$tools/$bin"; done
command -v jarsigner >/dev/null
command -v unzip >/dev/null
app=${APP_FLUTTER:-flutter}
admin=${ADMIN_FLUTTER:-flutter}
"$app" pub get --enforce-lockfile
"$app" analyze --no-pub
"$app" test --no-pub
(cd admin_app && "$admin" pub get --enforce-lockfile && "$admin" analyze --no-pub && "$admin" test --no-pub)
out="$PWD/build/distribution-$BUILD_NUMBER"
mkdir -p build
mkdir "$out"
args=(--release --no-pub "--build-number=$BUILD_NUMBER" "--dart-define=API_BASE_URL=$API_BASE_URL")
maps=("--dart-define=AMAN_APPLICATION_ID=$AMAN_APPLICATION_ID" "--dart-define=MAP_TILE_URL=$MAP_TILE_URL" "--dart-define=MAP_TILE_ATTRIBUTION=$MAP_TILE_ATTRIBUTION")
"$app" build apk "${args[@]}" "${maps[@]}"
"$app" build appbundle "${args[@]}" "${maps[@]}"
cp build/app/outputs/flutter-apk/app-release.apk "$out/AMAN-DRIVE.apk"
cp build/app/outputs/bundle/release/app-release.aab "$out/AMAN-DRIVE.aab"
unzip -tq "$out/AMAN-DRIVE.apk"
unzip -tq "$out/AMAN-DRIVE.aab"
"$tools/apksigner" verify --print-certs "$out/AMAN-DRIVE.apk"
"$tools/zipalign" -c -P 16 4 "$out/AMAN-DRIVE.apk"
"$tools/aapt" dump badging "$out/AMAN-DRIVE.apk" >"$out/badging.txt"
grep -F "package: name='$AMAN_APPLICATION_ID'" "$out/badging.txt"
if grep -q application-debuggable "$out/badging.txt"; then exit 1; fi
LC_ALL=C jarsigner -J-Duser.language=en -verify "$out/AMAN-DRIVE.aab" | grep -F 'jar verified.'
(cd admin_app
 "$admin" build apk "${args[@]}" --target-platform android-arm64 --split-per-abi
 bash tools/sign_admin.sh build/app/outputs/flutter-apk/app-arm64-v8a-release.apk "$ADMIN_KEYSTORE" "$out/AMAN-ADMIN.apk")
(cd "$out" && sha256sum *.apk *.aab > SHA256SUMS)
