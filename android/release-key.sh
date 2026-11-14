#!/usr/bin/env bash
# Creates the Android release signing key and gives it to the release workflow as repository secrets.
# Usage: android/release-key.sh   (needs `gh auth login`, and keytool from a JDK or Android Studio)
# The key is kept in ~/.maatu, outside the repo, and its password in the macOS Keychain when there is one.
# Back the key up: without it you can never ship an update that installs over an earlier release.
set -euo pipefail
cd "$(dirname "$0")"

dir="$HOME/.maatu"
keystore="$dir/maatu-release.jks"
if [ -e "$keystore" ]; then
  echo "$keystore already exists. Not replacing it: a new key could not update apps signed with the old one." >&2
  exit 1
fi

# The first one that runs: macOS has a keytool on the PATH that only asks you to install Java.
keytool=""
for candidate in "$(command -v keytool || true)" "/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/keytool"; do
  if [ -n "$candidate" ] && "$candidate" -help >/dev/null 2>&1; then keytool="$candidate"; break; fi
done
[ -z "$keytool" ] && { echo "keytool not found: install a JDK or Android Studio" >&2; exit 1; }

mkdir -p "$dir" && chmod 700 "$dir"
password="$(openssl rand -base64 48 | tr -d '/+=\n' | cut -c1-32)"
"$keytool" -genkeypair -noprompt -keystore "$keystore" -storetype PKCS12 -alias maatu -keyalg RSA -keysize 4096 \
  -validity 10000 -dname "CN=Maatu" -storepass "$password" -keypass "$password"
chmod 600 "$keystore"

if command -v security >/dev/null; then
  security add-generic-password -U -a maatu-release -s "Maatu Android signing key" -w "$password"
  where="the macOS Keychain (\"Maatu Android signing key\")"
else
  printf '%s\n' "$password" > "$dir/maatu-release.password" && chmod 600 "$dir/maatu-release.password"
  where="$dir/maatu-release.password"
fi

base64 < "$keystore" | tr -d '\n' | gh secret set ANDROID_KEYSTORE_BASE64
printf %s "$password" | gh secret set ANDROID_KEYSTORE_PASSWORD
printf %s "$password" | gh secret set ANDROID_KEY_PASSWORD
printf %s maatu | gh secret set ANDROID_KEY_ALIAS

echo "
Done. Release builds are now signed.
  Key:      $keystore
  Password: in $where
Back up both somewhere safe (a password manager is good)."
