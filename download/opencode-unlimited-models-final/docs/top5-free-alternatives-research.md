# Top 5 Free Alternatives to the OCI A1 VM — Research Note

**Date:** 2026-12-13 · **Scope:** free (not trial) hosting that can run the oc-proxy stack 24/7, as alternatives to the unavailable `VM.Standard.A1.Flex` in ap-singapore-1. Builds on `a1-capacity-ap-singapore-1-workaround-research.md` and `escape-hatch-runbooks.md`. All terms below were verified against the linked pages on this date; vendor free tiers change often, so re-check before committing.

**Context baseline:** Northflank (PRIMARY) and Render (FALLBACK) proxy layers are already live and validated. These five are for layer-3 diversification or replacement, and one of them (GCP) is also the only remaining *real always-free VM* path.

---

## 0. Verdict table

| # | Option | Free terms | Specs | Region | Card? | oc-proxy porting effort | Status |
|---|--------|-----------|-------|--------|-------|------------------------|--------|
| 1 | **Cloudflare Workers** | Always free: 100k req/day (~3.04M/mo), 10 ms CPU/req | Serverless JS isolate, no filesystem | Edge incl. Singapore | No | Moderate (JS port) | Active offer |
| 2 | **GCP e2-micro** | Always free VM + 30 GB disk + 1 GB NA egress | 0.25 shared vCPU / 1 GB | US only (3 regions) | Yes (billing acct) | None (systemd, same repo) | Active offer, IPv4 surcharge risk |
| 3 | **ClawCloud Run SG** | $5/mo credit, GitHub acct ≥180 d | Small container 24/7 | **Singapore** | No | Minimal (same dist repo) | Runbook PE1–PE10 ready |
| 4 | **Azure B2pts v2** | 12 months, 750 h/mo | 2 vCPU ARM / 1 GiB | Any region where offered | Yes | Minimal (arm64 swap+systemd) | Runbook §2 ready; 12-mo clock |
| 5 | **Fly.io** | Free plan: $5 usage/mo, ≤3 machines | shared-cpu-1x 256–512 MB | APAC available | Yes (unlocks $5) | Minimal (same container) | Active offer, credit model |

**One-line ranking rationale:** Workers = biggest free quota, needs a JS port; e2-micro = only durable full VM, US-only + IP-charge gotcha; ClawCloud = fastest activation and only SG-hosted; Azure = strongest specs but expires; Fly = easiest container lift with a card.

---

## 1. Cloudflare Workers (free plan) — biggest free quota, needs a port

**Verified terms** (developers.cloudflare.com/workers/platform/limits, /pricing): 100,000 requests/day resetting at 00:00 UTC (≈3.04M/month), 10 ms CPU time per invocation on the free plan, no credit card required.

**Why it fits oc-proxy.** An OpenAI-compatible proxy is I/O-bound: read request → attach auth → stream upstream SSE back. CPU time only meters compute, not waiting on upstream — a pure pass-through request typically stays well inside 10 ms. The daily quota dwarfs personal-proxy traffic, and Cloudflare charges no egress fees, which removes the bandwidth anxiety that constrains every VM option below.

**Latency.** Cloudflare's anycast edge includes Singapore PoPs, so this is the lowest-latency option of the five from the user's location — with no region selection needed at all.

**Port cost (the real price).** oc-proxy currently ships as a Node `server.js` container. Workers run a JS isolate: the server loop becomes a `fetch` handler, with the `nodejs_compat` flag covering much of the Node API surface. No filesystem, no persistent process, no OS packages. Expect a focused porting session plus tests; secrets move to wrangler secrets. If the proxy does heavy per-chunk JSON rewriting, watch the 10 ms budget; if it forwards bytes, it will be fine.

**Gotchas.** Daily quota is a hard stop until the UTC reset (a bursty day can take the layer down until midnight). Custom domains require a zone on Cloudflare; `workers.dev` subdomains work free. Free-plan subrequest/size limits should be checked against the limits page at deploy time.

**Gates:** same contract as Layer P runbooks — `/api/health` 200, `/v1/models` ≥15 ids, no-key 401, with-key 200/429.

**Verdict:** if the port is acceptable, this is the most durable pure-free option on the list — no VM, no sleep policy, no 12-month clock, no egress meter.

---

## 2. Google Cloud e2-micro (Always Free) — the last real always-free VM

**Verified terms** (cloud.google.com/free/docs/free-cloud-features): 1 non-preemptible **e2-micro** VM, restricted to **us-west1 / us-central1 / us-east1**; 30 GB standard persistent disk; 1 GB/month egress from North America excluding China and Australia; time-based hourly limit (one VM's worth of hours per month).

**Why it ranks this high.** It is the only option here that is a genuine full Linux VM with **no 12-month expiry, no sleep policy, and no request quota** — the closest durable substitute for the A1 box the user never got. Same dist repo, same systemd unit (`Restart=always`), zero porting. x86, so none of the arm64 friction Azure has.

**Gotcha #1 — external IPv4 is no longer free, and there is no clean dodge.** Verified on cloud.google.com/vpc/network-pricing: an in-use external IPv4 costs **$0.005/h** with only **1 free hour/month** per account — ≈ **$3.65/month** for an always-on VM. The once-suggested mitigation (Cloudflare Tunnel on an IP-less VM) does not yield true $0: a VM without an external IP has **no outbound internet at all** unless Cloud NAT is attached, and Cloud NAT prices at the same **$0.005/h per NAT IP plus $0.045/GiB processed** (cloud.google.com/nat/pricing). Same $3.65/mo, plus per-GiB. Accept the public IPv4 at ~$3.65/mo — still the cheapest real VM on the internet — and keep zero inbound firewall exposure (SSH via IAP only, app reachable only through the outbound-only tunnel).

**Gotcha #2 — egress ceiling.** 1 GB/month ≈ 250k responses at an average 4 KB (API JSON/SSE text) — ample for a personal proxy, but put a billing export + $1 alert on the account from day one, exactly like the Azure runbook does.

**Gotcha #3 — US-only.** ~70–90 ms RTT from SG. For an LLM API proxy this is negligible; upstream model latency dominates.

**Verdict:** the durability champion — at ~$3.65/mo fixed (external IPv4), not $0. Every other always-free term holds.

---

## 3. ClawCloud Run (Singapore) — fastest activation, only SG-hosted option

**Verified terms** (community-confirmed; the official page is JS-rendered and did not fetch cleanly — recheck in console): **$5 credit/month** for GitHub accounts **older than 180 days** (fresh accounts get a one-time small credit only); no card required; Singapore region selectable per app; Docker/container deploy.

**Why it fits.** The $5 credit sustains a small always-on container (runbook PE8), the deploy is the same platform-agnostic dist repo already byte-pinned for Northflank/Render (upstream SHA `2a41370e…`), and it is the **only option physically in Singapore**. Activation is fully pre-documented: `escape-hatch-runbooks.md` §1, PE1–PE10 — port mapping to 7860, env-var PUT+GET verification (the NF/Render silent-drop lesson), keep-alive repo scheduling, and the PE9 validation gates.

**Gotchas.** It is a credit model, not a terms model — ClawCloud can change the bonus at any time, and community reports describe account cleanup after inactivity, so the monthly keep-alive action (PE7) is mandatory, not optional. Sizing inside $5 must be confirmed per-hour in the console before committing.

**Verdict:** lowest effort to activate today, best latency of the five, weakest *terms* durability. Use it as the layer-3 diversification now; don't make it the only layer ever.

---

## 4. Azure B2pts v2 (12-month free ARM VM) — strongest specs, expiring clock

**Verified terms** (learn.microsoft.com create-free-services): the free account includes **B1S, B2pts v2 (ARM), and B2ats v2 (AMD)** burstable VMs at **750 hours/month each**; free-tier VMs can be created in **any region where the service is available**; $200 credit for the first 30 days; after 12 months the free allowance ends and continued use means upgrading to PAYG.

**Why it fits.** 750 h ≥ 744 h (31-day month) — **one VM runs 24/7 for a full year at $0**, and B2pts v2's 2 vCPU/1 GiB is the largest guaranteed allocation of the five (GCP's 0.25 shared vCPU and Fly's 256–512 MB are smaller). 1 GiB is light-proxy territory only — the runbook's swapfile + systemd recipe (§2 PE4) is required; this is not a Coolify host.

**Gotchas.** Card required at signup; $1 budget alarm immediately (§2 PE5); **month-11 migration calendar** (§2 PE6) because the expiry date is account-creation-anchored and there is no extension; verify B2pts v2 availability in Southeast Asia in the size picker — if absent, Central India/UAE North are the fallbacks; public IP and disk may meter after month 12, so record prices before committing.

**Verdict:** the best 12-month bridge if 2 full vCPUs are ever needed — but plan the exit on day one.

---

## 5. Fly.io (free plan) — easiest container lift among card-required options

**Verified terms** (fly.io/pricing, docs.fly.io/about/pricing): Free plan **$0/month including $5 of usage**, up to **3 Machines**; a card is required to unlock the $5 (new accounts start with $1 without one). Machines bill per second while running: **shared-cpu-1x 256 MB = $2.19/mo, 512 MB = $3.69/mo**. Bandwidth: $0.04/GB in Asia-Pacific.

**The math (computed):** a 512 MB machine 24/7 costs $3.69 → fits inside the $5 credit with **$1.31 headroom ≈ 32.8 GB of APAC egress** before the cap; a 256 MB machine leaves $2.81 ≈ 70.2 GB. For a text-API proxy that is comfortably enough.

**Why it fits.** Fly runs the *same container* as Northflank/Render behind a `fly.toml` — the smallest porting delta of any option here besides ClawCloud. APAC regions exist (confirm the current region list in the dashboard at deploy time), and the 3-machine allowance means room for a second micro-service later.

**Gotchas.** Card required; the model has churned repeatedly (legacy free allowances ended Oct 2024 → $5/mo minimum for new orgs in early 2025 → today's free $5-usage plan), so treat the terms as revisable; exceeding the $5 cap stops services rather than billing — which doubles as a leak-proof safety feature, mirroring the $1-alert philosophy of the other runbooks.

**Verdict:** a solid fifth: minimal porting, sane caps, but a card and a history of plan churn.

---

## 6. Verified exclusions (checked this session, with reasons)

| Option | Status | Reason |
|--------|--------|--------|
| **AWS EC2** | Excluded | New accounts since 2025-07-15 get a credits model ($100 + up to $100, 6-month free plan); the 12-month free t2/t4g VM is gone for new signups (aws.amazon.com blog) |
| **HF Spaces (Docker)** | Excluded | Official docs now state Docker and Gradio Spaces **require a paid plan to create** (PRO for personal accounts); free accounts get static Spaces only — the old free-Docker-Space path is closed for new Spaces (discuss.huggingface.co thread confirms) |
| **Koyeb** | Excluded | Free-service path now requires a payment card per current trackers; plus the Mistral AI acquisition banner makes free-tier continuity uncertain |
| **Railway** | Excluded | One-time trial credit only, no recurring free tier |
| **Glitch** | Excluded | App hosting shut down |
| **OCI outside home region** | Excluded | Always Free is locked to ap-singapore-1 (prior research); E2.1.Micro also tested `OutOfHostCapacity` live earlier in this session |
| **Fly legacy free allowances** | N/A | Only organizations created before Oct 2024 keep them |

**Honorable mentions (not top-5):** GCP **Cloud Run** always-free (2M req/mo but only 180k vCPU-seconds/mo — a warm 24/7 instance exceeds it, so scale-to-zero cold starts are mandatory); **Serv00** (genuinely free FreeBSD hosting with Node, but signup windows and shared-hosting reliability risk); **Deno Deploy / Vercel Hobby** (JS serverless proxies, similar shape to Workers with smaller quotas); **Render free 512 MB** (already the live FALLBACK layer; sleeps after idle per its runbook); **EUserv** (free German VPS, chronically out of stock).

---

## 7. Decision guidance mapped to the current stack

1. **Now:** nothing is broken — Northflank PRIMARY + Render FALLBACK are live and gated. Add diversification, don't migrate.
2. **Layer-3 today:** activate **ClawCloud SG** per runbook §4 checklist (signup → SG app → port 7860 → env PUT+GET → keep-alive cron → PE9 gates). Zero porting, zero card, SG latency.
3. **Durable free VM this month:** **GCP e2-micro** — provisioned by `layer3-activation-kit/gcp-e2micro/` (idempotent script + cloudflared bootstrap). Honest cost: ~$3.65/mo external-IPv4; $1-budget alarm day one. This is the closest thing to the A1 box that will still exist in five years.
4. **Workers port: DONE** — `layer3-activation-kit/cf-oc-proxy-worker/` carries the full port (both SSE lanes, fingerprint logic byte-faithful), validated 43/43 (offline canned-SSE pipeline + live read-only gates). Deploy = `wrangler login` + `secret put` + `deploy`.
5. **Only if 2 real vCPUs are needed:** **Azure B2pts v2**, with the $1 alarm and month-11 calendar set the same day the VM boots.
6. **Unchanged:** the **PAYG upgrade remains the only path back to actual A1 capacity** (`payg-upgrade-walkthrough.md`); free-tier alternatives are hedges, not replacements for that lever.

---

## Sources (all fetched/verified 2026-12-13)

- Google Cloud free tier: https://cloud.google.com/free/docs/free-cloud-features
- GCP external IP pricing: https://cloud.google.com/vpc/network-pricing
- Azure free services (B1S/B2pts v2/B2ats v2): https://learn.microsoft.com/en-us/azure/cost-management-billing/manage/create-free-services
- Azure account overview: https://azure.microsoft.com/en-us/pricing/purchase-options/azure-account
- Cloudflare Workers limits: https://developers.cloudflare.com/workers/platform/limits
- Cloudflare Workers pricing: https://developers.cloudflare.com/workers/platform/pricing
- Fly.io pricing: https://fly.io/pricing · Machine pricing: https://docs.fly.io/about/pricing
- AWS free tier update (credits, 6-month plan): https://aws.amazon.com/blogs/aws/aws-free-tier-update-new-customers-can-get-started-and-explore-aws-with-up-to-200-in-credits
- HF Spaces SDK policy: https://huggingface.co/docs/hub/en/spaces-overview · community report: https://discuss.huggingface.co/t/docker-sdk-now-marked-as-paid-when-creating-a-new-space/177580
- Koyeb card requirement (tracker): https://www.srvrlss.io/provider/koyeb
- ClawCloud credit terms (community, official page JS-rendered): https://medium.com/@bektiaw/free-vps-5-month-no-card-needed-8057bde9e33c
