---
title: "AI SDK Integration"
type: concept
tags: [integration, opencode, ai-sdk]
sources: ["opencode-v1-v2-migration-analysis"]
last_updated: "2026-11-30"
---

# AI SDK Integration

OpenCode v2.0 integrates with the Vercel AI SDK using a standardized package format that requires `aisdk:` prefix for provider configuration.

## Package Format Changes

### v1 Format
```json
"package": "@opencode/ai/providers/openai-compatible"
```

### v2 Format
```json
"package": "aisdk:@ai-sdk/openai-compatible"
```

## Migration Requirements
- **5 providers** in `config/opencode.json` require normalization
- **13 emitter instances** across deployment scripts, documentation, and examples
- **Contract script** (`verify-a-contract.sh`) must normalize emitted package format
- **Existing `oc` provider** already uses correct format

## Provider Configuration
```json
{
  "id": "provider-name",
  "package": "aisdk:@ai-sdk/openai-compatible",
  "settings": {
    "baseURL": "https://gateway.example.com",
    "apiKey": "key"
  }
}
```

## Verification
- Package normalization confirmed through model listing
- No package warnings in structured logs
- Live gateway compatibility verified
- Contract tests pass with normalized format

## Key Rulings
- `aisdk:` prefix is required for all AI SDK providers
- Unknown provider packages are rejected with warnings
- Package format affects model resolution and authentication
