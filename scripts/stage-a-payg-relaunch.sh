#!/usr/bin/env bash
# stage-a-payg-relaunch.sh — post-PAYG-upgrade relaunch wrapper (OR26, 2026-12-12).
# Decides the safe launch size from the tenancy's live A1 service limits
# (read-only probe, no launch side effects), exact-name matched (OR27):
#   PAYG detected  (standard-a1-core-count >= 4 AND standard-a1-memory-count >= 24)
#       -> OCPU=4 MEMORY_GB=24 (fits the paid-tenancy free allotment:
#        4x730=2920 <= 3000 OCPU-h, 24x730=17520 <= 18000 GB-h per month)
#   Always Free / detection failed (ground truth 2026-12-12: 2 cores / 12 GB)
#       -> OCPU=2 MEMORY_GB=12 (a 4/24 attempt here risks an over-limit
#        disabled instance — never force it on a free tenancy)
# Override after upgrading: FORCE_SIZE=1 OCPU=4 MEMORY_GB=24 ./stage-a-payg-relaunch.sh
# The wrapped stage-a-launch-retry.sh keeps OR23 cadence + OR24 small-first;
# note small-first halves the FIRST attempt only (1/12 then 4/24 on PAYG).
set -uo pipefail

. /home/z/my-project/keys-local/oci-auth.env
HERE="$(cd "$(dirname "$0")" && pwd)"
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

TEN="${OCI_CLI_TENANCY:?}"
if [ "${FORCE_SIZE:-0}" != "1" ]; then
  log "probing A1 service limit (read-only) to size the launch..."
  LIMIT_ROWS=$(oci limits value list --service-name compute \
    --compartment-id "$TEN" --all 2>/dev/null || true)
  read -r A1_CORE A1_MEM <<EOF
$(printf '%s' "$LIMIT_ROWS" | python3 -c "
import json,sys
core, mem = 0, 0
try:
    rows=json.load(sys.stdin).get('data',[])
    def exact(name):
        for r in rows:
            if (r.get('name') or '') == name:
                try: return int(r.get('value'))
                except Exception: return 0
        return 0
    # OR27: exact AD-scope limit names only. Substring matching misfired live
    # (2026-12-12): it matched standard-A2-core-count=8 (AmpereOne, different
    # shape) and falsely reported PAYG. Free-tenancy ground truth:
    # standard-a1-core-count=2, standard-a1-memory-count=12.
    core = exact('standard-a1-core-count')
    mem  = exact('standard-a1-memory-count')
except Exception:
    pass
print(core, mem)")
EOF
  if [ "${A1_CORE:-0}" -ge 4 ] && [ "${A1_MEM:-0}" -ge 24 ]; then
    log "A1 limits = ${A1_CORE} cores / ${A1_MEM} GB -> PAYG detected; sizing 4 OCPU / 24 GB"
    export OCPU="${OCPU:-4}" MEMORY_GB="${MEMORY_GB:-24}"
  else
    log "A1 limits = ${A1_CORE:-0} cores / ${A1_MEM:-0} GB -> Always Free (halved allowance) or detection failed; sizing 2 OCPU / 12 GB"
    log "ground truth 2026-12-12: standard-a1-core-count=2, standard-a1-memory-count=12"
    log "after the PAYG upgrade, if this still mis-detects, run:"
    log "  FORCE_SIZE=1 OCPU=4 MEMORY_GB=24 $0"
    export OCPU="${OCPU:-2}" MEMORY_GB="${MEMORY_GB:-12}"
  fi
fi

if [ "${DRY_RUN:-0}" = "1" ]; then
  log "DRY_RUN=1 — detection result above; no launch attempted"
  exit 0
fi

log "handing off to stage-a-launch-retry.sh (OCPU=${OCPU:-?} MEMORY_GB=${MEMORY_GB:-?})"
exec bash "$HERE/stage-a-launch-retry.sh"
