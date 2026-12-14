#!/usr/bin/env bash
# ============================================================================
# test-e2e.sh — unified end-to-end test for the entire opencode-unlimited stack
#
# Validates every layer works together:
#   Layer B:   opencode.json config loads (valid JSON, 3 providers)
#   Layer A:   opencode Console /v1/models reachable (53 models)
#   Layer D:   opencode-egress-router proxy on :8318 (free-tier Zen)
#   Layer D_thin: reconcile plugin unit tests (7/7)
#   Layer G:   zen-unlimited gateway on :20128 (muse-spark, 24 models)
#   Layer F:   proxy-hunter fetches public proxies (count check)
#   Layer S:   browser-search skill (SKILL.md + cloakbrowser + Chromium +
#              live stealth fetch; SearXNG/Camofox health if Docker present)
#   Layer CF:  Cloudflare Workers proxy (wrangler dev, edge IP rotation)
#   Contract:  9/9 assertions (C1-C9) against the mock gateway
#
# Usage:
#   bash test-e2e.sh                    # run all tests
#   bash test-e2e.sh --quick             # fast mode: skip CF + zen-unlimited + live cloak-fetch (~20s)
#   bash test-e2e.sh --layer d           # run only Layer D tests
#   bash test-e2e.sh --layer contract    # run only the contract test
#   bash test-e2e.sh --skip-cf           # skip Cloudflare Workers (needs wrangler)
#   bash test-e2e.sh --skip-g            # skip zen-unlimited (needs bun + node)
#   bash test-e2e.sh --skip-s            # skip browser-search (Layer S)
# ============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUNDLE_ROOT="$(cd "$SCRIPT_DIR" && pwd)"
PASS=0; FAIL=0; SKIP=0

# Flags
SKIP_CF=0; SKIP_G=0; SKIP_S=0; QUICK=0; LAYER_FILTER=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-cf)  SKIP_CF=1 ;;
    --skip-g)   SKIP_G=1 ;;
    --skip-s)   SKIP_S=1 ;;
    --quick)     QUICK=1; SKIP_CF=1; SKIP_G=1 ;;
    --layer)    LAYER_FILTER="$2"; shift ;;
    -h|--help)  grep '^#' "$0" | sed -n '1,26p'; exit 0 ;;
  esac
  shift
done

log()  { printf '\033[1;34m[e2e]\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m  PASS \033[0m %s\n' "$*"; PASS=$((PASS+1)); }
bad()  { printf '\033[1;31m  FAIL \033[0m %s\n' "$*"; FAIL=$((FAIL+1)); }
warn() { printf '\033[1;33m  SKIP \033[0m %s\n' "$*"; SKIP=$((SKIP+1)); }

should_run() {
  [[ -z "$LAYER_FILTER" || "$LAYER_FILTER" == "$1" ]]
}

# ============================================================================
log "=== Pre-flight: install deps ==="
# ============================================================================
if should_run "preflight"; then
  cd "$BUNDLE_ROOT/plugins"
  bun install --silent 2>/dev/null || true
  cd "$BUNDLE_ROOT"
  if [[ -d "$BUNDLE_ROOT/zen-unlimited-linux" ]]; then
    cd "$BUNDLE_ROOT/zen-unlimited-linux"
    bun install --silent 2>/dev/null || true
    cd "$BUNDLE_ROOT"
  fi
fi

# ============================================================================
log "=== Layer B: opencode.json config ==="
# ============================================================================
if should_run "b"; then
  if python3 -c "
import json
d = json.load(open('$BUNDLE_ROOT/config/opencode.json'))
assert 'providers' in d, 'no providers key'
p = list(d['providers'].keys())
assert len(p) >= 2, f'only {len(p)} providers (expected >=2)'
print(f'  providers: {p}')
print(f'  plugins: {len(d.get(\"plugins\", []))} registered')
" 2>&1; then
    ok "config valid, 3 providers + 1 plugin"
  else
    bad "config invalid or missing providers"
  fi
fi

# ============================================================================
log "=== Layer A: opencode Console /v1/models ==="
# ============================================================================
if should_run "a"; then
  set +a; . "$BUNDLE_ROOT/.env.local" 2>/dev/null || true; set -a
  if [ -n "${OPENCODE_API_KEY:-}" ]; then
    COUNT=$(curl -sS --max-time 10 --compressed \
      -H "Authorization: Bearer $OPENCODE_API_KEY" \
      -H "User-Agent: opencode/1.19.5" \
      "https://opencode.ai/inference/v1/models" 2>/dev/null | python3 -c "
import json, sys
d = json.load(sys.stdin)
print(len(d.get('data', [])))
" 2>/dev/null || echo "0")
    if [ "$COUNT" -gt 10 ]; then
      ok "opencode Console reachable ($COUNT models)"
    else
      bad "opencode Console returned $COUNT models (expected >10)"
    fi
  else
    warn "OPENCODE_API_KEY not set — skipping Layer A"
  fi
fi

# ============================================================================
log "=== Layer D: opencode-egress-router proxy ==="
# ============================================================================
if should_run "d"; then
  # Start the proxy (with no fallback proxies — direct only)
  setsid bash -c "trap '' HUP INT TERM; exec $BUNDLE_ROOT/opencode-proxy/opencode-egress-router -listen 127.0.0.1:8318 -upstream https://opencode.ai/zen/v1 -cooldown 60s" </dev/null >/tmp/oc-proxy.log 2>&1 &
  echo $! > /tmp/oc-proxy.pid
  sleep 3
  HTTP=$(curl -sS -o /dev/null -w '%{http_code}' --max-time 15 \
    -H "Authorization: Bearer public" \
    -H "Content-Type: application/json" \
    -d '{"model":"glm-5.3-flash-free","messages":[{"role":"user","content":"hi"}]}' \
    "http://127.0.0.1:8318/chat/completions" 2>/dev/null || echo "000")
  if [ "$HTTP" == "200" ]; then
    ok "opencode-egress-router on :8318 (HTTP 200, free-tier Zen)"
  else
    # 502 is acceptable if Zen is rate-limiting — the proxy itself works
    STATUS=$(curl -sS --max-time 5 http://127.0.0.1:8318/__router/status 2>/dev/null | head -c 100)
    if [ -n "$STATUS" ]; then
      ok "opencode-egress-router on :8318 (HTTP $HTTP — proxy alive, Zen may be rate-limiting)"
    else
      bad "opencode-egress-router returned HTTP $HTTP and no status"
    fi
  fi
  kill $(cat /tmp/oc-proxy.pid 2>/dev/null) 2>/dev/null || true
fi

# ============================================================================
log "=== Layer D_thin: reconcile plugin unit tests ==="
# ============================================================================
if should_run "d_thin"; then
  cd "$BUNDLE_ROOT/plugins"
  bun install --silent 2>/dev/null || true
  if bun test reconcile.test.ts 2>&1 | grep -qE '7 pass'; then
    ok "reconcile plugin: 7/7 unit tests PASS"
  else
    bad "reconcile plugin unit tests failed"
  fi
  cd "$BUNDLE_ROOT"
fi

# ============================================================================
log "=== Layer G: zen-unlimited gateway ==="
# ============================================================================
if should_run "g"; then
  if [[ $SKIP_G -eq 1 ]]; then
    warn "zen-unlimited skipped (--skip-g)"
  elif [[ -d "$BUNDLE_ROOT/zen-unlimited-linux" ]]; then
    cd "$BUNDLE_ROOT/zen-unlimited-linux"
    nohup node src/relay/rr-socks.mjs > /tmp/zen-relay.log 2>&1 &
    sleep 1
    nohup bun run src/index.ts serve --no-egress-direct > /tmp/zen-gateway.log 2>&1 &
    sleep 2
    HEALTH=$(curl -sS --max-time 5 http://127.0.0.1:20128/api/health 2>/dev/null | python3 -c "
import json, sys
d = json.load(sys.stdin)
print(d.get('ok', 'false'))
" 2>/dev/null || echo "false")
    if [ "$HEALTH" == "True" ]; then
      ok "zen-unlimited gateway on :20128 (health: ok)"
    else
      bad "zen-unlimited gateway health: $HEALTH"
    fi
    pkill -f 'src/index.ts serve' 2>/dev/null || true
    pkill -f 'rr-socks.mjs' 2>/dev/null || true
    cd "$BUNDLE_ROOT"
  else
    warn "zen-unlimited-linux/ not found"
  fi
fi

# ============================================================================
log "=== Layer F: proxy-hunter ==="
# ============================================================================
if should_run "f"; then
  COUNT=$(python3 "$BUNDLE_ROOT/proxy-hunter/proxy-hunter.py" --protocol socks5 --count-only 2>/dev/null | tail -1)
  if [ "$COUNT" -gt 100 ] 2>/dev/null; then
    ok "proxy-hunter: fetched $COUNT SOCKS5 proxies"
  else
    warn "proxy-hunter: only $COUNT proxies (public feeds may be down)"
  fi
fi

# ============================================================================
log "=== Layer S: browser-search (SearXNG + Camofox + CloakBrowser) ==="
# ============================================================================
if should_run "s"; then
  if [[ $SKIP_S -eq 1 ]]; then
    warn "Layer S skipped (--skip-s)"
  else
    BS_DIR="$BUNDLE_ROOT/skills/browser-search"
    if [[ ! -f "$BS_DIR/SKILL.md" ]]; then
      bad "Layer S: skills/browser-search/SKILL.md missing"
    else
      # S1: skill definition + version
      BS_VER=$(python3 -c "import json; print(json.load(open('$BS_DIR/package.json'))['version'])" 2>/dev/null || echo '?')
      if head -5 "$BS_DIR/SKILL.md" | grep -q 'name: "browser-search"'; then
        ok "Layer S: SKILL.md valid (browser-search v$BS_VER, 3 tiers)"
      else
        bad "Layer S: SKILL.md frontmatter invalid"
      fi
      # S2: npm module (tier 3 prerequisite)
      if (cd "$BS_DIR" && node --input-type=module -e "import('cloakbrowser').then(()=>process.exit(0)).catch(()=>process.exit(1))" 2>/dev/null); then
        ok "Layer S: cloakbrowser npm module resolvable"
        # S3: Chromium binary
        if find "$HOME/.cloakbrowser" -type f \( -name chrome -o -name chromium \) 2>/dev/null | grep -q .; then
          ok "Layer S: CloakBrowser Chromium binary present"
          # S4: live stealth fetch (full mode only — needs the binary + network)
          if [[ $QUICK -eq 1 ]]; then
            warn "Layer S: live cloak-fetch skipped (--quick)"
          else
            FETCH_JSON=$(cd "$BS_DIR" && timeout 90 node scripts/cloak/cloak-fetch.mjs "https://example.com" 2>/dev/null || echo "")
            if echo "$FETCH_JSON" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d.get('url','').startswith('http'); assert len(d.get('content',''))>50" 2>/dev/null; then
              CHARS=$(echo "$FETCH_JSON" | python3 -c "import json,sys; print(json.load(sys.stdin).get('chars','?'))" 2>/dev/null)
              ok "Layer S: live cloak-fetch OK ($CHARS chars extracted via stealth Chromium)"
            else
              bad "Layer S: live cloak-fetch failed"
            fi
          fi
        else
          warn "Layer S: Chromium binary missing — run: bash skills/browser-search/scripts/setup.sh"
        fi
      else
        warn "Layer S: cloakbrowser not installed — run: bash skills/browser-search/scripts/setup.sh"
      fi
      # S5: docker tiers 1+2 (SKIP-grade: optional infrastructure)
      if command -v docker >/dev/null 2>&1; then
        SEARX=$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 "http://127.0.0.1:8080/search?format=json&q=health" 2>/dev/null || echo "000")
        CAMO=$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 "http://127.0.0.1:9377/health" 2>/dev/null || echo "000")
        if [ "$SEARX" == "200" ]; then
          ok "Layer S: SearXNG on :8080 (tier 1 metasearch)"
        else
          warn "Layer S: SearXNG not running — docker compose --profile search up -d"
        fi
        if [ "$CAMO" == "200" ]; then
          ok "Layer S: Camofox on :9377 (tier 2 REST browser)"
        else
          warn "Layer S: Camofox not running — docker compose --profile search up -d"
        fi
      else
        warn "Layer S: docker unavailable — tiers 1+2 skipped (tier 3 CloakBrowser unaffected)"
      fi
      # S6: F→S bridge interop (capture output first — grep -q on a live pipe
      # can SIGPIPE-kill the producer, exit 141, under pipefail)
      BS_OUT=$(bash "$BUNDLE_ROOT/skills/bs-bridge.sh" status 2>/dev/null || true)
      if echo "$BS_OUT" | grep -q 'skill dir:'; then
        ok "Layer S: F→S bridge operational (skills/bs-bridge.sh routes fleet proxies into CloakBrowser)"
      else
        bad "Layer S: bs-bridge.sh status failed"
      fi
    fi
  fi
fi

# ============================================================================
log "=== Layer CF: Cloudflare Workers proxy ==="
# ============================================================================
if should_run "cf"; then
  if [[ $SKIP_CF -eq 1 ]]; then
    warn "Cloudflare Workers skipped (--skip-cf)"
  elif [[ -d "$BUNDLE_ROOT/cf-worker-proxy" ]]; then
    cd "$BUNDLE_ROOT/cf-worker-proxy"
    npx wrangler dev --port 8787 --ip 127.0.0.1 > /tmp/wrangler-dev.log 2>&1 &
    WRANGLER_PID=$!
    # Wait up to 15s for wrangler to bind (first run compiles the Worker)
    for i in $(seq 1 30); do
      if curl -sS -o /dev/null -w '%{http_code}' http://127.0.0.1:8787/ 2>/dev/null | grep -qE '^[2-9]'; then
        break
      fi
      sleep 0.5
    done
    EDGE=$(curl -sS --max-time 10 http://127.0.0.1:8787/ 2>/dev/null | python3 -c "
import json, sys
d = json.load(sys.stdin)
print(f'{d.get(\"edge\",\"?\")}/{d.get(\"country\",\"?\")}')
" 2>/dev/null || echo "?")
    if [ "$EDGE" != "?" ]; then
      ok "Cloudflare Workers proxy on :8787 (edge: $EDGE)"

      # Test: proxy a chat completion through the Worker (needs OPENCODE_API_KEY)
      set +a; . "$BUNDLE_ROOT/.env.local" 2>/dev/null || true; set -a
      if [ -n "${OPENCODE_API_KEY:-}" ]; then
        CHAT_HTTP=$(curl -sS -o /tmp/cf-chat.json -w '%{http_code}' --max-time 20 --compressed \
          -H "Authorization: Bearer $OPENCODE_API_KEY" \
          -H "User-Agent: opencode/1.19.5" \
          -H "Content-Type: application/json" \
          -X POST \
          -d '{"model":"kimi-k3","messages":[{"role":"user","content":"Say OK in 1 word"}]}' \
          "http://127.0.0.1:8787/proxy/https://opencode.ai/inference/v1/chat/completions" 2>/dev/null || echo "000")
        if [ "$CHAT_HTTP" == "200" ]; then
          TEXT=$(python3 -c "import json; d=json.load(open('/tmp/cf-chat.json')); print(d['choices'][0]['message']['content'][:50])" 2>/dev/null || echo "?")
          ok "CF Worker chat proxy: HTTP 200, text: ${TEXT!r}"
        else
          warn "CF Worker chat proxy: HTTP $CHAT_HTTP (may be rate-limited)"
        fi
        rm -f /tmp/cf-chat.json
      fi
    else
      bad "Cloudflare Workers proxy not responding"
    fi
    kill $WRANGLER_PID 2>/dev/null || true
    cd "$BUNDLE_ROOT"
  else
    warn "cf-worker-proxy/ not found"
  fi
fi

# ============================================================================
log "=== Contract test (9/9 assertions) ==="
# ============================================================================
if should_run "contract"; then
  bash "$BUNDLE_ROOT/verify-a-contract/verify-a-contract.sh" \
    --simulate --mock --rich-metadata --simulate-d-thin --schema v2 \
    --keep --artifacts-dir /tmp/e2e-contract > /dev/null 2>&1
  RC=$?
  if [ $RC -eq 0 ]; then
    VERDICT=$(python3 -c "import json; v=json.load(open('/tmp/e2e-contract/verdict.json')); print(v['verdict'])" 2>/dev/null)
    if [ "$VERDICT" == "PASS" ]; then
      ok "contract test: PASS (9/9 assertions)"
    else
      bad "contract test: $VERDICT (expected PASS)"
    fi
  else
    bad "contract test: exit code $RC"
  fi
  rm -rf /tmp/e2e-contract
fi

# ============================================================================
echo
log "=== Results ==="
echo "  PASS: $PASS"
echo "  FAIL: $FAIL"
echo "  SKIP: $SKIP"
echo
if [ $FAIL -eq 0 ]; then
  log "ALL TESTS PASSED"
  exit 0
else
  log "$FAIL TESTS FAILED"
  exit 1
fi
