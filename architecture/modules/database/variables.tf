variable "name_prefix" {
  description = "Prefix used for naming AWS resources"
  type        = string
}

variable "common_tags" {
  description = "Common tags applied to AWS resources"
  type        = map(string)
  default     = {}
}

variable "private_db_subnet_ids" {
  description = "IDs of the private database subnets"
  type        = list(string)
}

variable "database_security_group_id" {
  description = "ID of the database security group"
  type        = string
}

variable "kms_key_arn" {
  description = "ARN of the KMS key used for storage and Performance Insights encryption"
  type        = string
}

variable "db_port" {
  description = "Port the database listens on"
  type        = number
  default     = 3306
}

variable "engine_version" {
  description = "MySQL engine version"
  type        = string
  default     = "8.4"
}

variable "instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t3.micro"
}

variable "allocated_storage" {
  description = "Allocated storage in GiB"
  type        = number
  default     = 20
}

variable "max_allocated_storage" {
  description = "Upper limit for storage autoscaling in GiB"
  type        = number
  default     = 100
}

variable "db_name" {
  description = "Name of the initial database"
  type        = string
  default     = "cloudops"
}

variable "master_username" {
  description = "Master username for the database"
  type        = string
  default     = "admin"
}

variable "multi_az" {
  description = "Whether to deploy a standby replica in another AZ"
  type        = bool
}

variable "backup_retention_period" {
  description = "Number of days to retain automated backups"
  type        = number
  default     = 7
}

variable "deletion_protection" {
  description = "Whether deletion protection is enabled"
  type        = bool
  default     = false
}

variable "skip_final_snapshot" {
  description = "Whether to skip the final snapshot when the instance is deleted"
  type        = bool
  default     = true
}

variable "enable_performance_insights" {
  description = "Whether Performance Insights is enabled (not supported on db.t3.micro/small)"
  type        = bool
  default     = false
}


variable "app_username" {
  description = "Least-privilege database user the application connects as"
  type        = string
  default     = "cloudops_app"
}
