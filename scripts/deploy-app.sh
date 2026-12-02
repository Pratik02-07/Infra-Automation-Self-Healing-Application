#!/bin/bash
# Configure an app server: hardening, demo-app from GHCR, monitoring agents, and self-heal timer.
set -euo pipefail

BUNDLE_DIR="${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
APP_IMAGE="${APP_IMAGE:?APP_IMAGE is required}"
APP_VERSION="${APP_VERSION:?APP_VERSION is required}"
ENV_NAME="${ENV_NAME:-prod}"
AWS_REGION="${AWS_REGION:-ap-south-1}"
GHCR_ACTOR="${GHCR_ACTOR:-}"

wait_http() {
  local url="$1" attempts="${2:-30}" delay="${3:-5}"
  for _ in $(seq 1 "$attempts"); do
    if curl -fsS --max-time 5 "$url" >/dev/null 2>&1; then
      return 0
    fi
    sleep "$delay"
  done
  echo "Timed out waiting for $url" >&2
  return 1
}

bash "${BUNDLE_DIR}/scripts/host-common.sh" 8080 9100 8081

# Authenticate to GHCR using short-lived token in SSM Parameter Store (if provided)
PARAM_PREFIX="/infrastructure-automation/${ENV_NAME}"
cleanup_ghcr() {
  docker logout ghcr.io >/dev/null 2>&1 || true
}
trap cleanup_ghcr EXIT

if [ -n "$GHCR_ACTOR" ]; then
  if GHCR_TOKEN=$(aws ssm get-parameter --region "$AWS_REGION" --name "${PARAM_PREFIX}/ghcr_token" --with-decryption --query 'Parameter.Value' --output text 2>/dev/null); then
    printf '%s' "$GHCR_TOKEN" | docker login ghcr.io -u "$GHCR_ACTOR" --password-stdin
    unset GHCR_TOKEN
  fi
fi

# Deploy demo-app
mkdir -p /opt/demo-app
cp "${BUNDLE_DIR}/app/docker-compose.yml" /opt/demo-app/docker-compose.yml
cat > /opt/demo-app/.env <<EOF
APP_IMAGE=${APP_IMAGE}
APP_VERSION=${APP_VERSION}
APP_ENV=infrastructure-automation
APP_PORT=8080
EOF

docker compose -f /opt/demo-app/docker-compose.yml pull
docker compose -f /opt/demo-app/docker-compose.yml up -d --remove-orphans
wait_http "http://127.0.0.1:8080/health" 30 5
echo "demo-app ${APP_VERSION} healthy on $(hostname)"

# Deploy Node Exporter + cAdvisor
mkdir -p /opt/monitoring-agents
cp "${BUNDLE_DIR}/monitoring/agents-compose.yml" /opt/monitoring-agents/docker-compose.yml
docker compose -f /opt/monitoring-agents/docker-compose.yml up -d --remove-orphans
wait_http "http://127.0.0.1:9100/metrics" 12 5

# Install self-healing systemd timer
install -m 0755 "${BUNDLE_DIR}/scripts/app-healthcheck.sh" /usr/local/bin/app-healthcheck.sh
install -m 0644 "${BUNDLE_DIR}/scripts/selfheal.service" /etc/systemd/system/selfheal.service
install -m 0644 "${BUNDLE_DIR}/scripts/selfheal.timer" /etc/systemd/system/selfheal.timer
touch /var/log/selfheal.log
chmod 0644 /var/log/selfheal.log

systemctl daemon-reload
systemctl enable --now selfheal.timer
/usr/local/bin/app-healthcheck.sh
