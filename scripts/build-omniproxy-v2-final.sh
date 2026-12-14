#!/usr/bin/env bash
# build-omniproxy-v2-final.sh — Assembles the final OmniProxy v2.0 installer
# with Go server, opencode plugins, opencode.json templates, and companion
# skills documentation.
#
# Output: omniproxy-v2-final-installer.tar.gz
set -euo pipefail

WORKTREE="/tmp/omniproxy-final"
OUTPUT="/home/z/my-project/download/omniproxy-v2-final-installer.tar.gz"

rm -rf "$WORKTREE"
mkdir -p "$WORKTREE/omniproxy-v2"
cd "$WORKTREE/omniproxy-v2"

# ============================================================
# 1. install.sh — updated for Omarchy (pacman) + Go server + plugins
# ============================================================
cat > install.sh << 'INSTALLER_EOF'
#!/usr/bin/env bash
# ============================================================================
#  OmniProxy v2.0 — Final Installer (Omarchy + opencode v1/v2 compatible)
# ============================================================================
set -euo pipefail

C="\033[0;36m"; G="\033[0;32m"; Y="\033[1;33m"; R="\033[0;31m"; N="\033[0m"
info()  { printf "${C}[INFO]${N} %s\n" "$*"; }
ok()    { printf "${G}[ OK ]${N} %s\n" "$*"; }
warn()  { printf "${Y}[WARN]${N} %s\n" "$*"; }
die()   { printf "${R}[FAIL]${N} %s\n" "$*" >&2; exit 1; }

INSTALL_DIR="${OMNIPROXY_INSTALL_DIR:-$HOME/.local/share/omniproxy-v2}"
PORT="${OMNIPROXY_PORT:-8080}"

echo ""
printf "${C}================================================================${N}\n"
printf "${C}  OmniProxy v2.0 — Final Installer${N}\n"
printf "${C}  Target: Omarchy 4.x / Arch Linux (pacman)${N}\n"
printf "${C}  Install dir: ${INSTALL_DIR}${N}\n"
printf "${C}  Port: ${PORT}${N}\n"
printf "${C}================================================================${N}\n\n"

# Pre-flight
[[ "$(id -u)" -eq 0 ]] && die "Run as your USER, not root (Omarchy convention)."
command -v pacman >/dev/null 2>&1 || die "pacman not found. Use the Ubuntu installer for Debian-based systems."

# 1. System deps
info "Installing system dependencies..."
sudo pacman -Sy --needed --noconfirm nodejs npm go ripgrep > /dev/null 2>&1 || \
  sudo pacman -Sy --needed --noconfirm nodejs npm ripgrep > /dev/null 2>&1
ok "System packages installed."

# 2. Deploy files
info "Deploying OmniProxy v2.0 to ${INSTALL_DIR}..."
mkdir -p "$INSTALL_DIR"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Go server
cp -r "$SCRIPT_DIR"/go-server/* "$INSTALL_DIR"/

# opencode plugins
mkdir -p "$INSTALL_DIR"/plugins
cp -r "$SCRIPT_DIR"/plugins/omniproxy "$INSTALL_DIR"/plugins/
cp -r "$SCRIPT_DIR"/plugins/omniproxy-quota "$INSTALL_DIR"/plugins/

# opencode.json templates (with OpenRouter free fallback auto-configured)
cp "$SCRIPT_DIR"/opencode.v1.json "$INSTALL_DIR"/
cp "$SCRIPT_DIR"/opencode.v2.jsonc "$INSTALL_DIR"/

# Companion skills doc
cp "$SCRIPT_DIR"/COMPANION-SKILLS.md "$INSTALL_DIR"/

# .env.local
cat > "$INSTALL_DIR"/.env.local << ENV_EOF
# OmniProxy v2.0 — Environment
OMNIPROXY_PORT=${PORT}
OMNIPROXY_URL=http://localhost:${PORT}
# Set these to enable live metrics + paid fallback
# OMNIPROXY_API_KEY=your-key
# OPENROUTER_API_KEY=your-openrouter-key
ENV_EOF

ok "Files deployed."

# 3. Build Go server
info "Building Go server..."
cd "$INSTALL_DIR"
if command -v go >/dev/null 2>&1; then
  go build -o omniproxy-server ./cmd/server
  ok "Go server built: omniproxy-server"
else
  warn "Go not installed — skipping server build. Install with: sudo pacman -S go"
fi

# 4. systemd user unit
info "Setting up systemd user service..."
UDIR="$HOME/.config/systemd/user"
mkdir -p "$UDIR"
cat > "$UDIR/omniproxy-v2.service" << UNIT_EOF
[Unit]
Description=OmniProxy v2.0 Smart Router
After=network.target

[Service]
Type=simple
WorkingDirectory=$INSTALL_DIR
ExecStart=$INSTALL_DIR/omniproxy-server
Environment=OMNIPROXY_PORT=$PORT
Restart=on-failure
RestartSec=3
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=default.target
UNIT_EOF

# Enable lingering so service survives logout
loginctl enable-linger "$USER" 2>/dev/null || true

systemctl --user daemon-reload
systemctl --user enable omniproxy-v2
systemctl --user restart omniproxy-v2
ok "Service installed and started."

sleep 2
if systemctl --user is-active --quiet omniproxy-v2; then
  ok "Service is running on port ${PORT}"
else
  warn "Service not active. Check: journalctl --user -u omniproxy-v2 -n 50"
fi

# 5. Print next steps
IP=$(hostname -I 2>/dev/null | awk '{print $1}')
[[ -z "$IP" ]] && IP="localhost"

echo ""
printf "${G}================================================================${N}\n"
printf "${G}  Installation complete!${N}\n"
printf "${G}================================================================${N}\n\n"
printf "  ${C}Go server:${N}    http://${IP}:${PORT}\n"
printf "  ${C}Endpoints:${N}\n"
printf "    /v1/models        — model list (LiteLLM auto-discovery)\n"
printf "    /v1/model/info    — model info (richer metadata)\n"
printf "    /relay             — relay protocol (x-relay-target/x-relay-path)\n"
printf "    /metrics          — enriched usage + quota breakdown\n"
printf "    /providers/health — per-provider green/yellow/red\n\n"
printf "  ${C}Install dir:${N} ${INSTALL_DIR}\n"
printf "  ${C}Service:${N}     systemctl --user {start|stop|status|restart} omniproxy-v2\n"
printf "  ${C}Logs:${N}        journalctl --user -u omniproxy-v2 -f\n\n"
printf "  ${Y}Next steps:${N}\n"
printf "  1. Copy opencode config: cp ${INSTALL_DIR}/opencode.v2.jsonc ~/.config/opencode/opencode.jsonc\n"
printf "  2. (Optional) Install opencode plugins:\n"
printf "     opencode plugin add ${INSTALL_DIR}/plugins/omniproxy\n"
printf "     opencode plugin add ${INSTALL_DIR}/plugins/omniproxy-quota\n"
printf "  3. (Optional) Install browser-search skill:\n"
printf "     npx skills add Johell1NS/browser-search\n"
printf "  4. (Optional) Set OPENROUTER_API_KEY in .env.local for paid fallback\n\n"
printf "  ${C}Unlimited by default:${N} OpenRouter free models are auto-configured\n"
printf "  as the last-resort fallback. No IP rotation, no circumvention.\n\n"
INSTALLER_EOF

chmod +x install.sh
echo "  [build] install.sh written"

# ============================================================
# 2. Copy all artifacts from download/
# ============================================================
SRC="/home/z/my-project/download"

# Go server
cp -r "$SRC/omniproxy-go-server" go-server
echo "  [build] go-server copied"

# Plugins
mkdir -p plugins
cp -r "$SRC/opencode-plugin-omniproxy" plugins/omniproxy
cp -r "$SRC/opencode-plugin-omniproxy-quota" plugins/omniproxy-quota
echo "  [build] plugins copied"

# opencode.json templates
cp "$SRC/omniproxy-opencode-templates/opencode.v1.json" .
cp "$SRC/omniproxy-opencode-templates/opencode.v2.jsonc" .
cp "$SRC/omniproxy-opencode-templates/COMPANION-SKILLS.md" .
echo "  [build] templates + skills doc copied"

# ============================================================
# 3. README
# ============================================================
cat > README.md << 'README_EOF'
# OmniProxy v2.0 — Smart Router for opencode

OmniProxy is a pure LLM router. It routes requests across multiple providers
with round-robin key pools, per-key cooldown, 429/5xx-triggered fallback,
Anthropic↔OpenAI translation, SSE streaming, and a priority-queue rate
limiter. Compatible with opencode v1 and v2.

## Architecture

```
opencode v2
  ├─ opencode-plugin-omniproxy       → HTTP interception + model discovery
  └─ opencode-plugin-omniproxy-quota → TUI sidebar (token/cost/quota)

OmniProxy Go server (:8080)
  ├─ /v1/messages        → Anthropic-format chat (Zen direct)
  ├─ /v1/models          → LiteLLM auto-discovery
  ├─ /v1/model/info      → richer model metadata
  ├─ /relay              → x-relay-target/x-relay-path protocol
  ├─ /metrics            → enriched usage + quota breakdown
  ├─ /providers/health   → per-provider green/yellow/red
  └─ /health             → liveness probe

Provider chain (priority order):
  1. opencode_zen    (Anthropic format, direct passthrough)
  2. opencode_go     (OpenAI format, translated)
  3. openrouter      (free models: mistral-7b, llama-3.1-8b, gemma-2-9b)
```

## "Unlimited" without circumvention

OmniProxy's default config includes OpenRouter's free models as the
last-resort fallback. When Zen hits its daily per-IP limit, OmniProxy
routes to OpenRouter — a completely separate service not subject to
Zen's limit.

**If you hit provider limits, add more providers or API keys. OmniProxy
routes around limits; it doesn't reset them.**

## Install (Omarchy / Arch Linux)

```bash
tar xzf omniproxy-v2-final-installer.tar.gz
cd omniproxy-v2
bash install.sh
```

The installer:
1. Installs Node.js, npm, Go, ripgrep via `pacman`
2. Deploys to `~/.local/share/omniproxy-v2/`
3. Builds the Go server
4. Installs a systemd user service (`omniproxy-v2.service`)
5. Enables lingering so the service survives logout

## Configure opencode

Copy the template that matches your opencode version:

```bash
# opencode v2
cp ~/.local/share/omniproxy-v2/opencode.v2.jsonc ~/.config/opencode/opencode.jsonc

# opencode v1
cp ~/.local/share/omniproxy-v2/opencode.v1.json ~/.config/opencode/opencode.json
```

Both templates auto-configure OpenRouter free models as the default
fallback. Set `OPENROUTER_API_KEY` in `~/.local/share/omniproxy-v2/.env.local`
to enable paid OpenRouter models as an additional fallback layer.

## Install the opencode plugins (optional)

```bash
opencode plugin add ~/.local/share/omniproxy-v2/plugins/omniproxy
opencode plugin add ~/.local/share/omniproxy-v2/plugins/omniproxy-quota
```

The OmniProxy plugin:
- Auto-discovers models from `/v1/models`
- Intercepts Zen HTTP traffic via `ctx.session.hook("http.request")`
- Coexists with `@nofendian17/opencode-relay-plugin` (defers HTTP routing
  if relay-plugin is detected, contributes only model discovery)

The quota sidebar plugin:
- Polls `/metrics` every 5 minutes
- Refreshes ~1.5s after each assistant turn
- Shows token usage, cost, quota breakdown, per-provider health

## Companion skills

See [COMPANION-SKILLS.md](./COMPANION-SKILLS.md) for recommended skills
including `Johell1NS/browser-search` for web research.

```bash
# Discover OmniProxy-related skills
npx skills find omniproxy

# Install browser-search
npx skills add Johell1NS/browser-search
```

## Endpoints

| Endpoint | Method | Description |
| --- | --- | --- |
| `/v1/messages` | POST | Anthropic-format chat (existing) |
| `/v1/models` | GET | OpenAI-compatible model list |
| `/v1/model/info` | GET | LiteLLM-compatible model info |
| `/relay` | POST | Relay protocol (x-relay-target/x-relay-path) |
| `/metrics` | GET | Enriched usage + quota breakdown |
| `/providers/health` | GET | Per-provider green/yellow/red |
| `/health` | GET | Liveness probe |

## Coexistence

OmniProxy composes cleanly with:

- **`@nofendian17/opencode-relay-plugin`** — if present, OmniProxy defers
  HTTP routing to relay-plugin and only contributes model discovery
- **`yuseferi/opencode-litellm`** — LiteLLM proxy users can point LiteLLM
  at OmniProxy's `/v1/models` for auto-discovery
- **OpenRouter free models** — auto-configured as default fallback

## License

MIT
README_EOF
echo "  [build] README.md written"

# ============================================================
# 4. Create tarball
# ============================================================
echo ""
echo "  [build] creating tarball..."
cd "$WORKTREE"
tar czf "$OUTPUT" "omniproxy-v2"

SIZE=$(du -sh "$OUTPUT" | cut -f1)
echo ""
echo "  ===================================================================="
echo "  Final installer tarball created"
echo "  ===================================================================="
echo "  File:     $OUTPUT"
echo "  Size:     $SIZE"
echo ""
echo "  Usage on Omarchy:"
echo "    tar xzf omniproxy-v2-final-installer.tar.gz"
echo "    cd omniproxy-v2"
echo "    bash install.sh"
echo ""

# Cleanup
rm -rf "$WORKTREE"
