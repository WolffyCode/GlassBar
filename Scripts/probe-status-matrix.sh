#!/bin/bash
# Explicit approval is required. For every third-party status item this clicks it for real while it is visible
# (pointer warped there and back), presses it through Accessibility, and posts left and right clicks to its app
# and to Control Center while it is hidden; it then presses Escape or a window's close button to close what
# opened. It never changes the separator or any setting. Never run as part of build/tests.
#
#   Scripts/probe-status-matrix.sh [--apps BUNDLE,BUNDLE] [--no-pointer] [--with-session-clicks] [--observe SECONDS] [--out FILE]
#
# Hidden items are also clicked with "hidden-named-window": no Command, no drag, press and release naming the item's
# window in raw field 0x33, sent to Control Center and the item's app only, so the pointer does not move.
# --with-session-clicks adds the same click through the session stream, which moves the pointer to the screen's
# edge and may click what sits there. Windows an app already had are never closed; one a step brought on screen
# is hidden again with its app.
#   Scripts/probe-status-matrix.sh --summarize FILE [FILE...]
#
# Usual sequence: GlassBar master switch off, run (baseline: every item visible); switch on with items
# collapsed, run again (hidden deliveries); then --summarize both files.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/StatusMatrix"
mkdir -p "$OUT"
xcrun swiftc -swift-version 5 "$ROOT/Scripts/probes/StatusMatrixProbe.swift" -o "$OUT/status-matrix-probe"
cd "$ROOT"
exec "$OUT/status-matrix-probe" "$@"
