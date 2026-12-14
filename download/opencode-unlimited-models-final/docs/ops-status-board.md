# Ops Status Board — oc-proxy stack + OCI A1 hunt (updated 2026-12-14)

Single source of truth for resuming operations after any context reset or
sandbox recycle. If you are a fresh session reading this: everything below is
current; verify live layers with the watchdog commands in §3 before acting.

## 1. Live stack (the continuity that matters)

| Layer | Role | URL | State |
|---|---|---|---|
| Northflank | PRIMARY | `https://web--oc-proxy--kn9sfsrmdk4x.code.run` | 4/4 gates (2026-12-14), 20 keyless `*-free` models, no-key 401, keyed 429/200 |
| Render | FALLBACK | `https://oc-proxy.onrender.com` | 4/4 gates (2026-12-14), same contract |
| Cloudflare Workers | HEDGE (not deployed) | pending user `wrangler login`+deploy | port complete, 43/43 harness + workerd runtime-validated |
| ClawCloud SG | HEDGE (not created) | pending user OAuth signup | PREFLIGHT complete (`layer3-activation-kit/clawcloud/PREFLIGHT.md`) |
| GCP e2-micro | HEDGE (not created) | pending user project/billing | kit complete (`layer3-activation-kit/gcp-e2micro/`) |

- Client keys live in `scripts/v15-host-verify/logs-live/live-config.json`
  (providers `oc-proxy-northflank` / `oc-proxy-render` → `settings.apiKey`).
  Never print them; the gates runner reads them from disk.
- Upstream contract: `/api/health` 200 status:ok · `/v1/models` keyless all
  `*-free` (RR18) · chat completions no-key 401 / keyed 200-429 never 403 ·
  pinned upstream MarkDev11/oc-proxy `2a41370e`.
- Upstream catalog rotates (muse-spark retired 2026-12-14; per-model region
  flags exist — see DEPLOY.md note). Gates auto-pick live ids.

## 2. Scheduled jobs (cron tool)

| Job ID | Name | Schedule | Does |
|---|---|---|---|
| 570273 | oci-stage-a-capacity-retry | 02:00/10:00/22:00 +08 daily | Stage A launch retry; 3-branch reply template (success+IP+delete / one-line capacity / blocked-auth) |
| 573979 | layer-stack-watchdog | 09:20 +08 daily | gates both live layers + catalog drift snapshot; one-line OK template |

If a job is missing after a reset, recreate from the payloads in the cron tool
history; delete 570273 only when Stage A completes.

## 3. One-command health checks

```bash
bash scripts/layer3-kit/run-gates.sh https://web--oc-proxy--kn9sfsrmdk4x.code.run northflank
bash scripts/layer3-kit/run-gates.sh https://oc-proxy.onrender.com render
python3 scripts/layer3-kit/snapshot-catalog.py      # baseline: scripts/layer3-kit/catalog-snapshot.json
node scripts/layer3-kit/test-worker.mjs             # 43 checks, zero quota
```

## 4. OCI A1 return path (armed, waiting on PAYG)

- `scripts/stage-a-payg-relaunch.sh` — DRY_RUN-verified live 2026-12-14: cold
  bootstrap → tmpfs key (OR18) → IAM auth → OR27 exact-name limits probe.
  Auto-sizes 4 OCPU/24 GB when limits ≥4/≥24 appear; stays 2/12 on free
  tenancy. Override: `FORCE_SIZE=1 OCPU=4 MEMORY_GB=24`.
- Free-hours math: 4×730=2920 ≤ 3000 OCPU-h; 24×730=17520 ≤ 18000 GB-h → $0.
- `download/payg-upgrade-walkthrough.md` S1–S6 = user's console steps; after
  S1–S3 run the relaunch (setsid nohup per walkthrough §After-upgrade).
- `scripts/stage-a-launch-retry.sh` honors OCPU/MEMORY_GB env + OR23/24
  cadence; cron template replies stay one-line.

## 5. Parked activations (user-credential-bound; kits ready)

| Track | User does | I take over at |
|---|---|---|
| ClawCloud SG | OAuth signup → SG app from `Imarkytanky/oc-proxy-northflank-dist` main, port 7860, env PUT (`GATEWAY_API_KEY` NF key, `SOFT_DEADLINE_MS=300000`, `ABSOLUTE_DEADLINE_MS=330000`) | app URL → PE9 gates + PE7 keep-alive cron |
| Cloudflare Workers | `cd layer3-activation-kit/cf-oc-proxy-worker && npm install && npx wrangler login && npx wrangler secret put GATEWAY_API_KEY && npx wrangler deploy` | workers.dev URL → gates + watchdog fold-in |
| GCP e2-micro | project/billing + `gcloud auth login` + CF tunnel token → `bash create-vm.sh` (+$1 budget) | tunnel hostname → gates |

## 6. Portable bundle

- `download/layer3-activation-kit.tar.gz` — kit + tools (refresh after edits:
  `tar -czf download/layer3-activation-kit.tar.gz --exclude=node_modules --exclude=.dev.vars -C download layer3-activation-kit -C /home/z/my-project scripts/layer3-kit`).
- `.dev.vars` in the worker dir holds a local-dev dummy key only (not a secret).

## 7. Research / decision docs

- `download/top5-free-alternatives-research.md` — verified 2026-12-13; GCP
  truth ≈ $3.65/mo (external IPv4; Cloud NAT saves nothing).
- `download/escape-hatch-runbooks.md` — PE-series + decision order.
- `download/a1-capacity-ap-singapore-1-workaround-research.md` — A1 levers.
- PAYG remains the only path back to real A1 capacity; free-tier hedges never
replace it.
