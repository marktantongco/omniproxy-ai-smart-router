# Escape-Hatch Runbooks — when OCI ap-singapore-1 stays dry

**Status:** PRE-EXECUTION GUIDE (PE-rulings style, mirrors how `layer-p-render-runbook.md` started as RR1-RR10 predictions)
**Date:** 2026-12-12 · **Context:** A1.Flex and E2.1.Micro both returned `OutOfHostCapacity` in ap-singapore-1 today (log: `scripts/stage-a-cron-084732.log`, `scripts/stage-a-patched-*.log`). Research: `download/a1-capacity-ap-singapore-1-workaround-research.md`.

## 0. Decision order (when to pull which lever)

| Order | Lever | Trigger | Cost |
|---|---|---|---|
| 0 | Keep tuned Stage A loop (`stage-a-launch-retry.sh`, OR23/OR24 cadence + small-first) | Always | $0 |
| 1 | PAYG upgrade (Console → Billing & Cost Management → Upgrade) | After ~1 week of dry runs | $0 within limits; card required; **set $1 budget alert** |
| 2 | PAYG SR to My Oracle Support | After upgrade, still dry for days | $0 |
| 3 | **Northflank / Render** (already LIVE — see §3) | Immediate, already running | $0 |
| 4 | **ClawCloud Run SG** (§1) | Need a second SG-region instance / 24-7 VM-like container | $0 (credits) |
| 5 | **Azure B2pts v2 ARM** (§2) | Need a true root VM with open inbound ports, 12-month horizon | $0 for 12 months, then ~$10-15/mo |

Rule: levers 3-5 are **activation-on-demand** — do not deploy speculatively; each has a maintenance burden (credits expiry, 12-month sunset, keep-alive).

## 1. ClawCloud Run SG (free credits, Singapore region)

**What:** container PaaS; community-reported **$5/mo free credits tied to a GitHub account ≥180 days old**; Singapore datacenter available (medium confidence — vendor docs were JS-rendered; verify at console.run.claw.cloud on signup).
**Fit:** oc-proxy is a small Node service — proven to run in 0.2 vCPU/512 MB on Northflank (`nf-compute-20`), so ClawCloud's smallest spec suffices. NOT for Coolify/Docker-host workloads.

PE1. Signup with the GitHub account (≥180 d requirement); **do not** use a fresh account.
PE2. Region: select **Singapore** at app creation (binding per app — verify whether it can be changed later).
PE3. Deploy path A (git): import `https://github.com/Imarkytanky/oc-proxy-northflank-dist` — content is platform-agnostic (byte-exact upstream pin `2a41370e…`, same SHA as NF/Render deploys). Build must listen on ClawCloud's exposed port: oc-proxy listens on **7860** internally; map the public port to 7860.
PE4. Deploy path B (image): if ClawCloud requires a registry image, build/push the dist repo once (e.g. GHCR) and reference it.
PE5. Env vars: `GATEWAY_API_KEY=oc_sk_…` (same contract as NF secret group `oc-proxy-secrets` / Render PUT env-vars). Northflank ruling R6/RR12 analogue: **verify env vars via GET after create** — create-time envVars were silently dropped on both NF and Render.
PE6. `/v1/models` is keyless by upstream design (RR18) — do not add an auth wrapper in front of it expecting 401s.
PE7. **Keep-alive:** community reports accounts get cleaned after inactivity; the dedicated keep-alive repos (`github.com/frankiejun/ClawCloud-Run`, `github.com/oyz8/ClawCloud-Run`) exist for exactly this — schedule a monthly login/keep-alive action, or expect cleanup.
PE8. Credit math: $5/mo covers a small always-on replica (community consensus) — verify per-hour pricing in console; set a usage alert.
PE9. Validation gates (same contract as Layer P runbooks): `/api/health` → 200 `status: ok`; `/v1/models` → ≥15 ids; POST no-key → 401; POST with-key → 200/429 (`FreeUsageLimitError`), never 403.
PE10. Expected failure modes to rule in/out on first deploy: platform port injection env (NF injects port env — check ClawCloud equivalent; oc-proxy reads PORT or binds 7860 — patch `server.js` binding if required), egress IP changes (upstream fingerprint), TLS auto-provisioning delay on first hit.

## 2. Azure B2pts v2 ARM (12-month free VM)

**What:** Azure free account grants **750 h/mo each of B1s and B2pts v2 (ARM) for 12 months** + $200/30-day credit (vendor page, high confidence). B2pts_v2 is a burstable ARM VM ≈ **2 vCPU / 1 GiB RAM** (verify exact spec at portal size picker).
**Fit:** true root VM, open inbound ports, Docker possible — but 1 GiB RAM means **lean oc-proxy host only, no Coolify** (Coolify needs 2 GB). E2.1.Micro-class experience, ARM edition, with a hard 12-month sunset.

PE1. Create account with credit card (identity check, no charge); choose account region carefully — the free-service region list is fixed at creation.
PE2. VM: Ubuntu **24.04-arm64** image, size **B2pts_v2**, SSH key auth, pick a region where B-series v2 ARM is offered (verify in the size picker; if Southeast Asia lacks it, closest are Central India / UAE North — latency tradeoff).
PE3. Networking: public IP + NSG inbound rules for 22 (restricted), 7860 (or app port). **Verify what remains free after month 12**: the first static public IP and disk are typically billed post-trial — record prices in the cost estimate before committing.
PE4. Bootstrap: `sudo fallocate -l 1G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon /swapfile` (1 GiB RAM), then clone the dist repo and run `server.js` under systemd (`Restart=always`).
PE5. **Budget alert $1 immediately** (Cost Management → Budgets) — 750 h/mo covers exactly one VM 24/7; any second concurrent B-series VM or post-trial resource starts metering.
PE6. **Month-11 migration reminder** — the free period ends exactly 12 months after account creation; calendar it. Auto-shutdown must stay OFF (this is a 24/7 host).
PE7. Validation gates: same 4 checks as PE9 in §1.
PE8. Known trap: burstable credits on B-series deplete under sustained load (CPU credits); oc-proxy is bursty-benign but watch "CPU credits remaining" for the first week.

## 3. Already-live fallbacks (no action needed, just awareness)

| Layer | Status | URL | Runbook |
|---|---|---|---|
| Northflank (PRIMARY, free tier) | LIVE since 2026-11-18, re-validated 2026-11-25 | `https://web--oc-proxy--kn9sfsrmdk4x.code.run` | `download/opencode-unlimited-models-final/docs/layer-p-northflank-runbook.md` (R1-R10 rulings) |
| Render (FALLBACK priority 2, free) | LIVE since 2026-11-22 | `https://oc-proxy.onrender.com` | `download/opencode-unlimited-models-final/docs/layer-p-render-runbook.md` (RR1-RR18 rulings) |

Notes: both serve the same upstream pin (byte-exact); `/v1/models` keyless (RR18); Render free plan idles/sleeps on inactivity — its role is bounded by keep-warm pings (see `oc-proxy/keep-warm.sh`); Northflank free allowance is the $20/mo Sandbox credit with one project. These remain the proof that the oc-proxy contract works off-OCI — ClawCloud/Azure deployments clone this contract.

## 4. Activation checklist (one line each)

- ClawCloud: signup → SG app from dist repo → port 7860 → env via PUT+GET verify → keep-alive cron → PE9 gates. **Pre-verified 2026-12-13: `download/layer3-activation-kit/clawcloud/PREFLIGHT.md`** (repo reachability, port binding, env contract, failure modes — all closed).
- Azure: free account → B2pts_v2 arm64 VM → NSG ports → swap + systemd service → $1 budget → month-11 calendar → PE7 gates.
- Workers (new track, 2026-12-13): full oc-proxy port in `download/layer3-activation-kit/cf-oc-proxy-worker/` — validated 43/43 offline+live; deploy = `wrangler login` + `secret put GATEWAY_API_KEY` + `wrangler deploy` (see its DEPLOY.md).
- GCP e2-micro (new track, 2026-12-13): idempotent kit at `download/layer3-activation-kit/gcp-e2micro/` — IAP-only SSH, systemd oc-proxy, outbound-only cloudflared; honest cost ~$3.65/mo external IPv4 (Cloud NAT saves nothing — see top-5 research note correction).
- Both: register the new endpoint into Layer B rotation (`three-provider-rotation` concept) with its priority, and re-run `scripts/v15-host-verify/run-live-verify.sh` against it.
