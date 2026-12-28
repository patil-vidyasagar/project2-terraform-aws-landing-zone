# --- IAM role for AWS Config ---

resource "aws_iam_role" "config" {
  name = "config-recorder-role-${var.account_name}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "config.amazonaws.com" }
    }]
  })

  tags = merge(var.tags, { Name = "config-recorder-role-${var.account_name}" })
}

resource "aws_iam_role_policy_attachment" "config_managed" {
  role       = aws_iam_role.config.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWS_ConfigRole"
}

# --- Config recorder ---

resource "aws_config_configuration_recorder" "main" {
  name     = "org-config-recorder-${var.account_name}"
  role_arn = aws_iam_role.config.arn

  recording_group {
    all_supported                 = true
    include_global_resource_types = true
  }
}

# --- Delivery channel to the central log bucket ---

resource "aws_config_delivery_channel" "main" {
  name           = "org-config-channel-${var.account_name}"
  s3_bucket_name = aws_s3_bucket.log_archive.id
  s3_key_prefix  = "config"

  snapshot_delivery_properties {
    delivery_frequency = "Six_Hours"
  }

  depends_on = [aws_config_configuration_recorder.main]
}

# --- Start the recorder ---

resource "aws_config_configuration_recorder_status" "main" {
  name       = aws_config_configuration_recorder.main.name
  is_enabled = true

  depends_on = [aws_config_delivery_channel.main]
}