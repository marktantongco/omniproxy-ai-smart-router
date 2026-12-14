# browser-search × v10 Unified Stack — Integration Investigation

**Date:** 2026-11-17
**Subject:** [Johell1NS/browser-search](https://github.com/Johell1NS/browser-search) v3.2.1 (546★, 42 forks, 76 commits, MIT, latest release 2026-10-22)
**Against:** opencode-unlimited-models-final (v10 unified stack, 8 layers)
**Method:** full clone → dependency audit → sandbox install → 6-assertion contract test → egress interop probe → five-dimension analysis
**Verdict: INTEGRATED — 6/6 contract assertions PASS.** Adopted as **Layer W** in v12.0.0.

> **Reconciliation note.** An earlier same-day pass (released as v11.0.0) had
> adopted browser-search as "Layer S" at `skills/browser-search/`, with a
> Layer F bridge, docker-compose `search` profile, and a six-dimension doc.
> This investigation independently re-verified everything live — including
> two capabilities v11 could not exercise: the SearXNG search tier (run
> natively, no Docker, 20 results/query) and the full E2E anti-hallucination
> loop (search → extract, 8,548 chars). v12.0.0 merges v11's artifacts
> (bs-bridge.sh, docker profile, E2E block) into the root-level `browser-search/`
> layout and supersedes the v11 analysis doc.

---

## 1. What browser-search actually is

A **skill for AI agents** (not a library, not a service): a `SKILL.md` plus
deterministic Node scripts that give any agent — including opencode v2, for
which the SKILL.md is natively written — three escalating tiers of web access:

| Tier | Tool | Runtime | Purpose | Cost |
| --- | --- | --- | --- | --- |
| 1 | SearXNG | Docker (or native Python) on :8080 | metasearch (Google, Bing, DDG, Wikipedia…), JSON results | free, unlimited |
| 2 | Camofox / smart-extract | Docker on :9377 (fallback: Cloak) | URL content extraction, Readability.js (~70% token savings), a11y snapshots (~90% smaller than HTML) | free |
| 3 | CloakBrowser | npm + Chromium (~700 MB) | stealth browsing; clears Cloudflare, Turnstile, Akamai, DataDome, Imperva, PerimeterX, DDoS-Guard | free |

Key design point: **every command is a rigid script**. The model picks the
command; it cannot mis-type it or mis-parse the output (JSON on stdout, logs
on stderr). The README's claim — "eliminates model hallucinations, even with
the cheapest models" — is an architectural property, not a prompt hint.

## 2. Compatibility — PASS (full)

| Check | Result | Evidence |
| --- | --- | --- |
| License | MIT + MIT — vendoring into the MIT-licensed stack is clean; LICENSE preserved in `browser-search/` | repo LICENSE + stack LICENSE |
| Runtime | requires Node ≥ 20.19 / 22.12 for CloakBrowser 0.6; stack ships Node 24.22.3 → compliant | `node --version` = v24.22.3 |
| Dependencies | 4 npm deps (`cloakbrowser ^0.6.3`, `playwright-core 1.64.1`, `mmdb-lib`, `socks-proxy-agent`), exact-pinned + lockfile, 0 vulnerabilities on install | `npm install`: "added 16 packages, 0 vulnerabilities" |
| Ports | SearXNG :8080, Camofox :9377 — no collision with Layer D (:8318), G (:20128), CF (:8787) | `ss -tlnp` audit |
| Config | pure env (`SEARXNG_URL`, `CAMOFOX_API_KEY`, `BROWSER_SEARCH_HOME`, `SEARXNG_TIMEOUT_MS`) — zero overlap with Layer B's `opencode.json` or Layer C's shim config | SKILL.md + script source |
| OS | Linux-first (also macOS/Windows via npm); stack is Linux-targeted → aligned | repo + stack docs |
| Upstream hygiene | v3.2.1 released 2026-10-22, active maintenance (stuck-browser recovery fix in latest commit), security-hardened `.npmrc`, SSRF/sandbox/rate-limit protections built in | repo history + README Security section |

Only friction: Docker absence in the target sandbox disables tiers 1–2
*as Docker containers*. Resolved (see §4) by a native SearXNG path the stack
now ships — compatibility restored without Docker.

## 3. Relevance — HIGH (fills the stack's one capability gap)

The v10 stack answers **"which model handles this request, at what cost, via
which route"** — 53 Console models, Zen free-tier bypass, proxy failover. It
deliberately says nothing about **"what does the model know"**. That gap is
costly precisely because of the stack's own strategy: its economic core is
routing to the *cheapest* capable model (~$0.0006/req paid, $0 free-tier), and
cheap models hallucinate most when asked factual/recent questions.

browser-search is a near-perfect counterweight:

- **Same user, same tool** — it is written for opencode's SKILL.md format and
  lists `opencode` in its topics; zero adaptation needed.
- **Anti-hallucination is structural** — deterministic scripts + mandatory
  "search first, answer second" workflow in SKILL.md.
- **Freshness** — `--time-range` flags map directly to the stack's use case
  (model catalog changes, pricing, upstream releases — the exact questions the
  stack's own docs tell users to verify against live sources).
- **No overlap** — nothing in the stack does web search/browse; the two are
  strictly complementary. Relevance is not incidental: it is the missing layer.

## 4. Interoperability — PASS (verified, not assumed)

Interconnection points, each exercised in this investigation:

1. **Skill discovery (W → B).** SKILL.md placed at `.agents/skills/browser-search/`
   (project-local) or `~/.config/opencode/skills/browser-search` (global) is
   auto-picked-up by opencode v2. Verified install of the project-local path.
2. **Engine config (W → SearXNG).** `SEARXNG_URL` env override validated: the
   deterministic script ran against a locally launched engine (20 JSON
   results/query). No config files to merge — env only.
3. **Egress sharing (W → F/G/CF).** `cloak-fetch.mjs --proxy
   socks5://127.0.0.1:20128` correctly plumbs the SOCKS5 proxy into Chromium.
   With no proxy running it fails gracefully (`ERR_PROXY_CONNECTION_FAILED`,
   structured JSON error — no crash), proving the flag path; with Layer G's
   sing-box egress or a Layer F VPS proxy up, protected-site browsing routes
   through the same exit IP as model traffic.
4. **Health checks (W → ops).** `check.sh` probes over HTTP, not just Docker —
   it correctly reported `SearXNG: running` against the *native* engine and
   `Camofox: stopped/missing` for the absent container. Accurate in mixed
   installs.
5. **Native engine (no Docker).** The stack ships
   `browser-search/searxng-settings.yml` (JSON format on, limiter off,
   127.0.0.1 bind) plus an install recipe; `verify-browser-search.sh`
   auto-launches the engine from `$SEARXNG_SRC`. Docker remains the
   recommended path for full 3-tier (Camofox included).

**Interop surface summary:** 1 skill dir + 3 env vars + 2 ports + 1 optional
proxy flag. Nothing else. Compare with the stack's other layers (D: binary +
config + ports; G: systemd units) — browser-search is the *lightest* touch
integration in the bundle.

## 5. Interconnected clarity — HIGH

How easy is it to see and reason about the interconnections? Very.

- **One doc per seam.** Upstream README/SKILL.md are unusually precise (exact
  commands, exact failure modes, exact env vars — including the `npx skills
  add` doesn't-run-npm-install gotcha and the SearXNG `formats: [json]`
  requirement). The stack adds exactly one new doc (`browser-search/README-STACK.md`)
  with an interconnection table — no doc sprawl.
- **Explicit escalation semantics.** `smart-extract.mjs` reports its mode in
  the output (`mode: "camofox"` / `"full-auto"` / `"fallback"`), so an agent
  (or human) always knows which tier served the request. Clarity is enforced
  at runtime, not just documented.
- **Bounded failure modes.** Each tier degrades to the next deterministically;
  `check.sh` + `verify-browser-search.sh` distinguish install-state vs
  runtime-state. During this investigation every failure (missing engine,
  dead proxy, absent Docker) produced a *named, actionable* error.
- **No hidden state.** No background daemons of its own (tiers 1–2 are
  services it *uses*, tier 3 is per-invocation). Nothing to orphan, nothing
  to babysit — unlike Layer G's watchdog fleet.

Weak spots (upstream, non-blocking): the `npx skills add` path hides the
mandatory manual `npm install` (documented but easy to miss — the SKILL.md
must repeat it twice); CloakBrowser downloads a proprietary Chromium binary
from cloakbrowser.dev (SHA-256 verified, but a supply-chain trust decision the
stack doc now flags explicitly).

## 6. Synergies — STRONG (three concrete 1+1>3 effects)

1. **Cost × accuracy compounding.** Stack's economic thesis = cheapest capable
   model per request. browser-search's thesis = deterministic tools make model
   cleverness irrelevant for research. Combined: the $0 free-tier models can
   now produce *verified* research answers — each stack strengthens the other's
   core value proposition. Neither achieves this alone.
2. **One egress, one identity.** Model traffic (Layers D/G/F/CF) and browsing
   traffic (Layer W via `--proxy`) can share the same SOCKS5/edge exit. Consistent
   IP across chat + browsing reduces challenge triggers *and* collapses two
   proxy pools into one operational surface.
3. **Anti-hallucination closes the loop the contract tests opened.** The stack
   already enforces "A only adds, never overwrites" on model metadata (never
   trust, always verify). browser-search enforces the same epistemic discipline
   on *content* (never guess, always search). The bundle now has a uniform
   "verify, don't assume" architecture across models and facts.

Secondary synergies: SearXNG's `unresponsive_engines` reporting complements the
stack's proxy-health tooling (both expose degradation explicitly); the
~70% token savings from Readability extraction directly reduce cost *per
research turn* on metered paid models — the two layers save money twice.

## 7. Test evidence (this investigation)

```
Layer W contract (verify-browser-search.sh, full mode):
  W1 SearXNG engine reachable on :8080                 PASS
  W2 tier-1 search returned 20 JSON results            PASS
  W3 tier-2 extraction via CloakBrowser (917 chars)    PASS
  W4 cloak-fetch cleared cloudflare.com (9,579 chars)  PASS
  W5 E2E loop: search → github.com/... → 8,548 chars   PASS
  W6 check.sh health report accurate                   PASS
  --quick mode: 3 PASS / 0 FAIL / 3 SKIP (~20 s)

Egress interop probe:
  --proxy socks5://127.0.0.1:20128 → Chromium receives proxy,
  clean structured failure when pool is down (flag path verified)

CloakBrowser runtime: cloakbrowser 0.6.3, Chromium 146.0.7680.177.5
Engine: searxng master (2026-10), native Python, JSON API verified
```

## 8. Limitations & residual risks

- **Camofox tier needs Docker** — degraded to tier 3 (Cloak) in Docker-less
  environments; ~1–3 s per-request startup instead of ~0 ms warm API.
- **CloakBrowser binary is proprietary** (~700 MB from cloakbrowser.dev,
  SHA-256 checked, license-key-free tier used).
- **SSRF protections** block internal IPs by design — the skill cannot fetch
  `127.0.0.1:*` services (SearXNG scripts handle localhost separately).
- **Rate limiting** 30 req/min built into cloak-fetch (by design; `--no-rate-limit` exists but is discouraged).
- **Read-only** by design (except screenshots); no logins/paywalls/social media.

## 9. Final verdict

| Dimension | Grade | One-line summary |
| --- | --- | --- |
| Compatibility | **PASS (full)** | MIT+MIT, Node-compliant, no port/config collision |
| Relevance | **HIGH** | the stack's missing capability layer, aimed at its cheapest-model strategy |
| Interoperability | **PASS (verified)** | env + ports + skill dir + proxy flag, all exercised |
| Interconnected clarity | **HIGH** | one doc, one test, explicit runtime escalation modes |
| Synergies | **STRONG** | cost×accuracy compounding, shared egress, uniform verify-don't-assume architecture |

**Action taken:** vendored as Layer W (v10.1.0) with contract test, setup hook,
native-engine fallback, and README/CHANGELOG integration. Upstream is healthy
and actively maintained — revisit on major SKILL.md format changes only.
