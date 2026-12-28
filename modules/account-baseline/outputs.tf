output "log_archive_bucket_arn" {
  value = aws_s3_bucket.log_archive.arn
}

output "log_archive_bucket_name" {
  value = aws_s3_bucket.log_archive.id
}

output "cloudtrail_arn" {
  value = aws_cloudtrail.main.arn
}
output "config_recorder_name" {
  value = aws_config_configuration_recorder.main.name
}