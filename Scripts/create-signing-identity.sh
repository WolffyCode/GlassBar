#!/bin/bash
# Run manually once: creates a persistent local identity in the user's login keychain.
set -euo pipefail
umask 077

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IDENTITY="$(sed -n 's/^CODE_SIGN_IDENTITY = //p' "$ROOT/Configuration/Signing.xcconfig")"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -v -p codesigning "$KEYCHAIN" | grep -Fq "\"$IDENTITY\""; then
  echo "Signing identity already exists: $IDENTITY"
  exit 0
fi
trust_certificate() {
  security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$1"
}

if security find-certificate -c "$IDENTITY" "$KEYCHAIN" >/dev/null 2>&1; then
  # The one state this script can finish safely: an earlier run imported the certificate with its private key
  # and stopped before the trust step (for instance an authorization prompt left unanswered). Then the keychain
  # holds exactly one certificate of that name, the pair is listed as an identity, and the only reason it is
  # not valid is missing trust. Only the trust step is done; nothing is generated, replaced or deleted.
  CERTIFICATE_COUNT="$(security find-certificate -a -c "$IDENTITY" "$KEYCHAIN" | grep -c '^keychain: ' || true)"
  IDENTITY_LINES="$(security find-identity -p codesigning "$KEYCHAIN" | grep -F "\"$IDENTITY\"" || true)"
  if [ "$CERTIFICATE_COUNT" = "1" ] && [ "$(printf '%s\n' "$IDENTITY_LINES" | grep -c .)" = "1" ] \
     && printf '%s' "$IDENTITY_LINES" | grep -Fq "CSSMERR_TP_NOT_TRUSTED"; then
    RESUME="$(mktemp -d -t glassbar-signing)"
    trap 'rm -rf "$RESUME"' EXIT
    security find-certificate -c "$IDENTITY" -p "$KEYCHAIN" > "$RESUME/certificate.pem"
    echo "Found '$IDENTITY' with its private key but without code-signing trust; adding the trust only."
    trust_certificate "$RESUME/certificate.pem"
    if ! security find-identity -v -p codesigning "$KEYCHAIN" | grep -Fq "\"$IDENTITY\""; then
      echo "Trust was added but the identity is still not valid for code signing. Inspect it in Keychain Access." >&2
      exit 1
    fi
    echo "Ready: $IDENTITY. Keep this identity for subsequent builds."
    exit 0
  fi
  echo "A certificate named '$IDENTITY' exists but is not a valid signing identity." >&2
  echo "Inspect its private key, expiry and code-signing trust in Keychain Access; this script will not replace it." >&2
  exit 1
fi

WORK="$(mktemp -d -t glassbar-signing)"
trap 'rm -rf "$WORK"' EXIT
cat > "$WORK/certificate.cnf" <<CONFIG
[req]
prompt = no
distinguished_name = identity
x509_extensions = extensions
[identity]
CN = $IDENTITY
[extensions]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid
CONFIG

/usr/bin/openssl req -new -newkey rsa:2048 -nodes -x509 -sha256 -days 3650 \
  -config "$WORK/certificate.cnf" -keyout "$WORK/key.pem" -out "$WORK/certificate.pem"
# The transport file needs a password: Apple's importer reads an empty one differently from openssl and rejects
# the file ("MAC verification failed"). A random one-time password is used, and the algorithms Apple's importer
# reads are named rather than left to openssl's defaults, which newer openssl releases have changed.
head -c 24 /dev/urandom | base64 | tr -d '/+=' > "$WORK/transport-password"
/usr/bin/openssl pkcs12 -export -name "$IDENTITY" -inkey "$WORK/key.pem" \
  -in "$WORK/certificate.pem" -out "$WORK/identity.p12" -passout "file:$WORK/transport-password" \
  -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1
security import "$WORK/identity.p12" -k "$KEYCHAIN" -P "$(cat "$WORK/transport-password")" -T /usr/bin/codesign
trust_certificate "$WORK/certificate.pem"

if ! security find-identity -v -p codesigning "$KEYCHAIN" | grep -Fq "\"$IDENTITY\""; then
  echo "Identity was imported but is not valid for code signing. Inspect it in Keychain Access." >&2
  exit 1
fi
echo "Ready: $IDENTITY. Keep this identity for subsequent builds."
echo "The first build may ask for permission to access its private key."
