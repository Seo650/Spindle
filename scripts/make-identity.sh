#!/usr/bin/env bash
# Create the self-signed code-signing identity "Spindle Release" in the login keychain and
# keep an encrypted p12 backup in ~/.spindle-signing.
# The certificate is NOT marked trusted (no add-trusted-cert). Spindle is signed with it and
# macOS asks for "Open Anyway" on first launch.
set -euo pipefail

NAME="Spindle Release"
FILE_STEM="spindle-release"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
BACKUP_DIR="$HOME/.spindle-signing"
BACKUP_P12="$BACKUP_DIR/$FILE_STEM.p12"
BACKUP_CERT="$BACKUP_DIR/$FILE_STEM-cert.pem"
# Generic password item that holds the random backup password. The password is never printed.
BACKUP_SERVICE="Spindle signing backup"
BACKUP_ACCOUNT="$NAME"

usage() {
  cat <<USAGE
Usage: scripts/make-identity.sh [--help]
Creates the self-signed identity "$NAME" (10 years) in the login keychain and writes
an encrypted p12 backup to $BACKUP_DIR.
The backup password is random and is stored only in the login keychain as a generic
password (service "$BACKUP_SERVICE"). An existing identity or backup is never overwritten.
USAGE
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --help|-h) usage; exit 0 ;;
    *) echo "Error: unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

fail() { echo "Error: $*" >&2; exit 1; }

[ -f "$KEYCHAIN" ] || fail "login keychain not found: $KEYCHAIN"

# Refuse to overwrite an existing identity or backup. Do not use -v: the certificate is
# self-signed and not trusted, so it is not in the "valid identities only" list.
EXISTING="$(security find-identity -p codesigning "$KEYCHAIN" | grep -F "\"$NAME\"" || true)"
if [ -n "$EXISTING" ]; then
  echo "$EXISTING" >&2
  fail "identity \"$NAME\" already exists in $KEYCHAIN; not overwriting it"
fi
if [ -e "$BACKUP_P12" ] || [ -L "$BACKUP_P12" ] || [ -e "$BACKUP_CERT" ] || [ -L "$BACKUP_CERT" ]; then
  fail "backup already exists in $BACKUP_DIR; not overwriting it"
fi
if security find-generic-password -s "$BACKUP_SERVICE" -a "$BACKUP_ACCOUNT" "$KEYCHAIN" >/dev/null 2>&1; then
  fail "a keychain item for \"$BACKUP_SERVICE\" already exists; not overwriting it"
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/openssl.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF

# 10 years (3650 days).
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -config "$WORK/openssl.cnf" -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null

# macOS LibreSSL p12 is accepted by security import; newer OpenSSL 3 needs -legacy.
LEGACY=()
if openssl pkcs12 -help 2>&1 | grep -q -- '-legacy'; then LEGACY=(-legacy); fi

# Random backup password. It is passed to openssl through the environment and never printed.
# security import -P and add-generic-password -w only accept the value as an argument, so it is
# briefly visible in the process list while those commands run.
BACKUP_PASSWORD="$(openssl rand -hex 32)"
export SPINDLE_BACKUP_PASSWORD="$BACKUP_PASSWORD"

umask 077
mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"
openssl pkcs12 -export ${LEGACY[@]+"${LEGACY[@]}"} -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
  -name "$NAME" -out "$BACKUP_P12" -passout env:SPINDLE_BACKUP_PASSWORD
cp "$WORK/cert.pem" "$BACKUP_CERT"
chmod 600 "$BACKUP_P12" "$BACKUP_CERT"
unset SPINDLE_BACKUP_PASSWORD

# Store the backup password only in the login keychain.
security add-generic-password -a "$BACKUP_ACCOUNT" -s "$BACKUP_SERVICE" -w "$BACKUP_PASSWORD" \
  -T /usr/bin/security "$KEYCHAIN"

# Import the same encrypted p12 into the login keychain for codesign.
security import "$BACKUP_P12" -k "$KEYCHAIN" -T /usr/bin/codesign -P "$BACKUP_PASSWORD"
unset BACKUP_PASSWORD

# Show the identity without -v: it is untrusted, so -v would hide it.
security find-identity -p codesigning "$KEYCHAIN" | grep -F "\"$NAME\"" || true
echo "Created identity \"$NAME\" (valid for 10 years) in $KEYCHAIN."
echo "Backup: $BACKUP_P12 and $BACKUP_CERT"
echo "The backup password is stored in the login keychain as the generic password \"$BACKUP_SERVICE\"."
echo "The certificate is not trusted by macOS; that is expected for Spindle releases."
