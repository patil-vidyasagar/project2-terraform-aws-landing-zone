output "organization_id" {
  value = aws_organizations_organization.this.id
}

output "root_id" {
  value = aws_organizations_organization.this.roots[0].id
}

output "ou_ids" {
  value = { for k, v in aws_organizations_organizational_unit.this : k => v.id }
}
output "scp_ids" {
  value = { for k, v in aws_organizations_policy.this : k => v.id }
}

output "scp_attachment_ids" {
  value = { for k, v in aws_organizations_policy_attachment.this : k => v.id }
}