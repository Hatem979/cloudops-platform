variable "name_prefix" {
  description = "Prefix used for naming AWS resources"
  type        = string
}

variable "common_tags" {
  description = "Common tags applied to AWS resources"
  type        = map(string)
  default     = {}
}

variable "domain_name" {
  description = "Root domain name for the hosted zone"
  type        = string
}
