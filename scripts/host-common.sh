#!/bin/bash
# Shared host hardening & firewall baseline for Amazon Linux 2023 nodes.
# Usage: bash host-common.sh <extra_tcp_port>...
set -euo pipefail

EXTRA_PORTS=("$@")

dnf install -y -q curl git tar unzip chrony firewalld awscli

systemctl enable --now chronyd
systemctl enable --now docker

SSHD_DROPIN="/etc/ssh/sshd_config.d/99-capstone-hardening.conf"
NEW_SSHD_CONF="$(cat <<'EOF'
# SSH hardening for Amazon Linux 2023 (drop-in, keeps vendor defaults)
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
ChallengeResponseAuthentication no
UsePAM yes
X11Forwarding no
MaxAuthTries 3
ClientAliveInterval 300
ClientAliveCountMax 2
AllowAgentForwarding no
AllowTcpForwarding no
EOF
)"

if [ ! -f "$SSHD_DROPIN" ] || [ "$(cat "$SSHD_DROPIN")" != "$NEW_SSHD_CONF" ]; then
  printf '%s\n' "$NEW_SSHD_CONF" > "$SSHD_DROPIN"
  chmod 0600 "$SSHD_DROPIN"
  /usr/sbin/sshd -t -f /etc/ssh/sshd_config
  systemctl restart sshd
fi

systemctl enable --now firewalld
firewall-cmd --permanent --add-service=ssh >/dev/null
for port in "${EXTRA_PORTS[@]}"; do
  firewall-cmd --permanent --add-port="${port}/tcp" >/dev/null
done
firewall-cmd --reload >/dev/null

timedatectl set-timezone UTC || true
