---
title: "Northflank"
type: entity
tags: []
sources: ['overview.md', 'layer-p-oracle-coolify-runbook.md']
---

# Northflank

In the context of this wiki, Northflank is a primary cloud service provider and deployment platform used in a three-provider rotation strategy for hosting the `oc-proxy` project. It is currently the live, active deployment for the project, maintaining a full API implementation with a specific upstream code pin. Its primary significance lies in its role as the first line of defense in a resilient architecture designed to ensure continuous uptime and mitigate risks associated with changes in free-tier offerings from other platforms. As part of this strategy, Northflank works alongside Render (as a secondary provider) and an Oracle Cloud + Coolify combination (as an off-box provider), all of which maintain identical upstream code and API contracts to enable seamless failover.