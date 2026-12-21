#!/bin/sh
# Screenshot one slide at exact canvas scale.
#   scripts/shot.sh [SLIDE] [OUT]        (default 1, /tmp/shine-shot.png)
# Requires the dev loop running (dune exec ./demo/slides.exe).
SLIDE="${1:-1}"
OUT="${2:-/tmp/shine-shot.png}"
STEP="${3:-}"
PORT="${SHINE_PORT:-8765}"
URL="http://localhost:$PORT/?shot=1#$SLIDE"
[ -n "$STEP" ] && URL="http://localhost:$PORT/?shot=1&step=$STEP#$SLIDE"
# window-size is calibrated so the canvas renders at scale exactly 1
# (this compositor reserves ~155x87 of window insets).  Recalibrate by
# dumping the page and reading transform:scale(...) until it prints 1.
chromium --headless=new --disable-gpu --no-sandbox --hide-scrollbars \
  --window-size=2075,1167 --force-device-scale-factor=1 \
  --virtual-time-budget=8000 --screenshot="$OUT" \
  "$URL" 2>/dev/null
echo "wrote $OUT"
