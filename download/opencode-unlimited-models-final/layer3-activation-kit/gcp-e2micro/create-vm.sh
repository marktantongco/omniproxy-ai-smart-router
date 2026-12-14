#!/usr/bin/env bash
# create-vm.sh — provision the GCP e2-micro always-free VM for oc-proxy (Layer P).
# Runs on the USER'S machine (needs gcloud + an authed account). The VM bootstraps
# itself via the embedded startup.sh: Node + oc-proxy (systemd) + cloudflared tunnel.
#
# Required env:
#   PROJECT_ID    GCP project with billing enabled (always-free applies within limits)
#   TUNNEL_TOKEN  Cloudflare Zero Trust -> Tunnels -> Create tunnel -> copy token
#                 (remote-managed tunnel; outbound-only, no inbound firewall needed)
#   API_KEY       GATEWAY_API_KEY value for oc-proxy (same key as NF/Render)
# Optional env:
#   ZONE (default us-west1-a), VM_NAME (default oc-proxy), REGION derived
#
# Cost truth (verified 2026-12-13): VM $0, 30 GB pd-standard $0, 1 GB NA egress $0,
# in-use external IPv4 $0.005/h ~= $3.65/mo (1 free hour/mo only; Cloud NAT saves
# nothing: also $0.005/h per NAT IP + $0.045/GiB). Budget: ~$3.65/mo fixed.
set -euo pipefail

PROJECT_ID="${PROJECT_ID:?export PROJECT_ID=...}"
TUNNEL_TOKEN="${TUNNEL_TOKEN:?export TUNNEL_TOKEN=...}"
API_KEY="${API_KEY:?export API_KEY=oc_sk_...}"
ZONE="${ZONE:-us-west1-a}"
VM_NAME="${VM_NAME:-oc-proxy}"
TAG="oc-proxy-vm"
HERE="$(cd "$(dirname "$0")" && pwd)"

gcloud config set project "$PROJECT_ID"

# 1) SSH only via Identity-Aware Proxy (no direct 22 from the internet).
gcloud compute firewall-rules create "allow-iap-ssh-${VM_NAME}" \
  --direction=INGRESS --action=ALLOW --rules=tcp:22 \
  --source-ranges=35.235.240.0/20 --target-tags="$TAG" 2>/dev/null \
  && echo "[ok] IAP SSH firewall rule created" \
  || echo "[skip] firewall rule already exists"

# 2) The VM itself. Always-free constraints: 1 non-preemptible e2-micro,
#    30 GB standard disk, US region (us-west1/us-central1/us-east1).
if gcloud compute instances describe "$VM_NAME" --zone="$ZONE" >/dev/null 2>&1; then
  echo "[skip] instance $VM_NAME already exists"
else
  gcloud compute instances create "$VM_NAME" \
    --zone="$ZONE" \
    --machine-type=e2-micro \
    --image-family=ubuntu-2404-lts \
    --image-project=ubuntu-os-cloud \
    --boot-disk-size=30GB \
    --boot-disk-type=pd-standard \
    --tags="$TAG" \
    --metadata-from-file startup-script="${HERE}/startup.sh" \
    --metadata="oc-proxy-tunnel-token=${TUNNEL_TOKEN},oc-proxy-api-key=${API_KEY},SOFT_DEADLINE_MS=300000,ABSOLUTE_DEADLINE_MS=330000"
  echo "[ok] instance created (first boot takes ~2-3 min to bootstrap)"
fi

# 3) Hygiene: if this project is dedicated to this VM, close the network-wide
#    default SSH rule so ONLY IAP SSH reaches it:
#     gcloud compute firewall-rules delete default-allow-ssh
#    (commented on purpose — confirm the project has no other VMs first.)

# 4) SSH into it (IAP tunnel, no external inbound):
echo
echo "Next:"
echo "  gcloud compute ssh ${VM_NAME} --zone=${ZONE} --tunnel-through-iap"
echo "  journalctl -u oc-proxy -f        # watch the bootstrap result"
echo "Then configure the tunnel public hostname in the Cloudflare dashboard:"
echo "  service HTTP  URL http://localhost:7860  (see README.md step 6)"
