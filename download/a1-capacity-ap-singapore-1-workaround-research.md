# A1 capacity unavailable in ap-singapore-1 — workaround & alternative research

- **Date:** 2026-12-12 · Method: 4 parallel deep-research tracks (official Oracle channels / community grabber tooling / in-OCI alternatives / off-OCI alternatives) + live API ground truth from the scheduled Stage A retry run.
- **Local ground truth (2026-12-12 08:52 UTC):** scheduled run `scripts/stage-a-cron-084732.log` → auth OK, ADs enumerated = **`rCrd:AP-SINGAPORE-1-AD-1` only (1 AD)**, attempt 1 = `OutOfHostCapacity`, attempt 2 = `429 TooManyRequests` (tenant rate limit) after only 75 s → `FATAL: no launch success across ADs/attempts`. **Capacity is still unavailable today.**
- **Target workload:** always-on Linux host for oc-proxy (+ optionally Coolify/Docker), public IP, inbound ports, ~2 OCPU / 12 GB.

---

## TL;DR decision table

| # | Option | Cost | Effort | Solves it? | Confidence |
|---|--------|------|--------|-----------|------------|
| 1 | **Upgrade tenancy to Pay As You Go** (keep free resources) | $0 within limits (card required, no minimum spend) | ~10 min console | Best single lever: paid capacity pools + 4 OCPU/24 GB free A1 allotment + SR support access | High (official docs) |
| 2 | **Tune the retry loop** (≥120 s jittered rounds, 300 s 429 backoff, stop on LimitExceeded, small-first shape) | $0 | 20 min script edit | Grabs capacity when waves appear; also reduces account-lock risk | Medium-High (community) |
| 3 | **Interim fallback: VM.Standard.E2.1.Micro** (x86, free) | $0 | 1 launch attempt | Runs lean oc-proxy now; **not** Coolify-able (needs 2 GB RAM) | Medium |
| 4 | **PAYG SR to Oracle** (after upgrade) | $0 | 1 ticket | Official human path for capacity/service limits | High (documented), slow |
| 5 | **Off-OCI escape hatch**: OVH VPS Singapore ($4.54–8.50/mo), ClawCloud Run SG, Azure B2pts v2 ARM (12-mo free), Fly.io SIN | $0–9/mo | 1-2 h deploy | Guaranteed capacity, different provider | High (vendor pages) |

**What does NOT work (verified):** region hopping with this tenancy (Always Free compute is home-region-only; free/PAYG tenancies are limited to 1 subscribed region), capacity reservations (Free Tier excluded), preemptible/spot A1 (paid feature, not a free-tier fix), a new "second free" tenancy (violates Oracle one-free-account-per-person), migrating to ap-singapore-2 "Singapore West" (new accounts only; home region is immutable), image choice (Ubuntu vs Oracle Linux — irrelevant to capacity), console wizard (same `LaunchInstance` API as our script).

---

## 1. Why ap-singapore-1 is stuck (official facts)

1. **One AD only.** ap-singapore-1 has exactly 1 availability domain — confirmed by both Oracle's regions doc and our own live IAM call today. "Try another AD" (Oracle's standard advice) is moot here; retry timing is the only in-region lever.
2. **Home-region wall.** "You must create the Always Free compute instances in your home region" and "Trial, free tier, and pay-as-you-go tenancies are limited to one subscribed region." Our tenancy is homed in ap-singapore-1, so known-good A1 regions (KL, Jakarta, Osaka…) are unreachable without a new account — which ToS forbids.
3. **2026 free-tier halving.** Always Free A1 is now 1,500 OCPU-h + 9,000 GB-h per month ≡ 2 OCPU / 12 GB continuous (was 4/24). Less free capacity per tenancy ⇒ more contention. Our script's 2/12 config matches the current allowance.
4. **Free tier has no support path.** "Support requests are available to paid accounts only… Free Tier accounts aren't eligible for Oracle Support." Only Chat + Cloud Customer Connect. No capacity SR, no service-limit increase without upgrading.
5. **Oracle's own stance:** the "out of host capacity" error "indicates a temporary lack of Always Free shapes in your home region… it might take several days… Availability to Free Tier is subject to capacity limits." Oracle officially reclaims idle A1 instances (<20% 95th-percentile CPU/net/mem over 7 days) — an implicit acknowledgment of scarcity, and a reminder to keep measurable load once we get a VM.

## 2. Workaround options, ranked

### A. Official levers (high confidence, documented)

**A1. Upgrade to Pay As You Go — the single most recommended action (official + all community sources).**
- Oracle docs: "choose to upgrade your account to Pay as You Go… gives you access to more types of Compute resources. Remember that Oracle doesn't charge for Always Free resources after you upgrade."
- FAQ: PAYG accounts have **different capacity limits** than Always Free; "no minimums and no prepayment"; no downgrade path; trial credits survive an early upgrade.
- Price list: **each paid tenancy gets the first 3,000 OCPU-h + 18,000 GB-h per month free for Ampere A1** — i.e. PAYG **doubles** the free allotment back to 4 OCPU / 24 GB continuous. HN threads (2026) confirm PAYG users "never reached the paying threshold."
- If A1 still doesn't launch on PAYG: a tiny VM costs real money (A1 ≈ $0.01/OCPU-h + $0.0015/GB-h ⇒ 2 OCPU/12 GB ≈ **$28/mo**), so a budget alert at $1 is mandatory after upgrading.
- Card mechanics: credit card at upgrade ($100 auth, reversed); no PIN-debit/virtual/prepaid cards.

**A2. PAYG unlocks My Oracle Support SRs** — the only official way to get Oracle humans involved (service-limit increase / capacity request). Not available to pure Always Free.

**A3. Trial credits ($300/30 days) do NOT bypass capacity** — trial A1 launches are explicitly "subject to capacity limits" too; trial mainly buys other shapes (E4.Flex etc.) temporarily.

### B. Community acquisition tactics (medium-high confidence)

Error taxonomy observed live today: `Out of host capacity` (500 InternalError body — no stock), `429 TooManyRequests` (tenant rate limit — we tripped it after just 2 attempts at 75 s spacing!), `LimitExceeded` (service limit — hard stop). A documented Singapore precedent of hammering at 2-min intervals for 3-4 days ending in `NotAuthorizedOrNotFound` + **account lock** makes cadence tuning a safety issue, not just an optimization.

Tactics ranked by evidence × practicality:
1. **Wider, jittered intervals:** ≥120 s between rounds, 300 s+ backoff on 429, hard-stop on `LimitExceeded`. (oracle-snatch: 120 s / 300 s; Rafboul1: 90–120 s with 60→120→240→600 s escalation.)
2. **Small-first launch:** request **1 OCPU / 6 GB** (or 1/1), then resize to 2/12 after success (instance `update --shape-config`, offline). Multiple tools default to this; resize-after-launch is generally reported to succeed. Our script already parameterizes `OCPU`/`MEMORY_GB`, so this is a wrapper run away.
3. **24/7 coverage beats timing games.** No verified magic window; capacity arrives "in small, irregular waves, often at night," clustering **after Oracle outages/maintenance**. Persistence matters: days-to-weeks is normal in hot regions (4/24 grabs in Tokyo Oct 2026; a user in Ashburn reported 1.5 months).
4. **Capacity-report pre-check:** `GetComputeCapacityReport` API + console feature; poll it every Nth round and only fire launches when it advertises A1 (it can lag reality — keep the periodic blind attempt anyway).
5. **Idempotent retry tokens:** Rust tool `oci-arm-catcher` resends with `opc-retry-token` to avoid duplicate VMs on lost responses.

### C. In-OCI fallbacks (same tenancy, $0)

- **2 × VM.Standard.E2.1.Micro** (AMD, 1/8 OCPU, 1 GB RAM each) are separately Always Free and historically less scarce than A1. Docker runs but is cramped (use swap); **Coolify's minimum is 2 CPU / 2 GB — E2.1.Micro fails it.** Verdict: viable interim oc-proxy host (lean Node build), not a Coolify host.
- **OKE Basic cluster:** control plane is free, but worker nodes would be… A1 capacity. Doesn't bypass the problem.
- **Other shapes:** E4/E5/E6.Flex, A2/A4.Flex are paid-only; "A3.Flex" does not exist in OCI's shape list. Extended-memory Flex options are not free-tier eligible.

### D. Off-OCI alternatives (what's available beyond OCI)

| Provider | Offer | Specs | SG/Asia? | Notes | Confidence |
|---|---|---|---|---|---|
| **OVHcloud VPS** | VPS-1 $4.54 / VPS-2 $8.50 / VPS-3 $12.32 per mo | 2/4 · 4/8 · 6/12 GB, x86 | **Singapore listed** | APAC bandwidth quota 500 GB–3 TB/mo; ports OK, no sleep | High (vendor page) |
| **Hetzner CAX (ARM)** | CAX11 €5.99 / CAX21 €10.49 / CAX31 €20.99 | 2/4 · 4/8 · 8/16 GB | EU only; SG has only CPX (2 vCPU ≈ €15.99) | Prices +31% since Jun 2026; 20 TB traffic | High |
| **Netcup ARM** | VPS 1000 ARM G12.5 ≈ €9.85–13.51/mo | 4 vCore/8 GB/128 GB NVMe | EU (Nuremberg/Vienna); SG x86 ≈ €25.73 | Contract terms lock-in | High |
| **Azure free account** | 750 h/mo **B2pts v2 (ARM)** + B1s for 12 months + $200 credit | 2 vCPU burstable | Region choice incl. Asia | The 12-month sunset is the catch; card required | High |
| **ClawCloud Run** | $5/mo credits, tied to GitHub account ≥180 d | Container PaaS | **Singapore region** | Needs periodic login (keep-alive repos exist for exactly this) | Medium |
| **Fly.io** | $5/mo usage free with card; smallest machine $2.19/mo | 256 MB–small boxes | SIN region | Free allowances ended Oct 2024; fine for Node proxy, not Docker-heavy | High |
| **Koyeb** | 1 free instance | 512 MB | FRA/WAS only | Scale-to-zero, not a true VM | High |
| **GCP free tier** | e2-micro still free-forever | 1 GB | **US regions only** | No Asia | High |
| **AWS free tier (new)** | Credits model now; account closes at 6 months | — | — | Not a long-term host | High |
| Already in stack | Render + Northflank free layers (runbooks exist) | — | — | Remain the documented Layer-P fallbacks | Project-verified |

Community consensus (HN 2026): displaced OCI users mostly go **Hetzner, RackNerd (US-only), OVH**, or PAYG-upgrade in place.

## 3. Open-source grabber tooling (for reference / hardening our loop)

| Tool | Stars / activity | Strategy worth borrowing |
|---|---|---|
| hitrov/oci-arm-host-capacity | 1307★, canonical (dormant 2024) | ListInstances quota pre-check before LaunchInstance; GitHub-Actions cron (warns: ToS-gray) |
| lucasforster1108-boop/oracle-snatch | 243★, 2026-11 | 120 s rounds, 300 s 429 backoff, hard-stop on LimitExceeded |
| deeplabua/oci-arm-catcher | 101★, 2026-11, Rust | `opc-retry-token` idempotent resend, 5-min default, AD rotation |
| Rafboul1/Oracle_Grabber | 25★ | **1 OCPU/6 GB start**, fault-domain rotation, escalating 429 backoff |
| NhatBunnn/oracle-vps-bot | 14★, 2026-12 | GUI sniper explicitly configured for ap-singapore-1 2/12 |
| filipbob / Olygo | small, 2026-11 | Capacity-report pre-check before launching |

Realistic expectation: success rates are measured in **days-to-weeks of continuous polling** in hot regions; our scheduled loop is the right shape, it just needs the safety/cadence tuning above and (ideally) the PAYG upgrade behind it.

## 4. Recommended action plan (ordered)

1. **Today (free):** tune `stage-a-launch-retry.sh` cadence — `BACKOFF=300` on 429, ≥120 s jittered round spacing (patch: sleep between rounds, not only between ADs), keep `LimitExceeded` → hard stop. Rationale: today's run tripped a tenant 429 after only two attempts at 75 s; the account-lock precedent is documented.
2. **Today (free):** run one small-first pass: `OCPU=1 MEMORY_GB=6 ./stage-a-launch-retry.sh`; on success, resize to 2/12 (`oci compute instance update --shape-config '{"ocpus":2,"memoryInGBs":12}'` … stop instance first). Script already takes `OCPU`/`MEMORY_GB` from env.
3. **Today (free):** attempt one **E2.1.Micro** launch as interim oc-proxy host so Stage B isn't blocked while A1 hunting continues (lean proxy only — no Coolify).
4. **This week (structural fix):** **upgrade to PAYG** in Console → Billing & Cost Management → Upgrade and Manage Payment. Card auth $100 reversed; no minimum spend; free A1 allotment restored to 4 OCPU/24 GB; paid capacity pools + SR access unlocked. **Immediately set a budget alert at $1.**
5. **After upgrade, if still `OutOfHostCapacity` for several days:** file a **My Oracle Support SR** (service limit / capacity request) — now possible on PAYG.
6. **Escape hatch (only if all of the above stall):** OVH **Singapore** VPS-1/2 ($4.54–8.50/mo) as a like-for-like VM, or ClawCloud Run SG / Azure B2pts v2 for free-credit paths; Render/Northflank runbooks remain the documented PaaS fallback. Estimated effort per option ≤ 2 h using existing deploy scripts.

## 5. Sources (pages actually opened during this research)

- Oracle Always Free Resources: `docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm`
- Oracle Free Tier FAQ: `oracle.com/cloud/free/faq/` · Price list: `oracle.com/sg/cloud/price-list/`
- OCI regions & ADs: `docs.oracle.com/en-us/iaas/Content/General/Concepts/regions.htm` · Service limits: `.../servicelimits.htm`
- Compute shapes: `docs.oracle.com/en-us/iaas/Content/Compute/References/computeshapes.htm` · Preemptible: `.../preemptible.htm` · Capacity reservations: `.../reserve-capacity.htm`
- Support eligibility: `docs.oracle.com/en-us/iaas/Content/GSG/Tasks/contactingsupport.htm` · API errors: `.../API/References/apierrors.htm`
- Payment methods: `docs.oracle.com/en-us/iaas/Content/Billing/Tasks/changingpaymentmethod.htm`
- Coolify install requirements: `coolify.io/docs/installation`
- Hetzner: `hetzner.com/cloud-singapore` · Netcup: `netcup.com/en/server/arm-server`, `/en/server/vps` · OVH: `ovhcloud.com/en/vps` · Fly: `fly.io/docs/about/pricing` · Koyeb: `koyeb.com/pricing` · Azure: `azure.microsoft.com/en-us/pricing/purchase-options/azure-account` · AWS: `aws.amazon.com/free` · GCP: `cloud.google.com/free`
- Grabbers: `github.com/hitrov/oci-arm-host-capacity`, `github.com/lucasforster1108-boop/oracle-snatch`, `github.com/deeplabua/oci-arm-catcher`, `github.com/Rafboul1/Oracle_Grabber`, `github.com/NhatBunnn/oracle-vps-bot`, `github.com/sam-bee/oracle-cloud-repeater`, `github.com/MaheshTechnicals/oci-free-tier-capacity-hunter`, `github.com/Olygo/OCI_ComputeCapacityReport`
- Community (HN via Algolia, Reddit unreachable from sandbox): threads 48540844 (2026-06), 49985548 (2026-10) — PAYG 4/24 retention, Hetzner price hike, migration destinations. Marked anecdotal where not corroborated by docs.
