variable "tags" {
  description = "Common tags applied to all resources"
  type        = map(string)
  default = {
    Environment = "management"
    Owner       = "patil-vidyasagar"
    CostCenter  = "portfolio"
  }
}