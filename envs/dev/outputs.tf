output "organization_id" {
  value = module.org.organization_id
}

output "root_id" {
  value = module.org.root_id
}

output "ou_ids" {
  value = module.org.ou_ids
}

output "scp_ids" {
  value = module.org.scp_ids
}
output "log_archive_bucket_arn" {
  value = module.account_baseline.log_archive_bucket_arn
}

output "cloudtrail_arn" {
  value = module.account_baseline.cloudtrail_arn
}
output "config_recorder_name" {
  value = module.account_baseline.config_recorder_name
}
output "oidc_provider_arn" {
  value = module.iam_oidc.oidc_provider_arn
}

output "deploy_role_arns" {
  value = module.iam_oidc.deploy_role_arns
}