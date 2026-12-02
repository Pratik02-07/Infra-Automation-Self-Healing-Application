#!/bin/bash
# Terraform bootstrap for Amazon Linux 2023
# Installs Docker + Compose plugin and enables SSM Agent before GitHub Actions SSM CD runs.
set -euxo pipefail

dnf update -y

# Docker Engine (AL2023 ships curl-minimal; installing full curl conflicts)
dnf install -y docker
systemctl enable --now docker

# Docker Compose v2 plugin
mkdir -p /usr/local/lib/docker/cli-plugins
curl -fsSL -o /usr/local/lib/docker/cli-plugins/docker-compose \
  https://github.com/docker/compose/releases/download/v2.27.0/docker-compose-linux-x86_64
chmod +x /usr/local/lib/docker/cli-plugins/docker-compose

# Allow ec2-user to use docker without sudo after re-login
usermod -aG docker ec2-user || true

# SSM agent (preinstalled on AL2023; make sure it is running for Session Manager)
systemctl enable --now amazon-ssm-agent || true

echo "bootstrap-complete $(date -Is)" > /var/log/bootstrap-done
