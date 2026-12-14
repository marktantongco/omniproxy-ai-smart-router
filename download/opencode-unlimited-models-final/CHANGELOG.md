# Changelog

All notable changes to this bundle are documented here.
Format loosely follows [Keep a Changelog](https://keepachangelog.com/).

## [15.2.1] — 2026-12-14

### Layer-3 activation kit + ops automation + security scrub

**Layer-3 activation kit** (`layer3-activation-kit/`) — three pre-flighted
free hedges behind Layer P, all speaking the identical oc-proxy contract
(`2a41370e4ee1…` pin; health / keyless `*-free` models / no-key 401 / keyed
200-429-never-403):

- **ClawCloud Run SG** — full console preflight (`clawcloud/PREFLIGHT.md`):
  dist repo byte-identical, PORT injection verified (PE10 closed), env
  contract + PE1–PE10 procedure + expected failure modes; $5/mo credit,
  no card, Singapore region.
- **Cloudflare Workers** — complete oc-proxy port
  (`cf-oc-proxy-worker/`, `nodejs_compat`): 729-line
  fingerprint/session/translator lib verbatim, dashboard byte-embedded.
  **43/43 harness checks** plus a live boot under real workerd
  (`wrangler dev`): health 200 in 12 ms, 20 keyless `*-free` models relayed,
  no-key 401, wrong-key 401, real upstream round-trip → contract 429.
  Documented upstream behavior: per-model region flags (403 `RegionError` on
  one model from one egress IP while others return 429 from the same IP).
- **GCP e2-micro** (`gcp-e2micro/`) — the only durable free VM: idempotent
  `create-vm.sh` + self-bootstrapping `startup.sh` (systemd, dedicated user,
  IAP-only SSH, outbound-only cloudflared tunnel), $1 budget alarm. Cost
  truth corrected: external IPv4 ≈ **$3.65/mo**; Cloud NAT saves nothing
  (same $0.005/h + $0.045/GiB, and an IP-less VM has no outbound at all).

**Ops tooling** (`scripts/layer3-kit/`):

- `run-gates.sh` — one command fires the full 4-gate contract against any
  layer URL; auto-resolves the layer key from disk (never printed),
  auto-picks a live `*-free` model id. Validated live on P1 + P2 (4/4 each).
- `snapshot-catalog.py` — upstream catalog snapshot + drift diff; caught the
  2026-12-14 rotation (`muse-spark-1.3-contributor-free` retired).
- `test-worker.mjs` (43 checks) and `make-dashboard.py` moved into the kit.

**Ops automation**: daily layer-stack watchdog (09:20 +08) re-runs the gates
on P1/P2 and diffs the catalog; OCI Stage A retry continues at
02:00/10:00/22:00; `stage-a-payg-relaunch.sh` DRY_RUN-verified live —
auto-sizes 4 OCPU / 24 GB the moment PAYG service limits appear (fits the
$0 free-hours math: 2,920 ≤ 3,000 OCPU-h, 17,520 ≤ 18,000 GB-h).

**New guides** (`docs/`): `ops-status-board.md` (cold-start recovery:
live layers, cron jobs, one-command health checks),
`payg-upgrade-walkthrough.md` (S1–S6 console steps + relaunch recipe),
`escape-hatch-runbooks.md` (PE-series + layer-decision order),
`top5-free-alternatives-research.md` (2026-12-13 verified: HF Spaces
Docker PRO-gated for new accounts, AWS new-account credits model,
Koyeb card-gated; GCP cost truth).

**Security scrub**: full-key regex (`oc_sk_<40-hex>`) + PEM/private-key
pattern scan over the entire tracked tree — **zero hits**. Private keys,
credential logs, and PAT tooling are gitignored upstream; only public key
halves (`keys/*.pub`, `keys/admin_key.pub`) are published, by design.

**Assets**: `assets/banner.svg` + `assets/icon.svg` (README hero).

## [15.2.0] — 2026-12-01

### llm-wiki-agent integrated + OCI Stage A scripted

**Knowledge layer** — `llm-wiki-agent` (SamurAIGPT) installed as a project
skill and wired to the oc-proxy LLM backend chain:

- Installed at `llm-wiki-agent/` (litellm 1.83.14 pinned safe
  ~=1.83.10 per upstream issue #41 + networkx 3.6.1).
- New ruling **LWA1**: all tools call LLMs via `call_llm()` -> litellm ->
  `LLM_MODEL` / `LLM_MODEL_FAST` env vars — OpenAI-compatible gateways are
  wired with `openai/<model-id>` + `OPENAI_API_BASE` + `OPENAI_API_KEY`.
- Live-gateway probe (2026-12-01): P1 Northflank rejects the Render-deployed
  GK (401 — each deployment generated its own key); P2 Render accepts it
  (429 FreeUsageLimitError = auth passed per standing rule), but ALL 10
  upstream models are quota-exhausted right now. New catalog drift: **410
  ModelDeprecated** for `longcat-2.5-free` (still listed in Layer B's Render
  live models — remove at next config touch).
- Bridge: `mini-services/oc-llm-bridge/oc-llm-bridge.js` — local
  OpenAI-compatible shim (:8756, z-ai SDK backend, 429 retry/backoff) as the
  zero-cost fallback so the wiki pipeline runs while upstream quota resets.
- Wrapper: `llm-wiki-agent/run-wiki.sh` auto-resolves backend
  (bridge -> Render P1/P2 -> Northflank) and exposes
  ingest / query / lint / heal / health / build-graph.
- Agent wiring: root `AGENTS.md` added (opencode reads it) with triggers,
  backend chain, and credential rules (keys from env only, never on disk).
- Verified end-to-end: ingested the Oracle runbook, Render runbook, and v2
  migration analysis; heal passes; graph = 19 nodes / 92 edges (Louvain);
  live query synthesis returns sourced answers.

**Oracle Stage A automation** — `oc-proxy/deploy-oc-proxy-oci-stage-a.sh`:

- Automates runbook A.1-A.5 via OCI CLI: VCN + IGW + public subnet, ingress
  for 22/80/443/8000/7860/8080/9377, A1.Flex (2/12) launch with cross-AD
  capacity retry. Credentials exclusively via `OCI_CLI_*` env at runtime.
- New rulings **OR11** (operator tenancy homed in `ap-singapore-1`),
  **OR12** (config paste without the private PEM cannot sign requests —
  Stage A blocked until `keys/admin_key.pem` is uploaded), **OR13** (PEM is
  passphrase-encrypted; `OCI_CLI_PASSPHRASE` env only), **OR14** (chat-pasted
  OCI password/auth token/secret key must be rotated post-execution).
- `bash -n` PASS; `--check` 6/8 (remaining FAILs = the real blockers).
- VM SSH keypair generated: `keys/oracle_free_id_ed25519(.pub)`.
- Docs: `docs/beginners-guide-end-to-end.md` — copy-ready zero-to-rotation
  pipeline guide (OCI signup → API key/PEM → Stage A/B/C → Layer B wiring →
  verification, with gateway-source URLs, the 401/429 PASS rule,
  troubleshooting map and security checklist); indexed in `docs/index.md`.

### Published to GitHub (2026-12-09)

- Canonical repository: `marktantongco/opencode-unlimited-models` (public).
  Stale `Imarkytanky/opencode-unlimited-models` links canonicalized in
  `docs/index.md`, `docs/copy-ready-prompt.md` and `_config.yml`. Operational
  links to `Imarkytanky/oc-proxy-northflank-dist` (Render/Northflank deploy
  source) are intentionally unchanged — that repo lives there.
- Release **v15.2.0** tagged with prepackaged `tar.gz` + `zip` (+ sha256)
  archives for download. Archive contents are byte-identical to the repo
  tree of the same tag; `.gitignore`d material is excluded (private keys,
  `config/opencode.json.bak-*`, `__pycache__/`, `wiki/graph/.cache.json`,
  and the compiled `opencode-egress-router` binary — the ignore line for
  the binary was added to `.gitignore` to match the README claim).
- Pre-publish secret scan: redacted the P1 Northflank gateway key
  (`oc_sk_…`) from `docs/layer-p-northflank-runbook.md` — per-slot key,
  chat-exposed, rotation due (ruling OR14). No PATs, OCI OCIDs,
  fingerprints, pass phrases or upstream API keys remain in the tree.
- OCI config re-paste recorded 2026-12-09 (auth token + customer secret
  key received; `keys/admin_key.pem` still missing → Stage A stays 7/8,
  ruling OR12). Two variants of the user OCID were pasted across sessions;
  resolve via a signed WhoAmI call at the first Stage A run.
- README: file-layout tree refreshed (keys/, docs/, llm-wiki-agent/,
  mini-services/, all Layer P installers), citation bumped to v15.2.0.

## [15.1.0] — 2026-11-25

### LIVE-GATEWAY verification of the v2 stack — 18/18 PASS
(per docs/opencode-v2-migration-analysis.md §10; harness
`scripts/v15-host-verify/run-live-verify.sh`, evidence `logs-live/`)

The 15.0.1 verification proved the v2 runtime on a MOCK gateway; v15.1.0
closes the last unproven combination — **opencode 2.3.2 v2 runtime → the
REAL Layer P deployments** (P1 Northflank primary + P2 Render fallback):

- L1 direct contract matrix × both gateways (8 checks): health 200,
  `/v1/models` 200, POST no-key 401, POST with-key **429
  FreeUsageLimitError = fingerprint accepted** (upstream drift check: both
  catalogs now 20 ids, was 22 at deploy time — catalog-driven design absorbed
  it without any stack change).
- L2 runtime serves the live stack layout (aisdk: providers, directory
  plugin, `{env:…}` keys); `_layerP`/`providerRotation` stripped from
  `/api/config` (H6 live).
- L3 **LIVE ghost-disable**: an injected ghost model (absent from both REAL
  catalogs) flipped `enabled:false` at probe replay #3 while real models
  stayed enabled; replay counter monotonic; `provider.list()` shape
  `{location,data}` re-confirmed.
- L4 real completions through the v2 runtime: session flow on BOTH
  gateways; upstream 429 surfaced into each session's message stream;
  server-side receipt via gateway `/api/stats` **delta +1 on each** with the
  exact expected models.

### New v2.3.2 rulings discovered live (F11-F15, in §10)
F11 `/api/config` = array of discovery records (custom keys stripped at
parse time) · F12 `Model.Ref` = `{providerID, id}` (not `modelID`) ·
F13 session/prompt responses enveloped `{data:{…}}`, completion async
(`delivery:"steer"`) · F14 `generate/text` resolves only the generate
registry — custom chat providers 404 (chat MUST use the session flow) ·
F15 `/api/model` never reflects transform-time disables — transform
evidence requires a probe plugin's `editor.list()` view (corrects the
§6 H3 method description).

### Added
- **`oc-proxy/keep-warm.sh`** — self-contained Render keep-warm pinger
  (crontab installer / status / remove / one-shot ping; multi-URL aware).
  The Render runbook §keep-warm documents it as Option 2. Verified live
  2026-11-25 (ping → `200 ok`). Closes the "user must hand-write a crontab
  line or sign up for UptimeRobot" gap: keep-warm is now one command
  (`bash oc-proxy/keep-warm.sh --install https://oc-proxy.onrender.com 5`).
- **RR18** (Render runbook ledger): `/v1/models` is KEYLESS by upstream
  design (pinned source has no `checkAuth` on models; only chat completions
  gates auth) — earlier "401 without key" claims refer to POST only.

### Documented
- `docs/opencode-v2-migration-analysis.md` §10 — the full live matrix,
  F11-F15 rulings, operational addenda (root-walk-up quarantine requirement,
  reconcile interval vs cold verification).
- `docs/layer-p-northflank-runbook.md` — 2026-11-25 re-validation block.
- `docs/layer-p-render-runbook.md` — keep-warm Option 2 + post-live
  checklist updates.

### Notes
- Key rotation advisory stands: NF/Render gateway keys + RENDER_API_KEY
  remain shared in chat/runbooks; rotate before public sharing of the bundle.
- `package.json` version → 15.1.0. Plugin tests still 9/9 (38 assertions).

---

## [15.0.1] — 2026-11-25

### opencode V2 installed-host verification executed — H1-H8 all PASS
(per docs/opencode-v2-migration-analysis.md §6/§9)

`@opencode/cli@2.3.2` (exact policy pin) was installed in the authoring
sandbox and the §6 verification matrix was **executed for real** against a
mock OpenAI-compatible gateway + a file-logging observation plugin
(harness: `scripts/v15-host-verify/`). The v15 migration is now
host-verified, not just source-verified.

### Fixed
- **UA-1 (config, load-bearing):** `config/opencode.json` plugin option
  `userAgent` was still `opencode/1.19.5` — M-4 (v15.0.0) bumped only the
  plugin's DEFAULT, but a config override wins. Host proof (§9-F4): the
  runtime does NOT override plugin-set UA, so the stale value would have
  been sent verbatim to every gateway. Bumped to `opencode/2.3.2`.
  Same fix applied to the root dev config `/home/z/my-project/opencode.json`.

### Verified (host, 2.3.2)
- H1 plugin-as-directory loads (log `loading plugin … entrypoint=<dir>/index.ts`)
- H2 no transform accumulation (replay counter monotonic across 3 passes)
- H3 ghost-disable flips `enabled:false` within one interval of upstream
  removal; stable across 6 consecutive replays
- H5 `aisdk:@ai-sdk/openai-compatible` loads with ZERO package warnings
- H6 `providerRotation`/`_layerP` accepted silently; STRIPPED from
  `GET /api/config` → file-only metadata (sidecar fallback not needed)
- H7 `ctx.provider.list()` shape on 2.3.2 = `{location, data:[…]}` —
  `core.ts` `r?.data` branch hits it; per-pass re-capture confirmed necessary
- H8 gateway observes `UA="opencode/2.3.2"` on every fetch
- Claims A9/A10 (both 0.70 caveats) upgraded to verified; §8 limitation 1
  retired

### Documented (new v2.3.2 rulings — §9 F1-F10)
Notable: serve-mode plugin `console.log` is invisible (write files instead);
project-local plugins are invisible in `opencode plugin list` AND
`GET /api/plugin` (verify behaviorally); `serve` rejects `--standalone`;
per-run Basic-auth password is printed on serve stdout; root-level
`plugins/` dirs are auto-discovered even without config; boot double-load
(cleanup→setup) is normal; config discovery walks up the tree.

### Also in this pass
- `docs/layer-p-render-runbook.md` — stale "Next steps" tail table updated
  (Render marked LIVE since 2026-11-22; keep-warm cron flagged as the
  remaining user-side action; key-rotation reminder kept visible).

---

## [15.0.0] — 2026-11-25

### opencode V1 → V2 migration (per docs/opencode-v2-migration-analysis.md)

Researched via the official V2 migration guide, the official plugin migration
guide, and the community R3.4.1 playbook (target release `2.3.2`). The stack
was authored V2-forward, so the migration is compact: 3 PORT + 3 PARTIAL
(2 sub-threshold caveats) + 10 N/A + 0 BLOCKED.

### Changed
- **M-1 (plugin layout, required):** the plugin now lives in a DIRECTORY —
  `plugins/reconcile/index.ts` — because V2 skips file-path plugin configs
  with a warning ("Configured local paths must name directories"). The
  config's `./plugins/reconcile` reference now resolves correctly.
  Old `plugins/reconcile.ts` removed.
- **M-2 (transform lifecycle, required):** fixed a transform leak — the
  pre-v15 plugin registered a NEW `ctx.model.transform` on every 5-minute
  interval pass; V2 transforms are persistent registrations. The ported
  plugin registers exactly ONE transform at setup (synchronous callback over
  captured state), does all async work (provider re-capture + gateway
  fetches) in the interval pass, then calls `ctx.model.reload()` once to
  replay the transform over fresh state — the documented V2 idiom.
- **M-3 (config, 5 providers):** normalized `package` values
  `@opencode/ai/providers/openai-compatible` → `aisdk:@ai-sdk/openai-compatible`
  (the V2-canonical AI SDK prefix form; the `oc` provider already used it).
  Providers: opencode, opencode-zen, oc-proxy-northflank, oc-proxy-render,
  oc-proxy-oracle. (The migration analysis estimated 4; the actual count was 5.)
- **M-4 (deps):** `package.json` version → 15.0.0; `@opencode/plugin`
  `^2.3.0` → `^2.3.2` (policy pin per the community playbook; `>=2.3.2` is a
  support-policy target, not a runtime-verified claim); plugin default
  User-Agent `opencode/1.19.5` → `opencode/2.3.2`.
- **M-6 (contract script):** `verify-a-contract.sh` v2-schema mode now emits
  `"package": "aisdk:@ai-sdk/openai-compatible"` (was the non-prefixed form).

### Added
- **Migration analysis** (`docs/opencode-v2-migration-analysis.md`): full
  inventory with PORT/PARTIAL/BLOCKED/REMOVE classifications, claims ledger
  (A1-A11 with confidence scores; A9/A10 sub-threshold caveats with host
  verification steps H1-H8), official breaking-change checklist applied
  item-by-item (§4 — all N/A except providers), and limitations (no
  installed-host run; no upstream source audit).
- **Plugin core/test split:** `plugins/reconcile/core.ts` holds the pure
  reconcile logic (zero `@opencode/plugin` dependency):
  `normalizeTargets` (defensive provider-list shapes), `fetchGatewayModelIDs`
  (null-on-failure contract), `applyReconcile` (the transform body).
  `index.ts` is a thin `Plugin.define` wrapper. Tests import the REAL core
  logic — the pre-v15 harness duplicated the pass logic inline (drift risk
  now gone).
- **Two new tests:** T8 (one `applyReconcile` call covers multiple targets —
  pins the single-transform idiom) and T9 (partial fetch failure — failed
  provider skipped entirely, healthy provider still reconciled). Test count
  7 → 9, all PASS (`bun test plugins/reconcile/index.test.ts`, 38 assertions).

### Fixed
- `core.ts` stats bug caught by the ported tests on first run: the disable
  branch logged the ghost but never pushed to `result.disabled` — fixed
  before any release commit of the new logic (tests 5 pass/4 fail → 9/9).

### Verified
- `bun test plugins/reconcile/index.test.ts` → 9/9 PASS (38 assertions)
- `bash -n` on `test-e2e.sh`, `verify-a-contract.sh`, deploy scripts — OK
- Layer B `config/opencode.json` JSON round-trip valid after normalization
- No `BLOCKED` items; no behavioral change to Layer P / Layer W runtimes
- Stale references updated: INSTALL.md, CONTRIBUTING.md, test-e2e.sh,
  verify-a-contract/README.md + script comment, package.json test:plugin path

### Pending (installed-host verification, H1-H8 in the analysis)
No `opencode@2.3.2` host was available in the authoring sandbox. Before
declaring v15 fully verified on-host: H1 plugin directory load, H2 no
transform accumulation, H3 on-host ghost disable, H5 `aisdk:` package
acceptance, H6 custom-key warning behavior (`_layerP`/`providerRotation`),
H7 `ctx.provider.list()` shape, H8 UA string.

---

## [14.2.0] — 2026-11-22

### Added
- **Layer P — Render fallback LIVE** (priority 2 FALLBACK slot now live):
  `https://oc-proxy.onrender.com` (service `srv-dc189mjl550s73doem3g`,
  deploy `dep-dc18bhrl550s73dolg50`, region oregon, plan free, trigger api).
  Upstream pin `2a41370e4ee1` byte-exact (same as Northflank primary).
  Live validation: V8 health 200, V9 models 200 (22 ids), V10 auth gate 401,
  V11 contract 429 `FreeUsageLimitError` = fingerprint accepted (PASS).
  Layer B `oc-proxy-render` flipped `live: true` with real baseURL + live
  model entries (deepseek-v4.1-flash-free, mimo-v2.6-flash-free,
  longcat-2.5-free).

### Changed
- **`oc-proxy/deploy-oc-proxy-render.sh` — 7 live API rulings discovered
  during execution (RR11-RR17)**, all patched into the script inline:
  RR11 `ownerId` required by POST /v1/services (resolved via GET /v1/owners);
  RR12 `serviceDetails.envVars` silently dropped at create (must PUT
  /env-vars after); RR13 name collision returns HTTP 400 "already in use"
  (not 422); RR14 GET /v1/services wraps entries as `{cursor, service}`;
  RR15 `clearCache` value is snake_case `do_not_clear`; RR16 GET /env-vars
  wraps entries as `{envVar: {key, value}, cursor}`; RR17 GET /deploys wraps
  entries as `{deploy: {...}, cursor}`. Deploy script went from --check-only
  to battle-tested in one session; the poll parser now sorts deploys by
  `createdAt` and reads the nested shape.
- **Security note:** the Render API key and GATEWAY_API_KEY were shared in
  chat during the live run — rotate both (see the runbook's advisory).

---

## [14.1.0] — 2026-11-19

### Added
- **Layer P — Render fallback deploy script** (`oc-proxy/deploy-oc-proxy-render.sh`).
  8-step pipeline mirroring the Northflank script, retargeted at the Render API
  (`api.render.com/v1`). Documents RR1-RR10 API rulings inline (no `/user`
  endpoint, env vars inlined at create not via secret-group abstraction,
  workspace-wide 750 h/5 GB quota, URL reserved at creation not at live status,
  deploy status from `/deploys` list not service object, 422 on name collision,
  free plan lowercase, 15-min sleep + keep-warm cron emitted at end, `autoDeploy`
  is string yes/no, no custom domain on free). `--check` 3/3 PASS.
- **Layer P — Oracle+Coolify off-box deploy script**
  (`oc-proxy/deploy-oc-proxy-oracle.sh`). Semi-automated three-stage pipeline:
  `--check` (local-only), `--install-coolify` (SSH-installs Docker + Coolify on
  the VM, exits with admin-setup instructions), then full run (Coolify API deploy
  via `docker_compose_raw` + Traefik auto-TLS via `.sslip.io`). Documents
  OR1-OR10 rulings (OCI VM provisioning out of scope, capacity retries, Jun-2026
  quota reduction to 2 OCPU + 12 GB, interactive Coolify admin setup,
  full-access API tokens, `docker_compose_raw` payload, Traefik domain field,
  HTTP-then-HTTPS API base, VCN security list requirements, Layer W co-hosting).
  `--check` 3/3 PASS.
- **Layer P — Render pre-execution runbook** (`docs/layer-p-render-runbook.md`).
  Path A external image / Path B Git build, RR1-RR10 ledger, 11-row verification
  matrix, keep-warm cron options (UptimeRobot + crontab) with quota math, cost
  model showing 99.2% of 750h cap, failover triggers + manual fail-back, 8
  troubleshooting categories, UI ↔ script ↔ API mapping table.
- **Layer P — Oracle+Coolify off-box pre-execution runbook**
  (`docs/layer-p-oracle-coolify-runbook.md`). Stage A (manual OCI VM
  provisioning with VCN port list), Stage B (`--install-coolify`), Stage C
  (Coolify API deploy), OR1-OR10 ledger, 12-row verification matrix, §8 the
  off-box loop showing how to deploy SearXNG/Camofox/CloakBrowser as separate
  Coolify Applications on the same VM, cost model (96% of always-free compute
  cap), 10 troubleshooting categories.

### Changed
- **Three-provider rotation complete** — Layer B `config/opencode.json` now has
  all three slots: `oc-proxy-northflank` (priority 1, LIVE),
  `oc-proxy-render` (priority 2, pending first live run),
  `oc-proxy-oracle` (priority 3, pending OCI signup + first live run).
  Notes for render/oracle slots updated from "Deploy script: TODO" to "script
  + runbook ready, pending first live run".
- **Layer P table in README.md** — both fallback/off-box rows now link real
  scripts instead of "(TODO: deploy-oc-proxy-render.sh)" placeholders.
- **`oc-proxy/deploy-oc-proxy-northflank.sh`** — final log message updated to
  point at the now-existing Render + Oracle scripts and their runbooks.
- **`docs/layer-p-northflank-runbook.md`** — Next-steps table updated: render
  and oracle now show "Script + runbook READY — pending first live run" with
  pointers to the new runbooks.

### Removed
- **Outdated markdown reports** (consolidation, per "update all markdown and
  readme, retain only latest files, remove all others" cleanup directive):
  - `download/v12-end-to-end-validation-report.md` (v12 superseded by v13/v14)
  - `download/oc-proxy-hf-vs-vercel-comparison.md` (superseded by top-5 research)
  - `download/oc-proxy-integration-report.md` (older integration report)
  - `download/sphinx-compatibility-plan.md` (older plan, now reflected in stack)
  - `download/external-repo-compatibility-report.md` (older audit)
  - `download/browser-search-integration-report.md` (older audit)
  - `download/README.md` (stale "Here are all the generated files." placeholder)
- All `download/` and `../download/` markdown links inside the repo have been
  rewritten to point inside the repo's `docs/` directory. The two still-relevant
  research artifacts (`northflank-deploy-guide.md`, `free-hf-vercel-alternatives-top5.md`)
  have been moved into `docs/` so GitHub Pages links resolve correctly.
- Historical CHANGELOG entries that mention the now-removed bundled reports
  (e.g., `browser-search-integration-report.md` shipped with v3,
  `sphinx-compatibility-plan.md` shipped with v10) are left intact as
  historical records of what was true at each release time.

---

## [14.0.0] — 2026-11-17

### Added
- **Layer P — oc-proxy portable Zen bypass** (`oc-proxy/`). Integration of
  [MarkDev11/oc-proxy](https://github.com/MarkDev11/oc-proxy) — a thin
  OpenAI-compatible proxy for the opencode.ai free tier — packaged for
  **Hugging Face Spaces** (per upstream README's own recommendation over
  Vercel: no `maxDuration` mid-token hard-kill), plus any VPS/local machine.
  Functionally a remote-capable sibling of Layer D. Validated 8/8 contract
  assertions including **live fingerprint proof** (429 FreeUsageLimitError
  = accepted; 403 FreeTierError would mean rejected).
- **Standalone adapter** (`oc-proxy/server.js`, this stack's code). Gives the
  upstream Vercel-style handlers (`res.status().json()`) a plain-Node http
  server — runs unmodified on HF Spaces (Docker SDK, port 7860), VPS, or
  locally. Routes: `/v1/models`, `/v1/chat/completions` (stream + non-stream),
  `/api/health`, `/api/stats`, monitor dashboard at `/`. Zero npm dependencies.
- **HF Space packager** (`oc-proxy/make-hf-space.sh`). Assembles
  `dist/oc-proxy-hf-space/` — complete ready-to-push Space with Dockerfile
  (node:20-slim, EXPOSE 7860, CMD node server.js), README frontmatter
  (sdk: docker, app_port: 7860), upstream code, adapter, and provenance file.
- **Pinned installer** (`oc-proxy/install-oc-proxy.sh`). Clones upstream at
  install time into `oc-proxy/upstream/` (gitignored), records provenance,
  verifies syntax via upstream's own `npm run check`. Upstream has **no
  LICENSE file** — its code is therefore NOT redistributed in this tarball;
  only this stack's adapter/tooling ships.
- **Layer P contract test** (`verify-oc-proxy.sh`, stack root). 8 assertions:
  install/syntax, boot+health, live models, live fingerprint proof, auth
  enforcement (401 without key), dashboard, HF packaging. Model selection is
  **catalog-driven** (picks from the live /v1/models response) to survive
  upstream model rotation (muse-spark retired 2026-11; catalog now lists 22
  free ids incl. glm-5.3-flash-free, mimo-v2.6-flash-free, deepseek-v4.1-flash-free).
- **CI**: Layer P structural check (per-PR, no upstream clone needed) +
  daily `layer-p-full` job (clone pinned upstream → contract test → HF
  packaging check). Stack now has 5 CI jobs.
- **setup.sh step 4f** — optional oc-proxy install + boot smoke test.
- **bun run shortcuts**: `oc:install`, `oc:dev`, `oc:test`, `oc:test:quick`,
  `oc:hf`. E2E gains `--skip-p` flag and a Layer P block (10 layers total).
- **Layer P docs**: `oc-proxy/README-STACK.md` (Layer D vs P comparison,
  HF deploy guide, Layer B provider snippet), INSTALL.md §9, QUICKSTART
  advanced path, NOTICE entry.

### Fixed
- **CommonJS scope regression**: the stack root's `"type": "module"` made
  `oc-proxy/server.js` load as ESM (`require is not defined`). Fixed with a
  scoped `oc-proxy/package.json` (`"type": "commonjs"`) — verified in CI
  structural check.

### Notes
- Upstream drift observed: the live free catalog no longer includes
  muse-spark (README's example model); the proxy's `*-free` suffix allowlist
  handles rotation correctly — only upstream docs are stale.

## [13.0.0] — 2026-11-17

### Added
- **Performance benchmark** (`benchmark-layer-w.sh`). Measures latency (median +
  P90) and success rate for each Layer W tier: SearXNG search (cold + warm),
  CloakBrowser fetch (example.com + cloudflare.com challenge site), smart-extract
  auto-escalation, and bridge fetch via Layer F proxy. 3 runs per test by default.
  Two `bun run` shortcuts: `bench:w` (full, ~3 min) and `bench:w:quick` (no
  engine, ~30 s). Reference numbers documented in INSTALL.md §8.
- **NOTICE file** — attribution for all vendored/upstream code: browser-search
  (MIT), SearXNG (AGPL-3.0, referenced), Camofox (Docker image, referenced),
  CloakBrowser (npm + proprietary Chromium binary), opencode-egress-router
  (Magiszonekk), zen-unlimited (yuhp), SphinX (adapted). Clarifies what's
  vendored vs. referenced vs. adapted.
- **Two new Layer W examples**:
  - `examples/index.layer-w-compare.ts` — same researched source text fed to two
    models (free `glm-5.3-flash-free` vs paid `kimi-k3`), side-by-side comparison
    of grounded answers. Cost: ~$0.0006 (one paid call).
  - `examples/index.layer-w-multilingual.ts` — non-English research with `--lang`
    flag (default: Japanese). Proves SearXNG's multi-engine language support and
    the model's ability to answer in the user's language. Cost: $0.
- **Layer W in Dockerfile** — `browser-search/` is now COPYed into the container
  image with `npm install --omit=dev` at build time. The CloakBrowser Chromium
  binary (~700 MB) is intentionally NOT pre-downloaded to keep the image small;
  users run `docker exec ... node -e "import('cloakbrowser').then(c=>c.ensureBinary())"`
  after first start, or use `docker compose --profile search up -d` for the
  separate SearXNG + Camofox containers. EXPOSE directives updated to include
  :8080 and :9377.
- **CI structural check expanded** — now verifies 18 invariants (was 11):
  benchmark-layer-w.sh, NOTICE, all 3 Layer W examples, Dockerfile Layer W
  integration, package.json shortcuts (`test:w`, `bench:w`, `bs:install`).
  Still runs in <1s per PR.
- **CI `layer-w-full` job expanded** — now includes a benchmark step
  (`benchmark-layer-w.sh --runs 3`) alongside the contract test and bridge
  smoke test. Benchmark TSV artifacts uploaded for trend tracking.
- **CI badges in README** — Layer W version badge, CI status badge, MIT license
  badge.
- **CloakBrowser version-pinning rationale** documented in
  `browser-search/README-STACK.md`. CloakBrowser 0.7.x requires a license key
  (free, via `cloakbrowser login` GitHub OAuth), which breaks headless/CI
  installs. The stack stays on `^0.6.3` (key-free, stable since 2026-09) until
  upstream SKILL.md changes its documented "free binary" path. The "Update
  available: 0.6.3 → 0.7.2" notice the skill prints is informational, not a
  security issue.

### Security
- **browser-search audit** (`bash browser-search/scripts/audit.sh`): 9 PASS,
  2 WARN, 0 FAIL, 0 high/critical CVEs. Warnings are upstream issues (caret
  ranges in package.json, Docker example binding) — non-blocking.
- **Secret scan**: 0 secrets found across all source files. Only POSIX-mandated
  `mktemp XXXXXX` templates matched the placeholder scan.

## [12.0.0] — 2026-11-17

> Lineage: v11.0.0 (earlier same-day pass) adopted browser-search as **Layer S**
> (`skills/browser-search/`, doc-level verification, tiers 1+2 SKIP without
> Docker). v12.0.0 reconciles and deepens that work: renamed to **Layer W**
> (web research — search + browse + bypass), moved to the stack root
> (`browser-search/`), added **live 6/6 contract validation** including a
> native (no-Docker) SearXNG engine path, and merged v11's Layer F bridge,
> docker profile, and E2E block into this layout. Supersedes
> `docs/browser-search-integration.md` (removed — replaced by the
> `browser-search-integration-report.md` shipped alongside this bundle).

### Added
- **Layer W — browser-search web research skill** (`browser-search/`, vendored
  from [Johell1NS/browser-search](https://github.com/Johell1NS/browser-search)
  v3.2.1, MIT). Three-tier deterministic web access for opencode agents:
  SearXNG metasearch (JSON), smart-extract URL extraction with automatic
  escalation, CloakBrowser stealth Chromium for Cloudflare/Akamai/DataDome-
  protected sites. Anti-hallucination by design: the model cannot mis-type a
  command or mis-parse output, so even the cheapest Console model researches
  the live web reliably. Five-dimension integration analysis completed —
  6/6 contract assertions PASS (see `verify-browser-search.sh`).
- **Layer W contract test** (`verify-browser-search.sh`). 6 assertions:
  W1 engine reachability, W2 tier-1 search JSON, W3 tier-2 CloakBrowser
  extraction, W4 challenge-site fetch, W5 E2E search→extract anti-hallucination
  loop, W6 check.sh health accuracy. `--quick` runs the CloakBrowser tier only
  (~20 s, no engine needed). Full mode auto-launches a native (non-Docker)
  SearXNG from `$SEARXNG_SRC` when no engine is running.
- **Native SearXNG support** (`browser-search/searxng-settings.yml` +
  install recipe in `browser-search/README-STACK.md`). The stack can run
  SearXNG without Docker: `pip install -r` the engine repo's requirements and
  `python -m searx.webapp` with the shipped settings (JSON format enabled,
  limiter off, bound to 127.0.0.1). Validated against searxng master
  (2026-10) — 20 results/query, multi-engine.
- **setup.sh step 4e** — optional interactive Layer W install: npm deps +
  `ensureBinary()` Chromium download (~700 MB one-time) + skill symlink into
  `~/.config/opencode/skills/browser-search` (auto-picked-up by opencode v2).
  Opt out with `--no-browser-search`.
- **Egress interop**: `cloak-fetch.mjs --proxy socks5://127.0.0.1:20128` routes
  protected-site browsing through the same proxy pool as model traffic
  (Layer G sing-box / Layer F VPS fleet / Layer CF Workers). Flag path verified
  end-to-end (graceful `ERR_PROXY_CONNECTION_FAILED` when no proxy is up).
- **Layer F→W bridge** (`bs-bridge.sh`, restored from v11 and adapted to the
  Layer W layout). Routes CloakBrowser through the stack's proxy fleet: source
  order `BS_PROXY` → `vps-proxy/proxies.txt` → `proxy-hunter/custom-proxies.txt`
  → direct fallback. Commands: `status` / `next` / `fetch [--direct] <url>`.
  Verified live: status reporting + direct fallback fetch (917 chars).
- **Layer W docker services** (docker-compose.yml `search` profile, restored
  from v11): `searxng` (:8080, config `docker/searxng/settings.yml` — limiter
  off, JSON format on, `$(env SEARXNG_SECRET)`) and `camofox` (:9377, pinned
  image 1.18.1 with upstream's security flags: 127.0.0.1 bind, tmpfs,
  mem/cpu/pids caps, no-new-privileges, core=0, log rotation).
  `docker compose --profile search up -d`.
- **Unified E2E Layer W block** (test-e2e.sh, merged from v11's Layer S block):
  6 checks — SKILL.md validity, cloakbrowser module, Chromium binary, live
  stealth fetch (full mode), SearXNG tier-1 HTTP probe, bridge presence.
  New `--skip-w` flag; `--layer w` for the Layer W block only.

### Integration verdict (five dimensions)
| Dimension | Result |
| --- | --- |
| Compatibility | Full — MIT + MIT, Node 20.19+ (stack uses 24.x), no port overlap (:8080/:9377 vs :8318/:20128/:8787), zero config-file conflicts |
| Relevance | High — fills the stack's missing capability (live web research); complementary to model layers, no overlap |
| Interoperability | Full — SEARXNG_URL/env config, SOCKS5 egress sharing, skill-dir conventions (project + global), HTTP-probe health check detects Docker AND native engines |
| Interconnected clarity | High — Layer W has one doc (README-STACK.md), one contract test, one setup hook; ports/env/deps documented per layer |
| Synergy | Strong — cheapest-model cost advantage preserved by anti-hallucination tooling; single egress for model + browsing traffic |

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
