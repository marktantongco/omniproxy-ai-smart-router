---
title: "Keep-Warm"
type: concept
tags: [operation, deployment, optimization]
sources: ["layer-p-render-runbook"]
last_updated: "2026-11-30"
---

# Keep-Warm

Operational practice to prevent sleep penalties on cloud free tiers by periodically pinging services to maintain active state.

## Purpose
Prevent cold-start latency (~60 seconds on Render) caused by free tier sleep rules after periods of inactivity.

## Implementation
### Render (15-minute sleep rule)
- **Method**: 5-minute HTTP pings to `/api/health` endpoint
- **Tools**: UptimeRobot (recommended) or crontab entries
- **Script**: `oc-proxy/keep-warm.sh --install <url> 5`
- **Quota Impact**: <0.1 instance-hours/month (negligible)

### Oracle+Coolify
Not required (always-on infrastructure)

## Quota Math
| Provider | Ping Interval | Monthly Pings | Compute Impact | Quota Headroom |
|---|---|---|---|---|
| Render | 5 min | 720 | 0.1 h/mo | 99.2% → 99.1% |
| Oracle | N/A | N/A | N/A | 96% |

## Best Practices
1. **Health Endpoints**: Use lightweight `/api/health` checks rather than full API calls
2. **Monitoring**: Log ping attempts to detect failures
3. **Redundancy**: Combine UptimeRobot with local crontab for reliability
4. **Timing**: Schedule pings during expected low-traffic periods

## See Also
- [[Render]] — Primary use case for keep-warm
- [[Layer P]] — Deployment strategy requiring keep-warm
- [[off-box loop]] — Alternative architecture avoiding sleep penalties