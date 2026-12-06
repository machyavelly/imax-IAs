#!/bin/bash
# Creates "iMax IA Signing", a personal code-signing certificate, in your login
# Keychain. build.sh uses it automatically, so every build carries the same
# signature and the Keychain stops asking for your password after each rebuild.
# Run it once. It stays on this Mac only; nothing is sent anywhere.

set -euo pipefail
NAME="iMax IA Signing"

if security find-identity -p codesigning 2>/dev/null | grep -q "\"$NAME\""; then
  echo "\"$NAME\" already exists — nothing to do."
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
PASS="imax-$(date +%s)"

cat > "$WORK/cert.cnf" <<CNF
[ req ]
distinguished_name = dn
prompt = no
x509_extensions = ext
[ dn ]
CN = $NAME
[ ext ]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CNF

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" -config "$WORK/cert.cnf" 2>/dev/null
openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
  -name "$NAME" -out "$WORK/id.p12" -passout "pass:$PASS" 2>/dev/null

security import "$WORK/id.p12" -k "$HOME/Library/Keychains/login.keychain-db" \
  -P "$PASS" -T /usr/bin/codesign >/dev/null

echo "Created \"$NAME\" in your login Keychain."
echo "Now run ./build.sh — it will sign with it."
echo "The first launch asks one last time: enter your password and click Always Allow."
