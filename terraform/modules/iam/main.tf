data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  ssm_param_prefix  = "arn:aws:ssm:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:parameter/infrastructure-automation/${var.env_name}"
  github_oidc_arn   = var.github_repo == null ? null : (var.create_github_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : data.aws_iam_openid_connect_provider.github[0].arn)
  github_repo_parts = var.github_repo == null ? [] : split("/", var.github_repo)
  github_oidc_subs = var.github_repo == null ? [] : concat(
    [
      "repo:${var.github_repo}:ref:refs/heads/${var.github_branch}",
      "repo:${var.github_repo}:environment:*"
    ],
    var.github_owner_id != null && var.github_repo_id != null && length(local.github_repo_parts) == 2 ? [
      "repo:${local.github_repo_parts[0]}@${var.github_owner_id}/${local.github_repo_parts[1]}@${var.github_repo_id}:ref:refs/heads/${var.github_branch}",
      "repo:${local.github_repo_parts[0]}@${var.github_owner_id}/${local.github_repo_parts[1]}@${var.github_repo_id}:environment:*"
    ] : []
  )
}

# Least-privilege EC2 role: SSM Session Manager + CloudWatch agent + SSM Parameter read
resource "aws_iam_role" "ec2" {
  name = "${var.env_name}-ec2-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy_attachment" "cloudwatch" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

resource "aws_iam_role_policy" "ec2_ssm_parameters" {
  name = "${var.env_name}-ec2-ssm-parameters"
  role = aws_iam_role.ec2.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["ssm:GetParameter"]
      Resource = ["${local.ssm_param_prefix}/*"]
    }]
  })
}

resource "aws_iam_instance_profile" "ec2" {
  name = "${var.env_name}-ec2-profile"
  role = aws_iam_role.ec2.name
}

# GitHub Actions OIDC identity provider and deploy role (for CD via SSM)
resource "aws_iam_openid_connect_provider" "github" {
  count = var.github_repo != null && var.create_github_oidc_provider ? 1 : 0

  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1", "1c58a3a8518e8759bf075b76b750d4f2df264fcd"]

  tags = var.tags
}

data "aws_iam_openid_connect_provider" "github" {
  count = var.github_repo != null && !var.create_github_oidc_provider ? 1 : 0

  url = "https://token.actions.githubusercontent.com"
}

resource "aws_iam_role" "github_actions" {
  count = var.github_repo != null ? 1 : 0

  name = "${var.env_name}-github-actions-cd"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = local.github_oidc_arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
        }
        StringLike = {
          "token.actions.githubusercontent.com:sub" = local.github_oidc_subs
        }
      }
    }]
  })

  tags = var.tags
}

resource "aws_iam_role_policy" "github_actions_cd" {
  count = var.github_repo != null ? 1 : 0

  name = "${var.env_name}-github-actions-ssm-cd"
  role = aws_iam_role.github_actions[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["ec2:DescribeInstances"]
        Resource = ["*"]
      },
      {
        Effect   = "Allow"
        Action   = ["ssm:SendCommand"]
        Resource = ["arn:aws:ssm:${data.aws_region.current.name}::document/AWS-RunShellScript"]
      },
      {
        Effect   = "Allow"
        Action   = ["ssm:SendCommand"]
        Resource = ["arn:aws:ec2:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:instance/*"]
        Condition = {
          StringEquals = {
            "aws:ResourceTag/Project"     = var.project_tag
            "aws:ResourceTag/Environment" = var.env_name
          }
        }
      },
      {
        Effect   = "Allow"
        Action   = ["ssm:GetCommandInvocation", "ssm:ListCommandInvocations"]
        Resource = ["*"]
      },
      {
        Effect   = "Allow"
        Action   = ["ssm:PutParameter", "ssm:DeleteParameter", "ssm:GetParameter"]
        Resource = ["${local.ssm_param_prefix}/*"]
      }
    ]
  })
}
