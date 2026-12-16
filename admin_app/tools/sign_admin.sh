#!/usr/bin/env bash
# Only sign a private snapshot whose bytes match the selected release run.
set +x
set -euo pipefail
umask 077
die() { echo "$*" >&2; exit 1; }

case "$#:${1:-}" in
  3:--check) check_only=true; input=$2; expected=$3 ;;
  4:*) check_only=false; input=$1; expected=$2; key=$3; output=$4 ;;
  *) die 'Usage: sign_admin.sh --check APK SHA256 | APK SHA256 KEY.p12 OUTPUT.apk' ;;
esac
[[ "$expected" =~ ^[a-fA-F0-9]{64}$ ]] || die 'Supply the exact 64-digit SHA-256 from the release summary.'
[[ -f "$input" && -r "$input" ]] || die 'Missing APK.'
if ! "$check_only"; then
  [[ -f "$key" && -r "$key" && ! -L "$key" ]] || die 'Existing private PKCS12 key required.'
  [[ ! -e "$output" && ! -L "$output" ]] || die 'Output already exists.'
fi

if [[ -n ${ANDROID_BUILD_TOOLS:-} ]]; then
  PATH="$ANDROID_BUILD_TOOLS:$PATH"
elif [[ -z ${TERMUX_VERSION:-} && -n ${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}} ]]; then
  sdk=${ANDROID_HOME:-$ANDROID_SDK_ROOT}
  signer=$(find "$sdk/build-tools" -type f -name apksigner | sort -V | tail -1)
  [[ -n "$signer" ]] || die 'Missing Android Build Tools.'
  PATH="${signer%/*}:$PATH"
fi
for tool in aapt apksigner zipalign unzip sha256sum; do
  command -v "$tool" >/dev/null || die "Missing $tool. Check Android Build Tools."
done
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cp -- "$input" "$tmp/input.apk"
actual=$(sha256sum "$tmp/input.apk")
[[ ${actual%% *} == "${expected,,}" ]] || die 'SHA-256 mismatch. Check the exact Actions run and attempt.'

inspect_apk() {
  local manifest="$tmp/badging" minimum target
  unzip -tq "$1"
  aapt dump badging "$1" > "$manifest"
  grep -q "^package: name='com\.amandrive\.admin' " "$manifest" || die 'Wrong Admin package.'
  grep -Eq "^native-code: 'arm64-v8a'[[:space:]]*$" "$manifest" || die 'Expected ARM64 only.'
  if grep -q '^application-debuggable' "$manifest"; then die 'Debug APK rejected.'; fi
  minimum=$(sed -n "s/^sdkVersion:'\([0-9]*\)'$/\1/p" "$manifest")
  target=$(sed -n "s/^targetSdkVersion:'\([0-9]*\)'$/\1/p" "$manifest")
  [[ $minimum =~ ^[0-9]+$ && $target =~ ^[0-9]+$ ]] || die 'Missing SDK metadata.'
  (( minimum <= 35 && target >= 24 )) || die 'Android 15 SDK checks failed.'
}

inspect_apk "$tmp/input.apk"
if apksigner verify "$tmp/input.apk" >/dev/null 2>&1; then die 'Expected an unsigned release.'; fi
zipalign -P 16 -f 4 "$tmp/input.apk" "$tmp/aligned.apk"
zipalign -c -P 16 4 "$tmp/aligned.apk"
inspect_apk "$tmp/aligned.apk"
if "$check_only"; then
  echo 'Unsigned Admin input verified. No signing performed.'
  exit 0
fi
# apksigner prompts locally. No secrets in arguments, logs or environment.
apksigner sign --ks "$key" --ks-type PKCS12 --ks-key-alias "${ADMIN_KEY_ALIAS:-aman-admin}" \
  --out "$tmp/signed.apk" "$tmp/aligned.apk"
apksigner verify --print-certs "$tmp/signed.apk"
apksigner verify --min-sdk-version 35 --max-sdk-version 35 "$tmp/signed.apk"
zipalign -c -P 16 4 "$tmp/signed.apk"
inspect_apk "$tmp/signed.apk"
(set -C; cat "$tmp/signed.apk" > "$output")
cmp "$tmp/signed.apk" "$output"
sha256sum "$output"
