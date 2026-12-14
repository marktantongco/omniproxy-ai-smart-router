---
title: "OpenCode"
type: entity
tags: [platform, cli, ai]
sources: ["opencode-v1-v2-migration-analysis"]
last_updated: "2026-11-30"
---

# OpenCode

OpenCode is an AI platform and CLI tool that provides plugin architecture and model routing capabilities. The platform underwent significant changes in v2.0, including plugin API updates, server API changes, and terminal client configuration updates.

## Key Versions
- **v1.19.5**: Previous version used by the opencode-unlimited-models stack
- **v2.3.2**: Target migration version with breaking changes in plugin API, server API, and terminal config

## Migration Impact
The opencode-unlimited-models stack required only three changes for v2.3.2 compatibility:
1. Plugin directory layout (file→directory)
2. Transform lifecycle persistence
3. AI SDK package normalization

## Platform Features
- Plugin architecture with `Plugin.define()` and context APIs
- Model routing and provider management
- Session management and completion handling
- Configuration system with plural `plugins`/`providers`
- Transform system for model reconciliation

## Verification
- Host verification on `@opencode/cli@2.3.2` confirmed all 8 checks PASS
- Live gateway verification against [[Northflank]] and [[Render]] deployments confirmed all 18 checks PASS

## Key APIs
- `ctx.model.transform()` - Persistent transform registration
- `ctx.provider.list()` - Provider enumeration with async loading
- `ctx.model.reload()` - Model catalog refresh
- Session API with envelope responses
