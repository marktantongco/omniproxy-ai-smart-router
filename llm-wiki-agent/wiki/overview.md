---
title: "Overview"
type: synthesis
tags: []
sources: ["layer-p-oracle-coolify-runbook", "layer-p-render-runbook"]
last_updated: "2026-11-30"
---

# Overview

*This page is maintained by the LLM. It is updated on every ingest to reflect the current synthesis across all sources.*

## Architecture Overview
The system implements a three-provider rotation strategy for oc-proxy deployment, ensuring resilience against free-tier platform changes:

1. **Primary**: [[Northflank]] — Currently live with full API deployment
2. **Secondary**: [[Render]] — LIVE since 2026-11-22 with keep-warm requirement
3. **Off-box**: [[Oracle Cloud]] + [[Coolify]] — Ready for OCI signup and first run

All providers maintain identical upstream pin (`2a41370e4ee121796bdbf65a2efeae99e80b58d1`) and API contract, ensuring seamless failover.

## Key Components
- **oc-proxy**: Main API gateway with auth gate, rate limiting, and model routing
- **Layer W**: SearXNG + Camofox + CloakBrowser for browser-based search and scraping
- **Deployment platforms**: [[Coolify]] (self-hosted), [[Northflank]], [[Render]]
- **Infrastructure**: Oracle Always Free ARM VM (2 OCPU + 12 GB) with Docker support

## Deployment Status
| Provider | Status | Key Requirements |
|---|---|---|
| Northflank | LIVE | — |
| Render | LIVE | 5-min keep-warm cron (critical for 15-min sleep rule) |
| Oracle+Coolify | READY | OCI signup + ORACLE_SSH_HOST + COOLIFY_API_TOKEN |

## Off-Box Architecture
The Oracle+Coolify path enables a complete off-box loop where:
- oc-proxy queries local SearXNG over localhost (0ms latency)
- SearXNG scrapes via local Camofox instance
- Camofox renders via local CloakBrowser
- All components run on single Oracle VM, reducing operational surface

## Cost Models
### Render Free Workspace
| Item | Rate | 24/7 usage | % of 750 h cap | % of 5 GB cap |
|---|---|---|---|---|
| oc-proxy free instance | 1 h per hour | 744 h/mo | 99.2% | — |
| Inbound traffic | free | <10 MB/mo | — | 0.2% |
| Outbound traffic | metered | ~500 MB/mo | — | 10% |
| **Headroom** | | | **0.8% slack** | **~90% slack** |

### Oracle Always Free Utilization
| Resource | Usage | Quota | Percentage |
|---|---|---|---|
| Compute | 1,440/1,500 OCPU-h | 96% |
| Memory | 8,640/9,000 GB-h | 96% |
| Storage | ~10GB/200GB | 5% |
| Bandwidth | ~50GB/10TB | 0.5% |

## Next Steps
1. **Render**: Complete keep-warm cron setup (`bash oc-proxy/keep-warm.sh --install https://oc-proxy.onrender.com 5`)
2. **Render**: Rotate credentials (RENDER_API_KEY and GATEWAY_API_KEY shared during live run)
3. **Oracle+Coolify**: Complete first deployment with live VM
4. **Oracle+Coolify**: Deploy Layer W components on same VM via Coolify
5. **All providers**: Verify three-provider rotation in config/opencode.json