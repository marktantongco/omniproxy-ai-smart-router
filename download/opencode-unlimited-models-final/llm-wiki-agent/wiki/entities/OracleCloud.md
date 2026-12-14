---
title: "Oracle Cloud"
type: entity
tags: [cloud, infrastructure, provider]
sources: ["layer-p-oracle-coolify-runbook"]
last_updated: "2026-11-30"
---

# Oracle Cloud

Oracle Cloud Infrastructure (OCI) provides Always Free tier ARM VMs suitable for hosting oc-proxy and Layer W components.

## Key Properties
- **Always-on**: 24/7 uptime with no sleep rules
- **Free tier**: 1,500 OCPU-h + 9,000 GB-h/month (~2 OCPU + 12 GB running 24/7)
- **Docker support**: First-class via Ubuntu images
- **Bandwidth**: 10 TB/month outbound
- **Regions**: Many available, but ARM capacity varies by region
- **Persistence**: 200 GB block storage free
- **Vendor lock-in**: None — you own the VM

## Usage in oc-proxy Stack
- Hosts oc-proxy as priority 3 off-box provider in three-provider rotation
- Used with [[Coolify]] for git-push-like deployment experience
- Can run oc-proxy + full Layer W (SearXNG + Camofox + CloakBrowser) on single VM
- Requires manual VM provisioning via OCI console
- SSH key authentication required for access

## Limitations
- Credit card required for signup (verification only, no charges)
- Regional capacity issues common for ARM shapes
- Requires manual VCN security list configuration for inbound ports