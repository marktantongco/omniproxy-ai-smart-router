#!/usr/bin/env bash
# e2-micro-oneshot.sh — one-shot VM.Standard.E2.1.Micro launch (interim x86 host,
# OR25 2026-12-12). Resolves the latest Ubuntu x86 image dynamically because the
# A1 script's IMAGE_OCID is aarch64 and MUST NOT be reused for a micro.
# Idempotent: reuses an existing "oc-proxy-micro" instance; one launch attempt
# per AD, OutOfHostCapacity exits 2 (micros are also capacity-scoped, but
# historically less scarce than A1 in ap-singapore-1).
set -uo pipefail

. /home/z/my-project/keys-local/oci-auth.env
COMPARTMENT_ID="${COMPARTMENT_ID:-$OCI_CLI_TENANCY}"
INSTANCE_NAME="oc-proxy-micro"
SUBNET_OCID="ocid1.subnet.oc1.ap-singapore-1.aaaaaaaaburxn74a73tfhqryvvizd7kzedafbhvdqtyi5njpw7vo2bjgrvbq"
PUBKEY="/home/z/my-project/download/opencode-unlimited-models-final/keys/oracle_free_id_ed25519.pub"

log() { echo "[$(date +%H:%M:%S)] $*"; }

command -v oci >/dev/null 2>&1 || {
  log "oci CLI missing — bootstrapping via pip"
  pip3 install --quiet oci-cli >/dev/null 2>&1 \
    || python3 -m pip install --quiet --user oci-cli >/dev/null 2>&1
  export PATH="$HOME/.local/bin:$PATH"
}
command -v oci >/dev/null 2>&1 || { echo "FATAL: oci CLI bootstrap failed"; exit 1; }

B64_KEY="/home/z/my-project/keys-local/oci-sign-rsa.b64"
if [ ! -r "${OCI_CLI_KEY_FILE:-}" ] && [ -r "$B64_KEY" ]; then
  OCI_CLI_KEY_FILE="/dev/shm/oci-sign-rsa-$(id -u).pem"
  base64 -d "$B64_KEY" > "$OCI_CLI_KEY_FILE"
  chmod 600 "$OCI_CLI_KEY_FILE"
  export OCI_CLI_KEY_FILE
  log "decoded signing key to tmpfs (OR18)"
fi
[ -n "${OCI_CLI_KEY_FILE:-}" ] && [ -r "$OCI_CLI_KEY_FILE" ] \
  || { echo "FATAL: signing key unavailable (OR18 flow)"; exit 1; }

IAM_CHK=$(oci iam user get --user-id "$OCI_CLI_USER" \
  --query 'data.id' --raw-output 2>&1) \
  || { echo "FATAL: signed IAM call failed:"; printf '%s\n' "$IAM_CHK" | sed -n '1,4p'; exit 1; }
log "auth verified via IAM"

EXISTING=$(oci compute instance list --compartment-id "$COMPARTMENT_ID" \
  --display-name "$INSTANCE_NAME" \
  --query "data[?\"lifecycle-state\"!='TERMINATED'] | [0].id" --raw-output 2>/dev/null || true)
if [ -n "$EXISTING" ] && [ "$EXISTING" != "None" ]; then
  log "reusing existing micro $EXISTING"
  INSTANCE_OCID="$EXISTING"
else
  ADS=$(oci iam availability-domain list --compartment-id "$COMPARTMENT_ID" \
        --query 'data[].name' --raw-output | tr -d '[]" ')
  [ -n "$ADS" ] || { echo "FATAL: no ADs"; exit 1; }
  log "ADs: $ADS (one-shot per AD)"

  INSTANCE_OCID=""
  for AD in $ADS; do
    IMG=$(oci compute image list --compartment-id "$COMPARTMENT_ID" \
      --operating-system "Canonical Ubuntu" --operating-system-version "24.04" \
      --shape "VM.Standard.E2.1.Micro" --sort-by TIMECREATED --sort-order DESC \
      --query 'data[0].id' --raw-output 2>/dev/null || true)
    if [ -z "${IMG:-}" ] || [ "$IMG" = "None" ]; then
      IMG=$(oci compute image list --compartment-id "$COMPARTMENT_ID" \
        --operating-system "Canonical Ubuntu" --operating-system-version "22.04" \
        --shape "VM.Standard.E2.1.Micro" --sort-by TIMECREATED --sort-order DESC \
        --query 'data[0].id' --raw-output 2>/dev/null || true)
    fi
    [ -n "${IMG:-}" ] && [ "$IMG" != "None" ] \
      || { echo "FATAL: no compatible Ubuntu x86 image for micro"; exit 1; }
    log "image: $IMG ($AD)"

    OUT=$(oci compute instance launch \
      --compartment-id "$COMPARTMENT_ID" \
      --availability-domain "$AD" \
      --shape "VM.Standard.E2.1.Micro" \
      --image-id "$IMG" \
      --subnet-id "$SUBNET_OCID" \
      --assign-public-ip true \
      --display-name "$INSTANCE_NAME" \
      --ssh-authorized-keys-file "$PUBKEY" 2>&1)
    ID=$(printf '%s' "$OUT" | python3 -c "
import json,sys,re
s=sys.stdin.read()
m=re.search(r'\{.*\}', s, re.S)
try:
    d=json.loads(m.group(0)) if m else {}
    print(d.get('data',{}).get('id',''))
except Exception:
    print()")
    if [ -n "$ID" ]; then
      log "LAUNCHED micro: $ID"
      INSTANCE_OCID="$ID"; break
    fi
    if printf '%s' "$OUT" | grep -qi "LimitExceeded"; then
      log "LimitExceeded — free micro quota already used or service limit"
      exit 4
    fi
    if printf '%s' "$OUT" | grep -q "TooManyRequests"; then
      log "429 tenant rate limit — one-shot policy: exiting (next run retries)"
      exit 6
    elif printf '%s' "$OUT" | grep -qi "out of host capacity"; then
      log "OutOfHostCapacity on micro in $AD — exiting 2"
      exit 2
    else
      log "UNEXPECTED ERROR:"; printf '%s\n' "$OUT"; exit 1
    fi
  done
  [ -n "$INSTANCE_OCID" ] || { echo "FATAL: no micro launch across ADs"; exit 2; }
fi

log "waiting for RUNNING (max 10 min)..."
STATE=""
for i in $(seq 1 60); do
  STATE=$(oci compute instance get --instance-id "$INSTANCE_OCID" \
    --query 'data."lifecycle-state"' --raw-output 2>/dev/null || echo "POLL_ERR")
  case "$STATE" in
    RUNNING) log "micro RUNNING after ~$((i*10))s"; break ;;
    FAILED|"TERMINATED") log "terminal state: $STATE"; exit 3 ;;
    POLL_ERR) log "poll $i: instance get failed (retrying)" ;;
    *) log "poll $i: $STATE" ;;
  esac
  sleep 10
done
[ "$STATE" = "RUNNING" ] || { echo "FATAL: not RUNNING (last: ${STATE:-unknown}) — rerun is idempotent"; exit 3; }

PUB=$(oci compute instance list-vnics --compartment-id "$COMPARTMENT_ID" \
  --instance-id "$INSTANCE_OCID" --query 'data[0]."public-ip"' --raw-output)
log "================================================"
log "Stage A-micro COMPLETE"
log "  instance OCID : $INSTANCE_OCID"
log "  public IP     : $PUB"
log "  ssh           : ubuntu@$PUB"
log "  note          : 1 GB RAM — add swap; Coolify NOT supported here"
log "================================================"
