# Documentation Index

Full documentation for the opencode-unlimited-models v15.2.1 stack. Each link below is a deep dive into one aspect of the stack.

## Getting started

- [Home (README)](../) — what this is, 60-second quick start, architecture overview
- [QUICKSTART.md](../QUICKSTART.md) — minimal path, 60 seconds to first answer
- [INSTALL.md](../INSTALL.md) — full reference, layer-by-layer install, troubleshooting
- [INSTALL-AI.md](../INSTALL-AI.md) — AI-agent installer guide (assertion-based, machine-actionable)
- [CHANGELOG.md](../CHANGELOG.md) — version-by-version diff log (v1 → v15.2.1)
- [CONTRIBUTING.md](../CONTRIBUTING.md) — how to contribute
- [LICENSE](../LICENSE) — MIT
- [NOTICE](../NOTICE) — third-party attributions

## Layer documentation

- [Layer A — opencode Console discovery](https://opencode.ai/docs)
- [Layer B — `config/opencode.json`](../config/opencode.json) — 6 providers + `providerRotation` block
- [Layer C — sphinx-lite](../sphinx-lite/)
- [Layer D — opencode-egress-router](../opencode-proxy/README-upstream.md) — Layer D source (Go)
- [Layer D_thin — reconcile plugin](../plugins/reconcile/)
- [Layer F — proxy-hunter + vps-proxy](../proxy-hunter/) — outbound IP rotation
- [Layer G — zen-unlimited-linux](../zen-unlimited-linux/)
- [Layer CF — Cloudflare Workers proxy](../cf-worker-proxy/)
- [Layer W — browser-search v3.2.1](../browser-search/README-STACK.md) — SearXNG → Camofox → CloakBrowser
- [Layer P — oc-proxy](../oc-proxy/README-STACK.md) — three-provider rotation
- [Layer P expansion — layer-3 activation kit](../layer3-activation-kit/README.md) — ClawCloud SG · Cloudflare Workers · GCP e2-micro hedges (v15.2.1)

## Deploy guides (Layer P)

- [opencode V1 → V2 migration analysis](opencode-v2-migration-analysis.md) — v15.0.0 research artifact + v15.0.1 host verification (H1-H8) + v15.1.0 LIVE-GATEWAY verification §10 (18/18 PASS, rulings F11-F15)
- [Northflank step-by-step guide](northflank-deploy-guide.md) — PRIMARY path, free Sandbox tier (507 lines)
- [Layer P — Northflank runbook](layer-p-northflank-runbook.md) — POST-EXECUTION record: live deployment facts, R1-R10 API rulings, V1-V4 validation evidence
- [Layer P — Render runbook](layer-p-render-runbook.md) — FALLBACK LIVE record: RR1-RR18 rulings (8 discovered live/verified), V8-V11 evidence, keep-warm cron, troubleshooting
- [Layer P — Oracle + Coolify off-box runbook](layer-p-oracle-coolify-runbook.md) — OFF-BOX path, pre-execution guide with OR1-OR10 rulings, three-stage deployment (OCI VM → Coolify install → API deploy), Layer W co-hosting, full off-box loop completion
- [Top 5 free alternatives to HF Spaces and Vercel](free-hf-vercel-alternatives-top5.md) — research with confidence scores (A1-A9 claims)
- [Top 5 free alternatives — 2026-12-13 refresh](top5-free-alternatives-research.md) — current-market verification incl. HF/AWS/Koyeb exclusions and GCP cost truth (~$3.65/mo)
- [Layer-3 activation kit preflight](../layer3-activation-kit/clawcloud/PREFLIGHT.md) — ClawCloud SG PE1–PE10 (all checks done 2026-12-13)
- [Cloudflare Workers deploy guide](../layer3-activation-kit/cf-oc-proxy-worker/DEPLOY.md) — 5-minute deploy; 43/43 harness + real-workerd runtime validation
- [GCP e2-micro kit](../layer3-activation-kit/gcp-e2micro/README.md) — durable free VM; idempotent provision + $1 leak alarm
- [PAYG upgrade walkthrough](payg-upgrade-walkthrough.md) — the only path back to a real OCI A1: S1–S6 console steps + 4/24 auto-relaunch ($0 free-hours math)
- [Escape-hatch runbooks](escape-hatch-runbooks.md) — decision order when a layer dies; keep-alive + failure modes (PE-series)
- [Ops status board](ops-status-board.md) — cold-start recovery in one page: live layers, cron jobs, one-command health checks
- [End-to-end beginner's guide](beginners-guide-end-to-end.md) — copy-ready zero-to-three-provider pipeline: OCI signup → API key → Stage A/B/C → Layer B wiring → rotation verification, with gateway-source URLs, 401/429 rule, troubleshooting map (OR/RR/T refs)

## Validation & testing

- `bash scripts/layer3-kit/run-gates.sh <BASE_URL> [layer]` — any-layer 4-gate contract (v15.2.1; auto key resolution, auto live-model pick)
- `python3 scripts/layer3-kit/snapshot-catalog.py` — upstream catalog snapshot + drift diff (watchdog baseline)
- `node scripts/layer3-kit/test-worker.mjs` — Workers port harness (43 checks, zero quota)
- `bash verify-a-contract.sh` — Layer A + D_thin (9 assertions)
- `bash oc-proxy/keep-warm.sh --status` — Layer P keep-warm pinger (install/remove/one-shot)
- `bash verify-oc-proxy.sh` — Layer P (8 assertions)
- `bash verify-browser-search.sh` — Layer W (6 assertions)
- `bash benchmark-layer-w.sh` — Layer W performance baselines
- `bash test-e2e.sh` — 8-path end-to-end
- [.github/workflows/test.yml](../.github/workflows/test.yml) — CI: 4 jobs + daily 03:30 UTC schedule

## Examples

- [`examples/index.layer-w.ts`](../examples/index.layer-w.ts) — Layer W E2E
- [`examples/index.layer-w-compare.ts`](../examples/index.layer-w-compare.ts) — free vs paid model
- [`examples/index.layer-w-multilingual.ts`](../examples/index.layer-w-multilingual.ts) — `--lang ja/zh`
- [`examples/index.oc-proxy-agent.ts`](../examples/index.oc-proxy-agent.ts) — Layer W → Layer P off-box loop

## External

- [Source repository](https://github.com/marktantongco/opencode-unlimited-models)
- [Issue tracker](https://github.com/marktantongco/opencode-unlimited-models/issues)
- [GitHub Actions CI](https://github.com/marktantongco/opencode-unlimited-models/actions)
