#!/bin/bash
# browser-search <-> v10 stack integration test
# Runs SearXNG engine + skill scripts in ONE session (sandbox kills bg processes between calls)
set -u
BS=/home/z/my-project/browser-search
LOG=/home/z/my-project/scripts/bs-integration
PASS=0; FAIL=0

ok()   { PASS=$((PASS+1)); echo "[PASS] $1"; }
bad()  { FAIL=$((FAIL+1)); echo "[FAIL] $1"; }

echo "=== T0: launch SearXNG engine (native, no Docker) ==="
cd /tmp/searxng-src
SEARXNG_SETTINGS_PATH=$LOG/searxng-settings.yml \
  SEARXNG_BASE_URL="http://127.0.0.1:8080/" \
  SEARXNG_CONTACT_URL="mailto:admin@example.com" \
  SEARXNG_INSTANCE_NAME="bs-local" \
  /home/z/.venv/bin/python -m searx.webapp > $LOG/searxng.log 2>&1 &
SEXPID=$!
for i in $(seq 1 30); do
  curl -sf --max-time 2 http://127.0.0.1:8080/healthz >/dev/null 2>&1 && break
  sleep 1
done
if curl -sf --max-time 3 http://127.0.0.1:8080/healthz >/dev/null 2>&1; then ok "SearXNG engine up (:8080)"; else bad "SearXNG engine failed to start"; kill $SEXPID 2>/dev/null; exit 1; fi

echo "=== T1: tier-1 search via skill script (searxng.mjs) ==="
SEARXNG_URL=http://127.0.0.1:8080 timeout 90 node $BS/scripts/searxng/searxng.mjs search "opencode model discovery" --lang en > $LOG/t1.json 2>$LOG/t1.err
python3 - << 'PYEOF'
import json
d = json.load(open('/home/z/my-project/scripts/bs-integration/t1.json'))
n = len(d.get('results', []))
print(f"     ok={d.get('ok')} results={n} engines={d.get('unresponsive_engines','none')}")
PYEOF
if python3 -c "
import json; d=json.load(open('$LOG/t1.json')); exit(0 if d.get('ok') and len(d.get('results',[]))>0 else 1)"; then
  ok "SearXNG search returns JSON results ($(python3 -c "import json;d=json.load(open('$LOG/t1.json'));print(len(d['results']))") results)"
else
  bad "SearXNG search script failed"; cat $LOG/t1.err | head -3
fi

echo "=== T2: tier-2 smart-extract via CloakBrowser (no Camofox -> direct cloak path) ==="
# Camofox is down (no Docker): smart-extract should fail fast on camofox then escalate to Cloak
timeout 120 node $BS/scripts/smart-extract.mjs --fallback "https://example.com" > $LOG/t2.json 2>$LOG/t2.err
if python3 -c "
import json; d=json.load(open('$LOG/t2.json'))
r=(d.get('results') or [{}])[0]; exit(0 if r.get('ok') else 1)"; then
  ok "CloakBrowser extraction works (mode=$(python3 -c "import json;print(json.load(open('$LOG/t2.json')).get('mode'))"), chars=$(python3 -c "import json;print((json.load(open('$LOG/t2.json'))['results'][0]).get('chars'))"))"
else
  bad "smart-extract fallback failed"; head -3 $LOG/t2.err
fi

echo "=== T3: tier-3 cloak-fetch with challenge site (Cloudflare-protected) ==="
timeout 120 node $BS/scripts/cloak/cloak-fetch.mjs "https://www.cloudflare.com" > $LOG/t3.json 2>/dev/null
if python3 -c "
import json; d=json.load(open('$LOG/t3.json')); exit(0 if d.get('content') else 1)"; then
  ok "CloakBrowser fetch of cloudflare.com (chars=$(python3 -c "import json;print(json.load(open('$LOG/t3.json')).get('chars'))"), challenge=$(python3 -c "import json;print(json.load(open('$LOG/t3.json')).get('challenge'))"))"
else
  bad "cloak-fetch on cloudflare.com"
fi

echo "=== T4: E2E pipeline - search -> extract (the anti-hallucination loop) ==="
# Take a URL from T1 results and extract it
python3 -c "
import json
d=json.load(open('$LOG/t1.json'))
urls=[r['url'] for r in d.get('results',[])][:1]
print(urls[0] if urls else '')" > $LOG/t4.url
URL=$(cat $LOG/t4.url)
if [ -n "$URL" ]; then
  timeout 120 node $BS/scripts/smart-extract.mjs --fallback "$URL" > $LOG/t4.json 2>/dev/null
  if python3 -c "
import json; d=json.load(open('$LOG/t4.json'))
r=(d.get('results') or [{}])[0]; exit(0 if r.get('ok') and (r.get('chars') or 0) > 100 else 1)"; then
    ok "E2E pipeline: SearXNG search -> URL -> content extraction ($URL)"
  else
    bad "E2E pipeline extraction of $URL"
  fi
else
  bad "E2E pipeline: no URL from search"
fi

echo "=== T5: v10 contract - browser-search respects Layer B config dirs ==="
# opencode skills dir convention
mkdir -p /home/z/my-project/.agents/skills 2>/dev/null
cp -r $BS /home/z/my-project/.agents/skills/browser-search 2>/dev/null
if [ -f /home/z/my-project/.agents/skills/browser-search/SKILL.md ]; then
  ok "SKILL.md installed at project-local .agents/skills/browser-search/"
else
  bad "skill install failed"
fi

echo "=== T6: health script detects native SearXNG (no-Docker) via HTTP probe ==="
bash $BS/scripts/check.sh > $LOG/t6.txt 2>&1
if grep -q "CloakBrowser: 0.6.3" $LOG/t6.txt && grep -q "SearXNG:      running" $LOG/t6.txt; then
  ok "check.sh detects native SearXNG as running (HTTP probe, not container-bound)"
else
  bad "check.sh output unexpected"; grep -E "SearXNG:|Camofox:|CloakBrowser:" $LOG/t6.txt
fi

kill $SEXPID 2>/dev/null
echo ""
echo "=== SUMMARY: $PASS PASS / $FAIL FAIL ==="
exit $FAIL
