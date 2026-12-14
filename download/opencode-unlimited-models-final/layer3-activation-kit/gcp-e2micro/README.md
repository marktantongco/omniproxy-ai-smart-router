# GCP e2-micro — the durable always-free VM (Layer P host #3)

The only option on the top-5 list that is a genuine full Linux VM with no
12-month clock, no sleep policy, and no request quota. Same dist repo as
Northflank/Render (byte-pinned `2a41370e`), zero porting, systemd
`Restart=always`, x86.

## Cost truth (verified 2026-12-13 against Google's pages)

| Item | Free? | Notes |
|---|---|---|
| e2-micro VM (1 instance, us-west1/central1/east1) | $0 | Always Free, non-preemptible, hourly-limited (one VM's worth) |
| 30 GB pd-standard boot disk | $0 | Always Free allowance |
| 1 GB NA egress/mo (excl. China/Australia) | $0 | ≈250k avg 4 KB API responses/mo |
| **In-use external IPv4** | **$0.005/h ≈ $3.65/mo** | 1 free hour/mo only (network-pricing page). Cloud NAT saves nothing: also $0.005/h per NAT IP + $0.045/GiB — a no-external-IP VM has NO outbound internet without NAT. |
| **Realistic total** | **~$3.65/mo** | Still the cheapest real VM anywhere. |

Security posture (the $3.65 buys nothing inbound): no inbound firewall rules at
all — SSH only via IAP (`35.235.240.0/20`), and the app is reachable only
through the outbound-only cloudflared tunnel. The public IP is pure egress.

## Prerequisites (user's part)

1. GCP project with billing enabled (card required; the charge above is the
   only expected one — alert setup in step 8 makes sure it stays that way).
2. `gcloud` CLI installed and `gcloud auth login` done.
3. Cloudflare account (free): Zero Trust dashboard → Networks → Tunnels →
   **Create a tunnel** → Cloudflared connector → name it `oc-proxy-e2micro` →
   **copy the tunnel token**.

## Steps

```bash
# 1. Env for the creation script
export PROJECT_ID=<your-project-id>
export TUNNEL_TOKEN=<token from CF dashboard>
export API_KEY=oc_sk_...            # same key as NF secret group oc-proxy-secrets
export ZONE=us-west1-a              # us-west1 | us-central1 | us-east1 only

# 2. Provision (idempotent — safe to re-run)
bash create-vm.sh

# 3. Watch the bootstrap finish
gcloud compute ssh oc-proxy --zone=$ZONE --tunnel-through-iap
journalctl -u oc-proxy -e           # expect "[oc-proxy bootstrap] local health OK"

# 4. Wire the tunnel hostname (Cloudflare dashboard, remote-managed tunnel):
#    Tunnels -> oc-proxy-e2micro -> Public Hostname ->
#      subdomain: oc-proxy  domain: <your zone>  service: HTTP http://localhost:7860
#    No custom domain on CF? Use the tunnel's trycloudflare-style *.cfargotunnel.com
#    hostname shown in the dashboard instead.
```

## 5. Validation gates (same contract as every Layer P deploy)

```bash
BASE=https://<tunnel-hostname>
curl $BASE/api/health               # 200 status:ok
curl $BASE/v1/models | head -c 400  # 200, *-free ids, keyless (RR18)
curl -i -X POST $BASE/v1/chat/completions -H 'Content-Type: application/json' \
  -d '{"model":"oc/muse-ember-1.1-free","messages":[{"role":"user","content":"hi"}]}'
# no key -> 401; with key -> 200 / 429 FreeUsageLimitError; never 403
# catalog rotates upstream (verified 2026-12-14: muse-spark retired) — pick any live *-free id from /v1/models,
# or just run: bash scripts/layer3-kit/run-gates.sh $BASE gcp   (auto-picks a live id, auto-resolves the key)
```

## 6. Billing alert (the $1-alarm analogue — do this day one)

```bash
BILLING_ACCT=$(gcloud billing projects describe $PROJECT_ID --format='value(billingAccountName)' | sed 's|billingAccounts/||')
gcloud beta billing budgets create \
  --billing-account="$BILLING_ACCT" \
  --display-name="oc-proxy-e2micro-leak-alarm" \
  --budget-amount=1USD \
  --threshold-rule=percent=0.5 --threshold-rule=percent=0.9 --threshold-rule=percent=1.0
```
(If `gcloud beta` is missing: console → Billing → Budgets & alerts → $1.)

Leak checklist it covers: a second VM (free tier is ONE e2-micro), a bigger or
SSD disk, >1 GB egress, a paid shape, extra static IPs.

## Caveats / maintenance

- Ubuntu 24.04's apt Node (18.x) meets oc-proxy's `>=18` engines line; zero npm
  deps. `sudo apt install -y nodejs git` refreshes it.
- US-only region: ~70–90 ms RTT from SG — irrelevant next to upstream model latency.
- e2-micro is burstable (2 shared vCPU burst). oc-proxy is bursty-benign.
- Deadlines set to 300000/330000 ms (HF-style generous values) via
  `/etc/oc-proxy.env` — edit there and `systemctl restart oc-proxy`.
- Never make this VM the only layer: GCP can change free-tier terms too; the
  escape-hatch decision order still applies.
