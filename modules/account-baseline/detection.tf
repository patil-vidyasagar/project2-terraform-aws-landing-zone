# --- GuardDuty (code-only; not implemented in fakecloud) ---

resource "aws_guardduty_detector" "main" {
  count  = var.enable_detection_services ? 1 : 0
  enable = true
  tags   = merge(var.tags, { Name = "guardduty-${var.account_name}" })
}

# --- Security Hub (code-only; not implemented in fakecloud) ---

resource "aws_securityhub_account" "main" {
  count = var.enable_detection_services ? 1 : 0
}

resource "aws_securityhub_standards_subscription" "cis" {
  count         = var.enable_detection_services ? 1 : 0
  standards_arn = "arn:aws:securityhub:::ruleset/cis-aws-foundations-benchmark/v/1.2.0"
  depends_on    = [aws_securityhub_account.main]
}