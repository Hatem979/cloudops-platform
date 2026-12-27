variable "name_prefix" {
  description = "Prefix used for naming AWS resources"
  type        = string
}

variable "common_tags" {
  description = "Common tags applied to AWS resources"
  type        = map(string)
  default     = {}
}

variable "aliases" {
  description = "Domain names served by the distribution"
  type        = list(string)
}

variable "origin_domain_name" {
  description = "Domain name of the ALB origin"
  type        = string
}

variable "certificate_arn" {
  description = "ARN of the ACM certificate (must be in us-east-1)"
  type        = string
}

variable "hosted_zone_id" {
  description = "ID of the Route 53 hosted zone for the alias records"
  type        = string
}

variable "price_class" {
  description = "CloudFront price class"
  type        = string
  default     = "PriceClass_100"

  validation {
    condition     = contains(["PriceClass_100", "PriceClass_200", "PriceClass_All"], var.price_class)
    error_message = "price_class must be PriceClass_100, PriceClass_200 or PriceClass_All."
  }
}

variable "origin_header_secret" {
  description = "Secret value sent to the origin in the X-Origin-Verify header (null disables it)"
  type        = string
  default     = null
  sensitive   = true
}

variable "enable_waf" {
  description = "Attach a WAF web ACL with AWS managed rules and rate limiting"
  type        = bool
  default     = true
}
