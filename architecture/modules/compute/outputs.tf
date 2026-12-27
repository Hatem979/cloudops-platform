output "launch_template_id" {
  description = "ID of the app launch template"
  value       = aws_launch_template.app_lt.id
}

output "launch_template_latest_version" {
  description = "Latest version of the app launch template"
  value       = aws_launch_template.app_lt.latest_version
}

output "autoscaling_group_name" {
  description = "Name of the app Auto Scaling Group"
  value       = aws_autoscaling_group.app_asg.name
}

output "autoscaling_group_arn" {
  description = "ARN of the app Auto Scaling Group"
  value       = aws_autoscaling_group.app_asg.arn
}

output "cpu_scaling_policy_arn" {
  description = "ARN of the CPU target tracking scaling policy"
  value       = aws_autoscaling_policy.cpu_target_tracking.arn
}

output "nginx_access_log_group_name" {
  description = "CloudWatch log group for Nginx access logs"
  value       = aws_cloudwatch_log_group.nginx_access.name
}

output "nginx_error_log_group_name" {
  description = "CloudWatch log group for Nginx error logs"
  value       = aws_cloudwatch_log_group.nginx_error.name
}

output "app_log_group_name" {
  description = "CloudWatch log group for the Flask app logs"
  value       = aws_cloudwatch_log_group.app.name
}
