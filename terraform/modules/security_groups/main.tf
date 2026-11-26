# Control node: public LB + dashboards (restricted to admin CIDR) + SSH break-glass
resource "aws_security_group" "control" {
  name        = "${var.env_name}-control-sg"
  description = "Control node: nginx LB, dashboards, SSH"
  vpc_id      = var.vpc_id

  ingress {
    description = "HTTP (Nginx load balancer)"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "SSH break-glass (prefer SSM Session Manager)"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.admin_cidr]
  }

  ingress {
    description = "Grafana"
    from_port   = var.grafana_port
    to_port     = var.grafana_port
    protocol    = "tcp"
    cidr_blocks = [var.admin_cidr]
  }

  ingress {
    description = "Prometheus"
    from_port   = var.prometheus_port
    to_port     = var.prometheus_port
    protocol    = "tcp"
    cidr_blocks = [var.admin_cidr]
  }

  ingress {
    description = "Alertmanager"
    from_port   = var.alertmanager_port
    to_port     = var.alertmanager_port
    protocol    = "tcp"
    cidr_blocks = [var.admin_cidr]
  }

  egress {
    description = "All outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, {
    Name = "${var.env_name}-control-sg"
  })
}

# App servers: app + exporter ports reachable ONLY from the control node SG
resource "aws_security_group" "app" {
  name        = "${var.env_name}-app-sg"
  description = "App servers: app + metrics from control node only"
  vpc_id      = var.vpc_id

  ingress {
    description = "SSH break-glass (prefer SSM Session Manager)"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.admin_cidr]
  }

  ingress {
    description     = "Application traffic from control node"
    from_port       = var.app_port
    to_port         = var.app_port
    protocol        = "tcp"
    security_groups = [aws_security_group.control.id]
  }

  ingress {
    description     = "Node Exporter scrape from control node"
    from_port       = var.node_exporter_port
    to_port         = var.node_exporter_port
    protocol        = "tcp"
    security_groups = [aws_security_group.control.id]
  }

  ingress {
    description     = "cAdvisor scrape from control node"
    from_port       = var.cadvisor_port
    to_port         = var.cadvisor_port
    protocol        = "tcp"
    security_groups = [aws_security_group.control.id]
  }

  egress {
    description = "All outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, {
    Name = "${var.env_name}-app-sg"
  })
}
