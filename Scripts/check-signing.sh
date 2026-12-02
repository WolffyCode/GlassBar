#!/bin/bash
# Checks that GlassBar.app and every piece of code inside it carry the same signature, none of them ad hoc, so that
# an update keeps the Accessibility permission. Exits non-zero and says which piece differs otherwise.
#
#   Scripts/check-signing.sh path/to/GlassBar.app
set -euo pipefail

APP="${1:?usage: Scripts/check-signing.sh path/to/GlassBar.app}"
if [ ! -d "$APP" ]; then
  echo "No app at $APP" >&2
  exit 1
fi

# The first authority is the certificate that signed the code; an ad hoc signature has none.
authority() {
  codesign -dvv "$1" 2>&1 | sed -n 's/^Authority=//p' | head -1
}

EXPECTED="$(authority "$APP")"
if [ -z "$EXPECTED" ]; then
  echo "FAIL $APP is signed ad hoc or not at all" >&2
  exit 1
fi

FAILED=0
CONTENTS="$APP/Contents/Frameworks/Sparkle.framework/Versions/Current"
PIECES=("$APP/Contents/Frameworks/Sparkle.framework")
shopt -s nullglob
for piece in "$CONTENTS"/XPCServices/*.xpc "$CONTENTS/Autoupdate" "$CONTENTS/Updater.app"; do
  if [ -e "$piece" ]; then
    PIECES+=("$piece")
  fi
done
for piece in "${PIECES[@]}"; do
  FOUND="$(authority "$piece")"
  if [ "$FOUND" = "$EXPECTED" ]; then
    echo "ok   ${piece#"$APP"/}"
  else
    echo "FAIL ${piece#"$APP"/}: signed by '${FOUND:-ad hoc}', expected '$EXPECTED'" >&2
    FAILED=1
  fi
done

if ! codesign --verify --deep --strict "$APP" 2>/dev/null; then
  echo "FAIL codesign --verify --deep --strict rejects $APP" >&2
  FAILED=1
fi
if [ "$FAILED" -ne 0 ]; then
  exit 1
fi
echo "All code in $(basename "$APP") is signed by '$EXPECTED'."
echo "Designated requirement, which the Accessibility permission is tied to:"
codesign -d -r- "$APP" 2>&1 | sed -n 's/^designated => /  /p'
