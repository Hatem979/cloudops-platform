variable "name_prefix" {
  description = "Prefix used for naming AWS resources"
  type        = string
}

variable "vpc_id" {
  description = "ID of the VPC the security groups belong to"
  type        = string
}

variable "common_tags" {
  description = "Common tags applied to AWS resources"
  type        = map(string)
  default     = {}
}

variable "app_port" {
  description = "Port the application listens on "
  type        = number
  default     = 80

  validation {
    condition     = var.app_port >= 1 && var.app_port <= 65535
    error_message = "app_port must be between 1 and 65535."
  }
}

variable "db_port" {
  description = "Port the database listens on"
  type        = number
  default     = 3306

  validation {
    condition     = var.db_port >= 1 && var.db_port <= 65535
    error_message = "db_port must be between 1 and 65535."
  }
}

variable "enable_ssm_access" {
  description = "Attach AmazonSSMManagedInstanceCore so instances can be reached via SSM Session Manager"
  type        = bool
  default     = true
}

variable "enable_cloudwatch_agent" {
  description = "Attach CloudWatchAgentServerPolicy so the CloudWatch Agent can send metrics and logs"
  type        = bool
  default     = true
}

variable "kms_deletion_window_in_days" {
  description = "Waiting period in days before the KMS key is deleted after a deletion request"
  type        = number
  default     = 30

  validation {
    condition     = var.kms_deletion_window_in_days >= 7 && var.kms_deletion_window_in_days <= 30
    error_message = "kms_deletion_window_in_days must be between 7 and 30."
  }
}

variable "kms_rotation_period_in_days" {
  description = "Automatic rotation period in days for the KMS key"
  type        = number
  default     = 365

  validation {
    condition     = var.kms_rotation_period_in_days >= 90 && var.kms_rotation_period_in_days <= 2560
    error_message = "kms_rotation_period_in_days must be between 90 and 2560."
  }
}

variable "db_secret_arn" {
  description = "ARN of the Secrets Manager secret the app may read (null disables the policy)"
  type        = string
  default     = null
}

variable "enable_db_secret_access" {
  description = "Grant the EC2 role read access to the database secret. Separate from db_secret_arn because count cannot depend on a value known only after apply"
  type        = bool
  default     = false
}


variable "aws_region" {
  description = "AWS region, used to scope the KMS ViaService condition"
  type        = string
  default     = "us-east-1"
}
