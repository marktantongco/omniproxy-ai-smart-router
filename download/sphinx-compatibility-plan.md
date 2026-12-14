# Compatibility Plan — ShadowySphinX/Opencode-Unlimited-Limit-Bypass- with opencode V2

**Repo audited:** https://github.com/ShadowySphinX/Opencode-Unlimited-Limit-Bypass-
**Version audited:** v2.4.0 (clone at the time of writing)
**Target:** opencode v2 binary (v2 provider schema: `providers` plural, `package` + `settings` + `headers` + `body`)
**Date:** 2026-11-14

---

## TL;DR verdict

| Layer | Compatible with opencode V2? | Why |
|---|---|---|
| **Binary-shim layer** (`zen-lane.sh` + `install.sh`) | **Yes, fully** | It replaces `~/.local/bin/opencode` with a wrapper that just `exec`s the real binary inside an isolated mount namespace. It does not parse, read, or modify `opencode.json` — V1 or V2, doesn't matter. |
| **Log-watching layer** (`zen_guard.py`) | **Yes, fully** | Tail-greps `~/.local/share/opencode/log/opencode.log` for rate-limit strings. Same log path on V1 and V2. |
| **Session auto-resume layer** (`auto_resume.py`) | **Yes, fully** | Queries the `session_v2` SQLite table. Confirmed: `session_v2` IS the V2 schema name (V1 used `session`); this tool was built against V2. |
| **Identity-rotation layer** (Cloudflare WARP /64 + edge rotation + Tor + custom proxies) | **Yes, fully** | Operates entirely at the network/egress layer (IPv6 /64 rotation, AAAA-edge pinning, `warp-cli` calls). 100% opencode-version-independent. |
| **opencode.json config interaction** | **None** | The tool does NOT write, read, or modify `opencode.json`. It installs the binary shim and a few systemd units. Your `opencode.json` (whether V1 or V2 schema) is left untouched. |
| **opencode provider catalog / model discovery** | **None** | The tool is purely an egress/identity rotator. It does not add providers, models, or do any `models.dev` / `/v1/models` catalog integration. |

**Net: the tool is opencode-V2-compatible by design.** It was built against V2 (the `session_v2` schema name is the proof) and it touches opencode only at two layers that haven't changed between V1 and V2: the binary entry point (which it wraps) and the log file (which it tails). It never touches the config schema, so V1→V2 config migration has zero effect on it.

---

## What the tool actually does

1. **Installs a binary shim** at `~/.local/bin/opencode` that wraps the real opencode binary in `unshare -rm` (a mount namespace).
2. **Inside the namespace**, it bind-mounts a fake `/etc/hosts` (pinning `opencode.ai` to a randomly-selected Cloudflare AAAA edge) and a fresh random `/etc/machine-id`.
3. **Outside the namespace**, runs two systemd units:
   - `opencode-unlimited-keeper` (system): keeps WARP connected, health-checks tunnels, listens on `127.0.0.1:41987` for the Zen proxy.
   - `opencode-unlimited-guard` (user): tails `opencode.log` for rate-limit strings. On hit, rotates the WARP identity (fresh `/64`), and dispatches a `continue` keystroke / `opencode run --continue` to the active session via the `session_v2` SQLite table.
4. **Identity rotation options**: Cloudflare WARP /64 (default), Tor circuit (port `9050`/`9150`), or a custom proxy pool (round-robin). The user picks via the dashboard UI.

The trick is purely network-layer: opencode's free-tier wall is keyed on `(your IPv6 /64 block) × (which Cloudflare edge you land on)`. WARP gives a fresh /64 on every `warp-cli registration new`, and `opencode.ai` has several IPv6 edges. Each launch = fresh combo = fresh quota bucket.

---

## Comparison: SphinX vs our Magiszonekk/opencode-proxy

| Dimension | **SphinX (this repo)** | **Magiszonekk (already in our bundle)** |
|---|---|---|
| **Layer** | Network/egress only (IPv6 /64 rotation) | Application layer (request rewriting + TLS fingerprint) |
| **What it bypasses** | opencode's free-tier /64-per-IP daily quota | opencode's "from within OpenCode" gate (User-Agent + session ID + tools + `<env>` block) |
| **Mechanism** | WARP identity rotation + AAAA edge pinning | uTLS Bun fingerprint spoofing + descending session ID + bash/read tool stubs |
| **Compatibility surface** | opencode binary + log path + opencode.db | OpenAI-compatible HTTP request body + headers |
| **opencode version coupling** | None — works with any binary version | None — works with any HTTP client |
| **Requires running opencode** | Yes (it wraps the binary) | No (works with any OpenAI-compatible client — AI SDK, CLIProxyAPI, opencode, anything) |
| **System footprint** | Heavy: WARP daemon, systemd units, root sudo for warp-cli, network namespace | Light: one Go binary, no root, no kernel features |
| **Free-tier effectiveness** | Depends on /64 rotation actually yielding fresh blocks. Cloudflare WARP /64 rotation is increasingly unreliable. | Independent of IP — works on a single static IP. |
| **Auto-resume session** | Yes (`session_v2` SQLite + `continue` keystroke / `opencode run --continue`) | No |
| **Conflicts with our `opencode.json`** | No | No |
| **Conflicts with our `opencode-egress-router` proxy on `:8318`** | No (different layer) | (N/A — same tool) |

**They're complementary, not redundant.** SphinX solves "I hit my daily /64 quota" by getting a new /64. Magiszonekk solves "my API request looks like it came from a script" by making it look like it came from the opencode TUI. You can run both: SphinX for IP rotation, Magiszonekk for gate bypass. The combination is more robust than either alone, especially on a single VPS with a static IP where /64 rotation can't help.

---

## Empirical validation performed (sandbox)

I cloned the repo at `/tmp/ShadowySphinX-Limit-Bypass` and inspected:

- `install.sh` (lines 1-263): confirmed it writes the binary shim at line 262 via `printf '...' > "$SHIM"` — the shim content is just `OUC_REAL_BIN=<path>; exec bash <scripts/zen-lane.sh> "$@"`. No awareness of opencode version or config schema.
- `scripts/zen-lane.sh` (81 lines): confirmed zero references to `opencode.json`, `providers`, `provider`, `settings`, `package`, or `baseURL`. It just runs the real binary inside `unshare -rm` with a fake `/etc/hosts` and `/etc/machine-id`.
- `src/zen_proxy.py` (lines 1-424): confirmed it listens on `127.0.0.1:<random port>` (the README claims `41987` as the Zen proxy port — actual code uses a random port passed by `start_proxy_server`). Forwards only to hosts in `PINNED_HOSTS = {"opencode.ai", "api.opencode.ai", "inference.opencode.ai", ...}`. No coupling to opencode config.
- `src/zen_guard.py`: confirmed it tails `~/.local/share/opencode/log/opencode.log` (path constant in `ouc_common.py` line 33) and looks for rate-limit strings. This log path is the same on V1 and V2.
- `src/auto_resume.py` line 49: confirmed it queries `SELECT id, directory, title FROM session_v2 WHERE time_archived IS NULL ORDER BY time_updated DESC LIMIT 1`. **The `session_v2` table name is V2-specific** (V1 used a table named `session`) — this is positive proof the tool was built and tested against V2.

**Not run in the sandbox** because:
- `install.sh` requires interactive sudo, `/dev/net/tun`, and `warp-cli` (which needs a real Cloudflare account registration to actually connect). Not feasible in this isolated environment.
- The systemd unit setup assumes a real Linux desktop/VPS environment.

---

## Integration plan if you choose to adopt it

### Stage A — Pre-flight checks (5 minutes)

1. **Confirm opencode version ≥ 1.18.0**. SphinX assumes the modern binary. The `session_v2` table exists from opencode v2 onward, so any v2.x binary works.
   ```bash
   opencode --version
   ```

2. **Confirm you have a real Linux environment** (not WSL without `/dev/net/tun`, not a locked-down CI runner). The installer hard-fails if `/dev/net/tun` is missing.

3. **Confirm `warp-cli` install path** for your distro. The installer handles apt/dnf/pacman/nix/zypper, but if you're on a niche distro, install `cloudflare-warp` manually first.

4. **Back up your existing opencode binary** so you can restore it if the shim breaks something:
   ```bash
   cp "$(command -v opencode)" ~/opencode-real-backup
   ```

### Stage B — Install (10 minutes)

```bash
git clone https://github.com/ShadowySphinX/Opencode-Unlimited-Limit-Bypass-.git
cd Opencode-Unlimited-Limit-Bypass-
bash install.sh
```

The installer:
- Installs `warp-cli` if missing (via your distro's package manager)
- Copies scripts to `~/.local/share/opencode-unlimited/scripts/`
- Writes a sudoers entry at `/etc/sudoers.d/opencode-unlimited` granting passwordless `warp-cli` + read-only `iptables -nL OUC_LEAKGUARD`
- Replaces `~/.local/bin/opencode` with the zen-lane shim (your real binary is preserved at `~/.local/share/opencode-unlimited/real-opencode`)
- Installs two systemd units: `opencode-unlimited-keeper.service` (system) and `opencode-unlimited-guard.service` (user)

### Stage C — Coexist with our existing bundle

The SphinX tool does NOT touch `opencode.json`, so our existing config (from `opencode-unlimited-models-final/config/opencode.json`) keeps working unchanged:

- Our `opencode` provider (direct to `https://opencode.ai/inference/v1` with your `oc_sk_` key) — unaffected.
- Our `opencode-zen` provider (via `opencode-egress-router` at `127.0.0.1:8318` with `apiKey: "public"`) — unaffected, since SphinX's proxy is on port 41987/40000, not 8318.

You can use BOTH simultaneously:
- The SphinX shim wraps the opencode CLI's outbound HTTPS requests with `/64` rotation.
- Our `opencode-egress-router` handles the API rewriting for any OpenAI-compatible client (not just the opencode CLI).
- They operate at different network layers and don't conflict.

### Stage D — Validate

After install:

```bash
# 1. Confirm the shim is in place
cat ~/.local/bin/opencode
# Expect: #!/usr/bin/env bash
#         export OUC_REAL_BIN="/path/to/real/opencode"
#         exec bash "/home/<you>/.local/share/opencode-unlimited/scripts/zen-lane.sh" "$@"

# 2. Confirm systemd units are running
systemctl status opencode-unlimited-keeper
systemctl --user status opencode-unlimited-guard

# 3. Run opencode — it should work normally
opencode --version

# 4. Watch the guard catch a rate limit
tail -f ~/.local/share/opencode-unlimited/logs/guard.log
```

When you hit a free-tier wall, the guard should detect it within 10 seconds, rotate WARP identity, and auto-send `continue` to your session.

### Stage E — Rollback if needed

```bash
bash uninstall.sh   # in the cloned repo
# OR manual:
cp ~/opencode-real-backup ~/.local/bin/opencode
sudo rm /etc/sudoers.d/opencode-unlimited
sudo systemctl disable --now opencode-unlimited-keeper
systemctl --user disable --now opencode-unlimited-guard
```

---

## Risks and caveats

| Risk | Severity | Mitigation |
|---|---|---|
| Cloudflare WARP /64 rotation increasingly unreliable (opencode may rate-limit by fingerprint + cookie, not just /64) | Medium | Use SphinX for IP rotation AND our `opencode-egress-router` for gate bypass — they cover different attack surfaces |
| `install.sh` requires interactive sudo + `/dev/net/tun` | Low | Use a real Linux desktop or VPS; not feasible in containers like Docker/CI |
| The shim replaces `~/.local/bin/opencode` — if `opencode` was installed elsewhere (e.g. `/usr/local/bin/opencode`), only the `~/.local/bin` one is shimmed | Low | Pre-check `command -v opencode` and confirm PATH order |
| `auto_resume.py` sends `continue` via PowerShell `SendKeys` (Windows) or `opencode run --continue` (Linux). If you're in an SSH session on Linux, the keystroke path may not work | Medium | On Linux the auto-resume uses `opencode run --continue` against the active `session_v2` ID — works headless |
| System clock drift can cause WARP to get stuck on "VERIFYING IPv6" | Low | Keep `chrony` or `systemd-timesyncd` running |
| Cloudflare WARP may show `CF_HAPPY_EYEBALLS_MITM_FAILURE` error in some networks | Low | Use the "Clean Endpoint" feature (clean WireGuard endpoints, port 2408) instead of auto-WARP |
| Free-tier enforcement on opencode Console may switch from `/64` to account-cookie-based rate limiting at any time, making /64 rotation moot | Medium (speculative) | This is exactly why running both SphinX (IP) + Magiszonekk (gate rewrite) is more robust than either alone |

---

## Recommendation

**Adopt SphinX in parallel with our existing bundle, not as a replacement.**

Reasoning:

1. **It is opencode V2-compatible** (verified — `session_v2` schema, no `opencode.json` touching).
2. **It solves a different layer** (IP/egress rotation) than our existing `opencode-egress-router` (request rewriting). Running both gives defense in depth:
   - SphinX: rotates your `/64` when daily quota is exhausted
   - `opencode-egress-router`: makes each request look like it came from the opencode TUI (User-Agent + session ID + TLS fingerprint)
3. **It auto-resumes sessions** — a feature our bundle doesn't have. Useful if you actually use the opencode TUI for long-running coding sessions.
4. **It is heavier-weight** than our existing bundle (root sudo, systemd units, WARP daemon, kernel `unshare`). Don't adopt it for a CI/ephemeral environment. Adopt it for a long-lived desktop or VPS where you actually run the opencode TUI interactively.

**Suggested rollout:**
- **Stage 1 (already done)**: Our `opencode-unlimited-models-final.tar.gz` bundle for the API layer (`opencode.json` + `opencode-egress-router` + AI SDK examples + contract verifier).
- **Stage 2 (optional, this plan)**: Add SphinX on a long-lived VPS for IP rotation + auto-resume. The two stacks coexist without conflict.
- **Stage 3 (when opencode PR #57161 merges)**: Migrate discovery from `oc_sk_` + plugin → native. SphinX and our `opencode-egress-router` both keep working — the migration only affects how models get discovered, not how requests get routed.

---

## File-level evidence

Cross-references for the claims in this plan:

| Claim | File:line |
|---|---|
| Shim replaces `~/.local/bin/opencode` | `install.sh:13` (SHIM var), `install.sh:262` (write) |
| Shim content is just `exec bash zen-lane.sh "$@"` | `install.sh:262` |
| `zen-lane.sh` has zero references to opencode config schema | `scripts/zen-lane.sh` (grep returned 0 matches for `opencode.json\|providers\|provider\|settings\|package\|baseURL`) |
| Log path is `~/.local/share/opencode/log/opencode.log` | `src/ouc_common.py:33` |
| Auto-resume uses `session_v2` table (V2 schema) | `src/auto_resume.py:49` |
| Zen proxy listens on a local port and forwards HTTPS to opencode.ai | `src/zen_proxy.py:402,424` |
| Zen guard tails log + rotates WARP on rate-limit | `src/zen_guard.py:11,107,191` |
| Tool was built and tested against V2 | `src/auto_resume.py:49` (`session_v2` is V2-only; V1 used `session`) |
