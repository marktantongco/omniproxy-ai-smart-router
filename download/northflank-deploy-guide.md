# Northflank Deployment Guide — oc-proxy / Layer P (Step by Step)

**Date:** 2026-11-17 (UTC+8)
**Scope:** End-to-end manual walkthrough for deploying the oc-proxy service on Northflank, starting from a freshly created account, ending with a live public URL wired into Layer B of the v13 stack. Covers both supported paths:

- **Path A — Deploy from external Docker image** (preferred, faster, no Northflank build minutes consumed)
- **Path B — Deploy from a Git repository** (Northflank builds the image from your Dockerfile)

**Companion artifacts (already in this stack):**
- `oc-proxy/deploy-oc-proxy-northflank.sh` — automates this entire guide via the Northflank API. Run it after going through this guide once manually so you understand what each step does.
- `oc-proxy/deploy-oc-proxy-hf.sh` — the HF Space equivalent; same 8-step pipeline shape.
- `download/free-hf-vercel-alternatives-top5.md` — why Northflank is the primary (always-on, no card, Docker-native).

**Free-tier facts (verified 2026-11-17, source: northflank.com/pricing):**
- Plan: **Sandbox** — Free, no card needed, 2 services + 2 jobs + 1 database, up to $20/mo of resources.
- Always-on, no sleeping (the only platform in the top-5 set with this combination).
- Available regions: `europe-west`, `us-east1`, `us-central` (and others).
- Free plan ID for oc-proxy footprint: `nf-compute-20` (0.2 vCPU / 0.5 GB RAM — sufficient, oc-proxy is zero-deps Node).

---

## 0. Prerequisites (before you start)

| Requirement | Why | How to get it |
|---|---|---|
| Northflank account | The Sandbox tier is free | Sign up at https://app.northflank.com |
| oc-proxy source code | You need the assembled Dockerfile | `bash oc-proxy/make-hf-space.sh --check` produces `oc-proxy/dist/oc-proxy-hf-space/` |
| A Docker registry account (Path A only) | To push the image | Docker Hub (free), GHCR (free with GitHub account), or any public registry |
| A GitHub repo (Path B only) | For Northflank to build from | Push `oc-proxy/dist/oc-proxy-hf-space/` contents to a public or private GitHub repo |
| `OC_PROXY_REF` SHA pin | Prevents upstream drift | `2a41370e4ee121796bdbf65a2efeae99e80b58d1` (validated; same pin as HF script) |
| `GATEWAY_API_KEY` | oc-proxy auth gate | Generate one: `openssl rand -hex 20` → prefix `oc_sk_` |

**Verify the local build works before pushing anywhere:**

```bash
cd /home/z/my-project/download/opencode-unlimited-models-final
bash oc-proxy/deploy-oc-proxy-northflank.sh --check
# Expected: 3/3 PASS, "pipeline locally validated; no Northflank writes performed."
```

If `--check` passes, the assembled Dockerfile at `oc-proxy/dist/oc-proxy-hf-space/Dockerfile` is portable and will run identically on Northflank.

---

## Path A — Deploy from external Docker image (recommended)

### Step A1. Build and push the image

This step happens locally; everything from A2 onward happens in Northflank's UI/API.

```bash
# From the stack root
cd oc-proxy/dist/oc-proxy-hf-space

# Build — pin the tag to the upstream SHA so drift is impossible
docker build -t ghcr.io/<your-github-user>/oc-proxy:2a41370e4ee1 .

# Push (requires `docker login ghcr.io` first with a GitHub PAT that has
# write:packages scope)
docker push ghcr.io/<your-github-user>/oc-proxy:2a41370e4ee1
```

**Public vs private image:** Northflank auto-detects public registries. For a **private** image (recommended — the image embeds no secrets, but pinning to a private repo prevents third parties from running your tagged build), see Step A6 — you'll create a *saved credential* in Northflank.

**Tag discipline:** always tag with the upstream SHA prefix (`2a41370e4ee1`), never `:latest`. This is the same pin discipline `deploy-oc-proxy-northflank.sh` uses in step 1.

### Step A2. Log in to Northflank and create a project

1. Go to https://app.northflank.com and log in.
2. From the top nav, click **+ New project** (or open an existing project if you have one).
3. In the **Create project** dialog, fill in:
   - **Name:** `oc-proxy` (or any name; this becomes `NORTHFLANK_PROJECT_NAME`)
   - **Description:** `oc-proxy Layer P deployment (pinned 2a41370e4ee1)`
   - **Color:** pick one (no functional impact)
   - **Region:** pick the closest free-tier region. Verified free-tier regions:
     - `europe-west` (Europe — default, good for EU users)
     - `us-east1` (US East — good for NA users)
     - `us-central` (US Central — Kansas City, alternative NA)
4. Click **Create project**.

**After creation:** the URL will be `https://app.northflank.com/a/<your-account>/oc-proxy` — the `oc-proxy` segment is the project slug, used as `NORTHFLANK_PROJECT_NAME` in API calls.

### Step A3. Create a deployment service (Path A: external image)

1. Inside the project page, click **+ Add service** → **Deployment service**.
2. In the **Create deployment service** form, fill in:
   - **Service name:** `oc-proxy`
   - **Source:** select **External image**
   - **Image path:** paste the full registry path including tag:
     ```
     ghcr.io/<your-github-user>/oc-proxy:2a41370e4ee1
     ```
   - **Credentials:** if the image is private, pick an existing saved credential or click **+ Add new credential** (see Step A6 below for the credential setup).
   - **Billing plan:** select `nf-compute-20` (0.2 vCPU / 0.5 GB RAM). This is the smallest free-tier plan and fits oc-proxy's footprint.
   - **Region:** inherits from the project; can override per-service if needed.
3. Under **Advanced → Ports**, click **+ Add port**:
   - **Port ID:** `p1`
   - **Port name:** `web`
   - **Internal port:** `7860` (matches `EXPOSE 7860` in the Dockerfile and `$PORT` default in `server.js`)
   - **Public:** ✅ **checked** (this gives you a public HTTPS URL)
   - **Protocol:** HTTP
   - **Scheme:** auto (Northflank provisions TLS automatically)
4. Under **Advanced → Resources**, leave **instances: 1** (free tier allows 1; multi-instance needs paid plans).
5. Click **Create service**.

**Expected result:** the service goes into `DEPLOYING` state, pulls your image, then transitions to `RUNNING` within 30–90 seconds. If the public port was created, you'll see a URL like:

```
https://oc-proxy--oc-proxy--<your-account-slug>.code.run
```

(this is the value the API returns as `ports[0].publicDomain` and what `deploy-oc-proxy-northflank.sh` step 7 extracts).

### Step A4. Set runtime secrets (GATEWAY_API_KEY + deadlines)

**Two ways to do this:**

**Way 1 — Inline environment variables (quick but per-service):**

1. In the service page, click the **Environment** tab.
2. Click **+ Add variable**.
3. Add three variables:
   - `GATEWAY_API_KEY` = `oc_sk_<your-generated-hex>` (mark as **Secret** so the value is masked after save)
   - `SOFT_DEADLINE_MS` = `300000`
   - `ABSOLUTE_DEADLINE_MS` = `330000`
4. Click **Save changes**.
5. The service auto-restarts to pick up the new env vars.

**Way 2 — Secret group (recommended — reusable across services):**

This is what `deploy-oc-proxy-northflank.sh` step 6 does via the API.

1. From the project menu (left sidebar), click **Secrets**.
2. Click **+ New secret group**.
3. **Name:** `oc-proxy-secrets`
4. **Description:** `oc-proxy runtime secrets`
5. In the variables section, add three entries (key/value pairs — Northflank also accepts JSON or `.env` import):
   - `GATEWAY_API_KEY` = `oc_sk_<your-generated-hex>` (type: secret)
   - `SOFT_DEADLINE_MS` = `300000` (type: plain)
   - `ABSOLUTE_DEADLINE_MS` = `330000` (type: plain)
6. Click **Save secret group**.
7. Go back to your **oc-proxy** service → **Environment** tab → **+ Link secret group** → select `oc-proxy-secrets` → **Link type: Environment variables** → **Save**.
8. Click **Restart** to redeploy with the linked secrets.

**Critical security note:** without `GATEWAY_API_KEY`, oc-proxy is fully open. The upstream README explicitly warns: *"Don't expose publicly without GATEWAY_API_KEY."* The contract test P4 verifies this (no key → 401, with key → 200).

### Step A5. Verify the deployment is live

After the service shows `RUNNING` (visible on the service overview page):

```bash
# Replace with your actual public URL
BASE="https://oc-proxy--oc-proxy--<your-account-slug>.code.run"

# Health check
curl -s "$BASE/api/health" | head -5
# Expected: 200 OK, JSON response with status: "ok"

# Models list
curl -s "$BASE/v1/models" | python3 -m json.tool | head -30
# Expected: 200 OK, "data" array with ~22 model IDs including
# glm-5.3-flash-free, deepseek-v4.1-flash-free, mimo-v2.6-flash-free, etc.

# Auth check (should FAIL without key — proves the gate is enforced)
curl -s -o /dev/null -w '%{http_code}\n' \
  -X POST "$BASE/v1/chat/completions" \
  -H "Content-Type: application/json" \
  -d '{"model":"glm-5.3-flash-free","messages":[{"role":"user","content":"hi"}]}'
# Expected: 401

# Auth check WITH key (should return a chat response or 429 — both prove the
# fingerprint is accepted; 403 would mean fingerprint rejected)
curl -s -X POST "$BASE/v1/chat/completions" \
  -H "Authorization: Bearer oc_sk_<your-key>" \
  -H "Content-Type: application/json" \
  -d '{"model":"glm-5.3-flash-free","messages":[{"role":"user","content":"hi"}]}' \
  | python3 -m json.tool | head -20
# Expected: 200 with chat completion, OR 429 FreeUsageLimitError (both PASS)
```

If all four checks pass, the deployment is verified live.

### Step A6. (Optional) Add a saved credential for a private image

If your image is in a private registry (recommended):

1. From the project menu, click **Settings** → **Credentials** (or via the service form when picking credentials for an external image).
2. Click **+ Add credential**.
3. Fill in:
   - **Name:** `ghcr-oc-proxy`
   - **Type:** Docker registry
   - **Registry URL:** `ghcr.io`
   - **Username:** your GitHub username
   - **Password:** a GitHub PAT with `read:packages` scope
4. Click **Save credential**.
5. In Step A3.2 above, pick `ghcr-oc-proxy` as the credential for the image path.

---

## Path B — Deploy from a Git repository (alternative)

Use this path if you don't want to manage a Docker registry. Northflank builds the image for you using Kaniko.

### Step B1. Push the assembled Dockerfile to a GitHub repo

```bash
# From the stack root
cd oc-proxy/dist/oc-proxy-hf-space

# Initialize a fresh git repo (the dist/ folder is build output, not the stack repo)
git init -b main
git add -A
git -c user.name="stack-deploy" -c user.email="deploy@stack.local" \
    commit -m "oc-proxy Layer P (upstream pinned 2a41370e4ee1)"

# Create an empty repo on GitHub first (https://github.com/new), then push
git remote add origin https://github.com/<your-github-user>/oc-proxy-dist.git
git push -u origin main
```

**Repo visibility:** public is fine (the Dockerfile embeds no secrets — they go into Northflank's secret group at runtime). Private also works; Northflank supports GitHub App integration for private repos.

### Step B2. Log in to Northflank and create a project

(Same as Step A2 — name it `oc-proxy`, pick a free-tier region like `europe-west`.)

### Step B3. Connect your GitHub account to Northflank (private repos only)

For **private** repos only; skip to B4 if your repo is public.

1. In Northflank, go to **Account settings** → **Source providers**.
2. Click **Connect GitHub**.
3. Authorize the Northflank GitHub App.
4. Grant access to the specific repo (`oc-proxy-dist`) or to all repos in your account.

For **public** repos, you can paste the URL directly in B4 — no connection needed.

### Step B4. Create a combined build+deployment service (Path B: Git build)

1. Inside the project page, click **+ Add service** → **Combined service** (this is Northflank's term for a service that builds from Git and deploys the built image; the API endpoint is `/services/deployment` with a `build` block — see `deploy-oc-proxy-northflank.sh` step 5).
2. In the form, fill in:
   - **Service name:** `oc-proxy`
   - **Source:** select **Git repository**
   - **Repository URL:** `https://github.com/<your-github-user>/oc-proxy-dist`
     - If the repo is private, pick it from the connected GitHub App's dropdown.
   - **Branch:** `main`
3. Under **Build settings**:
   - **Build engine:** `Kaniko` (default; Buildkit is also available)
   - **Dockerfile path:** `/Dockerfile` (the file is at the repo root because `make-hf-space.sh` puts it there)
   - **Work directory:** `/`
   - **Build plan:** `nf-compute-20` (smallest free-tier build plan)
4. Under **Deployment settings**:
   - **Deployment plan:** `nf-compute-20`
   - **Instances:** 1
5. Under **Ports**, add the same port as Step A3.3:
   - **Port ID:** `p1`, **Name:** `web`, **Internal port:** `7860`, **Public:** ✅, **Protocol:** HTTP, **Scheme:** auto
6. Click **Create service**.

**Expected behavior:** Northflank clones the repo, runs `kaniko build` against `/Dockerfile`, pushes the built image to its internal registry, then deploys it. Build time: 2–4 minutes (Kaniko cold start + Node base image pull + npm-free install — oc-proxy has zero deps so the build is fast). The service transitions through `BUILDING` → `DEPLOYING` → `RUNNING`.

### Step B5. Set runtime secrets

(Same as Step A4 — either inline env vars or a linked secret group. Recommended: secret group `oc-proxy-secrets` with `GATEWAY_API_KEY`, `SOFT_DEADLINE_MS`, `ABSOLUTE_DEADLINE_MS`.)

### Step B6. Verify the deployment

(Same as Step A5.)

---

## Common Steps (both Path A and Path B)

### Step C1. Configure health checks (recommended)

Northflank uses health checks to decide if a service is `HEALTHY`. Without one, the status is `RUNNING` but not `HEALTHY`, which affects auto-restart behavior.

1. In the service page, click the **Health checks** tab.
2. Click **+ Add health check**.
3. Configure:
   - **Type:** HTTP
   - **Port:** `7860` (the internal port you exposed)
   - **Path:** `/api/health`
   - **Interval:** `30s`
   - **Timeout:** `5s`
   - **Healthy threshold:** `2` (consecutive successes)
   - **Unhealthy threshold:** `3` (consecutive failures)
4. Click **Save**.

oc-proxy's `/api/health` endpoint returns `200 {"status":"ok",...}` when the upstream fingerprint is loaded. If Northflank sees this pass twice, the service flips to `HEALTHY`.

### Step C2. (Optional) Configure auto-restart on failure

1. In the service page, click the **Settings** tab → **Restart policy**.
2. Set:
   - **Restart on failure:** ✅
   - **Max restarts:** `3` per 10-minute window
   - **Back-off:** `exponential` (5s, 10s, 20s)

This protects against the upstream rate-limit storm pattern documented in `README-STACK.md` (429 `FreeUsageLimitError` is routine under load).

### Step C3. Wire the live URL into Layer B (`opencode.json`)

The `deploy-oc-proxy-northflank.sh` script does this automatically at step 8 — but if you deployed manually via the UI, you need to update Layer B by hand:

1. Note the public URL from the Northflank service overview page (e.g., `https://oc-proxy--oc-proxy--<your-account-slug>.code.run`).
2. Open `config/opencode.json` in your editor.
3. Find the `oc-proxy-northflank` provider (added by `update-layer-b-rotation.py` — see prior session).
4. Replace the placeholder `baseURL`:
   ```json
   "oc-proxy-northflank": {
     "name": "OpenCode Zen Free (via oc-proxy Northflank — PRIMARY)",
     "package": "@opencode/ai/providers/openai-compatible",
     "settings": {
       "baseURL": "https://oc-proxy--oc-proxy--<your-account-slug>.code.run/v1",
       "apiKey": "{env:OC_PROXY_NF_KEY}"
     },
     ...
   }
   ```
   (note the `/v1` suffix — oc-proxy's routes are at `/v1/chat/completions`, `/v1/models`, etc.)
5. Flip the `_layerP.live` flag:
   ```json
   "_layerP": {
     "priority": 1,
     "deployScript": "oc-proxy/deploy-oc-proxy-northflank.sh",
     "envVar": "OC_PROXY_NF_KEY",
     "live": true,        // <-- was false
     "notes": "..."
   }
   ```
6. Validate the JSON:
   ```bash
   python3 -c "import json; json.load(open('config/opencode.json')); print('valid')"
   ```
7. Set the env var in your shell:
   ```bash
   export OC_PROXY_NF_KEY='oc_sk_<your-key>'
   ```

The reason the placeholder uses `.invalid` TLD (RFC 2606 reserved) is so `D_thin` reconcile never sees a ghost model — the slot exists in the file but no model resolves until you flip `live: true` and set the real URL.

### Step C4. End-to-end test through Layer B

```bash
# Set the env var so opencode can read it
export OC_PROXY_NF_KEY='oc_sk_<your-key>'

# Test the model directly via the OpenAI-compatible endpoint
curl -s -X POST "https://oc-proxy--oc-proxy--<your-account-slug>.code.run/v1/chat/completions" \
  -H "Authorization: Bearer $OC_PROXY_NF_KEY" \
  -H "Content-Type: application/json" \
  -d '{
    "model": "glm-5.3-flash-free",
    "messages": [{"role": "user", "content": "What is 2+2?"}]
  }' | python3 -m json.tool

# Or via the example shipped with the stack
cd /home/z/my-project/download/opencode-unlimited-models-final
bun run example:oc-agent  # if you have bun; node also works
```

### Step C5. Test the full off-box loop (Layer W → Layer P)

The strategic compose lives in `examples/index.oc-proxy-agent.ts`. It does:
1. Layer W: SearXNG → Camofox → CloakBrowser fetches web research
2. Layer P: the hosted oc-proxy gateway answers grounded questions

```bash
# Requires Layer W running locally (or pointed at a Layer W host)
# See README-STACK.md for Layer W bootstrap if not already running.
LAYER_P_BASE_URL="https://oc-proxy--oc-proxy--<your-account-slug>.code.run/v1" \
LAYER_P_API_KEY="$OC_PROXY_NF_KEY" \
bun run example:oc-proxy-agent
```

---

## Troubleshooting

### Service stuck in `BUILDING` (Path B)

- Check the **Build logs** tab. Kaniko errors usually mean the Dockerfile path is wrong.
- Confirm `Dockerfile` is at the repo root (not in a subdirectory). If it's at `/docker/Dockerfile`, change **Dockerfile path** to `/docker/Dockerfile` in the service settings.
- Verify the upstream pin still resolves: `git -C oc-proxy/upstream rev-parse HEAD` should return `2a41370e4ee121796bdbf65a2efeae99e80b58d1`. If not, run `OC_PROXY_REF=2a41370e4ee121796bdbf65a2efeae99e80b58d1 bash oc-proxy/install-oc-proxy.sh`.

### Service `RUNNING` but `https://....code.run` returns 502

- The port isn't public. Re-check Step A3.3 / B4.5: **Public** must be checked.
- The internal port doesn't match what `server.js` listens on. `server.js` defaults to `process.env.PORT || 7860`. Northflank automatically injects `PORT` env var matching the first exposed port — if you exposed port 7860, `PORT=7860` is set automatically. If you exposed a different port, you need to either set `PORT` env var manually OR change the Dockerfile's `EXPOSE` and the service port to match.

### `401` even with the key

- The `GATEWAY_API_KEY` env var wasn't picked up — restart the service.
- You're using `Authorization: Bearer oc_sk_...` but the value doesn't match. Northflank's secret group UI masks the value after save; if you mis-typed, delete and re-add.

### `403 FreeTierError` (fingerprint rejected)

- This is the **bad** case. It means upstream changed the fingerprint contract and the pinned oc-proxy version (`2a41370e4ee1`) no longer matches. The contract test P3 distinguishes:
  - `200` → fingerprint accepted
  - `429 FreeUsageLimitError` → fingerprint accepted, quota hit (still PASS)
  - `403 FreeTierError` → fingerprint **rejected** (FAIL)
- Mitigation: pin a newer OC_PROXY_REF. Check the upstream repo (https://github.com/MarkDev11/oc-proxy) for a newer commit that updates the fingerprint, then update `OC_PROXY_REF_DEFAULT` in both `deploy-oc-proxy-hf.sh` and `deploy-oc-proxy-northflank.sh`.

### `429 FreeUsageLimitError` (quota hit)

- This is **expected** under load and counts as PASS (fingerprint accepted, just rate-limited).
- Mitigation: enable `PROXY_FALLBACK=1` and set `PROXY_POOL_URL` to a jsDelivr-hosted proxy pool (see upstream README for the format). The fallback is automatic.
- Or: fail over to the Render fallback provider (priority 2 in the rotation).

### Health check failing

- Verify `/api/health` returns 200: `curl -v https://<your-url>/api/health`. Should return `{"status":"ok","upstream":"https://opencode.ai","models":22,...}`.
- If it returns 502 or hangs, the service didn't finish booting. Check the **Logs** tab — `server.js` prints `oc-proxy listening on :7860` when ready.

### Free-tier quota errors (HTTP 402)

- Northflank Sandbox is hard-capped at 2 services per account. If you already have 2 services, you need to delete one before creating oc-proxy.
- If you hit the $20/mo resource cap, the service will be throttled or paused. `nf-compute-20` (0.2 vCPU / 0.5 GB) running 24/7 burns ~$7/mo, so a single oc-proxy instance is well within budget.

### Connection latency from APAC

- Northflank's free-tier regions are `europe-west`, `us-east1`, `us-central`. None are in APAC.
- RTT Manila → europe-west ≈ 280 ms; Manila → us-east1 ≈ 220 ms; Manila → us-central ≈ 200 ms.
- For APAC agents, prefer `us-central` (closest geographically). For EU agents, `europe-west`. For NA agents, either US region.
- If latency is unacceptable, the Oracle + Coolify off-box path (priority 3 in the rotation, see `download/free-hf-vercel-alternatives-top5.md`) lets you pick any region with an Oracle Always Free VM, including `ap-tokyo-1` or `ap-singapore-1`.

---

## Mapping: manual UI steps ↔ script steps

| Manual step (this guide) | `deploy-oc-proxy-northflank.sh` step | API endpoint |
|---|---|---|
| A1 Build & push image | (out of scope — local) | (docker push) |
| A2 Create project | Step 4 (locate-or-create project) | `POST /v1/projects` |
| A3 Create deployment service (external image) | Step 5 (create deployment service — external path) | `POST /v1/projects/{pid}/services/deployment` |
| B4 Create combined service (Git build) | Step 5 (create deployment service — git path) | `POST /v1/projects/{pid}/services/deployment` |
| A4/B5 Set secrets (secret group + link) | Step 6 (set GATEWAY_API_KEY + deadline vars) | `POST /v1/projects/{pid}/secrets`, `POST /v1/projects/{pid}/secrets/{sid}/variable/{key}`, `POST /v1/projects/{pid}/services/{sid}/secrets/{sid}/link` |
| A5 Verify live | Step 7 (poll + live-validate) | `GET /v1/projects/{pid}/services/{sid}`, then HTTP probes |
| C1 Health check | (not automated — set in UI) | `POST /v1/projects/{pid}/services/{sid}/health-checks` |
| C3 Layer B wiring | Step 8 (auto-apply at RUNNING gate) | (local file write) |

---

## Verification checklist (final)

Run this before declaring the deployment done:

```bash
BASE="https://oc-proxy--oc-proxy--<your-account-slug>.code.run"
KEY="oc_sk_<your-key>"

# 1. Service RUNNING + HEALTHY in Northflank UI
#    (check the service overview page; both badges should be green)

# 2. Public URL reachable
curl -sf -o /dev/null "$BASE/api/health" && echo "✓ health OK" || echo "✗ health FAIL"

# 3. Models list returns 22+ entries
COUNT=$(curl -sf "$BASE/v1/models" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)["data"]))')
[[ "$COUNT" -ge 20 ]] && echo "✓ models OK ($COUNT)" || echo "✗ models FAIL ($COUNT)"

# 4. Auth gate enforced (401 without key)
CODE=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/v1/chat/completions" \
  -H "Content-Type: application/json" \
  -d '{"model":"glm-5.3-flash-free","messages":[{"role":"user","content":"hi"}]}')
[[ "$CODE" == "401" ]] && echo "✓ auth gate OK" || echo "✗ auth gate FAIL ($CODE)"

# 5. Auth gate opens with key (200 or 429 = PASS; 403 = FAIL)
CODE=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/v1/chat/completions" \
  -H "Authorization: Bearer $KEY" -H "Content-Type: application/json" \
  -d '{"model":"glm-5.3-flash-free","messages":[{"role":"user","content":"hi"}]}')
[[ "$CODE" == "200" || "$CODE" == "429" ]] && echo "✓ fingerprint OK ($CODE)" || echo "✗ fingerprint FAIL ($CODE)"

# 6. Layer B wiring (run from the stack root)
cd /home/z/my-project/download/opencode-unlimited-models-final
python3 -c "
import json
cfg = json.load(open('config/opencode.json'))
p = cfg['providers'].get('oc-proxy-northflank', {})
url = p.get('settings', {}).get('baseURL', '')
live = p.get('_layerP', {}).get('live', False)
print(f'  baseURL: {url}')
print(f'  live:    {live}')
assert not url.endswith('.invalid/v1'), 'baseURL still placeholder — run update-layer-b-rotation.py with live URL'
assert live, '_layerP.live is False — flip to True after deploy'
print('✓ Layer B OK')
"

# 7. OC_PROXY_NF_KEY env var set
[[ -n "$OC_PROXY_NF_KEY" ]] && echo "✓ env var OK" || echo "✗ env var FAIL — export OC_PROXY_NF_KEY"
```

All 7 checks should print ✓. If any fails, see Troubleshooting above.

---

## Sources (verified 2026-11-17)

- https://northflank.com/pricing — Sandbox tier (2 services, $20/mo resources, no card, always-on)
- https://northflank.com/docs/v1/api/use-the-api — API endpoints for project / service / secrets
- https://northflank.com/docs/v1/application/run/run-an-image-from-a-container-registry — external image deploy flow
- https://northflank.com/docs/v1/application/secure/manage-secret-groups — secret groups + linking
- Cloud-provider plan pages (`nf-compute-20` = 0.2 vCPU / 0.5 GB) — northflank.com cloud-providers listing
- Region list: `europe-west`, `us-east1`, `us-central` — northflank.com regions
- Companion: `download/free-hf-vercel-alternatives-top5.md` — why Northflank is the primary in the three-provider rotation
- Companion: `oc-proxy/deploy-oc-proxy-northflank.sh` — automated version of this guide
- Companion: `oc-proxy/README-STACK.md` — Layer P overview, contract test details
