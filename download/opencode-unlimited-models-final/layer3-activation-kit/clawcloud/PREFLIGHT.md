# ClawCloud Run SG — preflight report (all checks done 2026-12-13)

Everything that can be verified without an account has been verified against
the live dist repo. The user's part is reduced to: OAuth signup → region →
import → env → gates. Runbook: `escape-hatch-runbooks.md` §1 (PE1–PE10).

## Verified facts

| Check | Result |
|---|---|
| Dist repo public & reachable | **YES** — `Imarkytanky/oc-proxy-northflank-dist` @ main, `server.js` HTTP 200 |
| `server.js` byte-identical to local Layer P copy | **YES** (`diff` clean) |
| Upstream vendored? | Flat layout: `api/`, `lib/`, `public/`, `scripts/` at repo ROOT (no `upstream/` dir); Dockerfile copies them and sets `OC_PROXY_UPSTREAM_DIR=/app` |
| Port binding | `server.js` reads **`PORT` env, default 7860**, binds `0.0.0.0` → platform port injection works (PE10 concern closed) |
| Build | `Dockerfile` present: `node:20-slim`, zero npm deps, `CMD ["node","server.js"]` → ClawCloud git-build works with **no build command** |
| Upstream pin | commit `2a41370e4ee1` (per repo README provenance) |
| Env contract | `GATEWAY_API_KEY` (comma-separated; unset = open — always set it), `SOFT_DEADLINE_MS`/`ABSOLUTE_DEADLINE_MS`, `UPSTREAM_BASE_URL`, `PROXY_FALLBACK` (leave unset) |
| Endpoints | `/`, `/api/health`, `/v1/models` (keyless — RR18), `/v1/chat/completions`, `/api/stats` |

## Exact console values (for PE1–PE5)

| ClawCloud field | Value |
|---|---|
| Region (PE2) | **Singapore** (binding per app — double-check at creation) |
| Deploy source (PE3) | Git: `https://github.com/Imarkytanky/oc-proxy-northflank-dist` branch `main` (Dockerfile auto-detected; no build command needed) |
| Exposed port (PE3) | Container listens on `PORT` (default **7860**) → map the public port to **7860** |
| Env vars (PE5) | `GATEWAY_API_KEY=oc_sk_…` (same key as NF secret group `oc-proxy-secrets`); `SOFT_DEADLINE_MS=300000`; `ABSOLUTE_DEADLINE_MS=330000` |
| Env verification (PE5) | **PUT then GET back** — create-time env vars were silently dropped on both Northflank and Render; assume the same class of bug here until GET proves otherwise |
| Resources (PE8) | Start at the smallest replica that fits $5/mo; confirm per-hour price in console; set a usage alert |

## Post-deploy gates (PE9 — run immediately)

```bash
BASE=https://<clawcloud-app-url>
curl $BASE/api/health            # 200 {"status":"ok","provider":"opencode"}
curl $BASE/v1/models | head -c 400   # 200, ≥15 ids preferred, all *-free (keyless)
curl -i -X POST $BASE/v1/chat/completions -H 'Content-Type: application/json' \
  -d '{"model":"oc/muse-ember-1.1-free","messages":[{"role":"user","content":"hi"}]}'
  # no key -> 401   with key -> 200 / 429 FreeUsageLimitError (never 403)
  # catalog rotates upstream (verified 2026-12-14: muse-spark retired) — pick any live *-free id from /v1/models,
  # or just run: bash scripts/layer3-kit/run-gates.sh $BASE   (auto-picks a live id, auto-resolves the key)
```

## Expected first-deploy failure modes (PE10, pre-analyzed)

1. **Port injection**: if ClawCloud injects a `PORT` env — `server.js` already
   honors it. If ClawCloud instead exposes a fixed public port ≠ 7860, set
   `PORT` to that value in env (one variable, no code patch needed).
2. **Egress IP change**: first request may fingerprint-fail upstream
   (403 FreeTierError) if ClawCloud's egress is flagged — retry once; if
   persistent, this is an upstream-side block, not a config error.
3. **TLS provisioning**: first HTTPS hit may 502 while their edge cert issues —
   wait ~1 min and re-run gates.
4. **Keep-alive (PE7)**: schedule the monthly keep-alive action immediately
   after gates pass — account cleanup after inactivity is the #1 ClawCloud
   risk. Vendors: `github.com/frankiejun/ClawCloud-Run` or `github.com/oyz8/ClawCloud-Run`.

## Risks (accepted, per top-5 research #3)

- Credit terms are a startup-bonus model, not a contractual free tier — can
  change; never make this the only layer.
- $5/mo must be confirmed to cover the chosen replica size 24/7 (PE8).
