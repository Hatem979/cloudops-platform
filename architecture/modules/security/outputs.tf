output "alb_security_group_id" {
  description = "ID of the ALB security group"
  value       = aws_security_group.alb_sg.id
}

output "app_security_group_id" {
  description = "ID of the application security group"
  value       = aws_security_group.app_sg.id
}

output "database_security_group_id" {
  description = "ID of the database security group"
  value       = aws_security_group.database_sg.id
}

output "ec2_iam_role_name" {
  description = "Name of the IAM role for EC2 app instances"
  value       = aws_iam_role.ec2_role.name
}

output "ec2_iam_role_arn" {
  description = "ARN of the IAM role for EC2 app instances"
  value       = aws_iam_role.ec2_role.arn
}

output "ec2_instance_profile_name" {
  description = "Name of the instance profile to attach to EC2 instances"
  value       = aws_iam_instance_profile.ec2_profile.name
}

output "ec2_instance_profile_arn" {
  description = "ARN of the instance profile for EC2 app instances"
  value       = aws_iam_instance_profile.ec2_profile.arn
}

output "kms_key_id" {
  description = "ID of the KMS Customer Managed Key"
  value       = aws_kms_key.kms_key.key_id
}

output "kms_key_arn" {
  description = "ARN of the KMS Customer Managed Key"
  value       = aws_kms_key.kms_key.arn
}

output "kms_key_alias" {
  description = "Alias of the KMS Customer Managed Key"
  value       = aws_kms_alias.kms_alias.name
}
