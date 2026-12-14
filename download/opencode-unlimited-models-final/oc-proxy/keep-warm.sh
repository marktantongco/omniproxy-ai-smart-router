#!/usr/bin/env bash
# ============================================================================
# keep-warm.sh — Render free-tier keep-warm pinger (Layer P operations)
#
# Render free web services sleep after 15 idle minutes. Pinging /api/health
# every 5 minutes keeps the instance warm at a cost of ~144 h/month of the
# 750 h/mo free allowance (19.2%) — see docs/layer-p-render-runbook.md
# §keep-warm for the quota math (99.2% figure there includes Northflank-side
# assumptions; the ping itself costs nothing but Render instance-seconds).
#
# Usage:
#   keep-warm.sh --install <url>[,<url>...] [interval-min]   # default 5
#   keep-warm.sh --status                                    # show crontab entries
#   keep-warm.sh --remove                                    # remove our entries
#   keep-warm.sh --ping <url>                                # one-shot ping
#   keep-warm.sh                                             # one-shot ping of
#                                                            # default Render URL
#
# The crontab entry calls this same script with --ping every interval and
# logs to /tmp/oc-proxy-keep-warm.log. Works for ANY Layer P deployment that
# sleeps on idle (Render free); harmless on always-on providers (Northflank,
# Oracle) — the ping doubles as a health probe.
#
# Cron alternative: UptimeRobot free (5-min HTTP monitor) needs no local
# host — see the runbook §keep-warm for that path.
# ============================================================================
set -u

DEFAULT_URL="https://oc-proxy.onrender.com"
LOGFILE="/tmp/oc-proxy-keep-warm.log"
CRON_TAG="# oc-proxy-keep-warm"

self_path="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"

ping_url() {
  url="$1"
  code=$(curl -sS -m 30 -o /tmp/oc-proxy-keep-warm-last.json -w '%{http_code}' "$url/api/health" 2>/dev/null || echo "000")
  ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  if [ "$code" = "200" ]; then
    echo "$ts $url -> 200 ok" >> "$LOGFILE"
  else
    echo "$ts $url -> $code (unexpected; see /tmp/oc-proxy-keep-warm-last.json)" >> "$LOGFILE"
    exit 1
  fi
}

install_cron() {
  urls="$1"; interval="${2:-5}"
  case "$interval" in
    ''|*[!0-9]*) echo "ERROR: interval must be an integer (minutes)" >&2; exit 2 ;;
  esac
  if [ "$interval" -lt 5 ] && [ "$interval" -ne 3 ]; then
    echo "NOTE: intervals < 5 min burn quota fast; use 5 (recommended) or 3 (T8 fallback)." >&2
  fi
  entry="*/$interval * * * * $self_path --ping-all $CRON_TAG"
  if crontab -l 2>/dev/null | grep -qF "$CRON_TAG"; then
    echo "keep-warm crontab entry already present — replacing it."
    crontab -l 2>/dev/null | grep -vF "$CRON_TAG" | { cat; echo "$entry"; } | crontab -
  else
    (crontab -l 2>/dev/null; echo "$entry") | crontab -
  fi
  # persist the URL list for --ping-all
  echo "$urls" > /tmp/oc-proxy-keep-warm-urls.txt
  echo "Installed: ping every ${interval} min -> $urls"
  echo "Log: $LOGFILE   Verify: crontab -l | grep keep-warm"
}

ping_all() {
  [ -f /tmp/oc-proxy-keep-warm-urls.txt ] || { echo "ERROR: no URL list (run --install first)" >&2; exit 2; }
  while IFS= read -r u; do
    [ -n "$u" ] && ping_url "$u"
  done < /tmp/oc-proxy-keep-warm-urls.txt
}

status() {
  echo "== crontab entries =="
  crontab -l 2>/dev/null | grep -F "$CRON_TAG" || echo "(none installed)"
  echo "== URL list =="
  cat /tmp/oc-proxy-keep-warm-urls.txt 2>/dev/null || echo "(not installed)"
  echo "== last 5 pings =="
  tail -5 "$LOGFILE" 2>/dev/null || echo "(no pings logged yet)"
}

remove_cron() {
  if crontab -l 2>/dev/null | grep -qF "$CRON_TAG"; then
    crontab -l 2>/dev/null | grep -vF "$CRON_TAG" | crontab -
    echo "Removed keep-warm crontab entries."
  else
    echo "No keep-warm entries found."
  fi
  rm -f /tmp/oc-proxy-keep-warm-urls.txt
}

case "${1:-}" in
  --install)  [ -n "${2:-}" ] || { echo "usage: $0 --install <url>[,<url>...] [interval]" >&2; exit 2; }
              install_cron "$2" "${3:-5}" ;;
  --ping)     [ -n "${2:-}" ] || { echo "usage: $0 --ping <url>" >&2; exit 2; }
              ping_url "$2" ;;
  --ping-all) ping_all ;;
  --status)   status ;;
  --remove)   remove_cron ;;
  *)          ping_url "$DEFAULT_URL" ;;
esac
