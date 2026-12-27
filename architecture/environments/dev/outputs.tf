output "vpc_id" {
  description = "VPC ID"
  value       = module.networking.vpc_id
}

output "vpc_cidr" {
  description = "VPC CIDR"
  value       = module.networking.vpc_cidr
}

output "availability_zones" {
  description = "Selected Availability Zones"
  value       = module.networking.availability_zones
}

output "public_subnet_ids" {
  description = "Public subnet IDs"
  value       = module.networking.public_subnet_ids
}

output "private_app_subnet_ids" {
  description = "Private application subnet IDs"
  value       = module.networking.private_app_subnet_ids
}

output "private_db_subnet_ids" {
  description = "Private database subnet IDs"
  value       = module.networking.private_db_subnet_ids
}

output "nat_gateway_ids" {
  description = "NAT Gateway IDs"
  value       = module.networking.nat_gateway_ids
}

output "alb_security_group_id" {
  description = "ALB security group ID"
  value       = module.security.alb_security_group_id
}

output "app_security_group_id" {
  description = "Application security group ID"
  value       = module.security.app_security_group_id
}

output "database_security_group_id" {
  description = "Database security group ID"
  value       = module.security.database_security_group_id
}

output "ec2_iam_role_name" {
  description = "IAM role name for EC2 app instances"
  value       = module.security.ec2_iam_role_name
}

output "ec2_iam_role_arn" {
  description = "IAM role ARN for EC2 app instances"
  value       = module.security.ec2_iam_role_arn
}

output "ec2_instance_profile_name" {
  description = "Instance profile name for EC2 app instances"
  value       = module.security.ec2_instance_profile_name
}

output "ec2_instance_profile_arn" {
  description = "Instance profile ARN for EC2 app instances"
  value       = module.security.ec2_instance_profile_arn
}

output "kms_key_id" {
  description = "KMS Customer Managed Key ID"
  value       = module.security.kms_key_id
}

output "kms_key_arn" {
  description = "KMS Customer Managed Key ARN"
  value       = module.security.kms_key_arn
}

output "kms_key_alias" {
  description = "KMS Customer Managed Key alias"
  value       = module.security.kms_key_alias
}

output "alb_arn" {
  description = "Application Load Balancer ARN"
  value       = module.alb.alb_arn
}

output "alb_dns_name" {
  description = "Application Load Balancer DNS name"
  value       = module.alb.alb_dns_name
}

output "target_group_arn" {
  description = "Application target group ARN"
  value       = module.alb.target_group_arn
}

output "launch_template_id" {
  description = "App launch template ID"
  value       = module.compute.launch_template_id
}

output "autoscaling_group_name" {
  description = "App Auto Scaling Group name"
  value       = module.compute.autoscaling_group_name
}

output "autoscaling_group_arn" {
  description = "App Auto Scaling Group ARN"
  value       = module.compute.autoscaling_group_arn
}

output "route53_name_servers" {
  description = "Name servers to set at the domain registrar"
  value       = module.dns.name_servers
}

output "certificate_arn" {
  description = "ACM certificate ARN"
  value       = module.acm.certificate_arn
}

output "cloudfront_domain_name" {
  description = "CloudFront distribution domain name"
  value       = module.cdn.distribution_domain_name
}

output "site_url" {
  description = "Public URL of the site"
  value       = "https://www.${var.domain_name}"
}

output "db_endpoint" {
  description = "RDS connection endpoint"
  value       = module.database.db_endpoint
}

output "db_name" {
  description = "Initial database name"
  value       = module.database.db_name
}

output "db_master_user_secret_arn" {
  description = "Secrets Manager secret ARN for the database master password"
  value       = module.database.master_user_secret_arn
}

output "db_app_user_secret_arn" {
  description = "Secrets Manager secret ARN for the application database user"
  value       = module.database.app_user_secret_arn
}

output "alerts_topic_arn" {
  description = "ARN of the SNS topic that receives alarm notifications"
  value       = module.monitoring.alerts_topic_arn
}

output "cloudwatch_dashboard" {
  description = "Name of the CloudWatch dashboard for the platform"
  value       = module.monitoring.dashboard_name
}

