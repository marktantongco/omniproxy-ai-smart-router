---
title: "opencode v1 → v2 Migration Analysis — opencode-unlimited-models v14.1.0 → v15.0.0"
type: source
tags: [migration, opencode, analysis]
date: 2026-11-25
source_file: raw/opencode-v2-migration-analysis.md
---

## Summary
This analysis documents the migration of opencode-unlimited-models stack from v1.19.5 to v2.3.2, identifying only three required changes: plugin directory layout (file→directory), transform lifecycle fix (persistent registration), and AI SDK package normalization. The analysis includes comprehensive verification on both mock and live gateways.

## Key Claims
- The stack is **unusually V2-ready** with only three real migration items required
- **M-1 (required)**: Plugin must move from `plugins/reconcile.ts` file to `plugins/reconcile/index.ts` directory
- **M-2 (required)**: Plugin transform registration must be persistent (one registration + captured state + `ctx.model.reload()`) instead of per-interval leak
- **M-3 (config)**: 5 providers + 13 emitter instances must normalize from `@opencode/ai/providers/openai-compatible` to `aisdk:@ai-sdk/openai-compatible`
- All other official breaking changes (permissions, agents, MCP, compaction, etc.) are **N/A** for this stack
- Host verification on `@opencode/cli@2.3.2` confirmed all 8 checks PASS
- Live gateway verification against [[Northflank]] and [[Render]] deployments confirmed all 18 checks PASS

## Key Quotes
> "The stack is **unusually V2-ready** — it was authored V2-forward (plugin already uses `Plugin.define` from `@opencode/plugin`, config already uses plural `plugins`/`providers` + `package` + `settings` + `capabilities.tools`). Only **three real migration items** exist, all small."
> "Oracle is the only free tier in the entire top-5 that gives you a real always-on VM with no sleep, no per-request cap, and full Docker control." — Why Oracle+Coolify wins
> "Runtime does NOT override plugin-set User-Agent — plugin fetch reached the mock gateway as `UA="opencode/2.3.2"` verbatim; the round-1 `UA="opencode/1.19.5"` attribution resolved to the ambient auto-discovered v14 plugin whose default was 1.19.5"

## Connections
- [[op-proxy]] — main service being migrated; runtime behavior unchanged
- [[Northflank]] — Primary provider; verified live gateway compatibility
- [[Render]] — Secondary provider; verified live gateway compatibility
- [[Oracle Cloud]] — Off-box provider; part of three-provider rotation strategy
- [[Coolify]] — Deployment platform for Oracle VM path
- [[off-box loop]] — Architecture pattern unaffected by migration
- [[api-deployment]] — Deployment scripts updated for v2 provider package format
- [[Layer B]] — Consumer of this deployment via provider rotation configuration
- [[Layer W]] — SearXNG + Camofox + CloakBrowser components unaffected by migration

## Contradictions
- None detected in current wiki content