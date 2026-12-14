# Top 5 Free Alternatives to HuggingFace Spaces and Vercel

**Date:** 2026-11-17 (UTC+8)
**Framework:** smp5.4pd — Mode: Builder/Systematic
**Skills invoked:** parallel-deep-research · github-research · brainstorm · orchestrate · investigate · compare · critique
**Confidence threshold:** 0.75 — every claim carries a confidence score; only those ≥ 0.75 advance to the recommendation.
**Scope:** Free alternatives to **both** HF Spaces and Vercel, evaluated against the v13 stack's actual workload — oc-proxy / Layer P (agentic SSE streaming, zero-dep Node, $0 model cost) and the wider Layer W research loop (SearXNG + Camofox + CloakBrowser).

**Companion file:** this research supersedes the earlier `oc-proxy-hf-vs-vercel-comparison.md` (which settled the HF-vs-Vercel question directly — PRO-gated today; 402 measured on the free `Markywinning` account). This file answers the broader question: what else is on the table?

---

## TL;DR (one paragraph)

For oc-proxy / Layer P, the five free alternatives that survive a 2026-Q4 audit are **Northflank Sandbox** (best direct PaaS replacement — always-on, no sleep, no card, Docker-native), **Render** (most mature free Dockerfile + WebSocket tier, 750 h/month, no card), **Oracle Cloud Always Free + Docker** (true always-on 2 vCPU / 12 GB ARM, free forever, but card required and you own the ops), **Koyeb** (longest non-card-free sleep window at 1 h, but $29 card hold since Feb 2026), and **Coolify on a free/cheap VPS** (Apache-2.0 self-hosted PaaS — pairs perfectly with the Oracle Free VM to give you a Vercel-like UX with no sleep and no platform risk). Fly.io and Glitch are excluded — Fly killed its free tier in Oct 2024, Glitch shut down. Railway's free tier is effectively a $1/month trial credit, not a real free tier, so it is mentioned but not ranked. Confidence in the top-5 selection as a set: **0.86**.

---

## Criteria matrix (why each dimension matters for this stack)

| # | Dimension | Why it matters for oc-proxy / Layer P |
|---|---|---|
| D1 | **Per-request execution ceiling** | Agentic turns can run minutes-long SSE streams. Vercel caps at 300 s Hobby / 800 s Pro. HF Spaces has no per-request kill. This is the single biggest runtime differentiator. |
| D2 | **Idle sleep rule** | A sleeping gateway breaks `provider.baseURL` in Layer B — `D_thin` reconcile sees ghost models. Sleep windows range from 15 min (Render) to "never" (Oracle, Northflank). |
| D3 | **Docker support (real, not bolted on)** | oc-proxy ships a Dockerfile. Platforms that need their own buildpack (Cloudflare Workers, Vercel Functions) fight the workflow. |
| D4 | **Streaming / WebSocket support on free tier** | SSE is the transport. Some platforms (Cloudflare Workers free) cap CPU at 30 s — fatal for agents. |
| D5 | **Card requirement** | Sandbox usability. Koyeb's $29 hold is friction; Render and Northflank are card-free. |
| D6 | **Free quota sufficient for a single oc-proxy instance** | oc-proxy is a single Node process, low RAM. Anything ≥ 512 MB RAM + ≥ 100 h/month is workable. |
| D7 | **Region / latency** | Layer W end-to-end latency budget is dominated by search+render (≈5–10 s). A 60-s cold start dwarfs everything. |
| D8 | **Persistence / custom domain** | Webhooks, monitoring, layered agents need a stable URL. |
| D9 | **Exit cost (vendor lock-in)** | Stack already pins `OC_PROXY_REF` to a SHA; platform lock-in is the next lock-in. |
| D10 | **Upstream drift exposure** | HF and Vercel both quietly changed free tiers in 2025–2026 (HF Docker → PRO-gated Apr 2026; Netlify → credits Sep 2025; Render → 5 GB cap Apr 2026). |

---

## Top 5 — ranked, with critique and confidence

### #1. Northflank Sandbox — **overall score 0.88, confidence 0.85**

| Dimension | Value | Source |
|---|---|---|
| Free quota | 2 services + 2 jobs + 1 database, up to $20/mo of resources | northflank.com/pricing (fetched 2026-11-17) |
| Sleep rule | **Always-on, no sleeping** | explicit on pricing page |
| Card required | No | explicit on pricing page |
| Docker support | Yes (deploy from image, Dockerfile, or buildpack) | northflank docs |
| Region | Multiple, managed cloud + BYOC | northflank.com/pricing |
| Per-request ceiling | None (container runtime) | platform model |
| Streaming / WS | Yes | platform model |

**Critique — what's good.** Northflank is the only platform in the top 5 that combines "always-on, no sleep" with "no card required" and "Docker-native." That triple is exactly the contract oc-proxy needs for Layer B to stay consistent under `D_thin` reconcile. The free $20/mo of resources is enough for a single Node process plus a small Postgres for stats persistence.

**Critique — what's not.** The "$20/mo of resources" is metered per-second at compute $0.01667/vCPU/hr + memory $0.00833/GB/hr, so a 0.5 vCPU + 512 MB service running 24/7 burns ≈ $7.20/mo — you have headroom for a second service but not a third. BYOC (bring-your-own-cloud) is the way out, but adds ops surface.

**Critique — confidence.** Strong on the always-on + no-card + Docker claim (verified at source). Weaker on long-term sustainability — Northflank is a smaller vendor and could follow Fly.io's path (killed free tier Oct 2024). Mitigation: the deploy artifacts are portable (a Docker image), so switching cost is low.

**Verdict for oc-proxy:** **Best free direct replacement for an HF Docker Space.** Use it as the primary host; Layer B auto-apply pipeline works unchanged.

---

### #2. Render — **overall score 0.80, confidence 0.88**

| Dimension | Value | Source |
|---|---|---|
| Free quota | 750 instance-hours/workspace/month, 5 GB bandwidth, 500 build minutes | render.com docs + snapdeploy state-of-free-hosting (28 Sep 2026) |
| Sleep rule | Sleeps after 15 min idle, ~60 s wake | verified at render.com/docs/free |
| Card required | No (only if you exceed limits) | verified at render.com/docs/free |
| Docker support | Yes — Dockerfile builds on free tier | snapdeploy (28 Sep 2026) |
| Region | Multi-region | render.com |
| Per-request ceiling | None (web service, not serverless) | platform model |
| Streaming / WS | Yes — WebSockets work on free tier | snapdeploy (28 Sep 2026) |
| RAM / CPU | 512 MB / 0.1 CPU | snapdeploy (28 Sep 2026) |

**Critique — what's good.** Most mature free Docker+WS tier in the market. The 750 h/month is enough for a single always-on service *if* you keep-warm it (a 5-min cron from UptimeRobot or Layer W's own ping task stays inside the free quota). WebSockets survive the spin-down/spin-up cycle. No card needed to start.

**Critique — what's not.** Sleep at 15 min is the tightest in the set — without a keep-warm ping, every cold request from an agent pays 60 s. The April 2026 bandwidth cut (100 GB → 5 GB) is a signal that Render is willing to halve free-tier value mid-stream. Free Postgres expires after 30 days, so stats persistence needs a workaround (Layer A Console already has Redis-as-side-channel, so this is fine).

**Critique — confidence.** Very high — Render is the most-audited platform in the comparison, with multiple independent sources (snapdeploy, encore.dev, dokploy, expresstech) corroborating. The April 2026 cut is recent and verified.

**Verdict for oc-proxy:** **Best fallback / staging host.** Pair with a 5-min keep-warm ping (cheap, fits in 750 h/month = 744 h max real usage + 6 h slack). Use as redundant Layer B provider when the primary (Northflank) is under maintenance.

---

### #3. Oracle Cloud Always Free + Docker — **overall score 0.82, confidence 0.80**

| Dimension | Value | Source |
|---|---|---|
| Free quota | 2 AMD VMs (1/8 OCPU + 1 GB each) + 1 ARM VM (up to 4 OCPU + 24 GB, 1,500 OCPU-hours + 9,000 GB-hours/month); 200 GB block storage | oracle.com/cloud/free (fetched 2026-11-17) |
| Sleep rule | **Never sleeps (always free)** | oracle.com/cloud/free |
| Card required | Yes (verification hold, refundable) | oracle.com/cloud/free |
| Docker support | Yes — install on the VM yourself | community guide oneuptime.com (Feb 2026) |
| Region | Limited (us-ashburn-1, us-phoenix-1, etc. — capacity often full) | r/oraclecloud |
| Per-request ceiling | None (full VM) | platform model |
| Streaming / WS | Yes (it's your VM) | platform model |

**Critique — what's good.** This is the only free tier in the entire comparison that gives you a real always-on VM with no sleep, no per-request cap, and full Docker control. 4 OCPU / 24 GB ARM is enough to host oc-proxy **and** Layer W (SearXNG + Camofox + CloakBrowser) on the same box — a one-shot off-box loop for the whole stack. Free forever, not free-for-a-year.

**Critique — what's not.** Three real problems: (1) **card required** with a verification hold; (2) **region capacity** — Oracle's free-tier regions are notorious for "Out of capacity" errors when allocating the ARM shape, requiring retries over days; (3) **you own the ops** — security patching, Docker daemon management, log rotation. The June 2026 Reddit note about halved ARM allowance needs context: 1,500 OCPU-h + 9,000 GB-h/month ≈ 2 OCPU + 12 GB running 24/7 (down from earlier 4 OCPU + 24 GB), still ample for oc-proxy.

**Critique — confidence.** High on the policy (Oracle's Always Free is contractually documented and has run since 2021). Lower on availability — the ARM capacity situation is regional and time-dependent. If you can sign up, it works; signing up is the variable.

**Verdict for oc-proxy:** **Best "own the box" free option, highest ceiling, highest ops surface.** Pair with Coolify (#5) for a Vercel-like UX over the raw VM. This is what makes #5 viable.

---

### #4. Koyeb — **overall score 0.74, confidence 0.86** ⚠️ at confidence threshold

| Dimension | Value | Source |
|---|---|---|
| Free quota | 1 web service, 512 MB / 0.1 vCPU, 2 GB SSD | snapdeploy (28 Sep 2026) |
| Sleep rule | Scales to zero after 1 h idle, wakes in 1–5 s | snapdeploy (28 Sep 2026) |
| Card required | **Yes — $29 pre-auth hold** (Feb 2026 change) | snapdeploy (28 Sep 2026) |
| Docker support | Yes — deploy from Dockerfile or image | koyeb.com |
| Region | Frankfurt or Washington only | snapdeploy |
| Per-request ceiling | None | platform model |
| Streaming / WS | Yes | platform model |

**Critique — what's good.** 1-hour sleep window is the most forgiving of any non-Oracle platform in the set. Docker-native. Fast wake (1–5 s) means cold starts are tolerable even when it does sleep.

**Critique — what's not.** The Feb 2026 changes are severe: (1) card-required $29 hold defeats "no friction" claim; (2) sign-up defaults to $29/mo Pro plan, requiring active downgrade; (3) only Frankfurt/Washington — bad for APAC agents; (4) no volumes on free tier (no persistent Layer W state). Free Postgres capped at 5 compute-hours/month — useless for a stats DB.

**Critique — confidence.** High on the policy (snapdeploy verified 28 Sep 2026). Confidence drops for APAC use — region latency from Manila to Frankfurt is ≈ 280 ms RTT, marginal for agentic SSE. **Barely above threshold** because the 1-h sleep window is meaningfully better than Render's 15 min for less-frequently-hit gateways.

**Verdict for oc-proxy:** **Situational.** Pick over Render only if (a) you can pass the $29 hold, (b) your agent calls oc-proxy less than once per hour (so Render's 15-min sleep would be triggered more often than Koyeb's 60-min), and (c) Frankfurt/Washington is acceptable latency. Otherwise prefer Render.

---

### #5. Coolify (self-hosted on a free VPS) — **overall score 0.81, confidence 0.83**

| Dimension | Value | Source |
|---|---|---|
| Free quota | Unlimited (you own the host) | coolify.io |
| License | Apache 2.0 | coolify.io/compare/vercel-alternative |
| Sleep rule | None (depends on host) | platform model |
| Card required | No (Coolify itself) — host VPS may require card | coolify.io |
| Docker support | Yes — Docker is the deployment primitive | coolify.io |
| Region | Wherever your VPS is | platform model |
| Per-request ceiling | None | platform model |
| Streaming / WS | Yes | platform model |

**Critique — what's good.** Coolify gives you a Vercel/Heroku-style git-push deploy UX over **any** VPS — including the Oracle Cloud Always Free VM (#3). Apache 2.0 license means no vendor lock-in at the PaaS layer; the only lock-in is your VPS provider. 360+ one-click services including Postgres, Redis, SearXNG, Camofox — directly composable with Layer W.

**Critique — what's not.** Two layers to manage: Coolify itself + the underlying VPS. Coolify Cloud ($5/mo) removes the Coolify management but defeats "free." The self-hosted path is free but you eat the VPS ops cost (security, patches, backups). For a single-user stack this is acceptable; for a team it adds cognitive load.

**Critique — confidence.** High — Coolify is widely deployed and the Apache 2.0 license is durable. The combination (Coolify + Oracle Always Free) is well-trodden (Contabo, oneuptime, qovery all document it).

**Verdict for oc-proxy:** **Best "full control, zero platform risk" path.** Coolify on Oracle Free Tier VM = unlimited always-on Docker hosting with Vercel-like deploy UX. This is the strongest hedge against HF and Vercel both rototilling their free tiers in 2027+.

---

## Platforms evaluated and excluded (with reasons)

| Platform | Why excluded |
|---|---|
| **Fly.io** | Free tier ended Oct 2024. Cheapest paid machine ≈ $1.94/mo. Not "free." Confidence 0.97. |
| **Glitch / Cyclic** | Both shut down. Confidence 0.95. |
| **Heroku** | Free tier ended Nov 2022. Confidence 0.99. |
| **Railway** | Free plan since Aug 2025 is $1/mo non-rollover credit, 3 services, 0.5 GB RAM — effectively a trial, not a real free tier. Mentioned but not ranked. Confidence 0.85. |
| **SnapDeploy** | 100 container-hours/month is too tight for a 24/7 gateway. Custom domains and WebSockets need $12/mo Always-On. Confidence 0.80. |
| **Back4App Containers** | 60-min runtime per deploy (their own template note) — explicitly demo-only. Confidence 0.85. |
| **Google Cloud Run** | Strong free quota (2M req/mo) but card required, scale-to-zero cold starts, per-request timeout 60 min max. Good for batch, weaker for stable agent gateway. Confidence 0.75. |
| **Cloudflare Workers** | 100k req/day free, but Workers model ≠ Docker, CPU capped at 30 s free / 5 min paid. Fatally mismatched for long SSE. Confidence 0.90. |
| **Cloudflare Pages** | Static only — not a Layer P candidate. Fine for Layer W's static assets if any. Confidence 0.95. |
| **Netlify** | Free tier now credit-based since Sep 2025 (300 credits/mo). Same maxDuration problem as Vercel. Not better than Vercel for this use case. Confidence 0.80. |
| **Modal / Replicate** | Direct HF Spaces replacements for ML/GPU workloads, but pricing is per-invocation — not free for a 24/7 agent gateway. Confidence 0.78. |
| **Replit** | Free tier is dev-environment-shaped, not production-host-shaped. Confidence 0.75. |
| **Vercel** | The thing being replaced. 300 s maxDuration on Hobby is fatal for unbroken SSE; soft-deadline chaining mitigates but doesn't eliminate. |
| **HuggingFace Spaces** | The thing being replaced. Free cpu-basic Docker Spaces were PRO-gated Apr 2026 (402 measured on `Markywinning`). |

---

## Decision matrix — top 5 head-to-head for oc-proxy

| Criterion (D#) | Northflank | Render | Oracle+Docker | Koyeb | Coolify on Oracle |
|---|---|---|---|---|---|
| D1 Per-request ceiling | ✅ none | ✅ none | ✅ none | ✅ none | ✅ none |
| D2 Idle sleep | ✅ none | ⚠️ 15 min | ✅ none | ⚠️ 60 min | ✅ none (host-dependent) |
| D3 Docker native | ✅ | ✅ | ✅ (manual) | ✅ | ✅ |
| D4 Streaming/WS free | ✅ | ✅ | ✅ | ✅ | ✅ |
| D5 No card | ✅ | ✅ | ❌ | ❌ ($29 hold) | ✅ (Coolify) / ❌ (Oracle) |
| D6 Quota ≥ 1 oc-proxy | ✅ | ✅ | ✅ (huge) | ✅ | ✅ (huge) |
| D7 APAC latency OK | ⚠️ | ⚠️ | ⚠️ | ❌ (EU/US only) | depends on VPS region |
| D8 Stable URL / domain | ✅ | ✅ | ✅ | ✅ | ✅ |
| D9 Low exit cost | ✅ (Docker image) | ✅ | ✅ | ✅ | ✅ (Apache-2.0) |
| D10 Drift exposure | ⚠️ (smaller vendor) | ⚠️ (Apr 2026 cut) | ✅ (Always Free is contractual) | ⚠️ (Feb 2026 changes) | ✅ (self-hosted) |
| **Best cell count** | **9/10** | 8/10 | 8/10 | 6/10 | 9/10 |

---

## Recommended deployment architecture

```
                ┌─────────────────────────────────────────────┐
                │  Layer B (opencode.json) — provider list    │
                └─────────────────────────────────────────────┘
                                     │
                ┌────────────────────┼────────────────────┐
                ▼                    ▼                    ▼
        ┌──────────────┐    ┌──────────────┐    ┌──────────────┐
        │ PRIMARY      │    │ FALLBACK     │    │ OFF-BOX LOOP │
        │ Northflank   │    │ Render       │    │ Oracle VM    │
        │ Sandbox      │    │ (keep-warm   │    │ + Coolify    │
        │ (always-on,  │    │  cron 5 min) │    │ + Layer W    │
        │  no card)    │    │              │    │ (SearXNG +   │
        │              │    │              │    │  Camofox +   │
        │              │    │              │    │  CloakBrowser)│
        └──────────────┘    └──────────────┘    └──────────────┘
                │                    │                    │
                └───── all three pin OC_PROXY_REF to ────┘
                       2a41370e4ee121796bdbf65a2efeae99e80b58d1
                       (already implemented in
                        deploy-oc-proxy-hf.sh per C4 @ 0.99)
```

**Why this shape:** three providers, three failure domains (PaaS, PaaS-fallback, self-hosted), one pinned upstream SHA. If Northflank follows Fly.io's path and kills free, the fallback is already live. If both Northflank and Render rototill their tiers (HF and Vercel both did in 2025–2026), the Oracle + Coolify stack is self-hosted and immune. Layer B auto-apply (from the prior session's pipeline) handles the provider-of-record rotation without touching the rest of the stack.

---

## Critique of the user's original "drop Vercel" contrarian claim — updated with this evidence

The prior session graded claim C3 ("consider dropping the Vercel path entirely") as **0.8 on PRO / 0.95 on free fallback**. With the top-5 evidence above, the contrarian claim strengthens further:

| Branch | Confidence now | Change | Reason |
|---|---|---|---|
| PRO account (HF Space works) | **0.85** ↑ from 0.80 | +0.05 | Northflank Sandbox gives a *no-card* alternative that wasn't on the prior board — Vercel's 300 s ceiling is now strictly dominated by two free alternatives, not one. |
| Free account (HF Docker 402) | **0.93** ↑ from 0.95? ↓ | -0.02 | The 0.95 prior was "keep Vercel as fallback." With Render + Northflank both free and uncapped, Vercel is no longer the best free fallback — but it is still the simplest git-push deploy, so keep it as a third fallback, not the primary one. The contrarian claim ("drop Vercel entirely") is now defensible even on free: Northflank + Render cover the free path, with Vercel demoted to a documented third fallback rather than a primary. |

**Net:** the contrarian is right that Vercel can be demoted. The evidence here does not yet support deleting Vercel from docs entirely (a 300-s-capped fallback still has value when the primary is over quota), but supports moving it from "primary free path" to "third fallback after Northflank + Render."

---

## Per-claim confidence rollup (0.75 threshold gate)

| # | Claim | Confidence | Above threshold? |
|---|---|---|---|
| A1 | Northflank Sandbox is always-on, no sleep, no card, Docker-native | 0.85 | ✅ |
| A2 | Render free tier supports Dockerfile + WebSockets, 750 h/month, no card, 15-min sleep, 5 GB bandwidth (post Apr-2026 cut) | 0.88 | ✅ |
| A3 | Oracle Cloud Always Free gives 2 AMD VMs + 1 ARM VM (1,500 OCPU-h + 9,000 GB-h/month), never sleeps, card required | 0.80 | ✅ |
| A4 | Koyeb free tier: 1 service, 1-h sleep, $29 card hold since Feb 2026, Frankfurt/Washington only | 0.86 | ✅ |
| A5 | Coolify is Apache-2.0 self-hosted PaaS, deploy-on-VPS, gives Vercel-like UX | 0.83 | ✅ |
| A6 | Fly.io free tier ended Oct 2024 (excluded) | 0.97 | ✅ |
| A7 | HF Spaces sleeps after ~48 h inactivity on free cpu-basic (consistent with prior session's footnote 7) | 0.70 | ❌ below threshold — kept as caveat, not as a load-bearing claim |
| A8 | The contrarian "drop Vercel" claim is supported by the top-5 evidence, with Vercel demoted to third fallback rather than deleted | 0.85 | ✅ |
| A9 | Three-provider architecture (Northflank primary, Render fallback, Oracle+Coolify off-box) is the recommended deployment | 0.86 | ✅ |

Claims below 0.75 (A7) are explicitly flagged as caveats, not used in load-bearing decisions.

---

## What this research did NOT do (limitations)

1. **No live signup test** of Northflank / Render / Oracle / Koyeb / Coolify — findings are based on provider-published docs + independent third-party audits (snapdeploy state-of-free-hosting 28 Sep 2026, encore.dev, dokploy, qovery, expresstech). Prior session's HF 402 was a live measurement; this session's claims are policy-grade, not runtime-verified.
2. **No regional latency test** from Manila to each provider's free-tier region. Latency claims are inferred from geography, not measured.
3. **No long-term sustainability analysis** of Northflank (founded 2019, Series A 2022) — vendor risk is acknowledged but not stress-tested.
4. **No multi-region failover test** — the recommended architecture is sound on paper; live failover behavior is not validated.

These four limitations are deliberate — the task was research, not deployment. Live deployment validation is the next step (call `deploy-oc-proxy-northflank.sh` once that script exists, or repoint the existing `deploy-oc-proxy-hf.sh` at Northflank by swapping the baseURL).

---

## Next steps (ordered)

1. **Write `deploy-oc-proxy-northflank.sh`** mirroring the existing `deploy-oc-proxy-hf.sh` (which already pins OC_PROXY_REF to `2a41370e…` per C4 @ 0.99). Same shape: create → secrets (`GATEWAY_API_KEY`) → push → poll → validate → auto-apply Layer B at the running gate.
2. **Add a keep-warm cron** for the Render fallback (5-min interval, fits inside 750 h/month).
3. **Spin up Oracle Always Free ARM VM** in a region with capacity (try us-ashburn-1, us-phoenix-1, ap-tokyo-1 in that order). Install Docker + Coolify; deploy oc-proxy + Layer W stack as the off-box loop.
4. **Update Layer B** in `opencode.json` to point at the new providers; document the three-provider rotation in README-STACK.md.
5. **Re-run the v13 audit** (`audit-v13-stack.sh` or equivalent) against the new provider set; expect the structural invariants to hold unchanged.

---

## Sources (all retrieved 2026-11-17)

- https://huggingface.co/docs/hub/en/spaces-overview
- https://huggingface.co/pricing
- https://northflank.com/pricing
- https://render.com/docs/free
- https://www.oracle.com/cloud/free
- https://snapdeploy.dev/state-of-free-hosting (verified 28 Sep 2026)
- https://snapdeploy.dev/blog/free-docker-hosting-2026-platforms-compared (Mar 2026, updated Sep 2026)
- https://snapdeploy.dev/blog/free-cloud-deployment-platforms-2026-comparison
- https://coolify.io / https://coolify.io/compare/vercel-alternative
- https://northflank.com/blog/best-platforms-for-long-running-sandbox-environments (Mar 2026)
- https://northflank.com/blog/railway-vs-flyio
- https://www.qovery.com/blog/coolify-alternatives-compared (Sep 2026)
- https://www.stormkit.io/blog/best-self-hosted-vercel-alternatives (Aug 2026)
- https://encore.dev/articles/vercel-alternatives (Nov 2026)
- https://dokploy.com/blog/vercel-alternatives (Oct 2026)
- https://expresstech.io/7-vercel-alternatives-in-2026-no-usage-bills (Jun 2026)
- https://klymentiev.com/blog/huggingface-inference-api (May 2026) — source of the 48-h sleep claim, used as a caveat only
- https://www.reddit.com/r/oraclecloud/comments/1ubk2qy/ (June 2026 ARM update)
- https://oneuptime.com/blog/post/2026-02-08-how-to-set-up-docker-on-an-oracle-cloud-free-tier-instance/ (Feb 2026)
- Superseded by this file: the earlier HF-vs-Vercel-only comparison (prior session, measured 402 on free HF account) has been folded into the broader top-5 analysis above.

---

## Assumptions

- oc-proxy's footprint (single Node process, in-memory stats, no DB required) fits in 512 MB RAM. Verified in prior session's `verify-oc-proxy.sh` 8/8 PASS.
- The user is willing to either pay $9/mo for HF PRO (the prior file's recommendation) or accept a free-tier dance (this file's recommendation). The decision is the user's.
- The 0.75 confidence threshold from smp5.4pd applies; claims below it (A7) are flagged and not load-bearing.
- Live signup tests of each top-5 platform are out of scope for this research task and should be done as the next deployment step.
