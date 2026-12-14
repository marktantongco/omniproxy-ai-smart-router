# QUICKSTART — 60-second path to a working setup

> For the full reference (troubleshooting, rebuilds, architecture, staged
> rollout), see [INSTALL.md](./INSTALL.md) and [README.md](./README.md).
> For version history, see [CHANGELOG.md](./CHANGELOG.md).

## Prerequisites

- **Linux x86-64** (the opencode-egress-router binary is pre-built for this arch)
- **Bun** ≥1.3 — install via `curl -fsSL https://bun.sh/install | bash`
- **Python 3.10+** (for the contract test + proxy-hunter + sphinx-lite)
- **curl** (for the smoke test)
- **Node.js** ≥20.19 (Layer S browser-search; npm + Chromium)
- **Docker** (optional — Layer S tiers 1+2: SearXNG + Camofox; tier 3 works without)
- An **`oc_sk_` key** from https://opencode.ai/console (required for paid
  models; free-tier uses `apiKey: "public"` and needs no key)

## 5 commands

```bash
# 1. Extract + install dependencies
tar xzf v11-unified-stack.tar.gz
cd opencode-unlimited-models-final
bun install

# 2. Set your API key
cp .env.local.example .env.local
$EDITOR .env.local    # paste your oc_sk_... key

# 3. One-shot setup (installs proxy + optionally sphinx-lite + browser-search, runs contract test)
bash setup.sh --no-sphinx      # ends with 9/9 contract PASS

# 4. Run an example — get text back
bun run examples/index.zen-free.ts        # free-tier Zen, $0/req
bun run examples/index.opencode.ts        # paid (kimi-k3), ~$0.0006/req

# 5. Validate the entire stack
bun run test:e2e --quick                 # 7/7 layers, ~20 seconds
```

## Layer S — self-hosted web research (browser-search skill)

```bash
# one-time (setup.sh step 4e already does this):
bun run bs:setup                  # npm deps + Chromium binary (~200MB)
bun run bs:compose:up             # start SearXNG (:8080) + Camofox (:9377), needs Docker

# use:
bash skills/bs-bridge.sh status                      # what is wired (skill + proxies)
bash skills/bs-bridge.sh fetch https://example.com   # stealth fetch via fleet proxy
bun run bs:check                                     # per-tier health check
```

opencode discovers the skill automatically after setup links it to
`~/.config/opencode/skills/browser-search`: ask the agent to research any
topic and it escalates SearXNG → Camofox → CloakBrowser as needed. Full
six-dimension analysis: [docs/browser-search-integration.md](./docs/browser-search-integration.md).

## E2E test (8 layers validated)

```bash
# Quick mode (~20s): skips Cloudflare Worker + zen-unlimited + live stealth fetch
bun run test:e2e --quick

# Full mode (~90s): all 8 layers + live cloak-fetch
bash test-e2e.sh

# Individual layer:
bash test-e2e.sh --layer d           # only Layer D (opencode-egress-router)
bash test-e2e.sh --layer s           # only Layer S (browser-search)
bash test-e2e.sh --layer contract    # only the 9/9 contract test
```

## All `bun run` shortcuts

| Command | What it does | Time |
|---|---|---|
| `bun run test:e2e --quick` | 7-layer E2E (skips CF + G + live fetch) | ~20s |
| `bun run test:e2e` | Full 8-layer E2E + live stealth fetch | ~90s |
| `bun run test:contract` | Mock 9/9 contract test | ~3s |
| `bun run test:contract-real` | Real gateway 9/9 contract | ~5s |
| `bun run test:plugin` | 7 reconcile plugin unit tests | ~1s |
| `bun run test:selftest` | Assertion engine selftest | ~1s |
| `bun run test:smoke` | Mock gateway smoke test | ~3s |
| `bun run test:all` | Selftest + smoke + contract + plugin | ~8s |
| `bun run update:deps` | Update all dep trees (root + plugins + cf-worker-proxy) | ~5s |
| `bun run cf:dev` | Start Cloudflare Worker locally (:8787) | — |
| `bun run cf:deploy` | Deploy CF Worker to Cloudflare edge | — |
| `bun run launch:proxy` | Start opencode-egress-router (:8318) | — |
| `bun run launch:unified` | Start sphinx-lite + proxy together | — |
| `bun run install:sphinx-lite` | Install the CLI binary shim | — |
| `bun run vps:list` | List your VPS proxy fleet | — |
| `bun run vps:add` | Add a VPS proxy to the fleet | — |
| `bun run vps:test` | Test all VPS proxies (TCP + SOCKS5) | — |
| `bun run vps:generate` | Generate integration configs | — |
| `bun run bs:setup` | browser-search npm deps + Chromium binary | ~1-5min |
| `bun run bs:check` | Layer S per-tier health check | ~5s |
| `bun run bs:compose:up` | Start SearXNG + Camofox (Docker profile) | — |
| `bun run bs:compose:down` | Stop SearXNG + Camofox | — |
| `bun run bs:bridge` | Show F→S proxy bridge status | — |
| `bun run test:bs` | Layer S E2E block only | ~10s |

## What to expect

| Command | Output | Cost |
|---|---|---|
| `bun run examples/index.zen-free.ts` | Holiday description via `glm-5.3-flash-free` | $0 |
| `bun run examples/index.opencode.ts` | Same prompt, via `kimi-k3` (paid) | ~$0.0006 |
| `bun run test:contract` | `verdict: PASS` + 9 assertions | $0 |
| `bun run test:e2e --quick` | 6 PASS, 2-3 SKIP = ALL PASS | $0 |
| `bash skills/bs-bridge.sh fetch <url>` | JSON page content via stealth Chromium | $0 |

## Advanced deployment paths

### Cloudflare Workers edge proxy (Layer CF — no VPS, no credit card)

```bash
cd cf-worker-proxy
bun install
bun run cf:dev          # local dev on :8787 (wrangler)
bun run cf:deploy       # deploy to Cloudflare's 300+ edge locations
# Each request hits a different edge IP → automatic rotation
# 100K requests/day free
```

### VPS personal proxy fleet (Layer F-primary — replaces public proxies)

```bash
# Read the guide (10 free-tier cloud providers):
cat vps-proxy/FREE-VPS-PROXY-GUIDE.md | less

# Deploy sing-box on a VPS:
bash vps-proxy/deploy-proxy.sh ubuntu@1.2.3.4 1080

# Add to fleet + generate configs:
bash vps-proxy/rotate-egress.sh add socks5://1.2.3.4:1080
bash vps-proxy/rotate-egress.sh test
bash vps-proxy/rotate-egress.sh generate

# Disable public proxy scanning (switch to VPS-only mode):
bash vps-proxy/rotate-egress.sh disable-public
```

### browser-search web research (Layer S — free, self-hosted)

```bash
bun run bs:setup                       # npm deps + Chromium (one-time)
bun run bs:compose:up                  # SearXNG :8080 + Camofox :9377 (needs Docker)
bash skills/bs-bridge.sh fetch https://example.com    # tier-3 stealth fetch
bash skills/browser-search/scripts/check.sh           # full health check
# The skill links into ~/.config/opencode/skills/ so opencode uses it natively
```

### Containerized via kiri/Docker (all layers in one container)

```bash
bash kiri/install-kiri.sh       # installs kiri + builds image + starts stack
kiri compose ps                 # verify running
kiri compose logs -f            # follow logs
kiri compose down               # stop
```

### zen-unlimited Linux port (Layer G — muse-spark via sing-box egress)

```bash
cd zen-unlimited-linux
bun install
bash scripts/install-zen-stack.sh     # systemd user units
bun run src/index.ts doctor           # health check
# Gateway on :20128, relay on :1090
```

That's it. The full stack is operational: Layers B+A+C+D+D_thin+G+F+S+CF, all validated by one command (`test-e2e.sh`).
