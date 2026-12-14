---
title: "Layer P Runbook — oc-proxy on Render (FALLBACK, LIVE)"
type: source
tags: [runbook, deployment, render]
date: 2026-11-22
source_file: raw/layer-p-render-runbook.md
---

## Summary
This runbook documents the deployment of oc-proxy on Render Free Web Service as a priority 2 fallback in the three-provider rotation strategy. It covers live deployment validation, API rulings discovery, operational procedures including keep-warm configuration, and integration into the failover architecture.

## Key Claims
- Render Free Web Service is deployed as the secondary fallback provider with public URL https://oc-proxy.onrender.com and API base https://oc-proxy.onrender.com/v1/v1
- The deployment discovered 7 additional API rulings (RR11-RR17) during live execution, now patched into the deployment script
- Render's 15-minute sleep rule requires active keep-warm configuration to avoid ~60s cold-start penalties on first requests after idle periods
- Free tier quota is workspace-wide (750 hours/month and 5 GB bandwidth/month), making it binding constraint for multiple services
- The deployment passed contract testing with upstream returning 429 FreeUsageLimitError (fingerprint accepted) rather than 403 FreeTierError (fingerprint rejected)
- Two deployment paths are supported: Path A (external Docker image) for reproducibility and Path B (git-backed) for iteration

## Key Quotes
> "Render is the **fallback, not primary**: an unwarmed gateway pays a ~60-s cold-start penalty on the first request. The 5-min keep-warm cron eliminates this cost and stays inside the 750 h/month quota." — Why Render is secondary provider
> "The 15-min sleep is the reason Render is **fallback, not primary**: an unwarmed gateway pays a ~60-s cold-start penalty on the first request." — Sleep rule impact
> "Free tier quota is **workspace-wide** — 750 h/month and 5 GB/month shared across ALL free services in the workspace" — Quota scope

## Connections
- [[oc-proxy]] — main service deployed via Render API with live validation
- [[Layer B]] — consumer of this deployment via provider rotation configuration
- [[Northflank]] — Primary provider; Render serves as priority 2 fallback
- [[Oracle Cloud]] — Off-box provider; Render completes the three-provider rotation strategy
- [[Coolify]] — Alternative deployment platform for Oracle VM path
- [[off-box loop]] — Architecture pattern not used by Render (cloud-based)
- [[api-deployment]] — Scripted deployment using Render's REST API with service creation and environment variable management
- [[keep-warm]] — Critical operational requirement due to Render's 15-minute sleep rule

## Contradictions
- None detected in current wiki content