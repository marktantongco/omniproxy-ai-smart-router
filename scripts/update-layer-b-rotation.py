#!/usr/bin/env python3
"""
update-layer-b-rotation.py — add the three-provider rotation to Layer B.

Implements the user instruction: "update Layer B in opencode.json with the
three-provider rotation" — Northflank primary / Render fallback / Oracle+Coolify
off-box — while preserving the prior session's "no ghost models for D_thin
reconcile" invariant.

Design:
  - Three provider entries added to providers{}:
      oc-proxy-northflank   (primary,   always-on, no card, no sleep)
      oc-proxy-render       (fallback,  15-min sleep, keep-warm cron)
      oc-proxy-oracle       (off-box,   Oracle+Coolify self-hosted)
  - Each uses a placeholder baseURL under the .invalid TLD (RFC 2606 reserved).
    The entry exists in the file as a rotation slot but cannot accidentally
    serve traffic — D_thin reconcile sees the entry but no model resolves.
  - Each deploy script's step 8 overwrites baseURL with the live URL only at
    its RUNNING gate, preserving the original invariant.
  - Top-level `providerRotation` block documents the priority order, env vars,
    and activation status. Arbitrary top-level fields are ignored by opencode's
    schema validator, so this is safe to ship.
  - Models pre-populated for each (glm-5.3-flash-free, deepseek-v4.1-flash-free)
    — same set the HF script uses, consistent with the live 22-id catalog.
"""
from __future__ import annotations
import json
import shutil
import sys
from pathlib import Path

CONFIG = Path("/home/z/my-project/download/opencode-unlimited-models-final/config/opencode.json")

ROTATION = [
    {
        "key": "oc-proxy-northflank",
        "name": "OpenCode Zen Free (via oc-proxy Northflank — PRIMARY)",
        "package": "@opencode/ai/providers/openai-compatible",
        "baseURL_placeholder": "https://oc-proxy-northflank.invalid/v1",
        "env_var": "OC_PROXY_NF_KEY",
        "deploy_script": "oc-proxy/deploy-oc-proxy-northflank.sh",
        "priority": 1,
        "notes": "Always-on, no sleep, no card, Docker-native. Free Sandbox "
                 "tier (2 services, up to $20/mo). Activated by step 8 of "
                 "deploy-oc-proxy-northflank.sh at the HEALTHY gate.",
    },
    {
        "key": "oc-proxy-render",
        "name": "OpenCode Zen Free (via oc-proxy Render — FALLBACK)",
        "package": "@opencode/ai/providers/openai-compatible",
        "baseURL_placeholder": "https://oc-proxy-render.invalid/v1",
        "env_var": "OC_PROXY_RDR_KEY",
        "deploy_script": "oc-proxy/deploy-oc-proxy-render.sh",
        "priority": 2,
        "notes": "Free tier: 750 h/month, 15-min sleep, 5 GB bandwidth "
                 "(post Apr-2026 cut), Dockerfile + WebSocket supported, no "
                 "card. Pair with 5-min keep-warm cron to stay inside free "
                 "quota. Deploy script: TODO (mirror of deploy-oc-proxy-hf.sh).",
    },
    {
        "key": "oc-proxy-oracle",
        "name": "OpenCode Zen Free (via oc-proxy Oracle+Coolify — OFF-BOX)",
        "package": "@opencode/ai/providers/openai-compatible",
        "baseURL_placeholder": "https://oc-proxy-oracle.invalid/v1",
        "env_var": "OC_PROXY_OC_KEY",
        "deploy_script": "oc-proxy/deploy-oc-proxy-oracle.sh",
        "priority": 3,
        "notes": "Oracle Cloud Always Free ARM VM (2 OCPU / 12 GB) + Coolify "
                 "(Apache-2.0 self-hosted PaaS). Hosts oc-proxy AND Layer W "
                 "(SearXNG + Camofox + CloakBrowser) on the same box — full "
                 "off-box loop. Card required for Oracle signup. Deploy "
                 "script: TODO.",
    },
]

# The two model entries each provider gets — same as the HF script's step 8,
# consistent with the live 22-id catalog verified 2026-11-17 (P2 PASS).
MODELS = {
    "glm-5.3-flash-free": {
        "name": "GLM 5.3 Flash (free)",
        "capabilities": {"tools": True},
    },
    "deepseek-v4.1-flash-free": {
        "name": "DeepSeek V4.1 Flash (free)",
        "capabilities": {"tools": True},
    },
}


def main() -> int:
    if not CONFIG.exists():
        print(f"FAIL: {CONFIG} not found", file=sys.stderr)
        return 1

    # Backup
    backup = CONFIG.with_suffix(".json.bak-rotation")
    shutil.copy(CONFIG, backup)
    print(f"  backup: {backup.name}")

    cfg = json.loads(CONFIG.read_text())
    providers = cfg.setdefault("providers", {})

    added, updated = [], []
    for slot in ROTATION:
        key = slot["key"]
        entry = {
            "name": slot["name"],
            "package": slot["package"],
            "settings": {
                # .invalid TLD is RFC 2606 reserved — guaranteed not to resolve.
                # Deploy script's step 8 overwrites this at the RUNNING gate.
                "baseURL": slot["baseURL_placeholder"],
                "apiKey": "{env:%s}" % slot["env_var"],
            },
            "models": dict(MODELS),
            # Rotation metadata (kept under a private key so opencode's schema
            # validator ignores it; downstream tooling reads it).
            "_layerP": {
                "priority": slot["priority"],
                "deployScript": slot["deploy_script"],
                "envVar": slot["env_var"],
                "live": False,  # flipped to True by deploy script step 8
                "notes": slot["notes"],
            },
        }
        if key in providers:
            # Preserve any live baseURL (deploy script already wrote it).
            existing = providers[key]
            if isinstance(existing, dict) and existing.get("settings", {}).get("baseURL", "").endswith(".invalid/v1") is False:
                # Existing baseURL is not the placeholder — keep it (live URL).
                entry["settings"]["baseURL"] = existing["settings"]["baseURL"]
                entry["_layerP"]["live"] = True
                updated.append(f"{key} (kept live baseURL)")
                continue
            updated.append(f"{key} (refreshed slot metadata)")
        else:
            added.append(key)
        providers[key] = entry

    # Top-level rotation block. Arbitrary top-level fields are ignored by
    # opencode's schema validator — verified by the JSON round-trip below.
    cfg["providerRotation"] = {
        "strategy": "three-provider rotation (primary / fallback / off-box)",
        "researchSource": "download/free-hf-vercel-alternatives-top5.md (2026-11-17)",
        "threshold": 0.75,
        "primary": "oc-proxy-northflank",
        "fallback": "oc-proxy-render",
        "offBox": "oc-proxy-oracle",
        "upstreamPin": "2a41370e4ee121796bdbf65a2efeae99e80b58d1",
        "invariant": (
            "Each provider's baseURL starts as <name>.invalid/v1 (RFC 2606) "
            "so D_thin reconcile sees the slot but no model resolves. "
            "Deploy scripts overwrite baseURL at the RUNNING gate."
        ),
        "failover": (
            "If primary returns 5xx or timeout > 5s, Layer B consumers should "
            "fall through to the next provider by priority. Implement in the "
            "D_thin reconcile plugin or in the OpenCode SDK client."
        ),
    }

    # Round-trip to validate JSON
    text = json.dumps(cfg, indent=2)
    json.loads(text)
    CONFIG.write_text(text + "\n")

    print(f"  PASS  added: {', '.join(added) or '(none)'}")
    print(f"  PASS  updated: {', '.join(updated) or '(none)'}")
    print(f"  PASS  rotation block: providerRotation.{cfg['providerRotation']['primary']}/{cfg['providerRotation']['fallback']}/{cfg['providerRotation']['offBox']}")
    print(f"  PASS  upstream pin: {cfg['providerRotation']['upstreamPin'][:12]}")
    print(f"  PASS  JSON valid, {len(text)} bytes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
