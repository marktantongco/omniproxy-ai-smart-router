# PAYG Upgrade Walkthrough — ap-singapore-1 tenancy (structural fix)

**Status:** PRE-EXECUTION GUIDE · **Date:** 2026-12-12
**Context:** A1.Flex 2/12 and E2.1.Micro both `OutOfHostCapacity` in ap-singapore-1 (see `a1-capacity-ap-singapore-1-workaround-research.md`). Upgrading the Always Free tenancy to Pay As You Go is the only lever that changes which capacity pool answers the launch request — and it restores the larger free A1 allotment.

## Why upgrade (evidence recap)

1. **Official remedy, verbatim from Oracle docs:** after an "out of host capacity" error Oracle itself recommends: "choose to upgrade your account to Pay as You Go… Remember that Oracle doesn't charge for Always Free resources after you upgrade, and will only charge you for usage above the Always Free limits."
2. **Free allotment doubles back to 4 OCPU / 24 GB:** the price list grants each paid tenancy the first **3,000 OCPU-h + 18,000 GB-h per month free** for Ampere A1. Verified math: 4 OCPU × 730 h = 2,920 ≤ 3,000 and 24 GB × 730 h = 17,520 ≤ 18,000 — a full-size instance running 24/7 bills **$0**.
3. **Different capacity pools:** FAQ — "Pay As You Go accounts are subject to different capacity limits than Always Free accounts." Community consensus (hitrov README, oracle-snatch, HN 2026 threads): PAYG tenancies land A1 launches far more readily; not officially guaranteed, but universally reported.
4. **Unlocks My Oracle Support SRs** — the only official human path for capacity/service-limit requests (Always Free accounts are explicitly ineligible).

## Before you start (know the rules)

- **Card:** credit card or credit-functioning debit card. **Rejected:** PIN-debit, virtual, single-use, prepaid cards. Upgrade performs a **~$100 temporary authorization, reversed** after validation (signup used $1; docs: `changingpaymentmethod.htm`).
- **No minimum spend, no prepayment** (FAQ). You pay only for usage above free limits — keep the tripwire from §4.
- **No downgrade back to Always Free.** This is one-way; free resources continue uninterrupted.
- **Trial credits survive** an early upgrade until the original trial end date (FAQ).
- **Idle-reclaim still applies** to Always Free A1 instances (7-day window, <20% 95th-percentile CPU/net/memory) — once you get the VM, keep measurable load.

## Console steps (S1–S6)

**S1. Sign in** at `cloud.oracle.com` → tenancy home region **ap-singapore-1**. (Console labels drift; the wizard is discoverable from either entry point below.)

**S2. Open the upgrade flow:** top-right **Profile icon → Tenancy**, then **Billing & Cost Management → Upgrade and Manage Payment**; on Free Tier accounts an **"Upgrade to Paid Account"** banner also appears on the landing page. Follow the wizard.

**S3. Add the payment method:** enter the card, review the plan (PAYG), submit. Expect the temporary auth hold; no charge. Do not close the wizard before the confirmation screen.

**S4. Confirm the tenancy converted:** the Console badge changes from "Free Tier" to **Pay As You Go**; the upgrade page shows the payment method on file. IAM/compute access is unchanged — no need to regenerate API keys (the existing fingerprint `81:41:…:c3:6d` registration stays valid).

**S5. Verify service limits:** **Governance & Administration → Limits, Quotas and Usage** → scope to the compartment → service **Compute** → check the `VM.Standard.A1.Flex` limit row for ap-singapore-1 (PAYG default ≈ 16 OCPUs; verify the row in your console).

**S6. Set the budget tripwire immediately:** **Billing & Cost Management → Budgets → Create Budget** → amount **$1**, alert rule at 50% and 100% of forecast → email notification. This is what makes the tenancy "$0-forever unless I approve it."

## After upgrade — relaunch at full size

Preferred (auto-detects the upgrade, OR26/OR27): the limits probe matches exact limit names — free tenancy shows `standard-a1-core-count=2 / standard-a1-memory-count=12` (confirmed live 2026-12-12), so it stays at 2/12 until PAYG flips them to >=4/24, then it auto-sizes 4/24:

```bash
cd /home/z/my-project/scripts
LOG="stage-a-payg-$(date +%H%M%S).log"
(setsid nohup bash stage-a-payg-relaunch.sh > "$LOG" 2>&1 &)
echo "/home/z/my-project/scripts/$LOG" > .stage-a-latest-log
tail -f "$LOG"        # verify the 'PAYG detected; sizing 4 OCPU / 24 GB' line
```

Manual override (if detection misfires): `FORCE_SIZE=1 OCPU=4 MEMORY_GB=24 bash stage-a-payg-relaunch.sh`, or the raw one-liner `env OCPU=4 MEMORY_GB=24 setsid nohup bash stage-a-launch-retry.sh > "$LOG" 2>&1 &`. Verified against the free-hours math above: 4/24 running 24/7 stays inside 3,000/18,000 at $0. The small-first mode still applies (first attempt 1/12, then the full shape). Keep exactly **one** A1 instance; a second one exceeds the free hours.

## If it is still dry for several days on PAYG

File a **My Oracle Support SR** (now available on PAYG): `support.oracle.com` → Service Requests → Create → category **Compute → Capacity**, include tenancy OCID, region ap-singapore-1, AD `AP-SINGAPORE-1-AD-1`, shape `VM.Standard.A1.Flex`, the error string `Out of host capacity`, and the count of failed launch attempts (attach recent `scripts/stage-a-*.log` tails as evidence). Also usable for a service-limit increase if you ever need more than the default PAYG A1 quota.

## What can start billing on PAYG (tripwire list)

Only usage **above** the Always Free limits meters. The realistic leaks, each visible in the Cost Estimator before you touch it: a second A1 instance or a shape above 4/24; block volume beyond the 200 GB total or backups beyond 5; outbound traffic beyond 10 TB/mo; any paid-only shape (E4/E5/E6.Flex, A2/A4.Flex, preemptible); OKE Enhanced clusters (Basic is free). With the $1 budget alert set, any of these pages you within the hour. Re-check the budget's email rule fires by test-toggling it once after creation.

## Post-upgrade shape fallback discovered live (2026-12-12)

The limits dump shows this tenancy already carries nonzero **A2.Flex (AmpereOne) limits** — `standard-a2-core-count=8`, `standard-a2-memory-count=96` — while every other paid shape is 0. A2 is **not** free-tier eligible (it will bill from the first minute, on PAYG only), but it is a meaningful post-upgrade fallback: AmpereOne is a newer hardware fleet and may have different capacity pools than the saturated A1 fleet in Singapore. Only consider it if A1 stays dry for a long stretch on PAYG **and** you accept ~list price (A2 is priced above A1; check the Singapore price list / Cost Estimator first, keep the $1 budget alert as the tripwire).
