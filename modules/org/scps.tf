locals {
  scps = {
    deny-root = jsonencode({
      Version = "2012-10-17"
      Statement = [{
        Sid       = "DenyRootUserActions"
        Effect    = "Deny"
        Action    = "*"
        Resource  = "*"
        Condition = { StringLike = { "aws:PrincipalArn" = "arn:aws:iam::*:root" } }
      }]
    })

    region-lock = jsonencode({
      Version = "2012-10-17"
      Statement = [{
        Sid    = "DenyOutsideApprovedRegions"
        Effect = "Deny"
        NotAction = [
          "iam:*", "sts:*", "organizations:*", "cloudfront:*",
          "route53:*", "support:*", "budgets:*", "account:*", "cloudtrail:*"
        ]
        Resource  = "*"
        Condition = { StringNotEquals = { "aws:RequestedRegion" = ["ap-south-1", "us-east-1"] } }
      }]
    })

    deny-public-s3 = jsonencode({
      Version = "2012-10-17"
      Statement = [
        {
          Sid       = "DenyPublicBucketAcl"
          Effect    = "Deny"
          Action    = "s3:PutBucketAcl"
          Resource  = "*"
          Condition = { StringEquals = { "s3:x-amz-acl" = ["public-read", "public-read-write", "authenticated-read"] } }
        },
        {
          Sid       = "DenyPublicAccessBlockDisable"
          Effect    = "Deny"
          Action    = "s3:PutBucketPublicAccessBlock"
          Resource  = "*"
          Condition = { Bool = { "s3:BlockPublicAcls" = "false" } }
        }
      ]
    })

    require-tags = jsonencode({
      Version = "2012-10-17"
      Statement = [
        {
          Sid       = "RequireEnvironmentTag"
          Effect    = "Deny"
          Action    = ["ec2:RunInstances", "ec2:CreateVolume", "s3:CreateBucket", "rds:CreateDBInstance", "rds:CreateDBCluster", "dynamodb:CreateTable", "lambda:CreateFunction", "iam:CreateRole", "ecs:CreateCluster", "ecs:CreateService", "eks:CreateCluster"]
          Resource  = "*"
          Condition = { Null = { "aws:RequestTag/Environment" = "true" } }
        },
        {
          Sid       = "RequireOwnerTag"
          Effect    = "Deny"
          Action    = ["ec2:RunInstances", "ec2:CreateVolume", "s3:CreateBucket", "rds:CreateDBInstance", "rds:CreateDBCluster", "dynamodb:CreateTable", "lambda:CreateFunction", "iam:CreateRole", "ecs:CreateCluster", "ecs:CreateService", "eks:CreateCluster"]
          Resource  = "*"
          Condition = { Null = { "aws:RequestTag/Owner" = "true" } }
        },
        {
          Sid       = "RequireCostCenterTag"
          Effect    = "Deny"
          Action    = ["ec2:RunInstances", "ec2:CreateVolume", "s3:CreateBucket", "rds:CreateDBInstance", "rds:CreateDBCluster", "dynamodb:CreateTable", "lambda:CreateFunction", "iam:CreateRole", "ecs:CreateCluster", "ecs:CreateService", "eks:CreateCluster"]
          Resource  = "*"
          Condition = { Null = { "aws:RequestTag/CostCenter" = "true" } }
        }
      ]
    })
  }

  scp_attachments = {
    for pair in setproduct(local.ou_names, keys(local.scps)) :
    "${pair[0]}/${pair[1]}" => { ou = pair[0], policy = pair[1] }
  }
}

resource "aws_organizations_policy" "this" {
  for_each = local.scps
  name     = each.key
  type     = "SERVICE_CONTROL_POLICY"
  content  = each.value
  tags     = merge(var.tags, { Name = each.key })

  depends_on = [aws_organizations_organization.this]
}

resource "aws_organizations_policy_attachment" "this" {
  for_each  = local.scp_attachments
  policy_id = aws_organizations_policy.this[each.value.policy].id
  target_id = aws_organizations_organizational_unit.this[each.value.ou].id
}