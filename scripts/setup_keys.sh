#!/bin/bash
# PullTimer — one-time key setup. Run this ONCE, on your own Mac:
#
#   bash <(curl -fsSL https://raw.githubusercontent.com/sparkling178/PullTimer/main/scripts/setup_keys.sh)
#
# It creates PullTimer's two secret keys on this Mac and walks you through adding them to the
# GitHub repo's Secrets. Nothing is uploaded anywhere by this script; you paste the values yourself.
#
#   1. Update key (Sparkle EdDSA): every installed PullTimer only accepts updates signed with it.
#   2. Signing certificate (self-signed): gives every version the same identity, so macOS keeps
#      the Reminders permission after updates.
#
# A backup folder is written to your Desktop. Store its contents in your password manager, then
# delete the folder. If these keys are lost, installed copies can no longer be updated automatically.
set -euo pipefail

REPO="sparkling178/PullTimer"
ACCOUNT="io.github.sparkling178.pulltimer"
CERT_NAME="PullTimer Signing"
SPARKLE_VERSION="2.10.1"
SPARKLE_SHA256="1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27"
OPENSSL="/usr/bin/openssl"          # Apple's built-in LibreSSL: its .p12 files import cleanly on macOS
BACKUP="$HOME/Desktop/PullTimer-keys-BACKUP"

if [[ "$(uname)" != "Darwin" ]]; then echo "Run this on your Mac."; exit 1; fi
if [[ -e "$BACKUP" ]]; then
  echo "A backup folder already exists at: $BACKUP"
  echo "Keys may already have been created. Move that folder away first if you really want new keys."
  exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$BACKUP"
chmod 700 "$BACKUP"

echo
echo "PullTimer key setup"
echo "==================="
echo
echo "[1/3] Downloading Sparkle's key tool (checksum-verified)…"
curl -fsSL -o "$WORK/sparkle.tar.xz" \
  "https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/Sparkle-$SPARKLE_VERSION.tar.xz"
echo "$SPARKLE_SHA256  $WORK/sparkle.tar.xz" | shasum -a 256 -c - >/dev/null \
  || { echo "Checksum mismatch — aborting."; exit 1; }
tar -xJf "$WORK/sparkle.tar.xz" -C "$WORK"
GENKEYS="$WORK/bin/generate_keys"

echo "[2/3] Creating the update key…"
echo "      (macOS may ask to allow access to your keychain — choose Allow.)"
"$GENKEYS" --account "$ACCOUNT" >/dev/null
PUBLIC_KEY="$("$GENKEYS" --account "$ACCOUNT" -p | tail -n 1 | tr -d '[:space:]')"
"$GENKEYS" --account "$ACCOUNT" -x "$BACKUP/sparkle_private_key.txt" >/dev/null
SPARKLE_PRIVATE_KEY="$(tr -d '[:space:]' < "$BACKUP/sparkle_private_key.txt")"
printf '%s\n' "$PUBLIC_KEY" > "$BACKUP/sparkle_public_key.txt"

echo "[3/3] Creating the signing certificate…"
P12_PASSWORD="$("$OPENSSL" rand -base64 32 | tr -dc 'A-Za-z0-9' | cut -c1-28)"
cat > "$WORK/cert.cnf" <<EOF
[ req ]
distinguished_name = dn
x509_extensions = ext
prompt = no
[ dn ]
CN = $CERT_NAME
O = sparkling178
[ ext ]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF
"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$WORK/cert.cnf" \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" >/dev/null 2>&1
"$OPENSSL" pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$CERT_NAME" \
  -passout "pass:$P12_PASSWORD" -out "$BACKUP/signing_certificate.p12"
printf '%s\n' "$P12_PASSWORD" > "$BACKUP/signing_certificate_password.txt"
P12_BASE64="$(base64 -i "$BACKUP/signing_certificate.p12" | tr -d '\n')"

cat > "$BACKUP/README.txt" <<EOF
PullTimer secret keys — created $(date)

Store these files in your password manager (or another safe place), then delete this folder.
Never commit them to GitHub or send them to anyone.

  sparkle_private_key.txt            -> GitHub secret SPARKLE_PRIVATE_KEY
  signing_certificate.p12            -> GitHub secret SIGNING_CERT_P12 (as base64: base64 -i signing_certificate.p12)
  signing_certificate_password.txt   -> GitHub secret SIGNING_CERT_PASSWORD
  sparkle_public_key.txt             -> NOT secret; goes into Info.plist (SUPublicEDKey)

The update key is also stored in your login keychain (item for account "$ACCOUNT").
EOF
chmod 600 "$BACKUP"/*

echo
echo "Keys created. Now add three secrets to GitHub."
echo "The secrets page is opening in your browser:"
echo "  https://github.com/$REPO/settings/secrets/actions"
open "https://github.com/$REPO/settings/secrets/actions" 2>/dev/null || true
echo
echo "For each one: click \"New repository secret\", type the Name exactly as shown,"
echo "paste (⌘V) into \"Secret\", then click \"Add secret\"."

copy_secret() {
  local name="$1" value="$2"
  printf '%s' "$value" | pbcopy
  echo
  echo "  → Copied value for:  $name"
  read -r -p "    Add it on GitHub, then press Return… " _ </dev/tty
}

copy_secret "SIGNING_CERT_P12"      "$P12_BASE64"
copy_secret "SIGNING_CERT_PASSWORD" "$P12_PASSWORD"
copy_secret "SPARKLE_PRIVATE_KEY"   "$SPARKLE_PRIVATE_KEY"
printf '' | pbcopy        # clear the clipboard

echo
echo "Done. Last step — send this PUBLIC key to Claude (it is safe to share):"
echo
echo "    $PUBLIC_KEY"
echo
echo "Then: save the files in  $BACKUP  to your password manager and delete the folder."
