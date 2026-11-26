#!/bin/bash
# Run a shell script on one or more EC2 instances via AWS SSM SendCommand and wait for completion.
# Usage: bash ssm-run.sh <aws_region> <instance_ids_comma_sep> <script_text>
set -euo pipefail

AWS_REGION="${1:?aws_region required}"
INSTANCE_IDS_CSV="${2:?comma-separated instance IDs required}"
SCRIPT_BODY="${3:?script body required}"

IFS=',' read -r -a INSTANCE_IDS <<< "$INSTANCE_IDS_CSV"

PAYLOAD=$(SCRIPT_BODY="$SCRIPT_BODY" python3 -c '
import json, os
print(json.dumps({"commands": [os.environ["SCRIPT_BODY"]]}))
')

CMD_ID=$(aws ssm send-command \
  --region "$AWS_REGION" \
  --document-name "AWS-RunShellScript" \
  --instance-ids "${INSTANCE_IDS[@]}" \
  --parameters "$PAYLOAD" \
  --timeout-seconds 900 \
  --query 'Command.CommandId' \
  --output text)

echo "SSM CommandId: $CMD_ID -> ${INSTANCE_IDS[*]}"

FAILED=0
for id in "${INSTANCE_IDS[@]}"; do
  while true; do
    STATUS=$(aws ssm get-command-invocation \
      --region "$AWS_REGION" \
      --command-id "$CMD_ID" \
      --instance-id "$id" \
      --query 'Status' \
      --output text 2>/dev/null || echo "Pending")
    case "$STATUS" in
      Pending|InProgress|Delayed)
        sleep 5
        ;;
      Success)
        echo "=== [$id] Status: Success ==="
        aws ssm get-command-invocation \
          --region "$AWS_REGION" \
          --command-id "$CMD_ID" \
          --instance-id "$id" \
          --query 'StandardOutputContent' \
          --output text
        break
        ;;
      *)
        echo "=== [$id] Status: $STATUS ===" >&2
        aws ssm get-command-invocation \
          --region "$AWS_REGION" \
          --command-id "$CMD_ID" \
          --instance-id "$id" \
          --query '[StandardOutputContent,StandardErrorContent]' \
          --output text >&2 || true
        FAILED=1
        break
        ;;
    esac
  done
done

exit "$FAILED"
