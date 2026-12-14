# End-to-End Beginner's Guide — the oc-proxy Three-Provider Rotation Pipeline

**Audience:** first-time operator. Every step is copy-ready. Every step says
where it lands — which URL, which console screen, or which file on disk.

**What you are building, in one sentence:** an OpenAI-compatible gateway
(`oc-proxy`) running on three free providers that rotate with automatic
failover, so an LLM client like [opencode](https://opencode.ai/docs) never
loses its free-model access when one provider dies.

**Upstream pin (never changes):** `2a41370e4ee121796bdbf65a2efeae99e80b58d1`
— all three providers byte-exactly pin the same upstream commit, so answers
are identical no matter which slot serves you.

---

## 0. The pipeline at a glance

```
  opencode (your machine)
        │  reads config/opencode.json  ← Layer B provider registry
        ▼
  providerRotation: P1 ──fails──▶ P2 ──fails──▶ P3
        │            │             │
        ▼            ▼             ▼
  P1 Northflank  P2 Render    P3 Oracle VM + Coolify   ← Layer P (this guide)
  oc-proxy       oc-proxy     oc-proxy + Layer W later
        │            │             │
        └────────────┴─────────────┘
                     ▼
        upstream pinned @ 2a41370e...  (OpenCode Zen free models)
```

| Slot | Role | Public URL (gateway source) | Status |
|---|---|---|---|
| P1 | PRIMARY | `https://web--oc-proxy--kn9sfsrmdk4x.code.run` | LIVE |
| P2 | FALLBACK | `https://oc-proxy.onrender.com` | LIVE |
| P3 | OFF-BOX | `https://<VM_PUBLIC_IP>.sslip.io` — you create it in Part 2 | **this guide** |

Each gateway exposes the same three endpoints — these are your "gateway
sources" used for verification throughout:

| Endpoint | What it proves |
|---|---|
| `GET /api/health` | container alive (200 `{"status":"ok"}`) |
| `GET /v1/models` | model catalog reachable (200, ~20 ids) |
| `POST /v1/chat/completions` | auth + upstream contract (see the 401/429 rule below) |

**The 401/429 rule (memorize this):** when you POST with your gateway key and
get `429 FreeUsageLimitError`, that is a **PASS** — it means your key was
accepted and the request reached the upstream, which is currently rate-limited
for direct curl callers. `401` means key rejected; `403 FreeTierError` means
the upstream fingerprint was wrong — that one is a real failure.

**Time budget:** OCI signup 30 min · Stage A 10 min · Stage B 10 min ·
Stage C 5 min · wiring + verification 10 min. Roughly one hour end-to-end,
plus possibly retrying over 1-3 days if Oracle ARM capacity is full (Step 2.6).

---

## 1. Prerequisites — check your machine

Copy-paste this block and make sure nothing FAILs:

```bash
# tools you need — all standard, nothing exotic
command -v curl    && echo "curl OK"
command -v python3 && echo "python3 OK"
command -v ssh     && echo "ssh OK"
pip3 --version || pip --version
```

Accounts you need (only one is new):

| Account | Link | Cost |
|---|---|---|
| Oracle Cloud (free tier) — **the only new signup** | https://cloud.oracle.com | Free; a credit/debit card is required to verify identity, never charged on Always Free |
| Northflank | https://northflank.com | Already live (P1) — only needed if rebuilding from zero |
| Render | https://dashboard.render.com | Already live (P2) — only needed if rebuilding from zero |

Files you need — the deploy bundle. If you are starting fresh, download it:

```bash
# the bundle contains every script this guide runs
ls /home/z/my-project/download/opencode-unlimited-models-final/oc-proxy/
# you should see:
#   deploy-oc-proxy-oci-stage-a.sh   ← Part 2 (Oracle VM creation)
#   deploy-oc-proxy-oracle.sh        ← Parts 3-4 (Coolify + oc-proxy)
#   deploy-oc-proxy-northflank.sh    ← reference (P1, already live)
#   deploy-oc-proxy-render.sh        ← reference (P2, already live)
#   keep-warm.sh                     ← Part 7
```

---

## 2. Part 1 — Create the Oracle Cloud account

This is the step that needs a human with a browser and a card. Everything
after it is copy-paste.

### 2.1 Sign up

1. Open https://cloud.oracle.com → click **Start for free**
2. Enter country, name, email → verify email
3. Enter **credit/debit card** (identity verification only — Always Free
   services hard-cap at the free quota and do not charge unless you
   explicitly upgrade to paid)
4. Choose a **home region** for the tenancy. Your account is homed in
   `ap-singapore-1` (ruling OR11). If you are making a fresh account, any
   region works, but ARM availability varies (Step 2.6 explains the retry).
5. Wait 5-15 min for the welcome email → sign in at
   https://cloud.oracle.com (bookmark it — this is the console URL you will
   return to)

### 2.2 Land on the right console

After sign-in, your browser URL will look like
`https://cloud.oracle.com/?region=ap-singapore-1&tenant=...`. The region in
the URL is the region everything in this guide targets.

---

## 3. Part 2 — Stage A: create the Always Free ARM VM (scripted)

Everything in this part runs from your terminal, driven by the bundle's
`deploy-oc-proxy-oci-stage-a.sh`. It creates: VCN (network) + Internet
Gateway + public subnet → opens 7 ports → launches the ARM VM.

### 3.1 Generate an SSH key pair for the VM

The bundle already ships a ready pair at `keys/oracle_free_id_ed25519(.pub)`.
If you prefer your own:

```bash
ssh-keygen -t ed25519 -f ~/.ssh/oracle_free_id_ed25519 -C "oracle-free-oc-proxy"
# press Enter twice (no passphrase), then use SSH_PUBKEY_FILE=~/.ssh/oracle_free_id_ed25519.pub everywhere below
```

### 3.2 Create the OCI API key (the part everyone loses — read carefully)

This is the step that failed you before: **the private key file
(`keys/admin_key.pem`) can never be re-downloaded.** It exists only at the
moment you generate it, in your browser's download folder.

1. In the OCI Console, click the **profile icon (top-right) → My profile**
   (or navigate: **Identity → Domains → Default domain → Users → your user**)
2. Scroll to **API keys → Add API key**
3. Choose **Generate API key pair** → click **Add**
4. A dialog appears with two buttons: **Copy** (config preview) and
   **Download Private Key**. Click **Download Private Key** — the browser
   saves a `.pem` file. **If you lose this file, you cannot recover it; you
   must delete the key and generate a new one.**
5. Save/rename it into the bundle as `keys/admin_key.pem`:

```bash
# example: move the browser download into the bundle (adjust the source name)
mv ~/Downloads/<your-browser-download>.pem \
   /home/z/my-project/download/opencode-unlimited-models-final/keys/admin_key.pem
chmod 600 /home/z/my-project/download/opencode-unlimited-models-final/keys/admin_key.pem
```

6. From the **same dialog**, copy three values (you will paste them into the
   env block in 3.3):
   - `fingerprint=` — a colon-separated hex string (new key ⇒ new fingerprint;
     your old `b1:44:df:...` belongs to the deleted/lost key only)
   - `user=ocid1.user.oc1..…` — your user OCID
   - `tenancy=ocid1.tenancy.oc1..…` — your tenancy OCID

Official reference for this screen:
https://docs.oracle.com/en-us/iaas/Content/API/Concepts/sdkconfig.htm

### 3.3 Set the OCI credentials as environment variables

The script never writes credentials to disk — they live in your shell only:

```bash
export OCI_CLI_TENANCY="ocid1.tenancy.oc1..aaaa…PASTE_YOURS"
export OCI_CLI_USER="ocid1.user.oc1..aaaa…PASTE_YOURS"
export OCI_CLI_FINGERPRINT="xx:xx:…:xx:PASTE_NEW_ONE"
export OCI_CLI_REGION="ap-singapore-1"
export OCI_CLI_KEY_FILE="/home/z/my-project/download/opencode-unlimited-models-final/keys/admin_key.pem"
export OCI_CLI_PASSPHRASE="PASTE_the_pass_phrase_if_you_set_one"
```

### 3.4 Install the OCI CLI

```bash
pip3 install oci-cli      # inside a venv if your system demands it
oci --version             # expect: 3.97.1 or newer
```

### 3.5 Run the Stage A check (must be 8/8)

```bash
cd /home/z/my-project/download/opencode-unlimited-models-final
bash oc-proxy/deploy-oc-proxy-oci-stage-a.sh --check
```

Expected output: `[stage-a] --check: 8 pass, 0 fail`. Each FAIL names its own
fix (missing env var, missing PEM, missing pubkey).

### 3.6 Run Stage A for real

```bash
cd /home/z/my-project/download/opencode-unlimited-models-final
SSH_PUBKEY_FILE=keys/oracle_free_id_ed25519.pub \
  bash oc-proxy/deploy-oc-proxy-oci-stage-a.sh
```

What it does, in order: auth smoke test → resolves availability domains →
finds an Ubuntu 22.04 (aarch64) image → creates VCN + IGW + subnet → opens
ports `22 80 443 8000 7860 8080 9377` → launches `VM.Standard.A1.Flex`
(2 OCPU / 12 GB) → waits for RUNNING.

**Where this lands:** the script prints a `Stage A COMPLETE` block with the
**public IP**. Write it down — that IP is `ORACLE_SSH_HOST` for Part 3 and it
becomes your P3 gateway URL: `https://<VM_PUBLIC_IP>.sslip.io`.

**"Out of host capacity" errors are normal** (ruling OR2): the script retries
up to 6 times per availability domain (5-min sleeps) and then hops to the
next AD. If all ADs fail, re-run the same command tomorrow — ARM capacity
frees up unpredictably. Nothing else is wrong.

### 3.7 Verify the VM before moving on

```bash
ssh -i keys/oracle_free_id_ed25519 ubuntu@<VM_PUBLIC_IP> 'echo SSH_OK'
# expect: SSH_OK
```

---

## 4. Part 3 — Stage B: install Coolify on the VM

```bash
cd /home/z/my-project/download/opencode-unlimited-models-final
ORACLE_SSH_HOST=<VM_PUBLIC_IP> \
ORACLE_SSH_USER=ubuntu \
ORACLE_SSH_KEY=keys/oracle_free_id_ed25519 \
bash oc-proxy/deploy-oc-proxy-oracle.sh --install-coolify
```

The script installs Docker, installs Coolify
(`https://cdn.coollabs.io/coolify/install.sh`, project docs:
https://coolify.io/docs), and polls `http://<VM_PUBLIC_IP>:8000` until the
dashboard answers (200/302/401 — any of the three means it is up).

### 4.1 First-time Coolify setup (browser, one time)

1. Open `http://<VM_PUBLIC_IP>:8000`
2. Create the admin account (email + password — local to your Coolify, not Oracle)
3. Go to **Profile → API Tokens → Create new token**
4. Copy the token (format `1|<hex>`) — this is `COOLIFY_API_TOKEN`
   (ruling OR5: the token is full-access; treat it like a cloud credential)

Then `export COOLIFY_API_TOKEN="1|abc123…"` in the same terminal.

---

## 5. Part 4 — Stage C: deploy oc-proxy onto the VM

```bash
cd /home/z/my-project/download/opencode-unlimited-models-final
ORACLE_SSH_HOST=<VM_PUBLIC_IP> \
ORACLE_SSH_USER=ubuntu \
ORACLE_SSH_KEY=keys/oracle_free_id_ed25519 \
COOLIFY_API_TOKEN="$COOLIFY_API_TOKEN" \
bash oc-proxy/deploy-oc-proxy-oracle.sh
```

The script: re-verifies SSH/Docker/Coolify → authenticates to the Coolify API
(`GET /api/v1/servers`) → resolves server + project UUIDs → packages the
pinned `dist/` (SHA `2a41370e4ee121796bdbf65a2efeae99e80b58d1`) → uploads it →
creates the application via `docker_compose_raw` → deploys → polls → runs the
live gate → prints the rotation summary.

**WATCH FOR THIS LINE (shown once, never again):**

```
GATEWAY_API_KEY (store it now — shown only once): oc_sk_<40 hex chars>
```

That is your **P3 gateway key**. Store it in your password manager. Set it in
your shell (it also becomes the value behind `{env:OC_PROXY_OC_KEY}` in
Part 5 — one key per deployment is normal; P1 and P2 each have their own):

```bash
export OC_PROXY_OC_KEY_P3="oc_sk_…PASTE_YOURS"
```

### 5.1 The live gate (what PASS looks like)

The script automatically runs and prints these — compare against:

| Check | Command (manual re-run any time) | Expected |
|---|---|---|
| health | `curl https://<VM_PUBLIC_IP>.sslip.io/api/health` | `200` + `"status":"ok"` |
| models | `curl -H "Authorization: Bearer $OC_PROXY_OC_KEY_P3" https://<VM_PUBLIC_IP>.sslip.io/v1/models` | `200` + model id list |
| auth gate | `curl -o /dev/null -w '%{http_code}' -X POST https://<VM_PUBLIC_IP>.sslip.io/v1/chat/completions` (no key) | `401` |
| contract | same POST **with** the key | `200` or `429` = PASS · `403` = FAIL (re-pin) |

First-time HTTPS can fail for ~60 s while Traefik/Let's Encrypt issues the
certificate (ruling OR7 + T6) — wait a minute and re-curl.

---

## 6. Part 5 — wire the third provider into Layer B

**Where this lands:** `config/opencode.json` in the bundle — the file
opencode reads its provider registry from (format docs:
https://opencode.ai/docs/providers).

1. Open `config/opencode.json`, find the provider named `oc-proxy-oracle`
2. Set `"baseURL": "https://<VM_PUBLIC_IP>.sslip.io/v1"` (replace the
   placeholder `.invalid` URL)
3. Confirm `"apiKey": "{env:OC_PROXY_OC_KEY_P3}"` — the key itself never
   lives in the file, only the env var name
4. If a dead model is listed, remove it — as of this guide
   `longcat-2.5-free` upstream returns `410 ModelDeprecated`
5. In `providerRotation`, the off-box slot already points to
   `oc-proxy-oracle`; no change needed
6. Export the key for your client runtime:

```bash
echo 'export OC_PROXY_OC_KEY_P3="oc_sk_…"' >> ~/.bashrc   # or your shell profile
```

Backup rule: copy the file aside before editing —
`cp config/opencode.json config/opencode.json.bak-oracle-live`.

---

## 7. Part 6 — verify the full three-provider rotation

Run the same four curls against all three URLs — this is the whole point:

```bash
for URL in \
  https://web--oc-proxy--kn9sfsrmdk4x.code.run \
  https://oc-proxy.onrender.com \
  https://<VM_PUBLIC_IP>.sslip.io ; do
  echo "== $URL"
  curl -s --max-time 30 -o /dev/null -w 'health: %{http_code}\n' "$URL/api/health"
  curl -s --max-time 30 -o /dev/null -w 'models: %{http_code}\n' \
    -H "Authorization: Bearer $OC_PROXY_OC_KEY_P3" "$URL/v1/models"
done
```

Expected: three `health: 200`, three `models: 200` (with each slot's own
key — P1/P2 keys come from their deployments). When all three pass, the
rotation is complete: Northflank dies → Render serves; Render dies → Oracle
serves; the pin guarantees identical behavior everywhere.

**Where to watch it fail over:** opencode logs + the stack's rotation block
(`providerRotation` in `config/opencode.json`). Health probes for the wiki's
records: `bash verify-oc-proxy.sh` in the bundle root.

---

## 8. Part 7 — keep Render awake (P2 never sleeps through)

Render's free tier sleeps after 15 min idle and then takes ~50 s to wake
(cold start). Fix: a free uptime pinger hitting the health endpoint every
5 minutes.

1. Sign up at https://uptimerobot.com (free 50-monitor tier)
2. **Add New Monitor** → HTTP(s)
3. URL: `https://oc-proxy.onrender.com/api/health` ← the P2 gateway source
4. Interval: 5 minutes (minimum the free tier allows)
5. Done — Render never idles out again

(Oracle P3 has no sleep rule — it is a real 24/7 VM. Northflank P1 sandbox
is always-on too; only Render needs the pinger.)

---

## 9. Part 8 — optional: the knowledge wiki (llm-wiki-agent)

The bundle carries an installed knowledge wiki that ingests your stack docs
and answers questions about them. Where things land:

- Skill: `llm-wiki-agent/` (source: https://github.com/SamurAIGPT/llm-wiki-agent)
- Agent instructions: `AGENTS.md` in the repo root (opencode reads it)
- Local LLM fallback bridge: `mini-services/oc-llm-bridge/oc-llm-bridge.js`
  (port 8756 — used when upstream free quota is exhausted)

```bash
cd /home/z/my-project/llm-wiki-agent
node ../mini-services/oc-llm-bridge/oc-llm-bridge.js &   # if not already running
bash run-wiki.sh ingest <new-doc.md>                      # file lands in wiki/sources/
bash run-wiki.sh query "How do I redeploy the Oracle VM?" # sourced answer
bash run-wiki.sh build-graph                              # rebuilds graph/graph.html
```

The graph (`graph/graph.html`) opens in any browser — every doc, entity and
concept as nodes with wikilink edges.

---

## 10. Troubleshooting quick map

| Symptom | Likely cause | Fix (ruling) |
|---|---|---|
| `--check` says `OCI_CLI_KEY_FILE` FAIL | PEM not saved into `keys/admin_key.pem` | redo 3.2 — the file cannot be re-downloaded, generate a fresh key pair and update the fingerprint (OR12) |
| `401` from `oci iam user get` | wrong fingerprint, or PEM/pass-phrase mismatch | the fingerprint must be the one paired with the exact PEM you saved (OR13) |
| `Out of host capacity` | ARM oversubscribed in your AD | wait for the script's retry loop; re-run next day (OR2) |
| `:8000` unreachable | VCN ingress missing | Stage A opens it automatically; check step 5 output (OR9) |
| Coolify UI never initialized | skipped first-run wizard | redo 4.1 (OR4) |
| `COOLIFY_API_TOKEN` 401 | token deleted/regenerated | create a new token, re-export (OR5) |
| deploy stuck `in_progress` >10 min | Docker Hub pull rate-limit | Coolify → Logs; pre-pull the image on the VM (T5) |
| `sslip.io` 5xx first minute | Let's Encrypt still issuing | wait ~60 s (T6) |
| POST with key → `403 FreeTierError` | upstream fingerprint wrong | re-pin `OC_PROXY_REF=2a41370e4ee121796bdbf65a2efeae99e80b58d1`, redeploy (T7) |
| POST with key → `401 invalid api key` | wrong slot's key — each deployment mints its own GK | use the key printed by that slot's deploy (e.g. P1 vs P2/P3) |
| POST with key → `429 FreeUsageLimitError` | upstream quota exhausted | **not a failure** — fingerprint accepted; retry later |
| `longcat-2.5-free` → `410` | model deprecated upstream | remove it from `config/opencode.json` models |

Full runbooks with complete ruling ledgers: Oracle
(`docs/layer-p-oracle-coolify-runbook.md`, OR1-OR14), Render
(`docs/layer-p-render-runbook.md`, RR1-RR18), Northflank
(`docs/layer-p-northflank-runbook.md`, R1-R10).

---

## 11. Security checklist (do this right after the pipeline is green)

- [ ] Rotate OCI **auth token** and **customer secret key** if they were ever
      pasted into chat: Console → profile → My profile → Auth Tokens /
      Customer Secret Keys (OR14)
- [ ] Rotate the OCI **console password** if pasted (OR14)
- [ ] Store every `GATEWAY_API_KEY` / `COOLIFY_API_TOKEN` in a password
      manager — never in chat, never in git
- [ ] Restrict Coolify dashboard (port 8000) source IP in the VCN security
      list to your IP (check it at https://whatismyip.com); SSH-tunnel for
      occasional access from elsewhere
- [ ] Keep `keys/admin_key.pem` at `chmod 600` and out of any git commit
- [ ] Rotate P1/P2/P3 gateway keys periodically: redeploy that slot with
      `GATEWAY_API_KEY=oc_sk_$(openssl rand -hex 20)` and update the matching
      `OC_PROXY_OC_KEY*` env var

---

## 12. Glossary (beginner terms used above)

| Term | Meaning |
|---|---|
| OCID | Oracle Cloud IDentifier — the `ocid1.…` strings that name your user/tenancy/compartment |
| API fingerprint | MD5 of the public API key — OCI pairs it with your PEM to sign every request |
| VCN / subnet / IGW | Oracle's virtual network, its address block, and the internet gateway that gives it egress |
| sslip.io | free wildcard DNS — `https://<ip>.sslip.io` resolves back to `<ip>`, giving HTTPS-able names with zero DNS setup (https://sslip.io) |
| Coolify | self-hosted PaaS (Apache-2.0) that turns `docker compose` into a git-push-style deploy UI (https://coolify.io) |
| Gateway key (`GATEWAY_API_KEY`) | the per-deployment bearer key oc-proxy checks before proxying (`{env:…}` indirection in the config) |
| Upstream pin | the exact upstream commit SHA baked into every deployment so all slots behave identically |
| Layer B | the provider registry block in `config/opencode.json` that the client reads |
| 401/429 rule | `401` = key rejected · `429 FreeUsageLimitError` = key OK, upstream busy (PASS) · `403 FreeTierError` = fingerprint wrong (FAIL) |
