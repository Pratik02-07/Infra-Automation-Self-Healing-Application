#!/bin/bash
# Self-healing healthcheck: restarts the app container after N consecutive failures.
# Installed to /usr/local/bin/app-healthcheck.sh and triggered by selfheal.timer.
set -uo pipefail

LOG="/var/log/selfheal.log"
PORT="${APP_PORT:-8080}"
APP_DIR="/opt/demo-app"
STATE_FILE="/var/tmp/selfheal_fail_count"
MAX_FAILS="${MAX_FAILS:-2}"

fail=0
if [ -f "$STATE_FILE" ]; then
  fail=$(cat "$STATE_FILE" 2>/dev/null || echo 0)
fi

if curl -fsS --max-time 5 "http://127.0.0.1:${PORT}/health" >/dev/null 2>&1; then
  echo 0 > "$STATE_FILE"
  exit 0
fi

fail=$((fail + 1))
echo "$fail" > "$STATE_FILE"
echo "$(date -Is) host=$(hostname) healthcheck=FAILED attempt=${fail}" >> "$LOG"

if [ "$fail" -ge "$MAX_FAILS" ]; then
  echo "$(date -Is) host=$(hostname) recovery=START action=force-recreate" >> "$LOG"
  cd "$APP_DIR" || exit 1
  docker compose up -d --force-recreate >> "$LOG" 2>&1
  echo 0 > "$STATE_FILE"
  sleep 5
  if curl -fsS --max-time 10 "http://127.0.0.1:${PORT}/health" >/dev/null 2>&1; then
    echo "$(date -Is) host=$(hostname) recovery=SUCCESS status=healthy" >> "$LOG"
  else
    echo "$(date -Is) host=$(hostname) recovery=FAILED status=unhealthy" >> "$LOG"
  fi
fi
