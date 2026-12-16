# Run with bash in Termux. Only the signed APK leaves private app storage.
set -euo pipefail
umask 077
cd "$HOME"
downloads="$HOME/storage/downloads"
input="$downloads/ADMIN-unsigned.apk"
expected=${1:-ce1175251d37258975026cb8d0a669f35eae601914f2932d4ca63a91703d641b}
[[ $expected =~ ^[a-f0-9]{64}$ ]] || exit 2
if [[ ! -r "$input" ]]; then
  echo "Download ADMIN-unsigned.apk and grant storage access with termux-setup-storage."
  exit 1
fi
for tool in keytool apksigner; do
  command -v "$tool" >/dev/null || { echo 'Run pkg install apksigner openjdk-21'; exit 1; }
done
dir="$HOME/.aman-admin"
mkdir -p "$dir"
tmp=$(mktemp -d "$dir/job.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
cp "$input" "$tmp/input.apk"
printf '%s  %s\n' "$expected" "$tmp/input.apk" | sha256sum -c -
key="$dir/admin.p12"
if [[ ! -e "$key" ]]; then
  echo 'If an Admin signing key exists elsewhere, stop and restore it first.'
  read -r -p 'Type NEW only for a new signing identity: ' choice
  [[ "$choice" == NEW ]] || exit 1
  keytool -genkeypair -storetype PKCS12 -keystore "$tmp/admin.p12" \
    -alias aman-admin -keyalg RSA -keysize 3072 -validity 10000 -dname 'CN=AMAN DRIVE ADMIN'
  ln "$tmp/admin.p12" "$key"
  echo 'Back up the encrypted ~/.aman-admin/admin.p12 privately before removing Termux.'
fi
out="$downloads/AMAN-ADMIN-${expected:0:10}.apk"
[[ ! -e "$out" ]] || { echo "Already exists: $out"; exit 1; }
apksigner sign --ks "$key" --ks-key-alias aman-admin --out "$tmp/admin.apk" "$tmp/input.apk"
apksigner verify --print-certs "$tmp/admin.apk"
apksigner verify --min-sdk-version 35 --max-sdk-version 35 "$tmp/admin.apk"
cp "$tmp/admin.apk" "$out"
cmp "$tmp/admin.apk" "$out"
echo "Verified: $out"
