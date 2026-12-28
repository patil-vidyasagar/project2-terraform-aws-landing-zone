module "org" {
  source = "../../modules/org"

  tags = {
    Environment = "management"
    Owner       = "patil-vidyasagar"
    CostCenter  = "portfolio"
  }
}
module "account_baseline" {
  source = "../../modules/account-baseline"

  account_name = "dev"
  account_id   = "123456789012"

  tags = {
    Environment = "management"
    Owner       = "patil-vidyasagar"
    CostCenter  = "portfolio"
  }
}
module "iam_oidc" {
  source = "../../modules/iam-oidc"

  tags = {
    Environment = "management"
    Owner       = "patil-vidyasagar"
    CostCenter  = "portfolio"
  }
}