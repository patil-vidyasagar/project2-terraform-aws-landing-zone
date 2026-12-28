resource "aws_organizations_organization" "this" {
  feature_set = "ALL"

  enabled_policy_types = [
    "SERVICE_CONTROL_POLICY",
  ]
}

locals {
  ou_names = ["Sandbox", "Dev", "Staging", "Prod", "Security"]
}

resource "aws_organizations_organizational_unit" "this" {
  for_each  = toset(local.ou_names)
  name      = each.value
  parent_id = aws_organizations_organization.this.roots[0].id
  tags      = merge(var.tags, { Name = each.value })
}
