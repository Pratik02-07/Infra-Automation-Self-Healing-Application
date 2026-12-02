output "control_public_ip" {
  description = "Public IP of the control node (Nginx, Grafana, Prometheus, Alertmanager)"
  value       = module.ec2["control"].public_ip
}

output "control_instance_id" {
  value = module.ec2["control"].instance_id
}

output "app_public_ips" {
  description = "Public IPs of the two app servers"
  value = {
    app1 = module.ec2["app1"].public_ip
    app2 = module.ec2["app2"].public_ip
  }
}

output "app_private_ips" {
  description = "Private IPs used by Nginx upstreams and Prometheus scrape targets"
  value = {
    app1 = module.ec2["app1"].private_ip
    app2 = module.ec2["app2"].private_ip
  }
}

output "instance_ids" {
  value = {
    control = module.ec2["control"].instance_id
    app1    = module.ec2["app1"].instance_id
    app2    = module.ec2["app2"].instance_id
  }
}

output "lb_url" {
  description = "Load-balanced application URL"
  value       = "http://${module.ec2["control"].public_ip}"
}

output "grafana_url" {
  value = "http://${module.ec2["control"].public_ip}:${var.grafana_port}"
}

output "prometheus_url" {
  value = "http://${module.ec2["control"].public_ip}:${var.prometheus_port}"
}

output "alertmanager_url" {
  value = "http://${module.ec2["control"].public_ip}:${var.alertmanager_port}"
}

output "ssm_commands" {
  description = "Connect without SSH via SSM Session Manager"
  value = {
    control = "aws ssm start-session --target ${module.ec2["control"].instance_id}"
    app1    = "aws ssm start-session --target ${module.ec2["app1"].instance_id}"
    app2    = "aws ssm start-session --target ${module.ec2["app2"].instance_id}"
  }
}

output "github_actions_role_arn" {
  description = "IAM role ARN for GitHub Actions OIDC (set as AWS_ROLE_ARN in GitHub)"
  value       = module.iam.github_actions_role_arn
}
