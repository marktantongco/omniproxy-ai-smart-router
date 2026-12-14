# My Oracle Support SR — filing template (OCI A1 capacity, ap-singapore-1)

**Status:** READY TO FILE once the tenancy is on PAYG (SRs require a paid support identifier — pure Always Free accounts are ineligible per `docs.oracle.com/en-us/iaas/Content/GSG/Tasks/contactingsupport.htm`)
**Date:** 2026-12-12 · Companion docs: `payg-upgrade-walkthrough.md`, `a1-capacity-ap-singapore-1-workaround-research.md`

## Where to file

1. Sign in at `support.oracle.com` (My Oracle Support) with the tenancy's Oracle account, **or** OCI Console → top-right profile → **Support → Create Service Request**.
2. If multiple Support Identifiers (CSI) appear, pick the one belonging to this tenancy (Console → profile → **Support → Support Identifier**, or MOS dashboard → Systems). Post-upgrade the CSI typically looks like `C222xxx` / is labeled with the tenancy name.
3. Category: **Compute → Capacity** (for variant A) or **Compute → Limits** (for variant B). Severity: SEV-4 (non-production; a free-resource host — do not open SEV-1/2, they trigger phone escalation workflows you don't need).
4. Fill the two `[USER:...]` fields below, paste the Description block as-is, and attach the evidence bundle (§4).

---

## Metadata

| Field | Value |
|---|---|
| `[USER:CSI_NUMBER]` | (from MOS / Console Support page) |
| `[USER:CONTACT_NAME]` | (SR contact) |
| Tenancy OCID | `ocid1.tenancy.oc1..aaaaaaaaigw6gmbkguzg2nzank3f226bik4xrrxdtphhystv4fdnj53yglpq` |
| Home region | ap-singapore-1 |
| Availability domain | `rCrd:AP-SINGAPORE-1-AD-1` (the region's only AD) |
| Account class | Pay As You Go (upgraded from Always Free on `[USER:UPGRADE_DATE]`) |
| Shape requested | `VM.Standard.A1.Flex` — 2 OCPU / 12 GB (small-first 1 OCPU / 6 GB also attempted) |
| Image | Canonical Ubuntu aarch64 (`ocid1.image.oc1.ap-singapore-1.aaaaaaaathtfs2mncvrtpigma75a4hzvsyxmvvgqrod5hit6he3p43mv5aiq`) |
| Error string (launch API) | `Out of host capacity` (500 InternalError body) |
| Secondary error observed | `429 TooManyRequests` (tenant rate limit) after only two launch attempts 75 s apart |

## Subject (paste)

> [ap-singapore-1] VM.Standard.A1.Flex always returns "Out of host capacity" in the region's single AD — capacity availability request (PAYG tenancy)

## Description (paste)

Environment:
- PAYG tenancy (upgraded from Always Free), home region ap-singapore-1, single AD `rCrd:AP-SINGAPORE-1-AD-1`.
- Target: VM.Standard.A1.Flex, 2 OCPU / 12 GB (Always Free allowance sizing; small-first 1 OCPU / 6 GB also attempted), Ubuntu aarch64, public subnet, single instance.

Problem:
- Every `LaunchInstance` call returns `Out of host capacity` in AD-1, across a multi-day window of scheduled, rate-limit-respectful retry runs (>=120 s spacing, 300 s backoff on 429, hard stop on LimitExceeded; see attached logs).
- The region's only free-eligible ARM shape (A1.Flex) and even the x86 fallback `VM.Standard.E2.1.Micro` both return the same error.
- Live service limits confirm headroom exists on the tenancy side (evidence below), so this is a host-capacity shortage in the AD, not a quota issue.

Evidence (2026-12-12, UTC):
| Time | Call | Shape | Result |
|---|---|---|---|
| 08:49:42 | LaunchInstance (AD-1) | A1.Flex 2/12 | Out of host capacity |
| 08:52:34 | LaunchInstance (AD-1) | A1.Flex 2/12 | 429 TooManyRequests (tenant) |
| 09:16:22 | LaunchInstance (AD-1) | E2.1.Micro | Out of host capacity |
| 09:18:18 | LaunchInstance (AD-1) | A1.Flex 1/6 | Out of host capacity |
| 09:21:58 | LaunchInstance (AD-1) | A1.Flex 2/12 | Out of host capacity |

Service limits snapshot (09:45 UTC, `oci limits value list --service-name compute`): `standard-a1-core-count=2`, `standard-a1-memory-count=12`, `vm-standard-e2-1-micro-count=2` (AD scope) — the tenancy is configured correctly for the current Always Free allowance; no QuotaExceeded/LimitExceeded has ever been returned.

Steps already taken:
1. Scheduled idempotent launch retries across multiple days (2026-12-10 through 2026-12-12, logs attached), varying shape config (2/12, 1/6), image irrelevant, AD-1 is the only AD in the region.
2. Verified auth chain end-to-end (signed IAM calls succeed; no NotAuthenticated).
3. Confirmed no LimitExceeded / QuotaExceeded responses — every failure is host capacity.
4. Kept request rate well under tenant limits after observing an early 429 (two attempts 75 s apart).

Request (variant A — capacity availability):
> Please advise on, or facilitate, A1.Flex host capacity in ap-singapore-1 AD-1 for this PAYG tenancy. If regional capacity is pooled, request a capacity allocation or add this tenancy to the provisioning queue for AD-1; expected usage is 1 instance, 2 OCPU / 12 GB, 24/7, within free-allotment hours.

Request (variant B — service-limit increase, only if you also want a larger ceiling later):
> Please increase `standard-a1-core-count` / `standard-a1-memory-count` for this PAYG tenancy in ap-singapore-1 to 4 cores / 24 GB (current: 2/12), so the instance can run at the paid-tenancy free-allotment size (3,000/18,000 monthly hours).

## Evidence bundle (attach as text)

```bash
cd /home/z/my-project/scripts
tail -n 60 stage-a-cron-084732.log stage-a-patched-091638.log > /tmp/sr-evidence.txt 2>/dev/null
ls -la /tmp/sr-evidence.txt
```
Add any newer `stage-a-*.log` tails the same way. Regenerate right before filing so timestamps are fresh.
