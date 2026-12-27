locals {

  public_subnets = {
    for index, az in var.availability_zones :
    az => {
      cidr = var.public_subnet_cidrs[index]
      az   = az
    }
  }

  private_app_subnets = {
    for index, az in var.availability_zones :
    az => {
      cidr = var.private_app_subnet_cidrs[index]
      az   = az
    }
  }

  private_db_subnets = {
    for index, az in var.availability_zones :
    az => {
      cidr = var.private_db_subnet_cidrs[index]
      az   = az
    }
  }
}
