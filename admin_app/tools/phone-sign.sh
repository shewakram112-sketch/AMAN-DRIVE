# Run with bash in Termux. No shared directory or new key is required.
set +x
set -euo pipefail
umask 077
die() { echo "$*" >&2; exit 1; }
expected=${1:-}
[[ $# == 1 && $expected =~ ^[a-fA-F0-9]{64}$ ]] || die 'Usage: bash phone-sign.sh SHA256_FROM_RELEASE_RUN'
expected=${expected,,}
tools=$(cd "$(dirname "$0")" && pwd -P)
dir="$HOME/.aman-admin"
key="$dir/admin.p12"
[[ ! -L "$dir" && -f "$key" && ! -L "$key" && -r "$key" ]] ||
  die 'Stop. Check your existing Admin key, laptop and private backups. No key created.'
[[ -f "$tools/sign_admin.sh" ]] || die 'Keep both signing scripts together.'
for tool in termux-storage-get timeout sha256sum aapt apksigner zipalign unzip; do
  command -v "$tool" >/dev/null || die "Missing $tool. See the Admin signing guide."
done
out="$dir/AMAN-ADMIN-${expected:0:12}.apk"
[[ ! -e "$out" && ! -L "$out" ]] || die 'Output already exists.'
tmp=$(mktemp -d "$dir/job.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
trap 'exit 130' INT TERM HUP
echo 'Select ADMIN-unsigned.apk in the Android picker. Ctrl+C cancels.'
# StorageGet may return before Android even opens the picker.
deadline=$((SECONDS + 180))
timeout 180 termux-storage-get "$tmp/selected.apk" || die 'Picker failed or timed out.'
while (( SECONDS < deadline )); do
  if [[ -s "$tmp/selected.apk" && ! -L "$tmp/selected.apk" ]]; then
    digest=$(sha256sum "$tmp/selected.apk")
    if [[ ${digest%% *} == "$expected" ]]; then
      # The signer rechecks its own copy before parsing or signing.
      TMPDIR="$tmp" bash "$tools/sign_admin.sh" "$tmp/selected.apk" "$expected" "$key" "$out"
      echo "Verified APK: $out"
      printf 'Open locally with: termux-open --view --content-type application/vnd.android.package-archive %q\n' "$out"
      exit 0
    fi
  fi
  sleep 1
done
die 'No matching file received. Check cancellation, the API add-on and SHA-256.'
