#!/bin/bash
# Explicit approval is required: this probe presses a status item and posts mouse and Escape events to its app.
# It never moves the pointer. Never run as part of build/tests.
# Usage: Scripts/probe-status-click.sh BUNDLE_ID [--slot N] [--methods axpress,left,right] [--observe SECONDS] [--no-move]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/StatusClickProbe"
mkdir -p "$OUT"
xcrun swiftc -swift-version 5 "$ROOT/Scripts/probes/StatusClickProbe.swift" -o "$OUT/status-click-probe"
exec "$OUT/status-click-probe" "$@"
