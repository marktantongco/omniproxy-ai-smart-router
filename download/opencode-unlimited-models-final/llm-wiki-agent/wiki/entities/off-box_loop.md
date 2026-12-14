---
title: "off-box loop"
type: entity
tags: [architecture, deployment, strategy, reliability]
sources: ['overview.md', 'layer-p-oracle-coolify-runbook.md', 'layer-p-render-runbook.md', 'opencode-v1-v2-migration-analysis.md']
---

# off-box loop

The `off-box loop` is a core architectural strategy for ensuring high availability and resilience in the deployment of the `oc-proxy` service, implemented as a three-provider rotation system. This "loop" consists of three distinct deployment environments: a primary provider ([[Northflank]]), a secondary fallback provider ([[Render]]), and an "off-box" third provider that operates outside the primary ecosystem. The "off-box" component, currently implemented using [[Oracle Cloud]]'s Always Free ARM VM in conjunction with [[Coolify]], serves as a critical fail-safe, designed to be completely decoupled from the platforms used by the primary and secondary providers. This strategic decoupling ensures that the entire system remains operational even if a major platform change or outage affects the other two providers. The loop is maintained by ensuring all providers run an identical upstream pin and API contract, with the off-box provider requiring manual provisioning and setup to establish its place in the rotation. The significance of this loop lies in its ability to provide a robust, multi-layered defense against service disruption, making the oc-proxy infrastructure unusually resilient to platform-specific failures.