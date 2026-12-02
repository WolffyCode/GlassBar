#!/bin/bash
# Xcode build phase, run after Sparkle.framework is embedded and before Xcode signs GlassBar.app itself.
#
# Sparkle ships its framework and the helpers inside it already signed by its own developers. macOS keeps the
# Accessibility permission only for code signed the way GlassBar was when the user granted it, and an update is
# installed and relaunched by these helpers; so every piece is signed again with GlassBar's own identity, innermost
# first, never ad hoc unless the whole build is ad hoc. Scripts/check-signing.sh verifies the result.
set -euo pipefail

FRAMEWORK="${TARGET_BUILD_DIR}/${FRAMEWORKS_FOLDER_PATH}/Sparkle.framework"
if [ ! -d "$FRAMEWORK" ]; then
  echo "error: Sparkle.framework is not embedded at $FRAMEWORK" >&2
  exit 1
fi
if [ "${CODE_SIGNING_ALLOWED:-YES}" != "YES" ]; then
  echo "Code signing is off for this build; Sparkle is left as shipped."
  exit 0
fi

# Xcode resolves the identity's name to the certificate it chose; "-" when the whole build is signed ad hoc.
IDENTITY="${EXPANDED_CODE_SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
  IDENTITY="${CODE_SIGN_IDENTITY:?no signing identity}"
fi

sign() {
  codesign --force --sign "$IDENTITY" --timestamp=none "$@"
}

CONTENTS="$FRAMEWORK/Versions/Current"
shopt -s nullglob
for service in "$CONTENTS"/XPCServices/*.xpc; do
  sign --preserve-metadata=entitlements "$service"
done
for helper in "$CONTENTS/Autoupdate" "$CONTENTS/Updater.app"; do
  if [ -e "$helper" ]; then
    sign "$helper"
  fi
done
sign "$FRAMEWORK"
echo "Signed Sparkle.framework and its helpers with $IDENTITY"
