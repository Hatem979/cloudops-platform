variable "name_prefix" {
  description = "Prefix used for naming AWS resources"
  type        = string
}

variable "common_tags" {
  description = "Common tags applied to AWS resources"
  type        = map(string)
  default     = {}
}

variable "vpc_id" {
  description = "ID of the VPC the target group belongs to"
  type        = string
}

variable "public_subnet_ids" {
  description = "Public subnet IDs for the ALB"
  type        = list(string)
}

variable "alb_security_group_id" {
  description = "ID of the ALB security group"
  type        = string
}

variable "app_port" {
  description = "Port the application listens on"
  type        = number
  default     = 80

  validation {
    condition     = var.app_port >= 1 && var.app_port <= 65535
    error_message = "app_port must be between 1 and 65535."
  }
}

variable "enable_deletion_protection" {
  description = "Enable deletion protection on the ALB"
  type        = bool
  default     = false
}

variable "health_check_path" {
  description = "Path used by the target group health check (app health, not DB health)"
  type        = string
  default     = "/api/health"
}

variable "certificate_arn" {
  description = "ARN of the ACM certificate for the HTTPS listener"
  type        = string
}

variable "hosted_zone_id" {
  description = "ID of the Route 53 hosted zone for the origin record (null skips the record)"
  type        = string
  default     = null
}

variable "origin_domain_name" {
  description = "Domain name pointing at the ALB, used as the CloudFront origin"
  type        = string
  default     = null
}

variable "origin_header_secret" {
  description = "Secret value CloudFront sends in the X-Origin-Verify header; requests without it get 403 (null disables the check)"
  type        = string
  default     = null
  sensitive   = true
}
