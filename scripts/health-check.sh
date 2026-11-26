#!/bin/bash
# Standalone replica of the self-healing healthcheck deployed to app servers.
# Useful for local testing: bash scripts/health-check.sh <url> <log-file>
set -uo pipefail

URL="${1:-http://127.0.0.1:8080/health}"
LOG="${2:-/tmp/selfheal.log}"
STATE_FILE="/tmp/selfheal_fail_count"
MAX_FAILS="${MAX_FAILS:-2}"

fail=0
[ -f "$STATE_FILE" ] && fail=$(cat "$STATE_FILE" 2>/dev/null || echo 0)

if curl -fsS --max-time 5 "$URL" >/dev/null 2>&1; then
  echo 0 > "$STATE_FILE"
  echo "$(date -Is) healthcheck=OK" >> "$LOG"
  exit 0
fi

fail=$((fail + 1))
echo "$fail" > "$STATE_FILE"
echo "$(date -Is) healthcheck=FAILED attempt=${fail}" >> "$LOG"

if [ "$fail" -ge "$MAX_FAILS" ]; then
  echo "$(date -Is) recovery=TRIGGERED (on real hosts this runs docker compose up -d --force-recreate)" >> "$LOG"
  echo 0 > "$STATE_FILE"
fi
