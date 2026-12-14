---
title: "Plugin Architecture"
type: concept
tags: [architecture, opencode, plugins]
sources: ["opencode-v1-v2-migration-analysis"]
last_updated: "2026-11-30"
---

# Plugin Architecture

OpenCode's plugin architecture provides extensible functionality through a defined API system. The architecture evolved significantly in v2.0 with breaking changes to plugin loading, transform lifecycle, and configuration.

## v1 vs v2 Changes

### Plugin Loading
- **v1**: Supported both file and directory paths
- **v2**: **Directories only** - file configs are skipped with warnings
- **Migration**: Move `plugins/reconcile.ts` → `plugins/reconcile/index.ts`

### Transform Lifecycle
- **v1**: Transform registration could be called repeatedly (per interval)
- **v2**: **Persistent registration** - transforms are replayable state edits
- **Migration**: One transform + captured state + `ctx.model.reload()` on change

### Context APIs
- `ctx.model.transform()` - Persistent transform registration
- `ctx.provider.list()` - Provider enumeration (async loading requires per-pass re-capture)
- `ctx.model.reload()` - Model catalog refresh

## Plugin Discovery
- Root-level `plugins/` directories are auto-discovered
- Configured paths must reference directories
- Project-local plugins are not visible in `opencode plugin list` but load correctly
- Structured evidence available in `log/opencode.log`

## Best Practices
- Keep setup idempotent (cleanup clears timers, transforms)
- Use file-based persistence for debugging (console.log invisible in serve mode)
- Capture provider list per-pass due to async loading
- Handle unknown custom config keys (they're stripped from runtime API)

## Verification
- Plugin loading confirmed via structured log entries
- Transform persistence verified through probe plugins
- Provider list shape confirmed as `{location, data:[...]}`
