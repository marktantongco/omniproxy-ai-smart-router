---
title: "Three-Provider Rotation"
type: concept
tags: [resilience, deployment, strategy]
sources: ["layer-p-oracle-coolify-runbook"]
last_updated: "2026-11-30"
---

# Three-Provider Rotation

The three-provider rotation is a resilience strategy that deploys oc-proxy across three different cloud providers to ensure service continuity if any single provider changes their free tier terms.

## Providers
1. **Primary**: [[Northflank]] — Currently live with full API support
2. **Secondary**: [[Render]] — Ready with API key and first execution
3. **Off-box**: [[Oracle Cloud]] + [[Coolify]] — Manual signup required

## Rotation Logic
- All providers maintain identical upstream pin and API contract
- Configuration in `config/opencode.json` tracks live status
- Automatic failover occurs when primary provider becomes unavailable
- Upstream pin guarantees identical behavior across all providers

## Benefits
- **Platform resilience**: Survives individual free tier changes
- **Geographic diversity**: Different regions reduce single-point failures
- **Operational learning**: Experience with multiple deployment platforms
- **Cost optimization**: Leverages best free tier offerings from each provider

## Implementation
- Each provider has its own deployment script and configuration
- Status tracked in central configuration file
- Health checks verify provider availability
- Failover logic routes requests to next available provider