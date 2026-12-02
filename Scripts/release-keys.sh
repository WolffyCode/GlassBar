#!/bin/bash
# Creates the key pair that vouches for GlassBar's updates, once per project. Sparkle's generate_keys keeps the
# private key in the login keychain (it never leaves this Mac unless exported for a backup); the public key is
# printed and written into Configuration/Updates.xcconfig, where the app picks it up at the next build.
# Running it again creates nothing new: it reads the key that is already in the keychain.
#
#   Scripts/release-keys.sh
set -euo pipefail
source "$(dirname "$0")/release-common.sh"

GENERATE_KEYS="$(sparkle_tool generate_keys)"
"$GENERATE_KEYS" >/dev/null
PUBLIC_KEY="$("$GENERATE_KEYS" -p | tail -1 | tr -d '[:space:]')"
[ -n "$PUBLIC_KEY" ] || die "generate_keys printed no public key"

CURRENT="$(config_value SPARKLE_PUBLIC_KEY)"
if [ -n "$CURRENT" ] && [ "$CURRENT" != "$PUBLIC_KEY" ]; then
  die "Configuration/Updates.xcconfig already holds a different key ($CURRENT). Apps in use trust only that one; replace it by hand only if you mean to."
fi
sed -i '' "s|^SPARKLE_PUBLIC_KEY[[:space:]]*=.*|SPARKLE_PUBLIC_KEY = $PUBLIC_KEY|" "$UPDATES_CONFIG"
echo "Public key: $PUBLIC_KEY"
echo "Written to Configuration/Updates.xcconfig. Commit it; the private key stays in the login keychain."
