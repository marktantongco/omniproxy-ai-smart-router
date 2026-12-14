---
title: "Coolify"
type: entity
tags: [deployment, platform, docker]
sources: ["layer-p-oracle-coolify-runbook"]
last_updated: "2026-11-30"
---

# Coolify

Coolify is an open-source (Apache-2.0) self-hosted deployment platform that provides Vercel-like git-push deployment experience over raw infrastructure.

## Key Properties
- **License**: Apache 2.0 (no vendor lock-in)
- **Deployment primitive**: Docker-first with docker_compose_raw support
- **TLS**: Automatic Let's Encrypt certificate management
- **API**: Full REST API for programmatic deployment
- **Web dashboard**: Admin interface for management
- **Self-hosted**: Runs on your own infrastructure

## Usage in oc-proxy Stack
- Used for deploying oc-proxy on Oracle Cloud VMs
- Enables scripted deployment via [[Coolify API]]
- Manages Docker containers and Traefik reverse proxy
- Provides automatic domain generation via sslip.io or custom DNS
- API tokens provide full access (no fine-grained scopes yet)

## API Integration
- Deploy applications via `POST /api/v1/applications` with docker_compose_raw
- Trigger deployments with `POST /api/v1/applications/{uuid}/deploy`
- Monitor deployment status via `GET /api/v1/applications/{uuid}/deployments`
- Environment variables managed via `PUT /api/v1/applications/{uuid}/envs`

## Security Considerations
- API tokens have full read/write access (treat as cloud credentials)
- Dashboard should have restricted IP access in production
- First-time setup requires interactive browser-based admin creation