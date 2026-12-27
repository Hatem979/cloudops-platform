output "alb_arn" {
  description = "ARN of the Application Load Balancer"
  value       = aws_lb.alb.arn
}

output "alb_dns_name" {
  description = "DNS name of the Application Load Balancer"
  value       = aws_lb.alb.dns_name
}

output "alb_zone_id" {
  description = "Hosted zone ID of the Application Load Balancer"
  value       = aws_lb.alb.zone_id
}

output "target_group_arn" {
  description = "ARN of the application target group"
  value       = aws_lb_target_group.app_tg.arn
}

output "http_listener_arn" {
  description = "ARN of the HTTP listener"
  value       = aws_lb_listener.http_listener.arn
}

output "https_listener_arn" {
  description = "ARN of the HTTPS listener"
  value       = aws_lb_listener.https_listener.arn
}

output "alb_arn_suffix" {
  description = "ARN suffix of the ALB, used as a CloudWatch metric dimension"
  value       = aws_lb.alb.arn_suffix
}

output "target_group_arn_suffix" {
  description = "ARN suffix of the target group, used as a CloudWatch metric dimension"
  value       = aws_lb_target_group.app_tg.arn_suffix
}
