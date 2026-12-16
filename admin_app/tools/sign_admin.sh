#!/usr/bin/env bash
# Run on the signing machine with Android SDK Build Tools and JDK 17.
set -euo pipefail
umask 077
if [[ $# != 3 ]]; then
  echo "Usage: $0 unsigned.apk admin.p12 output.apk" >&2
  exit 2
fi
input=$1
keystore=$2
output=$3
[[ -f "$input" && -f "$keystore" && ! -e "$output" ]] || {
  echo "Check the input APK and key. Output must be a new file." >&2
  exit 1
}
tools=${ANDROID_BUILD_TOOLS:-}
if [[ -z "$tools" ]]; then
  sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}
  : "${sdk:?Set ANDROID_HOME or ANDROID_BUILD_TOOLS}"
  tools=$(find "$sdk/build-tools" -name apksigner -type f | sort -V | tail -1)
  tools=${tools%/*}
fi
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
"$tools/aapt" dump badging "$input" > "$temp/manifest"
grep -F "package: name='com.amandrive.admin'" "$temp/manifest"
grep -F "native-code: 'arm64-v8a'" "$temp/manifest"
if grep -q '^application-debuggable' "$temp/manifest"; then
  echo "Refusing a debuggable build" >&2
  exit 1
fi
if "$tools/apksigner" verify "$input" >/dev/null 2>&1; then
  echo "Expected an unsigned release" >&2
  exit 1
fi
"$tools/zipalign" -P 16 -f 4 "$input" "$temp/aligned.apk"
args=(--ks "$keystore" --ks-key-alias "${ADMIN_KEY_ALIAS:-aman-admin}")
if [[ -n ${ADMIN_STORE_PASSWORD:-} ]]; then
  args+=(--ks-pass env:ADMIN_STORE_PASSWORD)
fi
"$tools/apksigner" sign "${args[@]}" --out "$temp/signed.apk" "$temp/aligned.apk"
"$tools/apksigner" verify --print-certs "$temp/signed.apk"
"$tools/apksigner" verify --min-sdk-version 35 --max-sdk-version 35 "$temp/signed.apk"
"$tools/zipalign" -c -P 16 4 "$temp/signed.apk"
unzip -tq "$temp/signed.apk"
cp "$temp/signed.apk" "$output"
sha256sum "$output"
