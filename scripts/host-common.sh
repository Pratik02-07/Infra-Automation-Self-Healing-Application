#!/bin/bash
# Shared host hardening & firewall baseline for Amazon Linux 2023 nodes.
# Usage: bash host-common.sh <extra_tcp_port>...
set -euo pipefail

EXTRA_PORTS=("$@")

# Wait for EC2 user-data (Docker install) to finish before touching dnf/systemd.
# SSM can report the instance Online while cloud-init is still running.
for _ in $(seq 1 60); do
  [ -f /var/log/bootstrap-done ] && break
  sleep 10
done
if [ ! -f /var/log/bootstrap-done ]; then
  echo "EC2 user-data bootstrap did not finish within 10 minutes" >&2
  exit 1
fi

# AL2023 ships curl-minimal; installing full curl conflicts
dnf install -y -q git tar unzip chrony firewalld awscli-2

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

# firewalld start/reload flushes Docker's iptables chains and drops its D-Bus zone;
# restart docker so bridge networks and container traffic work.
systemctl restart docker

timedatectl set-timezone UTC || true
