#!/bin/bash
# Read-only: measures a running GlassBar from the outside, for comparing builds. It sends no events, attaches no
# debugger and changes nothing; `sample` (with --sample) only reads the process's stacks.
#
#   Scripts/measure-glassbar.sh [--seconds N] [--pid PID] [--sample]
#
# Reports over the window: CPU time used and the average CPU share, the idle wake-ups per second the system
# counts against the process (top's IDLEW), its memory footprint, and with --sample a 5-second call graph.
# Raw output goes to build/Measurements/.
set -euo pipefail
SECONDS_TO_MEASURE=30
PID=""
WANTS_SAMPLE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --seconds) SECONDS_TO_MEASURE="$2"; shift 2 ;;
    --pid) PID="$2"; shift 2 ;;
    --sample) WANTS_SAMPLE=1; shift ;;
    *) echo "Usage: $0 [--seconds N] [--pid PID] [--sample]" >&2; exit 2 ;;
  esac
done
if [ -z "$PID" ]; then
  PID="$(pgrep -x GlassBar | head -1 || true)"
fi
if [ -z "$PID" ]; then
  echo "GlassBar is not running." >&2
  exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/Measurements"
mkdir -p "$OUT"
STAMP="$(date +%Y%m%d-%H%M%S)"
RAW="$OUT/measure-$STAMP.txt"

# ps reports CPU time as [[dd-]hh:]mm:ss.cc; this turns it into seconds.
cpu_seconds() {
  ps -o time= -p "$PID" | awk '{
    t = $1; days = 0
    if (index(t, "-")) { split(t, d, "-"); days = d[1]; t = d[2] }
    n = split(t, p, ":"); s = 0
    for (i = 1; i <= n; i++) s = s * 60 + p[i]
    printf "%.2f", s + days * 86400 }'
}

COMMAND="$(ps -o command= -p "$PID")"
START_CPU="$(cpu_seconds)"
# top samples once a second; the first sample has no interval behind it and is left out.
top -l $((SECONDS_TO_MEASURE + 1)) -s 1 -pid "$PID" -stats pid,cpu,idlew,mem,threads > "$OUT/top-$STAMP.txt"
END_CPU="$(cpu_seconds)"

STATS="$(awk -v pid="$PID" '$1 == pid { n++; if (n > 1) { cpu += $2; idle += $3; count++; mem = $4 } }
  END { if (count) printf "%.2f %.1f %s", cpu / count, idle / count, mem; else print "0 0 ?" }' "$OUT/top-$STAMP.txt")"
read -r AVERAGE_CPU WAKEUPS TOP_MEMORY <<< "$STATS"
FOOTPRINT="$(footprint -p "$PID" 2>/dev/null | awk '/^Footprint|phys_footprint:/ { print; exit }' || true)"
USED="$(awk -v a="$START_CPU" -v b="$END_CPU" 'BEGIN { printf "%.2f", b - a }')"
SHARE="$(awk -v used="$USED" -v s="$SECONDS_TO_MEASURE" 'BEGIN { printf "%.2f", used / s * 100 }')"

{
  echo "GlassBar measurement $STAMP"
  echo "process: $PID $COMMAND"
  echo "window: ${SECONDS_TO_MEASURE}s"
  echo "cpu time used: ${USED}s (${SHARE}% of one core on average)"
  echo "top average cpu: ${AVERAGE_CPU}%   idle wake-ups: ${WAKEUPS}/s   memory (top): ${TOP_MEMORY}"
  echo "footprint: ${FOOTPRINT:-unavailable}"
} | tee "$RAW"

if [ "$WANTS_SAMPLE" = "1" ]; then
  sample "$PID" 5 -file "$OUT/sample-$STAMP.txt" >/dev/null 2>&1 && echo "call graph: $OUT/sample-$STAMP.txt" | tee -a "$RAW"
fi
echo "raw: $RAW"
