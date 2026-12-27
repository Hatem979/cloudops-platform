output "db_instance_id" {
  description = "ID of the RDS instance"
  value       = aws_db_instance.mysql_db.identifier
}

output "db_instance_arn" {
  description = "ARN of the RDS instance"
  value       = aws_db_instance.mysql_db.arn
}

output "db_endpoint" {
  description = "Connection endpoint of the RDS instance"
  value       = aws_db_instance.mysql_db.endpoint
}

output "db_address" {
  description = "Hostname of the RDS instance"
  value       = aws_db_instance.mysql_db.address
}

output "db_port" {
  description = "Port of the RDS instance"
  value       = aws_db_instance.mysql_db.port
}

output "db_name" {
  description = "Name of the initial database"
  value       = aws_db_instance.mysql_db.db_name
}

output "master_username" {
  description = "Master username of the RDS instance"
  value       = aws_db_instance.mysql_db.username
}

output "master_user_secret_arn" {
  description = "ARN of the Secrets Manager secret holding the master password"
  value       = aws_db_instance.mysql_db.master_user_secret[0].secret_arn
}


output "app_username" {
  description = "Least-privilege database user for the application"
  value       = var.app_username
}

output "app_user_secret_arn" {
  description = "ARN of the Secrets Manager secret holding the application database credentials"
  value       = aws_secretsmanager_secret.app_user.arn
}
