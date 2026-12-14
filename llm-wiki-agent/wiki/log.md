# Wiki Log

Append-only chronological record of all operations.

Format: `## [YYYY-MM-DD] <operation> | <title>`

Parse recent entries: `grep "^## \[" wiki/log.md | tail -10`

---

## [2026-11-30] ingest | Layer P Runbook — oc-proxy on Oracle Cloud Always Free + Coolify

Added source. Key claims: Oracle Always Free ARM VM can host oc-proxy + full Layer W; Coolify enables API-based deployment; off-box loop eliminates cross-platform latency; three-provider rotation strategy ensures resilience.

## [2026-11-30] lint | Wiki health check

Ran lint. See lint-report.md for details.

## [2026-11-30] graph | Knowledge graph rebuilt

11 nodes, 50 edges (11 extracted, 39 inferred).

## [2026-11-30] query | What are the three deployment stages for Oracle+Coolify and who performs each?

Synthesized answer from 10 pages.

## [2026-11-30] ingest | Layer P Runbook — oc-proxy on Render (FALLBACK, LIVE)

Added source. Key claims: Render deployment confirmed live with 22 model IDs and passed contract testing (429 FreeUsageLimitError), discovered 7 additional API rulings (RR11-RR17), requires 5-minute keep-warm cron due to 15-minute sleep rule, workspace-wide quota limits concurrent services.

## [2026-11-30] ingest | opencode v1 → v2 Migration Analysis — opencode-unlimited-models v14.1.0 → v15.0.0

Added source. Key claims: The stack is unusually V2-ready with only three required migration changes (plugin directory layout, transform lifecycle persistence, AI SDK package normalization). Host verification on @opencode/cli@2.3.2 confirmed all 8 checks PASS. Live gateway verification against Northflank and Render deployments confirmed all 18 checks PASS.

## [2026-11-30] graph | Knowledge graph rebuilt

19 nodes, 92 edges (31 extracted, 61 inferred).

## [2026-11-30] query | Which provider is the off-box provider and why?

Synthesized answer from 2 pages.
