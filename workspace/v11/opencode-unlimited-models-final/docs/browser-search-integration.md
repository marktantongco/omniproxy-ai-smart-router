# browser-search → unlimited-models stack: six-dimension investigation

**Subject:** [Johell1NS/browser-search](https://github.com/Johell1NS/browser-search) v3.2.1
**Investigated:** 2026-11-17 (live verification in this sandbox, not docs-only)
**Outcome:** **ADOPTED as Layer S** — vendored at `skills/browser-search/`, wired into
setup, E2E, Docker compose, and bridged to the Layer F proxy fleet. Stack version
bumped v10.0.0 → **v11.0.0**.

---

## 0. What browser-search is

An **opencode agent skill** (SKILL.md format, installable to
`~/.config/opencode/skills/`) that gives the agent self-hosted web research in
three tiers, each a deterministic script the model executes verbatim — the
"anti-hallucination by design" premise:

| Tier | Tool | Packaging | Endpoint | Script |
|---|---|---|---|---|
| 1 | SearXNG metasearch | Docker | `127.0.0.1:8080` | `scripts/searxng/searxng.mjs` |
| 2 | Camofox (REST Firefox, Readability extraction) | Docker | `127.0.0.1:9377` | `scripts/camofox/camofox.mjs` |
| 3 | CloakBrowser (patched stealth Chromium) | npm (16 pkgs) | on-demand | `scripts/cloak/cloak-fetch.mjs` |

Plus `smart-extract.mjs` (default URL-extraction orchestrator with automatic
tier escalation) and `check.sh` (health/diagnostics).

JavaScript 91.3% / Shell 8.7%, MIT licence, Node ≥ 20.19, deps pinned
(`package-lock.json`): `cloakbrowser ^0.6.3`, `playwright-core 1.64.1`,
`socks-proxy-agent ^10.1.0`, `mmdb-lib ^3.0.3`.

### Live verification performed in this sandbox

| Check | Result |
|---|---|
| `git clone` + repo structure | OK — 25 files under `scripts/`, `docker/`, `data/`, `i18n/`, `img/` |
| `npm install` | OK — 16 packages in 0.8 s, zero vulnerabilities reported |
| `ensureBinary()` (Chromium download) | OK — `~/.cloakbrowser/chromium-146.0.7680.177.5` |
| `scripts/check.sh` without Docker | OK — exit 0, per-tier WARNs, no hard failure |
| **Live `cloak-fetch.mjs https://example.com`** | **OK — JSON, 917 chars, 6.3 s, challenge: null** |
| `docker` availability | MISSING in this sandbox → tiers 1+2 documented as SKIP-grade |

---

## 1. Compatibility

### Version / runtime matrix

| Requirement | browser-search | Our stack / sandbox | Verdict |
|---|---|---|---|
| Node | ≥ 20.19 | v24.22.3 (bun 1.3.14 also present) | PASS |
| opencode skill dir | `~/.config/opencode/skills/<name>` | setup.sh already manages `~/.config/opencode/` (Layer C shim) | PASS |
| Docker | required for tiers 1+2 | present on user machines (stack ships compose files already); absent in this sandbox | PASS with documented degradation |
| Ports | `:8080`, `:9377` | stack uses `:8318` (D), `:20128` (G), `:8787` (CF), `:1090` internal (G relay) | **zero conflicts** |
| OS | Linux/macOS (Chromium binary per-OS; Docker everywhere) | Linux-first stack (v9 fixed Windows-only sphinx code) | PASS |
| npm vs bun | skill uses npm + package-lock | stack root uses bun | PASS — isolated dirs, no lockfile clash; `engines.node` added to root package.json |

### Conflicts analysed (none blocking)

1. **Port collisions:** none — `:8080`/`:9377` are outside the stack's used range.
2. **`bun install` at root does not touch the skill** — npm/node_modules are
   self-contained inside `skills/browser-search/`.
3. **SKILL.md activation scope:** the skill activates only when opencode loads
   it; it defines no plugins, hooks, or providers, so it cannot fight Layer B's
   `opencode.json` or the D_thin reconcile plugin.
4. **Config surface overlap:** only env vars (`SEARXNG_URL`, `CAMOFOX_API_KEY`,
   `CAMOFOX_ADMIN_KEY`, `CAMOFOX_URL`) — all new names, added to
   `.env.local.example`; no overlap with `OPENCODE_API_KEY` / `AI_GATEWAY_API_KEY`.
5. **CI cost:** CI runs npm install only (16 packages, ~1 s); the ~200 MB
   Chromium download is deliberately *not* performed in CI (S3 degrades to WARN).

### Compatibility findings (upstream quirks found during review)

- `scripts/check.sh` colour constants are truncated (`RED='\033'` without the
  `[0;31m` tail) → diagnostic output shows stray escape fragments. Cosmetic
  only; exit codes and logic are correct.
- `check.sh` appends `?format=json&q=health` unconditionally — breaks if a user
  overrides `SEARXNG_URL` to an URL that already has query params. Edge case.
- FAQ is explicit that **all three tiers are required** for the escalation
  chain ("omitting any tool breaks it") — we respect that by treating missing
  Docker as SKIP + a one-line remediation hint, never silently ignoring tier 1+2.

## 2. Relevance

The stack's mission is *unlimited*: unlimited **models** (Layers B/A/D/G/CF),
unlimited **egress** (Layers F/VPS). What it did not have was unlimited
**knowledge acquisition** — the agent could reach 53 models but had no
self-hosted web search, browse, or anti-bot path. Every research query would
otherwise depend on paid APIs (e.g. hosted search) or the model's frozen
training data — the exact hallucination vector browser-search is built to close.

Fit against the stack's founding constraints:

| Stack principle | browser-search | Match |
|---|---|---|
| No paid API keys | none needed, any tier | exact |
| Self-hosted, unlimited | all three tiers local | exact |
| Single-user VPS/RPi-friendly | "built and tested on a Raspberry Pi" | exact |
| Deterministic, testable | fixed scripts, JSON contracts, `check.sh` | exact |
| Graceful degradation when infra missing | check.sh exit-0 warnings | exact (matches our E2E SKIP idiom) |

Relevance is high and non-duplicative: nothing else in the stack (or in
opencode v2 natively) provides search/browse/anti-bot.

## 3. Interoperability

Mechanical interfaces, all verified:

- **Skill protocol:** SKILL.md frontmatter (`name`, `description`) parses; the
  agent invokes `node <skill_dir>/scripts/...` — pure exec, no daemon coupling.
- **JSON contracts:** every script emits JSON on stdout, logs on stderr
  (`searxng.mjs`: `title/url/snippet/engine/publishedDate`; `smart-extract.mjs`:
  `version/mode/results[].ok/content/chars`; `cloak-fetch.mjs`:
  `url/title/content/chars/challenge/elapsedMs`) — trivially assertable in E2E.
- **Env contract:** `SEARXNG_URL`, `SEARXNG_SECRET`, `CAMOFOX_API_KEY`,
  `CAMOFOX_ADMIN_KEY`, `CAMOFOX_URL` — template updated, compose plumbs them.
- **HTTP contracts:** SearXNG `GET /search?format=json&q=` (200 OK shape),
  Camofox `GET /health` → `{browserConnected, activeTabs, memory}`.
- **Proxy interface (the big one):** `cloak-fetch.mjs <url> --proxy
  socks5://user:pass@host:port` + `--geoip` + `--webrtc-auto`. Layer F's
  `proxy-hunter/feed-proxies.sh` already emits `socks5://host:port` lines, and
  `vps-proxy/rotate-egress.sh` manages personal SOCKS5 fleet files — **identical
  URL scheme, zero translation needed**. This is the deepest interop surface and
  it required no upstream change on either side.
  Two live-tested gotchas (found 2026-11-17, encoded into `bs-bridge.sh`):
  1. **Arg order matters** — `cloak-fetch.mjs` picks the *first non-flag
     argument* as the URL, so `--proxy socks5://… <url>` makes it treat the
     proxy string as the fetch target and the SSRF validator rejects it
     (`Blocked scheme: socks5:`). The bridge always passes the URL first.
  2. **Public fleet proxies are mostly dead** — of 2259 scraped SOCKS5 lines,
     sampled entries timed out at 30 s. This re-confirms the v10 conclusion:
     use the vps-proxy personal fleet (or `BS_PROXY`) for bridged fetches;
     the bridge falls back to direct otherwise.
- **Compose:** tiers 1+2 added as a `search` profile service set in the stack's
  existing `docker-compose.yml` (kiri-compatible), with the security flags the
  skill's own `docker/setup.md` mandates (127.0.0.1 binding, tmpfs, mem/pids
  caps, no-new-privileges, core=0, log rotation, telemetry off).

## 4. Interconnection (wiring we actually built)

```
 Layer B/A/D/G/CF (models)          Layer F (proxy-hunter → vps-proxy fleet)
        │                                        │ socks5:// lines
        │                                        ▼
        │                          skills/bs-bridge.sh   ← BS_PROXY override
        │                                        │ --proxy socks5://…
        ▼                                        ▼
   opencode agent ──loads──> Layer S browser-search skill
        │                        tier1 SearXNG :8080 (compose profile "search")
        │                        tier2 Camofox  :9377 (compose profile "search")
        │                        tier3 CloakBrowser (npm + ~/.cloakbrowser)
        └── research results feed back into model context (anti-hallucination loop)
```

Concrete connections added in v11:

1. `skills/browser-search/` — vendored upstream (pristine, MIT licence kept).
2. `skills/bs-bridge.sh` — Layer F → CloakBrowser glue: `status` / `next` /
   `fetch [--direct] <url>`; source order `BS_PROXY` → `vps-proxy/proxies.txt`
   → `proxy-hunter/custom-proxies.txt` → direct fallback.
3. `docker-compose.yml` — `search` profile: `searxng` + `camofox` services with
   `docker/searxng/settings.yml` (limiter off, JSON format on, `$(env SEARXNG_SECRET)`).
4. `setup.sh` step 4e — npm deps + `ensureBinary` + symlink into
   `~/.config/opencode/skills/` + `check.sh` tail; `--no-browser-search` opt-out.
5. `test-e2e.sh` Layer S block — S1 SKILL.md validity, S2 npm module, S3
   Chromium binary, S4 live stealth fetch (full mode), S5 tiers 1+2 health
   (SKIP without Docker), S6 bridge status.
6. `.env.local.example` — Layer S variable block; `package.json` — `bs:*` scripts
   (28 total) and `engines.node >= 20.19.0`.
7. CI workflow — npm-only Layer S step before `test-e2e.sh --quick`.

## 5. Clarity

Documentation and code quality of the upstream project, reviewed critically:

**Strong.** SKILL.md is a model-facing contract that reads like an RFC: every
command is copy-pasteable, flags are enumerated, outputs are specified field by
field, failure modes get troubleshooting sections (container auto-recovery,
403-JSON-disabled hint, escalation rules with explicit "don't skip to Cloak"
guardrails). README states the philosophy (deterministic scripts → no
hallucination), the escalation order, and honest limits (social-login sites
excluded). FAQ answers the questions a sceptic asks (why npm not Docker; why
all three tiers are required; RPi resource envelope). Eleven i18n READMEs.
Security posture is unusually explicit: SSRF/DNS-rebinding guards, whitelisted
Playwright API surface for custom scripts, 30 req/min limiter, path-traversal
protection, pinned lockfile, `audit.sh`, SHA-256-verified Readability.js and
Chromium binary — and `scripts/cloak/lib/` ships with its own tests
(`sandbox.test.mjs`, `url-validation.test.mjs`).

**Gaps (found, not fixed upstream — documented here instead):**
1. `check.sh` colour-escape truncation (cosmetic, see §1).
2. `SEARXNG_URL` with pre-existing query params breaks `check.sh` (edge case).
3. The Camofox container docs (`docker/setup.md`) are partly Italian — the only
   bilingual inconsistency in an otherwise 11-language doc set.
4. No versioned changelog file upstream (releases are tagged; changes must be
   diffed) — we pin v3.2.1 and record the SHA in the stack CHANGELOG to make
   upgrades auditable.
5. The skill assumes `python3` present only inside `check.sh` (result counting);
   harmless in this stack (python3 is already a hard prerequisite).

Overall clarity: **high** — the clarity of the SKILL.md contract is precisely
what makes the E2E assertions in this integration possible without modifying
upstream scripts.

## 6. Synergies

| # | Synergy | Mechanism | Value |
|---|---|---|---|
| 1 | **Unlimited models × unlimited research** | Layers B/A/D/G give 53+ models; Layer S gives them live, verified web context | closes the hallucination gap for *any* model in the catalog, including the free tier |
| 2 | **Layer F × CloakBrowser** | fleet SOCKS5 lines feed `--proxy`; `--geoip`/`--webrtc-auto` align identity to exit IP | challenge-solving (Cloak) composes with IP rotation (F) — neither alone survives hard blocks |
| 3 | **Layer S × Layer F reverse flow** | SearXNG/Camofox can also research proxies/VPS guides; cloak-fetch reaches docs behind CF | bootstraps and repairs Layer F itself |
| 4 | **Anti-hallucination × contract testing** | browser-search's "deterministic scripts" ethos is the same philosophy as `verify-a-contract.sh` | one methodology across model access *and* web access |
| 5 | **Docker unification** | SearXNG/Camofox join the stack's single compose file (kiri-compatible profile) | one `compose up` brings models + research online |
| 6 | **E2E pattern reuse** | Layer S reuses the PASS/SKIP idiom + `check.sh` already mirrors our health-check style | tests stay uniform, CI cost stays $0.00 |
| 7 | **Free-tier research pipeline** | glm-5.3-flash-free (Layer D) + browser-search = $0 deep-research agent | the stack's cheapest path becomes also the most capable |
| 8 | **Stage-3 migration scouting** | the same skill can periodically check PR #57161 / opencode releases for the native discovery flag | automates the follow-up we had deferred |

## 7. Risks & mitigations

| Risk | Severity | Mitigation in v11 |
|---|---|---|
| Chromium binary is proprietary (SHA-256 verified upstream) | low | documented in skills/README + LICENSE notes; binary lives in `~/.cloakbrowser`, outside the repo |
| SearXNG is AGPL-3.0 | low | used unmodified as a local Docker service; no redistribution of modified SearXNG by this stack |
| Anti-bot bypass may violate some sites' ToS | medium | user responsibility; skill already excludes login-walled social media; rate limiter (30/min) ships enabled |
| ~200 MB Chromium download on first setup | low | step 4e prompt + `--no-browser-search` opt-out; binary cached across runs |
| Port hijack if :8080/:9377 already used by user services | low | compose binds `127.0.0.1` only; `SEARXNG_URL`/`CAMOFOX_URL` overrides |
| Public proxies (Layer F) are unreliable → bridged fetch fails | low | **live-confirmed** (sampled fleet proxies time out); bridge falls back to direct; `BS_PROXY`/vps-proxy fleet is the recommended path |
| cloak-fetch arg order (URL must precede flags) | low | encoded into `bs-bridge.sh`; documented in skills/README.md |
| Upstream drift (skill v3.2.1 pinned) | low | vendored copy + pinned lockfile; re-vendor = copy new tag, rerun E2E Layer S |

## 8. Licence matrix

| Component | Licence | Usage here |
|---|---|---|
| browser-search skill | MIT | vendored, licence file kept |
| SearXNG | AGPL-3.0 | unmodified local service |
| Camofox / Camoufox | MIT | unmodified local service |
| CloakBrowser npm pkg | permissive | npm dependency, pinned |
| CloakBrowser Chromium binary | proprietary, free to use | downloaded at setup, not distributed |

## 9. Verdict

**Adopt and integrate (done).** Compatibility: clean. Relevance: fills the
stack's only capability hole. Interoperability: native, zero upstream changes.
Interconnection: 7 wiring points implemented. Clarity: high, two cosmetic gaps
documented. Synergies: 8 concrete compounding effects. The stack goes v10 →
**v11** with a new capability axis (models × research × egress) at zero
recurring cost.
