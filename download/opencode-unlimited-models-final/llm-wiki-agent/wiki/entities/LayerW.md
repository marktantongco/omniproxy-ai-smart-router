---
title: "Layer W"
type: entity
tags: [search, browser, scraping]
sources: ["layer-p-oracle-coolify-runbook"]
last_updated: "2026-11-30"
---

# Layer W

Layer W is the browser-search component of the oc-proxy stack, providing SearXNG for search and Camofox + CloakBrowser for scraping.

## Components
- **SearXNG**: Privacy-respecting metasearch engine (port 8080)
- **Camofox**: Browser automation proxy for scraping (port 9377)
- **CloakBrowser**: Browser instance for rendering (pinned version 0.6.3)

## Off-Box Integration
When deployed on the same VM as oc-proxy:
- SearXNG queries run over localhost (0ms latency)
- Camofox scrapes content for oc-proxy
- CloakBrowser renders pages for JavaScript-heavy sites
- Eliminates cross-platform latency and external dependencies

## Deployment
- Deployed as separate Coolify Applications on Oracle VM
- Custom Docker images required for Camofox and CloakBrowser
- Configured to communicate over localhost endpoints
- Resource usage: ~4GB total (SearXNG ~256MB, Camofox ~1GB, CloakBrowser ~2GB)

## Configuration
```yaml
# oc-proxy environment variables for local Layer W
SEARXNG_BASE_URL=http://localhost:8080
CAMOFOX_BASE_URL=http://localhost:9377
```