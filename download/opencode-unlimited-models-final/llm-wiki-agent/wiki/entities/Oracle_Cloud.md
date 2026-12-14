---
title: "Oracle Cloud"
type: entity
tags: []
sources: ['overview.md', 'layer-p-oracle-coolify-runbook.md', 'layer-p-render-runbook.md', 'opendcode-v1-v2-migration-analysis.md']
---

# Oracle Cloud

In the context of this wiki, Oracle Cloud is a cloud computing platform that serves as a critical component in a multi-provider, high-availability architecture for the oc-proxy project. Its primary significance lies in its role as the "Off-box" provider in a three-provider rotation strategy, designed to ensure resilience against free-tier policy changes from other platforms. Specifically, it is utilized through its Always Free tier, which provides a 2 OCPU + 12 GB ARM virtual machine (VM) with 24/7 uptime, making it suitable for hosting the oc-proxy service alongside full Layer W components (SearXNG, Camofox, and CloakBrowser). The deployment on Oracle Cloud is managed via Coolify, which enables a streamlined, git-push-like deployment experience, and it represents a fallback option that is ready for provisioning upon OCI signup and initial execution. This strategic use of Oracle Cloud ensures operational continuity and redundancy within the project's infrastructure.