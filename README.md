# Infrastructure Automation & Self-Healing Application Platform

Provision cloud infrastructure locally with Terraform, build and push the Dockerized app to GHCR with GitHub Actions, configure and deploy over AWS Systems Manager (SSM) via OIDC, run the app behind an Nginx load balancer across two app servers, monitor everything with Prometheus/Grafana/Alertmanager, and recover automatically when a container fails.

> **Stack:** Terraform • AWS (VPC, EC2, S3, IAM OIDC, SSM) • GitHub Actions • GHCR • Docker • Nginx • Prometheus • Grafana • Alertmanager • Node Exporter • cAdvisor

---

## Table of Contents

1. [Architecture](#architecture)
2. [Requirements → Implementation Map](#requirements--implementation-map)
3. [Repository Structure](#repository-structure)
4. [Prerequisites](#prerequisites)
5. [Quickstart](#quickstart)
6. [Monitoring & Alerting](#monitoring--alerting)
7. [Self-Healing Design](#self-healing-design)
8. [Failure Drills](#failure-drills)
9. [GitHub Actions Automation](#github-actions-automation)
10. [Operations Runbook](#operations-runbook)
11. [Cost & Cleanup](#cost--cleanup)

---

## Architecture

```
                         ┌──────────────────────────────────────────────┐
                         │              CONTROL NODE (EC2)              │
                         │                                              │
   Internet ──── :80 ───►│  Nginx (container)  ──► upstream pool        │
                         │    ├── /nginx-health                         │
                         │    └── app1:8080 / app2:8080 (health checks) │
                         │                                              │
                         │  Prometheus :9090  ──► scrape node+cadvisor  │
                         │  Grafana    :3000  ──► dashboards            │
                         │  Alertmanager :9093 ──► Slack                │
                         │  Node Exporter :9100   cAdvisor :8081        │
                         └───────────────┬──────────────────────────────┘
                                         │ HTTP (private IPs)
                ┌────────────────────────┴────────────────────────┐
                ▼                                                 ▼
  ┌─────────────────────────────┐                 ┌─────────────────────────────┐
  │      APP SERVER 1 (EC2)     │                 │      APP SERVER 2 (EC2)     │
  │  Docker: demo-app :8080     │                 │  Docker: demo-app :8080     │
  │  Node Exporter :9100        │                 │  Node Exporter :9100        │
  │  cAdvisor :8081             │                 │  cAdvisor :8081             │
  │  self-heal.timer (30s)      │                 │  self-heal.timer (30s)      │
  └─────────────────────────────┘                 └─────────────────────────────┘
```

**Provisioning flow (local):** Terraform creates VPC → subnets → security groups → IAM roles (EC2 SSM + GitHub Actions OIDC) → 3 EC2 instances (`user-data.sh` installs Docker, Compose v2, and SSM Agent).

**Deployment flow (GitHub Actions):** Builds & pushes `demo-app` to GHCR → assumes AWS IAM role via OIDC → writes secrets to SSM Parameter Store → discovers `Role=control|app` instances by tag → runs `scripts/deploy-app.sh` and `scripts/deploy-control.sh` over `aws ssm send-command` → runs smoke tests.

---

## Requirements → Implementation Map

| Capability                                                         | Where it is implemented                                                                      |
| ------------------------------------------------------------------ | -------------------------------------------------------------------------------------------- |
| Terraform: VPC, subnets, security groups, 3 EC2 (1 control, 2 app) | `terraform/envs/prod/main.tf` + `terraform/modules/{vpc,security_groups,ec2}`                |
| Remote state in S3 + DynamoDB locking                              | `terraform/envs/prod/backend.hcl` (config) + `terraform/global/s3_backend` (bootstrap)       |
| IAM: EC2 SSM + GitHub Actions OIDC deploy role                     | `terraform/modules/iam/main.tf`                                                              |
| Linux hardening (`sshd`, `firewalld`, `chrony`)                    | `scripts/host-common.sh`                                                                     |
| Dockerized app built in CI & deployed from GHCR                    | `app/Dockerfile`, `app/docker-compose.yml`, `scripts/deploy-app.sh`                          |
| Nginx load balancer across 2 app servers with health checks        | `nginx/nginx.conf.tmpl`, `nginx/docker-compose.yml`, `scripts/deploy-control.sh`             |
| Prometheus + Node Exporter + cAdvisor metrics                      | `monitoring/prometheus/`, `monitoring/agents-compose.yml`, `monitoring/docker-compose.yml`   |
| Grafana dashboards: CPU, memory, disk, network, targets            | `monitoring/grafana/dashboards/capstone-dashboard.json`                                      |
| Alert rules → Slack via Alertmanager                               | `monitoring/prometheus/alert.rules.yml`, `monitoring/alertmanager/alertmanager.yml.tmpl`     |
| CI/CD & recovery workflows (no Jenkins/Ansible)                    | `.github/workflows/{terraform-validate,deploy,drill-and-recover}.yml`                        |
| Self-healing + failure drills via AWS SSM                          | `scripts/app-healthcheck.sh`, `scripts/selfheal.{service,timer}`, `scripts/failure-drill.sh` |

---

## Repository Structure

```
Infrastructure Automation and Self-Healing Application Platform/
├── README.md
├── ARCHITECTURE.md
├── .gitignore
├── .gitattributes
├── app/                                  # Flask demo app (built in CI → GHCR)
│   ├── app.py
│   ├── requirements.txt
│   ├── Dockerfile
│   └── docker-compose.yml
├── nginx/                                # Nginx reverse proxy / LB config & compose
│   ├── nginx.conf.tmpl
│   └── docker-compose.yml
├── monitoring/                           # Prometheus, Alertmanager, Grafana, Exporters
│   ├── docker-compose.yml                # Control node monitoring stack
│   ├── agents-compose.yml                # App server Node Exporter + cAdvisor
│   ├── prometheus/{prometheus.yml,prometheus.yml.tmpl,alert.rules.yml}
│   ├── alertmanager/{alertmanager.yml,alertmanager.yml.tmpl}
│   └── grafana/
│       ├── dashboards/capstone-dashboard.json
│       └── provisioning/{dashboards,datasources}/
├── terraform/
│   ├── global/
│   │   └── s3_backend/                  # Bootstrap: state bucket + lock table (apply FIRST)
│   ├── envs/
│   │   └── prod/                         # The one environment
│   │       ├── backend.hcl              # Single source of truth: bucket/key/region/lock table
│   │       ├── backend.tf               # backend "s3" {} (partial config, no hardcoded values)
│   │       ├── versions.tf              # terraform + provider version constraints
│   │       ├── providers.tf             # aws provider + default_tags = local.common_tags
│   │       ├── locals.tf                # the one tag map + the instances map
│   │       ├── variables.tf             # ALL variable declarations, in one place
│   │       ├── main.tf                  # module wiring only - no resources
│   │       ├── outputs.tf
│   │       └── terraform.tfvars.example
│   └── modules/
│       ├── vpc/
│       ├── security_groups/
│       ├── iam/                          # EC2 SSM role + GitHub OIDC deploy role
│       └── ec2/                          # includes user-data.sh
├── scripts/
│   ├── host-common.sh                    # OS hardening, firewalld, chrony
│   ├── deploy-app.sh                     # App server deployment via SSM
│   ├── deploy-control.sh                 # Control node LB + monitoring deployment via SSM
│   ├── app-healthcheck.sh                # Local self-healing probe script
│   ├── selfheal.{service,timer}          # systemd units (30s interval)
│   ├── ssm-run.sh                        # Shared AWS SSM SendCommand helper
│   ├── failure-drill.sh                  # SSM-based failure drill script
│   └── health-check.sh                   # Local standalone healthcheck test script
└── .github/workflows/
    ├── terraform-validate.yml            # PR Terraform fmt & validate
    ├── deploy.yml                        # Build → GHCR → OIDC → SSM deploy → smoke test
    └── drill-and-recover.yml             # Manual failure drill & recovery via SSM
```

---

## Prerequisites

| Tool       | Version | Purpose                                                   |
| ---------- | ------- | --------------------------------------------------------- |
| Terraform  | ≥ 1.5   | Provision AWS infrastructure locally                      |
| AWS CLI v2 | latest  | Configure local credentials, apply the state backend, run SSM |
| Python     | ≥ 3.11  | Flask app (optional local testing)                        |
| Docker     | latest  | Local testing only                                        |

---

## Quickstart

### 1. One-time AWS setup (remote state)

```bash
# Creates the state bucket + DynamoDB lock table from code.
# Names/region live in terraform/global/s3_backend/variables.tf.
cd terraform/global/s3_backend
terraform init
terraform apply
cd ../../..       # back to the project root
```

> The created names are wired into `envs/prod/backend.hcl` (single source of
> truth for the backend). If you change them, change them there too.

### 2. Provision infrastructure locally

```bash
cd terraform/envs/prod
cp terraform.tfvars.example terraform.tfvars
# Set github_repo = "your-org/your-repo" (and tighten admin_cidr)
terraform init -backend-config backend.hcl
terraform plan -out=tfplan
terraform apply tfplan
terraform output
```

> If your AWS account already has the GitHub OIDC provider (`token.actions.githubusercontent.com`),
> set `create_github_oidc_provider = false` in `terraform.tfvars`; otherwise `apply` fails with `EntityAlreadyExists`.
> CI runs `terraform init -backend=false` (no AWS credentials needed); locally, always init with `-backend-config backend.hcl`.

Expected outputs include `control_public_ip`, `app_private_ips`, `lb_url`, `grafana_url`, `prometheus_url`, `ssm_commands`, and `github_actions_role_arn`.

### 3. Configure GitHub Repository Secrets & Variables

In **GitHub → Settings → Secrets and variables → Actions**:

- **Secrets:**
  - `AWS_ROLE_ARN`: value of `terraform output -raw github_actions_role_arn`
  - `GRAFANA_ADMIN_PASSWORD`: initial password for Grafana `admin` user
  - `SLACK_WEBHOOK_URL`: Slack incoming webhook URL for Alertmanager (optional; falls back to placeholder if omitted)
- **Variables (optional):**
  - `AWS_REGION`: defaults to `ap-south-1`
  - `ENV_NAME`: defaults to `prod`

### 4. Deploy via GitHub Actions

Push to `main` or manually trigger **Build and Deploy Platform** (`deploy.yml`) from the GitHub Actions tab.

### 5. Verify

| URL                                | What you should see                                                                                |
| ---------------------------------- | -------------------------------------------------------------------------------------------------- |
| `http://<control-ip>/`             | Demo app (refresh a few times — hostname alternates between app1 and app2, proving load balancing) |
| `http://<control-ip>/nginx-health` | `healthy`                                                                                          |
| `http://<control-ip>:3000`         | Grafana (`admin` / `GRAFANA_ADMIN_PASSWORD`)                                                       |
| `http://<control-ip>:9090`         | Prometheus → Status → Targets (all UP)                                                             |
| `http://<control-ip>:9093`         | Alertmanager UI                                                                                    |

---

## Monitoring & Alerting

**Metrics pipeline:** Node Exporter (host CPU/memory/disk/network) + cAdvisor (per-container CPU/memory) → Prometheus (scrape every 15s) → Grafana dashboards + Alertmanager.

**Alert rules** (`monitoring/prometheus/alert.rules.yml`):

| Alert             | Expression (summary)                                                | For | Severity |
| ----------------- | ------------------------------------------------------------------- | --- | -------- |
| `InstanceDown`    | `up == 0`                                                           | 1m  | critical |
| `HighCpuUsage`    | `100 - avg(rate(node_cpu_seconds_total{mode="idle"}[5m]))*100 > 80` | 2m  | warning  |
| `HighMemoryUsage` | `(1 - MemAvailable/MemTotal)*100 > 85`                              | 5m  | warning  |
| `DiskSpaceLow`    | `(1 - avail/size)*100 > 80`                                         | 5m  | warning  |
| `ContainerDown`   | `absent(container_last_seen{name=~".*demo-app.*"})` or stale > 60s  | 1m  | critical |

All alerts route to **Slack** through Alertmanager (`SLACK_WEBHOOK_URL` stored in SSM Parameter Store as `SecureString`).

**Grafana dashboard** (`monitoring/grafana/dashboards/capstone-dashboard.json`) panels: CPU %, memory %, disk %, network RX/TX, targets up, container memory.

---

## Self-Healing Design

Each **app server** runs a systemd timer (`selfheal.timer`, every 30s) that executes `/usr/local/bin/app-healthcheck.sh`:

1. `curl -fsS http://127.0.0.1:8080/health`
2. On success → reset failure counter.
3. On failure → increment counter; after **2 consecutive failures**:
   - `docker compose up -d --force-recreate` (restart the container)
   - log action + result to `/var/log/selfheal.log`
   - verify `/health` again

```
Failure → selfheal.timer detects (≤60s) → force-recreate container
        → health verified → /var/log/selfheal.log records recovery
        → Prometheus alert resolves → Alertmanager sends resolve to Slack
```

---

## Failure Drills

Run locally with AWS CLI credentials configured (or trigger `drill-and-recover.yml` in GitHub Actions):

```bash
ENV_NAME=prod AWS_REGION=ap-south-1 bash scripts/failure-drill.sh
```

| Drill             | Action                                                           | Detection                                                     | Recovery evidence                                                        |
| ----------------- | ---------------------------------------------------------------- | ------------------------------------------------------------- | ------------------------------------------------------------------------ |
| 1. Container down | `docker stop demo-app` on app1 via SSM                           | Grafana container panel drops; `ContainerDown` alert to Slack | Within ~60s self-heal recreates container; `/health` 200; alert resolves |
| 2. Disk pressure  | Fill root filesystem to ~85% on app2 via SSM (`FILL_TARGET_PCT`) | `DiskSpaceLow` alert (>80%)                                   | Remove file; alert resolves                                              |

---

## GitHub Actions Automation

- **`.github/workflows/terraform-validate.yml`**: Runs `terraform fmt -check -recursive` over `terraform/`, then `terraform init -backend=false` + `terraform validate` on **both** roots (`envs/prod`, `global/s3_backend`) — no AWS credentials or state bucket needed, so a PR can never read or mutate infrastructure.
- **`.github/workflows/deploy.yml`**:
  1. Builds `app/` and pushes `ghcr.io/<owner>/demo-app:<sha>` and `:latest`.
  2. Assumes the AWS OIDC role (`secrets.AWS_ROLE_ARN`).
  3. Writes secrets and ephemeral GHCR token to SSM Parameter Store (`SecureString`).
  4. Discovers running `control` and `app` EC2 instances via Terraform tags.
  5. Runs `scripts/deploy-app.sh` and `scripts/deploy-control.sh` over `aws ssm send-command`.
  6. Deletes the ephemeral GHCR token from SSM and runs `curl` smoke tests.
- **`.github/workflows/drill-and-recover.yml`**: Manual `workflow_dispatch` to run `failure-drill` or force-recover `app1` / `app2` / all via SSM.

---

## Operations Runbook

| Symptom               | Likely cause                                      | Action                                                                               |
| --------------------- | ------------------------------------------------- | ------------------------------------------------------------------------------------ |
| App 502/504 via LB    | App container down on one/both servers            | Check `/var/log/selfheal.log` via SSM or run `drill-and-recover.yml` (`recover-all`) |
| Grafana shows no data | Prometheus target down                            | Prometheus → Targets; check SG allows 9100/8081 from control SG                      |
| `InstanceDown` alert  | EC2 stopped / unreachable                         | `aws ec2 describe-instances`; restart instance; re-run `deploy.yml`                  |
| `DiskSpaceLow`        | Logs/images filling disk                          | `docker system prune -af` via SSM; compose log rotation limits to 3 × 10 MB          |
| Deploy fails on SSM   | Instance still bootstrapping or SSM agent offline | Wait 1–2 min after `terraform apply`, check `aws ssm describe-instance-information`  |
| Terraform lock error  | Stale DynamoDB lock                               | Confirm no local apply running; `terraform force-unlock <LOCK_ID>`                   |

---

## Cost & Cleanup

- 3 × EC2 (`t3.small` control + 2 × `t3.micro` apps, ~$0.01–0.02/hr each) + 3 × 20 GiB gp3 (60 GiB ≈ $0.008/hr) → roughly **$0.05/hr (~$1.20/day)** if destroyed the same day.
- **Always destroy after demoing:**

```bash
cd terraform/envs/prod
terraform destroy
```

- Keep the S3 state bucket (costs cents) or delete it too (`cd terraform/global/s3_backend && terraform destroy`).
