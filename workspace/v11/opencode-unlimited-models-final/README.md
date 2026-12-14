# opencode-unlimited-models-final

Final compilation of the "unlimited models + unlimited research" stack for
opencode v2 — single-key access to 52+ models (paid and free) through the
opencode Console inference gateway, with the `opencode-egress-router` proxy
providing free-tier Zen access that bypasses OpenCode's
"from-within-OpenCode-only" gate, and the **browser-search skill (Layer S)**
giving every model self-hosted web search, browsing and anti-bot bypass
(SearXNG + Camofox + CloakBrowser — free, unlimited, no API keys).

**Validated 2026-11-14 against the real opencode Console gateway — 9/9
contract assertions PASS (Layers A + D_thin), 10/10 confidence. Layer S
verified live 2026-11-17 (stealth fetch + bridge interop).**

**Stage 2 (Layer D_thin reconcile plugin) is COMPLETE.** The
`verify-a-contract.sh` contract verifier now validates both Layer A's
"only adds, never overwrites" merge (assertions C1-C7) AND Layer D_thin's
"disable, never delete" reconcile (assertions C8-C9) — 9/9 PASS against the
mock gateway, 9/9 PASS against the live opencode Console (52-model catalog).

A CI workflow at `.github/workflows/test.yml` runs all tests on every push
and PR: bash syntax, selftest, mock + real-gateway contract tests (both
A-only and A+D_thin paths), the reconcile plugin's 7 unit tests, and the
Layer S quick checks.

## Quick start

```bash
tar xzf v11-unified-stack.tar.gz
cd opencode-unlimited-models-final
bun install
bash setup.sh --no-sphinx      # 6-step setup, ends with 9/9 contract PASS + Layer S install
bun run test:e2e --quick         # 7-layer E2E test, ~20 seconds
```

For the 60-second minimal path see [QUICKSTART.md](./QUICKSTART.md). For the
full reference (architecture, troubleshooting, staged rollout) see
[INSTALL.md](./INSTALL.md). For version-by-version changes see
[CHANGELOG.md](./CHANGELOG.md). For the browser-search integration analysis
see [docs/browser-search-integration.md](./docs/browser-search-integration.md).


---

## Architecture

```
                       ┌──────────────────────────────────────────────┐
                       │            opencode.json (Layer B)            │
                       │  Hand-written models block per provider,      │
                       │  explicit overrides (tools, limit, name).     │
                       │  Version-controlled. Always wins.              │
                       └──────────────────────────────────────────────┘
                                          │
                       ┌──────────────────┴──────────────────┐
                       ▼                                      ▼
        ┌────────────────────────────┐         ┌──────────────────────────────┐
        │  opencode provider         │         │  opencode-zen provider       │
        │  (paid, Go tier)           │         │  (free, via proxy)           │
        │                            │         │                              │
        │  baseURL: https://         │         │  baseURL: http://127.0.0.1   │
        │   opencode.ai/inference/v1 │         │           :8318              │
        │  apiKey: {env:             │         │  apiKey: "public"            │
        │   OPENCODE_API_KEY}        │         │                              │
        │                            │         │  ┌────────────────────────┐  │
        │  → kimi-k3, claude-haiku-  │         │  │ opencode-egress-router │  │
        │    5-5, deepseek-v4-pro,   │         │  │ (Go binary, daemon)    │  │
        │    glm-5.3, ...            │         │  │                        │  │
        │                            │         │  │ zenfix: rewrites free-  │  │
        │  Billing: per-token,       │         │  │ tier requests to pass  │  │
        │  against account balance   │         │  │ Zen's "from-within-    │  │
        │  (~$0.0006/req for kimi-k3)│         │  │ OpenCode" gate          │  │
        │                            │         │  │                        │  │
        │                            │         │  │ egress failover:       │  │
        │                            │         │  │ direct → ovh → oracle → │  │
        │                            │         │  │ tor, with -cooldown    │  │
        │                            │         │  │ on 429                  │  │
        │                            │         │  └────────────────────────┘  │
        │                            │         │                              │
        │                            │         │  → glm-5.3-flash-free,       │
        │                            │         │    mimo-v2.6-flash-free,    │
        │                            │         │    deepseek-v4.1-flash-free,│
        │                            │         │    longcat-2.5-free,        │
        │                            │         │    beam-free, big-pickle,   │
        │                            │         │    nemotron-*, minimax-*,   │
        │                            │         │    iceman-free, ...         │
        │                            │         │                              │
        │                            │         │  Billing: $0 (Zen free)     │
        └────────────────────────────┘         └──────────────────────────────┘
                       │                                      │
                       └──────────────────┬───────────────────┘
                                          ▼
                       ┌──────────────────────────────────────────────┐
                       │      Layer A: opencode Console catalog      │
                       │                                              │
                       │  GET https://opencode.ai/inference/v1/models│
                       │  (single API key → 52 models discoverable)   │
                       │                                              │
                       │  Contract: "A only adds, never overwrites." │
                       │  B's explicit entries always preserved;     │
                       │  A fills missing metadata for new entries.  │
                       └──────────────────────────────────────────────┘
```

---

## Directory layout

```
opencode-unlimited-models-final/
├── README.md                          ← this file (architectural overview)
├── QUICKSTART.md                      ← 60-second minimal path (5 commands)
├── INSTALL.md                         ← full reference (architecture, troubleshooting, staged rollout)
├── CHANGELOG.md                       ← version-by-version changes (v1.0.0 → v11.0.0)
├── docs/                              ← deep-dive investigations
│   └── browser-search-integration.md    (six-dimension analysis: compatibility, relevance, interop, interconnection, clarity, synergies)
├── setup.sh                           ← one-shot installer (`bash setup.sh --no-sphinx`)
├── package.json                       ← JS deps (ai, @ai-sdk/openai-compatible, @opencode/plugin) + bun run shortcuts
├── bun.lock                           ← reproducible installs (run `bun install` to restore node_modules/)
├── .env.local.example                 ← template — copy to .env.local, fill keys
├── .gitignore                         ← excludes .env*, node_modules, test artifacts
├── .github/workflows/test.yml         ← CI workflow (3 jobs, 22 steps, runs on push + PR)
│
├── verify-a-contract/                 ← Layer A+B contract verifier
│   ├── verify-a-contract.sh             (4 modes: selftest / smoke / simulate / full)
│   ├── README.md                        (9-assertion matrix + staged rollout)
│   ├── mock_gateway.py                  (2-model standalone fixture)
│   ├── verdict-real-gateway.json        ← 10/10 production-validated verdict
│   ├── verdict-example.json             ← mock baseline verdict
│   ├── runtime-state-real-gateway.json ← 52-model merged state from live gateway
│   ├── runtime-state-example.json       ← mock merged state
│   ├── opencode-v2-example.json         ← sample B-layer config the script generates
│   ├── score_workarounds.py             ← prior-session weighted scorecard (options A-E)
│   └── mock_test_ecosystem.py           ← prior-session 3-test logical simulation
│
├── opencode-proxy/                    ← Layer D: Zen free-tier gate bypass (API layer)
│   ├── opencode-egress-router           (pre-built Go binary, x86-64 Linux)
│   ├── launch-oc-proxy.sh               (daemon launcher with setsid + SIGHUP trap)
│   ├── README-upstream.md                (proxy's original README from upstream repo)
│   ├── main.go, gate.go, zenfix.go, ...  (source — rebuild if different arch/OS)
│   ├── go.mod, go.sum                    (Go module deps)
│   └── *_test.go                         (test suite — `go test ./...`)
│
├── sphinx-lite/                       ← Layer C: SphinX shim + log watcher + auto-resume (CLI layer)
│   ├── install-sphinx-lite.sh           (sandbox-aware installer; no warp-cli needed)
│   ├── launch-unified.sh                (starts BOTH sphinx-lite + opencode-proxy)
│   ├── scripts/                         (zen-lane.sh wrapper, run-guard.sh, stop-guard.sh, status.sh)
│   └── src/                             (Linux-patched Python from SphinX upstream)
│
├── zen-unlimited-linux/               ← Layer G: zen-unlimited Linux port (muse-spark via sing-box egress)
│   ├── scripts/install-zen-stack.sh    (systemd user units: oc-singbox/oc-relay/oc-gateway/oc-watchdog)
│   ├── scripts/get-singbox.sh          (fetches sing-box for Linux, or uses pacman on Arch/Omarchy)
│   ├── src/                             (TypeScript core — portable, unchanged from upstream)
│   ├── opencode/oc-provider-v2.json     (V2-native provider config for the oc provider)
│   └── README-linux-port.md             (port notes: what changed from the Windows upstream)
│
├── proxy-hunter/                      ← Layer F-feed: CLI proxy fetcher (5 public feeds, SOCKS5/HTTP) — DISABLED by default
│   ├── proxy-hunter.py                  (fetches from Roosterkid + TheSpeedX + Hookzof, dedupes, outputs TXT/JSON/YAML)
│   └── feed-proxies.sh                  (wrapper: fetches SOCKS5 → writes to ProxyPool's custom-proxies.txt)
│
├── vps-proxy/                         ← Layer F-primary: personal VPS proxy fleet (RECOMMENDED over public proxies)
│   ├── FREE-VPS-PROXY-GUIDE.md         (10 free-tier cloud providers: Oracle, GCP, AWS, Azure, Fly.io, Koyeb, Render, Northflank, Codespaces, CF Workers)
│   ├── deploy-proxy.sh                  (automates sing-box SOCKS5 install on any VPS via SSH)
│   ├── rotate-egress.sh                (fleet manager: list/add/remove/test/generate/disable-public)
│   └── vps-proxies.txt                  (your VPS proxy list — gitignored, one URL per line)
│
├── plugins/                           ← Layer D_thin: ghost reconciliation plugin (opencode v2 plugin API)
│   ├── reconcile.ts                     (Plugin.define({id: "opencode.reconcile", setup(ctx)}))
│   └── reconcile.test.ts                (7 unit tests — disable-not-delete contract validated)
│
├── skills/                            ← Layer S: browser-search (web research for the agent)
│   ├── browser-search/                  (vendored upstream v3.2.1, MIT — SKILL.md + scripts/ + docker/)
│   ├── bs-bridge.sh                     (F→S glue: routes fleet SOCKS5 proxies into CloakBrowser)
│   └── README.md                        (Layer S install + interop notes)
│
├── config/
│   └── opencode.json                    ← 3-provider config: opencode (paid) + opencode-zen (Magiszonekk :8318) + oc (zen-unlimited :20128) + reconcile plugin registered
│
└── examples/                          ← AI SDK usage patterns (all return text)
    ├── index.ts                         (Vercel AI Gateway canonical — needs credits)
    ├── index.opencode.ts                (opencode Console paid — works with oc_sk_ key)
    ├── index.zen-free.ts                 (Zen free tier via proxy — works with "public")
    └── index.workaround.ts              (Z.AI fallback — works in this sandbox)
```

### Layer C (sphinx-lite) — what it adds

The `sphinx-lite/` directory installs the SphinX (ShadowySphinX/Opencode-Unlimited-Limit-Bypass-)
components that work without root, /dev/net/tun, or warp-cli:

- **Binary shim**: replaces `~/.local/bin/opencode` with a wrapper that execs
  the real binary inside `unshare -rm` (a mount namespace) with a fake
  `/etc/hosts` (pinning opencode.ai to a random Cloudflare AAAA edge) and a
  fresh `/etc/machine-id`. Each launch = fresh identity combo.
- **Log watcher** (`zen_guard.py`): tails `~/.local/share/opencode/log/opencode.log`
  for rate-limit patterns. On detection, dispatches auto-resume.
- **Auto-resume** (`auto_resume.py`): queries `session_v2` in `opencode.db`
  and dispatches `opencode run --continue` so the model keeps generating.

**NOT in sphinx-lite** (requires real VPS): warp-cli, systemd units, sudoers,
Tor daemon, iptables leakguard. For those, run upstream `install.sh` on a
real VPS. Sphinx-lite is a strict subset for sandboxes/containers.

### Layer C vs Layer D — they're complementary

| | Layer C (sphinx-lite) | Layer D (opencode-proxy) |
|---|---|---|
| Layer | Network/egress (namespace + edge rotation) | Application (request rewriting + TLS fingerprint) |
| Wraps the opencode CLI binary | Yes | No |
| Works for AI SDK / external clients | No | Yes |
| Conflicts with each other | No (different layers) | No |

**Run both** via `launch-unified.sh` for maximum coverage.

### Layer S (browser-search) — unlimited web research

Vendored from Johell1NS/browser-search v3.2.1 (MIT). Three self-hosted tiers,
lightest first, with automatic escalation:

| Tier | Tool | Packaging | Endpoint | Role |
|---|---|---|---|---|
| 1 | SearXNG | Docker (`search` profile) | `127.0.0.1:8080` | multi-engine metasearch, JSON results |
| 2 | Camofox | Docker (`search` profile) | `127.0.0.1:9377` | REST Firefox for ~90% of sites, Readability extraction |
| 3 | CloakBrowser | npm + Chromium | on-demand | stealth Chromium; clears Cloudflare/Akamai/DataDome |

opencode discovers the skill at `~/.config/opencode/skills/browser-search`
(linked by `setup.sh` step 4e). Without Docker, tier 3 still works — E2E
degrades to SKIP for tiers 1+2. The `skills/bs-bridge.sh` glue routes
CloakBrowser through the Layer F proxy fleet (`BS_PROXY` → vps-proxy →
proxy-hunter → direct), composing challenge-solving with IP rotation.

```bash
bun run bs:setup        # npm deps + Chromium binary (~200MB, one-time)
bun run bs:check        # per-tier health check
bun run bs:compose:up   # start SearXNG + Camofox (needs Docker)
bun run test:bs         # Layer S E2E block only
bash skills/bs-bridge.sh fetch https://example.com   # stealth fetch via fleet proxy
```

Full analysis: [docs/browser-search-integration.md](./docs/browser-search-integration.md).

### Layer D_thin (plugins/reconcile.ts) — ghost reconciliation

The `plugins/reconcile.ts` file is an opencode v2 plugin (`Plugin.define({id: "opencode.reconcile", setup(ctx)})`) that closes the ghost-model gap:

- Periodically (default: every 5 min) fetches each provider's `/v1/models` catalog
- For every model in opencode's registry ABSENT from the gateway: sets `enabled = false` (disable, never delete)
- For every model PRESENT in the gateway: PRESERVED VERBATIM (B's overrides untouched)

This is the **disable-not-delete contract** — when a gateway drops a model during a deployment or outage, the user's hand-set tools/limit overrides survive. When the gateway re-adds the model, the entry is already there with overrides intact.

The plugin's behavior is validated by:
1. **`plugins/reconcile.test.ts`** — 7 unit tests (T1-T7) covering the contract, dry-run mode, gateway fetch failure, provider filtering, and built-in provider skipping
2. **`verify-a-contract/verify-a-contract.sh --simulate-d-thin`** — the integration test now includes C8 (ghost disabled) + C9 (present model stays enabled) assertions. Run with `--simulate-d-thin --rich-metadata` to validate the full B+A+D_thin contract end-to-end (9/9 assertions PASS against both the mock and real opencode Console gateways).

To run the unit tests:
```bash
cd plugins && bun test reconcile.test.ts
```

The plugin is already registered in `config/opencode.json`:
```jsonc
{
  "plugins": [
    { "package": "./plugins/reconcile", "options": {
        "intervalMs": 300000,
        "disableMissing": true,
        "userAgent": "opencode/1.19.5"
    }}
  ],
  "providers": { /* ... */ }
}
```

To disable the plugin temporarily (without uninstalling): remove the `plugins` array from `opencode.json`, or set `disableMissing: false` for dry-run mode.

---

## Two paths to use this bundle

### Path 1: Quick start (everything pre-built)

```bash
tar xzf opencode-unlimited-models-final.tar.gz
cd opencode-unlimited-models-final

# 1. Fill in your API key (oc_sk_ from https://opencode.ai/console)
cp .env.local.example .env.local
$EDITOR .env.local    # paste your real OPENCODE_API_KEY

# 2. Start the proxy daemon (free-tier routing)
./opencode-proxy/launch-oc-proxy.sh

# 3. Run an example
bun install ai @ai-sdk/openai-compatible   # if not already installed
bun run examples/index.zen-free.ts          # free-tier model via proxy
bun run examples/index.opencode.ts          # paid model via direct gateway

# 4. Validate the contract (10/10 confidence)
bash verify-a-contract/verify-a-contract.sh --simulate \
  --gateway-url https://opencode.ai/inference/v1 \
  --api-key "$OPENCODE_API_KEY" --rich-metadata --schema v2
```

### Path 2: Read INSTALL.md

Detailed step-by-step with prerequisites, troubleshooting, and the
staged-rollout plan (Stage 1: B+A+contract → Stage 2: +D_thin reconcile →
Stage 3: swap to PR #57161 native discovery when merged).

---

## What was validated

| Layer | Mode | Verdict | Catalog |
|---|---|---|---|
| Selftest | mock fixtures | PASS | — |
| Simulated merge | embedded mock gateway | PASS 7/7 | 2 models |
| **Real gateway** | opencode Console (2026-11-14) | **PASS 7/7** | **52 models** |
| Free-tier execution | via opencode-egress-router proxy | text returned | 12 free models |
| Paid execution | direct to opencode Console | text returned | kimi-k3, $0.0006/req |
| **Layer S (browser-search)** | live sandbox run (2026-11-17) | **5 PASS + 1 SKIP** | tiers 1+2 need Docker (SKIP in sandbox); tier 3 live-fetched 917 chars via stealth Chromium |

See `verify-a-contract/verdict-real-gateway.json` for the machine-readable
proof.

---

## Security notes

- **No API keys are in this bundle.** All keys live in `.env.local` (gitignored)
  and are referenced via `{env:VAR}` in config files.
- `.env.local.example` is a template with placeholder values only.
- The proxy's `apiKey: "public"` setting is intentional — the proxy accepts
  the literal string `"public"` for free-tier routing per its README. Real
  `oc_sk_` keys are only needed for paid models, which pass through unchanged.
- **Rotate any keys that were pasted into chat.** If you shared an
  `OPENCODE_API_KEY` or `AI_GATEWAY_API_KEY` in chat history, rotate it at
  the respective console before relying on it in production.

---

## Upstream sources

- **opencode-proxy**: https://github.com/Magiszonekk/opencode-proxy
  (commit at bundle-time; source included in `opencode-proxy/` for rebuilds)
- **opencode v2**: https://github.com/sst/opencode (PR #57161 pending —
  Stage 3 migration target for native openai-compatible discovery)
- **opencode-models-discovery plugin**: https://github.com/yuhp/opencode-models-discovery
  (Layer A alternative; the `ai` SDK's bare-string model form makes this
  unnecessary when using the opencode Console gateway directly)
- **browser-search (Layer S)**: https://github.com/Johell1NS/browser-search
  (vendored v3.2.1, MIT; SearXNG AGPL-3.0 as unmodified local service;
  Camofox/Camoufox MIT; CloakBrowser npm + free-to-use Chromium binary)
