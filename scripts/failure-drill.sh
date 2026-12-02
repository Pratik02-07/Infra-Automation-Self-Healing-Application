#!/bin/bash
# Failure drills for the self-healing platform via AWS SSM (no SSH/Ansible required).
# Usage: ENV_NAME=prod AWS_REGION=ap-south-1 bash scripts/failure-drill.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_NAME="${ENV_NAME:-prod}"
AWS_REGION="${AWS_REGION:-ap-south-1}"
NON_INTERACTIVE="${NON_INTERACTIVE:-false}"
FILL_TARGET_PCT="${FILL_TARGET_PCT:-85}"
PAUSE=5

if [ "$FILL_TARGET_PCT" -lt 50 ] || [ "$FILL_TARGET_PCT" -gt 90 ]; then
  echo "FILL_TARGET_PCT must be between 50 and 90 (got ${FILL_TARGET_PCT})" >&2
  exit 1
fi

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
  section "DRILL 2 — Fill root disk on app2 ($APP2_ID) to ~${FILL_TARGET_PCT}% to test DiskSpaceLow alert"
  # Compute the fill size on the instance so the drill works on any volume size
  # and always leaves headroom for Docker, logs, and the SSM agent.
  read -r -d '' DISK_FILL_SCRIPT <<EOF || true
set -euo pipefail
size_kb=\$(df --output=size / | tail -1)
used_kb=\$(df --output=used / | tail -1)
target_kb=\$(( size_kb * ${FILL_TARGET_PCT} / 100 ))
fill_kb=\$(( target_kb - used_kb ))
[ "\$fill_kb" -ge 1048576 ] || fill_kb=1048576
fallocate -l "\${fill_kb}K" /tmp/diskfill || dd if=/dev/zero of=/tmp/diskfill bs=1M count=\$(( fill_kb / 1024 )) status=none
df -h /
EOF
  bash "${SCRIPT_DIR}/ssm-run.sh" "$AWS_REGION" "$APP2_ID" "$DISK_FILL_SCRIPT"
  echo "Disk filled to ~${FILL_TARGET_PCT}%. Watch Grafana disk panel / Alertmanager for DiskSpaceLow (~5m)."
  read -r -p "Press Enter to clean up /tmp/diskfill..." _
  bash "${SCRIPT_DIR}/ssm-run.sh" "$AWS_REGION" "$APP2_ID" "rm -f /tmp/diskfill && df -h /"
fi

echo "Failure drill completed."
