# oc-proxy hosting: HF Space vs Vercel — compare, critique, confidence-scored

**Date:** 2026-11-17 · **Framework:** smp5.4pd (Mode: Builder/Systematic) · **Confidence threshold:** 0.75 — displayed, per explicit request
**Question:** *"Do I still need Vercel with HuggingFace? Or is HuggingFace sufficient?"*

---

## Verdict (one line)

**On a PRO account: HF alone is sufficient — drop Vercel. On the current free account (`Markywinning`): HF cannot host oc-proxy at all today, so a serverless/VPS path is still needed until PRO is enabled.** Which branch you are in is not an opinion — it was measured (HTTP 402, evidence below).

---

## Decision matrix

Criteria scored against oc-proxy's actual workload: **long agentic SSE streams** (minutes-long), **zero-dependency Node**, **$0 model cost** (free-tier gateway — infrastructure cost should stay near $0).

| Criterion | Vercel (serverless) | HF Docker Space | HF Jobs | Free VPS |
|---|---|---|---|---|
| Per-request duration ceiling | ⚠️ 300 s Hobby (hard max), 800 s Pro, 1800 s beta¹ | ✅ **no platform kill** (long-running container) | ⚠️ 30 min default, configurable² | ✅ none |
| Agentic streaming fit | ⚠️ works via the soft-deadline `finish_reason:"length"` chaining built into oc-proxy³ | ✅ **best** — unbroken streams + raised deadlines | ⚠️ URL/port semantics built for batch, not a stable gateway | ✅ best (same as Space) |
| Available on this account **today** (2026-11-17, measured) | ❌ no Vercel token in scope | ❌ **HTTP 402 — PRO required**⁴ | ❌ **HTTP 402 — credit balance required**⁵ | ✅ already documented in stack (vps-proxy) |
| 24/7 cost | $0 (Hobby) | $0 compute **with PRO** ($9/mo sub)⁶ | ≈ $7.30/mo cpu-basic ($0.0002/min)² | $0–$5/mo (free tiers exist) |
| Idle behavior | scale-to-zero, cold ~0.5–2 s | **sleeps after ~48 h inactivity** on free cpu-basic; first request pays cold start⁷ | job ends at timeout; rerun needed | always on |
| Ops surface | lowest (git-push deploy) | low (git-push + secrets UI) | medium (job lifecycle) | highest (you own the box) |
| **Best cell per row** | streaming-fit fallback | **runtime model winner** | batch only | **works today, no caps** |

Footnotes / evidence:

1. Vercel Functions limits (fluid compute, docs updated 2026-08): *Hobby: 300 s default and maximum; Pro/Enterprise: 300 s default, 800 s maximum, 1800 s extended (beta)* — https://vercel.com/docs/functions/limitations
2. HF Jobs guide: default timeout 30 min, `timeout="2h"…"d"` supported; cpu-basic priced **$0.0002/min ($0.01/hr)**; ports reachable via the Jobs proxy (`expose` = token-protected, `expose_public` = open). Note: the installed `huggingface_hub` 1.9.2 does **not** yet expose these kwargs — docs are ahead of the client. https://huggingface.co/docs/huggingface_hub/en/guides/jobs
3. Upstream oc-proxy itself ships `SOFT_DEADLINE_MS`/`ABSOLUTE_DEADLINE_MS` that end a stream gracefully with `finish_reason:"length"` so agent loops auto-continue — i.e., the Vercel cutoff is mitigated, not fatal. Upstream README: *"maxDuration: 60 only fully applies on the Pro plan… For long runs, consider an HF Space / VPS instead."*
4. **Measured 2026-11-17**: `POST /api/repos/create {"type":"space","sdk":"docker"}` → `402` *"Static Spaces are free for everyone, but hosting Gradio and Docker Spaces on free cpu-basic requires a PRO subscription."* Corroborated: HF forum 2026-07-08 ("Docker SDK now marked as Paid"), 2026-09-16 ("Docker Spaces now require a paid plan… only Static Spaces stay free"). **Contradiction flagged:** HF's pricing page still lists cpu-basic as FREE — stale marketing page vs runtime enforcement.
5. **Measured 2026-11-17**: `POST /api/jobs/Markywinning` → `402` *"Pre-paid credit balance is insufficient."* Account: `isPro:false`, `canPay:false`.
6. PRO pricing per huggingface.co/pricing (individual plan).
7. HF docs + forum: free cpu-basic Spaces auto-sleep after ~48 h inactivity; a visitor/request restarts them. Whether PRO removes sleep on cpu-basic is **not confirmed** (confidence 0.6) — keep-warm ping is the standard mitigation either way.

---

## Claim-by-claim critique with confidence scores

| # | Claim (from your instruction set) | Grade | Confidence | Reasoning |
|---|---|---|---|---|
| C1 | "HF's lack of maxDuration makes it strictly better for agentic streaming" | ✅ True **as a runtime-model statement** | **0.9** | A long-running container beats a 300/800 s serverless ceiling for minute-long agent turns. This is why the Space Dockerfile raises deadlines to 300 s/330 s per content. |
| C2 | "…strictly better" (universally, on a free account) | ❌ False **today** | **0.97** | Measured 402 on Space creation and Jobs. Access-gated beats runtime-better: a runtime you cannot create is worth 0. The claim holds only for PRO (or grandfathered) accounts. |
| C3 | "Consider dropping the Vercel path entirely from your docs" | ⚠️ Conditional | **0.8 (PRO branch) / 0.95 (free branch: keep fallback)** | If PRO: agree — one target, one thing to maintain, and Layer B then has exactly one hosted base URL. If staying free: disagree — Vercel (or the already-documented VPS fleet) is the only *working* path, and the stack's own Layer D (`:8318`) already covers local CLI use. |
| C4 | "Pin OC_PROXY_REF to the exact SHA" | ✅ Implemented and verified | **0.99** | `install-oc-proxy.sh` + `deploy-oc-proxy-hf.sh` pin `2a41370e4ee121796bdbf65a2efeae99e80b58d1`; provenance asserted byte-exact at deploy time. Upstream has no releases/pins — without this, "upstream drift can't surprise you" is not enforceable. |
| C5 | "Strategic — point a hosted agent at your Space with web research; the whole loop runs off-box" | ✅ Sound architecture | **0.85** | Implemented as `examples/index.oc-proxy-agent.ts` (Layer W research → Layer P gateway). Residual risk: upstream free tier can rotate/kill the fingerprint contract at any time (upstream README's own caveat), and 429 `FreeUsageLimitError` is routine under load. |
| C6 | "set GATEWAY_API_KEY in Space secrets" | ✅ Correct and mandatory | **0.95** | Verified locally: without the key, chat is open; with it, unauthenticated POST → 401 (contract test P4). Upstream README explicitly warns: *"Don't expose publicly without GATEWAY_API_KEY."* |

---

## What was executed (evidence-first, this session)

| Step | Result |
|---|---|
| smp5.4pd profile + skills.sh + find-skills/parallel-findall located | ✅ (vercel-labs/skills; parallel-web/parallel-agent-skills) |
| oc-proxy README step-by-step review (upstream `2a41370e`) | ✅ Vercel-functions app, zero deps, fingerprint cloak, soft-deadline design |
| `make-hf-space.sh --check` | ✅ 9/9 packaging assertions |
| **Packaging bug found & fixed** | `server.js` resolves handlers at `<dir>/upstream/` but the Space copies them to `/app` — Space would have booted and died. Fixed: `ENV OC_PROXY_UPSTREAM_DIR=/app` in the generated Dockerfile; rebuilt + re-checked ✅ |
| `verify-oc-proxy.sh` (full) | ✅ **8/8 PASS** incl. live fingerprint proof (429 `FreeUsageLimitError` = accepted) and 22 live `*-free` model ids |
| HF whoami / create Space / secrets | ⚠️ whoami ✅ (`Markywinning`); create → **402 PRO required** |
| HF Jobs balance test | ⚠️ **402 insufficient credits** |
| Deploy pipeline | ✅ `oc-proxy/deploy-oc-proxy-hf.sh` — the full checklist as one command (create → secrets → push → poll → validate → **auto-apply Layer B only at the RUNNING gate**) |
| Layer B manual edit | ⛔ Intentionally **not** applied: the stack invariant (README-STACK: *"add this only when your Space is live, so the D_thin reconcile never sees ghost models"*) forbids shipping a provider whose baseURL is not live. Auto-apply is wired into the pipeline instead. Confidence 0.9 that dead-provider-now is the wrong move. |
| Tarball | rebuilt `v14-unified-stack.tar.gz` (+SHA256) with Layer P tooling, upstream code excluded (no LICENSE upstream — NOTICE §8) |

## Decision tree (what to do next)

```
Enable PRO ($9/mo) on the HF account?
├── YES → HF_TOKEN=<token> bash oc-proxy/deploy-oc-proxy-hf.sh
│         → Space live in ~3–5 min, Layer B auto-applied, Vercel dropped (C3 @ 0.8)
└── NO  → keep the working free paths the stack already ships:
          Layer D (:8318, local CLI)  ·  Vercel (300 s cap, soft-deadline chaining)  ·
          VPS fleet (vps-proxy/, no caps)  —  revisit when PRO is enabled
```

## Assumptions

- The provided HF token's account is the intended deployment target (`Markywinning`).
- cpu-basic (2 vCPU / 16 GB) is acceptable hardware for oc-proxy (zero deps, in-memory stats — consistent with README-STACK).
- The upstream `*-free` fingerprint contract stays valid (it was verified live today, P3 PASS-on-429).

## ⚡ Next Step

`HF_TOKEN=<PRO token> bash oc-proxy/deploy-oc-proxy-hf.sh` — everything downstream (secrets, push, wait, validation, Layer B) is already automated and locally validated via `--check`.
