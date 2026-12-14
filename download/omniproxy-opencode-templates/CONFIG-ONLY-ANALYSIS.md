# OmniProxy v2.0 — Config-Only vs. Server Mode

## Investigation result

**Can OmniProxy be expressed as opencode v2 configuration only, with no Go
server and no plugin code?**

**Partially — 6 of 12 core features are config-expressible.**

## What opencode v2 native config CAN do

| Feature | Config mechanism | Evidence |
| --- | --- | --- |
| Multi-provider registration | `providers` object with `package` + `settings.baseURL` | [Providers docs: Custom](https://opencode.ai/docs/providers#custom) |
| Model listing + aliases | `models` map with `modelID` remapping | [Providers docs: Models](https://opencode.ai/docs/providers#models) |
| Per-provider headers / body fields | `headers` and `body` fields (provider, model, or variant level) | [Providers docs: Requests](https://opencode.ai/docs/providers#requests) |
| Anthropic↔OpenAI format handling | Native packages: `anthropic-compatible` and `openai-compatible` | [Providers docs: Packages](https://opencode.ai/docs/providers#packages) |
| Per-agent provider routing | `agents.<name>.model: "provider/model#variant"` | [Agents docs](https://opencode.ai/docs/agents) |
| Timeout tuning | `settings.headerTimeout`, `settings.chunkTimeout`, `settings.timeout` | [Providers docs: Timeouts](https://opencode.ai/docs/providers#timeouts) |
| Model variants (reasoning tiers) | `variants` array with per-variant settings | [Models docs: Variants](https://opencode.ai/docs/models) |
| Default model with availability fallback | Top-level `model` field; falls back to "newest available supported model" | [Models docs](https://opencode.ai/docs/models) |

## What opencode v2 native config CANNOT do

| Feature | Why not | Workaround in config-only mode |
| --- | --- | --- |
| **429/5xx-triggered fallback chain** | No config field defines an ordered error-triggered chain. The built-in fallback goes to "newest available supported model", not a user-defined priority order. | Per-agent routing + manual switching via `/zen`, `/go`, `/free` commands |
| **Key pool rotation** | `env` field lists credential env vars but is ordered, not rotated. One credential per provider. | None — single API key per provider |
| **Per-key cooldown (60s)** | No cooldown concept in config | None |
| **Priority queue + sliding-window rate limiting** | No rate limiting in config | None — opencode retries timed-out requests up to 3 times (built-in), but no P1/P3/P5 priority or RPM cap |
| **SSE stream translation** | Handled by the runtime packages internally; not configurable | Partially covered — opencode's native `anthropic-compatible` and `openai-compatible` packages handle their respective formats, but cross-format translation (Anthropic request → OpenAI upstream) is not exposed |
| **Quota/metrics visibility sidebar** | Requires a server to poll for usage data | None — opencode shows model costs from the catalog (`cost` field), but not live usage |

## The config-only variant

File: [`opencode.v2-config-only.jsonc`](./opencode.v2-config-only.jsonc)

```
omniproxy-zen/claude-sonnet-5.5      ← default (Anthropic format)
omniproxy-go/glm-5.2                 ← bulk work (OpenAI format)
omniproxy-go/kimi-k3                 ← alternative Go model
openrouter-free/mistral-7b:free     ← free fallback (unlimited)
openrouter-free/llama-3.1-8b:free   ← free fallback
openrouter-free/gemma-2-9b:free     ← free fallback
```

Agents provide per-provider routing:

| Agent | Provider | Use case |
| --- | --- | --- |
| `build` (primary) | Zen | Default coding work |
| `review` (primary) | Zen #deep | Code review with high reasoning |
| `bulk` (primary) | Go | Refactors, migrations, doc generation |
| `free` (primary) | OpenRouter free | When Zen/Go hit daily limits |
| `explore` (subagent) | OpenRouter free | Read-only exploration (saves paid quota) |

Commands provide manual switching:

```
/zen   → Switch session to Zen
/go    → Switch session to Go
/free  → Switch session to OpenRouter free fallback
```

## When to use which

| Scenario | Use |
| --- | --- |
| You want zero infrastructure, just opencode | **Config-only** (`opencode.v2-config-only.jsonc`) |
| You want automatic 429 fallback (Zen→Go→OpenRouter on error) | **Server mode** (full installer) |
| You want key pool rotation across multiple API keys | **Server mode** |
| You want rate limiting (40 RPM, P1/P3/P5 priority queue) | **Server mode** |
| You want quota/metrics visibility in a sidebar | **Server mode** + quota plugin |
| You want provider switching but don't mind doing it manually | **Config-only** |
| You're on Omarchy and want the simplest possible setup | **Config-only** |

## Hybrid approach (recommended)

Use both:

1. Install the config-only variant for provider registration and agent
   routing (this gives you the topology)
2. Add the OmniProxy Go server later if you need runtime features
   (fallback, rotation, rate limiting)

The config-only variant and the server mode are compatible — the server
simply adds a `omniproxy` provider that routes through the Go binary,
while the config-only providers route directly to upstream APIs.

## Summary

```
Config-only:   registration + routing topology + agents + commands
Server mode:   + automatic fallback + key rotation + cooldown
               + rate limiting + SSE translation + metrics sidebar
```

The config-only variant is a legitimate, zero-infrastructure option that
covers the most common use case: registering multiple providers and
switching between them via agents and commands. The Go server exists for
users who need automatic, error-triggered behavior that opencode's
native config cannot express.
