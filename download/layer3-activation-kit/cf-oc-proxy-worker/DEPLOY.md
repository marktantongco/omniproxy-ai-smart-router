# cf-oc-proxy-worker — deploy guide

Cloudflare Workers port of oc-proxy (Layer P). Same contract as the
Northflank/Render deployments: `/api/health`, `/v1/models` (keyless by
upstream design), `POST /v1/chat/completions` (401 no key / 200-429 with key),
`/api/stats`, monitor dashboard at `/`.

**Status: code complete, 43/43 automated checks passed** (offline SSE pipeline
via stubbed upstream + live read-only gates). Run them anytime:
`node scripts/layer3-kit/test-worker.mjs` from the project root.

**Runtime-validated under real workerd (2026-12-14):** `wrangler dev` local
boot + full gate run — G1 health 200 (12 ms cold), G2 live upstream models
relay 20 keyless `*-free` ids, G3 no-key 401, wrong-key 401 (auth boundary),
and a real upstream chat round-trip returning contract-conformant 429
`FreeUsageLimitError`. No deploy-blocking risk remains. Note: upstream applies
per-model region flags from some egress IPs (e.g. `muse-ember-1.1-free` 403
`RegionError` from one IP while `mimo`/`iceman` return 429 from the same IP) —
an upstream-side policy, not a port defect; the Cloudflare edge egress differs.

## What was ported

| Source (MarkDev11/oc-proxy @ 2a41370e) | Worker file | Delta |
|---|---|---|
| `lib/opencode.js` (729 lines) | `src/lib/opencode.js` | ESM + `node:crypto`; `upstreamUrl(model, base)`; `checkAuth(Request, key)` — logic byte-identical |
| `lib/stats.js` | `src/lib/stats.js` | ESM only |
| `api/health.js`, `api/v1/models.js` | `src/index.js` | verbatim shapes incl. 5-min cache + fallback list |
| `api/v1/chat/completions.js` | `src/index.js` | proxy-pool fallback NOT ported (net/tls impossible in Workers); equals Node build with `PROXY_FALLBACK` unset |
| `public/index.html` dashboard | `src/dashboard.js` | byte-exact embed (regenerate: `python3 scripts/layer3-kit/make-dashboard.py`) |
| `server.js` routing | `src/index.js` | same routes; `PORT`/`HOST` N/A |

Defaults changed for Workers: `SOFT_DEADLINE_MS` 240000 / `ABSOLUTE_DEADLINE_MS`
270000 (no Vercel hard-kill exists; the graceful-cutoff still helps agent loops
auto-continue).

## Deploy steps (user's 5 minutes)

```bash
cd layer3-activation-kit/cf-oc-proxy-worker
npm install                      # wrangler + types only (zero runtime deps)
npx wrangler login               # browser auth — ONE manual step
npx wrangler secret put GATEWAY_API_KEY    # paste the same key used on NF/Render
npx wrangler deploy
```

Result URL: `https://oc-proxy-worker.<your-subdomain>.workers.dev`

Custom domain (optional): Cloudflare dashboard → Workers → oc-proxy-worker →
Settings → Domains & Routes → Add custom domain (needs a zone on the account).

## Validation gates (same contract as every Layer P deploy)

```bash
BASE=https://oc-proxy-worker.<your-subdomain>.workers.dev
curl $BASE/api/health                      # 200 status:ok provider:opencode
curl $BASE/v1/models | head -c 400         # 200, *-free ids (keyless by design — RR18)
curl -i $BASE/v1/chat/completions -H 'Content-Type: application/json' \
  -d '{"model":"oc/muse-ember-1.1-free","messages":[{"role":"user","content":"hi"}]}'
  # no key -> 401 (with GATEWAY_API_KEY set)
  # catalog rotates upstream (verified 2026-12-14: muse-spark retired) — pick any live *-free id from /v1/models,
  # or just run: bash scripts/layer3-kit/run-gates.sh $BASE worker   (auto-picks a live id, auto-resolves the key)
curl $BASE/v1/chat/completions -H 'Authorization: Bearer <KEY>' \
  -H 'Content-Type: application/json' \
  -d '{"model":"oc/muse-ember-1.1-free","messages":[{"role":"user","content":"reply OK"}]}'
  # 200 / 429 FreeUsageLimitError — never 403
```

## Free-plan ceilings (verified 2026-12-13)

- **100,000 requests/day**, reset 00:00 UTC (hard stop until reset).
- **10 ms CPU time per request** — fine for I/O-bound relay; heavy per-chunk
  JSON rewriting would be the thing to watch.
- Wall-clock SSE streaming is not CPU-metered.
- No card required for the free plan; no egress fees.
- `env.GATEWAY_API_KEY`, `env.UPSTREAM_BASE_URL`, deadlines via `[vars]` or
  `wrangler secret put`.

## Known limits vs the Node deployment

- No `PROXY_FALLBACK` pool (net/tls CONNECT tunnels cannot exist in Workers).
  Upstream errors pass through untouched (429 stays 429 — the client retries).
- Stats and the models cache are **per-isolate** (same caveat as Vercel).
- Optional: try `npm run dev` for a local workerd before deploying.
