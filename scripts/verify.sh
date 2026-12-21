#!/bin/sh
# One-shot mechanical verification of a running dev loop.
#   scripts/verify.sh                   (expects the dev loop on :8765)
set -e
PORT="${SHINE_PORT:-8765}"
ROOT="http://localhost:$PORT"

echo "== build =="
dune build

echo "== runtime JS syntax =="
node -e '
  const fs = require("fs");
  const html = fs.readFileSync("_dist/index.html", "utf8");
  const m = html.match(/<script>([\s\S]*?)<\/script>/);
  if (!m) throw new Error("no runtime script found");
  new Function(m[1]);
  console.log("runtime parses");
'

echo "== routes =="
curl -sf "$ROOT/" > /dev/null
curl -sf "$ROOT/vendor/katex.min.css" > /dev/null
curl -sf "$ROOT/changed" > /dev/null
echo "routes ok"

echo "== report =="
curl -sf "$ROOT/report" | python3 -m json.tool > /dev/null
echo "report is valid JSON"

echo "== preview =="
curl -sf "$ROOT/preview" | grep -q "^== slide 1/" && echo "preview renders"

echo "== determinism =="
A=$(curl -sf "$ROOT/" | md5sum | cut -d" " -f1)
B=$(curl -sf "$ROOT/" | md5sum | cut -d" " -f1)
[ "$A" = "$B" ] && echo "index.html is deterministic across reads"
