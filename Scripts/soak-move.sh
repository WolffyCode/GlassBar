#!/bin/bash
# Explicit approval is required. Unattended: moves the given status items back and forth across GlassBar's
# separator with GlassBar's own CommandDragEvents, hiding the pointer for about a tenth of a second per try
# and putting it back, then moves every item back to the side it started on. It never moves GlassBar's toggle
# or separator and stops if the separator is found right of the toggle. GlassBar must be running with its
# items collapsed; the terminal needs Accessibility permission. Never run as part of build/tests.
#
#   Scripts/soak-move.sh [--items BUNDLE,BUNDLE] [--rounds N] [--max-seconds S] [--out FILE] [--slid-away-bar]
#
# --slid-away-bar also tries moves while a full-screen app has slid the menu bar away, which GlassBar refuses, and
# records per try whether the menu bar came down and whether the item disappeared. It can remove an item from
# the menu bar; quitting and reopening that item's app brings it back.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/MoveSoakTest"
mkdir -p "$OUT"
xcrun swiftc -swift-version 5 -emit-library -emit-module -module-name GlassBarCore \
  "$ROOT"/Packages/GlassBarCore/Sources/GlassBarCore/*.swift \
  -emit-module-path "$OUT/GlassBarCore.swiftmodule" -o "$OUT/libGlassBarCore.dylib"
cp "$ROOT/Scripts/probes/MoveSoakTest.swift" "$OUT/main.swift"
xcrun swiftc -swift-version 5 -I "$OUT" -L "$OUT" -lGlassBarCore -Xlinker -rpath -Xlinker "$OUT" \
  -import-objc-header "$ROOT/GlassBar/Platform/CGSPrivate.h" \
  "$OUT/main.swift" "$ROOT/GlassBar/Platform/CommandDragEvents.swift" "$ROOT/GlassBar/Platform/CursorConcealment.swift" \
  "$ROOT/GlassBar/Platform/UserInputWatch.swift" "$ROOT/GlassBar/App/Log.swift" \
  -o "$OUT/move-soak-test"
cd "$ROOT"
exec "$OUT/move-soak-test" "$@"
