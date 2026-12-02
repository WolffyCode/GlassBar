#!/bin/bash
# Regenerates the Xcode project from project.yml and builds GlassBar.
# Usage: Scripts/dev.sh [build|run]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

IDENTITY="$(sed -n 's/^CODE_SIGN_IDENTITY = //p' "$ROOT/Configuration/Signing.xcconfig")"
if ! security find-identity -v -p codesigning | grep -Fq "\"$IDENTITY\""; then
  echo "Missing code-signing identity: $IDENTITY" >&2
  echo "Run Scripts/create-signing-identity.sh manually once, then rebuild." >&2
  exit 1
fi

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "xcodegen is required: brew install xcodegen" >&2
  exit 1
fi

xcodegen generate >/dev/null

LOG="$(mktemp -t glassbar-build)"
trap 'rm -f "$LOG"' EXIT
if ! xcodebuild -project GlassBar.xcodeproj -scheme GlassBar -configuration Debug \
    -derivedDataPath build/DerivedData build >"$LOG" 2>&1; then
  grep -E "error:|BUILD FAILED" "$LOG" | sort -u | cut -c1-240
  exit 1
fi

APP="build/DerivedData/Build/Products/Debug/GlassBar.app"
echo "built: $ROOT/$APP"

if [ "${1:-build}" = "run" ]; then
  open -n "$ROOT/$APP"
fi
