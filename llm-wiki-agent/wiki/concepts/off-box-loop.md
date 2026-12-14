---
title: "Off-Box Loop"
type: concept
tags: [architecture, latency, resilience]
sources: ["layer-p-oracle-coolify-runbook"]
last_updated: "2026-11-30"
---

# Off-Box Loop

The off-box loop is an architecture pattern where oc-proxy queries local browser-search components instead of cloud services, eliminating external dependencies and cross-platform latency.

## Benefits
- **Zero external platform dependency**: All components run on user-controlled infrastructure
- **Minimal latency**: oc-proxy ↔ SearXNG ↔ Camofox communication over localhost (~0ms vs 50-300ms across providers)
- **Single ops surface**: One security patching cycle, one backup strategy, one log rotation config
- **Cost efficiency**: Leverages free tier quotas effectively
- **Resilience**: Survives upstream platform changes or service disruptions

## Implementation
On Oracle Cloud + Coolify:
1. Deploy oc-proxy as Coolify Application
2. Deploy Layer W (SearXNG + Camofox + CloakBrowser) as separate Coolify Applications on same VM
3. Configure oc-proxy to use localhost endpoints:
   - `SEARXNG_BASE_URL=http://localhost:8080`
   - `CAMOFOX_BASE_URL=http://localhost:9377`
4. All communication happens within single VM network boundary

## Requirements
- Sufficient resources: 2 OCPU + 12GB minimum for oc-proxy + Layer W
- Docker support for containerized deployment
- Network access for initial model queries (fallback to cloud if local search fails)
- Proper environment variable configuration for localhost endpoints