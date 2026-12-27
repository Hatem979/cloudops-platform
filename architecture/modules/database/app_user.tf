# Least-privilege application database user The master user stays for administration and schema changes only.
# The application connects as app_username with its own secret and only the grants it needs
# The password is generated here and stored in Secrets Manager, encrypted with the project KMS key. It also lives in Terraform
# state which is why remote state encryption matters.

resource "random_password" "app_user" {
  length  = 32
  special = false
}

resource "aws_secretsmanager_secret" "app_user" {
  name        = "${var.name_prefix}-app-db-user"
  description = "Credentials for the least-privilege application database user"
  kms_key_id  = var.kms_key_arn

  # Allow teardown/startup cycles to recreate the secret immediately
  recovery_window_in_days = 0

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-app-db-user"
    Tier = "Database"
  })
}

resource "aws_secretsmanager_secret_version" "app_user" {
  secret_id = aws_secretsmanager_secret.app_user.id
  secret_string = jsonencode({
    username = var.app_username
    password = random_password.app_user.result
    dbname   = var.db_name
    host     = aws_db_instance.mysql_db.address
    port     = var.db_port
  })
}
