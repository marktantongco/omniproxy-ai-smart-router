---
title: "oc-proxy"
type: entity
tags: []
sources: ['overview.md', 'layer-p-oracle-coolify-runbook.md', 'layer-p-render-runbook.md']
---

# oc-proxy

`oc-proxy` is a resilient, multi-provider proxy service implemented as a core component of a three-provider rotation strategy to ensure high availability and mitigate risks associated with free-tier platform changes. Its primary significance lies in its ability to provide a consistent and reliable API endpoint, with deployments currently active on [[Northflank]] as the primary provider and [[Render]] as a secondary fallback. A third, off-box deployment on [[Oracle Cloud]] paired with [[Coolify]] serves as a contingency, ready for activation. The service is maintained with a strict upstream pin and a unified API contract across all providers, ensuring operational consistency. Deployments are managed through runbooks that cover everything from initial provisioning and live validation to specific operational procedures like keep-warm configurations on Render, and it is designed to integrate with other system components, such as Layer W, on the same infrastructure.