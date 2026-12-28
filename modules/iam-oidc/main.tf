locals {
  environments = coalesce(var.environments, {
    dev = [
      "repo:${var.github_repo}:environment:dev",
      "repo:${var.github_repo}:ref:refs/heads/main",
    ]
    prod = [
      "repo:${var.github_repo}:environment:prod",
    ]
  })
}

resource "aws_iam_openid_connect_provider" "github" {
  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = [
    "6938fd4d98bab03faadb97b34396831e3780aea1",
    "1c58a3a8518e8759bf075b76b750d4f2df264fcd",
  ]
  tags = merge(var.tags, { Name = "github-actions-oidc" })
}

resource "aws_iam_role" "deploy" {
  for_each = local.environments

  name = "gha-deploy-${each.key}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRoleWithWebIdentity"
      Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
      Condition = {
        StringEquals = { "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com" }
        StringLike   = { "token.actions.githubusercontent.com:sub" = each.value }
      }
    }]
  })

  tags = merge(var.tags, {
    Name        = "gha-deploy-${each.key}"
    Environment = each.key
  })
}

resource "aws_iam_role_policy" "deploy" {
  for_each = local.environments

  name = "gha-deploy-${each.key}-policy"
  role = aws_iam_role.deploy[each.key].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "EnvLogBucketAccess"
        Effect = "Allow"
        Action = ["s3:ListBucket", "s3:GetObject", "s3:PutObject"]
        Resource = [
          "arn:aws:s3:::log-archive-${each.key}-*",
          "arn:aws:s3:::log-archive-${each.key}-*/*",
        ]
      },
      {
        Sid    = "ReadGovernanceState"
        Effect = "Allow"
        Action = [
          "cloudtrail:DescribeTrails",
          "cloudtrail:GetTrailStatus",
          "config:Describe*",
          "organizations:List*",
          "organizations:Describe*",
        ]
        Resource = "*"
      }
    ]
  })
}