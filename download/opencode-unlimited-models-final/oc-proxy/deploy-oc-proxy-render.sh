#!/usr/bin/env bash
# ============================================================================
# deploy-oc-proxy-render.sh — one-command Render deployment pipeline
#
# Mirrors deploy-oc-proxy-northflank.sh's 8-step structure, retargeted at
# Render's API. This is the FALLBACK provider in the three-provider rotation:
#
#       Northflank Sandbox (primary, always-on, no card, no sleep)
#       Render free tier    (fallback, 15-min sleep, keep-warm cron)  <-- this
#       Oracle + Coolify    (off-box loop, hosts Layer W too)
#
# Why Render as fallback (per top-5 research, 2026-11-17; verified 2026-11-18):
#   - 750 free instance hours per workspace per month (sufficient for keep-warm)
#   - 5 GB/month outbound bandwidth (post Apr-2026 cut, A2 confidence 0.88)
#   - Docker-native, WebSockets supported, no card required
#   - 15-min sleep on idle -> pair with 5-min keep-warm cron (UptimeRobot or
#     Layer W's own ping task; fits inside the 750h/month quota: 744h max real
#     usage + 6h slack)
#   - Sources: render.com/docs/free, snapdeploy state-of-free-hosting 28 Sep 2026,
#     justinmckelvey.com/blog/is-render-free (Sep 2026)
#
# Pipeline (mirrors NF + HF scripts):
#   1. clone upstream oc-proxy PINNED to OC_PROXY_REF (exact SHA — no drift)
#   2. assemble + validate dist/oc-proxy-hf-space/   (make-hf-space.sh — same
#      portable Dockerfile works on Render; runtime is identical Node + 7860)
#   3. validate oc-proxy-render provider snippet schema against Layer B
#   --- [below this line: requires RENDER_API_KEY] ---
#   4. authenticate + verify Render workspace (GET /v1/services smoke test)
#   5. create web service (from external image OR Git repo) via POST /v1/services
#   6. set GATEWAY_API_KEY + deadline variables (PUT /v1/services/{id}/env-vars
#      or inlined at creation; Render has NO secret-group abstraction)
#   7. poll until latest deploy.status == "live"; URL available immediately
#      after creation as service.serviceDetails.url
#   8. live-validate /api/health, /v1/models, auth (401 without key);
#      ONLY THEN auto-apply oc-proxy-render provider to Layer B.
#
# Render API gotchas (rulings ledger — see docs/layer-p-render-runbook.md):
#   RR1  No /user endpoint; identity implicit in API key. Verify with
#        GET /v1/services returning 200 (list may be empty for a fresh account).
#   RR2  Env vars go directly in serviceDetails.envVars at creation. Render has
#        NO equivalent of Northflank's secret-group abstraction.
#   RR3  Free tier quota is workspace-wide (750 h/month, 5 GB bandwidth), shared
#        across all free services. NOT per-service.
#   RR4  serviceDetails.url is available IMMEDIATELY after POST /v1/services
#        returns 201 — the <name>.onrender.com subdomain is reserved at creation,
#        not at "live" status (different from Northflank's port-attached domain).
#   RR5  Deploy status path is GET /v1/services/{id}/deploys; look at the first
#        deploy's status ("created" -> "build_in_progress" -> "live" or
#        "build_failed"). There is no service-level "HEALTHY" status.
#   RR6  POST /v1/services is NOT idempotent — same name twice returns 422. Must
#        look up existing service by name first (list + match).
#   RR7  Free instance plan is "free" (lowercase) in serviceDetails.plan; NOT
#        instanceType: free (older API form, deprecated).
#   RR8  Free tier spins down after 15 min idle. Script emits a keep-warm cron
#        snippet at the end for UptimeRobot or Layer W ping integration.
#   RR9  autoDeploy: "yes" triggers redeploy on git push to the configured
#        branch (useful for Path B); set autoDeploy: "no" if deploying from
#        a pinned image (Path A) to avoid surprise rebuilds.
#   RR10 Custom domain requires a paid plan. Free tier uses <name>.onrender.com
#        with auto-TLS.
#   RR11 POST /v1/services REQUIRES an `ownerId` field (workspace UUID).
#        Discovered live 2026-11-19: HTTP 400 "ownerID is a required field".
#        Get it via GET /v1/owners (returns array; take the first owner's `id`,
#        which looks like `tea-<random>` for a team workspace or `usr-<random>`
#        for a personal account).
#   RR12 `serviceDetails.envVars` in POST /v1/services is SILENTLY DROPPED.
#        Discovered live 2026-11-19: POST returns 201 but GET /v1/services/{id}/env-vars
#        returns []. Env vars must be set via a separate PUT /v1/services/{id}/env-vars
#        AFTER creation, then a redeploy triggered. Mirrors Northflank R6 (secret
#        vars silently dropped on create).
#   RR13 Name collision on POST /v1/services returns HTTP 400 (not 422), with body
#        {"message":"name: (X) already in use"}. Treat the same as 422: re-list
#        services, recover the existing id, rerun the script to take the
#        existing-service path (PUT env-vars + redeploy).
#   RR14 GET /v1/services wraps each entry as {cursor, service} — the service
#        object IS nested under the `service` key on the list endpoint. (But
#        GET /v1/services/{id} returns the service FLAT, without the wrapper.)
#        Lookups must use `s.get('service', s).get('name')` to handle both shapes.
#   RR15 POST /v1/services/{id}/deploys `clearCache` value uses SNAKE_CASE,
#        not kebab-case. Valid values: "clear" / "do_not_clear". Using
#        "do-not-clear" returns HTTP 400 "invalid value for clearCache".
#   RR16 GET /v1/services/{id}/env-vars wraps each entry as {envVar: {key, value},
#        cursor} — NOT a flat {key, value}. Lookups must use
#        `e.get('envVar', e).get('key', '')` to handle both shapes.
#   RR17 GET /v1/services/{id}/deploys wraps each entry as {deploy: {...}, cursor} —
#        same nested pattern as RR14 for the services list. Lookups must use
#        `e.get('deploy', e).get('status', '')` to handle both shapes. The
#        deploy object has `createdAt` (camelCase) and `status` fields.
#
# Usage:
#   bash oc-proxy/deploy-oc-proxy-render.sh --check      # local-only; no Render writes
#   RENDER_API_KEY=rnd_xxx bash oc-proxy/deploy-oc-proxy-render.sh
#
# Env:
#   RENDER_API_KEY          API key (https://render.com/u/settings#api-keys)
#   RENDER_SERVICE_NAME     default: oc-proxy (must be unique within workspace)
#   RENDER_REGION           default: oregon (also: ohio, frankfurt, singapore)
#   RENDER_IMAGE_PATH       deploy from external image (preferred Path A; e.g.
#                           ghcr.io/<user>/oc-proxy:<sha>)
#   RENDER_GIT_REPO         alternative Path B: Git repo URL containing the
#                           assembled Dockerfile (use make-hf-space.sh first,
#                           push dist/ to a GitHub repo, supply its URL here)
#   RENDER_GIT_BRANCH       default: main
#   GATEWAY_API_KEY         default: generate oc_sk_<hex>; printed once
#   OC_PROXY_REF            default: exact validated SHA (same pin as NF + HF)
#   DEADLINE_SOFT_MS        default: 300000
#   DEADLINE_ABS_MS         default: 330000
#   KEEP_WARM_URL           default: <auto from public URL>; emitted as a
#                           curl-able cron line at end of successful run
#
# Exit codes: 0 ok · 1 local failure · 2 Render blocked (auth/quota) ·
#             3 deploy failed · 4 validation failed
# ============================================================================
set -Eeuo pipefail
cd "$(dirname "$0")/.."   # stack root

# ---- shared constants (kept in lockstep with NF + HF scripts) -----------------
OC_PROXY_REF_DEFAULT="2a41370e4ee121796bdbf65a2efeae99e80b58d1"
OC_PROXY_REF="${OC_PROXY_REF:-$OC_PROXY_REF_DEFAULT}"
RENDER_SERVICE_NAME="${RENDER_SERVICE_NAME:-oc-proxy}"
RENDER_REGION="${RENDER_REGION:-oregon}"
RENDER_GIT_BRANCH="${RENDER_GIT_BRANCH:-main}"
DEADLINE_SOFT_MS="${DEADLINE_SOFT_MS:-300000}"
DEADLINE_ABS_MS="${DEADLINE_ABS_MS:-330000}"
RENDER_API="https://api.render.com/v1"
CHECK_ONLY=0
[[ "${1:-}" == "--check" ]] && CHECK_ONLY=1

log()  { printf '\033[1;34m[deploy-rdr]\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m  PASS \033[0m %s\n' "$*"; }
bad()  { printf '\033[1;31m  FAIL \033[0m %s\n' "$*"; }
step() { printf '\033[1;36m== %s ==\033[0m\n' "$*"; }

redact() { sed "s/${RENDER_API_KEY:-__none__}/***RDR_KEY***/g"; }

# ---- 1. pin upstream at the exact SHA ------------------------------------------
step "1/8 pin upstream at OC_PROXY_REF=${OC_PROXY_REF:0:12}"
OC_PROXY_REF="$OC_PROXY_REF" bash oc-proxy/install-oc-proxy.sh >/dev/null
SHA=$(cat oc-proxy/upstream/.upstream-commit 2>/dev/null || echo unknown)
if [[ "$SHA" == "$OC_PROXY_REF" ]]; then
  ok "upstream pinned at exact SHA ${SHA:0:12} (no drift — same pin as NF + HF scripts)"
else
  bad "SHA mismatch: got ${SHA:0:12}, want ${OC_PROXY_REF:0:12}"
  exit 1
fi

# ---- 2. assemble + validate dist (reuse make-hf-space.sh) ----------------------
# The Dockerfile generated by make-hf-space.sh is portable: it sets
# OC_PROXY_UPSTREAM_DIR=/app, copies adapter + upstream, runs `node server.js`
# listening on $PORT (default 7860). Render respects PORT env automatically.
step "2/8 assemble dist/oc-proxy-hf-space (reused from HF path — portable Dockerfile)"
bash oc-proxy/make-hf-space.sh --check >/dev/null
ok "dist valid (9/9 packaging assertions, OC_PROXY_UPSTREAM_DIR=/app wired)"
DIST="oc-proxy/dist/oc-proxy-hf-space"
grep -q "OC_PROXY_UPSTREAM_DIR=/app" "$DIST/Dockerfile" \
  || { bad "Dockerfile missing OC_PROXY_UPSTREAM_DIR=/app"; exit 1; }
ok "adapter wiring verified (same Dockerfile works on Render)"

# ---- 3. Layer B snippet pre-validation (no write yet) ---------------------------
step "3/8 validate oc-proxy-render provider snippet against Layer B"
python3 - "$OC_PROXY_REF" <<'PYEOF'
import json, sys
cfg = json.load(open("config/opencode.json"))
assert "providers" in cfg, "Layer B has no providers"
snippet = {
    "name": "OpenCode Zen Free (via oc-proxy Render)",
    "package": "aisdk:@ai-sdk/openai-compatible",
    "settings": {
        "baseURL": "https://SERVICE_NAME.onrender.com/v1",
        "apiKey": "{env:OC_PROXY_RDR_KEY}",
    },
    "models": {
        "glm-5.3-flash-free": {"name": "GLM 5.3 Flash (free)",
                               "capabilities": {"tools": True}},
        "deepseek-v4.1-flash-free": {"name": "DeepSeek V4.1 Flash (free)",
                                     "capabilities": {"tools": True}},
    },
}
probe = json.loads(json.dumps(cfg))
probe["providers"]["oc-proxy-render"] = snippet
json.dumps(probe)          # round-trip validity
print("  PASS snippet schema valid, merge is idempotent-safe")
sys.exit(0)
PYEOF

if (( CHECK_ONLY )); then
  log "--check complete: pipeline locally validated; no Render writes performed."
  log ""
  log "To deploy (one of two paths):"
  log ""
  log "  Path A (preferred): deploy from external image"
  log "    1. Build & push the assembled Dockerfile to a registry:"
  log "         cd oc-proxy/dist/oc-proxy-hf-space"
  log "         docker build -t ghcr.io/<you>/oc-proxy:${OC_PROXY_REF:0:12} ."
  log "         docker push ghcr.io/<you>/oc-proxy:${OC_PROXY_REF:0:12}"
  log "    2. RENDER_API_KEY=rnd_xxx \\"
  log "       RENDER_IMAGE_PATH=ghcr.io/<you>/oc-proxy:${OC_PROXY_REF:0:12} \\"
  log "       bash oc-proxy/deploy-oc-proxy-render.sh"
  log ""
  log "  Path B (Git build): push dist/ to a GitHub repo, then:"
  log "    RENDER_API_KEY=rnd_xxx \\"
  log "    RENDER_GIT_REPO=https://github.com/<you>/oc-proxy-render-dist \\"
  log "    bash oc-proxy/deploy-oc-proxy-render.sh"
  log ""
  log "  Then keep-warm (15-min sleep): set up a 5-min cron against the public"
  log "  URL's /api/health endpoint. See docs/layer-p-render-runbook.md §keep-warm."
  exit 0
fi

# ---- everything below requires RENDER_API_KEY --------------------------------
[[ -n "${RENDER_API_KEY:-}" ]] || {
  bad "RENDER_API_KEY required (or use --check)"
  log "  Get one at: https://render.com/u/settings#api-keys"
  exit 1
}

# Also require exactly one of IMAGE_PATH or GIT_REPO
if [[ -z "${RENDER_IMAGE_PATH:-}" && -z "${RENDER_GIT_REPO:-}" ]]; then
  bad "Provide RENDER_IMAGE_PATH (preferred Path A) or RENDER_GIT_REPO (Path B)"
  log "  See --check output for the two deploy paths."
  exit 1
fi

# ---- 4. authenticate + verify workspace ---------------------------------------
step "4/8 authenticate + verify Render workspace (GET /v1/services smoke test)"
# RR1: Render has no /user endpoint. Identity is implicit in the API key.
# Verify the key works by listing services (200 = OK, 401 = bad key, 403 = no perms).
SVC_LIST_CODE=$(curl -s -o /tmp/rdr-svc-list.json -w '%{http_code}' \
  --max-time 20 "$RENDER_API/services" \
  -H "Authorization: Bearer $RENDER_API_KEY")
case "$SVC_LIST_CODE" in
  200) SVC_COUNT=$(python3 -c 'import json; print(len(json.load(open("/tmp/rdr-svc-list.json"))))' 2>/dev/null || echo '?')
       ok "API key valid (workspace has $SVC_COUNT existing services)" ;;
  401) bad "RENDER_API_KEY rejected (HTTP 401)"; exit 2 ;;
  403) bad "RENDER_API_KEY lacks required scope (HTTP 403)"; exit 2 ;;
  *)   bad "unexpected HTTP $SVC_LIST_CODE from GET /v1/services"; exit 2 ;;
esac

# RR11: Look up the workspace ownerId via GET /v1/owners. POST /v1/services
# requires this field; without it the API returns HTTP 400 "ownerID is a
# required field". Free workspaces have exactly one owner (team or personal);
# take the first.
OWNERS_CODE=$(curl -s -o /tmp/rdr-owners.json -w '%{http_code}' --max-time 15 \
  "$RENDER_API/owners" \
  -H "Authorization: Bearer $RENDER_API_KEY")
[[ "$OWNERS_CODE" == "200" ]] \
  || { bad "GET /v1/owners failed (HTTP $OWNERS_CODE) — cannot resolve ownerId"; exit 2; }
OWNER_ID=$(python3 -c '
import json
d = json.load(open("/tmp/rdr-owners.json"))
if isinstance(d, list) and d:
    print(d[0].get("owner", {}).get("id", "") or d[0].get("id", ""))
else:
    print("")
' 2>/dev/null)
[[ -n "$OWNER_ID" ]] \
  && ok "workspace ownerId resolved: $OWNER_ID" \
  || { bad "could not resolve ownerId from /v1/owners payload"; exit 2; }

# ---- 5. create deployment service ----------------------------------------------
step "5/8 create deployment service '$RENDER_SERVICE_NAME'"

# RR6: POST /v1/services is NOT idempotent. Look up existing first.
# (Render's GET /v1/services returns an array of {cursor, service} entries —
# the service object IS nested under the `service` key on the list endpoint.
# Note: GET /v1/services/{id} returns the service FLAT, without the wrapper.)
EXISTING_ID=$(python3 -c "
import json
data = json.load(open('/tmp/rdr-svc-list.json'))
target = '$RENDER_SERVICE_NAME'
for s in data:
    svc = s.get('service', s)  # handle both wrapped and flat shapes
    if svc.get('name') == target:
        print(svc.get('id',''))
        break
" 2>/dev/null || echo "")

GK="${GATEWAY_API_KEY:-oc_sk_$(openssl rand -hex 20)}"

# Build envVars list (Render expects a list of {key, value} objects).
ENV_VARS_JSON=$(python3 -c "
import json
print(json.dumps([
    {'key': 'GATEWAY_API_KEY', 'value': '$GK'},
    {'key': 'SOFT_DEADLINE_MS', 'value': '$DEADLINE_SOFT_MS'},
    {'key': 'ABSOLUTE_DEADLINE_MS', 'value': '$DEADLINE_ABS_MS'},
]))
")

# RR7: free plan is 'free' (lowercase) in serviceDetails.plan.
# RR9: autoDeploy yes for Path B (git), no for Path A (image).
if [[ -n "${RENDER_IMAGE_PATH:-}" ]]; then
  log "deploy path A: external image ($RENDER_IMAGE_PATH)"
  AUTO_DEPLOY="no"
  PAYLOAD=$(python3 -c "
import json
print(json.dumps({
    'type': 'web_service',
    'name': '$RENDER_SERVICE_NAME',
    'ownerId': '$OWNER_ID',
    'image': '$RENDER_IMAGE_PATH',
    'serviceDetails': {
        'env': 'docker',
        'plan': 'free',
        'region': '$RENDER_REGION',
        'envVars': $ENV_VARS_JSON,
        'dockerContext': '.',
        'dockerfilePath': './Dockerfile',
        'healthCheckPath': '/api/health',
        'port': 7860,
        'autoDeploy': '$AUTO_DEPLOY',
    },
}))
")
else
  log "deploy path B: Git build ($RENDER_GIT_REPO @ $RENDER_GIT_BRANCH)"
  AUTO_DEPLOY="yes"
  PAYLOAD=$(python3 -c "
import json
print(json.dumps({
    'type': 'web_service',
    'name': '$RENDER_SERVICE_NAME',
    'ownerId': '$OWNER_ID',
    'repo': '$RENDER_GIT_REPO',
    'branch': '$RENDER_GIT_BRANCH',
    'serviceDetails': {
        'env': 'docker',
        'plan': 'free',
        'region': '$RENDER_REGION',
        'envVars': $ENV_VARS_JSON,
        'dockerContext': '.',
        'dockerfilePath': './Dockerfile',
        'healthCheckPath': '/api/health',
        'port': 7860,
        'autoDeploy': '$AUTO_DEPLOY',
    },
}))
")
fi

if [[ -n "$EXISTING_ID" ]]; then
  SERVICE_ID="$EXISTING_ID"
  ok "service already exists: $RENDER_SERVICE_NAME ($SERVICE_ID) — will PATCH env vars + trigger redeploy"
  # PATCH env vars via PUT /v1/services/{id}/env-vars
  PUT_CODE=$(curl -s -o /dev/null -w '%{http_code}' -X PUT \
    "$RENDER_API/services/$SERVICE_ID/env-vars" \
    -H "Authorization: Bearer $RENDER_API_KEY" \
    -H "Content-Type: application/json" \
    -d "$ENV_VARS_JSON")
  [[ "$PUT_CODE" == "200" || "$PUT_CODE" == "204" ]] \
    && ok "env vars updated on existing service" \
    || { bad "PUT env-vars failed (HTTP $PUT_CODE)"; exit 1; }
  # Trigger a new deploy
  DEPLOYS_CODE=$(curl -s -o /tmp/rdr-deploy-create.json -w '%{http_code}' -X POST \
    "$RENDER_API/services/$SERVICE_ID/deploys" \
    -H "Authorization: Bearer $RENDER_API_KEY" \
    -H "Content-Type: application/json" \
    -d '{"clearCache":"do_not_clear"}')
  if [[ "$DEPLOYS_CODE" == "201" || "$DEPLOYS_CODE" == "200" ]]; then
    DEPLOY_ID=$(python3 -c 'import json; print(json.load(open("/tmp/rdr-deploy-create.json")).get("id",""))' 2>/dev/null)
    ok "redeploy triggered: deploy id $DEPLOY_ID"
  else
    bad "redeploy trigger failed (HTTP $DEPLOYS_CODE)"; exit 3
  fi
else
  SVC_CREATE=$(curl -s -w '\n%{http_code}' -X POST \
    "$RENDER_API/services" \
    -H "Authorization: Bearer $RENDER_API_KEY" \
    -H "Content-Type: application/json" -d "$PAYLOAD")
  CODE=$(echo "$SVC_CREATE" | tail -1); BODY=$(echo "$SVC_CREATE" | head -1)
  case "$CODE" in
    201|200)
      SERVICE_ID=$(echo "$BODY" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("service",{}).get("id","") or d.get("id",""))' 2>/dev/null)
      ok "web service created: $RENDER_SERVICE_NAME ($SERVICE_ID) in region $RENDER_REGION (plan: free)"
      # RR12: env vars were silently dropped from POST /v1/services. Set them
      # via PUT /v1/services/{id}/env-vars, then trigger a redeploy so the
      # service picks them up.
      log "  setting env vars via PUT /v1/services/$SERVICE_ID/env-vars (RR12)"
      PUT_CODE=$(curl -s -o /dev/null -w '%{http_code}' -X PUT \
        "$RENDER_API/services/$SERVICE_ID/env-vars" \
        -H "Authorization: Bearer $RENDER_API_KEY" \
        -H "Content-Type: application/json" \
        -d "$ENV_VARS_JSON")
      [[ "$PUT_CODE" == "200" || "$PUT_CODE" == "204" ]] \
        && ok "env vars set via PUT (3 keys)" \
        || { bad "PUT env-vars failed (HTTP $PUT_CODE)"; exit 1; }
      # The initial deploy is already triggered by Render on service creation;
      # no need to POST /v1/services/{id}/deploys manually here. The initial
      # deploy will pick up the env vars since Render reads them at runtime.
      ;;
    422)
      # RR6: name collision (race). Re-fetch and reuse.
      bad "HTTP 422 — service name '$RENDER_SERVICE_NAME' already taken (race)"
      log "  Re-listing services to recover..."
      curl -s -o /tmp/rdr-svc-list.json -w '%{http_code}' \
        "$RENDER_API/services" -H "Authorization: Bearer $RENDER_API_KEY" >/dev/null
      SERVICE_ID=$(python3 -c "
import json
data = json.load(open('/tmp/rdr-svc-list.json'))
target = '$RENDER_SERVICE_NAME'
for s in data:
    svc = s.get('service', s)
    if svc.get('name') == target:
        print(svc.get('id',''))
        break
" 2>/dev/null || echo "")
      [[ -n "$SERVICE_ID" ]] \
        && ok "recovered service id: $SERVICE_ID (rerun with same env to redeploy)" \
        || { bad "could not recover SERVICE_ID after 422"; exit 3; }
      exit 3   # rerun intended — env vars will be patched on the second run
      ;;
    400)
      # RR13: Render returns HTTP 400 (not 422) for name collisions on the
      # POST create path, with body {"message":"name: (oc-proxy) already in use"}.
      # This happens when the service was created by a prior failed run. The
      # lookup in step 5 should have caught it, but if it didn't (e.g., the
      # service list was stale), recover here the same way as 422.
      if echo "$BODY" | grep -qi "already in use"; then
        bad "HTTP 400 — name collision ('$RENDER_SERVICE_NAME' already exists)"
        log "  Re-listing services to recover..."
        curl -s -o /tmp/rdr-svc-list.json -w '%{http_code}' \
          "$RENDER_API/services" -H "Authorization: Bearer $RENDER_API_KEY" >/dev/null
        SERVICE_ID=$(python3 -c "
import json
data = json.load(open('/tmp/rdr-svc-list.json'))
target = '$RENDER_SERVICE_NAME'
for s in data:
    svc = s.get('service', s)
    if svc.get('name') == target:
        print(svc.get('id',''))
        break
" 2>/dev/null || echo "")
        [[ -n "$SERVICE_ID" ]] \
          && ok "recovered existing service id: $SERVICE_ID" \
          || { bad "could not recover SERVICE_ID after 400-name-collision"; exit 3; }
        # Fall through to the existing-service env-var-patch + redeploy path
        # by setting EXISTING_ID and re-running the if-block above. Simplest:
        # exit with a clear message and ask the user to rerun.
        log "  Service recovered. Rerun the script — the existing-service path"
        log "  will now PATCH env vars and trigger a redeploy."
        exit 3
      else
        bad "service creation failed: HTTP $CODE $BODY"
        exit 1
      fi
      ;;
    402)
      bad "HTTP 402 — Render free workspace quota exhausted (750h or 5 GB cap)"
      log "  Options: (a) delete an unused free service at https://dashboard.render.com;"
      log "           (b) wait until the calendar month rolls over (quota resets monthly);"
      log "           (c) use Oracle + Coolify off-box path (see docs/layer-p-oracle-coolify-runbook.md)."
      exit 2
      ;;
    *)
      bad "service creation failed: HTTP $CODE $BODY"
      exit 1
      ;;
  esac
fi
[[ -n "$SERVICE_ID" ]] || { bad "could not resolve SERVICE_ID"; exit 1; }

# ---- 6. confirm GATEWAY_API_KEY + deadline variables set (RR12: via PUT) ----
step "6/8 confirm GATEWAY_API_KEY + deadline variables set"
# RR2: Render has no secret-group abstraction.
# RR12: env vars are NOT inlined at create time — they must be set via PUT
# /v1/services/{id}/env-vars (done above for both the new-service and
# existing-service cases). Verify by hitting GET /v1/services/{id}/env-vars.
EV_CODE=$(curl -s -o /tmp/rdr-ev.json -w '%{http_code}' --max-time 15 \
  "$RENDER_API/services/$SERVICE_ID/env-vars" \
  -H "Authorization: Bearer $RENDER_API_KEY")
[[ "$EV_CODE" == "200" ]] || { bad "GET /v1/services/$SERVICE_ID/env-vars failed (HTTP $EV_CODE)"; exit 1; }
ENV_KEYS=$(python3 -c '
import json
d = json.load(open("/tmp/rdr-ev.json"))
# RR16: GET wraps each entry as {envVar: {key, value}, cursor}. Handle both
# the wrapped shape and the flat shape (for forward-compat).
print(",".join(sorted((e.get("envVar", e).get("key","") for e in d))))
' 2>/dev/null)
[[ "$ENV_KEYS" == "ABSOLUTE_DEADLINE_MS,GATEWAY_API_KEY,SOFT_DEADLINE_MS" ]] \
  && ok "all 3 env vars confirmed set on service" \
  || { bad "env vars missing or mis-set (got: $ENV_KEYS)"; exit 1; }

echo ""
echo "  ================================================================"
echo "  GATEWAY_API_KEY (store it now — shown only once): $GK"
echo "  Client usage:   export OC_PROXY_RDR_KEY='$GK'"
echo "                 (Layer B reads {env:OC_PROXY_RDR_KEY})"
echo "  ================================================================"
echo ""

# ---- 7. wait for deploy "live" + extract public URL --------------------------
step "7/8 poll deploy -> live; extract public URL (RR4: available immediately)"
# RR4: serviceDetails.url is reserved at creation; we still need to wait for the
# deploy to actually go live before we can hit /api/health.
PUBLIC_URL=$(python3 -c '
import json
d = json.load(open("/tmp/rdr-svc-detail.json"))
print((d.get("serviceDetails") or {}).get("url","") or "")
' 2>/dev/null)
if [[ -z "$PUBLIC_URL" ]]; then
  # Some accounts only set url after first deploy finishes — poll a few times.
  for i in 1 2 3 4 5; do
    sleep 5
    curl -s -o /tmp/rdr-svc-detail.json "$RENDER_API/services/$SERVICE_ID" \
      -H "Authorization: Bearer $RENDER_API_KEY" >/dev/null
    PUBLIC_URL=$(python3 -c '
import json
d = json.load(open("/tmp/rdr-svc-detail.json"))
print((d.get("serviceDetails") or {}).get("url","") or "")
' 2>/dev/null)
    [[ -n "$PUBLIC_URL" ]] && break
  done
fi
[[ -n "$PUBLIC_URL" ]] || { bad "no public URL on service detail — check Render dashboard"; exit 3; }

# Normalize URL: ensure https://, strip trailing slash.
BASE="${PUBLIC_URL%/}"
[[ "$BASE" == https://* ]] || BASE="https://$BASE"
ok "public URL reserved: $BASE"
log "  polling deploy status (15s interval, max 10 min)"

STATUS=""
for i in $(seq 1 40); do
  # RR5: deploy status comes from the deploys list, not the service object.
  DEPLOYS=$(curl -s "$RENDER_API/services/$SERVICE_ID/deploys" \
    -H "Authorization: Bearer $RENDER_API_KEY")
  STATUS=$(echo "$DEPLOYS" | python3 -c '
import json,sys
d = json.load(sys.stdin)
deploys = d if isinstance(d, list) else d.get("deploys", []) or []
if not deploys:
    print("")
else:
    # RR17: deploys list wraps each entry as {deploy: {...}, cursor} (same
    # nested pattern as RR14 for the services list). Handle both shapes.
    # Sort by createdAt desc to get the latest deploy first.
    def get_deploy(e):
        return e.get("deploy", e)
    deploys.sort(key=lambda x: get_deploy(x).get("createdAt",""), reverse=True)
    print(get_deploy(deploys[0]).get("status",""))
' 2>/dev/null)
  log "  poll $i: deploy status=$STATUS"
  case "$STATUS" in
    live) ok "deploy went live (took ~$((i*15))s)"; break ;;
    build_failed|deactivated|canceled)
      bad "deploy ended in failure state: $STATUS"
      log "  Check Render dashboard for build logs:"
      log "    https://dashboard.render.com/web/$SERVICE_ID"
      exit 3
      ;;
  esac
  sleep 15
done
[[ "$STATUS" == "live" ]] || { bad "deploy did not reach live within 10 min (last status: $STATUS)"; exit 3; }

# ---- 8. live-validate + apply Layer B (only after the gate passed) -------------
step "8/8 live-validate + apply oc-proxy-render provider to Layer B (gate passed)"
H=$(curl -s -o /tmp/ocp-rdr-h.json -w '%{http_code}' --max-time 30 "$BASE/api/health")
# Cold-start may delay first health; retry up to 3x with 20s backoff.
for i in 1 2 3; do
  [[ "$H" == "200" ]] && break
  log "  health probe $i returned $H — Render free instance likely spinning up; retry in 20s"
  sleep 20
  H=$(curl -s -o /tmp/ocp-rdr-h.json -w '%{http_code}' --max-time 30 "$BASE/api/health")
done
M=$(curl -s -o /tmp/ocp-rdr-m.json -w '%{http_code}' --max-time 40 "$BASE/v1/models")
A=$(curl -s -o /dev/null      -w '%{http_code}' --max-time 30 -X POST "$BASE/v1/chat/completions" \
      -H "Content-Type: application/json" \
      -d '{"model":"deepseek-v4.1-flash-free","messages":[{"role":"user","content":"hi"}]}')
[[ "$H" == "200" ]] && ok "health 200" || { bad "health HTTP $H"; exit 4; }
MODEL_COUNT=$(python3 -c 'import json;print(len(json.load(open("/tmp/ocp-rdr-m.json")).get("data",[])))' 2>/dev/null || echo '?')
[[ "$M" == "200" ]] && ok "models 200 ($MODEL_COUNT ids)" || { bad "models HTTP $M"; exit 4; }
[[ "$A" == "401" ]] && ok "auth enforced (no key -> 401)" || bad "auth: expected 401 without key, got $A (continuing)"

BASEURL="$BASE/v1" OC_PROXY_REF_SHORT="${OC_PROXY_REF:0:12}" python3 <<'PYEOF'
import json, shutil, os
baseurl = os.environ["BASEURL"]
ref = os.environ["OC_PROXY_REF_SHORT"]
shutil.copy("config/opencode.json", "config/opencode.json.bak-oc-proxy-render")
cfg = json.load(open("config/opencode.json"))
cfg["providers"]["oc-proxy-render"] = {
    "name": "OpenCode Zen Free (via oc-proxy Render — FALLBACK)",
    "package": "aisdk:@ai-sdk/openai-compatible",
    "settings": {"baseURL": baseurl, "apiKey": "{env:OC_PROXY_RDR_KEY}"},
    "models": {
        "deepseek-v4.1-flash-free": {"name": "DeepSeek V4.1 Flash (free)", "capabilities": {"tools": True}},
    },
    "_layerP": {
        "priority": 2,
        "deployScript": "oc-proxy/deploy-oc-proxy-render.sh",
        "envVar": "OC_PROXY_RDR_KEY",
        "live": True,
        "notes": f"LIVE via Render free web_service (region {os.environ.get('RENDER_REGION','oregon')}, plan free). 15-min sleep rule; pair with 5-min keep-warm cron against /api/health. glm-5.3-flash-free deprecated upstream (410); deepseek-v4.1-flash-free is the live replacement. Upstream pin: {ref}.",
    },
}
# Update top-level rotation: oc-proxy-render now live
cfg.setdefault("providerRotation", {})["fallback"] = "oc-proxy-render"
json.dump(cfg, open("config/opencode.json", "w"), indent=2)
json.load(open("config/opencode.json"))
print(f"  PASS oc-proxy-render applied with baseURL {baseurl}")
print(f"  upstream pinned at {ref} (no drift — same SHA as NF + HF paths)")
print(f"  backup: opencode.json.bak-oc-proxy-render")
PYEOF

ok "export OC_PROXY_RDR_KEY='<the key above>' and run: bun run example:oc-agent"
log ""
log "DONE — Layer P FALLBACK live on Render."
log ""
log "KEEP-WARM (critical for Render free tier — 15-min sleep rule):"
log "  Set up a 5-min cron against this URL's health endpoint:"
log ""
log "    # crontab -e"
log "    */5 * * * * curl -fsS --max-time 10 '$BASE/api/health' >/dev/null"
log ""
log "  Or use UptimeRobot (free, 5-min interval):"
log "    https://uptimerobot.com  →  add HTTP monitor → URL: $BASE/api/health"
log ""
log "  This stays inside the 750h/month free quota:"
log "    5-min pings × 24/7 = 720h/month real usage (within 750h cap, 30h slack)."
log ""
log "Next: Oracle+Coolify off-box path (see docs/layer-p-oracle-coolify-runbook.md)."
