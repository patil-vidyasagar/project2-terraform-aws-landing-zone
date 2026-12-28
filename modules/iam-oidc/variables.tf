variable "github_repo" {
  description = "GitHub repo in owner/name form"
  type        = string
  default     = "patil-vidyasagar/project2-terraform-aws-landing-zone"
}

variable "environments" {
  description = "Map of env name -> list of allowed OIDC subject claims. Null = sensible defaults for dev/prod."
  type        = map(list(string))
  default     = null
}

variable "tags" {
  description = "Common tags applied to all resources"
  type        = map(string)
  default = {
    Environment = "management"
    Owner       = "patil-vidyasagar"
    CostCenter  = "portfolio"
  }
}