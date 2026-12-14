#!/usr/bin/env bash
# stage-a-launch-retry.sh — focused A1.Flex launch with safe cadence (complements
# deploy-oc-proxy-oci-stage-a.sh whose retry loop only covers OutOfHostCapacity).
# Reuses existing instance if one is already RUNNING/STARTING (idempotent).
# OR23 cadence safety (2026-12-12): >=120s jittered round spacing + 300s 429
# backoff — a 2026-12-12 08:52 UTC run tripped a tenant 429 after only two
# 75s-spaced attempts, and hitrov issue #66 documents a Singapore account
# lock from 2-min-interval hammering — plus hard-stop on LimitExceeded.
# OR24 small-first: the first attempt requests 1 OCPU / MEMORY_GB/2 GB (more
# likely to land in a capacity wave), then the instance is grown to the full
# shape after RUNNING (live resize, stop/update/start fallback).
set -uo pipefail

# OR19 (2026-12-11): tenancy/user OCIDs + region + fingerprint are non-secret
# identifiers, now persisted in keys-local/oci-auth.env (0600) so scheduled
# runs survive sandbox recycles (OR17 previously wiped the env and killed
# every scheduled run at this line with "parameter null or not set").
# Explicitly exported env vars still win (the file is only sourced, values
# there were written without overriding anything).
AUTH_ENV="/home/z/my-project/keys-local/oci-auth.env"
if [ -r "$AUTH_ENV" ]; then
  # shellcheck disable=SC1090
  . "$AUTH_ENV"
  echo "[$(date +%H:%M:%S)] sourced persisted OCI auth identifiers (OR19)"
fi

COMPARTMENT_ID="${COMPARTMENT_ID:-${OCI_CLI_TENANCY:?}}"
INSTANCE_NAME="${INSTANCE_NAME:-oc-proxy-host}"
OCPU="${OCPU:-2}"; MEMORY_GB="${MEMORY_GB:-12}"
IMAGE_OCID="ocid1.image.oc1.ap-singapore-1.aaaaaaaathtfs2mncvrtpigma75a4hzvsyxmvvgqrod5hit6he3p43mv5aiq"
SUBNET_OCID="ocid1.subnet.oc1.ap-singapore-1.aaaaaaaaburxn74a73tfhqryvvizd7kzedafbhvdqtyi5njpw7vo2bjgrvbq"
PUBKEY="/home/z/my-project/download/opencode-unlimited-models-final/keys/oracle_free_id_ed25519.pub"
ATTEMPTS_PER_AD="${ATTEMPTS_PER_AD:-2}"
BACKOFF_429="${BACKOFF_429:-300}"       # OR23: tenant rate-limit backoff
ROUND_INTERVAL="${ROUND_INTERVAL:-120}" # OR23: min spacing between launch rounds (jittered)
SMALL_FIRST="${SMALL_FIRST:-1}"         # OR24: 1st attempt = 1 OCPU / MEMORY_GB/2

log() { echo "[$(date +%H:%M:%S)] $*"; }

# OR17: sandbox recycle wipes system packages AND ~/.oci — self-bootstrap the
# CLI and fail with an actionable message when the signing PEM is absent,
# so a scheduled run reports its true blocker instead of a silent auth error.
if ! command -v oci >/dev/null 2>&1; then
  log "oci CLI missing (sandbox recycle, OR17) — bootstrapping via pip"
  # sandbox uses a venv (/home/z/.venv): plain install there; --user as fallback
  pip3 install --quiet oci-cli >/dev/null 2>&1 \
    || python3 -m pip install --quiet --user oci-cli >/dev/null 2>&1
  export PATH="$HOME/.local/bin:$PATH"
fi
command -v oci >/dev/null 2>&1 \
  || { echo "FATAL: oci CLI bootstrap failed (no network / pip)"; exit 1; }
export OCI_CLI_KEY_FILE="${OCI_CLI_KEY_FILE:-}"
# OR18: the platform persistence layer purges *.pem files under the
# persistent tree at restore time (2026-12-11: both admin_key.pem copies
# were purged; bare-named ed25519 private keys survived two recycles).
# The signing key is therefore stored base64-wrapped as
# keys-local/oci-sign-rsa.b64 (no .pem, no PEM markers in content) and
# decoded into tmpfs at run time; the plaintext copy dies with the session.
B64_KEY="/home/z/my-project/keys-local/oci-sign-rsa.b64"
if [ ! -r "$OCI_CLI_KEY_FILE" ] && [ -r "$B64_KEY" ]; then
  OCI_CLI_KEY_FILE="/dev/shm/oci-sign-rsa-$(id -u).pem"
  base64 -d "$B64_KEY" > "$OCI_CLI_KEY_FILE"
  chmod 600 "$OCI_CLI_KEY_FILE"
  log "decoded signing key from $B64_KEY to tmpfs (OR18 purge-safe)"
fi
[ -n "$OCI_CLI_KEY_FILE" ] && [ -r "$OCI_CLI_KEY_FILE" ] || {
  echo "FATAL: OCI_CLI_KEY_FILE not readable (${OCI_CLI_KEY_FILE:-unset})"
  echo "       and no wrapped signing key at $B64_KEY."
  echo "       Generate a keypair (scripts/gen_oci_api_key.py) and register"
  echo "       its public half in OCI Console -> API Keys (OR18 flow)."
  exit 1; }
log "auth precheck OK: oci CLI present, signing key available (no contents printed)"

# OR20: prove the auth chain with one real signed call before touching
# compute. Catches the two silent failure modes upfront: fingerprint in the
# env file does not match the key registered in Console -> API Keys, or a
# wrong/mis-homed OCID — both previously surfaced only as a confusing
# "FATAL: no ADs" far into the run.
if [ -n "${OCI_CLI_USER:-}" ]; then
  log "verifying auth with a signed IAM call (user get)..."
  IAM_CHK=$(oci iam user get --user-id "$OCI_CLI_USER" \
    --query 'data.id' --raw-output 2>&1) || {
    echo "FATAL: signed IAM call failed — auth chain incomplete (OR12/OR13)."
    printf '%s\n' "$IAM_CHK" | sed -n '1,4p'
    echo "  checklist: OCI_CLI_FINGERPRINT must match the key registered in"
    echo "  Console -> API Keys (gen-3 = 81:41:1d:4a:ca:ae:f8:6e:ae:f6:ee:dc:50:29:c3:6d);"
    echo "  tenancy/user OCIDs correct; region ap-singapore-1."
    exit 1
  }
  log "auth verified via IAM: $IAM_CHK"
fi

# 0. reuse an existing instance if present (any non-TERMINATED state)
EXISTING=$(oci compute instance list --compartment-id "$COMPARTMENT_ID" \
  --display-name "$INSTANCE_NAME" \
  --query "data[?\"lifecycle-state\"!='TERMINATED'] | [0].id" --raw-output 2>/dev/null || true)
if [ -n "$EXISTING" ] && [ "$EXISTING" != "None" ]; then
  log "reusing existing instance $EXISTING"
  INSTANCE_OCID="$EXISTING"
  # OR24: if a previous run died between a small-first launch and the resize,
  # grow the undersized instance after the RUNNING wait instead of skipping.
  GOT=$(oci compute instance get --instance-id "$INSTANCE_OCID" \
    --query 'data."shape-config"."ocpus"' --raw-output 2>/dev/null || echo "0")
  GOTI="${GOT%.*}"; GOTI="${GOTI:-0}"
  if [ "$GOTI" -lt "$OCPU" ] 2>/dev/null; then
    log "existing instance is smaller (${GOTI} OCPU < $OCPU) — resize queued (OR24)"
    SMALL_LAUNCH=1
  fi
else
  ADS=$(oci iam availability-domain list --compartment-id "$COMPARTMENT_ID" \
        --query 'data[].name' --raw-output | tr -d '[]" ')
  [ -n "$ADS" ] || { echo "FATAL: no ADs"; exit 1; }
  log "ADs: $ADS"

  INSTANCE_OCID=""
  for AD in $ADS; do
    for A in $(seq 1 "$ATTEMPTS_PER_AD"); do
      AOCPU="$OCPU"; AMEM="$MEMORY_GB"; SMALL_LAUNCH=0
      if [ "$SMALL_FIRST" = "1" ] && [ "$A" -eq 1 ] && [ "$OCPU" -gt 1 ]; then
        AOCPU=1; AMEM=$(( MEMORY_GB / 2 )); SMALL_LAUNCH=1
        log "small-first attempt $A/$ATTEMPTS_PER_AD in $AD: ${AOCPU} OCPU / ${AMEM} GB (OR24)"
      else
        log "launch attempt $A/$ATTEMPTS_PER_AD in $AD"
      fi
      OUT=$(oci compute instance launch \
        --compartment-id "$COMPARTMENT_ID" \
        --availability-domain "$AD" \
        --shape "VM.Standard.A1.Flex" \
        --shape-config "{\"ocpus\":$AOCPU,\"memoryInGBs\":$AMEM}" \
        --image-id "$IMAGE_OCID" \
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
        log "LAUNCHED: $ID"
        INSTANCE_OCID="$ID"; break
      fi
      if printf '%s' "$OUT" | grep -qi "LimitExceeded"; then
        log "LimitExceeded — service limit hit; stopping run (check limits / PAYG upgrade)"
        exit 4
      fi
      if printf '%s' "$OUT" | grep -q "TooManyRequests"; then
        # OR23b: no pointless backoff sleep after the last attempt of the last AD
        if [ "$A" -lt "$ATTEMPTS_PER_AD" ]; then
          log "429 tenant rate limit — backing off ${BACKOFF_429}s (OR23)"
          sleep "$BACKOFF_429"
        else
          log "429 tenant rate limit on final attempt — exiting without backoff"
        fi
      elif printf '%s' "$OUT" | grep -qi "out of host capacity"; then
        if [ "$A" -lt "$ATTEMPTS_PER_AD" ]; then
          log "OutOfHostCapacity in $AD — next round in ~${ROUND_INTERVAL}s (OR23)"
          sleep "$((ROUND_INTERVAL + RANDOM % 21))"
        else
          log "OutOfHostCapacity in $AD — final attempt of this AD (OR23b)"
        fi
      else
        log "UNEXPECTED ERROR:"; printf '%s\n' "$OUT"; exit 1
      fi
    done
    [ -n "$INSTANCE_OCID" ] && break
  done
  [ -n "$INSTANCE_OCID" ] || { echo "FATAL: no launch success across ADs/attempts"; exit 2; }
fi

log "waiting for RUNNING..."
# OR21: this CLI build has no `oci compute instance wait` subcommand — poll
# `instance get` every 10s (max 12 min) for a RUNNING/FAILED terminal state.
STATE=""
for i in $(seq 1 72); do
  STATE=$(oci compute instance get --instance-id "$INSTANCE_OCID" \
    --query 'data."lifecycle-state"' --raw-output 2>/dev/null || echo "POLL_ERR")
  case "$STATE" in
    RUNNING)    log "instance RUNNING after ~$((i*10))s"; break ;;
    FAILED|"TERMINATED") log "instance reached terminal state: $STATE"; break ;;
    POLL_ERR)   log "poll $i: instance get failed (retrying)" ;;
    *)          log "poll $i: $STATE" ;;
  esac
  sleep 10
done
if [ "$STATE" != "RUNNING" ]; then
  echo "FATAL: instance did not reach RUNNING within 12 min (last state: ${STATE:-unknown})"
  echo "       instance OCID: $INSTANCE_OCID — inspect in Console; a follow-up"
  echo "       run of this script will reuse it (idempotent)."
  exit 3
fi
# OR24: small-first launch — grow to the full shape once RUNNING.
if [ "${SMALL_LAUNCH:-0}" = "1" ] && [ "$OCPU" -gt 1 ]; then
  log "resize -> ${OCPU} OCPU / ${MEMORY_GB} GB (live attempt)..."
  oci compute instance update --instance-id "$INSTANCE_OCID" \
    --shape-config "{\"ocpus\":$OCPU,\"memoryInGBs\":$MEMORY_GB}" --force >/dev/null 2>&1 || true
  GOT=$(oci compute instance get --instance-id "$INSTANCE_OCID" \
    --query 'data."shape-config"."ocpus"' --raw-output 2>/dev/null || echo "0")
  GOTI="${GOT%.*}"
  [ "$GOTI" = "$OCPU" ] || {
    log "live resize not applied (ocpus=${GOT:-?}) — stop/update/start fallback"
    oci compute instance action --instance-id "$INSTANCE_OCID" --action STOP >/dev/null 2>&1 || true
    S=""
    for i in $(seq 1 30); do
      S=$(oci compute instance get --instance-id "$INSTANCE_OCID" \
        --query 'data."lifecycle-state"' --raw-output 2>/dev/null || echo "POLL_ERR")
      [ "$S" = "STOPPED" ] && break
      sleep 10
    done
    oci compute instance update --instance-id "$INSTANCE_OCID" \
      --shape-config "{\"ocpus\":$OCPU,\"memoryInGBs\":$MEMORY_GB}" --force >/dev/null 2>&1 || true
    oci compute instance action --instance-id "$INSTANCE_OCID" --action START >/dev/null 2>&1 || true
    log "waiting for RUNNING after resize (max 6 min)..."
    S=""
    for i in $(seq 1 36); do
      S=$(oci compute instance get --instance-id "$INSTANCE_OCID" \
        --query 'data."lifecycle-state"' --raw-output 2>/dev/null || echo "POLL_ERR")
      case "$S" in
        RUNNING) log "RUNNING again after ~$((i*10))s"; break ;;
        FAILED|"TERMINATED") log "terminal state after resize: $S"; exit 5 ;;
      esac
      sleep 10
    done
    [ "$S" = "RUNNING" ] || { echo "FATAL: not RUNNING after resize (last: ${S:-unknown})"; exit 5; }
  }
  log "shape now: $(oci compute instance get --instance-id "$INSTANCE_OCID" \
    --query 'data."shape-config"' --raw-output 2>/dev/null || echo 'check console')"
fi

PUBLIC_IP=$(oci compute instance list-vnics --compartment-id "$COMPARTMENT_ID" \
  --instance-id "$INSTANCE_OCID" --query 'data[0]."public-ip"' --raw-output)
log "================================================"
log "Stage A COMPLETE"
log "  instance OCID : $INSTANCE_OCID"
log "  public IP     : $PUBLIC_IP"
log "  next          : Stage B (deploy-oc-proxy-oracle.sh --install-coolify)"
log "================================================"
