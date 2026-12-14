#!/usr/bin/env python3
# snapshot-catalog.py — track upstream model-catalog drift for the live oc-proxy layers.
# The upstream catalog rotates (muse-spark-1.3-contributor-free retired 2026-12-14);
# this catches the next rotation automatically instead of by accident.
#
# Usage: python3 snapshot-catalog.py
#   - fetches /v1/models from both live layers (keyless, read-only, zero quota)
#   - writes scripts/layer3-kit/catalog-snapshot.json
#   - prints: baseline | "catalog stable across all layers" | DRIFT lines (+added -removed)
import json, urllib.request, os, datetime

HERE = os.path.dirname(os.path.abspath(__file__))
SNAP = os.path.join(HERE, "catalog-snapshot.json")
LAYERS = {
    "northflank": "https://web--oc-proxy--kn9sfsrmdk4x.code.run",
    "render": "https://oc-proxy.onrender.com",
}

def fetch_ids(base):
    req = urllib.request.Request(base + "/v1/models", headers={"User-Agent": "layer3-kit-snapshot/1.0"})
    with urllib.request.urlopen(req, timeout=30) as r:
        d = json.load(r)
    return sorted({m.get("id", "") for m in d.get("data", []) if m.get("id")})

today = datetime.date.today().isoformat()
prev = {}
if os.path.exists(SNAP):
    try:
        prev = json.load(open(SNAP)).get("layers", {})
    except Exception:
        prev = {}

cur = {}
for name, base in LAYERS.items():
    try:
        cur[name] = {"date": today, "ids": fetch_ids(base)}
    except Exception as e:
        cur[name] = {"date": today, "ids": [], "error": str(e)[:200]}

json.dump({"updated": today, "layers": cur}, open(SNAP, "w"), indent=1)

had_prev = bool(prev)
drifts = []
for name in LAYERS:
    old = set(prev.get(name, {}).get("ids", []))
    new = set(cur[name]["ids"])
    added, removed = sorted(new - old), sorted(old - new)
    if had_prev and (added or removed):
        drifts.append((name, added, removed))
    if cur[name].get("error"):
        print(f"FETCH-ERROR {name}: {cur[name]['error']}")

if not had_prev:
    print("baseline snapshot written (no previous to diff)")
for name, added, removed in drifts:
    print(f"DRIFT {name}: +{added} -{removed}")
if had_prev and not drifts:
    print("catalog stable across all layers")
