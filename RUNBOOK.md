# RUNBOOK — Infrastructure Automation & Self-Healing Application Platform

**Region:** `ap-south-1` (Mumbai) · **Account:** `570934197541` · **Repo:** `Pratik02-07/Infra-Automation-Self-Healing-Application`

This is the exact, ordered procedure to run and demo the project. It assumes Windows + PowerShell for Terraform/AWS commands and WSL (Ubuntu) for the Bash failure drills.

---

## 0. Current state (checked 2026-12-02)

| Item | Status |
|---|---|
| S3 state bucket `infra-automation-self-healing-app-tfstate-bucket` | **not created yet** — bootstrap via `terraform/global/s3_backend` |
| DynamoDB lock `infra-automation-self-healing-app-tf-locks` | **not created yet** — same bootstrap |
| EC2: `control`, `app1`, `app2` | destroyed — nothing running, nothing billed |
| SSM agents | n/a — no instances |
| App / Nginx / Prometheus / Grafana | **not deployed yet** (port 80 refused, no SSM params) |
| GitHub Actions deploy | **not run yet** |
| Local git | uncommitted: ap-south-1 fixes + `envs/prod` restructure + docs — review, commit, push |

Values below are from the **previous** run (everything destroyed — Part B
recreates it; always re-read current values with `terraform output`):

- Control public IP: `13.206.206.72` *(will change)*
- Control instance ID: `i-0d227fafc022ab4cc` *(will change)*
- GitHub Actions role: `arn:aws:iam::570934197541:role/prod-github-actions-cd` *(recreated on next apply, same name)*

---

## Part A — Deploy the application (continue from current state)

### A1. Open a terminal and set the region

```powershell
cd "E:\PRATIK\Coding\AWS-DevOps\Arbor-project\Infrastructure Automation and Self-Healing Application Platform"
$env:AWS_REGION = "ap-south-1"
aws sts get-caller-identity
```

Confirm the account is `570934197541`.

### A2. Refresh `admin_cidr` (your IP rotates)

Your ISP changes your public IPv4, and the security groups only allow the address that was current at `apply` time. Get the current one:

```powershell
(Invoke-RestMethod "https://api.ipify.org?format=json").ip
```

Edit `terraform\envs\prod\terraform.tfvars` and set:

```hcl
admin_cidr = "<that-ip>/32"
```

Then apply only the security-group change:

```powershell
cd terraform/envs/prod
terraform plan
terraform apply -auto-approve
```

Expected: two security groups updated in place, nothing replaced.

> If you skip this, the app on port 80 still works (it is public), but Grafana/Prometheus/Alertmanager will time out.

### A3. Confirm infrastructure and capture outputs

```powershell
terraform output
terraform output -raw github_actions_role_arn
terraform output -raw lb_url
```

Expected role ARN: `arn:aws:iam::570934197541:role/prod-github-actions-cd`.

Confirm all three hosts are registered with SSM:

```powershell
aws ssm describe-instance-information --region ap-south-1 `
  --query "InstanceInformationList[].{Id:InstanceId,Ping:PingStatus}" --output table
```

### A4. Add GitHub repository secrets

GitHub → repo → **Settings → Secrets and variables → Actions → New repository secret**:

| Secret | Value |
|---|---|
| `AWS_ROLE_ARN` | `arn:aws:iam::570934197541:role/prod-github-actions-cd` |
| `GRAFANA_ADMIN_PASSWORD` | a strong password (12+ chars) |
| `SLACK_WEBHOOK_URL` | optional; a placeholder is used if omitted |

No repository variables are required — the workflows now default to `ap-south-1` / `prod`.
Optionally set `AWS_REGION=ap-south-1` and `ENV_NAME=prod` under **Variables**.

> The OIDC trust only accepts `repo:Pratik02-07/Infra-Automation-Self-Healing-Application:ref:refs/heads/main`.
> Run the workflow from `main`, with that exact repository name.

### A5. Commit and push (this triggers the deploy)

```powershell
cd ..\..\..    # back to the project root (terraform/envs/prod -> root)
git add -A
git commit -m "refactor(terraform): move to envs/prod layout with centralised config, ap-south-1"
git push origin main
```

The push touches `scripts/` and `.github/workflows/`, so **Build and Deploy Platform** starts automatically.
If you push before the secrets exist, the deploy job fails at the OIDC step — add the secrets and re-run the job.

### A6. Watch the pipeline

GitHub → **Actions → Build and Deploy Platform → Run** (or the run started by your push). Expected ~6–10 minutes:

1. Build `app/` and push `ghcr.io/pratik02-07/demo-app:<sha>` + `:latest`
2. Assume the AWS role via GitHub OIDC (no static AWS keys)
3. Write Grafana/Slack/GHCR secrets to SSM Parameter Store (`SecureString`)
4. Discover the control and app instances by Terraform tags
5. Deploy the app servers: Docker app, Node Exporter, cAdvisor, self-heal timer
6. Deploy the control node: Nginx LB, Prometheus, Alertmanager, Grafana
7. Smoke-test the LB and Prometheus

### A7. Verify

```powershell
cd terraform/envs/prod    # outputs live in the environment root
terraform output -raw lb_url
$ip = terraform output -raw control_public_ip
1..6 | ForEach-Object { curl.exe -s "http://$ip/health"; Write-Output "" }
```

The `host` value must alternate between two container IDs — that is Nginx round-robin across app1 and app2.

| URL | Expected |
|---|---|
| `http://<control-ip>/` | Demo app; hostname changes on refresh |
| `http://<control-ip>/nginx-health` | `healthy` |
| `http://<control-ip>:3000` | Grafana — `admin` / `GRAFANA_ADMIN_PASSWORD`; dashboard auto-provisioned |
| `http://<control-ip>:9090` | Prometheus → Status → Targets: **3 node + 3 cadvisor targets UP** |
| `http://<control-ip>:9093` | Alertmanager UI |

If only the `:3000` / `:9090` / `:9093` URLs fail, `admin_cidr` is stale — repeat A2.

### A8. Failure drills (self-healing proof)

From WSL:

```bash
cd "/mnt/e/PRATIK/Coding/AWS-DevOps/Arbor-project/Infrastructure Automation and Self-Healing Application Platform"
export AWS_REGION=ap-south-1 ENV_NAME=prod
bash scripts/failure-drill.sh
```

- **Drill 1:** stops `demo-app` on app1, waits 90 s, prints `/var/log/selfheal.log` and `docker ps`. The `selfheal.timer` recreates the container and the LB health check recovers.
- **Drill 2:** fills app2's root filesystem to ~85% (`FILL_TARGET_PCT`), you watch `DiskSpaceLow` in Grafana/Alertmanager, then press **Enter** to clean up.
- Skip drill 2 with `NON_INTERACTIVE=true bash scripts/failure-drill.sh`.

Alternative: GitHub → **Actions → Failure Drill and Recovery → Run workflow**, choose `failure-drill`, `recover-app1`, `recover-app2`, or `recover-all`.

### A9. Teardown (stop the bill)

Roughly **$0.05/hour (~$1.20/day)** for 1×t3.small + 2×t3.micro + 60 GiB gp3.

```powershell
cd terraform/envs/prod
terraform destroy
```

Termination protection is off by default, so destroy succeeds. Then optionally remove the backend:

```powershell
cd ../../global/s3_backend
terraform destroy -var force_destroy=true   # empties + deletes the state bucket
# (or by hand: aws s3 rb s3://infra-automation-self-healing-app-tfstate-bucket --force
#            aws dynamodb delete-table --table-name infra-automation-self-healing-app-tf-locks --region ap-south-1)
```

> Only run the backend teardown **after** `destroy` succeeds. The bucket holds your state.

---

## Part B — Full clean rebuild (repeatable demo)

Use this if you want to demonstrate the whole lifecycle from zero.

### B1. Destroy existing infrastructure

```powershell
cd terraform/envs/prod
terraform destroy
```

> If the state backend does not exist yet (fresh clone, or you tore it down in A9),
> skip B1 — there is no state to destroy — and start at **B2**.

### B2. Recreate the remote backend (from code, not raw AWS CLI)

```powershell
cd ../../global/s3_backend
terraform init
terraform apply
```

This creates `infra-automation-self-healing-app-tfstate-bucket` (versioned,
AES-256, public access blocked) and `infra-automation-self-healing-app-tf-locks`
in `ap-south-1`. The names it prints match `envs/prod/backend.hcl` — the single
source of truth for the backend.

```powershell
cd ../../envs/prod
```

### B3. Review `terraform/envs/prod/terraform.tfvars`

```hcl
aws_region                  = "ap-south-1"
env_name                    = "prod"
owner                       = "pratik"
key_name                    = "CloudOps" # optional break-glass SSH; SSM is preferred
admin_cidr                  = "<your-current-ip>/32"
instance_type_control       = "t3.small"
instance_type_app           = "t3.micro"
root_volume_size            = 20
github_repo                 = "Pratik02-07/Infra-Automation-Self-Healing-Application"
github_branch               = "main"
create_github_oidc_provider = false
```

`github_repo` must be `owner/repo`, **not** a URL. `create_github_oidc_provider = false` because the provider already exists in this account.

### B4. Provision

```powershell
terraform init -backend-config backend.hcl
terraform plan -out=tfplan
terraform apply tfplan
terraform output
```

### B5. Wait for SSM, then redeploy

```powershell
aws ssm describe-instance-information --region ap-south-1 `
  --query "InstanceInformationList[].{Id:InstanceId,Ping:PingStatus}" --output table
```

All three must be `Online`. Then re-run **Build and Deploy Platform** from the Actions tab (the repository secrets do not change).

### B6. Verify and drill

Repeat A7 and A8.

---

## Part C — Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `EntityAlreadyExists ... token.actions.githubusercontent.com` | GitHub OIDC provider already exists | `create_github_oidc_provider = false` |
| `BucketAlreadyExists` | S3 name taken globally | Use a unique name, update `terraform/global/s3_backend/variables.tf` + `envs/prod/backend.hcl`, redo B2 |
| `terraform init` asks to migrate state | Backend config changed | `terraform init -reconfigure -backend-config backend.hcl` |
| Workflow fails at "Assume AWS IAM Role via OIDC" | Missing/wrong `AWS_ROLE_ARN`, or repo/branch mismatch | Check the secret and that the run is on `main` |
| Workflow fails with `InvalidInstanceId` | SSM agent not online yet | Wait 2–3 min, re-run the job |
| Workflow fails at app/control deploy | Bootstrap not finished | The script waits up to 10 min for `/var/log/bootstrap-done`; check the SSM command output |
| `AccessDenied` on `ssm:SendCommand` | `github_repo` is a URL or wrong case | Must be `Pratik02-07/Infra-Automation-Self-Healing-Application` |
| Grafana/Prometheus time out | `admin_cidr` does not match your current IP | Update `terraform.tfvars`, `terraform apply` |
| `No match for argument: awscli` | Old `host-common.sh` in the repo | Push the latest `scripts/host-common.sh` (uses `awscli-2`) |
| GHCR `denied` during pull | Actions/package permissions | Settings → Actions → General → Workflow permissions → Read and write |
| Disk drill never fires `DiskSpaceLow` | `FILL_TARGET_PCT` too low, or root volume larger than expected | Default fills to 85%; check `df -h /` in the SSM output |
| `terraform output` empty | Run from the project root instead of `terraform/envs/prod/` | `cd terraform/envs/prod` first |

### Optional: dashboard access without opening ports

If your IP keeps changing, install the Session Manager plugin and tunnel instead:

```powershell
aws ssm start-session --region ap-south-1 --target i-0d227fafc022ab4cc `
  --document-name AWS-StartPortForwardingSession `
  --parameters '{"portNumber":["3000"],"localPortNumber":["3000"]}'
```

Then open `http://localhost:3000`. Repeat with `9090` / `9093` in separate terminals.
The plugin is a one-time install from the AWS Session Manager Plugin download page.

---

## Part D — 5-minute interview demo script

1. **Load balancer:** open `http://<control-ip>/`, refresh 5–6 times, point out the hostname alternating between app servers.
2. **Monitoring:** Grafana dashboard (CPU, memory, disk, container memory) and Prometheus → Targets (all UP).
3. **Self-healing:** run Drill 1, then show `tail -n 15 /var/log/selfheal.log` and the healthy LB.
4. **Alerting:** show the `ContainerDown` alert in Alertmanager and the resolve notification in Slack.
5. **Security story:** no SSH keys in CI, no long-lived AWS credentials — GitHub OIDC → short-lived role → SSM Run Command; hosts are private to the control node's security group; dashboards restricted to the admin CIDR.
6. **IaC story:** remote state in S3 with DynamoDB locking (partial backend config — bucket/key/table live in one file, `backend.hcl`), one environment as a directory (`envs/prod`) whose root holds only module wiring, all variables declared and validated in a single file, one tag map applied by `provider.default_tags`, reusable modules (VPC, SG, IAM, EC2), `terraform plan` before apply.

---

## Cost and timing

| Item | Value |
|---|---|
| Apply | ~2–3 minutes |
| First GitHub deploy | ~6–10 minutes |
| Running cost | ~$0.05/hour (~$1.20/day) |
| Destroy | ~1–2 minutes |
