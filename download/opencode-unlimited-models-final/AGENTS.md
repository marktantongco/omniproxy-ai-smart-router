# AGENTS.md — opencode agent instructions for this workspace

## llm-wiki-agent (installed 2026-12-01)

A persistent, self-compounding knowledge wiki lives at `llm-wiki-agent/`.
Drop source documents into `llm-wiki-agent/raw/` and use these triggers —
the agent reads them, extracts knowledge, and maintains the wiki. You never
write wiki pages by hand.

### Triggers (natural language works too)

| Command | What it does |
|---|---|
| `bash llm-wiki-agent/run-wiki.sh ingest <file-or-dir>` | ingest source (md/pdf/docx/pptx/xlsx/html auto-converted) |
| `bash llm-wiki-agent/run-wiki.sh query "<question>"` | synthesize answer from wiki pages |
| `bash llm-wiki-agent/run-wiki.sh lint` | find orphans, contradictions, data gaps |
| `bash llm-wiki-agent/run-wiki.sh heal` | auto-create missing entity/concept pages |
| `bash llm-wiki-agent/run-wiki.sh build-graph` | rebuild `graph/graph.html` (vis.js, opens in browser) |
| `bash llm-wiki-agent/run-wiki.sh health` | structural checks (no LLM calls) |

### LLM backend chain

`run-wiki.sh` auto-resolves the backend, in order: local z-ai bridge
(`mini-services/oc-llm-bridge/`, port 8756) -> oc-proxy Render (P2) -> oc-proxy
Northflank (P1). Override with `WIKI_BACKEND=render|northflank|bridge`. Gateway
keys are read from env (`OC_PROXY_OC_KEY`, `NF_GATEWAY_KEY`) at runtime only —
never hardcode keys into any file.

### Schema

Wiki page formats and workflows are defined in `llm-wiki-agent/AGENTS.md`
(repo-local schema). Wiki content lives in `llm-wiki-agent/wiki/` (index,
overview, sources/, entities/, concepts/, syntheses/) and
`llm-wiki-agent/graph/` (graph.json, graph.html).

### Already ingested

- `layer-p-oracle-coolify-runbook.md` (Oracle+Coolify deploy, OR1-OR10)
- `layer-p-render-runbook.md` (Render deploy + RR11-RR17 era)
- `opencode-v2-migration-analysis.md` (v1->v2 main program + plugin migration)

### Conventions

- After ingesting new sources, run `heal` then `build-graph` to keep links and
  the graph current.
- Query answers shown by `query.py` can be filed as `wiki/syntheses/` pages —
  ask before writing them.
- The wiki is plain markdown; it is Obsidian-compatible (`[[wikilinks]]`).
