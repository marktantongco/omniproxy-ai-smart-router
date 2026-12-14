---
title: "Render"
type: entity
tags: [cloud, deployment, provider]
sources: ["layer-p-render-runbook"]
last_updated: "2026-11-30"
---

# Render

Cloud deployment platform providing free web services with Docker support. Used as the secondary fallback provider in the three-provider rotation strategy for oc-proxy.

## Key Properties
- **Free Tier**: 750 hours/month, 5 GB bandwidth/month, 512 MB RAM/0.1 CPU
- **Sleep Rule**: 15 minutes inactivity (requires keep-warm configuration)
- **Docker Support**: First-class via images or git repositories
- **WebSockets/SSE**: Yes (survives spin-down/spin-up cycles)
- **Custom Domains**: Paid only (free gets `<name>.onrender.com` subdomain)
- **Regions**: oregon, ohio, frankfurt, singapore

## oc-proxy Integration
- **Status**: LIVE since 2026-11-22
- **URL**: https://oc-proxy.onrender.com
- **API Base**: https://oc-proxy.onrender.com/v1
- **Service ID**: srv-dc189mjl550s73doem3g
- **Deploy ID**: dep-dc18bhrl550s73dolg50
- **Upstream Pin**: 2a41370e4ee121796bdbf65a2efeae99e80b58d1

## Operational Requirements
- **Keep-Warm**: 5-minute ping via cron or UptimeRobot to prevent sleep penalties
- **Quota Management**: Workspace-wide 750h/5GB cap limits concurrent free services
- **API Rulings**: 7 additional rulings (RR11-RR17) discovered during deployment

## Deployment Paths
1. **Path A**: External Docker image (reproducible builds)
2. **Path B**: Git-backed repository (iterative development)

## See Also
- [[Layer P]] — Deployment strategy context
- [[oc-proxy]] — Service deployed on Render
- [[Northflank]] — Primary provider
- [[Oracle Cloud]] — Off-box provider