#!/usr/bin/env bash
# ============================================================================
# run-verify4.sh — closing round: H1 via GET /api/plugin (the official
# "active plugin list"), H3 via GET /api/model (runtime's own view),
# Phase B control with a full 15 s window (reconcile delayed pass would fire).
# ============================================================================
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJ="$HERE/project"
LOGDIR="$HERE/logs4"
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

export XDG_CONFIG_HOME="$HERE/xdg4/config"
export XDG_DATA_HOME="$HERE/xdg4/data"
export XDG_CACHE_HOME="$HERE/xdg4/cache"
export XDG_STATE_HOME="$HERE/xdg4/state"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_CACHE_HOME" "$XDG_STATE_HOME"
cp "$PROJ/opencode.json" "$PROJ/opencode.json.main"

echo "== [A] serve + plugins, mutate at t≈6.5s, API at t≈12s =="
echo '{"models": ["m1", "m2", "m3"]}' > "$HERE/catalog.json"
node "$HERE/mock-gateway.js" >"$LOGDIR/gateway.log" 2>&1 &
GW_PID=$!
sleep 0.5
cd "$PROJ"
"$OC" serve --port 9605 --print-logs --log-level debug \
  >"$LOGDIR/serve.out" 2>"$LOGDIR/serve.err" &
SERVE_PID=$!
sleep 6.5
echo '{"models": ["m1", "m2"]}' > "$HERE/catalog.json"
sleep 5.5   # steady state now: passes at 5s/8s/11s; mutation already applied

SRV_PASS=$(grep -oE "server password [^ ]+" "$LOGDIR/serve.out" | head -1 | awk '{print $3}')
echo "password captured: ${SRV_PASS:+yes}"
if [ -n "${SRV_PASS:-}" ]; then
  echo "-- GET /api/plugin (H1) --"
  curl -s -u "opencode:${SRV_PASS}" http://127.0.0.1:9605/api/plugin >"$LOGDIR/api-plugin.json"
  python3 -m json.tool "$LOGDIR/api-plugin.json" 2>/dev/null | head -40 || head -c 800 "$LOGDIR/api-plugin.json"
  echo ""
  echo "-- GET /api/model (H3 runtime view) — mock-gw entries --"
  curl -s -u "opencode:${SRV_PASS}" http://127.0.0.1:9605/api/model >"$LOGDIR/api-model.json"
  python3 - <<'PYEOF' 2>/dev/null || head -c 600 "$LOGDIR/api-model.json"
import json
d = json.load(open("/home/z/my-project/scripts/v15-host-verify/logs4/api-model.json"))
def walk(o, path=""):
    if isinstance(o, dict):
        # print any node that mentions mock-gw
        j = json.dumps(o)
        if "mock-gw" in j and len(j) < 3000:
            print(path, "->", j[:1500])
            return True
        for k, v in o.items():
            if walk(v, f"{path}.{k}"):
                return True
    return False
walk(d)
PYEOF
  echo ""
  echo "-- GET /api/config — custom keys present? (H6) --"
  curl -s -u "opencode:${SRV_PASS}" http://127.0.0.1:9605/api/config >"$LOGDIR/api-config.json"
  python3 - <<'PYEOF' 2>/dev/null || true
import json
d = json.load(open("/home/z/my-project/scripts/v15-host-verify/logs4/api-config.json"))
print("providerRotation present:", "providerRotation" in d)
print("_layerP present:", "_layerP" in d)
print("plugins:", json.dumps(d.get("plugins"))[:200])
PYEOF
fi
kill "$SERVE_PID" "$GW_PID" 2>/dev/null
sleep 1

echo ""
echo "== [B] control: NO-plugins config, full 15 s window =="
python3 - <<'PYEOF'
import json
src = "/home/z/my-project/scripts/v15-host-verify/project/opencode.json.main"
dst = "/home/z/my-project/scripts/v15-host-verify/project/opencode.json"
d = json.load(open(src))
d.pop("plugins", None)
json.dump(d, open(dst, "w"), indent=2)
PYEOF
node "$HERE/mock-gateway.js" >>"$LOGDIR/gateway.log" 2>&1 &
GW2_PID=$!
sleep 0.5
"$OC" serve --port 9606 --print-logs --log-level debug \
  >"$LOGDIR/serveB.out" 2>"$LOGDIR/serveB.err" &
SERVE2_PID=$!
sleep 15   # full window: reconcile delayed pass (5s) + 2-3 interval passes
kill "$SERVE2_PID" "$GW2_PID" 2>/dev/null
sleep 1

echo ""
echo "== evidence =="
echo "--- gateway UA lines (A then B) ---"
grep "UA=" "$LOGDIR/gateway.log"
echo "--- probe observations (A + B) ---"
grep -v "H7-provider-list-json" "$HERE/probe-observations.jsonl" 2>/dev/null | head -30
echo "--- xdg4 normalization diagnostics (H6, one-shot + serve) ---"
grep -E "normalization diagnostic" "$HERE/xdg4/data/opencode/log/opencode.log" 2>/dev/null | head -5 || echo "(none)"
echo "DONE"
