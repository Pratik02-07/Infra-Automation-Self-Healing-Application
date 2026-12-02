# Architecture — Infrastructure Automation & Self-Healing Platform

## Component diagram

```text
                            ┌─────────────────────────────────────────────┐
                            │              CONTROL NODE (EC2)             │
                            │                                             │
   Users ────── :80 ───────►│  Nginx :80                                  │
                            │   ├── upstream app1:8080 (max_fails=2)      │
                            │   ├── upstream app2:8080 (max_fails=2)      │
                            │   └── /nginx-health                         │
                            │                                             │
                            │  Prometheus  :9090 ──┐                      │
                            │  Grafana     :3000   │ scrape 15s           │
                            │  Alertmanager:9093   │                      │
                            │  Node Exporter:9100  │                      │
                            │  cAdvisor    :8081 ──┘                      │
                            └──────────────┬──────────────────────────────┘
                                           │ private network
                    ┌──────────────────────┴──────────────────────┐
                    ▼                                             ▼
      ┌───────────────────────────┐                 ┌───────────────────────────┐
      │      APP SERVER 1         │                 │      APP SERVER 2         │
      │  demo-app container :8080 │                 │  demo-app container :8080 │
      │  Node Exporter      :9100 │                 │  Node Exporter      :9100 │
      │  cAdvisor           :8081 │                 │  cAdvisor           :8081 │
      │  self-heal.timer (30s)    │                 │  self-heal.timer (30s)    │
      └───────────────────────────┘                 └───────────────────────────┘

Notification path:
  Prometheus rules ──► Alertmanager ──► Slack webhook
```

## Ports & security groups

| Host | Port | Source | Purpose |
|------|------|--------|---------|
| Control | 80 | 0.0.0.0/0 | Nginx load balancer (public entry) |
| Control | 22 | admin CIDR | SSH (break-glass; SSM preferred) |
| Control | 3000 / 9090 / 9093 | admin CIDR | Grafana / Prometheus / Alertmanager |
| App | 8080 | control SG only | App traffic from Nginx |
| App | 9100 | control SG only | Node Exporter scrape |
| App | 8081 | control SG only | cAdvisor scrape |
| App/Control | 22 | admin CIDR | SSH (break-glass) |

## Data flow

1. **Provision (local):** bootstrap the remote state once (`terraform/global/s3_backend` → S3 bucket + DynamoDB lock table), then `cd terraform/envs/prod && terraform init -backend-config backend.hcl && terraform apply` → VPC, 2 public subnets across 2 AZs, IGW, security groups, IAM roles (EC2 SSM + CloudWatch + SSM Parameter read, and GitHub Actions OIDC deploy role), 3 EC2 instances tagged `Role=control|app` with `user-data.sh` installing Docker, Compose v2, and SSM Agent.
2. **Build & Discover (CI/CD):** GitHub Actions builds and pushes `demo-app` to GHCR, assumes the AWS OIDC role, writes secrets (`SLACK_WEBHOOK_URL`, `GRAFANA_ADMIN_PASSWORD`, ephemeral GHCR token) to SSM Parameter Store, and queries EC2 tags (`Role=control|app`) to resolve instance IDs and private IPs.
3. **Configure (SSM):** GitHub Actions runs `scripts/deploy-app.sh` on app servers (OS hardening, `demo-app` from GHCR, Node Exporter, cAdvisor, `self-heal.timer`) and `scripts/deploy-control.sh` on the control node (OS hardening, Nginx upstream config, Prometheus/Grafana/Alertmanager) via `aws ssm send-command`.
4. **Serve:** Users hit Nginx on the control node; it round-robins to healthy app servers.
5. **Observe:** Prometheus scrapes node_exporter (host) + cAdvisor (containers) every 15s; Grafana renders dashboards; Alertmanager routes alerts to Slack.
6. **Heal:** Each app server's systemd timer checks `/health` every 30s and force-recreates a failing container; recovery logged to `/var/log/selfheal.log`.

## Terraform layout

```text
envs/prod/                     <- the only root module; declares NO resources
 ├── backend.hcl               <- single source of truth: bucket/key/region/lock table
 ├── backend.tf                <- backend "s3" {}  (partial config - values live in backend.hcl)
 ├── providers.tf              <- aws provider (ap-south-1) + default_tags = local.common_tags
 ├── locals.tf                 <- the one tag map + instances map (for_each driver)
 ├── variables.tf              <- ALL variable declarations, with validations
 ├── main.tf                   <- module wiring only
 ├── outputs.tf / versions.tf / terraform.tfvars.example
 └── modules/
      ├── vpc                  (VPC, 2 public subnets, IGW, routes)
      ├── security_groups      (control SG, app SG with SG-to-SG references)
      ├── iam                  (EC2 role: SSM + CloudWatch + Parameter read; GitHub OIDC deploy role)
      └── ec2  x for_each      (control, app1, app2 - latest Amazon Linux 2023 AMI)

global/s3_backend/             <- state bootstrap, applied FIRST (S3 + DynamoDB, ap-south-1)
```

Centralised-config rules: environment roots contain wiring only, every
variable is declared once (`variables.tf`) and valued once
(`terraform.tfvars`), tags are applied once (`default_tags`), and the
backend names exist once (`backend.hcl`). CI validates with
`terraform init -backend=false`, so it needs no AWS credentials.

## Design decisions (interview notes)

| Decision | Why |
|----------|-----|
| S3 + DynamoDB remote state | Shared, locked, encrypted state — safe for teams |
| Partial backend config (`backend.hcl`) | Bucket/key/table names exist in exactly one file; the backend block stays empty |
| Environment-as-directory (`envs/prod`) | Root modules hold wiring only — adding an env later means copying one directory |
| Tag-driven dynamic discovery | No hardcoded IPs; survives instance replacement |
| SSM Session Manager & Run Command | No inbound port 22, SSH keys, or Ansible control host required |
| GitHub Actions OIDC + SSM Parameter Store | Keyless AWS auth from CI; secrets never appear in SSM command logs |
| SG-to-SG references | App/metrics ports only reachable from the control node |
| Monitoring on control node | Simpler for a capstone; noted tradeoff (single monitoring host) |
| Local self-heal per app server | Works even if the control node is down; no external runner dependency |
| Containerized Nginx + monitoring | Reproducible versions; easy teardown |
