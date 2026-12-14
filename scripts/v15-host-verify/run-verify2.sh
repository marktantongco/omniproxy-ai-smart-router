#!/usr/bin/env bash
# ============================================================================
# run-verify2.sh — H1-H8 installed-host verification, ROUND 2 (clean ambient)
#
# Fixes from round 1:
#   - serve does NOT accept --standalone → plain `serve --port`
#   - ambient interferers moved aside (root opencode.json + auto-discovered
#     v14 plugin with UA 1.19.5); restored on exit via trap
#   - fresh XDG dirs → clean structured log
#   - gateway log now timestamped → per-fetch attribution
#   - stdout/stderr of serve captured separately (plugin console.log → stdout;
#     structured opencode logs → stderr)
# ============================================================================
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJ="$HERE/project"
LOGDIR="$HERE/logs2"
mkdir -p "$LOGDIR"
OC=/home/z/my-project/node_modules/@opencode/cli/bin/opencode.exe

# ---- ambient neutralization (restored on exit) -----------------------------
mv /home/z/my-project/opencode.json /home/z/my-project/opencode.json.bak-hostverify 2>/dev/null
mv /home/z/my-project/.opencode/plugins/reconcile.ts /home/z/my-project/.opencode/plugins/reconcile.ts.bak-hostverify 2>/dev/null
restore() {
  mv /home/z/my-project/opencode.json.bak-hostverify /home/z/my-project/opencode.json 2>/dev/null
  mv /home/z/my-project/.opencode/plugins/reconcile.ts.bak-hostverify /home/z/my-project/.opencode/plugins/reconcile.ts 2>/dev/null
}
trap restore EXIT

# ---- fresh opencode state ---------------------------------------------------
export XDG_CONFIG_HOME="$HERE/xdg2/config"
export XDG_DATA_HOME="$HERE/xdg2/data"
export XDG_CACHE_HOME="$HERE/xdg2/cache"
export XDG_STATE_HOME="$HERE/xdg2/state"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_CACHE_HOME" "$XDG_STATE_HOME"

echo "== [0] host version =="
"$OC" --version

echo "== [1] gateway up, catalog [m1,m2,m3] =="
echo '{"models": ["m1", "m2", "m3"]}' > "$HERE/catalog.json"
node "$HERE/mock-gateway.js" >"$LOGDIR/gateway.log" 2>&1 &
GW_PID=$!
sleep 0.5
cd "$PROJ"

echo "== [2] serve on :9602 (stdout=plugin console, stderr=structured logs) =="
"$OC" serve --port 9602 --print-logs --log-level debug \
  >"$LOGDIR/serve.out" 2>"$LOGDIR/serve.err" &
SERVE_PID=$!

# Pass timeline: setup≈1s; reconcile startup-delay 5s → pass1@≈6s,
# pass2@≈9s, pass3@≈12s. Mutate catalog at t≈6.5s so pass2 sees the ghost.
sleep 6.5
echo "== [3] H3 trigger: remove m3 from catalog (t≈6.5s) =="
echo '{"models": ["m1", "m2"]}' > "$HERE/catalog.json"
sleep 8

echo "== [4] capture server creds + API surface =="
SRV_PASS=$(grep -oE "server password [A-Za-z0-9_-]+" "$LOGDIR/serve.err" | head -1 | awk '{print $3}')
echo "server password captured: ${SRV_PASS:+yes}"
if [ -n "${SRV_PASS:-}" ]; then
  AUTH="opencode:${SRV_PASS}"
  curl -s -u "$AUTH" http://127.0.0.1:9602/openapi.json >"$LOGDIR/openapi.json" 2>/dev/null
  python3 - <<'PYEOF' >"$LOGDIR/openapi-routes.txt" 2>/dev/null || true
import json
d = json.load(open("/home/z/my-project/scripts/v15-host-verify/logs2/openapi.json"))
for p, ops in sorted(d.get("paths", {}).items()):
    print(p, sorted(ops.keys()))
PYEOF
  head -40 "$LOGDIR/openapi-routes.txt"
fi

echo "== [5] stop servers =="
kill "$SERVE_PID" "$GW_PID" 2>/dev/null
sleep 1
restore

echo "== [6] evidence grep =="
echo "--- H1: plugin loading lines (serve.err) ---"
grep -E "loading plugin|failed to load plugin" "$LOGDIR/serve.err" | head -6
echo "--- H2: per-pass summaries vs probe replays (serve.out) ---"
echo "reconcile summaries: $(grep -c 'reconcile\] mock-gw:' "$LOGDIR/serve.out" || true)"
echo "probe replays:       $(grep -c 'probe\] replay #' "$LOGDIR/serve.out" || true)"
echo "--- H3: ghost disable lines ---"
grep "disabled ghost" "$LOGDIR/serve.out" | head -3
echo "--- H7: provider.list shape ---"
grep "H7" "$LOGDIR/serve.out" | head -3
echo "--- H8: gateway-captured UA (all fetches, timestamped) ---"
grep "UA=" "$LOGDIR/gateway.log"
echo "--- H6: custom-key / normalization diagnostics mentioning verify config ---"
grep -E "normalization diagnostic|providerRotation|_layerP" "$LOGDIR/serve.err" | head -8
echo "--- H5: package/aisdk warnings ---"
grep -iE "aisdk|package|openai-compatible" "$LOGDIR/serve.err" | grep -iE "warn|error|invalid" | head -8
echo "DONE — logs in $LOGDIR"
