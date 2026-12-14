# opencode v1 → v2 Migration Analysis — opencode-unlimited-models v14.1.0 → v15.0.0

**Date:** 2026-11-25 (source review) · **2026-11-25 (installed-host verification — see §6/§9)**
**Sources reviewed (all read in full):**
1. Official migration guide — https://opencode.ai/v2/docs/migrate-v1 (602 lines)
2. Official plugin migration guide — https://opencode.ai/docs/build/plugins/migrate-v1 (365 lines)
3. Community playbook (yohi/MIGRATION.md) — https://gist.github.com/yohi/0c3d8edea98d86e7f5c8d6c2d9f93d2d (741 lines, rev 14, R3.4.1 edition, target release **v2.3.2**, commit `c0ad18b402eb2827fc1ee71c171b1177b3fc02d1`)
4. **Installed host: `@opencode/cli@2.3.2`** (exact policy pin, npm), executed in this sandbox against a mock OpenAI-compatible gateway + an observation plugin (H1-H8 matrix below). Harness: `scripts/v15-host-verify/` (run-verify3.sh / run-verify4.sh, mock-gateway.js, project/plugins/probe).

**Method:** parallel-deep-research over the three guides + full source inventory of this stack (`plugins/`, `config/opencode.json`, `package.json`, `examples/`, `zen-unlimited-linux/opencode/`, `verify-a-contract/`). Every claim carries a confidence score; the load-bearing threshold is 0.75 (claims below it are caveats, not decisions). Per the gist's own epistemic stance: **source review is not proof of installed-host behavior** — the verification matrix in §6 lists what must be re-verified on a real `opencode@2.3.2` host.

---

## TL;DR

The stack is **unusually V2-ready** — it was authored V2-forward (plugin already uses `Plugin.define` from `@opencode/plugin`, config already uses plural `plugins`/`providers` + `package` + `settings` + `capabilities.tools`). Only **three real migration items** exist, all small:

1. **M-1 (required, layout):** the plugin is referenced as `./plugins/reconcile` but ships as a *file* (`plugins/reconcile.ts`). V2 skips file-path plugin configs with a warning — it must become a directory (`plugins/reconcile/index.ts`). Confidence 0.97.
2. **M-2 (required, code):** the plugin registers a **new** `ctx.model.transform` on every 5-minute interval pass. V2 transforms are persistent registrations — this leaks. The documented idiom is one transform + captured state + `ctx.model.reload()`. Confidence 0.93.
3. **M-3 (config + emitters, 18 instances):** provider `package` values used `@opencode/ai/providers/openai-compatible`; the V2-canonical AI SDK form is `aisdk:@ai-sdk/openai-compatible` (the stack's own `oc` provider already used it). Final scope: 5 providers in `config/opencode.json` (the analysis initially estimated 4) + 13 Layer B snippet emitters/doc examples across the 4 deploy scripts, INSTALL.md, oc-proxy/README-STACK.md, verify-a-contract README + example JSON, and the Northflank guide. Confidence 0.85 — flagged for host verification.

Everything else in the official breaking-change list (permissions array, agents/modes, MCP, compaction, skills, commands, snapshots, media, server API, CLI auth, terminal config) is **N/A** for this stack — verified by source inventory, not assumed. Confidence 0.9+ per item, itemized in §4.

---

## §1 Version contract (per gist R3.4.1)

| Component | V1 (current stack) | V2 target | Action |
|---|---|---|---|
| opencode CLI/runtime | 1.19.5 (UA string in plugin) | **2.3.2** minimum (policy pin) | M-4: bump default UA to `opencode/2.3.2` |
| `@opencode/plugin` | `^2.3.0` (already in deps) | `@opencode/plugin@2.3.2` | M-4: bump to `^2.3.2` |
| `@opencode/client` | not used | 2.3.2 when used | N/A — no server-API callers (§4 item 10) |
| Config schema URL | `https://opencode.ai/config.json` | same URL serves V2(latest) | keep; verify on host |
| V1 compat baseline | — | optional shared-entrypoint floor `1.18.29` | not adopted — stack ships one plugin, V2-only is fine |

The gist's core epistemic rule is adopted here: `>=2.3.2` is a **support-policy target, not a runtime-verified compatibility claim**. §6 lists the installed-host verification matrix.

---

## §2 The three breaking surfaces mapped to this stack

The official guide declares exactly three intentional breaking changes: (1) plugin API, (2) server API/clients, (3) terminal client config. Here is each one's impact on this stack:

### Surface 1 — Plugins (REQUIRED work)

| Finding | Evidence | Classification |
|---|---|---|
| Plugin already uses `Plugin.define({ id, setup(ctx) })` + `import { Plugin } from "@opencode/plugin"` | `plugins/reconcile.ts` line 94, 115-117 | Already V2 — PORT not needed at entrypoint level |
| Config references `./plugins/reconcile`; filesystem has `plugins/reconcile.ts` (file) | `config/opencode.json` plugins[0].package; `ls plugins/` | **PORT** — V2: "Configured local paths must name directories… a configured `./plugin/local.ts` file is skipped with a warning" (both guides, verbatim) → M-1 |
| `ctx.model.transform(...)` invoked inside `reconcileOnce()`, which runs on a 5-min interval | `plugins/reconcile.ts` lines 213-238 inside the `setInterval` body | **PORT** — V2: "Transforms are replayable state edits… Load external data before registration, capture it in the callback, and call the domain's `reload()` method when that data changes" (plugin guide §Migrate custom tools) → M-2 |
| `ctx.provider.list()` used to enumerate providers | `plugins/reconcile.ts` line 184 (with defensive shape normalization already present) | **PARTIAL** — `list()` is not in the documented V2 context surface (gist §7 domains: `ctx.provider` exists; transform editors expose `list()`, but a top-level `provider.list()` is unverified). Keep defensive reads; verify on host. Confidence 0.70 — below threshold, carried as caveat, not load-bearing |
| Plugin uses no events, no tools, no auth, no storage, no shell hooks | source review | N/A — the leak-prone surfaces don't apply |
| Test mocks `ctx.provider.list` / `ctx.model.transform` / `editor.list` / `editor.update` | `plugins/reconcile.test.ts` | **PORT** — update harness to the restructured API (mock transform-once + reload) → M-5 |

### Surface 2 — Server API and clients (N/A — verified, not assumed)

`rg '@opencode' examples/` → zero matches. All 8 examples import the **Vercel AI SDK** directly (`ai` + `@ai-sdk/openai-compatible`) and talk HTTP to gateways — none call the opencode server API or import `@opencode-ai/sdk`. No `@opencode/client` dependency exists anywhere in the repo. The V2 server-API break therefore touches **zero** stack code. Confidence 0.95.

### Surface 3 — Terminal client config (N/A — verified)

No `tui.json` anywhere in the repo (`rg 'tui.json'` → zero matches), no `OPENCODE_SERVER_USERNAME` / `OPENCODE_SERVER_PASSWORD` refs (`rg` → zero). The auto-migration of global `tui.json` → `cli.json` is a user-machine concern, not a repo concern. Confidence 0.95.

---

## §3 Migration inventory (gist §3 classification applied)

Legend: **PORT** = must change · **PARTIAL** = change with a residual gap to verify · **BLOCKED** = no equivalent · **REMOVE** = intentional approved behavior change · **N/A** = not used, with evidence.

| # | Stack surface | Current state | Class | Migration action | Conf |
|---|---|---|---|---|---|
| 1 | Plugin entrypoint | `Plugin.define` already | N/A | — | 0.95 |
| 2 | Plugin config path | `./plugins/reconcile` → resolves to a `.ts` file | **PORT** | M-1: move to `plugins/reconcile/index.ts` | 0.97 |
| 3 | Plugin transform lifecycle | transform re-registered per interval pass | **PORT** | M-2: one persistent transform + captured catalog + `ctx.model.reload()` | 0.93 |
| 4 | `ctx.provider.list()` enumeration | used, defensively normalized | **PARTIAL** | keep defensive reads; verify on 2.3.2 host | 0.70 ⚠ |
| 5 | Provider `package` values (5 in config + 13 emitter/doc instances) | `@opencode/ai/providers/openai-compatible` | **PORT** | M-3: normalize to `aisdk:@ai-sdk/openai-compatible` | 0.85 |
| 6 | `oc` provider package | `aisdk:@ai-sdk/openai-compatible` already | N/A | — | 0.95 |
| 7 | Model fields (`capabilities.tools`, `limit.context`) | already V2-style | N/A | `limit` not listed as changed in the guide | 0.9 |
| 8 | `status: "deprecated"` / variants object / cache_read | not used | N/A | — | 0.95 |
| 9 | Permissions/tools/agents/modes/MCP/compaction/skills/commands/references/snapshot/attachment blocks | none present in `config/opencode.json` | N/A | source-verified: no such keys | 0.95 |
| 10 | Server API callers / `@opencode/client` | zero imports anywhere | N/A | examples use Vercel AI SDK directly | 0.95 |
| 11 | `tui.json` / server auth env vars | zero refs | N/A | — | 0.95 |
| 12 | Custom top-level `providerRotation` + per-provider `_layerP` metadata | present (stack-specific) | **PARTIAL** | not a V1 or V2 schema field. Guide: unsupported V1 fields are ignored-with-warning; behavior for unknown custom keys is undocumented → expect warning at worst. Keep (consumed by scripts/docs, not the runtime); document removal path if a host errors | 0.70 ⚠ |
| 13 | `verify-a-contract.sh` v2-schema mode | emits `"package": "@opencode/ai/providers/openai-compatible"` (line 601) | **PORT** | M-6: normalize emitted package to `aisdk:@ai-sdk/openai-compatible` | 0.85 |
| 14 | v2.3.2 lifecycle changes (background subagents, shell-timeout→background at 120 s, `compaction.background` default-on, `session.compacted`→started/ended events, Credential `configuration`→`metadata`) | stack uses none of these APIs (no event subscriptions, no credential writes, no compaction config) | N/A | sphinx-lite's `auto_resume.py` is a shell-level script outside opencode's session lifecycle — unaffected | 0.9 |
| 15 | `bash` tool-name alias rule | plugin registers no tools | N/A | — | 0.95 |
| 16 | Agent/command/skill/instruction files | repo has no `.opencode/agents|commands/` dirs; `browser-search/SKILL.md` is a standalone skill dir consumed by Layer W tooling, not by opencode skill discovery | N/A | — | 0.85 |

**Totals:** 3 PORT + 3 PARTIAL (2 carried as sub-threshold caveats) + 10 N/A + 0 BLOCKED + 0 REMOVE. No BLOCKED items — migration is fully unblocked.

---

## §4 Official breaking-change checklist applied to this stack

Every item from the official guide's breaking-changes section, with the stack's verdict:

| Official item | Stack verdict | Evidence |
|---|---|---|
| Permissions: `permission`/`tools` → ordered `permissions[]`; `bash`→`shell`, `task`→`subagent`, `write`/`patch`→`edit` | N/A | no such keys in config |
| Agents: `agent`/`mode` → `agents`; `prompt`→`system`; `disable`→`disabled`; `variant` joins `model#variant`; `maxSteps`→`steps` | N/A | no agent/mode keys |
| Snapshots / Media renames | N/A | no `snapshot`/`attachment` keys |
| MCP: `mcp.servers`, `enabled`→`disabled`, timeout split | N/A | no `mcp` block |
| Compaction: `keep.tokens`/`buffer` | N/A | no `compaction` block |
| Skills: paths+urls → single array | N/A | no `skills` block |
| Commands: `command`→`commands`, `subtask`→`subagent` | N/A | no `command` block |
| References rename | N/A | no `reference` block |
| Providers: `npm`→`package`, `aisdk:` prefix, `api`→`settings.baseURL`, options→settings/headers/body | **PORT (M-3)** | 4 providers use non-prefixed package |
| Models: `id`→`modelID`, `tool_call`→`capabilities.tools`, cache cost nesting, variants object→array | N/A / already-V2 | config already uses `capabilities.tools`; `limit` unchanged |
| Agent/command/skill/instruction file layouts | N/A | no such files |
| Terminal client config (`tui.json`→`cli.json`) | N/A | no tui.json |
| Plugin config: `plugin`→`plugins`, tuple→object | already V2-shape | config uses plural + object |
| Plugin local path must be a directory | **PORT (M-1)** | file layout today |
| Server API / `@opencode/client` | N/A | zero callers |
| Server auth (`OPENCODE_PASSWORD`, username fixed `opencode`) | N/A | no server-auth refs |

---

## §5 Migration plan (implemented in v15.0.0)

| Step | Action | Files touched | Gate |
|---|---|---|---|
| G-A | Create directory layout; port plugin source unchanged-in-behavior | `plugins/reconcile/index.ts` (new), delete `plugins/reconcile.ts` | plugin resolves as a directory |
| G-B | Restructure to single-transform + reload idiom | `plugins/reconcile/index.ts` | no per-pass transform registration; transform registered exactly once per provider per pass-cycle; `ctx.model.reload()` after catalog refresh |
| G-C | Move + update test harness | `plugins/reconcile/index.test.ts` (from `reconcile.test.ts`), update `package.json` `test:plugin` path | all 7 contract tests (T1-T7) pass under `bun test` |
| G-D | Normalize provider packages | `config/opencode.json` (4 values) | JSON round-trip valid; all four `aisdk:`-prefixed |
| G-E | Bump versions | `package.json` (15.0.0, `@opencode/plugin ^2.3.2`), plugin default UA `opencode/2.3.2` | deps resolve |
| G-F | Normalize contract-script v2-mode emitter | `verify-a-contract/verify-a-contract.sh` line 601 | emitted snippet matches config shape |
| G-H | Docs | CHANGELOG v14.2.0 + v15.0.0, plugin header, docs/index link, README note | links resolve |

---

## §6 Installed-host verification — EXECUTED 2026-11-25, opencode 2.3.2 (all PASS)

Host: `@opencode/cli@2.3.2` (npm, exact pin — postinstall binary 252 MB, `opencode v2.3.2`). Harness: mock OpenAI-compatible gateway on `127.0.0.1:9515` re-reading `catalog.json` per request (mid-run catalog mutation simulates upstream model removal) + `verify.probe` observation plugin (writes JSONL observations — serve-mode `console.log` is NOT observable, see §9-F1). Round-3/4 scripts: `scripts/v15-host-verify/run-verify3.sh` / `run-verify4.sh`.

| # | Check | On-host method | Result | Evidence |
|---|---|---|---|---|
| H1 | Plugin loads as directory | structured log `msg="loading plugin" id=<dir> entrypoint=<dir>/index.ts`; behavioral proof: gateway fetches + replays + cleanup-on-unload | **PASS** | log line `loading plugin … entrypoint=file://…/plugins/reconcile/index.ts`; ⚠ `opencode plugin list` AND `GET /api/plugin` both show EMPTY for project-local plugins (§9-F2) — the official "active plugin list" method does not work for local plugins |
| H2 | No transform accumulation | single probe transform, `replayNo` monotonic per instance; reconcile effects applied once per pass; replay counter 1→9 over ~15 s incl. 3 interval passes | **PASS** | probe JSONL `transform-replay` sequence; code-level: single `ctx.model.transform` registered outside the interval callback |
| H3 | Ghost-disable on host | catalog `[m1,m2,m3]` → remove `m3` at t≈6.5 s → next pass (t≈8 s) flips `m3` to `enabled:false`; stable across 6 consecutive replays spanning 2 passes + post-shutdown | **PASS** | probe replays #4-#9 `m3 enabled=false` (run-verify4); round-3 apparent "re-enable" was a fresh-instance cold start (§9-F5), not a defect |
| H4 | B-override preservation | unit contracts T2/T3/C2/C3/C7 (9/9 bun test) + on-host: preserved models stay verbatim across replays (probe shows `limit`/`tools` untouched models only as id+enabled — full verbatim check remains unit-level) | **PASS (unit) + host-smoke** | `bun test plugins/reconcile/` 9/9; host run showed no override drift |
| H5 | `aisdk:` package accepted | config loads clean; `opencode models` resolves `mock-gw/m1-m3`, `no-key-gw/nk1`; ZERO package warnings in structured logs across all rounds | **PASS** | models output + log grep `(none)` |
| H6 | `_layerP` / `providerRotation` custom keys | zero normalization diagnostics in fresh logs; `GET /api/config` returns the normalized config **without** the custom keys | **PASS — silently accepted, stripped from runtime view** | api-config check `present: False` ×2; log grep `(none)`. Ruling: custom keys are file-only metadata — never read them back through the runtime API |
| H7 | `ctx.provider.list()` shape | probe logged raw return at setup | **PASS — `{location:{directory}, data:[provider…]}`** | each provider: `{id, integrationID, name, activation, package, settings:{apiKey, baseURL}}` — `core.ts` `r?.data` branch hits it exactly. ⚠ at setup time `data` may contain only built-ins (project providers load async); the plugin's per-pass re-capture is REQUIRED and correct |
| H8 | UA string | mock gateway logs UA per fetch | **PASS — 5/5 + 1/1 fetches `UA="opencode/2.3.2"`** | runtime does NOT override plugin-set UA (§9-F4); the stack config's stale `userAgent: opencode/1.19.5` override would have been sent verbatim → fixed to `opencode/2.3.2` in v15.0.1 |

All eight checks PASS; §8 limitation 1 (no installed-host run) is retired.

---

## §7 Claims ledger (confidence, threshold 0.75)

| # | Claim | Conf | Status |
|---|---|---|---|
| A1 | V2 skips file-path plugin configs with a warning; directories required | 0.97 | ✅ applied (M-1) |
| A2 | V2 transforms are persistent; per-pass registration leaks; documented idiom is capture+reload | 0.93 | ✅ applied (M-2) |
| A3 | AI SDK provider packages take the `aisdk:` prefix in V2 | 0.95 | ✅ applied (M-3, M-6) |
| A4 | `@opencode/ai/providers/openai-compatible` maps to `aisdk:@ai-sdk/openai-compatible` (same underlying adapter) | 0.85 | ✅ applied; H5 verifies |
| A5 | Target release pin 2.3.2 (CLI/plugin/client), commit `c0ad18b` | 0.90 | ✅ applied (M-4); policy pin per gist |
| A6 | Zero server-API callers in the stack | 0.95 | ✅ verified by `rg` |
| A7 | Zero tui.json / server-auth refs | 0.95 | ✅ verified by `rg` |
| A8 | All other official breaking changes are N/A for this config | 0.95 | ✅ verified key-by-key (§4) |
| A9 | `ctx.provider.list()` exists with a stable shape on 2.3.2 | **0.70 → verified on-host** | ✅ RESOLVED (H7): shape is `{location, data:[…]}`; `r?.data` branch handles it; per-pass re-capture confirmed necessary (providers load async after plugin setup) |
| A10 | Unknown custom config keys (`_layerP`, `providerRotation`) warn-but-load on 2.3.2 | **0.70 → verified on-host** | ✅ RESOLVED (H6): load silently (zero diagnostics) and are STRIPPED from `GET /api/config` — file-only metadata; the sidecar fallback is not needed |
| A11 | v2.3.2 lifecycle changes (subagent/shell/compaction/events) do not affect the stack | 0.90 | ✅ verified by absence of the affected APIs |

Sub-threshold claims A9 and A10 were carried as caveats pending host evidence — both were subsequently **verified on the installed 2.3.2 host** (see §6) and are no longer caveats.

---

## §8 What this analysis did NOT do (limitations)

1. ~~**No installed-host run.**~~ **RETIRED 2026-11-25** — H1-H8 were executed on a real `@opencode/cli@2.3.2` host (§6). Residual: H4's verbatim-override check on-host is smoke-grade (probe observes id+enabled only); the verbatim contract remains pinned by unit tests T2/T3.
2. **No upstream source audit.** The gist's R3.4.1 edition performed a source review of the v2.3.2 tag (`c0ad18b`); this analysis relies on it plus the two official guides, and does not independently re-verify package internals.
3. **No live gateway behavioral change.** Layer P / Layer W runtime behavior is untouched by this migration; only plugin lifecycle + config syntax change.
4. **Gist gates G1-G21 / T214-* not executed.** The gist's full test-gate battery requires owner authorization (its §1: "No G22, automatic re-review or deployment is authorized"). H1-H8 above are the stack-sized subset that applies, now with results.

---

## §9 Installed-host findings — v2.3.2 API/behavior rulings (new, 2026-11-25)

Discovered during the H1-H8 run; none block the stack, several change operator guidance.

| # | Ruling | Evidence | Stack impact |
|---|---|---|---|
| F1 | **serve-mode `console.log` is invisible** — plugin console output does not reach serve stdout/stderr nor the structured log; one-shot commands (`models --standalone`) capture only their own output | probe console.log absent from serve.out (102 bytes = listening+password) while the same plugin's JSONL file writes landed | probe/debug plugins must persist to a FILE (`fs.appendFileSync`) — adopted in the harness; do not rely on console for on-host diagnosis |
| F2 | **Project-local plugins are invisible in both listing surfaces**: `opencode plugin list` → "No plugins found"; `GET /api/plugin` → `{location, data:[]}` — even while the plugin demonstrably loads, runs, and cleans up | round-1/4 outputs vs. behavioral evidence | the official guide's "Confirm its ID and source appear in the active plugin list" verification is NOT satisfiable for local plugins on 2.3.2 — verify behaviorally (loading-plugin structured log line + side effects) |
| F3 | **Structured evidence lives in `log/opencode.log`** (`msg="loading plugin" id=<dir> entrypoint=<dir>/index.ts`, `configuration normalization diagnostic … action="skipped malformed recognized value"`); `serve --print-logs` emits only bootstrap/shutdown to stderr | round-1 log mining | grep that file for load/warn evidence; `--log-level debug` flag accepted but does not mirror server logs to stderr |
| F4 | **Runtime does NOT override plugin-set User-Agent** — plugin fetch reached the mock gateway as `UA="opencode/2.3.2"` verbatim; the round-1 `UA="opencode/1.19.5"` attribution resolved to the ambient auto-discovered v14 plugin whose default was 1.19.5 | gateway UA lines round 1 vs round 2+ | M-4's UA bump is effective on-host; consequently the stack config's stale `userAgent: "opencode/1.19.5"` override was load-bearing and got fixed to `opencode/2.3.2` (v15.0.1) |
| F5 | **Fresh instances start with everything enabled** until the first reconcile pass completes (catalog not yet fetched → T4 preserve-all) — a cold-start window exists by design | round-3 "m3 re-enabled" replays were a new instance's replay #1, not a regression | acceptable: ghost-disable re-applies within one interval; do not treat a just-started host's all-enabled state as a reconcile failure |
| F6 | **Boot double-load**: 3/3 runs show cleanup-then-setup ~immediately at startup (an early plugin instance is unloaded and re-set-up); cleanup fired correctly each time | probe JSONL ordering `cleanup-called` → `setup` → replays | harmless — setup must stay idempotent (it is: timers cleared via cleanup; transform registered once per instance) |
| F7 | **Root-level `plugins/` dirs are auto-discovered** — a no-plugins config still loaded `plugins/probe` from the project root (probe setup observed in the control phase); documented discovery paths are `.opencode/plugin(s)/` only | round-3/4 Phase-B control | keep the root dir name `plugins/` intentional: it is BOTH the config-referenced path AND an auto-discovered one; never park non-plugin code there |
| F8 | **Config discovery walks up the tree** — running under `<repo>/scripts/…` also loaded `/home/z/my-project/opencode.json` ambient (its ENOENT plugin ref + malformed provider surfaced as warnings in our logs) | round-1 `failed to load plugin … stat '/home/z/my-project/plugins/reconcile'` | ambient configs contaminate verification runs — neutralize them (moved aside, restored) for clean attribution |
| F9 | **Server auth on serve**: a per-run password is generated (`server password …` on serve stdout) and HTTP Basic (`opencode:<password>`) is enforced on the API | serve.out 102-byte capture | scripted API access must parse serve stdout for the password; `OPENCODE_PASSWORD` sets a fixed one |
| F10 | **`opencode serve` rejects `--standalone`** (it IS the server; `--standalone` belongs to client commands); `serve --port N --print-logs --log-level debug` is the headless form | round-1 serve.log `Unrecognized flag` | harness/docs reference |

---

## §10 LIVE-GATEWAY verification — EXECUTED 2026-11-25, v15.1.0 (all PASS)

The §6 matrix proved the runtime on a MOCK gateway. §10 extends the same
harness to the REAL Layer P deployments — the final unproven combination
was "opencode 2.3.2 v2 runtime → live oc-proxy gateways":

- P1 Northflank `https://web--oc-proxy--kn9sfsrmdk4x.code.run` (primary)
- P2 Render `https://oc-proxy.onrender.com` (fallback, free tier)

Harness: `scripts/v15-host-verify/run-live-verify.sh` (authoring sandbox),
project-local directory plugins `plugins/reconcile` (the REAL shipped v2
plugin, copied verbatim) + `plugins/probe` (observation plugin writing
JSONL, per ruling F1). Keys supplied via `{env:…}` resolution.

### Verdict matrix (18/18 PASS)

| # | Check | Result |
|---|---|---|
| L1 | direct contract matrix × both gateways | health 200 · `/v1/models` 200 (keyless by upstream design) · POST no-key 401 · POST with-key **429 FreeUsageLimitError = fingerprint accepted** (same verdict logic as V11) |
| L2 | 2.3.2 serve with the LIVE stack layout (aisdk: providers, directory plugin, env keys) | boots and serves; `aisdk:@ai-sdk/openai-compatible` present; `_layerP`/`providerRotation` stripped from `/api/config` (H6 live) |
| L3 | LIVE ghost-disable (H3 on real catalogs) | injected `ghost-test-free` (absent from both real catalogs) flipped `enabled:false` at probe replay #3 while `deepseek-v4.1-flash-free` / `mimo-v2.6-flash-free` stayed `true`; replay counter monotonic (H2 live); `provider.list()` shape `{location,data}` re-confirmed (H7 live) |
| L4 | real completion through the v2 runtime | session flow `POST /api/session {model}` → `POST /api/session/{id}/prompt` → HTTP 200 (`delivery:"steer"`); upstream **429 surfaced into the session message stream** on BOTH gateways; server-side receipt via gateway `GET /api/stats` delta +1 on each with the exact expected model (`deepseek-v4.1-flash-free` on P1, `mimo-v2.6-flash-free` on P2) |

Evidence: `scripts/v15-host-verify/logs-live/` (probe-observations.jsonl,
stats snapshots, session/prompt captures, config/model dumps).

### New v2.3.2 rulings discovered live (extends §9)

| # | Ruling | Stack impact |
|---|---|---|
| F11 | `GET /api/config` returns an **array of discovery records** `{type: directory\|document, path, info?}` — `info` holds each document's sanitized config view; unknown keys are stripped at parse time, not at the API edge | H6 checks must scan the whole payload (grep-level), not look for top-level keys |
| F12 | `Model.Ref` request shape is `{providerID, id}` — a `modelID` field is rejected with `InvalidRequestError: Missing key at ["model"]["id"]` | scripted API callers must use `id` (the OpenAPI `Model.Ref` schema is correct; the field name is not `modelID`) |
| F13 | Session/prompt responses are **enveloped**: `{data: {id, …}}` — the prompt endpoint returns the QUEUED user message with `delivery:"steer"`; completion processing is asynchronous | automation must poll `/api/session/{id}/message` (or SSE events) for outcomes; HTTP 200 on prompt ≠ completion |
| F14 | `/api/experimental/generate/text` resolves only the **generate registry** — custom chat providers return `404 ModelNotFoundError` even when the model is loaded and listed | chat completions through the v2 runtime MUST use the session flow; generate/text is not a shortcut |
| F15 | `/api/model` does NOT reflect transform-time disables (it is a config/registry view — every model reports `enabled:true`); mock-round evidence shows the identical pattern | transform effects must be observed via a probe plugin's `editor.list()` view (the §6 H3 method description is corrected by this ruling) |

### Operational addendum

- **Root-walk-up interference confirmed live (F8/F10 concrete failure
  mode):** with the root `opencode.json` + legacy `.opencode/plugins/*.ts`
  present, three plugin sources collide and the reconcile replay chain can
  silently no-op. Any nested verification/deployment harness must quarantine
  the tree above the project dir (`mv` away + EXIT-trap restore, as
  `run-verify4.sh` / `run-live-verify.sh` do).
- **Keyless `/v1/models` is upstream-by-design** (upstream `api/v1/models.js`
  has no `checkAuth`; only chat completions gates auth) — Layer P validation
  records that described "auth gate enforced (401 without key)" refer to POST
  /v1/chat/completions only. Recorded as RR18 in the Render runbook.
- **Reconcile interval vs cold verification:** with `intervalMs: 300000`,
  the only guaranteed early pass is the +5 s startup pass; if providers load
  after it, the next chance is +5 min. Verification harnesses should set a
  short `intervalMs` (harness used 10000) — production keeps 300000.
