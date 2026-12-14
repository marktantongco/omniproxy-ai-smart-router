#!/usr/bin/env bash
# ============================================================================
# deploy-oc-proxy-oci-stage-a.sh — automate Oracle Cloud Stage A (runbook A.1-A.5)
#
# Provisions the Always Free ARM VM that Stage B/C of deploy-oc-proxy-oracle.sh
# expects. Removes the manual console walk-through: VCN, subnet, ingress rules,
# and the VM.Standard.A1.Flex (2 OCPU / 12 GB) instance are all created here.
#
# IMPORTANT — credentials (ruling OR12/OR13):
#   This script NEVER hardcodes credentials. All auth comes from the env:
#     OCI_CLI_TENANCY      ocid1.tenancy.oc1..
#     OCI_CLI_USER         ocid1.user.oc1..
#     OCI_CLI_FINGERPRINT  xx:xx:...
#     OCI_CLI_KEY_FILE     path to the PRIVATE PEM (the "key_file" config entry)
#     OCI_CLI_PASSPHRASE   PEM pass phrase (only if the key is encrypted;
#                          OR15: empty is valid for an unencrypted key)
#     OCI_CLI_REGION       e.g. ap-singapore-1 (ruling OR11)
#   The PEM itself cannot be reconstructed from a config paste — if
#   OCI_CLI_KEY_FILE is unset, only --check mode works (ruling OR12).
#
# Pipeline:
#   1. verify OCI CLI + auth (oci iam user get smoke test)
#   2. resolve availability domains (capacity-retry loop, ruling OR2)
#   3. resolve Ubuntu 22.04 aarch64 image OCID
#   4. find-or-create VCN + Internet Gateway + public subnet
#   5. open ingress ports (22/80/443/8000/7860/8080/9377) — ruling OR9
#   6. launch VM.Standard.A1.Flex 2 OCPU / 12 GB (ruling OR3)
#   7. wait for RUNNING, print public IP -> ORACLE_SSH_HOST for Stage B
#
# Modes:
#   --check   validate env + CLI presence only (no API calls, works without PEM)
#   (none)    full Stage A run (requires PEM + pass phrase via env)
# ============================================================================
set -euo pipefail

# --- config ------------------------------------------------------------------
INSTANCE_NAME="${INSTANCE_NAME:-oc-proxy-host}"
OCPU="${OCPU:-2}"
MEMORY_GB="${MEMORY_GB:-12}"
SSH_PUBKEY_FILE="${SSH_PUBKEY_FILE:-$(dirname "$(readlink -f "$0")")/../keys/oracle_free_id_ed25519.pub}"
SUBNET_PORTS=(22 80 443 8000 7860 8080 9377)
CAPACITY_RETRIES="${CAPACITY_RETRIES:-6}"
CAPACITY_SLEEP="${CAPACITY_SLEEP:-300}"

REGION="${OCI_CLI_REGION:-}"
COMPARTMENT_ID="${COMPARTMENT_ID:-${OCI_CLI_TENANCY:-}}"   # root compartment by default

log()  { echo "[stage-a] $*"; }
warn() { echo "[stage-a] WARNING: $*" >&2; }
die()  { echo "[stage-a] FATAL: $*" >&2; exit 1; }

# --- mode: --check -----------------------------------------------------------
if [ "${1:-}" = "--check" ]; then
  PASS=0; FAIL=0
  chk() { if eval "$2" >/dev/null 2>&1; then echo "  PASS: $1"; PASS=$((PASS+1)); else echo "  FAIL: $1"; FAIL=$((FAIL+1)); fi; }
  echo "[stage-a] --check (no API calls; ruling OR12: PEM may be absent)"
  chk "OCI CLI installed"            "command -v oci"
  chk "OCI_CLI_TENANCY set"          '[ -n "${OCI_CLI_TENANCY:-}" ]'
  chk "OCI_CLI_USER set"             '[ -n "${OCI_CLI_USER:-}" ]'
  chk "OCI_CLI_FINGERPRINT set"      '[ -n "${OCI_CLI_FINGERPRINT:-}" ]'
  chk "OCI_CLI_REGION set (OR11)"    '[ -n "${OCI_CLI_REGION:-}" ]'
  chk "OCI_CLI_KEY_FILE set+readable (OR12)" '[ -n "${OCI_CLI_KEY_FILE:-}" ] && [ -r "${OCI_CLI_KEY_FILE}" ]'
  chk "OCI_CLI_PASSPHRASE set OR unencrypted key (OR15)" '[ -n "${OCI_CLI_PASSPHRASE:-}" ] || { [ -n "${OCI_CLI_KEY_FILE:-}" ] && openssl pkey -in "${OCI_CLI_KEY_FILE}" -passin pass: -noout >/dev/null 2>&1; }'
  chk "SSH public key readable"      '[ -r "'"$SSH_PUBKEY_FILE"'" ]'
  echo "[stage-a] --check: $PASS pass, $FAIL fail"
  [ "$FAIL" -eq 0 ]
  exit $?
fi

# --- full run ----------------------------------------------------------------
command -v oci >/dev/null || die "OCI CLI not installed (pip install oci-cli)"
[ -n "${OCI_CLI_KEY_FILE:-}" ] && [ -r "${OCI_CLI_KEY_FILE}" ] \
  || die "OCI_CLI_KEY_FILE missing — the private PEM is REQUIRED to sign API requests (OR12). Upload keys/admin_key.pem and retry."
[ -r "$SSH_PUBKEY_FILE" ] || die "SSH public key not found at $SSH_PUBKEY_FILE"

export OCI_CLI_AUTH=api_key

log "step 1: auth smoke test (oci iam user get)"
USER_OCID=$(oci iam user get --user-id "${OCI_CLI_USER:?}" --query 'data.id' --raw-output 2>/dev/null) \
  || die "auth failed — check OCI_CLI_* env vars, key file, and pass phrase (OR12/OR13)"
log "  authenticated as $USER_OCID"

log "step 2: resolve availability domains (OR2 capacity retry)"
ADS=$(oci iam availability-domain list --compartment-id "$COMPARTMENT_ID" \
      --query 'data[].name' --raw-output | tr -d '[]" ')
[ -n "$ADS" ] || die "no availability domains returned"

log "step 3: resolve Ubuntu 22.04 aarch64 image OCID"
IMAGE_OCID=$(oci compute image list --compartment-id "$COMPARTMENT_ID" \
  --operating-system "Canonical Ubuntu" --operating-system-version "22.04" \
  --shape "VM.Standard.A1.Flex" --sort-by "TIMECREATED" \
  --query 'data[0].id' --raw-output)
[ -n "$IMAGE_OCID" ] || die "no Ubuntu 22.04 A1.Flex image found in $REGION"
log "  image: $IMAGE_OCID"

log "step 4: find-or-create VCN + Internet Gateway + public subnet"
VCN_OCID=$(oci network vcn list --compartment-id "$COMPARTMENT_ID" \
  --display-name "oc-proxy-vcn" --query 'data[0].id' --raw-output 2>/dev/null || true)
if [ -z "$VCN_OCID" ]; then
  VCN_CIDR="${VCN_CIDR:-10.20.0.0/16}"
  VCN_OCID=$(oci network vcn create --compartment-id "$COMPARTMENT_ID" \
    --display-name "oc-proxy-vcn" --cidr-blocks "[\"$VCN_CIDR\"]" \
    --dns-label "ocproxy" --wait-for-state AVAILABLE --query 'data.id' --raw-output)
  log "  created VCN $VCN_OCID ($VCN_CIDR)"
else
  log "  reusing VCN $VCN_OCID"
fi
IGW_OCID=$(oci network internet-gateway list --compartment-id "$COMPARTMENT_ID" \
  --vcn-id "$VCN_OCID" --query 'data[0].id' --raw-output 2>/dev/null || true)
if [ -z "$IGW_OCID" ]; then
  IGW_OCID=$(oci network internet-gateway create --compartment-id "$COMPARTMENT_ID" \
    --vcn-id "$VCN_OCID" --display-name "oc-proxy-igw" --is-enabled true \
    --query 'data.id' --raw-output)
  log "  created IGW $IGW_OCID"
fi
SUBNET_OCID=$(oci network subnet list --compartment-id "$COMPARTMENT_ID" \
  --vcn-id "$VCN_OCID" --query 'data[0].id' --raw-output 2>/dev/null || true)
if [ -z "$SUBNET_OCID" ]; then
  SUBNET_OCID=$(oci network subnet create --compartment-id "$COMPARTMENT_ID" \
    --vcn-id "$VCN_OCID" --display-name "oc-proxy-public" \
    --cidr-block "${VCN_CIDR:-10.20.0.0/16}" --route-table-id \
    "$(oci network route-table list --compartment-id "$COMPARTMENT_ID" --vcn-id "$VCN_OCID" --query 'data[0].id' --raw-output)" \
    --query 'data.id' --raw-output)
  # route 0.0.0.0/0 -> IGW
  RT_OCID=$(oci network route-table list --compartment-id "$COMPARTMENT_ID" --vcn-id "$VCN_OCID" --query 'data[0].id' --raw-output)
  oci network route-table update --rt-id "$RT_OCID" \
    --route-rules "[{\"destination\":\"0.0.0.0/0\",\"networkEntityId\":\"$IGW_OCID\"}]" --force >/dev/null
  log "  created public subnet $SUBNET_OCID"
else
  log "  reusing subnet $SUBNET_OCID"
fi

log "step 5: open ingress ports (OR9: everything is blocked by default)"
INGRESS_JSON="["
FIRST=1
for P in "${SUBNET_PORTS[@]}"; do
  [ $FIRST -eq 0 ] && INGRESS_JSON+=","
  INGRESS_JSON+="{\"source\":\"0.0.0.0/0\",\"protocol\":6,\"isStateless\":false,\"tcpOptions\":{\"destinationPortRange\":{\"min\":$P,\"max\":$P}}}"
  FIRST=0
done
INGRESS_JSON+="]"
SL_OCID=$(oci network subnet get --subnet-id "$SUBNET_OCID" \
  --query 'data."security-list-ids"[0]' --raw-output 2>/dev/null || true)
[ -n "$SL_OCID" ] || SL_OCID=$(oci network security-list list --compartment-id "$COMPARTMENT_ID" \
  --vcn-id "$VCN_OCID" --display-name "Default Security List" --query 'data[0].id' --raw-output)
# merge with existing rules (idempotent: fetch, append missing ports)
EXISTING=$(oci network security-list get --security-list-id "$SL_OCID" --query 'data."ingress-security-rules"' --raw-output)
oci network security-list update --security-list-id "$SL_OCID" \
  --ingress-security-rules "$(python3 -c "
import json,sys
existing=json.loads('''$EXISTING''') or []
new=json.loads('''$INGRESS_JSON''')
have={(r.get('source'),(r.get('tcpOptions') or {}).get('destinationPortRange',{}).get('min')) for r in existing}
for r in new:
    key=(r['source'], r['tcpOptions']['destinationPortRange']['min'])
    if key not in have: existing.append(r)
print(json.dumps(existing))")" --force >/dev/null
log "  ports open: ${SUBNET_PORTS[*]} (note: consider restricting 8000 to your IP post-deploy)"

log "step 6: launch VM.Standard.A1.Flex ($OCPU OCPU / $MEMORY_GB GB) with capacity retry (OR2)"
INSTANCE_OCID=""
for AD in $ADS; do
  for ATTEMPT in $(seq 1 "$CAPACITY_RETRIES"); do
    OUT=$(oci compute instance launch \
      --compartment-id "$COMPARTMENT_ID" \
      --availability-domain "$AD" \
      --shape "VM.Standard.A1.Flex" \
      --shape-config "{\"ocpus\":$OCPU,\"memoryInGBs\":$MEMORY_GB}" \
      --image-id "$IMAGE_OCID" \
      --subnet-id "$SUBNET_OCID" \
      --assign-public-ip true \
      --display-name "$INSTANCE_NAME" \
      --ssh-authorized-keys-file "$SSH_PUBKEY_FILE" 2>&1) && { INSTANCE_OCID=$(echo "$OUT" | python3 -c "import json,sys;print(json.load(sys.stdin)['data']['id'])"); break; }
    if echo "$OUT" | grep -qi "out of host capacity"; then
      warn "Out of host capacity in $AD (attempt $ATTEMPT/$CAPACITY_RETRIES) — sleeping ${CAPACITY_SLEEP}s (OR2)"
      sleep "$CAPACITY_SLEEP"
    else
      echo "$OUT" >&2; die "instance launch failed with unexpected error"
    fi
  done
  [ -n "$INSTANCE_OCID" ] && break
  warn "AD $AD exhausted all retries — trying next AD"
done
[ -n "$INSTANCE_OCID" ] || die "no capacity across all ADs after retries — try again in 2-3 days (OR2)"
log "  instance: $INSTANCE_OCID"

log "step 7: wait for RUNNING, resolve public IP"
oci compute instance wait --instance-id "$INSTANCE_OCID" --wait-for-state RUNNING >/dev/null
PUBLIC_IP=$(oci compute instance list-vnics --compartment-id "$COMPARTMENT_ID" \
  --instance-id "$INSTANCE_OCID" --query 'data[0]."public-ip"' --raw-output)

log "================================================================"
log "Stage A COMPLETE"
log "  instance OCID : $INSTANCE_OCID"
log "  public IP     : $PUBLIC_IP"
log "  region        : $REGION"
log "Next: Stage B via deploy-oc-proxy-oracle.sh:"
log "  ORACLE_SSH_HOST=$PUBLIC_IP \\"
log "  ORACLE_SSH_USER=ubuntu \\"
log "  ORACLE_SSH_KEY=~/.ssh/oracle_free_id_ed25519 \\"
log "  bash oc-proxy/deploy-oc-proxy-oracle.sh --install-coolify"
log "================================================================"
