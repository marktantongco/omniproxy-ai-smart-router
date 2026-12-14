#!/usr/bin/env bash
# ============================================================================
# run-verify3.sh — H1-H8 installed-host verification, ROUND 3 (final)
#
# Round-2 lessons applied:
#   - server password lives in serve.out (stdout), not stderr
#   - plugin console.log invisible in serve mode → probe writes JSONL file
#   - attribution control: no-plugins config must produce ZERO gateway fetches
#   - H6/H5 diagnostics surface via one-shot instances' structured log
#
# Phases:
#   A  serve + reconcile + probe; catalog mutated at t≈6.5s (remove m3);
#      API queried (openapi routes + models) before shutdown
#   B  attribution control: no-plugins config, serve 6s → expect 0 fetches
#   C  one-shot `models --standalone` with plugins config → fresh structured
#      log grepped for normalization diagnostics (H6) / package warnings (H5)
# ============================================================================
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJ="$HERE/project"
LOGDIR="$HERE/logs3"
mkdir -p "$LOGDIR"
rm -f "$HERE/probe-observations.jsonl"
OC=/home/z/my-project/node_modules/@opencode/cli/bin/opencode.exe

mv /home/z/my-project/opencode.json /home/z/my-project/opencode.json.bak-hostverify 2>/dev/null
mv /home/z/my-project/.opencode/plugins/reconcile.ts /home/z/my-project/.opencode/plugins/reconcile.ts.bak-hostverify 2>/dev/null
restore() {
  mv /home/z/my-project/opencode.json.bak-hostverify /home/z/my-project/opencode.json 2>/dev/null
  mv /home/z/my-project/.opencode/plugins/reconcile.ts.bak-hostverify /home/z/my-project/.opencode/plugins/reconcile.ts 2>/dev/null
  cp "$PROJ/opencode.json.main" "$PROJ/opencode.json" 2>/dev/null
}
trap restore EXIT

export XDG_CONFIG_HOME="$HERE/xdg3/config"
export XDG_DATA_HOME="$HERE/xdg3/data"
export XDG_CACHE_HOME="$HERE/xdg3/cache"
export XDG_STATE_HOME="$HERE/xdg3/state"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_CACHE_HOME" "$XDG_STATE_HOME"

# Keep the canonical config safe; phases B swaps it.
cp "$PROJ/opencode.json" "$PROJ/opencode.json.main"

echo "== [Phase A] serve + plugins; catalog mutation at t≈6.5s =="
echo '{"models": ["m1", "m2", "m3"]}' > "$HERE/catalog.json"
node "$HERE/mock-gateway.js" >"$LOGDIR/gateway.log" 2>&1 &
GW_PID=$!
sleep 0.5
cd "$PROJ"
"$OC" serve --port 9603 --print-logs --log-level debug \
  >"$LOGDIR/serve.out" 2>"$LOGDIR/serve.err" &
SERVE_PID=$!
sleep 6.5
echo '{"models": ["m1", "m2"]}' > "$HERE/catalog.json"   # H3 trigger
sleep 8

echo "-- API surface --"
SRV_PASS=$(grep -oE "server password [^ ]+" "$LOGDIR/serve.out" | head -1 | awk '{print $3}')
echo "password captured: ${SRV_PASS:+yes}"
if [ -n "${SRV_PASS:-}" ]; then
  curl -s -u "opencode:${SRV_PASS}" http://127.0.0.1:9603/openapi.json >"$LOGDIR/openapi.json"
  python3 - <<'PYEOF' >"$LOGDIR/openapi-routes.txt" 2>/dev/null || true
import json
d = json.load(open("/home/z/my-project/scripts/v15-host-verify/logs3/openapi.json"))
for p, ops in sorted(d.get("paths", {}).items()):
    for m in sorted(ops.keys()):
        print(m.upper(), p)
PYEOF
  grep -iE "model|plugin|provider|config" "$LOGDIR/openapi-routes.txt" | head -20
fi
kill "$SERVE_PID" "$GW_PID" 2>/dev/null
sleep 1

echo ""
echo "== [Phase B] attribution control: NO plugins config =="
python3 - <<'PYEOF'
import json
src = "/home/z/my-project/scripts/v15-host-verify/project/opencode.json.main"
dst = "/home/z/my-project/scripts/v15-host-verify/project/opencode.json"
d = json.load(open(src))
d.pop("plugins", None)
json.dump(d, open(dst, "w"), indent=2)
print("no-plugins config written")
PYEOF
echo '{"models": ["m1", "m2", "m3"]}' > "$HERE/catalog.json"
node "$HERE/mock-gateway.js" >>"$LOGDIR/gateway.log" 2>&1 &
GW2_PID=$!
sleep 0.5
"$OC" serve --port 9604 --print-logs --log-level debug \
  >"$LOGDIR/serveB.out" 2>"$LOGDIR/serveB.err" &
SERVE2_PID=$!
sleep 8
kill "$SERVE2_PID" "$GW2_PID" 2>/dev/null
sleep 1

echo ""
echo "== [Phase C] one-shot models (H5/H6 diagnostics in fresh log) =="
cp "$PROJ/opencode.json.main" "$PROJ/opencode.json"   # plugins config back
echo '{"models": ["m1", "m2", "m3"]}' > "$HERE/catalog.json"
"$OC" models --standalone >"$LOGDIR/models3.txt" 2>&1
sleep 1

echo ""
echo "== evidence =="
echo "--- probe-observations.jsonl ---"
cat "$HERE/probe-observations.jsonl" 2>/dev/null
echo ""
echo "--- gateway fetch lines (A: with plugins / B: control) ---"
grep "UA=" "$LOGDIR/gateway.log"
echo "--- H1: plugin loading in Phase A stderr ---"
grep -cE "loading plugin" "$LOGDIR/serve.err" || true
echo "--- models3.txt (first 8) ---"
head -8 "$LOGDIR/models3.txt"
echo "--- normalization diagnostics mentioning verify config (H6) ---"
grep -E "normalization diagnostic" "$HERE/xdg3/data/opencode/log/opencode.log" | head -8 || echo "(none)"
echo "--- aisdk/package warnings (H5) ---"
grep -iE "aisdk|package.*(invalid|warn|skip)|openai-compatible.*(invalid|warn)" "$HERE/xdg3/data/opencode/log/opencode.log" | head -5 || echo "(none)"
echo "DONE"
