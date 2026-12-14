---
title: "Layer P Runbook — oc-proxy on Oracle Cloud Always Free + Coolify"
type: source
tags: [runbook, deployment, oracle, coolify]
date: 2026-11-18
source_file: raw/layer-p-oracle-coolify-runbook.md
---

## Summary
This runbook documents the deployment of oc-proxy on Oracle Cloud Always Free ARM VM using Coolify as a deployment layer, completing a three-provider off-box loop with Northflank and Render. It covers manual VM provisioning, scripted Docker/Coolify installation, API-based deployment, and Layer W component integration on the same VM.

## Key Claims
- Oracle Cloud Always Free provides 2 OCPU + 12 GB ARM VM with 24/7 uptime, making it suitable for hosting oc-proxy plus full Layer W (SearXNG + Camofox + CloakBrowser)
- Coolify enables git-push-like deployment experience over raw VM with Docker-first primitives and automatic Traefik + Let's Encrypt TLS
- The deployment script handles Stage B (Docker + Coolify install) and Stage C (API-based oc-proxy deployment) while Stage A (VM provisioning) requires manual OCI console setup
- Oracle VCN requires explicit port opening for SSH (22), HTTP (80), HTTPS (443), oc-proxy (7860), Coolify dashboard (8000), SearXNG (8080), and Camofox (9377)
- The off-box loop enables oc-proxy to query SearXNG over localhost, eliminating cross-platform latency and reducing operational surface
- Compute utilization is 96% of free quota (1,440/1,500 OCPU-h and 8,640/9,000 GB-h monthly), requiring careful monitoring to avoid overage

## Key Quotes
> "Oracle is the only free tier in the entire top-5 that gives you a real always-on VM with no sleep, no per-request cap, and full Docker control." — Why Oracle+Coolify wins
> "2 OCPU + 12 GB is enough to host oc-proxy AND Layer W (SearXNG + Camofox + CloakBrowser) on the same box — a one-shot off-box loop for the whole stack." — Capacity justification
> "Coolify tokens are full-access only (read/write everything) — treat the token as a cloud credential; rotate by deleting and recreating in Coolify UI." — OR5 ruling

## Connections
- [[oc-proxy]] — main service being deployed via Coolify API
- [[Layer W]] — SearXNG + Camofox + CloakBrowser components deployed on same Oracle VM
- [[Coolify]] — Apache-2.0 self-hosted deployment platform used for oc-proxy and Layer W
- [[Oracle Cloud]] — Infrastructure provider offering Always Free ARM VM with Docker support
- [[Northflank]] — Primary provider; Oracle+Coolify serves as priority 3 off-box fallback
- [[Render]] — Secondary provider; completes the three-provider rotation strategy
- [[off-box loop]] — Architecture pattern where oc-proxy queries local SearXNG/Camofox instead of cloud services
- [[api-deployment]] — Scripted deployment using Coolify's REST API with docker_compose_raw payloads

## Contradictions
- None detected in current wiki content