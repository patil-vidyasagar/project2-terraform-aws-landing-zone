variable "account_name" {
  description = "Short name for this account (used in bucket names)"
  type        = string
}

variable "account_id" {
  description = "12-digit AWS account ID"
  type        = string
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
variable "enable_detection_services" {
  description = "Enable GuardDuty and Security Hub. Not supported by fakecloud; set true only against real AWS."
  type        = bool
  default     = false
}