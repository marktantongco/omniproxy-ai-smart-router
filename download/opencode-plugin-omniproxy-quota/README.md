# opencode-plugin-omniproxy-quota

OpenCode v2 TUI sidebar showing OmniProxy token/cost usage, quota breakdown, and per-provider health.

## What it shows

```
USAGE · Nov 2026
in         2.4M
out      415.3K
cache    232.1M
cost      $1.74

QUOTA SPEND
5h      3% ▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄ 2h17m
week    2% ▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄ 1d5h
month   1% ▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄ 23d23h
credit    $8.29

PROVIDERS
● opencode_zen     2/2 keys  healthy
● opencode_go      2/2 keys  healthy
● openrouter       1/1 keys  healthy

uptime 4h32m · req 1247 · fb 23
```

## Refresh pattern

Modeled on `gpokat/opencode-quota-sidebar`:
- Every 5 minutes (`QUOTA_POLL_MS` default)
- ~1.5 seconds after each assistant turn (via `ctx.session.hook("experimental.idle")`)

## Install

```bash
opencode plugin add opencode-plugin-omniproxy-quota
```

## Configure

`~/.config/opencode/cli.json`:

```json
{
  "plugins": ["opencode-plugin-omniproxy-quota"]
}
```

`opencode.jsonc`:

```jsonc
{
  "plugins": [
    {
      "package": "opencode-plugin-omniproxy-quota",
      "options": {
        "url": "http://localhost:8080",
        "pollMs": 300000,
        "debug": false
      }
    }
  ]
}
```

| Option | Env fallback | Default | Description |
| --- | --- | --- | --- |
| `url` | `OMNIPROXY_URL` | `http://localhost:8080` | OmniProxy base URL |
| `pollMs` | `QUOTA_POLL_MS` | `300000` (5 min) | Refresh interval |
| `debug` | `QUOTA_DEBUG=1` | `false` | Verbose logging |

## Pair with

- [`opencode-plugin-omniproxy`](../opencode-plugin-omniproxy/) — handles HTTP routing + model discovery
- This plugin — handles visibility (reads `/metrics` + `/providers/health`)

## License

MIT
