#!/bin/bash
# Failure drills for the self-healing platform via AWS SSM (no SSH/Ansible required).
# Usage: ENV_NAME=prod AWS_REGION=us-east-1 bash scripts/failure-drill.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_NAME="${ENV_NAME:-prod}"
AWS_REGION="${AWS_REGION:-us-east-1}"
NON_INTERACTIVE="${NON_INTERACTIVE:-false}"
PAUSE=5

find_instance() {
  local name_tag="$1" field="$2"
  aws ec2 describe-instances \
    --region "$AWS_REGION" \
    --filters \
      "Name=tag:Project,Values=infrastructure-automation-capstone" \
      "Name=tag:Environment,Values=${ENV_NAME}" \
      "Name=tag:Name,Values=${ENV_NAME}-${name_tag}" \
      "Name=instance-state-name,Values=running" \
    --query "Reservations[0].Instances[0].${field}" \
    --output text
}

CONTROL_IP=$(find_instance "control" "PublicIpAddress")
APP1_ID=$(find_instance "app1" "InstanceId")
APP2_ID=$(find_instance "app2" "InstanceId")
LB_URL="${LB_URL:-http://${CONTROL_IP}}"

section() { echo; echo "============================================================"; echo "$1"; echo "============================================================"; }

section "DRILL 1 — Stop demo-app on app1 ($APP1_ID) and verify self-heal"
bash "${SCRIPT_DIR}/ssm-run.sh" "$AWS_REGION" "$APP1_ID" "docker stop demo-app"
echo "Container stopped. Waiting 90s for self-heal timer (2 failures @ 30s)..."
sleep 90
bash "${SCRIPT_DIR}/ssm-run.sh" "$AWS_REGION" "$APP1_ID" "tail -n 15 /var/log/selfheal.log && docker ps --filter name=demo-app"
echo "--- health via load balancer ($LB_URL/health) ---"
curl -fsS "${LB_URL}/health" && echo " [OK]"
sleep "$PAUSE"

if [ "$NON_INTERACTIVE" != "true" ]; then
  section "DRILL 2 — Fill disk on app2 ($APP2_ID) to test DiskSpaceLow alert"
  bash "${SCRIPT_DIR}/ssm-run.sh" "$AWS_REGION" "$APP2_ID" "fallocate -l 8G /tmp/diskfill || dd if=/dev/zero of=/tmp/diskfill bs=1M count=8192"
  echo "Disk filled. Watch Grafana disk panel / Alertmanager for DiskSpaceLow (~5m)."
  read -r -p "Press Enter to clean up /tmp/diskfill..." _
  bash "${SCRIPT_DIR}/ssm-run.sh" "$AWS_REGION" "$APP2_ID" "rm -f /tmp/diskfill"
fi

echo "Failure drill completed."
