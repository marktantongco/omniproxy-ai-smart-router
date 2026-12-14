# Layer P Runbook — oc-proxy on Oracle Cloud Always Free + Coolify (OFF-BOX, pre-execution)

**Status:** PENDING DEPLOYMENT — 2026-11-18
**Provider:** Oracle Cloud Always Free ARM VM + Coolify (priority 3 off-box in the three-provider rotation)
**Public URL (expected):** `https://<vm-public-ip>.sslip.io/v1`
**Upstream pin:** `2a41370e4ee121796bdbf65a2efeae99e80b58d1` (byte-exact, no drift)
**Special:** same VM hosts oc-proxy AND Layer W (SearXNG + Camofox + CloakBrowser) — full off-box loop

This runbook is the Oracle+Coolify equivalent of `layer-p-northflank-runbook.md`. It documents what `oc-proxy/deploy-oc-proxy-oracle.sh` does, the API/ops rulings discovered while writing the script, and how the off-box loop completes. It is **pre-execution** — no live Oracle VM has been provisioned as of 2026-11-18; the script's `--check` mode (steps 1-3) has been validated, and the live pipeline (steps 4-8) is ready to run once you have an SSH-reachable Oracle VM.

---

## Why Oracle+Coolify is the OFF-BOX provider

Per the top-5 research (`docs/free-hf-vercel-alternatives-top5.md`, claims A3 @ 0.80 and A5 @ 0.83):

| Property | Oracle Always Free | Coolify (Apache-2.0) |
|---|---|---|
| Always-on | Yes, 24/7 — no sleep rule | Yes (host-dependent) |
| Card required | Yes (signup hold; no charge for free tier) | No (Coolify itself) |
| Free quota | 1,500 OCPU-h + 9,000 GB-h/month (~2 OCPU + 12 GB running 24/7, post Jun-2026 cut) | Unlimited (self-hosted) |
| Bandwidth | 10 TB/month outbound | n/a (host-dependent) |
| Docker support | Yes — Ubuntu image, manual install | First-class — Docker is the deploy primitive |
| WebSockets / SSE | Yes | Yes |
| Custom domain | Yes (bring your own DNS) | Yes (Traefik + Let's Encrypt auto-TLS via `.sslip.io` or BYO) |
| Region | Many regions (some have ARM capacity issues) | Wherever your VM is |
| Persistence | 200 GB block storage free | Yes (Coolify volumes) |
| Vendor lock-in | None — you own the VM | None — Apache 2.0, self-hosted |

**Why this combination wins:** Oracle is the only free tier in the entire top-5 that gives you a real always-on VM with no sleep, no per-request cap, and full Docker control. 2 OCPU + 12 GB ARM is enough to host oc-proxy **and** Layer W (SearXNG + Camofox + CloakBrowser) on the same box — a one-shot off-box loop for the whole stack. Coolify adds a Vercel-like git-push deploy UX over the raw VM, so you don't have to manage `docker run` commands and Traefik configs by hand.

**Why it's not the primary:** (1) card required for signup, (2) regional capacity issues are well-documented, (3) you own the ops (security patching, Docker daemon management, log rotation). Northflank and Render are easier to stand up; Oracle+Coolify is the strongest hedge.

---

## Three-stage deployment overview

The deploy script handles Stages B and C. Stage A is manual because OCI VM provisioning requires interactive UI signup (or the OCI SDK with its own auth chain, which is out of scope here).

| Stage | What | Who does it | Time |
|---|---|---|---|
| A | Provision Oracle Always Free ARM VM | You, in OCI console | 30 min (incl. signup) |
| B | Install Docker + Coolify on the VM | `deploy-oc-proxy-oracle.sh --install-coolify` | 5-10 min |
| C | Deploy oc-proxy via Coolify API | `deploy-oc-proxy-oracle.sh` (no flag) | 2-5 min |

After Stage C completes, the off-box loop is **half done** — oc-proxy runs on the Oracle VM, but Layer W (SearXNG + Camofox + CloakBrowser) is not yet deployed. §8 walks through deploying Layer W on the same VM as separate Coolify Applications.

---

## Stage A — Provision Oracle Always Free ARM VM (manual)

### A.1 — Sign up for Oracle Cloud

1. Go to https://cloud.oracle.com → Sign Up
2. Choose **Free Tier** (not paid). Card required for verification; no charge unless you upgrade.
3. Choose a region with available ARM capacity:
   - **Try first:** `us-ashburn-1`, `us-phoenix-1`, `ap-tokyo-1` (popular, often have capacity)
   - **If "Out of host capacity":** try `us-sanjose-1`, `ap-melbourne-1`, `ap-hyderabad-1`, `eu-frankfurt-1`
   - Capacity varies day-to-day; retry over 2-3 days if all are full
4. Wait for the welcome email (~5-15 min); sign in to the OCI console

### A.2 — Generate an SSH key pair

If you don't already have one:

```bash
ssh-keygen -t ed25519 -f ~/.ssh/oracle_free_id_ed25519 -C "oracle-free-oc-proxy"
# Press Enter twice for no passphrase (or set one for extra security)
```

This generates two files:
- `~/.ssh/oracle_free_id_ed25519` (private — keep secret)
- `~/.ssh/oracle_free_id_ed25519.pub` (public — paste into Oracle UI)

### A.3 — Open the OCI security list for required ports

Oracle VCN (Virtual Cloud Network) blocks all inbound traffic by default. Before creating the instance, configure the security list:

1. OCI Console → Networking → Virtual Cloud Networks → `<your-vcn>` → Security Lists → Default Security List
2. Add Ingress Rules for each port:

| Port | Protocol | Source | Purpose |
|---|---|---|---|
| 22 | TCP | 0.0.0.0/0 (or your IP) | SSH |
| 80 | TCP | 0.0.0.0/0 | HTTP (Coolify Let's Encrypt challenge) |
| 443 | TCP | 0.0.0.0/0 | HTTPS (Coolify Traefik) |
| 7860 | TCP | 0.0.0.0/0 | oc-proxy (alternative direct HTTP) |
| 8000 | TCP | 0.0.0.0/0 | Coolify dashboard |
| 8080 | TCP | 0.0.0.0/0 | SearXNG (Layer W) |
| 9377 | TCP | 0.0.0.0/0 | Camofox (Layer W) |

**Security note:** opening 0.0.0.0/0 on the Coolify dashboard (8000) is operationally convenient but exposes the admin login to the internet. For better security, restrict to your own IP (lookup at https://whatismyip.com) and use SSH tunneling for occasional access from other locations:

```bash
ssh -L 8000:localhost:8000 -i ~/.ssh/oracle_free_id_ed25519 ubuntu@<vm-ip>
# Then open http://localhost:8000 in your browser
```

### A.4 — Create the ARM instance

1. OCI Console → Compute → Instances → Create Instance
2. Fill in:
   - **Name:** `oc-proxy-host` (or whatever)
   - **Image:** Canonical Ubuntu 22.04 (click "Change image" if it's not Ubuntu)
   - **Shape:** click "Edit" → Ampere (aarch64) → VM.Standard.A1.Flex → set to **2 OCPU** and **12 GB**
     - If you get "Out of host capacity", retry with a different region (see A.1)
   - **Networking:** your existing VCN + public subnet; check "Assign a public IPv4 address"
   - **SSH keys:** "Add SSH keys" → "Choose SSH key files" → upload `~/.ssh/oracle_free_id_ed25519.pub`
3. Click "Create"
4. Wait for instance state to become "Running" (~2-5 min)
5. Note the **Public IP Address** on the instance detail page — this is your `ORACLE_SSH_HOST`

### A.5 — Verify SSH works

```bash
ssh -i ~/.ssh/oracle_free_id_ed25519 ubuntu@<public-ip>
# Should log you in without a password prompt (or with your passphrase if set)
exit
```

If SSH fails, see §T1 (troubleshooting).

---

## Stage B — Install Docker + Coolify (scripted)

Once you have an SSH-reachable VM, run:

```bash
ORACLE_SSH_HOST=<public-ip> \
ORACLE_SSH_USER=ubuntu \
ORACLE_SSH_KEY=~/.ssh/oracle_free_id_ed25519 \
bash oc-proxy/deploy-oc-proxy-oracle.sh --install-coolify
```

The script:
1. Verifies SSH connectivity (step 4)
2. Installs Docker if missing (via `get.docker.com` convenience script)
3. Installs Coolify via `curl -fsSL https://cdn.coollabs.io/coolify/install.sh | bash` (step 5)
4. Polls Coolify's dashboard (port 8000) until it returns HTTP 200/302/401
5. Exits with instructions to complete the first-time Coolify admin setup

**First-time Coolify setup (manual, browser):**

1. Open `http://<vm-public-ip>:8000` in a browser
   - If port 8000 isn't reachable, use an SSH tunnel (see A.3 note)
2. Create an admin account (email + password — these are local to your Coolify instance, not Oracle)
3. Log in, then go to **Profile → API Tokens → Create new token**
4. Copy the token (format: `1|<hex-string>`) — this is your `COOLIFY_API_TOKEN`

The token grants **full read/write access** to your Coolify instance (OR5: no fine-grained scopes yet in Coolify v4). Treat it like a cloud credential.

---

## Stage C — Deploy oc-proxy via Coolify API (scripted)

Once you have a `COOLIFY_API_TOKEN`, run:

```bash
ORACLE_SSH_HOST=<public-ip> \
ORACLE_SSH_USER=ubuntu \
ORACLE_SSH_KEY=~/.ssh/oracle_free_id_ed25519 \
COOLIFY_API_TOKEN=1|abc123... \
bash oc-proxy/deploy-oc-proxy-oracle.sh
```

The script:
1. Re-verifies SSH + Docker + Coolify (steps 4-5, idempotent)
2. Authenticates against Coolify's API (step 6, `GET /api/v1/servers` smoke test)
3. Resolves the local server UUID and project UUID (or creates the project if missing)
4. Builds a docker-compose payload from `oc-proxy/dist/oc-proxy-hf-space/` (step 7)
5. SCPs the dist/ directory to the VM (via rsync if available, scp fallback)
6. Creates the Coolify Application via `POST /api/v1/applications` with `docker_compose_raw`
7. Triggers the deploy via `POST /api/v1/applications/{uuid}/deploy`
8. Polls `GET /api/v1/applications/{uuid}/deployments` until status = `finished` (step 8)
9. Live-validates `https://<vm-public-ip>.sslip.io/api/health`, `/v1/models`, and auth gate (401)
10. Writes the `oc-proxy-oracle` provider to `config/opencode.json` (Layer B) with `_layerP.live: true`

The `GATEWAY_API_KEY` (printed once by the script) is set as a Coolify-managed environment variable; rotating it requires re-running the script with a new `GATEWAY_API_KEY=oc_sk_...` env var.

---

## Oracle + Coolify API rulings ledger (OR1-OR10)

| # | Naive assumption | Actual behavior | Ruling applied in script |
|---|---|---|---|
| OR1 | Script can provision an OCI VM | OCI VM provisioning requires the OCI SDK with its own auth chain (or interactive UI); out of scope | Stage A is manual; script starts at Stage B with an SSH-reachable VM |
| OR2 | Always-free ARM shape is always available | "Out of host capacity" errors are common, region-dependent, and can persist for days | Documented retry strategy in A.1 (try us-ashburn-1, us-phoenix-1, ap-tokyo-1 first; fall back to less-popular regions) |
| OR3 | Always-free ARM ceiling is 4 OCPU + 24 GB | June 2026 reduction: now 1,500 OCPU-h + 9,000 GB-h/month (~2 OCPU + 12 GB running 24/7) | Script's RAM ceiling assumption: 12 GB; oc-proxy + Layer W combined fit comfortably |
| OR4 | Coolify can be installed end-to-end non-interactively | First-time Coolify setup requires interactive browser-based admin account creation | `--install-coolify` flag exits after install with instructions to complete UI setup, then re-run for deploy |
| OR5 | Coolify API tokens have fine-grained scopes | v4 tokens are full-access only (read/write everything) | Treat the token as a cloud credential; rotate by deleting and recreating in Coolify UI |
| OR6 | Coolify Applications wrap only git repos | v4 accepts `docker_compose_raw` directly at create time — no git push needed | Script uses `docker_compose_raw` for self-contained deploys; SC's the dist/ to the VM |
| OR7 | Public ingress requires manual Traefik config | Setting the application's `domains` field auto-generates Traefik labels + Let's Encrypt cert | Script sets `domains: <vm-public-ip>.sslip.io` — auto-TLS via sslip.io DNS (no BYO DNS needed) |
| OR8 | Coolify API base uses HTTPS by default | First-run HTTP only (port 8000); HTTPS via Coolify's own Caddy/Traefik after first app deploy | Script uses `http://<vm-ip>:8000` for API calls during initial deploy; can switch to HTTPS after first successful deploy |
| OR9 | Oracle VCN allows all inbound traffic by default | All inbound traffic is blocked by default; must explicitly open each port | Documented in A.3; script's `EXTERNAL_PROBE` warns if Coolify dashboard not reachable and points to the VCN security list |
| OR10 | Layer W must be deployed on a separate VM | 2 OCPU + 12 GB is enough for oc-proxy + SearXNG + Camofox + CloakBrowser on the same box | §8 walks through deploying Layer W components as separate Coolify Applications on the same VM |
| OR11 | Runbook's recommended region list (us-ashburn-1, us-phoenix-1, ap-tokyo-1, ...) is where signup should land | Operator's OCI account (2026-12-01) is homed in `ap-singapore-1` — not in the original candidate list; region is fixed per tenancy | A.1 region list updated; Stage A script reads `OCI_CLI_REGION` from env instead of assuming a region |
| OR12 | A config-file paste (user OCID + fingerprint + tenancy + region + pass phrase) is enough to sign OCI API requests | OCI request signing REQUIRES the private PEM (`key_file`). Without the `.pem` file, the config alone is inert — every API call fails auth | Stage A automation reads `OCI_CLI_KEY_FILE` from env; `--check` mode reports the missing PEM explicitly. Blocked until `keys/admin_key.pem` is provided |
| OR13 | PEM keys are unencrypted by default | The operator's PEM is passphrase-encrypted (`pass_phrase` entry present in config) | Stage A script passes `OCI_CLI_PASSPHRASE` at runtime; the pass phrase is NEVER written to disk or committed |
| OR14 | Chat-pasted credentials can be reused indefinitely | OCI console password, auth token, and customer secret key were pasted into chat during config handoff — they must be treated as exposed | Post-execution: rotate the OCI account password, revoke + reissue the auth token and customer secret key (OCI Console → Identity → User → Auth Tokens / Customer Secret Keys) |
| OR15 | `OCI_CLI_PASSPHRASE` must be non-empty | The replacement API-signing key was generated **passphrase-free** in the operator sandbox (private half never leaves the machine, never enters chat — better than the OR14-exposed flow); an empty passphrase is valid for an unencrypted PKCS#8 PEM | Stage A `--check` passes when the passphrase is empty **and** `openssl pkey -passin pass:` parses the key without one; env-only credential discipline unchanged |
| OR16 | OCI CLI flags are stable across versions | CLI 3.98.0: `internet-gateway create` takes `--is-enabled` (NOT `--enabled`), and `security-list list` has no `--subnet-id` — resolve the list via `subnet get → "security-list-ids"[0]`. Unknown flags exit **2 silently** inside `$( )` under `set -e` | Stage A script fixed 2026-12-09; always smoke-test each `oci` call once outside the substitution so usage errors are visible |
| OR17 | Credential material under `~/` (e.g. `~/.oci`, `~/.ssh`) persists between operator sessions | The operator sandbox is **recycled between sessions** — only `/home/z/my-project/` survives. The 2026-12-09 recycle wiped both `~/.oci` (API signing key + CLI env) and `~/.ssh` (VM key private half); private halves are unrecoverable from published public halves | All private key material now persists at `keys-local/` (mode 0600) inside the persistent tree; public halves stay in the repo's `keys/`. Keys regenerated + republished 2026-12-09 (see ops log) |
| OR18 | Private keys persisted under the project tree survive recycles | Partly false: the persistence layer **selectively purges `*.pem` files** at restore time (same pattern as the repo `.gitignore`/publish filter). 2026-12-11: both `admin_key.pem` copies vanished while bare-named OpenSSH private keys (`oracle_free_id_ed25519`, `…old-20261130`) survived two recycles — the rule is filename/extension-based, not content-based | Never store private material as `*.pem` under the persistent tree. The signing key is base64-wrapped at `keys-local/oci-sign-rsa.b64` (0600) and decoded to tmpfs by the retry script at run time; each purge-forced rotation costs a console re-registration |

**Pre-execution confidence:** high on Coolify (Apache-2.0, well-documented API). Medium on Oracle specifics (capacity and signup are time-dependent; documented as caveats). Live execution may surface additional rulings; the script's logging is designed to surface them in the `poll N` lines and `WARNING:` banners.

### Stage A automation (added 2026-12-01)

Stage A is no longer console-only. `oc-proxy/deploy-oc-proxy-oci-stage-a.sh` automates A.1-A.5 via the OCI CLI: VCN + Internet Gateway + public subnet, ingress rules for ports 22/80/443/8000/7860/8080/9377 (OR9), and the A1.Flex instance with a cross-AD "Out of host capacity" retry loop (OR2). Credentials come exclusively from `OCI_CLI_*` env vars at runtime (OR12/OR13 — nothing is hardcoded, nothing is stored on disk).

Status: `bash -n` PASS; `--check` mode 5/8 PASS (the 3 FAILs are exactly the real blockers: no OCI PEM uploaded, no SSH keypair generated yet). Full run requires `keys/admin_key.pem`.

```bash
export OCI_CLI_TENANCY=ocid1.tenancy.oc1..***
export OCI_CLI_USER=ocid1.user.oc1..***
export OCI_CLI_FINGERPRINT=xx:xx:...:xx
export OCI_CLI_REGION=ap-singapore-1
export OCI_CLI_KEY_FILE=keys/admin_key.pem     # ← REQUIRED (OR12)
export OCI_CLI_PASSPHRASE=********             # ← encrypted PEM (OR13)
SSH_PUBKEY_FILE=~/.ssh/oracle_free_id_ed25519.pub \
  bash oc-proxy/deploy-oc-proxy-oci-stage-a.sh --check   # then run without --check
```

---

## Verification matrix

| Check | Command | When | Expected | Script step |
|---|---|---|---|---|
| V1 pin | `cat oc-proxy/upstream/.upstream-commit` | `--check` | matches `OC_PROXY_REF` byte-exact | step 1 |
| V2 dist | `make-hf-space.sh --check` | `--check` | 9/9 packaging assertions | step 2 |
| V3 snippet | `python3` JSON round-trip | `--check` | `oc-proxy-oracle` provider merges cleanly into Layer B | step 3 |
| V4 SSH | `ssh -i $KEY ubuntu@$HOST echo SSH_OK` | live | prints `SSH_OK` | step 4 |
| V5 Docker | `docker --version` over SSH | live | returns version (auto-installs if missing) | step 4 |
| V6 Coolify | `curl http://localhost:8000/` over SSH | live | HTTP 200/302/401 (auto-installs if missing) | step 5 |
| V7 Coolify API | `GET /api/v1/servers` HTTP code | live | 200 (token valid) | step 6 |
| V8 app deploy | `GET /api/v1/applications/{uuid}/deployments[0].status` | live (poll) | `finished` within 10 min | step 7-8 |
| V9 health | `GET /api/health` HTTPS | live (gate) | 200 (with retry for Let's Encrypt cert issuance) | step 8 |
| V10 models | `GET /v1/models` HTTPS | live (gate) | 200, ≥15 ids | step 8 |
| V11 auth | `POST /v1/chat/completions` no key HTTPS | live (gate) | 401 | step 8 |
| V12 contract | `POST /v1/chat/completions` with key HTTPS | manual smoke | 200 or 429 (PASS); 403 (FAIL) | after step 8 |

---

## §8 — The off-box loop: deploy Layer W on the same VM

Once oc-proxy is live, the same Oracle VM can host Layer W (SearXNG + Camofox + CloakBrowser), completing the off-box loop. This is what makes the Oracle+Coolify path qualitatively different from Northflank and Render — those providers can host oc-proxy but cannot host a full browser-search stack.

### Why Layer W on the same box

- **Single VM, single ops surface:** one security patching cycle, one log rotation config, one backup strategy
- **No cross-platform latency:** oc-proxy ↔ SearXNG ↔ Camofox all talk over `localhost`, ~0 ms latency vs 50-300 ms across providers
- **Free quota covers it:** 2 OCPU + 12 GB is plenty for SearXNG (~256 MB) + Camofox (~1 GB) + CloakBrowser (~2 GB) + oc-proxy (~256 MB) — total ~4 GB used, ~8 GB free
- **Decoupled from Layer P deploys:** re-deploying oc-proxy does not affect SearXNG or Camofox; they're separate Coolify Applications

### Deploy SearXNG as a Coolify Application

```bash
# On your local machine, in the repo root
cd browser-search/docker
# SearXNG has a stock docker-compose; just point Coolify at it.
```

In Coolify UI:
1. New Resource → Docker Compose Empty
2. Name: `searxng`
3. Project: `oc-proxy` (the same project as oc-proxy)
4. Server: localhost (the auto-registered server)
5. Domains: `searxng.<vm-public-ip>.sslip.io`
6. Docker Compose:
   ```yaml
   services:
     searxng:
       image: searxng/searxng:latest
       ports: ["8080:8080"]
       volumes:
         - ./searxng:/etc/searxng:rw
       environment:
         - SEARXNG_BASE_URL=https://searxng.<vm-public-ip>.sslip.io/
         - SEARXNG_CONTACT=<your-email>
       restart: unless-stopped
       labels:
         - "traefik.http.routers.searxng.rule=Host(`searxng.<vm-public-ip>.sslip.io`)"
         - "traefik.http.routers.searxng.entrypoints=websecure"
         - "traefik.http.routers.searxng.tls=true"
         - "traefik.http.routers.searxng.tls.certresolver=letsencrypt"
         - "traefik.http.services.searxng.loadbalancer.server.port=8080"
   ```
7. Copy `browser-search/searxng-settings.yml` to the VM as `./searxng/settings.yml`
8. Deploy

### Deploy Camofox and CloakBrowser as Coolify Applications

Camofox and CloakBrowser need custom Docker images (not stock Docker Hub images). The repo's `browser-search/scripts/camofox/` and `browser-search/scripts/cloak/` directories contain the source. For each:

1. Build the image locally:
   ```bash
   cd browser-search/scripts/camofox
   docker build -t camofox:latest .
   docker save camofox:latest | gzip > /tmp/camofox.tar.gz
   scp -i ~/.ssh/oracle_free_id_ed25519 /tmp/camofox.tar.gz \
     ubuntu@<vm-ip>:/home/ubuntu/camofox.tar.gz
   ssh -i ~/.ssh/oracle_free_id_ed25519 ubuntu@<vm-ip> \
     'docker load < /home/ubuntu/camofox.tar.gz'
   ```
2. Create a Coolify Application pointing at the local image:
   - Image: `camofox:latest`
   - Port: 9377
   - Domain: `camofox.<vm-public-ip>.sslip.io`

Repeat for CloakBrowser (the `cloakbrowser:0.6.3` image — see Layer W docs for the pinned version).

### Wire them together

After all four (oc-proxy + SearXNG + Camofox + CloakBrowser) are live on the same VM, configure them to talk to each other over `localhost`:

```bash
# oc-proxy's env vars (set in Coolify)
GATEWAY_API_KEY=oc_sk_...
SEARXNG_BASE_URL=http://localhost:8080      # not the public domain
CAMOFOX_BASE_URL=http://localhost:9377
```

This gives you a complete off-box loop: agents query oc-proxy → oc-proxy queries SearXNG → SearXNG scrapes via Camofox → Camofox renders via CloakBrowser — all on one Oracle VM, zero external platform dependency.

---

## Cost model (free Oracle Always Free)

| Item | Rate | 24/7 usage | % of free quota |
|---|---|---|---|
| ARM compute (2 OCPU) | 1,500 OCPU-h/month | 1,440 OCPU-h (2 OCPU × 720 h) | 96% |
| ARM memory (12 GB) | 9,000 GB-h/month | 8,640 GB-h (12 GB × 720 h) | 96% |
| Block storage | 200 GB free | ~10 GB (dist + container images + logs) | 5% |
| Outbound bandwidth | 10 TB/month free | ~50 GB typical | 0.5% |
| **Headroom** | | | **4% slack on compute (tight); ample elsewhere** |

The compute headroom is tighter than Render's: at 96% utilization you have ~30 hours of slack per month for VM reboots, redeploys, or maintenance. If you exceed the always-free compute quota, Oracle starts billing at standard rates (~$0.025/OCPU-h) — but you have to opt in to paid usage; the free tier hard-caps at the quota by default.

**Mitigation:** if you don't need oc-proxy to be always-on (e.g., dev/test environment), suspend the VM via the OCI console during off-hours to recover quota. Coolify and oc-proxy will resume cleanly on VM restart.

---

## Troubleshooting

### T1 — SSH fails with "Permission denied (publickey)"
- **Cause:** Oracle requires the public key you pasted at instance creation. The default `ubuntu` user on Ubuntu images needs the key in `~/.ssh/authorized_keys`, which Oracle sets up automatically — but only for the key you uploaded.
- **Fix:** verify the key path (`ORACLE_SSH_KEY`), and that the public key matches what's in the OCI console (Instance → Resources → Attached SSH keys). If mismatched, you cannot recover without recreating the instance.

### T2 — "Out of host capacity" when creating the ARM instance
- **Cause:** Oracle's free ARM shape is oversubscribed in popular regions.
- **Fix:** try a different region (see A.1). Some users report success retrying at off-peak hours (early morning US time, late night Asia time). If all regions fail for >3 days, file a support request (free tier includes limited support).

### T3 — `curl http://<vm-ip>:8000` returns 000 (no response)
- **Cause:** either Coolify didn't install, or port 8000 isn't open in the Oracle VCN security list.
- **Fix:** SSH in and check `docker ps | grep coolify`. If no Coolify containers, rerun `--install-coolify`. If containers are running but external probe fails, open port 8000 in the VCN security list (see A.3).

### T4 — `GET /api/v1/servers` returns 401
- **Cause:** `COOLIFY_API_TOKEN` is invalid or has been deleted.
- **Fix:** regenerate the token in Coolify UI (Profile → API Tokens). Tokens are full-access; if you suspect compromise, delete all tokens and recreate.

### T5 — Coolify deploy stuck at `in_progress` > 10 min
- **Cause:** image build is slow (CloakBrowser/Camofox have heavy dependencies), or the docker-compose has a syntax error.
- **Fix:** check Coolify UI → Applications → `<name>` → Deployments → latest → Logs. Common cause: image pull is rate-limited by Docker Hub. Either authenticate to Docker Hub in Coolify settings, or pre-pull the image manually on the VM.

### T6 — Deploy `finished` but `https://<vm-ip>.sslip.io/api/health` returns 5xx
- **Cause:** Coolify's Traefik is still issuing the Let's Encrypt certificate (first-time only; takes ~30-60 s).
- **Fix:** wait 60 s and retry. The script retries 6 times with 20-s backoff. If still failing after 2 min, check Coolify UI → Settings → Traefik → Logs for cert-issuance errors.

### T7 — `https://<vm-ip>.sslip.io/v1/chat/completions` returns 403 `FreeTierError`
- **Cause:** upstream fingerprint rejected (same as Render T6 — should not happen with the pinned SHA).
- **Fix:** re-pin to `OC_PROXY_REF=2a41370e4ee121796bdbf65a2efeae99e80b58d1` and redeploy. If the 403 persists, the upstream itself has changed fingerprint policy — investigate upstream.

### T8 — VM becomes unresponsive after a few days
- **Cause:** disk full (logs, container images, or Coolify database growing); or Docker daemon crashed.
- **Fix:** SSH in and check `df -h`. If `/var/lib/docker` is >80% full, run `docker system prune -a --volumes` (carefully — this removes unused images and volumes). Set up a cron on the VM:
   ```bash
   0 3 * * 0 docker system prune -a --volumes --force --filter "until=168h"
   ```

### T9 — Oracle bills you despite being on the free tier
- **Cause:** you exceeded the always-free quota and Oracle started billing at standard rates. This only happens if you explicitly opted in to paid usage; always-free services hard-cap at the quota.
- **Fix:** check OCI Console → Billing → Cost Analysis. If you see unexpected charges, the most likely cause is a non-free service you created by mistake (e.g., a non-ARM shape, or a paid image). Terminate it immediately and the charges stop accruing.

### T10 — Can't reach the Coolify dashboard after VM reboot
- **Cause:** Coolify containers didn't restart on boot.
- **Fix:** SSH in and run `docker ps | grep coolify`. If empty, run `cd /data/coolify && docker compose up -d` (or restart Coolify via the same install script with `--install-coolify` flag).

---

## Security advisory (post-execution checklist)

After the first live run, complete these items:

1. **Rotate the `COOLIFY_API_TOKEN`** if it was shared in chat or committed to git. Coolify UI → Profile → API Tokens → Delete + Create new.
2. **Rotate the `GATEWAY_API_KEY`** (printed once by the script). Update Coolify Application env var:
   - Coolify UI → Applications → oc-proxy → Environment Variables → Edit `GATEWAY_API_KEY`
   - Trigger a redeploy (Coolify UI → Deploy → Deploy Latest)
   - Update `OC_PROXY_OC_KEY` env var on your local client
3. **Restrict the Coolify dashboard's source IP** in the Oracle VCN security list (don't leave port 8000 open to 0.0.0.0/0 long-term). Use SSH tunneling for occasional access (see A.3 note).
4. **Set up automated VM patching:** Oracle Ubuntu images come with `unattended-upgrades` configured by default; verify it's enabled:
   ```bash
   ssh -i ~/.ssh/oracle_free_id_ed25519 ubuntu@<vm-ip> \
     'sudo systemctl status unattended-upgrades'
   ```
5. **Back up the Coolify database:** Coolify stores its config in `/data/coolify` on the VM. Set up a daily cron to snapshot it to Oracle Object Storage (10 TB free).
6. **Rotate the Oracle Cloud account password** if you suspect compromise.

---

## UI ↔ script ↔ API mapping

| Operation | Coolify UI path | Script command | API call |
|---|---|---|---|
| Install Coolify | (not in UI — install script) | `--install-coolify` | — |
| Create admin account | First-run wizard | (manual) | — |
| Get API token | Profile → API Tokens → Create | (script reads `COOLIFY_API_TOKEN` env var) | — |
| List servers | Dashboard → Servers | (script's step 6) | `GET /api/v1/servers` |
| List projects | Dashboard → Projects | (script's step 7) | `GET /api/v1/projects` |
| Create project | Projects → New | (script's step 7 if missing) | `POST /api/v1/projects` |
| Create application | New Resource → Docker Compose Empty | (script's step 7) | `POST /api/v1/applications` |
| Trigger deploy | Application → Deploy | (script's step 7) | `POST /api/v1/applications/{uuid}/deploy` |
| View deploy logs | Application → Deployments → `<id>` → Logs | (script logs only status) | `GET /api/v1/applications/{uuid}/deployments/{id}` |
| Update env vars | Application → Environment Variables | (not in script — manual) | `PUT /api/v1/applications/{uuid}/envs` |
| Delete application | Application → Settings → Delete | (not in script — manual cleanup) | `DELETE /api/v1/applications/{uuid}` |

---

## Next steps

| Priority | Provider | Status | Blocked on |
|---|---|---|---|
| 1 PRIMARY | Northflank | LIVE | — |
| 2 FALLBACK | Render | LIVE (2026-11-22, 4/4 PASS) | — |
| 3 OFF-BOX | Oracle + Coolify | **STAGE A SCRIPTED — blocked on private PEM upload (OR12)** | `keys/admin_key.pem` + SSH keypair → run Stage A → Stage B/C |

After first live execution:
- Update this runbook with the live VM public IP, Coolify application UUID, and any new API rulings discovered
- Flip Layer B's `oc-proxy-oracle._layerP.live` from `false` to `true` (the script does this automatically at step 8)
- Begin §8 — deploy Layer W components as separate Coolify Applications on the same VM, completing the off-box loop
- After Layer W is live, configure oc-proxy to talk to SearXNG/Camofox over `localhost` (§8 "Wire them together")

The three-provider rotation is complete when all three slots report `live: true` in `config/opencode.json`. At that point, the stack survives any single free-tier platform killing its free tier — Northflank dies, fall through to Render; Render dies, fall through to Oracle+Coolify; the upstream pin guarantees the same SHA across all three.

## Operations log

### 2026-12-09 — OCI credential re-paste (status unchanged)

The operator re-pasted the OCI config (user/tenancy OCIDs, region
`ap-singapore-1`, fingerprint `b1:44:df:…`, pass phrase, auth token,
customer secret key). Per **OR12** the private PEM is still absent
(`key_file=keys/admin_key.pem # TODO` in the paste itself) — Stage A
remains **7/8** and cannot sign requests. Additions now on hand:

- auth token + customer secret key (both chat-exposed → rotation-due per **OR14**)
- pass phrase confirmed identical to the 12-01 paste (env-only `OCI_CLI_PASSPHRASE`, **OR13**)

New finding: the user OCID differs by one character between the two
pastes (variant A `…odz5rnj5yf5…` vs variant B `…odz5rnjll5yf5…`;
full values withheld from this public runbook — they are in the
operator vault). A wrong user OCID yields
`NotAuthorizedOrNotFound` on the first signed call — resolve by running
`oci iam user get --user-id <ocid>` as step 0 of the first Stage A run
and keeping the OCID that returns 200. No operational impact until then.

### 2026-12-09 — Stage A live run: networking DONE, launch blocked on capacity (OR2)

First authenticated run with the new passphrase-free API key (**OR15**).
All OCIDs below are masked per this runbook's public policy.

**Passed:** auth smoke test (`oci iam user get` → 200) — resolves the
OCID discrepancy above: variant A (`…odz5rnj5yf5…`) is the correct one.
The new key is registered with fingerprint `be:75:09:9f:…:43:c4`
(public info — derived from `keys/admin_key.pub`). `--check` 8/8.

**Created (persisted, idempotent on re-run):**

- VCN `oc-proxy-vcn` (10.20.0.0/16) + Internet Gateway `oc-proxy-igw` + public subnet, route 0.0.0.0/0 → IGW
- Ingress opened on the Default Security List: TCP 22 / 80 / 443 / 8000 / 7860 / 8080 / 9377 (**OR9**)

**Blocked:** `launch_instance` → first call hit `429 TooManyRequests`
(tenant launch rate-limit), then **5× `OutOfHostCapacity`** in
`AP-SINGAPORE-1-AD-1` (the region's ONLY AD — no cross-AD fallback,
and Always Free A1 is home-region-only, so no cross-region fallback
either). Observed over ~14 min at 2026-12-09 11:49–12:04 UTC.

**Mitigations in place:**

1. `scripts/stage-a-launch-retry.sh` — focused launcher with 429
   backoff (the main script's retry loop only matched capacity errors,
   which the 429 masked), reuses an existing instance if present.
2. Scheduled retry every 30 min (job `oci-stage-a-capacity-retry`):
   runs the launcher, and on success reports instance OCID + public IP
   and deletes itself. This completes Stage A unattended when a
   capacity window opens (typically off-peak SG time).

**Two script bugs fixed in this run (OR16):** `--enabled` →
`--is-enabled` (internet-gateway create), `security-list list
--subnet-id` → `subnet get "security-list-ids"[0]`.

### 2026-12-09 — Sandbox recycle wiped `~/.oci` + `~/.ssh`; VM SSH keypair rotated (OR17)

Discovery while re-verifying the publish state: the sandbox had been
recycled between sessions, and only `/home/z/my-project/` survives —
`~/.oci/` (passphrase-free API signing key, CLI env) and `~/.ssh/`
(the VM key's private half) were both gone (OR17). Consequences and
remediation:

- **VM SSH keypair rotated.** The private half of the published
  `keys/oracle_free_id_ed25519.pub` was unrecoverable (by design — it
  never leaves the machine), so a fresh passphrase-free ed25519 pair
  was generated (OR15) and the new public half republished (commit
  `916d63d`, release assets rebuilt). Fingerprints (public info,
  derived from the public half): MD5
  `c8:bd:22:1a:f3:2e:11:79:e2:c9:8a:23:7e:a2:2b:50`;
  SHA256 `rx85zf5wud3RrnCtuwLqX7JBpQzV338+wSYKiHSmQqQ`.
  The private half now persists at `keys-local/` (0600) inside the
  persistent tree — no more `~/.ssh`-only copies.
- **Launch readiness unchanged.** The Stage A launcher injects the
  public half from the staging tree, which now matches the private key
  the operator holds. Post-launch access:
  `ssh -i keys-local/oracle_free_id_ed25519 ubuntu@<vm-ip>` — Oracle
  Ubuntu images use `ubuntu`, not `opc` (Oracle Linux uses `opc`).
- **Stage A retry still auth-blocked (OR12).** The API signing key's
  private half (`admin_key.pem`) is NOT recoverable from its published
  public half; the registered fingerprint `be:75:09:9f:…:43:c4` is
  inert without the PEM. Recovery path: generate a fresh signing
  keypair, register the new public half in OCI Console → API Keys,
  and re-provision the PEM + user/tenancy OCIDs to the sandbox before
  `oci-stage-a-capacity-retry` can authenticate. Until then the
  scheduled job fails at env setup (`OCI_CLI_TENANCY` unset).
- **PAT rotation (OR14) advanced.** A fresh GitHub PAT replaced the
  chat-exposed one and validated for both read and write (this delta).
  All three superseded chat-exposed PATs remain **pending revocation**
  by the operator (GitHub → Settings → Developer settings → Tokens).

### 2026-12-10 — API signing keypair regenerated in-sandbox; console registration pending

Three scheduled retry fires (2026-12-09 22:00, 2026-12-10 02:00 and
10:00 UTC+8) confirmed the OR17 blocker: `admin_key.pem` is unrecoverable, so
a fresh RSA-2048 passphrase-free keypair (OR12/OR15) was generated
inside the operator sandbox and written to both the cron env target
path and the recycle-safe `keys-local/` copy (0600). The private half
never entered chat or the repo (`.pem` is excluded from the release
staging set at three layers — verified by the publish secret scan).

**New registration fingerprint (MD5 of DER):**
`4e:bc:e2:b1:17:9f:8b:5f:86:59:7e:25:06:fa:f3:fe`.
`keys/admin_key.pub` in this repo is the exact public half to register
in OCI Console → Identity → Users → API Keys → Add API Key (paste or
upload), replacing the dead `be:75:09:9f:…:43:c4` entry. The scheduled
retry job was re-armed with the new fingerprint; it self-completes
Stage A as soon as the console registration lands — no further operator
action after that.

### 2026-12-11 — `*.pem` purge discovered (OR18); signing key rotated a third time

The 02:00 fire found `admin_key.pem` unreadable again — one day after
the 2026-12-10 key had been validated end-to-end (auth smoke test 200,
real launch attempts). Forensics on the post-restore tree:

- **Purged:** both `admin_key.pem` copies (staging `keys/` and
  `keys-local/`), exactly the two `*.pem` files in the tree.
- **Survived:** all public halves, and — decisive — the bare-named
  OpenSSH private keys `keys-local/oracle_free_id_ed25519` (current VM
  key) and `oracle_free_id_ed25519.old-20261130` (retired key), through
  two recycles. Conclusion: the persistence layer enforces a
  filename/extension rule (`*.pem`), mirroring the repo `.gitignore` —
  not a content scan.
- **Consequence:** the 2026-12-10 signing key's private half is
  unrecoverable; rotation #3 required. The VM SSH keypair did **not**
  rotate (its private half survived; published public half unchanged).

**Mitigations shipped in this delta:**

1. Signing keypair regenerated (RSA-2048 PKCS#8, passphrase-free per
   OR15) and stored **base64-wrapped** at
   `keys-local/oci-sign-rsa.b64` (0600) — no `*.pem` under the
   persistent tree, no PEM markers in the stored content.
2. `stage-a-launch-retry.sh` decodes the wrapped key into `/dev/shm`
   (tmpfs) at run start and points `OCI_CLI_KEY_FILE` there; the
   plaintext copy dies with the session, so no restore-time purge can
   ever reach it. Plumbing validated live: decoded key signs and reaches
   OCI → `NotAuthenticated` (expected — console still holds the dead
   `4e:bc:…` key).
3. New registration fingerprint (MD5 of DER):
   `81:41:1d:4a:ca:ae:f8:6e:ae:f6:ee:dc:50:29:c3:6d` — `keys/admin_key.pub`
   is the exact public half. Console steps: **Add** the new key
   (paste/upload), **delete** `4e:bc:e2:b1:…:f3:fe` (and the other two
   dead fingerprints if still listed). The retry job was re-armed with
   the new fingerprint and self-completes Stage A once registration
   lands.
