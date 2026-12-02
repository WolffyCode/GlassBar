#!/bin/bash
# Explicit approval is required. Right-clicks the named apps' status items that expose no Accessibility menu, twice
# each, exactly as GlassBar does (no modifier, no drag; cannot move or remove an item), once located at the item and
# once inside a small orange window of the probe's own below the menu bar; records where the app's menu opened and
# every way it can be read through Accessibility, then closes it (AXCancel, else Escape to that app only).
# Never run as part of build/tests.
#
#   Scripts/probe-context-menu.sh --apps BUNDLE[,BUNDLE] [--out FILE]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/ContextMenu"
mkdir -p "$OUT"
xcrun swiftc -swift-version 5 "$ROOT/Scripts/probes/ContextMenuProbe.swift" -o "$OUT/context-menu-probe"
cd "$ROOT"
exec "$OUT/context-menu-probe" "$@"
