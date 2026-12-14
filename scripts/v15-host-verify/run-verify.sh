#!/usr/bin/env bash
# ============================================================================
# run-verify.sh — installed-host verification of H1-H8
# (opencode-unlimited-models-final/docs/opencode-v2-migration-analysis.md §6)
#
# Host: @opencode/cli@2.3.2 (exact policy pin per the community playbook)
# Harness: mock OpenAI-compatible gateway (127.0.0.1:9515) + probe plugin.
#
# Timeline (intervalMs=3000, plugin startup delay 5s):
#   t=0    gateway up, catalog=[m1,m2,m3]; serve starts
#   t≈5s   first reconcile pass + transform replay #1
#   t≈9s   catalog mutated: m3 REMOVED upstream
#   t≈12s  next pass → m3 must be DISABLED (ghost), not deleted (H3)
#   t≈16s  plugin list / models / api evidence captured; servers stopped
# ============================================================================
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJ="$HERE/project"
LOGDIR="$HERE/logs"
mkdir -p "$LOGDIR"

# Keep opencode state inside the project sandbox.
export XDG_CONFIG_HOME="/home/z/my-project/.opencode-host/xdg/config"
export XDG_DATA_HOME="/home/z/my-project/.opencode-host/xdg/data"
export XDG_CACHE_HOME="/home/z/my-project/.opencode-host/xdg/cache"
export XDG_STATE_HOME="/home/z/my-project/.opencode-host/xdg/state"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_CACHE_HOME" "$XDG_STATE_HOME"

OC=/home/z/my-project/node_modules/@opencode/cli/bin/opencode.exe

echo "== [0] host version =="
"$OC" --version

echo "== [1] start mock gateway =="
echo '{"models": ["m1", "m2", "m3"]}' > "$HERE/catalog.json"
node "$HERE/mock-gateway.js" >"$LOGDIR/gateway.log" 2>&1 &
GW_PID=$!
sleep 0.5

cd "$PROJ"

echo "== [2] start opencode serve (standalone, debug logs) =="
"$OC" serve --standalone --port 9600 --print-logs --log-level debug \
  >"$LOGDIR/serve.log" 2>&1 &
SERVE_PID=$!
echo "serve pid=$SERVE_PID; waiting 9s for setup + 5s-delayed first pass..."
sleep 9

echo "== [3] H1 evidence: plugin list (one-shot) =="
"$OC" plugin list >"$LOGDIR/plugin-list.txt" 2>&1
cat "$LOGDIR/plugin-list.txt"

echo "== [4] H3 trigger: remove m3 from upstream catalog =="
echo '{"models": ["m1", "m2"]}' > "$HERE/catalog.json"
echo "catalog now m1,m2 — waiting 8s for the next 3s-interval pass..."
sleep 8

echo "== [5] one-shot config-load checks (H5/H6 warnings surface here) =="
"$OC" models --standalone >"$LOGDIR/models.txt" 2>&1
head -40 "$LOGDIR/models.txt"

echo "== [6] stop servers =="
kill "$SERVE_PID" "$GW_PID" 2>/dev/null
sleep 1

echo "== [7] evidence grep =="
echo "--- H3: ghost disable log line ---"
grep "disabled ghost" "$LOGDIR/serve.log" | head -3 || true
echo "--- H2: reconcile summary lines vs probe replays ---"
echo "reconcile summaries: $(grep -c 'reconcile\] mock-gw:' "$LOGDIR/serve.log" || true)"
echo "probe replays:       $(grep -c 'probe\] replay #' "$LOGDIR/serve.log" || true)"
echo "--- H7: provider.list shape ---"
grep "H7" "$LOGDIR/serve.log" | head -4 || true
echo "--- H8: gateway-captured User-Agent ---"
grep "UA=" "$LOGDIR/gateway.log" | head -3 || true
echo "--- warnings/errors ---"
grep -iE "warn|error" "$LOGDIR/serve.log" | head -20 || true
echo "--- plugin skip warnings (should be NONE for reconcile) ---"
grep -i "skipped with a warning" "$LOGDIR/serve.log" | head -5 || true
echo "DONE — logs in $LOGDIR"
