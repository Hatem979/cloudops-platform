variable "name_prefix" {
  description = "Prefix used for naming AWS resources"
  type        = string
}

variable "project_name" {
  description = "Project name shown on the web page"
  type        = string
}

variable "common_tags" {
  description = "Common tags applied to AWS resources"
  type        = map(string)
  default     = {}
}

variable "ami_id" {
  description = "AMI ID for the EC2 instances"
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t3.micro"
}

variable "app_port" {
  description = "Port the application (Nginx) listens on"
  type        = number
  default     = 80

  validation {
    condition     = var.app_port >= 1 && var.app_port <= 65535
    error_message = "app_port must be between 1 and 65535."
  }
}

variable "private_app_subnet_ids" {
  description = "Private application subnet IDs for the Auto Scaling Group"
  type        = list(string)
}

variable "app_security_group_id" {
  description = "ID of the application security group"
  type        = string
}

variable "ec2_instance_profile_name" {
  description = "Name of the IAM instance profile from the security module"
  type        = string
}

variable "kms_key_arn" {
  description = "ARN of the KMS Customer Managed Key used to encrypt the root EBS volume"
  type        = string
}

variable "target_group_arn" {
  description = "ARN of the ALB target group to attach the Auto Scaling Group to"
  type        = string
}

variable "root_volume_size" {
  description = "Size of the root EBS volume in GiB"
  type        = number
  default     = 16
}

variable "asg_min_size" {
  description = "Minimum number of instances in the Auto Scaling Group"
  type        = number
  default     = 2
}

variable "asg_desired_capacity" {
  description = "Desired number of instances in the Auto Scaling Group"
  type        = number
  default     = 2

  validation {
    condition     = var.asg_desired_capacity >= var.asg_min_size && var.asg_desired_capacity <= var.asg_max_size
    error_message = "asg_desired_capacity must be between asg_min_size and asg_max_size."
  }
}

variable "asg_max_size" {
  description = "Maximum number of instances in the Auto Scaling Group"
  type        = number
  default     = 4
}

variable "asg_cpu_target" {
  description = "Target average CPU utilization percentage for target tracking scaling"
  type        = number
  default     = 60

  validation {
    condition     = var.asg_cpu_target > 0 && var.asg_cpu_target <= 100
    error_message = "asg_cpu_target must be between 1 and 100."
  }
}

variable "health_check_grace_period" {
  description = "Seconds after launch before the ASG starts checking instance health (covers apt + pip install in user_data)"
  type        = number
  default     = 600
}

variable "log_retention_in_days" {
  description = "Retention in days for the Nginx CloudWatch log groups"
  type        = number
  default     = 14
}

variable "aws_region" {
  description = "AWS region the instances run in"
  type        = string
}

variable "db_host" {
  description = "Hostname of the RDS instance"
  type        = string
}

variable "db_port" {
  description = "Port the database listens on"
  type        = number
  default     = 3306
}

variable "db_name" {
  description = "Name of the initial database"
  type        = string
  default     = "cloudops"
}

variable "db_secret_arn" {
  description = "ARN of the Secrets Manager secret holding the database credentials"
  type        = string
}
