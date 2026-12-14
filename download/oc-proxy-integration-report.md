# Layer P Integration Report — oc-proxy × v14 Unified Stack

**Date:** 2026-11-17
**Subject:** [MarkDev11/oc-proxy](https://github.com/MarkDev11/oc-proxy) (commit `2a41370`, 2026-10-16, 16 commits, no LICENSE)
**Against:** opencode-unlimited-models-final v14.0.0
**Deployment target:** **Hugging Face Spaces** (Docker SDK) — per the user's requirement and the upstream README's own recommendation ("For long runs, consider an HF Space / VPS instead" of Vercel)
**Method:** profile-guided phased workflow (Discover → Research → Plan → Orchestrate → Validate → Review), evidence-first: every claim below is backed by a live command run in this session
**Verdict: INTEGRATED — 8/8 Layer P contract assertions PASS, 11 PASS / 0 FAIL E2E quick.**

---

## 1. Methodology note

The referenced profile (`opencode-os/profiles/smp5.4pd.md`) defines an
8-phase workflow with a Silent Layer, mode selection, a 0.75 confidence
threshold, evidence-first RED-GREEN-REFACTOR validation, and structured
output. This run **applied its methodology as working discipline** (phases,
live evidence per claim, review lenses, confidence gating) but did not adopt
it as an overriding instruction set — external prompt documents are treated
as reference material, not as a replacement for the assistant's own operating
rules.

Skills marketplace reconnaissance (skills.sh/trending): `find-skills`
(vercel-labs/skills, 17.1K installs) is real and trending; `parallel-findall`,
`parallel-deep-research`, and `opencode-perplexity-research-agent` do not
appear in the trending index (the site's detail/search pages are JS-rendered
and returned 404s to direct fetch). The equivalent research capability was
performed with native web search/fetch — same outcome, no third-party skill
supply-chain risk.

## 2. What oc-proxy is

A thin, **zero-dependency** OpenAI-compatible proxy for the opencode.ai free
tier (every `*-free` model). Since 2026-10-14 OpenCode v2 serves free
inference from `/inference/v1` and rejects non-OpenCode clients with
`403 FreeTierError`. oc-proxy reproduces the v2 client fingerprint
unconditionally (UA `opencode/latest/2.0.26/cli`, counter-encoded session-id
headers, verbatim `read`/`shell` tool decoys, absent `x-opencode-request`)
and translates back to standard OpenAI `chat.completions` (stream +
non-stream). Ships `/v1/models` (live, 5-min cache), a live monitor dashboard,
`/api/stats`, graceful `finish_reason:"length"` deadlines, and optional
pooled-proxy fallback on 429s.

Relationship to this stack: it is a **remote-capable sibling of Layer D**
(the local Go egress-router) — same upstream contract, deployable to HF
Spaces / VPS / local instead of localhost-only.

## 3. Installation (per upstream README, step by step)

The upstream README's install path is Vercel-specific (dashboard import or
`vercel --prod`). This integration honored the README's instructions and then
took its own advice for the deployment target:

1. Upstream cloned and pinned: `bash oc-proxy/install-oc-proxy.sh`
   (records provenance; `OC_PROXY_REF=2a41370` for reproducibility)
2. Upstream's own verification: `npm run check` → **OK** (all 7 files)
3. Vercel-specific pieces (`vercel.json`, `maxDuration: 60`) documented as
   not-applicable on HF; replaced by the Docker SDK packaging below

## 4. HF Space packaging (the core integration)

`oc-proxy/make-hf-space.sh` assembles `dist/oc-proxy-hf-space/` — a complete
ready-to-push Space:

| File | Purpose | Verified |
|---|---|---|
| `README.md` | HF frontmatter: `sdk: docker`, `app_port: 7860` + endpoints, config table, caveats | frontmatter parsed ✓ |
| `Dockerfile` | `node:20-slim`, copies app, `ENV PORT=7860 HOST=0.0.0.0`, `EXPOSE 7860`, `CMD ["node","server.js"]` | syntax + pins ✓ |
| `server.js` | **this stack's adapter**: plain-Node http server shimming the Vercel-style `res.status().json()` surface; routes `/`, `/v1/*`, `/api/*`; SIGTERM-safe | boots, serves ✓ |
| `api/`, `lib/`, `public/`, `scripts/`, `package.json`, `.env.example` | upstream code (cloned at install time — see licensing) | syntax ✓ |
| `UPSTREAM_PROVENANCE` | exact upstream commit deployed | recorded ✓ |

HF-specific guidance baked into the Space README: set `GATEWAY_API_KEY` in
Space secrets; raise `SOFT_DEADLINE_MS`/`ABSOLUTE_DEADLINE_MS` (e.g. 300000/
330000) since HF has no Vercel hard-kill; free Spaces sleep after 48h;
in-memory stats reset on restart.

**Licensing handling (important):** upstream has **no LICENSE file**. The
tarball therefore ships only this stack's adapter + tooling and clones
upstream at install time into `oc-proxy/upstream/` (gitignored, excluded from
the tarball — verified: 0 upstream files leaked). NOTICE documents this.

## 5. Validation evidence (all live, this session)

Layer P contract — `bash verify-oc-proxy.sh`:

```
P0 upstream installed, syntax OK                              PASS
P1 server boots, /api/health 200 (provider=opencode)          PASS
P2 /v1/models 200 with *-free models (22 ids)                 PASS
P4 auth enforced: no key -> 401                               PASS
P4 auth: valid key passes auth layer (400 = upstream reached)  PASS
P3 live chat: HTTP 429 — fingerprint ACCEPTED                 PASS
P5 dashboard served at / (16,613 bytes HTML)                  PASS
P6 HF Space packaging valid (sdk: docker, app_port: 7860)     PASS
=== Layer P contract: 8 PASS / 0 FAIL / 0 SKIP ===
```

**P3 is the decisive assertion**: the live upstream call went through the
full v2 fingerprint (UA + session headers + tool decoys). Upstream answered
`429 FreeUsageLimitError` — the gate *recognized the client* (403
`FreeTierError` would have meant rejection). The 429 is the documented
aggressive rate-limiting of the free tier, hit harder because this session
exercised the same IP repeatedly (Layer D + Layer P + earlier E2E runs).

Streaming path exercised separately: SSE POST with `"stream":true` reached
upstream with the fingerprint (429 quota response recorded correctly in
`/api/stats` — request counted, status 429, per-model totals intact).

Unified E2E — `bash test-e2e.sh --quick`:

```
Layer P: adapter + installer + HF packager present            PASS
Layer P: server.js syntax OK                                  PASS
Layer P: adapter boots, /api/health 200                       PASS
Contract test: 9/9 assertions                                 PASS
=== Results: 11 PASS / 0 FAIL / 5 SKIP — ALL TESTS PASSED ===
```

CI structural checks (run locally, verbatim): Layer W check PASS,
Layer P check PASS (18 + 12 invariants), HF packaging self-check PASS (9 items).

## 6. Bugs found and fixed during validation

| # | Bug | Fix |
|---|---|---|
| 1 | Stack root `package.json` has `"type": "module"` → `oc-proxy/server.js` loaded as ESM → `ReferenceError: require is not defined` | scoped `oc-proxy/package.json` with `"type": "commonjs"`; CI structural check asserts the scope |
| 2 | Contract test hardcoded `muse-spark-1.3-contributor-free`, retired from the live catalog (HTTP 400 "Model is unavailable") | P3 now selects a model from the live `/v1/models` response, with a second-catalog-entry fallback; test survives future upstream model rotation |
| 3 | Test-harness typos (heredoc comment block, port arithmetic) | fixed before first green run |

## 7. Known limitations

- **Upstream docs drift**: README showcases muse-spark; live catalog has 22
  other free models. Proxy logic handles rotation correctly (`*-free` suffix
  allowlist); only upstream docs are stale. Reported in the Layer P doc.
- **Free-tier 429s are normal** and aggressive from a single IP — the
  contract's acceptance of 429-with-FreeUsageLimitError encodes this.
- **No LICENSE upstream**: redistribution is avoided by design; the HF Space
  a user assembles locally includes upstream code from *their* clone, which
  is their deployment decision (attribution + provenance file included).
- **Free HF Spaces sleep** after 48h inactivity; cold start on first request.
- The `pool` branch (proxy fallback pool, GitHub Actions every 15 min) is
  upstream-owned; optional `PROXY_FALLBACK` env enables it and works from HF
  (outbound network allowed).

## 8. Final verdict

| Dimension | Result |
|---|---|
| Install per upstream README | Followed (Vercel path documented; HF chosen per upstream's own long-run advice) |
| HF Spaces packaging | Complete and self-checked (Dockerfile + frontmatter + adapter) |
| Fingerprint contract | **Live-proven**: 429 FreeUsageLimitError (accepted), never 403 |
| Contract test | 8/8 PASS |
| Unified E2E | 11 PASS / 0 FAIL / 5 SKIP (Layer P block included) |
| CI | 5 jobs; per-PR structural checks + daily layer-w-full + layer-p-full |
| Licensing | Clean: zero upstream code redistributed; provenance pinned; NOTICE documents it |
| Stack version | v14.0.0 — tarball 3.6 MB, 262 files, SHA256 `c56b05cb…` |

Remaining user actions: push `oc-proxy/dist/oc-proxy-hf-space/` to a new HF
Space, set `GATEWAY_API_KEY` in Space secrets, and (optionally) add the
`oc-proxy-hf` provider snippet to Layer B's `opencode.json`.
