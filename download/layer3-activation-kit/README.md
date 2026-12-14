# Layer-3 Activation Kit — ClawCloud SG + GCP e2-micro + Cloudflare Workers

Built 2026-12-13 per the top-5 research verdict. Current stack stays untouched:
**Northflank PRIMARY + Render FALLBACK are live and gated.** This kit adds the
third layer (ClawCloud, fastest) and two further hedges (GCP = durable real VM,
Workers = biggest free quota), plus everything pre-verified so the manual parts
are the minimum possible.

## What is done vs what needs the user

| Track | Done here (verified) | User's part |
|---|---|---|
| **ClawCloud SG** | Dist repo public + byte-identical `server.js`; PORT env injection OK; Dockerfile zero-build; env contract + gates + failure modes pre-analyzed → [`clawcloud/PREFLIGHT.md`](clawcloud/PREFLIGHT.md) | OAuth signup (GitHub ≥180 d) → SG app from repo → port 7860 → env PUT+GET → keep-alive cron → PE9 gates (~15 min) |
| **GCP e2-micro** | Idempotent provision script + VM bootstrap (systemd, dedicated user, IAP-only SSH, outbound-only cloudflared) → [`gcp-e2micro/`](gcp-e2micro/README.md) | gcloud auth + CF tunnel token + run `create-vm.sh` + wire hostname + $1 budget (~20 min) |
| **Workers port** | Full port written + **43/43 automated checks passed** (offline SSE pipeline + live gates) → [`cf-oc-proxy-worker/`](cf-oc-proxy-worker/DEPLOY.md) | `wrangler login` → `secret put` → `deploy` (~5 min) |

## Contract (identical across all layers)

- `/api/health` → 200 `status:ok` `provider:opencode`
- `/v1/models` → 200, `*-free` ids, **keyless** (RR18)
- `POST /v1/chat/completions` → no key **401**, with key **200/429** `FreeUsageLimitError`, never 403
- `/api/stats` + dashboard at `/`
- Same `GATEWAY_API_KEY` as NF secret group `oc-proxy-secrets` / Render env-vars
- Same pinned upstream: MarkDev11/oc-proxy `2a41370e`

## Suggested order

1. **ClawCloud first** — zero card, SG latency, runbook + preflight ready; the
   PE-series in `escape-hatch-runbooks.md` §1 is the full procedure.
2. **Workers** — cheapest to activate (5 min, no card); do it while the
   ClawCloud app bakes. If the 10 ms CPU ceiling ever bites, the GCP VM absorbs it.
3. **GCP e2-micro** — the durable VM; activate when a real box is wanted
   (~$3.65/mo external-IPv4 truth, see README; alert on day one).

## Failure-safety rules (carried over from the escape-hatch runbooks)

- Never expose oc-proxy publicly without `GATEWAY_API_KEY`.
- Verify env vars via **GET after PUT** on every new platform — NF and Render
  both silently dropped create-time envVars once.
- ClawCloud: monthly keep-alive is mandatory (account cleanup risk).
- GCP: budget alarm $1 on day one; free tier = ONE e2-micro, 30 GB std disk.
- Workers: 100k req/day hard reset at 00:00 UTC — it is a hedge, not a primary.

## Test entry points

- **Any layer, one command:** `bash scripts/layer3-kit/run-gates.sh <BASE_URL> [layer]`
  (auto-picks a live `*-free` model id — upstream catalog rotates, muse-spark
  retired 2026-12-14 — and auto-resolves the layer key from
  `scripts/v15-host-verify/logs-live/live-config.json`; keys are never printed)
- Worker port: `node scripts/layer3-kit/test-worker.mjs` (43 checks, zero quota)
- ClawCloud/GCP: curl one-liners in the two README/PREFLIGHT files above
