module "networking" {
  source = "../../modules/networking"

  name_prefix = local.name_prefix

  availability_zones = var.availability_zones

  vpc_cidr = var.vpc_cidr

  public_subnet_cidrs = var.public_subnet_cidrs

  private_app_subnet_cidrs = var.private_app_subnet_cidrs

  private_db_subnet_cidrs = var.private_db_subnet_cidrs

  enable_nat_gateways = var.enable_nat_gateways

  common_tags = local.common_tags
}

module "security" {
  source = "../../modules/security"

  name_prefix = local.name_prefix
  vpc_id      = module.networking.vpc_id
  common_tags = local.common_tags

  app_port = var.app_port
  db_port  = var.db_port

  aws_region              = var.aws_region
  db_secret_arn           = module.database.app_user_secret_arn
  enable_db_secret_access = true

  enable_ssm_access       = var.enable_ssm_access
  enable_cloudwatch_agent = var.enable_cloudwatch_agent

  kms_deletion_window_in_days = var.kms_deletion_window_in_days
  kms_rotation_period_in_days = var.kms_rotation_period_in_days
}

module "dns" {
  source = "../../modules/dns"

  name_prefix = local.name_prefix
  common_tags = local.common_tags

  domain_name = var.domain_name
}

module "acm" {
  source = "../../modules/acm"

  name_prefix = local.name_prefix
  common_tags = local.common_tags

  domain_name    = var.domain_name
  hosted_zone_id = module.dns.hosted_zone_id
}

module "alb" {
  source = "../../modules/alb"

  name_prefix = local.name_prefix
  common_tags = local.common_tags

  vpc_id                = module.networking.vpc_id
  public_subnet_ids     = values(module.networking.public_subnet_ids)
  alb_security_group_id = module.security.alb_security_group_id

  app_port                   = var.app_port
  enable_deletion_protection = var.alb_enable_deletion_protection

  certificate_arn      = module.acm.certificate_arn
  hosted_zone_id       = module.dns.hosted_zone_id
  origin_domain_name   = "origin.${var.domain_name}"
  origin_header_secret = var.origin_header_secret
}

module "compute" {
  source = "../../modules/compute"

  name_prefix  = local.name_prefix
  project_name = var.project_name
  common_tags  = local.common_tags

  ami_id        = var.ami_id
  instance_type = var.instance_type
  app_port      = var.app_port

  private_app_subnet_ids    = values(module.networking.private_app_subnet_ids)
  app_security_group_id     = module.security.app_security_group_id
  ec2_instance_profile_name = module.security.ec2_instance_profile_name
  kms_key_arn               = module.security.kms_key_arn
  target_group_arn          = module.alb.target_group_arn

  aws_region    = var.aws_region
  db_host       = module.database.db_address
  db_port       = var.db_port
  db_name       = module.database.db_name
  db_secret_arn = module.database.app_user_secret_arn

  asg_min_size         = var.asg_min_size
  asg_desired_capacity = var.asg_desired_capacity
  asg_max_size         = var.asg_max_size
  asg_cpu_target       = var.asg_cpu_target
}

module "cdn" {
  source = "../../modules/cdn"

  name_prefix = local.name_prefix
  common_tags = local.common_tags

  aliases              = ["www.${var.domain_name}", var.domain_name]
  origin_domain_name   = "origin.${var.domain_name}"
  certificate_arn      = module.acm.certificate_arn
  hosted_zone_id       = module.dns.hosted_zone_id
  origin_header_secret = var.origin_header_secret
}

module "database" {
  source = "../../modules/database"

  name_prefix = local.name_prefix
  common_tags = local.common_tags

  private_db_subnet_ids      = values(module.networking.private_db_subnet_ids)
  database_security_group_id = module.security.database_security_group_id
  kms_key_arn                = module.security.kms_key_arn
  db_port                    = var.db_port

  multi_az            = var.db_multi_az
  deletion_protection = var.db_deletion_protection
}

module "monitoring" {
  source = "../../modules/monitoring"

  name_prefix = local.name_prefix
  common_tags = local.common_tags
  aws_region  = var.aws_region

  notification_email = var.alert_email

  alb_arn_suffix             = module.alb.alb_arn_suffix
  target_group_arn_suffix    = module.alb.target_group_arn_suffix
  autoscaling_group_name     = module.compute.autoscaling_group_name
  db_instance_id             = module.database.db_instance_id
  app_log_group_name         = module.compute.app_log_group_name
}

