#!/usr/bin/env bash
# run-gates.sh — PE9/L validation gates for ANY oc-proxy layer deployment.
# Contract (identical across Northflank / Render / ClawCloud / Workers / GCP):
#   G1  GET  /api/health            -> 200, status:ok, provider:opencode
#   G2  GET  /v1/models (keyless)   -> 200, >=1 id, every id ends "-free" (RR18)
#   G3  POST /v1/chat/completions no key  -> 401   (only if layer has a key)
#   G4  POST /v1/chat/completions with key -> 200 or 429 FreeUsageLimitError, never 403
#
# Usage:
#   bash run-gates.sh <BASE_URL> [layer]
#     layer: northflank | render | worker | clawcloud | gcp   (default: auto from URL)
#   Key resolution (never printed, never logged):
#     1. $GATEWAY_KEY env override
#     2. scripts/v15-host-verify/logs-live/live-config.json provider apiKey
#        (clawcloud/gcp -> northflank key, per PREFLIGHT.md "same key as NF")
#     3. none -> G3 runs in "open layer" mode (200/429 expected, warns)
set -u
BASE="${1:?usage: run-gates.sh <BASE_URL> [layer]}"
LAYER="${2:-auto}"
case "$LAYER" in
  auto) case "$BASE" in
          *code.run*)        LAYER=northflank ;;
          *onrender.com*)    LAYER=render ;;
          *workers.dev*)     LAYER=worker ;;
          *)                 LAYER=clawcloud ;;
        esac ;;
esac

TMP=$(mktemp); TMPBODY="${TMP}.body"; trap 'rm -f "$TMP" "$TMPBODY"' EXIT
GATEWAY_KEY="${GATEWAY_KEY:-}"
if [[ -z "$GATEWAY_KEY" ]]; then
  PROVIDER="oc-proxy-northflank"; [[ "$LAYER" == "render" ]] && PROVIDER="oc-proxy-render"
  CFG="$(cd "$(dirname "$0")" && pwd)/../v15-host-verify/logs-live/live-config.json"
  GATEWAY_KEY=$(python3 - "$CFG" "$PROVIDER" <<'PY'
import json, sys
try:
    cfg, prov = sys.argv[1], sys.argv[2]
    d = json.load(open(cfg))
    for item in d:
        if isinstance(item, dict) and "info" in item:
            k = item["info"].get("providers", {}).get(prov, {}).get("settings", {}).get("apiKey", "")
            if k: print(k); break
except Exception:
    pass
PY
)
fi
[[ -n "$GATEWAY_KEY" ]] && printf 'Authorization: Bearer %s' "$GATEWAY_KEY" > "$TMP"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  PASS  $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL  $1"; }

echo "== $LAYER @ $BASE =="

# G1 health
H=$(curl -s -o /dev/null -w '%{http_code}' --max-time 30 "$BASE/api/health")
HB=$(curl -s --max-time 30 "$BASE/api/health")
if [[ "$H" == "200" ]] && echo "$HB" | grep -q '"status" *: *"ok"'; then ok "G1 health 200 status:ok"; else bad "G1 health (http=$H body=$(echo "$HB" | head -c 120))"; fi

# G2 models keyless
M=$(curl -s -w '\n%{http_code}' --max-time 30 "$BASE/v1/models")
MC=$(echo "$M" | tail -1); MB=$(echo "$M" | sed '$d')
read -r N NFREE NBAD MODEL <<< "$(echo "$MB" | python3 -c 'import json,sys
try:
    d=json.load(sys.stdin)
    ids=[m.get("id","") for m in d.get("data",[])]
    pref=[i for i in ("oc/muse-spark-1.3-contributor-free","oc/muse-ember-1.1-free") if i in ids]
    ocids=[i for i in ids if i.startswith("oc/")]
    model=pref[0] if pref else (ocids[0] if ocids else (ids[0] if ids else ""))
    print(len(ids), sum(1 for i in ids if i.endswith("-free")), len(ids)-sum(1 for i in ids if i.endswith("-free")), model)
except Exception: print("0 0 0 ")')"
if [[ "$MC" == "200" && "$N" -ge 1 && "$NBAD" -eq 0 ]]; then ok "G2 models 200 keyless, $N ids, all *-free"; else bad "G2 models (http=$MC ids=$N non-free=$NBAD)"; fi
[[ -z "$MODEL" ]] && MODEL="oc/muse-ember-1.1-free"

# G3 no-key -> 401
NC=$(curl -s -o /dev/null -w '%{http_code}' --max-time 60 -X POST "$BASE/v1/chat/completions" \
  -H 'Content-Type: application/json' \
  -d "{\"model\":\"$MODEL\",\"messages\":[{\"role\":\"user\",\"content\":\"hi\"}]}")
if [[ -n "$GATEWAY_KEY" ]]; then
  if [[ "$NC" == "401" ]]; then ok "G3 no-key 401"; else bad "G3 no-key expected 401 got $NC"; fi
else
  if [[ "$NC" == "200" || "$NC" == "429" ]]; then ok "G3 no-key $NC (layer running OPEN — set GATEWAY_API_KEY before sharing URL)"; else bad "G3 no-key expected 200/429 (open layer) got $NC"; fi
fi

# G4 with key -> 200/429, never 403
if [[ -n "$GATEWAY_KEY" ]]; then
  WC=$(curl -s -o "$TMPBODY" -w '%{http_code}' --max-time 90 -X POST "$BASE/v1/chat/completions" \
    -H "Content-Type: application/json" -H @"$TMP" \
    -d "{\"model\":\"$MODEL\",\"messages\":[{\"role\":\"user\",\"content\":\"reply OK\"}]}")
  if [[ "$WC" == "200" || "$WC" == "429" ]]; then ok "G4 keyed $WC (200 or FreeUsageLimit 429)"; else bad "G4 keyed got $WC body=$(head -c 120 "$TMPBODY" 2>/dev/null)"; fi
else
  echo "  SKIP  G4 keyed (no key resolvable for layer=$LAYER — pass GATEWAY_KEY env)"
fi

echo "== RESULT: $PASS passed, $FAIL failed =="
exit $(( FAIL > 0 ? 1 : 0 ))
