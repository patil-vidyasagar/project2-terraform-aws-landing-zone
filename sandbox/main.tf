resource "aws_iam_role" "smoke_test" {
  name = "tf-localstack-smoke-test"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })

  tags = {
    Environment = "dev"
    Owner       = "patil-v"
    CostCenter  = "portfolio"
  }
}

output "smoke_role_arn" {
  value = aws_iam_role.smoke_test.arn
}