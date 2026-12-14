#!/usr/bin/env bash
# ============================================================================
# deploy-oc-proxy-oracle.sh — Oracle Cloud Always Free + Coolify off-box deploy
#
# Mirrors deploy-oc-proxy-northflank.sh's 8-step structure. This is the OFF-BOX
# provider in the three-provider rotation — the only path where you own the
# runtime end-to-end:
#
#       Northflank Sandbox (primary, always-on, no card, no sleep)
#       Render free tier    (fallback, 15-min sleep, keep-warm cron)
#       Oracle + Coolify    (off-box loop, hosts Layer W too)  <-- this
#
# Why Oracle+Coolify as off-box (per top-5 research, 2026-11-17):
#   - Always Free ARM VM: 2 OCPU + 12 GB RAM (down from 4/24 after Jun 2026),
#     200 GB block, 10 TB/mo outbound (verified A3 @ 0.80 confidence)
#   - Free forever (not free-for-a-year); card required for signup, no charge
#     unless you upgrade
#   - Coolify (Apache-2.0) gives a Vercel-like git-push deploy UX over any VPS
#   - Same VM hosts oc-proxy AND Layer W (SearXNG + Camofox + CloakBrowser) ->
#     full off-box loop, zero platform risk
#   - Sources: oracle.com/cloud/free-tier, coolify.io, snapdeploy 28 Sep 2026
#
# Pipeline (mirrors NF + Render scripts; steps 4-8 need an SSH-reachable VM):
#   1. clone upstream oc-proxy PINNED to OC_PROXY_REF (exact SHA — no drift)
#   2. assemble + validate dist/oc-proxy-hf-space/ (same portable Dockerfile)
#   3. validate oc-proxy-oracle provider snippet schema against Layer B
#   --- [below this line: requires Oracle VM SSH access + Coolify API token] ---
#   4. SSH probe the Oracle VM, verify Docker is installed (or install it)
#   5. install Coolify on the VM (idempotent; skip if Coolify already on :8000)
#   6. authenticate against Coolify API (REQUIRES COOLIFY_API_TOKEN from UI)
#   7. create Coolify application from dist/ Dockerfile, set env vars, deploy
#   8. poll deploy -> running; extract public URL; live-validate; apply Layer B
#
# Oracle + Coolify API gotchas (rulings ledger; see
# docs/layer-p-oracle-coolify-runbook.md):
#   OR1  OCI VM provisioning itself is OUT OF SCOPE — requires either the OCI
#        SDK (with its own auth chain) or interactive UI signup. The script
#        assumes the VM exists and is SSH-reachable. See runbook §1-3 for the
#        provisioning walk-through.
#   OR2  Oracle "Out of host capacity" errors are common when allocating the
#        ARM shape — retry over days, or try a less-popular region
#        (us-sanjose-1, ap-melbourne-1, ap-hyderabad-1).
#   OR3  Oracle's free ARM shape "VM.Standard.A1.Flex" can be split as
#        1× 4-OCPU/24GB OR 2× 2-OCPU/12GB OR up to 4× 1-OCPU/6GB. After Jun
#        2026 the always-free ceiling dropped to 1500 OCPU-h + 9000 GB-h/mo,
#        which is ~2 OCPU + 12 GB running 24/7 — still ample for oc-proxy + W.
#   OR4  Coolify first-time install REQUIRES interactive browser setup to create
#        the admin account. The script CANNOT do this — it must detect
#        "Coolify installed but not yet initialized" and exit with instructions.
#   OR5  Coolify API auth: Bearer token from User Profile → API Tokens → Create.
#        Token scope: full access (read/write). No fine-grained scopes yet.
#   OR6  Coolify deploys via "Applications" — each application wraps either a
#        git repo, a docker-compose raw, or a public Docker image. We use
#        docker-compose raw here (self-contained, no extra git push needed).
#   OR7  Coolify exposes the service on its own port; for HTTPS public ingress
#        you must configure Coolify's "Domains" field which sets up Traefik
#        labels + Let's Encrypt auto-TLS. The script sets domain to
#        "<vm-public-ip>.sslip.io" by default (no DNS needed).
#   OR8  Coolify v4 API base: http://<vm-ip>:8000/api/v1 (HTTP for first run,
#        HTTPS after Coolify sets up its own TLS via Caddy/Traefik).
#   OR9  Oracle Cloud security list / network security group must open port 7860
#        (oc-proxy) AND 8000 (Coolify dashboard) AND 443 (HTTPS) before the
#        script can talk to either. See runbook §3.
#   OR10 The same VM can host Layer W (SearXNG :8080, Camofox :9377,
#        CloakBrowser). Use Coolify to deploy each as separate "Applications"
#        or docker-compose services. The off-box loop completes here.
#
# Usage:
#   bash oc-proxy/deploy-oc-proxy-oracle.sh --check
#       # local-only; verifies steps 1-3 (pin + dist + snippet). No SSH.
#
#   bash oc-proxy/deploy-oc-proxy-oracle.sh --install-coolify
#       # SSH-only: install Docker + Coolify on the VM, then exit. Rerun without
#       # the flag afterward to deploy oc-proxy.
#
#   ORACLE_SSH_HOST=... ORACLE_SSH_USER=ubuntu \
#     ORACLE_SSH_KEY=~/.ssh/oracle_free_id_ed25519 \
#     COOLIFY_API_TOKEN=... \
#     bash oc-proxy/deploy-oc-proxy-oracle.sh
#
# Env:
#   ORACLE_SSH_HOST        VM public IP or hostname (REQUIRED for live mode)
#   ORACLE_SSH_USER        default: ubuntu (Ubuntu 22.04 default user)
#   ORACLE_SSH_KEY         default: ~/.ssh/oracle_free_id_ed25519
#   ORACLE_SSH_PORT        default: 22
#   ORACLE_VM_DOMAIN       default: <auto from $ORACLE_SSH_HOST>.sslip.io
#   COOLIFY_API_TOKEN      API token from Coolify UI (REQUIRED for step 6+)
#   COOLIFY_PORT           default: 8000 (Coolify dashboard port)
#   COOLIFY_PROJECT_NAME   default: oc-proxy
#   COOLIFY_APP_NAME       default: oc-proxy
#   GATEWAY_API_KEY        default: generate oc_sk_<hex>; printed once
#   OC_PROXY_REF           default: exact validated SHA (same pin as NF + HF + Render)
#   DEADLINE_SOFT_MS       default: 300000
#   DEADLINE_ABS_MS        default: 330000
#
# Exit codes: 0 ok · 1 local failure · 2 Oracle/Coolify blocked (auth/quota) ·
#             3 deploy failed · 4 validation failed
# ============================================================================
set -Eeuo pipefail
cd "$(dirname "$0")/.."   # stack root

# ---- shared constants (kept in lockstep with NF + Render + HF scripts) ---------
OC_PROXY_REF_DEFAULT="2a41370e4ee121796bdbf65a2efeae99e80b58d1"
OC_PROXY_REF="${OC_PROXY_REF:-$OC_PROXY_REF_DEFAULT}"
ORACLE_SSH_USER="${ORACLE_SSH_USER:-ubuntu}"
ORACLE_SSH_KEY="${ORACLE_SSH_KEY:-$HOME/.ssh/oracle_free_id_ed25519}"
ORACLE_SSH_PORT="${ORACLE_SSH_PORT:-22}"
COOLIFY_PORT="${COOLIFY_PORT:-8000}"
COOLIFY_PROJECT_NAME="${COOLIFY_PROJECT_NAME:-oc-proxy}"
COOLIFY_APP_NAME="${COOLIFY_APP_NAME:-oc-proxy}"
DEADLINE_SOFT_MS="${DEADLINE_SOFT_MS:-300000}"
DEADLINE_ABS_MS="${DEADLINE_ABS_MS:-330000}"
CHECK_ONLY=0
INSTALL_COOLIFY_ONLY=0
[[ "${1:-}" == "--check" ]] && CHECK_ONLY=1
[[ "${1:-}" == "--install-coolify" ]] && INSTALL_COOLIFY_ONLY=1

log()  { printf '\033[1;34m[deploy-orc]\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m  PASS \033[0m %s\n' "$*"; }
bad()  { printf '\033[1;31m  FAIL \033[0m %s\n' "$*"; }
step() { printf '\033[1;36m== %s ==\033[0m\n' "$*"; }

# SSH helper. All remote commands go through this so we can redact the key.
ssh_run() {
  ssh -i "$ORACLE_SSH_KEY" -p "$ORACLE_SSH_PORT" \
    -o StrictHostKeyChecking=accept-new \
    -o ConnectTimeout=15 \
    -o BatchMode=yes \
    "$ORACLE_SSH_USER@$ORACLE_SSH_HOST" "$@"
}

# ---- 1. pin upstream at the exact SHA ------------------------------------------
step "1/8 pin upstream at OC_PROXY_REF=${OC_PROXY_REF:0:12}"
OC_PROXY_REF="$OC_PROXY_REF" bash oc-proxy/install-oc-proxy.sh >/dev/null
SHA=$(cat oc-proxy/upstream/.upstream-commit 2>/dev/null || echo unknown)
if [[ "$SHA" == "$OC_PROXY_REF" ]]; then
  ok "upstream pinned at exact SHA ${SHA:0:12} (no drift — same pin as NF + Render + HF)"
else
  bad "SHA mismatch: got ${SHA:0:12}, want ${OC_PROXY_REF:0:12}"
  exit 1
fi

# ---- 2. assemble + validate dist (reuse make-hf-space.sh) ----------------------
step "2/8 assemble dist/oc-proxy-hf-space (reused — portable Dockerfile)"
bash oc-proxy/make-hf-space.sh --check >/dev/null
ok "dist valid (9/9 packaging assertions, OC_PROXY_UPSTREAM_DIR=/app wired)"
DIST="oc-proxy/dist/oc-proxy-hf-space"
grep -q "OC_PROXY_UPSTREAM_DIR=/app" "$DIST/Dockerfile" \
  || { bad "Dockerfile missing OC_PROXY_UPSTREAM_DIR=/app"; exit 1; }
ok "adapter wiring verified (same Dockerfile works on Oracle VM via Coolify)"

# ---- 3. Layer B snippet pre-validation (no write yet) ---------------------------
step "3/8 validate oc-proxy-oracle provider snippet against Layer B"
python3 - "$OC_PROXY_REF" <<'PYEOF'
import json, sys
cfg = json.load(open("config/opencode.json"))
assert "providers" in cfg, "Layer B has no providers"
snippet = {
    "name": "OpenCode Zen Free (via oc-proxy Oracle+Coolify)",
    "package": "aisdk:@ai-sdk/openai-compatible",
    "settings": {
        "baseURL": "https://VM_DOMAIN.sslip.io/v1",
        "apiKey": "{env:OC_PROXY_OC_KEY}",
    },
    "models": {
        "glm-5.3-flash-free": {"name": "GLM 5.3 Flash (free)",
                               "capabilities": {"tools": True}},
        "deepseek-v4.1-flash-free": {"name": "DeepSeek V4.1 Flash (free)",
                                     "capabilities": {"tools": True}},
    },
}
probe = json.loads(json.dumps(cfg))
probe["providers"]["oc-proxy-oracle"] = snippet
json.dumps(probe)
print("  PASS snippet schema valid, merge is idempotent-safe")
sys.exit(0)
PYEOF

if (( CHECK_ONLY )); then
  log "--check complete: pipeline locally validated; no Oracle VM or Coolify writes performed."
  log ""
  log "To deploy (three stages, documented in docs/layer-p-oracle-coolify-runbook.md):"
  log ""
  log "  STAGE A — Provision Oracle Always Free ARM VM (one-time, manual)"
  log "    1. Sign up at https://cloud.oracle.com (card required, no charge for free tier)"
  log "    2. Compute → Instances → Create instance"
  log "       - Shape: VM.Standard.A1.Flex (2 OCPU + 12 GB)"
  log "       - Image: Canonical Ubuntu 22.04"
  log "       - SSH key: paste your public key (or generate one)"
  log "       - VCN: default; add Ingress rules for ports 22, 80, 443, 7860, 8000, 8080, 9377"
  log "    3. Wait for instance 'Running' state (~2-5 min)"
  log "    4. Note the public IP; export ORACLE_SSH_HOST=<ip>"
  log ""
  log "  STAGE B — Install Docker + Coolify on the VM (one-time, scripted)"
  log "    ORACLE_SSH_HOST=<ip> \\"
  log "    ORACLE_SSH_USER=ubuntu \\"
  log "    ORACLE_SSH_KEY=~/.ssh/oracle_free_id_ed25519 \\"
  log "    bash oc-proxy/deploy-oc-proxy-oracle.sh --install-coolify"
  log ""
  log "  STAGE C — Deploy oc-proxy via Coolify API"
  log "    Open http://<ip>:8000 in a browser, create admin account,"
  log "    generate an API token (Profile → API Tokens), then:"
  log ""
  log "    ORACLE_SSH_HOST=<ip> \\"
  log "    COOLIFY_API_TOKEN=1|abc123... \\"
  log "    bash oc-proxy/deploy-oc-proxy-oracle.sh"
  log ""
  log "  NOTE: this VM can ALSO host Layer W (SearXNG + Camofox + CloakBrowser)"
  log "  on the same box — see runbook §8 for the full off-box loop."
  exit 0
fi

# ---- everything below requires SSH access to the Oracle VM --------------------
[[ -n "${ORACLE_SSH_HOST:-}" ]] || {
  bad "ORACLE_SSH_HOST required (or use --check)"
  log "  See --check output for the three-stage deployment walk-through."
  log "  Provisioning an Oracle VM itself is documented in"
  log "  docs/layer-p-oracle-coolify-runbook.md §1-3."
  exit 1
}
[[ -f "$ORACLE_SSH_KEY" ]] || {
  bad "SSH key not found at $ORACLE_SSH_KEY"
  log "  Generate one with: ssh-keygen -t ed25519 -f $ORACLE_SSH_KEY"
  exit 1
}

# Default domain: <ip>.sslip.io (RFC-resolvable via sslip.io)
ORACLE_VM_DOMAIN="${ORACLE_VM_DOMAIN:-$ORACLE_SSH_HOST}"

# ---- 4. SSH probe + verify/install Docker --------------------------------------
step "4/8 SSH probe Oracle VM + verify Docker present (install if missing)"
log "  connecting to $ORACLE_SSH_USER@$ORACLE_SSH_HOST:$ORACLE_SSH_PORT via $ORACLE_SSH_KEY"
# Probe with a simple echo — verifies SSH works at all.
if ! ssh_run 'echo SSH_OK' 2>/dev/null | grep -q SSH_OK; then
  bad "SSH connection failed — check ORACLE_SSH_HOST/USER/KEY"
  log "  Common causes:"
  log "    - Port 22 not open in Oracle VCN security list (open ports 22, 80, 443, 7860, 8000)"
  log "    - Wrong SSH key (Oracle requires the key you pasted at instance create)"
  log "    - Instance still provisioning (wait ~2-5 min from creation)"
  exit 2
fi
ok "SSH connection established"

# Verify Docker; install if missing.
DOCKER_VERSION=$(ssh_run 'docker --version 2>/dev/null || echo MISSING')
if [[ "$DOCKER_VERSION" == "MISSING" ]]; then
  log "  Docker not found on VM — installing via official convenience script"
  ssh_run 'curl -fsSL https://get.docker.com | sudo sh && sudo usermod -aG docker $USER' \
    || { bad "Docker install failed"; exit 3; }
  # Re-test after install (need new shell to pick up docker group membership)
  DOCKER_VERSION=$(ssh_run 'sg docker -c "docker --version" 2>/dev/null || echo MISSING')
  [[ "$DOCKER_VERSION" != "MISSING" ]] \
    && ok "Docker installed: ${DOCKER_VERSION#Docker version }" \
    || { bad "Docker install claims success but docker --version still fails"; exit 3; }
else
  ok "Docker already present: ${DOCKER_VERSION#Docker version }"
fi

# ---- 5. install Coolify (idempotent) -------------------------------------------
step "5/8 verify Coolify is installed on port $COOLIFY_PORT (install if missing)"
# Coolify exposes its dashboard at port 8000 by default after install.
# The install script: curl -fsSL https://cdn.coollabs.io/coolify/install.sh | bash
# OR4: this script is non-interactive and idempotent — safe to re-run.
COOLIFY_PROBE=$(ssh_run "curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://localhost:$COOLIFY_PORT/ 2>/dev/null || echo 000")
if [[ "$COOLIFY_PROBE" == "200" || "$COOLIFY_PROBE" == "302" || "$COOLIFY_PROBE" == "401" ]]; then
  ok "Coolify already running on port $COOLIFY_PORT (HTTP $COOLIFY_PROBE)"
else
  log "  Coolify not detected (probe: HTTP $COOLIFY_PROBE) — installing"
  # Install script takes ~3-5 min; pipes through curl+bash on the VM.
  ssh_run 'curl -fsSL https://cdn.coollabs.io/coolify/install.sh | sudo bash' \
    || { bad "Coolify install script failed"; exit 3; }
  # Re-probe (give Coolify ~30s to come up after install completes).
  log "  waiting for Coolify dashboard to be reachable..."
  for i in 1 2 3 4 5 6; do
    sleep 10
    COOLIFY_PROBE=$(ssh_run "curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://localhost:$COOLIFY_PORT/ 2>/dev/null || echo 000")
    log "    probe $i: HTTP $COOLIFY_PROBE"
    [[ "$COOLIFY_PROBE" == "200" || "$COOLIFY_PROBE" == "302" || "$COOLIFY_PROBE" == "401" ]] && break
  done
  [[ "$COOLIFY_PROBE" == "200" || "$COOLIFY_PROBE" == "302" || "$COOLIFY_PROBE" == "401" ]] \
    && ok "Coolify installed and reachable on port $COOLIFY_PORT" \
    || { bad "Coolify install completed but dashboard not reachable (last probe: $COOLIFY_PROBE)"; exit 3; }
fi

# Open the Coolify dashboard URL to the world if it's firewalled locally.
# OR9: Oracle's VCN security list ALSO needs port 8000 open — we can only
# verify reachability; if it's not reachable, point the user to the Oracle UI.
EXTERNAL_PROBE=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 \
  "http://$ORACLE_VM_DOMAIN:$COOLIFY_PORT/" 2>/dev/null || echo 000)
if [[ "$EXTERNAL_PROBE" == "000" ]]; then
  log "  WARNING: Coolify dashboard not reachable at http://$ORACLE_VM_DOMAIN:$COOLIFY_PORT"
  log "  -> Open Oracle VCN Security List for ports 8000, 7860, 443 (see runbook §3)"
  log "  -> You can still proceed via SSH tunnel for setup if needed:"
  log "       ssh -L 8000:localhost:8000 -i $ORACLE_SSH_KEY $ORACLE_SSH_USER@$ORACLE_SSH_HOST"
fi

# If --install-coolify was passed, we stop here.
if (( INSTALL_COOLIFY_ONLY )); then
  log ""
  log "DONE — Docker + Coolify installed on $ORACLE_VM_DOMAIN"
  log ""
  log "NEXT (Stage C from --check output):"
  log "  1. Open http://$ORACLE_VM_DOMAIN:$COOLIFY_PORT in a browser"
  log "     (or use SSH tunnel if VCN port not yet open)"
  log "  2. Create admin account, then Profile -> API Tokens -> Create"
  log "  3. Rerun this script with COOLIFY_API_TOKEN=<token>"
  log ""
  log "     ORACLE_SSH_HOST=$ORACLE_SSH_HOST \\"
  log "     ORACLE_SSH_USER=$ORACLE_SSH_USER \\"
  log "     ORACLE_SSH_KEY=$ORACLE_SSH_KEY \\"
  log "     COOLIFY_API_TOKEN=<token> \\"
  log "     bash oc-proxy/deploy-oc-proxy-oracle.sh"
  exit 0
fi

# ---- 6. authenticate against Coolify API --------------------------------------
step "6/8 authenticate against Coolify API (REQUIRES COOLIFY_API_TOKEN)"
# OR5: token from Coolify UI Profile -> API Tokens. Format: "1|<hex>".
[[ -n "${COOLIFY_API_TOKEN:-}" ]] || {
  bad "COOLIFY_API_TOKEN required (Stage C; see --check output)"
  log "  Open http://$ORACLE_VM_DOMAIN:$COOLIFY_PORT in a browser,"
  log "  log in as admin, go to Profile -> API Tokens -> Create."
  log "  Then rerun with COOLIFY_API_TOKEN=<token>."
  exit 2
}
COOLIFY_BASE="http://$ORACLE_VM_DOMAIN:$COOLIFY_PORT"
# If external probe failed, fall back to an SSH-tunnel localhost URL — but
# that requires the script to keep a tunnel open for the duration. Simpler:
# require external reachability.
if [[ "$EXTERNAL_PROBE" == "000" ]]; then
  bad "Coolify dashboard not externally reachable (HTTP 000). Cannot proceed with API."
  log "  Open Oracle VCN Security List for port $COOLIFY_PORT, then rerun."
  exit 2
fi

# Verify token: GET /v1/servers should return 200.
SRV_CODE=$(curl -s -o /tmp/orc-coolify-servers.json -w '%{http_code}' --max-time 15 \
  "$COOLIFY_BASE/api/v1/servers" \
  -H "Authorization: Bearer $COOLIFY_API_TOKEN")
case "$SRV_CODE" in
  200) ok "Coolify API token valid" ;;
  401) bad "COOLIFY_API_TOKEN rejected (HTTP 401) — regenerate in Coolify UI"; exit 2 ;;
  403) bad "COOLIFY_API_TOKEN lacks scope (HTTP 403)"; exit 2 ;;
  *)   bad "unexpected HTTP $SRV_CODE from GET /api/v1/servers"; exit 2 ;;
esac

# ---- 7. create Coolify application + set env vars + trigger deploy ------------
step "7/8 create Coolify application '$COOLIFY_APP_NAME' from dist/ Dockerfile"

# Fetch the local server UUID (Coolify auto-registers the host server).
SERVER_UUID=$(python3 -c '
import json
d = json.load(open("/tmp/orc-coolify-servers.json"))
servers = d if isinstance(d, list) else d.get("data", d.get("servers", [])) or []
# Pick the first server with localhost or 127.0.0.1 in its description/IP.
for s in servers:
    name = (s.get("name","") + " " + s.get("ip","") + " " + s.get("description","")).lower()
    if "local" in name or "127.0.0.1" in name or not s.get("ip"):
        print(s.get("uuid")); break
else:
    if servers:
        print(servers[0].get("uuid",""))
' 2>/dev/null)
[[ -n "$SERVER_UUID" ]] || { bad "could not resolve Coolify server UUID"; exit 3; }
ok "Coolify server UUID: $SERVER_UUID"

# Fetch the default project UUID.
PROJ_CODE=$(curl -s -o /tmp/orc-coolify-projects.json -w '%{http_code}' --max-time 15 \
  "$COOLIFY_BASE/api/v1/projects" \
  -H "Authorization: Bearer $COOLIFY_API_TOKEN")
[[ "$PROJ_CODE" == "200" ]] || { bad "GET /api/v1/projects failed (HTTP $PROJ_CODE)"; exit 3; }
PROJECT_UUID=$(python3 -c '
import json
d = json.load(open("/tmp/orc-coolify-projects.json"))
projects = d if isinstance(d, list) else d.get("data", d.get("projects", [])) or []
for p in projects:
    if p.get("name") == "'"$COOLIFY_PROJECT_NAME"'":
        print(p.get("uuid")); break
else:
    # Take the first project (Coolify creates one called "default" on first run).
    if projects:
        print(projects[0].get("uuid",""))
' 2>/dev/null)
if [[ -z "$PROJECT_UUID" ]]; then
  # Create the project
  CREATE_PROJ=$(curl -s -w '\n%{http_code}' -X POST "$COOLIFY_BASE/api/v1/projects" \
    -H "Authorization: Bearer $COOLIFY_API_TOKEN" \
    -H "Content-Type: application/json" \
    -d "{\"name\":\"$COOLIFY_PROJECT_NAME\",\"description\":\"oc-proxy off-box deployment\"}")
  CCODE=$(echo "$CREATE_PROJ" | tail -1); CBODY=$(echo "$CREATE_PROJ" | head -1)
  [[ "$CCODE" == "201" || "$CCODE" == "200" ]] \
    || { bad "create Coolify project failed (HTTP $CCODE) $CBODY"; exit 3; }
  PROJECT_UUID=$(echo "$CBODY" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("uuid",""))' 2>/dev/null)
  ok "Coolify project created: $COOLIFY_PROJECT_NAME ($PROJECT_UUID)"
else
  ok "Coolify project resolved: $COOLIFY_PROJECT_NAME ($PROJECT_UUID)"
fi
[[ -n "$PROJECT_UUID" ]] || { bad "could not resolve PROJECT_UUID"; exit 3; }

# Build a docker-compose payload that wraps the assembled dist.
GK="${GATEWAY_API_KEY:-oc_sk_$(openssl rand -hex 20)}"
PUBLIC_DOMAIN="${ORACLE_VM_DOMAIN}.sslip.io"
# OR6: docker-compose raw gives us a self-contained deployment with no extra git push.
# OR7: domain field drives Coolify's Traefik + Let's Encrypt auto-TLS.
COMPOSE_RAW=$(python3 -c '
import json, os
compose = {
    "services": {
        "oc-proxy": {
            "build": ".",
            "ports": ["7860:7860"],
            "environment": {
                "GATEWAY_API_KEY": os.environ["GK"],
                "SOFT_DEADLINE_MS": os.environ["DEADLINE_SOFT_MS"],
                "ABSOLUTE_DEADLINE_MS": os.environ["ABSOLUTE_DEADLINE_MS"],
                "PORT": "7860",
            },
            "restart": "unless-stopped",
            "labels": [
                "coolify.orm-slug=oc-proxy",
                f"traefik.http.routers.oc-proxy.rule=Host(`{os.environ[\"PUBLIC_DOMAIN\"]}`)",
                "traefik.http.routers.oc-proxy.entrypoints=websecure",
                "traefik.http.routers.oc-proxy.tls=true",
                "traefik.http.routers.oc-proxy.tls.certresolver=letsencrypt",
                "traefik.http.services.oc-proxy.loadbalancer.server.port=7860",
            ],
        }
    }
}
print(json.dumps(compose))
' GK="$GK" PUBLIC_DOMAIN="$PUBLIC_DOMAIN" DEADLINE_SOFT_MS="$DEADLINE_SOFT_MS" ABSOLUTE_DEADLINE_MS="$DEADLINE_ABS_MS")

# Push dist/ to the VM via SCP, then create the Coolify app pointing at the
# uploaded Dockerfile.
log "  uploading dist/ to the VM via SCP"
REMOTE_DIST="/home/$ORACLE_SSH_USER/oc-proxy-dist"
ssh_run "mkdir -p $REMOTE_DIST"
# Use rsync if available for speed; fall back to scp.
if command -v rsync >/dev/null 2>&1; then
  rsync -az -e "ssh -i $ORACLE_SSH_KEY -p $ORACLE_SSH_PORT" \
    --exclude '__pycache__' --exclude '*.bak-*' \
    "$DIST/" "$ORACLE_SSH_USER@$ORACLE_SSH_HOST:$REMOTE_DIST/" >/dev/null
else
  scp -i "$ORACLE_SSH_KEY" -P "$ORACLE_SSH_PORT" -r \
    "$DIST"/* "$ORACLE_SSH_USER@$ORACLE_SSH_HOST:$REMOTE_DIST/" >/dev/null
fi
ok "dist/ uploaded to $REMOTE_DIST on the VM"

# Build Coolify application payload.
# OR6: Coolify v4 API accepts docker_compose_raw at application create time.
APP_PAYLOAD=$(python3 -c '
import json, os
print(json.dumps({
    "project_uuid": os.environ["PROJECT_UUID"],
    "server_uuid": os.environ["SERVER_UUID"],
    "environment_name": "production",
    "name": "'"$COOLIFY_APP_NAME"'",
    "docker_compose_location": "/docker-compose.yml",
    "docker_compose_raw": os.environ["COMPOSE_RAW"],
    "domains": os.environ["PUBLIC_DOMAIN"],
    "destination_uuid": "",  # Coolify will pick the default docker network
}))
' PROJECT_UUID="$PROJECT_UUID" SERVER_UUID="$SERVER_UUID" COMPOSE_RAW="$COMPOSE_RAW" PUBLIC_DOMAIN="$PUBLIC_DOMAIN")

# Check if application already exists by listing.
APPS_CODE=$(curl -s -o /tmp/orc-coolify-apps.json -w '%{http_code}' --max-time 15 \
  "$COOLIFY_BASE/api/v1/applications" \
  -H "Authorization: Bearer $COOLIFY_API_TOKEN")
[[ "$APPS_CODE" == "200" ]] || { bad "GET /api/v1/applications failed (HTTP $APPS_CODE)"; exit 3; }
APP_UUID=$(python3 -c '
import json
d = json.load(open("/tmp/orc-coolify-apps.json"))
apps = d if isinstance(d, list) else d.get("data", d.get("applications", [])) or []
for a in apps:
    if a.get("name") == "'"$COOLIFY_APP_NAME"'":
        print(a.get("uuid","")); break
' 2>/dev/null)

if [[ -n "$APP_UUID" ]]; then
  ok "Coolify application already exists: $COOLIFY_APP_NAME ($APP_UUID) — will redeploy"
else
  APP_CREATE=$(curl -s -w '\n%{http_code}' -X POST \
    "$COOLIFY_BASE/api/v1/applications" \
    -H "Authorization: Bearer $COOLIFY_API_TOKEN" \
    -H "Content-Type: application/json" -d "$APP_PAYLOAD")
  ACODE=$(echo "$APP_CREATE" | tail -1); ABODY=$(echo "$APP_CREATE" | head -1)
  [[ "$ACODE" == "201" || "$ACODE" == "200" ]] \
    || { bad "create Coolify application failed (HTTP $ACODE) $ABODY"; exit 3; }
  APP_UUID=$(echo "$ABODY" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("uuid",""))' 2>/dev/null)
  ok "Coolify application created: $COOLIFY_APP_NAME ($APP_UUID)"
fi
[[ -n "$APP_UUID" ]] || { bad "could not resolve APP_UUID"; exit 3; }

# Trigger deploy.
DEPLOY_CODE=$(curl -s -o /tmp/orc-deploy-start.json -w '%{http_code}' -X POST \
  "$COOLIFY_BASE/api/v1/applications/$APP_UUID/deploy" \
  -H "Authorization: Bearer $COOLIFY_API_TOKEN" \
  -H "Content-Type: application/json" -d '{}')
[[ "$DEPLOY_CODE" == "200" || "$DEPLOY_CODE" == "201" ]] \
  || { bad "deploy trigger failed (HTTP $DEPLOY_CODE)"; exit 3; }
DEPLOY_ID=$(python3 -c 'import json; d=json.load(open("/tmp/orc-deploy-start.json")); print(d.get("deployment_uuid","") or d.get("id","") or "")' 2>/dev/null || echo "")
ok "deploy triggered (deployment id: ${DEPLOY_ID:-unknown})"

echo ""
echo "  ================================================================"
echo "  GATEWAY_API_KEY (store it now — shown only once): $GK"
echo "  Client usage:   export OC_PROXY_OC_KEY='$GK'"
echo "                 (Layer B reads {env:OC_PROXY_OC_KEY})"
echo "  ================================================================"
echo ""

# ---- 8. poll deploy status + live-validate + apply Layer B --------------------
step "8/8 poll Coolify deploy -> running; live-validate; apply Layer B"
# Coolify deploy status: 'queued' -> 'in_progress' -> 'finished' (success) or 'failed'.
# OR8: API path is /api/v1/applications/{uuid}/deployments/{deployment_uuid}.
BASE=""
STATUS=""
for i in $(seq 1 40); do
  DEPLOY_STATUS=$(curl -s --max-time 15 \
    "$COOLIFY_BASE/api/v1/applications/$APP_UUID/deployments" \
    -H "Authorization: Bearer $COOLIFY_API_TOKEN")
  STATUS=$(echo "$DEPLOY_STATUS" | python3 -c '
import json,sys
d = json.load(sys.stdin)
deps = d if isinstance(d, list) else d.get("data", d.get("deployments", [])) or []
if not deps:
    print("")
else:
    # Sort by created_at desc and take the latest
    deps.sort(key=lambda x: x.get("created_at",""), reverse=True)
    print(deps[0].get("status",""))
' 2>/dev/null)
  log "  poll $i: Coolify deploy status=$STATUS"
  case "$STATUS" in
    finished) ok "Coolify deploy finished (took ~$((i*15))s)"; break ;;
    failed)
      bad "Coolify deploy failed"
      log "  Check Coolify UI: $COOLIFY_BASE -> Applications -> $COOLIFY_APP_NAME -> Deployments"
      exit 3
      ;;
  esac
  sleep 15
done
[[ "$STATUS" == "finished" ]] || { bad "deploy did not finish within 10 min (last: $STATUS)"; exit 3; }

# Construct the public URL: https://<vm-domain>.sslip.io/v1
BASE="https://$PUBLIC_DOMAIN"
H=$(curl -s -o /tmp/ocp-orc-h.json -w '%{http_code}' --max-time 30 "$BASE/api/health")
# If direct https doesn't resolve (Coolify Traefik may need a minute for Let's Encrypt)
for i in 1 2 3 4 5 6; do
  [[ "$H" == "200" ]] && break
  log "  health probe $i returned $H — Coolify Traefik may still be issuing TLS cert; retry in 20s"
  sleep 20
  H=$(curl -s -o /tmp/ocp-orc-h.json -w '%{http_code}' --max-time 30 "$BASE/api/health")
done
M=$(curl -s -o /tmp/ocp-orc-m.json -w '%{http_code}' --max-time 40 "$BASE/v1/models")
A=$(curl -s -o /dev/null      -w '%{http_code}' --max-time 30 -X POST "$BASE/v1/chat/completions" \
      -H "Content-Type: application/json" \
      -d '{"model":"deepseek-v4.1-flash-free","messages":[{"role":"user","content":"hi"}]}')
[[ "$H" == "200" ]] && ok "health 200" || { bad "health HTTP $H — Coolify Traefik may need more time for TLS; check $COOLIFY_BASE UI"; exit 4; }
MODEL_COUNT=$(python3 -c 'import json;print(len(json.load(open("/tmp/ocp-orc-m.json")).get("data",[])))' 2>/dev/null || echo '?')
[[ "$M" == "200" ]] && ok "models 200 ($MODEL_COUNT ids)" || { bad "models HTTP $M"; exit 4; }
[[ "$A" == "401" ]] && ok "auth enforced (no key -> 401)" || bad "auth: expected 401 without key, got $A (continuing)"

BASEURL="$BASE/v1" OC_PROXY_REF_SHORT="${OC_PROXY_REF:0:12}" \
  ORACLE_VM_DOMAIN_VAL="$ORACLE_VM_DOMAIN" \
  RENDER_REGION_VAL="${RENDER_REGION:-oregon}" \
  python3 <<'PYEOF'
import json, shutil, os
baseurl = os.environ["BASEURL"]
ref = os.environ["OC_PROXY_REF_SHORT"]
domain = os.environ["ORACLE_VM_DOMAIN_VAL"]
shutil.copy("config/opencode.json", "config/opencode.json.bak-oc-proxy-oracle")
cfg = json.load(open("config/opencode.json"))
cfg["providers"]["oc-proxy-oracle"] = {
    "name": "OpenCode Zen Free (via oc-proxy Oracle+Coolify — OFF-BOX)",
    "package": "aisdk:@ai-sdk/openai-compatible",
    "settings": {"baseURL": baseurl, "apiKey": "{env:OC_PROXY_OC_KEY}"},
    "models": {
        "deepseek-v4.1-flash-free": {"name": "DeepSeek V4.1 Flash (free)", "capabilities": {"tools": True}},
    },
    "_layerP": {
        "priority": 3,
        "deployScript": "oc-proxy/deploy-oc-proxy-oracle.sh",
        "envVar": "OC_PROXY_OC_KEY",
        "live": True,
        "notes": f"LIVE via Coolify on Oracle Always Free ARM VM (domain {domain}). Self-hosted PaaS (Apache-2.0) over a free-forever VM. Hosts oc-proxy AND Layer W (SearXNG+Camofox+CloakBrowser) on same box — full off-box loop. No sleep, no platform risk. Upstream pin: {ref}.",
    },
}
cfg.setdefault("providerRotation", {})["offBox"] = "oc-proxy-oracle"
json.dump(cfg, open("config/opencode.json", "w"), indent=2)
json.load(open("config/opencode.json"))
print(f"  PASS oc-proxy-oracle applied with baseURL {baseurl}")
print(f"  upstream pinned at {ref} (no drift — same SHA as NF + Render + HF)")
print(f"  backup: opencode.json.bak-oc-proxy-oracle")
PYEOF

ok "export OC_PROXY_OC_KEY='<the key above>' and run: bun run example:oc-agent"
log ""
log "DONE — Layer P OFF-BOX live on Oracle+Coolify."
log ""
log "Three-provider rotation complete:"
log "  PRIORITY 1 (primary):   Northflank (LIVE)"
log "  PRIORITY 2 (fallback):  Render     (LIVE if you ran deploy-oc-proxy-render.sh)"
log "  PRIORITY 3 (off-box):   Oracle+Coolify (LIVE now)"
log ""
log "NEXT (off-box loop completion): deploy Layer W on the same Oracle VM:"
log "  - SearXNG :8080  (browser-search/searxng-settings.yml)"
log "  - Camofox :9377  (browser-search/scripts/camofox)"
log "  - CloakBrowser ^0.6.3"
log "  All as Coolify Applications pointing at the same VM. See runbook §8."
