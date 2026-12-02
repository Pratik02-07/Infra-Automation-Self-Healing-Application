#!/bin/bash
# Configure the control node: hardening, Nginx LB, Prometheus, Alertmanager, and Grafana.
set -euo pipefail

BUNDLE_DIR="${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
ENV_NAME="${ENV_NAME:-prod}"
AWS_REGION="${AWS_REGION:-ap-south-1}"
APP_NODES="${APP_NODES:?APP_NODES is required (e.g. app1=10.20.1.10,app2=10.20.2.20)}"

wait_http() {
  local url="$1" attempts="${2:-24}" delay="${3:-5}"
  for _ in $(seq 1 "$attempts"); do
    if curl -fsS --max-time 5 "$url" >/dev/null 2>&1; then
      return 0
    fi
    sleep "$delay"
  done
  echo "Timed out waiting for $url" >&2
  return 1
}

bash "${BUNDLE_DIR}/scripts/host-common.sh" 80 3000 9090 9093

PARAM_PREFIX="/infrastructure-automation/${ENV_NAME}"
SLACK_WEBHOOK_URL=$(aws ssm get-parameter --region "$AWS_REGION" --name "${PARAM_PREFIX}/slack_webhook_url" --with-decryption --query 'Parameter.Value' --output text)
GRAFANA_ADMIN_PASSWORD=$(aws ssm get-parameter --region "$AWS_REGION" --name "${PARAM_PREFIX}/grafana_admin_password" --with-decryption --query 'Parameter.Value' --output text)

mkdir -p /opt/nginx \
  /opt/monitoring/prometheus \
  /opt/monitoring/alertmanager \
  /opt/monitoring/grafana/provisioning/datasources \
  /opt/monitoring/grafana/provisioning/dashboards \
  /opt/monitoring/grafana/dashboards

# Render Nginx, Prometheus, and Alertmanager configs via Python (avoids shell escaping pitfalls)
export APP_NODES SLACK_WEBHOOK_URL BUNDLE_DIR
python3 - <<'PY'
import os
from pathlib import Path

bundle = Path(os.environ["BUNDLE_DIR"])
nodes = []
for entry in os.environ["APP_NODES"].split(","):
    entry = entry.strip()
    if entry:
        name, ip = entry.split("=", 1)
        nodes.append((name.strip(), ip.strip()))

upstreams = "\n".join(
    f"        server {ip}:8080 max_fails=2 fail_timeout=10s;" for _, ip in nodes
)
nginx_tmpl = (bundle / "nginx/nginx.conf.tmpl").read_text()
Path("/opt/nginx/nginx.conf").write_text(
    nginx_tmpl.replace("__UPSTREAM_SERVERS__", upstreams)
)

node_targets = "\n".join(
    f'      - targets: ["{ip}:9100"]\n        labels:\n          instance: "{name}"'
    for name, ip in nodes
)
cadvisor_targets = "\n".join(
    f'      - targets: ["{ip}:8081"]\n        labels:\n          instance: "{name}"'
    for name, ip in nodes
)
prom_tmpl = (bundle / "monitoring/prometheus/prometheus.yml.tmpl").read_text()
Path("/opt/monitoring/prometheus/prometheus.yml").write_text(
    prom_tmpl.replace("__APP_NODE_TARGETS__", node_targets).replace(
        "__APP_CADVISOR_TARGETS__", cadvisor_targets
    )
)

am_tmpl = (bundle / "monitoring/alertmanager/alertmanager.yml.tmpl").read_text()
Path("/opt/monitoring/alertmanager/alertmanager.yml").write_text(
    am_tmpl.replace("__SLACK_WEBHOOK_URL__", os.environ["SLACK_WEBHOOK_URL"])
)
PY
unset SLACK_WEBHOOK_URL

chmod 0644 /opt/nginx/nginx.conf /opt/monitoring/prometheus/prometheus.yml
chown 65534:65534 /opt/monitoring/alertmanager/alertmanager.yml
chmod 0600 /opt/monitoring/alertmanager/alertmanager.yml

cp "${BUNDLE_DIR}/nginx/docker-compose.yml" /opt/nginx/docker-compose.yml
cp "${BUNDLE_DIR}/monitoring/prometheus/alert.rules.yml" /opt/monitoring/prometheus/alert.rules.yml
cp "${BUNDLE_DIR}/monitoring/grafana/provisioning/datasources/prometheus.yml" /opt/monitoring/grafana/provisioning/datasources/prometheus.yml
cp "${BUNDLE_DIR}/monitoring/grafana/provisioning/dashboards/dashboards.yml" /opt/monitoring/grafana/provisioning/dashboards/dashboards.yml
cp "${BUNDLE_DIR}/monitoring/grafana/dashboards/capstone-dashboard.json" /opt/monitoring/grafana/dashboards/capstone-dashboard.json
cp "${BUNDLE_DIR}/monitoring/docker-compose.yml" /opt/monitoring/docker-compose.yml

umask 077
cat > /opt/monitoring/.env <<EOF
GRAFANA_ADMIN_USER=admin
GRAFANA_ADMIN_PASSWORD=${GRAFANA_ADMIN_PASSWORD}
EOF
unset GRAFANA_ADMIN_PASSWORD
umask 022

# Start Nginx load balancer
docker compose -f /opt/nginx/docker-compose.yml up -d --force-recreate --remove-orphans
wait_http "http://127.0.0.1/nginx-health" 12 5
wait_http "http://127.0.0.1/" 6 5

# Start Monitoring stack
docker compose -f /opt/monitoring/docker-compose.yml up -d --force-recreate --remove-orphans
wait_http "http://127.0.0.1:9090/-/healthy" 24 5
wait_http "http://127.0.0.1:3000/api/health" 24 5
wait_http "http://127.0.0.1:9093/-/ready" 24 5

echo "Control node (Nginx + Prometheus + Grafana + Alertmanager) healthy"
