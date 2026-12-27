variable "name_prefix" {
  description = "Prefix used for naming resources"
  type        = string
}

variable "common_tags" {
  description = "Common tags applied to all resources"
  type        = map(string)
}

variable "aws_region" {
  description = "AWS region, used for dashboard widgets"
  type        = string
}

variable "notification_email" {
  description = "Email address that receives alarm notifications"
  type        = string
  default     = null
}

variable "alb_arn_suffix" {
  description = "ARN suffix of the ALB, used as the LoadBalancer metric dimension"
  type        = string
}

variable "target_group_arn_suffix" {
  description = "ARN suffix of the target group, used as the TargetGroup metric dimension"
  type        = string
}

variable "autoscaling_group_name" {
  description = "Name of the app Auto Scaling Group"
  type        = string
}

variable "db_instance_id" {
  description = "Identifier of the RDS instance"
  type        = string
}


variable "app_log_group_name" {
  description = "CloudWatch log group holding the Flask app logs"
  type        = string
}

variable "monthly_budget_usd" {
  description = "Monthly cost budget in USD; alerts at 80% actual and 100% forecasted"
  type        = number
  default     = 150
}
