# Changelog

All notable changes to this bundle are documented here.
Format loosely follows [Keep a Changelog](https://keepachangelog.com/).

## [11.0.0] — 2026-11-17

### Added
- **Layer S — browser-search skill** (`skills/browser-search/`). Vendored from
  [Johell1NS/browser-search](https://github.com/Johell1NS/browser-search) v3.2.1
  (MIT, upstream unmodified). Gives every model in the stack self-hosted web
  research in three tiers with automatic escalation: SearXNG metasearch (Docker,
  :8080), Camofox REST Firefox (Docker, :9377), CloakBrowser stealth Chromium
  (npm + ~/.cloakbrowser binary). Deterministic scripts — anti-hallucination by
  design. Verified live: npm install (16 pkgs, 0 vulns), Chromium binary, real
  cloak-fetch of example.com (917 chars, 6.3s), check.sh graceful degradation.
- **Layer F→S bridge** (`skills/bs-bridge.sh`). Routes CloakBrowser through the
  stack's proxy fleet: source order `BS_PROXY` → `vps-proxy/proxies.txt` →
  `proxy-hunter/custom-proxies.txt` → direct fallback. Composes challenge-solving
  (CloakBrowser) with IP rotation (Layer F) — neither survives hard blocks alone.
  Commands: `status` / `next` / `fetch [--direct] <url>`.
- **Layer S docker services** (docker-compose.yml `search` profile):
  `searxng` (:8080, settings in `docker/searxng/settings.yml` — limiter off,
  JSON format on, `$(env SEARXNG_SECRET)`) and `camofox` (:9377, pinned image
  1.18.1 with the security flags from upstream docker/setup.md: 127.0.0.1 bind,
  tmpfs, mem/cpus/pids caps, no-new-privileges, core=0, log rotation, crash
  reports off). `docker compose --profile search up -d`.
- **Layer S E2E block** (test-e2e.sh `--layer s`, 6 checks): SKILL.md validity,
  cloakbrowser module, Chromium binary, live stealth fetch (full mode), tiers
  1+2 health (SKIP-grade without Docker), bridge status. New `--skip-s` flag.
- **Setup step 4e** (setup.sh): browser-search install — npm deps + ensureBinary
  + symlink into `~/.config/opencode/skills/browser-search` + check.sh tail.
  Opt out with `--no-browser-search`.
- **Investigation report** (`docs/browser-search-integration.md`). Six-dimension
  analysis of the adoption: compatibility (zero port conflicts, version matrix,
  5 upstream quirks found), relevance (fills the stack's only capability hole),
  interoperability (proxy URL scheme identical to Layer F), interconnection (7
  wiring points), clarity (high; 2 cosmetic gaps), synergies (8 compounding
  effects), risk + licence matrix.
- **Layer S env vars** (.env.local.example): `CAMOFOX_API_KEY`, `CAMOFOX_ADMIN_KEY`,
  `SEARXNG_SECRET`, `SEARXNG_URL`, `CAMOFOX_URL`, `BS_PROXY`.
- **bun run shortcuts**: `bs:setup`, `bs:check`, `bs:bridge`, `bs:compose:up`,
  `bs:compose:down`, `test:bs` (28 scripts total).
- **CI**: Layer S npm-only step (no Chromium download, no Docker needed) before
  `test-e2e.sh --quick`.

### Changed
- Stack mission: "unlimited models" → "unlimited models + unlimited research".
- E2E quick mode now covers 7 layers (~20s); full mode covers 8 + live fetch.
- `package.json` engines now pin `node >= 20.19.0` (browser-search requirement).
- README: Layer S section in architecture + directory layout + validation table
  row; QUICKSTART/INSTALL: Layer S paths; LICENSE: browser-search attribution;
  CONTRIBUTING: Layer S test rows.

### Fixed
- `test-e2e.sh` Layer S bridge check captures bridge output before grepping —
  `grep -q` on a live pipe SIGPIPE-kills the producer (exit 141) under
  `set -o pipefail`; captured-first is race-free.
- `bs-bridge.sh next`: same SIGPIPE class — `grep | head -1` returns 141 even
  on a match; replaced with `grep -m1`.
- `bs-bridge.sh fetch`: `cloak-fetch.mjs` takes the first non-flag arg as the
  URL, so the proxy flag must come AFTER the URL (live-verified: proxy-first
  invocation is rejected by the SSRF validator as `Blocked scheme: socks5:`).

### Notes
- Docker tiers verified by health-contract only in this sandbox (no Docker
  available); compose service definitions follow upstream docker/setup.md
  exactly. Tier 3 (CloakBrowser) verified end-to-end live.
- Upstream quirks documented (not patched upstream): check.sh truncated ANSI
  colour constants (cosmetic); SEARXNG_URL with pre-existing query params breaks
  check.sh's health probe (edge case); docker/setup.md is partly Italian.

## [10.0.0] — 2026-11-15

### Added
- **Layer CF — Cloudflare Workers proxy** (`cf-worker-proxy/`). HTTP forward proxy
  running on Cloudflare's edge (300+ locations). Each request automatically hits
  a different edge IP → automatic IP rotation without any VPS. 100K requests/day
  free. No credit card needed. Deploys in 30 seconds with `npx wrangler deploy`.
  Validated: proxied 53 opencode Console models + kimi-k3 chat completion through
  the CF Hong Kong edge (HKG). `X-Proxy-Edge` header proves edge routing.
- **Unified E2E test** (`test-e2e.sh`). Validates all 8 layers in one command:
  B (config), A (Console), D (proxy), D_thin (plugin), G (zen-unlimited),
  F (proxy-hunter), CF (Workers), and the 9/9 contract test. Supports `--quick`
  (skips CF + G for ~15s CI runs), `--layer <name>`, `--skip-cf`, `--skip-g`.
- **VPS proxy fleet guide** (`vps-proxy/FREE-VPS-PROXY-GUIDE.md`, 10KB). Documents
  10 free-tier cloud VPS providers (Oracle, GCP, AWS, Azure, Fly.io, Koyeb, Render,
  Northflank, GitHub Codespaces, Cloudflare Workers) with step-by-step deployment
  instructions for each. Includes architecture diagram and 3 integration options.
- **VPS proxy automation** (`vps-proxy/deploy-proxy.sh` + `rotate-egress.sh`).
  `deploy-proxy.sh` SSHes into any VPS, installs sing-box, configures SOCKS5,
  starts the service, opens the firewall, detects public IP, prints integration
  instructions. `rotate-egress.sh` manages the fleet: list, add, remove, test
  (TCP + SOCKS5 handshake), generate (outputs for zen-unlimited/ProxyPool/Magiszonekk),
  disable-public (disables public proxy scanning).
- **Proxy-hunter CLI** (`proxy-hunter/proxy-hunter.py` + `feed-proxies.sh`). CLI
  port of the cmalf.github.io/web-tools/proxy-hunter/ browser tool. Fetches from
  5 public feeds (Roosterkid, TheSpeedX, Hookzof), dedupes, outputs TXT/JSON/YAML.
  Fetched 2,733 SOCKS5 proxies in testing.
- **zen-unlimited Linux port** (`zen-unlimited-linux/`). Reverse-engineered the
  Windows-only d1alect-tech/opencode-zen-unlimited using the leanrea REA
  methodology. Patched setup.ts to call the new bash installer on Linux. Created
  systemd user units (oc-singbox/oc-relay/oc-gateway/oc-watchdog) + get-singbox.sh
  for Arch/Omarchy. Boot-tested: gateway returns 24 models (dual-id format),
  contract test 9/9 PASS.
- **kiri integration** (`kiri/` + `Dockerfile` + `docker-compose.yml`). Containerized
  the entire stack via kiri (fast Docker Desktop alternative, 22ms start). Dockerfile
  builds a single image with all layers. supervisord manages 3 daemons.
  docker-compose.yml exposes :8318 + :20128.

### Changed
- Public proxy scanning **disabled by default**. ProxyPool's 422-source scan is
  set to `scanMode: "off"`. The `vps-proxy/rotate-egress.sh disable-public` command
  applies this. Personal VPS proxies are now the primary egress strategy.
- `setup.sh` — added steps 4b (zen-unlimited), 4c (proxy-hunter), 4d (VPS proxy
  fleet). Added `--stop` flag to kill all daemons. Added `--status` flag.
- `package.json` — version 10.0.0. Added `test:e2e`, `cf:dev`, `cf:deploy`,
  `vps:list`, `vps:add`, `vps:test`, `vps:generate` scripts.
- `.gitignore` — added `!.env.local.example` exception (was being excluded by
  the `.env*` glob). Added entries for zen-unlimited, proxy-hunter, vps-proxy,
  kiri, and CF Worker artifacts.
- All hardcoded `/home/z/` paths in sphinx-lite scripts replaced with `$HOME`
  and bundle-relative resolution (6 files fixed).

### Verified (8/8 E2E + 9/9 contract)
- Layer B: config valid, 3 providers + 1 plugin
- Layer A: opencode Console reachable (53 models)
- Layer D: opencode-egress-router :8318 (HTTP 200, free-tier Zen)
- Layer D_thin: reconcile plugin 7/7 unit tests
- Layer G: zen-unlimited gateway :20128 (health: ok, 24 models)
- Layer F: proxy-hunter fetched 2,733 SOCKS5 proxies
- Layer CF: Cloudflare Workers :8787 (edge: HKG/HK, 53 models proxied)
- Contract: 9/9 assertions (C1-C9) PASS

## [4.0.0] — 2026-11-14

### Added
- **Stage 2 (Layer D_thin) — COMPLETE.** New `plugins/reconcile.ts` opencode
  v2 plugin implementing the disable-not-delete ghost reconciliation contract.
  Periodically fetches each provider's `/v1/models` catalog and sets
  `enabled: false` on models absent from the gateway — never deletes them,
  so B's overrides survive gateway outages.
- **2 new contract assertions (C8, C9)** in `verify-a-contract.sh`:
  - C8: ghost model (B-written, NOT in gateway catalog) is `enabled: false`
  - C9: target model (B-written, present in gateway) stays `enabled: true`
  - Activated via new `--simulate-d-thin` flag. Full B+A+D_thin contract
    now 9/9 PASS against both the mock and real opencode Console gateways.
- **GitHub Actions CI workflow** at `.github/workflows/test.yml` — 3 jobs,
  22 steps: bash syntax, selftest, smoke, mock contract (A-only + A+D_thin),
  reconcile plugin unit tests, real-gateway contract (skipped cleanly when
  `OPENCODE_API_KEY` secret isn't set).
- **`package.json`** at the bundle root — pins `ai@^7.0.173`,
  `@ai-sdk/openai-compatible@^3.0.92`, `@opencode/plugin@^2.3.0`. Adds
  `bun run` shortcuts: `test:all`, `test:contract`, `test:plugin`,
  `launch:unified`, `install:sphinx-lite`, etc.
- **`.gitignore`** covering `.env*`, `node_modules`, test artifacts,
  editor files, etc. — prevents accidental secret/key commits.
- **`setup.sh`** — one-shot installer that runs all 5 setup steps
  (bun install, .env.local, launch proxy, install sphinx-lite, run contract
  test). Supports `--yes` (non-interactive) and `--no-sphinx` flags.
- **`QUICKSTART.md`** — 1-page minimal path (60 seconds to a working setup),
  separate from the full INSTALL.md reference.
- **`CHANGELOG.md`** — this file.

### Changed
- `verify-a-contract/README.md` — assertion table expanded from 7 to 9 rows;
  documents the `--simulate-d-thin` flag and the C8/C9 statuses (`disabled` /
  `preserved`).
- `verify-a-contract.sh` — added `--simulate-d-thin` flag, `GHOST_ID` env
  var, `SIMULATE_D_THIN` config. The B-layer config template now includes
  a 3rd "ghost" model entry (in addition to TARGET_ID) so D_thin has
  something to disable. Verdict JSON now includes `ghost_id`,
  `simulate_d_thin`, and `contract` field reads:
  `"A only adds, never overwrites; D_thin disables, never deletes"`.
- Top-level `README.md` — opens with "9/9 contract assertions PASS"
  and a Stage 2 COMPLETE callout. Mentions the CI workflow.
- `INSTALL.md` — staged rollout table updated; Stage 2 marked DONE,
  includes instructions for running the reconcile plugin unit tests
  and the new C8/C9 contract test path.
- `config/opencode.json` — now includes the `plugins` array registering
  `./plugins/reconcile` with options (`intervalMs`, `disableMissing`,
  `userAgent`).

### Verified
- **Selftest**: assertion engine PASS fixture → 0, FAIL fixture → 1
- **Smoke**: mock gateway boots, /health 200, /v1/models auth enforced (401 without Bearer)
- **Mock + A-only**: 7/7 active + 2 skipped (C8/C9 not activated) = 9 total
- **Mock + A+D_thin**: 9/9 PASS
- **Real gateway + A-only**: 7/7 + 2 skipped (52-model catalog)
- **Real gateway + A+D_thin**: 9/9 PASS (kimi-k3 B-explicit + glm-5.3-flash-free control + legacy-removed-model ghost)
- **Reconcile plugin unit tests**: 7/7 PASS, 24 expect() calls, 11ms
- **TypeScript compile**: `bun build --no-bundle reconcile.ts` exits 0
- **All 4 examples**: compile + run, return text (zen-free via proxy = $0, opencode via direct = $0.0006, workaround via Z.AI = $0, gateway expected to fail with FreeTierError)
- **Clean-extraction test**: v4 tarball extracted to /tmp, all tests pass without sandbox-specific state

## [3.0.0] — 2026-11-14

### Added
- **Layer D_thin — `plugins/reconcile.ts`** opencode v2 plugin (~200 lines)
  implementing the disable-not-delete ghost reconciliation contract.
- **`plugins/reconcile.test.ts`** — 7 unit tests (T1-T7) covering the
  contract, dry-run mode, gateway fetch failure, provider filtering, and
  built-in provider skipping.
- **`opencode.json` updated** to register the reconcile plugin via the
  `plugins` array.

### Changed
- `README.md` and `INSTALL.md` updated to document Layer D_thin and the
  staged rollout (Stage 2 now marked as DONE in this bundle).

## [2.0.0] — 2026-11-14

### Added
- **Layer C — sphinx-lite integration.** New `sphinx-lite/` directory
  with a sandbox-aware installer for the SphinX
  (ShadowySphinX/Opencode-Unlimited-Limit-Bypass-) components that work
  without root, `/dev/net/tun`, or `warp-cli`.
- **`launch-unified.sh`** — unified launcher that detects what's installed
  and starts both sphinx-lite guard + opencode-egress-router proxy.
- **Linux patches to SphinX source**: `ouc_common.py:acquire_mutex()`
  patched with an `fcntl.flock` fallback (was `ctypes.windll.kernel32`,
  Windows-only). `zen_guard.py:_rotate()` patched to dispatch auto-resume
  even without `warp-cli`. Path constants patched to use
  `~/.local/share` instead of Windows-style `AppData\Local` when
  `LOCALAPPDATA` is unset.
- **`sphinx-compatibility-plan.md`** — full compatibility analysis of
  the SphinX tool with opencode v2 (file:line evidence that the tool was
  built against V2: `auto_resume.py:49` queries the `session_v2` table
  which is V2-specific).

### Verified
- **End-to-end chain**: shim wraps opencode → guard detects wall in log
  → auto_resume queries session_v2 → returns "No active session" (correct
  in sandbox without a running TUI) → proxy returns text for free-tier
  model — all 4 layers (B+A+D+C) operational.

## [1.0.0] — 2026-11-14

### Added
- **Initial bundle release.** Layers B (config) + A (discovery) + D
  (proxy) operational. Contract test (`verify-a-contract.sh`) validates
  7/7 assertions (C1-C7) against the real opencode Console gateway
  (52-model catalog).
- **`opencode-egress-router`** Go binary (pre-built x86-64 Linux) — the
  Magiszonekk/opencode-proxy that rewrites free-tier Zen requests to pass
  the "from-within-OpenCode" gate (TLS fingerprint spoofing, opencode-format
  session ID, bash/read tool stubs, `<env>` block injection).
- **`verify-a-contract.sh`** — 4-mode contract verifier (selftest / smoke /
  simulate / full) with 7 assertions (C1-C7). Supports `--gateway-url`
  for real gateways, `--rich-metadata` for C6/C7 enrichment assertions,
  `--keep` for artifact preservation, auto schema detection (v1/v2).
- **4 AI SDK examples**: `index.ts` (Vercel AI Gateway), `index.opencode.ts`
  (opencode Console paid), `index.zen-free.ts` (Zen free via proxy),
  `index.workaround.ts` (Z.AI fallback).
- **`config/opencode.json`** — dual-provider config (5 paid + 12 free models).
- **`.env.local.example`** — template (no real keys).
- **`INSTALL.md`** — full reference with 7 numbered steps + troubleshooting.
- **`README.md`** — architectural overview with ASCII diagram.

### Verified
- **Contract**: 7/7 PASS against real opencode Console
  (`https://opencode.ai/inference/v1`, 52-model catalog)
- **Free-tier execution**: `glm-5.3-flash-free` returns text via proxy,
  `billing_source: free`, cost $0
- **Paid execution**: `kimi-k3` returns text via direct gateway,
  `billing_source: balance`, cost ~$0.0006
