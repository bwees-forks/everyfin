#!/usr/bin/env bash
# sign_apple.sh <app> <ios|tvos>   Signs a finished app the way Apple's shop and TestFlight want it, on a Mac. The build scripts run this.
# APPLE_KEYS is a folder outside of this repository. In it are distribution.p12, the certificate "Apple Distribution" with its
# key, password, which opens that file, and ios.mobileprovision or tvos.mobileprovision. docs/apple.md says where they come from.
# The certificate goes into a keychain of its own, which is gone again afterwards. Nobody's keychains or their settings are touched.
# TRY_SIGNING=yes takes a certificate that Apple has not given out, for trying all of this, and asks Apple nothing.
set -euo pipefail
app=$1 system=$2
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
keychain=$work/everyfin.keychain-db
# Everything about keychains is written down in the home of whoever asks, such as which of them are looked through.
export HOME=$work
tidy() {
  [[ ! -e $keychain ]] || security delete-keychain "$keychain"
  rm -rf "$work"
}
trap tidy EXIT
mkdir -p "$HOME/Library/Preferences"
fail() {
  echo "$1" >&2
  exit 1
}

for name in distribution.p12 password "$system.mobileprovision"; do
  [[ -s $APPLE_KEYS/$name ]] || fail "$APPLE_KEYS has no $name. See docs/apple.md"
done
openssl pkcs12 -in "$APPLE_KEYS/distribution.p12" -passin "file:$APPLE_KEYS/password" -nokeys -clcerts 2>/dev/null |
  openssl x509 -outform der -out "$work/certificate" 2>/dev/null || fail "The password does not open $APPLE_KEYS/distribution.p12"
python3 "$here/apple_profile.py" "$APPLE_KEYS/$system.mobileprovision" "$work/certificate" "$app" "$system" >"$work/rights.plist"
identity=$(openssl x509 -inform der -in "$work/certificate" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')
who=$(openssl x509 -inform der -in "$work/certificate" -noout -subject)
[[ $who == *"Apple Distribution"* ]] || fail "The certificate is of another kind than \"Apple Distribution\": $who"

password=$(openssl rand -hex 24)
security create-keychain -p "$password" "$keychain"
security list-keychains -d user -s "$keychain"
security set-keychain-settings "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$APPLE_KEYS/distribution.p12" -k "$keychain" -f pkcs12 -P "$(<"$APPLE_KEYS/password")" -T /usr/bin/codesign >/dev/null
# Or macOS would ask somebody at the screen whether codesign may use the key.
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null

sign() { codesign --force --keychain "$keychain" --sign "$identity" "$@"; }
time=--timestamp
[[ ${TRY_SIGNING:-} != yes ]] || time=--timestamp=none
cp "$APPLE_KEYS/$system.mobileprovision" "$app/embedded.mobileprovision"
# From the inside out: each signature counts what lies in it. Apple turns down an app for which the engine was not signed by
# itself before. That of the iPhone comes signed by its makers, that of the Apple TV does not, and gets the same kind of signature.
for part in "$app"/Frameworks/*.framework; do
  sign "$time" --options runtime "$part"
done
sign "$time" --entitlements "$work/rights.plist" --generate-entitlement-der "$app"

# What can be found out without Apple.
codesign --verify --deep --strict "$app"
[[ ${TRY_SIGNING:-} == yes ]] || codesign --verify --deep --strict -R='anchor apple generic' "$app" ||
  fail "The signature does not lead to Apple. The certificate between the two, \"Worldwide Developer Relations\", is missing in distribution.p12"
echo "Signed by $(codesign -dvv "$app" 2>&1 | sed -n 's/^Authority=//p' | head -1)"
