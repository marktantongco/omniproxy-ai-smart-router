# Layer P Runbook — oc-proxy on Render (FALLBACK, LIVE)

**Status:** DEPLOYED AND LIVE — 2026-11-22
**Provider:** Render Free Web Service (priority 2 fallback in the three-provider rotation)
**Public URL:** https://oc-proxy.onrender.com
**API base:** https://oc-proxy.onrender.com/v1
**Service ID:** `srv-dc189mjl550s73doem3g` (region oregon, plan free, ownerId `tea-dc18633l550s73do2ugg`)
**Deploy ID:** `dep-dc18bhrl550s73dolg50` (status live, trigger api, finished 2026-11-22T06:04:09Z)
**Upstream pin:** `2a41370e4ee121796bdbf65a2efeae99e80b58d1` (byte-exact, same as Northflank primary)
**Source repo (Path B):** https://github.com/Imarkytanky/oc-proxy-northflank-dist (content is platform-agnostic — same SHA as the NF deploy)

This runbook started as the pre-execution guide (RR1-RR10 predicted from docs) and was converted to a post-execution record after the first live deploy on 2026-11-22. The live run CONFIRMED RR1-RR10 and discovered seven additional rulings (RR11-RR17), all patched into `oc-proxy/deploy-oc-proxy-render.sh` inline — mirroring how `layer-p-northflank-runbook.md` recorded R1-R10.

---

## Live deployment record (ledger, 2026-11-22)

| Field | Value |
|---|---|
| Workspace | "My Workspace" (`tea-dc18633l550s73do2ugg`, type team, imarkytanky@gmail.com) |
| Service | `oc-proxy` (`srv-dc189mjl550s73doem3g`), type web_service, env docker |
| Region / plan | oregon / free (build plan starter) |
| Source repo (Path B) | `https://github.com/Imarkytanky/oc-proxy-northflank-dist` @ main, autoDeploy yes |
| Initial deploy | `dep-dc189mrl550s73doen0g` — went live 06:00:18Z WITHOUT env vars (RR12: create-time envVars silently dropped), later deactivated |
| Final deploy | `dep-dc18bhrl550s73dolg50` — triggered via API after PUT env-vars, live 06:04:09Z (59 s build) |
| Env vars | GATEWAY_API_KEY + SOFT_DEADLINE_MS=300000 + ABSOLUTE_DEADLINE_MS=330000 (set via PUT /env-vars, verified via GET) |
| Public URL | `https://oc-proxy.onrender.com` (reserved at create time — RR4 confirmed live) |

### Live validation evidence (fresh, 2026-11-22)

| Check | Command | Expected | Actual | Verdict |
|---|---|---|---|---|
| V8 health | `GET /api/health` | 200 | 200, `status: ok` | PASS |
| V9 models | `GET /v1/models` w/ key | 200, ≥15 ids | 200, **22 ids** | PASS |
| V10 auth gate | `POST /v1/chat/completions` no key | 401 | 401 `invalid api key` | PASS |
| V11 contract | `POST /v1/chat/completions` w/ key | 200 or 429 (not 403) | 429 `FreeUsageLimitError` | PASS |

V11's 429 is the contract-test P3 PASS case: fingerprint accepted by upstream, free quota exhausted. A 403 `FreeTierError` would mean fingerprint REJECTED — that never happened. Same verdict as Northflank V4.

### Live model catalog (22 ids)

`deepseek-v4.1-flash-free`, `mimo-v2.6-flash-free`, `longcat-2.5-free` (+ `oc/`-prefixed aliases) are live. Layer B's `oc-proxy-render` provider exposes these three. Consistent with the upstream rotation noted in the Northflank runbook (`glm-5.3-flash-free` deprecated → 410 upstream).

### Additional rulings discovered live (RR11-RR17 — now in the script)

| # | Discovery | Script fix |
|---|---|---|
| RR11 | POST /v1/services requires `ownerId` (workspace UUID); HTTP 400 "ownerID is a required field" otherwise | GET /v1/owners lookup added; `ownerId` in both Path A and B payloads |
| RR12 | `serviceDetails.envVars` in POST body silently dropped (201 returned, GET /env-vars = []) | PUT /v1/services/{id}/env-vars after create (mirrors Northflank R6) |
| RR13 | Name collision returns HTTP 400 body `name: (X) already in use` (not 422) | 400-with-already-in-use recovery branch added |
| RR14 | GET /v1/services wraps entries as `{cursor, service}`; GET /v1/services/{id} is flat | lookups use `s.get('service', s)` (both shapes) |
| RR15 | `clearCache` valid values are snake_case: `clear` / `do_not_clear` | fixed from `do-not-clear` |
| RR16 | GET /env-vars wraps entries as `{envVar: {key, value}, cursor}` | lookup uses `e.get('envVar', e)` |
| RR17 | GET /deploys wraps entries as `{deploy: {...}, cursor}`; `createdAt` camelCase | poll parser unwraps + sorts by createdAt desc |
| RR18 | **`/v1/models` is KEYLESS by upstream design** (pinned source `api/v1/models.js` has no `checkAuth`; only `api/v1/chat/completions.js:125` gates auth). Catalog is public; earlier "auth gate enforced (401 without key)" claims refer to POST only | none — document the distinction (v15.1.0 live-verify, 2026-11-25) |

### How to operate the deployment

```bash
export OC_PROXY_RDR_KEY='oc_sk_…'   # the GATEWAY_API_KEY set via PUT env-vars
export OC_PROXY_RDR_BASE='https://oc-proxy.onrender.com/v1'

# Smoke test
curl -s "$OC_PROXY_RDR_BASE/v1/models" -H "Authorization: Bearer $OC_PROXY_RDR_KEY" | python3 -m json.tool | head -20
```

**Keep-warm (critical — 15-min sleep rule):** add a 5-min ping to `$BASE/api/health` (UptimeRobot monitor or crontab). 744 h/month real usage vs 750 h cap.

**Rotate credentials** (both were shared in chat during the live run):
1. Render API key: https://render.com/u/settings#api-keys → regenerate
2. GATEWAY_API_KEY: PUT new value to `/v1/services/srv-dc189mjl550s73doem3g/env-vars`, then POST `/deploys` with `{"clearCache":"do_not_clear"}` (RR15), then update `OC_PROXY_RDR_KEY` everywhere

---

Per the top-5 research (`docs/free-hf-vercel-alternatives-top5.md`, claim A2 @ 0.88 confidence):

| Property | Value | Source |
|---|---|---|
| Free instance hours | 750 h / workspace / month | render.com/docs/free, snapdeploy 28 Sep 2026 |
| Free bandwidth | **5 GB / month** (down from 100 GB pre Apr 2026) | render.com/pricing, snapdeploy 3 Apr 2026 |
| RAM / CPU on free | 512 MB / 0.1 CPU | render.com/docs/free |
| Sleep rule | **15 min inactivity** (tightest in the top-5) | render.com/docs/free |
| Docker support | First-class — image OR git-repo build | render.com/docs/docker |
| WebSockets / SSE | Yes (survives spin-down/spin-up cycle) | render.com/docs/websockets |
| Card required | No | render.com/docs/free |
| Custom domain | Paid only (free gets `<name>.onrender.com` with auto-TLS) | render.com/docs/custom-domains |
| Region | oregon, ohio, frankfurt, singapore | render.com/docs/regions |
| Build minutes | 100 GB-min/month free | render.com/docs/builds |

The 15-min sleep is the reason Render is **fallback, not primary**: an unwarmed gateway pays a ~60-s cold-start penalty on the first request. The 5-min keep-warm cron (see §keep-warm) eliminates this cost and stays inside the 750 h/month quota (744 h real usage + 6 h slack).

---

## Two deploy paths (both supported by the script)

### Path A — external Docker image (preferred for reproducibility)

1. Build & push the assembled Dockerfile to a registry:
   ```bash
   cd oc-proxy/dist/oc-proxy-hf-space
   docker build -t ghcr.io/<you>/oc-proxy:${OC_PROXY_REF:0:12} .
   docker push ghcr.io/<you>/oc-proxy:${OC_PROXY_REF:0:12}
   ```
2. Deploy:
   ```bash
   RENDER_API_KEY=rnd_xxx \
   RENDER_IMAGE_PATH=ghcr.io/<you>/oc-proxy:${OC_PROXY_REF:0:12} \
   bash oc-proxy/deploy-oc-proxy-render.sh
   ```

Render pulls the image on each deploy; you control the SHA via the image tag. Use this path when you want deploy-time reproducibility identical to the Northflank primary.

### Path B — Git-backed build (preferred for iteration)

1. Assemble dist locally:
   ```bash
   bash oc-proxy/make-hf-space.sh --check
   ```
2. Push dist contents to a GitHub repo:
   ```bash
   cd oc-proxy/dist/oc-proxy-hf-space
   git init && git add . && git commit -m "oc-proxy dist @ ${OC_PROXY_REF:0:12}"
   git branch -M main
   git remote add origin https://github.com/<you>/oc-proxy-render-dist.git
   git push -u origin main
   ```
3. Deploy:
   ```bash
   RENDER_API_KEY=rnd_xxx \
   RENDER_GIT_REPO=https://github.com/<you>/oc-proxy-render-dist \
   RENDER_GIT_BRANCH=main \
   bash oc-proxy/deploy-oc-proxy-render.sh
   ```

Render's `autoDeploy: "yes"` (the script's default for Path B) triggers a redeploy on every push to `main`. Use this path when iterating on the adapter; otherwise prefer Path A.

---

## Render API rulings ledger (RR1-RR10)

These are the deviations from the obvious "copy Northflank script and rename" path that were discovered while writing `deploy-oc-proxy-render.sh`. Each ruling adjusts one step of the pipeline.

| # | Naive assumption | Render's actual behavior | Ruling applied in script |
|---|---|---|---|
| RR1 | `GET /v1/user` returns identity | No `/user` endpoint; identity is implicit in the API key | Step 4 verifies key with `GET /v1/services` smoke test (200 = ok) |
| RR2 | Set secrets via a secret-group abstraction (like Northflank) | Render has NO secret groups; env vars go directly in `serviceDetails.envVars` as a list of `{key,value}` | Step 5 inlines env vars at service creation; Step 6 verifies presence via `GET /v1/services/{id}` |
| RR3 | Free tier quota is per-service | Free tier quota is **workspace-wide** — 750 h/month and 5 GB/month shared across ALL free services in the workspace | Step 5 catches HTTP 402 ("workspace free quota exhausted") and points to the Oracle+Coolify off-box path as the next option |
| RR4 | Public URL appears only after deploy goes `live` | `serviceDetails.url` is reserved at `POST /v1/services` time (the `<name>.onrender.com` subdomain is reserved immediately) | Step 7 extracts URL from service detail before polling deploy status, not after |
| RR5 | Service has a `status: HEALTHY` field | No service-level health field; deploy status comes from `GET /v1/services/{id}/deploys[0].status` (one of `created`, `build_in_progress`, `live`, `build_failed`, `deactivated`, `canceled`) | Step 7 polls the deploys list, not the service object |
| RR6 | `POST /v1/services` is idempotent | Returns 422 on name collision (not 409) | Step 5 lists existing services first and matches by name; recovers from 422 by re-listing |
| RR7 | `instanceType: "free"` selects the free plan | Older API form, deprecated. The current form is `serviceDetails.plan: "free"` (lowercase) | Step 5 uses `plan: "free"` |
| RR8 | Free services stay running | Free services spin down after 15 min idle | Script emits a `crontab` line + UptimeRobot URL at the end of every successful run |
| RR9 | `autoDeploy` is a boolean | It's a string `"yes"` / `"no"` | Step 5 sets `"no"` for Path A (image) and `"yes"` for Path B (git) |
| RR10 | Custom domain is supported on free | Custom domain requires a paid plan; free gets `<name>.onrender.com` with auto-TLS | Script does not attempt custom-domain configuration; baseURL uses the `.onrender.com` subdomain |

**Pre-execution confidence:** high. RR1-RR10 are documented from Render's API reference (`api-docs.render.com`), the Free tier docs (`render.com/docs/free`), and corroborated by third-party audits (snapdeploy 28 Sep 2026, justinmckelvey.com/blog/is-render-free Sep 2026). Live execution may surface additional rulings (mirroring how the Northflank runbook recorded R1-R10 post-execution); the script's logging is designed to surface them in the `poll N` lines.

---

## Verification matrix (what `--check` validates vs what live run validates)

| Check | Command | When | Expected | Script step |
|---|---|---|---|---|
| V1 pin | `cat oc-proxy/upstream/.upstream-commit` | `--check` | matches `OC_PROXY_REF` byte-exact | step 1 |
| V2 dist | `make-hf-space.sh --check` | `--check` | 9/9 packaging assertions, `OC_PROXY_UPSTREAM_DIR=/app` wired | step 2 |
| V3 snippet | `python3` JSON round-trip | `--check` | `oc-proxy-render` provider merges cleanly into Layer B | step 3 |
| V4 auth | `GET /v1/services` HTTP code | live | 200 (workspace may be empty) | step 4 |
| V5 service | `POST /v1/services` HTTP code | live | 201 (or 422 with name collision recovery) | step 5 |
| V6 env vars | `GET /v1/services/{id}` env keys | live | `ABSOLUTE_DEADLINE_MS,GATEWAY_API_KEY,SOFT_DEADLINE_MS` | step 6 |
| V7 deploy | `GET /v1/services/{id}/deploys[0].status` | live (poll) | `live` within 10 min | step 7 |
| V8 health | `GET /api/health` HTTP code | live (gate) | 200 (with retry for cold-start) | step 8 |
| V9 models | `GET /v1/models` HTTP code | live (gate) | 200, ≥15 ids | step 8 |
| V10 auth | `POST /v1/chat/completions` no key HTTP code | live (gate) | 401 | step 8 |
| V11 contract | `POST /v1/chat/completions` with key HTTP code | live (gate) | 200 or 429 `FreeUsageLimitError` (PASS); 403 `FreeTierError` (FAIL) | manual smoke after step 8 |

V11 is the contract-test P3 PASS case (same as Northflank V4): 429 = fingerprint accepted by upstream, free quota exhausted; 403 would mean fingerprint rejected. This is the load-bearing claim from the top-5 research and should be re-verified when the live deploy first runs.

---

## keep-warm cron (critical for Render free tier)

Render's 15-min sleep rule means an unwarmed gateway pays a ~60-s cold start on the first agent request. Two keep-warm options, both cheap:

### Option 1 — UptimeRobot (no infra, recommended)

1. Sign up at https://uptimerobot.com (free tier: 50 monitors, 5-min interval)
2. Add monitor:
   - Type: HTTP(s)
   - URL: `https://oc-proxy.onrender.com/api/health`
   - Interval: 5 minutes
3. UptimeRobot pings every 5 min; Render's free instance never reaches the 15-min idle threshold.

### Option 2 — keep-warm.sh (shipped in the stack, v15.1.0)

The stack ships `oc-proxy/keep-warm.sh` — a self-contained crontab pinger
(no UptimeRobot account needed, works for any Layer P URL):

```bash
bash oc-proxy/keep-warm.sh --install https://oc-proxy.onrender.com 5
bash oc-proxy/keep-warm.sh --status        # crontab entry + last pings
bash oc-proxy/keep-warm.sh --remove        # uninstall
```

The install mode writes a `*/5 * * * *` self-calling crontab entry and logs
pings to `/tmp/oc-proxy-keep-warm.log`. Verified live 2026-11-25
(one-shot ping → `200 ok`). On the Oracle VM (off-box path) the same script
can warm the Render URL from Layer W's host.

### Option 3 — plain crontab (minimal, no script)

```bash
# crontab -e
*/5 * * * * curl -fsS --max-time 10 'https://oc-proxy.onrender.com/api/health' >/dev/null
```

If Layer W's host (the Oracle VM from the off-box path) is also running, the Layer W ping task is a natural fit:

```bash
# On the Oracle VM, in Layer W's scheduler:
curl -fsS --max-time 10 'https://oc-proxy.onrender.com/api/health' >/dev/null
```

### Quota math

- 5-min pings × 24/7 = 720 health checks/month
- Each health check is <1 second of compute
- 720 checks × ~0.5s = 0.1 instance-hours/month of ping traffic
- Total: 744 h/month real usage (24/7 oc-proxy traffic + pings) + 6 h slack = 750 h/month cap
- 5 GB bandwidth: comfortably inside (a /api/health response is ~20 bytes; /v1/models is ~2 KB)
- **Verdict:** keep-warm is free; no quota risk

---

## Cost model (free Render workspace)

| Item | Rate | 24/7 usage | % of 750 h cap | % of 5 GB cap |
|---|---|---|---|---|
| oc-proxy free instance | 1 h per hour of runtime | 744 h/mo (calendar month avg) | 99.2% | — |
| Inbound traffic (per /v1/chat/completions POST) | free | <10 MB/mo typical | — | 0.2% |
| Outbound traffic (per /v1/chat/completions SSE response) | metered against 5 GB | ~500 MB/mo typical | — | 10% |
| Build (redeploys) | 100 GB-min/mo free | <1 GB-min per build | — | — |
| **Headroom** | | | **0.8% slack** | **~90% slack** |

The 750 h/month cap is the binding constraint. With 744 h/month of always-on usage, you have 6 h of slack per month — enough for one deploy-related restart, but not enough for multiple simultaneous free services. If you need another free service in the same workspace, the math breaks; use a second Render workspace, or move to the Oracle+Coolify off-box path.

---

## Failover: how Render fits into the three-provider rotation

Layer B's `providerRotation` block (in `config/opencode.json`) defines:

```json
"providerRotation": {
  "strategy": "three-provider rotation (primary / fallback / off-box)",
  "threshold": 0.75,
  "primary": "oc-proxy-northflank",
  "fallback": "oc-proxy-render",
  "offBox": "oc-proxy-oracle",
  "failover": "If primary returns 5xx or timeout > 5s, Layer B consumers should fall through to the next provider by priority."
}
```

**Failover triggers** (any one):
- Northflank returns HTTP 5xx on `/v1/chat/completions`
- Northflank request times out > 5 s (soft deadline)
- Northflank's `/api/health` returns non-200 for > 60 s

When a trigger fires, Layer B consumers (the D_thin reconcile plugin, or the OpenCode SDK client) re-route the next request to `oc-proxy-render`. The 15-min sleep rule means the FIRST request after failover may pay a cold-start penalty (~60 s); subsequent requests are warm.

**Fail-back** is manual: when Northflank's health recovers, set the rotation's primary flag back. Layer B does not auto-fail-back (intentional — flapping between providers is worse than staying on a slower one).

---

## Security advisory (post-execution checklist)

After the first live run, complete these items:

1. **Rotate the `RENDER_API_KEY`** if it was shared in chat or in any commit message. Render → Dashboard → Account Settings → API Keys → Regenerate.
2. **Rotate the `GATEWAY_API_KEY`** (printed once by the script). Use `PUT /v1/services/{id}/env-vars` to PATCH a new value:
   ```bash
   NEW_KEY="oc_sk_$(openssl rand -hex 20)"
   curl -X PUT "https://api.render.com/v1/services/$SERVICE_ID/env-vars" \
     -H "Authorization: Bearer $RENDER_API_KEY" \
     -H "Content-Type: application/json" \
     -d "[{\"key\":\"GATEWAY_API_KEY\",\"value\":\"$NEW_KEY\"}]"
   # Trigger a redeploy to pick up the new env var
   curl -X POST "https://api.render.com/v1/services/$SERVICE_ID/deploys" \
     -H "Authorization: Bearer $RENDER_API_KEY" \
     -H "Content-Type: application/json" -d '{"clearCache":"do-not-clear"}'
   # Then update OC_PROXY_RDR_KEY wherever it's exported
   ```
3. **Restrict the API key scope** if Render adds fine-grained scopes (currently full-access only).
4. **Add an Inbound IP Rule** if you want to whitelist only known client IPs (Render free tier does not enforce this by default; the GATEWAY_API_KEY gate is the only auth layer).

---

## Troubleshooting (8 categories)

### T1 — `HTTP 401` on `GET /v1/services`
- **Cause:** invalid or expired `RENDER_API_KEY`.
- **Fix:** regenerate at https://render.com/u/settings#api-keys. Keys do not expire by default; if you set an expiry, regenerate before it lapses.

### T2 — `HTTP 422` on `POST /v1/services`
- **Cause:** service name collision (workspace-wide uniqueness).
- **Fix:** the script auto-recovers by re-listing and reusing the existing service. If it doesn't, manually delete the conflicting service at https://dashboard.render.com and rerun.

### T3 — `HTTP 402` on `POST /v1/services`
- **Cause:** workspace free quota exhausted (750 h or 5 GB bandwidth).
- **Fix:** wait for the calendar month to roll over (quota resets monthly); or delete an unused free service; or upgrade one service to a paid plan; or move this deployment to the Oracle+Coolify off-box path (no monthly quota).

### T4 — Deploy stuck at `build_in_progress` > 10 min
- **Cause:** Render build is slow on the free tier (lower build priority).
- **Fix:** check the build logs at `https://dashboard.render.com/web/$SERVICE_ID/logs`. Common cause: Dockerfile has a slow `npm install` step that exceeds the build minute quota. Pre-build the image locally and switch to Path A.

### T5 — Deploy went `live` but `/api/health` returns 5xx
- **Cause:** container crashed on startup; possibly a missing env var or wrong port.
- **Fix:** check the runtime logs in Render dashboard. Verify `GATEWAY_API_KEY`, `SOFT_DEADLINE_MS`, `ABSOLUTE_DEADLINE_MS` are all set. Verify the Dockerfile exposes port 7860 (the script's `port: 7860` must match).

### T6 — Deploy went `live` but `/v1/chat/completions` returns 403 `FreeTierError`
- **Cause:** upstream fingerprint rejected. This is the contract-test FAIL case.
- **Fix:** this should not happen — the upstream pin is identical to Northflank's. If it does, re-pin to the same SHA the Northflank primary uses (`OC_PROXY_REF=2a41370e4ee121796bdbf65a2efeae99e80b58d1`) and redeploy. If the 403 persists, the upstream itself may have changed its fingerprint policy; investigate upstream before further deploys.

### T7 — `/v1/models` returns 200 but with fewer ids than Northflank
- **Cause:** upstream model rotation (e.g., the `glm-5.3-flash-free` → `deepseek-v4.1-flash-free` deprecation that hit Northflank on 2026-11-18).
- **Fix:** not a failure — this is the upstream rotating models. Update Layer B's default model entry to the live replacement. The `*-free` suffix allowlist in oc-proxy handles rotation automatically; only docs/Layer B need updating.

### T8 — Cold-start latency > 60 s
- **Cause:** free instance was spun down (idle > 15 min); keep-warm cron failed or wasn't set up.
- **Fix:** verify the keep-warm cron is running (`crontab -l` on the Layer W host, or UptimeRobot monitor status). If running but Render still spins down (should not happen — 5-min pings are well inside the 15-min threshold), reduce the ping interval to 3 min.

---

## UI ↔ script ↔ API mapping (for operators who need to debug via Render dashboard)

| Operation | Render UI path | Script command | API call |
|---|---|---|---|
| Create service | New + → Web Service | `bash deploy-oc-proxy-render.sh` (no `--check`) | `POST /v1/services` |
| View service | Dashboard → `<service-name>` | (script reads back via `GET /v1/services/{id}`) | `GET /v1/services/{id}` |
| Update env vars | Service → Environment → Add/Modify | (script's step 6 for existing-service case) | `PUT /v1/services/{id}/env-vars` |
| Trigger redeploy | Service → Manual Deploy → Deploy Latest Commit | (script's step 5 for existing-service case) | `POST /v1/services/{id}/deploys` |
| View deploy logs | Service → Deploys → `<deploy-id>` → Logs | (script logs only status code) | `GET /v1/services/{id}/deploys/{deploy-id}` |
| Suspend service | Service → Settings → Suspend | (not in script) | `POST /v1/services/{id}/suspend` |
| Delete service | Service → Settings → Delete | (not in script — manual cleanup only) | `DELETE /v1/services/{id}` |
| Get API key | Account Settings → API Keys → Create | (script reads `RENDER_API_KEY` env var) | — |

---

## Next steps

| Priority | Provider | Status | Blocked on |
|---|---|---|---|
| 1 PRIMARY | Northflank | LIVE (see `layer-p-northflank-runbook.md`) | — |
| 2 FALLBACK | Render | **LIVE since 2026-11-22** (this runbook, ledger above) | — |
| 3 OFF-BOX | Oracle + Coolify | READY (script + runbook written) | OCI signup + first execution of `deploy-oc-proxy-oracle.sh` |

Post-live operational checklist (Render):
- ~~Update this runbook with the live URL, deploy ID, and any new API rulings discovered~~ DONE — RR11-RR17 ledger above; Layer B `oc-proxy-render._layerP.live` flipped to `true` with the real baseURL + 3 live models (see CHANGELOG 14.2.0)
- ~~Live-gateway re-verification on the v2 runtime~~ DONE 2026-11-25 — v15.1.0 §10 matrix: fingerprint still accepted (429 PASS), session-flow completion reached this gateway through opencode 2.3.2, upstream 429 surfaced into the session stream (see `docs/opencode-v2-migration-analysis.md` §10)
- **Keep-warm cron (still PENDING — user-side action, now one command):** run `bash oc-proxy/keep-warm.sh --install https://oc-proxy.onrender.com 5` (shipped v15.1.0; UptimeRobot also works — see §keep-warm for the quota math, 99.2% of the 750 h/mo cap). This is the operational difference between Render and the always-on providers; without it the free service sleeps after 15 idle minutes and the first request after a sleep pays a ~30-60 s cold-start penalty.
- Rotate `RENDER_API_KEY` and `GATEWAY_API_KEY` (both were shared in chat during the live run — see the security advisory).
