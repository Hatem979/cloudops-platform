variable "aws_region" {
  description = "AWS region for the infrastructure"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Project name"
  type        = string
  default     = "cloudops-platform"
}

variable "environment" {
  description = "Deployment environment"
  type        = string
  default     = "dev"
}

variable "availability_zones" {
  description = "Two Availability Zones for high availability"
  type        = list(string)

  validation {
    condition = (
      length(var.availability_zones) == 2 &&
      length(distinct(var.availability_zones)) == 2
    )
    error_message = "Exactly two unique Availability Zones are required."
  }
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.20.0.0/16"
}

variable "public_subnet_cidrs" {
  description = "Public subnet CIDRs"
  type        = list(string)
}

variable "private_app_subnet_cidrs" {
  description = "Private application subnet CIDRs"
  type        = list(string)
}

variable "private_db_subnet_cidrs" {
  description = "Private database subnet CIDRs"
  type        = list(string)
}

variable "enable_ssm_access" {
  description = "Allow SSM Session Manager access to EC2 instances"
  type        = bool
  default     = true
}

variable "enable_cloudwatch_agent" {
  description = "Allow the CloudWatch Agent on EC2 instances to send metrics and logs"
  type        = bool
  default     = true
}

variable "kms_deletion_window_in_days" {
  description = "Waiting period in days before the KMS key is deleted after a deletion request"
  type        = number
  default     = 30
}

variable "kms_rotation_period_in_days" {
  description = "Automatic rotation period in days for the KMS key"
  type        = number
  default     = 365
}

variable "app_port" {
  description = "Port the application listens on"
  type        = number
  default     = 80
}

variable "alb_enable_deletion_protection" {
  description = "Enable deletion protection on the ALB"
  type        = bool
  default     = false
}

variable "ami_id" {
  description = "AMI ID for the EC2 instances (Ubuntu Server 26.04 LTS, x86_64, us-east-1)"
  type        = string
  default     = "ami-0864a011ed449f3f0"
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t3.micro"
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
}

variable "domain_name" {
  description = "Root domain name for the project"
  type        = string
  default     = "hatem99.cv"
}

variable "db_port" {
  description = "Port the database listens on"
  type        = number
  default     = 3306
}

variable "db_multi_az" {
  description = "Whether the database deploys a standby replica in another AZ"
  type        = bool
  default     = true
}

variable "db_deletion_protection" {
  description = "Whether deletion protection is enabled on the database"
  type        = bool
  default     = false
}

variable "alert_email" {
  description = "Email address that receives CloudWatch alarm notifications"
  type        = string
}

variable "enable_nat_gateways" {
  description = "Create NAT gateways (the most expensive idle resource). Set false while the platform is off"
  type        = bool
  default     = true
}

variable "origin_header_secret" {
  description = "Secret CloudFront sends to the ALB in the X-Origin-Verify header. Set it in terraform.tfvars (gitignored), never commit it"
  type        = string
  sensitive   = true
}
