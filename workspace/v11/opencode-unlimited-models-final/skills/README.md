# Layer S — browser-search (web research for the agent)

Vendored from <https://github.com/Johell1NS/browser-search> (v3.2.1, MIT).
Three self-hosted tools, from lightest to most powerful:

| Tier | Tool | Runs as | Endpoint | Role |
|---|---|---|---|---|
| 1 | **SearXNG** | Docker | `127.0.0.1:8080` | Multi-engine metasearch (JSON) |
| 2 | **Camofox** | Docker | `127.0.0.1:9377` | Firefox via REST API for ~90% of sites |
| 3 | **CloakBrowser** | npm | on-demand | Stealth Chromium; beats Cloudflare/Akamai/DataDome |

The agent entry points are the deterministic scripts in
`browser-search/scripts/` (see `browser-search/SKILL.md`). After
`setup.sh` installs the skill, opencode picks it up from
`~/.config/opencode/skills/browser-search/` automatically.

## Install

```bash
bash setup.sh                       # interactive — step 4e installs Layer S
# or standalone:
bash skills/browser-search/scripts/setup.sh   # npm deps + Chromium binary
ln -s "$PWD/skills/browser-search" ~/.config/opencode/skills/browser-search
bash skills/browser-search/scripts/check.sh   # health check
```

Docker users get tiers 1+2 through the compose file:

```bash
docker compose --profile search up -d        # SearXNG + Camofox
```

Without Docker, tier 3 (CloakBrowser) still works: it needs only Node >= 20.19
and the npm deps. The stack's E2E test degrades to SKIP for tiers 1+2 in that
case — matching `browser-search`'s own `check.sh` behaviour.

## Layer F interop (this directory's glue)

`bs-bridge.sh` routes CloakBrowser through the stack's proxy fleet
(proxy-hunter public scrape → vps-proxy personal VPS, explicit `BS_PROXY`
wins over both):

```bash
bash skills/bs-bridge.sh status                       # what is wired
bash skills/bs-bridge.sh fetch https://example.com    # cloak-fetch via fleet proxy
bash skills/bs-bridge.sh fetch --direct https://example.com
BS_PROXY=socks5://user:pass@host:1080 bash skills/bs-bridge.sh fetch https://example.com
```

Why bridge at all: CloakBrowser defeats the *site's* anti-bot challenge, but
your *IP* can still be burnt (rate-limited, geo-blocked, blacklisted). Layer F
rotates egress IPs; the bridge feeds one into CloakBrowser so challenge-solving
and IP rotation compose. `--geoip` / `--webrtc-auto` in `cloak-fetch.mjs`
align timezone/locale/WebRTC with the proxy exit.

Two live-verified caveats: (1) `cloak-fetch.mjs` treats the first non-flag
argument as the URL — the bridge always passes the URL before `--proxy`;
(2) public proxy-hunter feeds are mostly dead (sampled 2026-11-17) — prefer
the vps-proxy personal fleet or an explicit `BS_PROXY`. Scrape-tier proxies
time out; the bridge then falls back to direct.

## Upstream licence notes

- `browser-search` skill: MIT (see `browser-search/LICENSE`).
- SearXNG: AGPL-3.0 — used here as an unmodified Docker service over
  localhost; no modified copy is distributed by this stack.
- Camofox/Camoufox: MIT.
- CloakBrowser: permissive npm package; the Chromium binary it downloads is
  proprietary but free to use (SHA-256 verified on download).

See `docs/browser-search-integration.md` for the full six-dimension
investigation (compatibility, relevance, interoperability, interconnection,
clarity, synergies).
