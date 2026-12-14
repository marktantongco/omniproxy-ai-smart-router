# INSTALL-AI.md — AI-Agent Installer Guide (machine-actionable)

**Purpose:** a copy-ready, assertion-based install runbook written for an AI
coding agent to execute the full oc-proxy stack install end-to-end on a fresh
machine — with explicit preflight checks, expected outputs, abort conditions,
and a mandatory report format. Human operators can follow it too; every
command is literal.

**Golden invariants (the agent must never violate these):**

1. **Upstream pin is immutable:** `OC_PROXY_REF=2a41370e4ee121796bdbf65a2efeae99e80b58d1`.
   Any drift → ABORT, do not "fix" by moving the pin.
2. **Credentials are env-only:** never write `OCI_CLI_*`, `COOLIFY_API_TOKEN`,
   `GATEWAY_API_KEY`, `OC_PROXY_OC_KEY*` values to any file, log, git object,
   or chat output. Reference them via env var names only.
3. **PASS semantics:** `401` without key = auth enforced (PASS); with key,
   `200` = PASS, `429 FreeUsageLimitError` = **PASS** (fingerprint accepted,
   upstream busy); `403 FreeTierError` = **FAIL** (pin/fingerprint wrong →
   redeploy, never retry blindly).
4. **Private keys never leave the machine:** `keys/*.pem`, `keys/oracle_free_id_ed25519`
   are `.gitignore`d; assert they are absent from any commit before pushing.

---

## How to obtain this package

```bash
# Option A — git clone (canonical source)
git clone https://github.com/marktantongco/opencode-unlimited-models.git
cd opencode-unlimited-models

# Option B — release archive (tar.gz or zip), sha256-verified
curl -LO https://github.com/marktantongco/opencode-unlimited-models/releases/latest/download/opencode-unlimited-models-v15.2.0.tar.gz
curl -LO https://github.com/marktantongco/opencode-unlimited-models/releases/latest/download/opencode-unlimited-models-v15.2.0.tar.gz.sha256
sha256sum -c opencode-unlimited-models-v15.2.0.tar.gz.sha256
tar xzf opencode-unlimited-models-v15.2.0.tar.gz
cd opencode-unlimited-models
```

Both archives are byte-identical to the repo tree of the same tag minus
`.git`. Private keys, config backups (`config/opencode.json.bak-*`),
`__pycache__/` and the compiled `opencode-egress-router` binary are
excluded by design (see `.gitignore`) — the agent rebuilds the binary
with `go build` and generates its own SSH keypair (§1.4 / §3 of the
beginner guide).

---

## 0. Inputs the agent must collect before starting

| Env var | Where the human gets it | Required for |
|---|---|---|
| `OCI_CLI_TENANCY` | OCI Console → profile → tenancy OCID (`ocid1.tenancy.oc1..…`) | Stage A |
| `OCI_CLI_USER` | OCI Console → profile → user OCID | Stage A |
| `OCI_CLI_FINGERPRINT` | Console → API keys → fingerprint of the key being used | Stage A |
| `OCI_CLI_REGION` | console URL region (e.g. `ap-singapore-1`) | Stage A |
| `OCI_CLI_KEY_FILE` | path to the downloaded private API key (`keys/admin_key.pem`) | Stage A |
| `OCI_CLI_PASSPHRASE` | set by human when generating the PEM | Stage A |
| `ORACLE_SSH_HOST` | printed by Stage A ("public IP") | Stage B/C |
| `COOLIFY_API_TOKEN` | Coolify UI → Profile → API Tokens (format `1|<hex>`) | Stage C |
| `OC_PROXY_OC_KEY_P3` | printed ONCE by Stage C (`oc_sk_…`) — human stores it | wiring |

If any value is missing: STOP and ask the human. Do not guess OCIDs.

---

## 1. Preflight assertions (run verbatim; all must PASS)

```bash
cd <bundle-root>   # the unpacked opencode-unlimited-models directory

# 1.1 tools
for t in bash curl python3 ssh git openssl; do command -v $t >/dev/null || echo "FAIL: missing $t"; done

# 1.2 pin integrity
grep -q "2a41370e4ee121796bdbf65a2efeae99e80b58d1" oc-proxy/deploy-oc-proxy-oracle.sh && echo "PIN OK" || echo "FAIL: pin drift"

# 1.3 scripts parse
bash -n oc-proxy/deploy-oc-proxy-oci-stage-a.sh && bash -n oc-proxy/deploy-oc-proxy-oracle.sh && echo "SYNTAX OK"

# 1.4 no private keys staged for git
git status --porcelain 2>/dev/null | grep -E "keys/.*(pem|ed25519$)" && echo "FAIL: private key staged" || echo "GIT CLEAN"

# 1.5 dist packaging asserts
bash oc-proxy/make-hf-space.sh --check && echo "DIST OK"

# 1.6 Stage A dry check (works without OCI creds; the FAILs it lists are the human's TODOs)
bash oc-proxy/deploy-oc-proxy-oci-stage-a.sh --check
```

**Gate:** do not proceed to Stage A until 1.1-1.5 PASS and the human has
filled every Stage A env var from §0.

---

## 2. Stage A — provision the Oracle VM (script: `oc-proxy/deploy-oc-proxy-oci-stage-a.sh`)

```bash
bash oc-proxy/deploy-oc-proxy-oci-stage-a.sh --check          # expect 8/8
SSH_PUBKEY_FILE=keys/oracle_free_id_ed25519.pub \
  bash oc-proxy/deploy-oc-proxy-oci-stage-a.sh                # real run
```

Expected final line: `Stage A COMPLETE` + `public IP : <A.B.C.D>`.
On success the agent sets:

```bash
ORACLE_SSH_HOST=<printed IP>          # shell variable, not persisted
```

Failure map (abort vs retry):

| Pattern in stderr | Action |
|---|---|
| `Out of host capacity` | RETRY — script already loops per-AD; safe to re-run later (OR2) |
| `NotAuthenticated` / `401` from `oci iam user get` | ABORT — bad fingerprint/PEM pairing; ask human to recheck (OR12/13) |
| `NotAuthorizedOrNotFound` | ABORT — token/user lacks IAM rights; ask human |
| anything else unexpected | ABORT + include full stderr in the report |

---

## 3. Stage B — install Coolify (script: `oc-proxy/deploy-oc-proxy-oracle.sh --install-coolify`)

```bash
ORACLE_SSH_HOST=$ORACLE_SSH_HOST ORACLE_SSH_USER=ubuntu \
ORACLE_SSH_KEY=keys/oracle_free_id_ed25519 \
  bash oc-proxy/deploy-oc-proxy-oracle.sh --install-coolify
```

Expected: dashboard probe returns `200/302/401`, script exits with
first-time-setup instructions. **The agent cannot create the Coolify admin
account (browser-only, ruling OR4)** — ask the human to complete §Stage B UI
steps and hand back `COOLIFY_API_TOKEN`.

Verification:

```bash
curl -s -o /dev/null -w '%{http_code}' --max-time 15 http://$ORACLE_SSH_HOST:8000/
# expect 200 | 302 | 401
```

---

## 4. Stage C — deploy oc-proxy (script: `oc-proxy/deploy-oc-proxy-oracle.sh`)

```bash
ORACLE_SSH_HOST=$ORACLE_SSH_HOST ORACLE_SSH_USER=ubuntu \
ORACLE_SSH_KEY=keys/oracle_free_id_ed25519 \
COOLIFY_API_TOKEN=$COOLIFY_API_TOKEN \
  bash oc-proxy/deploy-oc-proxy-oracle.sh
```

The agent must capture (without echoing the secret value in full):
- `GATEWAY_API_KEY …: oc_sk_…` → instruct human to store it as
  `OC_PROXY_OC_KEY_P3` (it is printed ONCE, ruling: never re-printable)
- the public URL `https://$ORACLE_SSH_HOST.sslip.io`

Failure map:

| Symptom | Action |
|---|---|
| `COOLIFY_API_TOKEN rejected (HTTP 401)` | ABORT — token invalid; human regenerates (OR5) |
| name-conflict `400 … already in use` | script auto-recovers; if it fails, human deletes stale app in Coolify UI (OR13/NF-family ruling) |
| deploy `in_progress` >10 min | poll 5 more minutes, then ABORT + attach deployment log path (T5) |
| health 5xx right after finish | retry 3× at 20 s (Let's Encrypt issuing, T6), then escalate |

---

## 5. Wire Layer B (file: `config/opencode.json`)

```bash
cp config/opencode.json config/opencode.json.bak-oracle-live
python3 - <<'PY'
import json
p = "config/opencode.json"
d = json.load(open(p))
pr = d["providers"]["oc-proxy-oracle"]
pr["settings"]["baseURL"] = "https://$ORACLE_SSH_HOST.sslip.io/v1"  # agent substitutes the real IP
pr["settings"]["apiKey"] = "{env:OC_PROXY_OC_KEY_P3}"
pr.setdefault("_layerP", {})["live"] = True
json.dump(d, open(p, "w"), indent=2)
print("wired:", pr["settings"]["baseURL"])
PY
```

Also remove deprecated model ids (`longcat-2.5-free` upstream returns 410)
from that provider's `models` map if present. Keys stay as `{env:…}` tokens —
never inline real keys.

---

## 6. Verification matrix (run all; report every line)

```bash
U="https://$ORACLE_SSH_HOST.sslip.io"
curl -s -o /dev/null -w 'V8 health : %{http_code}\n' --max-time 30 "$U/api/health"                        # 200
curl -s -o /dev/null -w 'V9 models : %{http_code}\n' -H "Authorization: Bearer $OC_PROXY_OC_KEY_P3" "$U/v1/models"  # 200
curl -s -o /dev/null -w 'V10 auth   : %{http_code}\n' -X POST "$U/v1/chat/completions"                   # 401
curl -s -o /dev/null -w 'V11 contract: %{http_code}\n' -X POST -H "Authorization: Bearer $OC_PROXY_OC_KEY_P3" \
  -H 'Content-Type: application/json' \
  -d '{"model":"deepseek-v4.1-flash-free","messages":[{"role":"user","content":"ping"}],"max_tokens":8}' \
  "$U/v1/chat/completions"                                                                               # 200 or 429 = PASS
# rotation sweep across all three slots
for S in https://web--oc-proxy--kn9sfsrmdk4x.code.run https://oc-proxy.onrender.com "$U"; do
  curl -s -o /dev/null -w "$S -> %{http_code}\n" --max-time 30 "$S/api/health"; done                     # 200 x3
```

---

## 7. Mandatory agent report format

The agent MUST end the run with:

```
STAGE-A: <PASS|FAIL>  ip=<ip>  ad=<availability-domain>
STAGE-B: <PASS|FAIL>  coolify=<version|n/a>
STAGE-C: <PASS|FAIL>  app=<uuid>  url=<sslip.io url>
WIRE:    <PASS|FAIL>  baseURL=<url>  backup=<file>
VERIFY:  V8=<code> V9=<code> V10=<code> V11=<code> SWEEP=<200x3|partial>
RULINGS-NEW: <any OR-numbered discoveries, else "none">
SECRETS-HANDLED: keys-from-env-only=<yes>  private-keys-committed=<none>
NEXT: <first pending item>
```

---

## 8. Human-only steps the agent must delegate

1. OCI signup + card (§2 of `docs/beginners-guide-end-to-end.md`)
2. Downloading `admin_key.pem` the moment the API key is generated
   (can't be re-downloaded, OR12)
3. Coolify first-run admin account + API token creation (OR4)
4. Recording `oc_sk_…` gateway key in a password manager
5. Post-run rotations (auth token, customer secret key, console password — OR14)
