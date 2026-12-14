---
title: "API Deployment"
type: concept
tags: [automation, deployment, coolify]
sources: ["layer-p-oracle-coolify-runbook"]
last_updated: "2026-11-30"
---

# API Deployment

API deployment is a scripted deployment approach using Coolify's REST API to automate the deployment of applications without manual UI interaction.

## Key Features
- **Programmatic**: Full deployment lifecycle via HTTP calls
- **Docker-first**: Uses docker_compose_raw for self-contained deployments
- **Idempotent**: Can be re-run safely for updates or recovery
- **Status polling**: Monitors deployment progress until completion
- **Validation**: Post-deployment health checks and contract verification

## API Flow
1. **Authentication**: Use Coolify API token for Bearer auth
2. **Server discovery**: `GET /api/v1/servers` to locate target server
3. **Project management**: `GET /api/v1/projects` or create if missing
4. **Application creation**: `POST /api/v1/applications` with docker_compose_raw
5. **Deploy trigger**: `POST /api/v1/applications/{uuid}/deploy`
6. **Status monitoring**: Poll `GET /api/v1/applications/{uuid}/deployments`
7. **Validation**: Check health endpoints and API contract

## Use Case in oc-proxy
- Deploys oc-proxy on Oracle Cloud VMs via Coolify
- Handles Docker image transfer via SCP/rsync
- Manages environment variables and secrets
- Automates the entire deployment from script execution to live service
- Enables automated recovery and redeployment strategies