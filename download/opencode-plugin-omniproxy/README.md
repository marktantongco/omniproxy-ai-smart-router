# opencode-plugin-omniproxy

OpenCode v2 plugin that routes Zen traffic through the OmniProxy smart router.

## What it does

- **Auto-discovers models** from OmniProxy's `/v1/models` endpoint and registers them with opencode's provider registry
- **Intercepts Zen HTTP traffic** via `ctx.session.hook("http.request")` and routes it through OmniProxy's `/relay` handler
- **Coexists with `@nofendian17/opencode-relay-plugin`** — if relay-plugin is present, OmniProxy defers HTTP routing to it and only contributes model discovery
- **Verified against `@opencode/plugin@2.2.7`** — every API call maps to a verbatim type signature from the published `.d.ts` files

## Install

```bash
opencode plugin add opencode-plugin-omniproxy
```

Or local file (auto-discovered):

```
.opencode/plugins/omniproxy/index.ts
```

## Configure

`opencode.jsonc`:

```jsonc
{
  "$schema": "https://opencode.ai/config.json",
  "plugins": [
    {
      "package": "opencode-plugin-omniproxy",
      "options": {
        "url": "http://localhost:8080",
        "debug": false,
        "discoverModels": true
      }
    }
  ]
}
```

| Option | Env fallback | Description |
| --- | --- | --- |
| `url: string \| string[]` | `OMNIPROXY_URL` (comma-separated) | OmniProxy endpoint(s). |
| `debug: boolean` | `OMNIPROXY_DEBUG=1` | Verbose per-request logging. |
| `discoverModels: boolean` | — | Poll `/v1/models` at startup. Default: `true`. |

## Coexistence with relay-plugin

If `@nofendian17/opencode-relay-plugin` is installed and active, OmniProxy:

1. Detects it via `ctx.plugin.list()`
2. **Skips** installing its own `http.request` / `http.response` / `retry` hooks
3. **Only** contributes model discovery via `/v1/models`

This is the only sound design: the plugin domain (`ctx.plugin`) exposes only `list()` — there is no API to mutate another plugin's options at runtime. Both plugins coexist without conflict.

## Architecture

```
opencode v2
  └─ loads opencode-plugin-omniproxy
       ├─ ctx.plugin.list() → detect relay-plugin
       ├─ ctx.provider.transform → register OmniProxy models
       ├─ ctx.session.hook("http.request") → rewrite Zen → OmniProxy /relay
       ├─ ctx.session.hook("http.response") → handle non-200
       └─ ctx.session.hook("retry") → force retry on network error
```

## OmniProxy Go server requirements

This plugin expects OmniProxy to expose:

- `GET /v1/models` — OpenAI-compatible model list
- `GET /v1/model/info` — LiteLLM-compatible model info (richer metadata)
- `POST /relay` — accepts `x-relay-target` + `x-relay-path` headers (relay protocol)
- `GET /metrics` — usage counters (for the quota sidebar plugin)
- `GET /providers/health` — per-provider availability

## License

MIT
