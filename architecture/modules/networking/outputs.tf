output "vpc_id" {
  description = "ID of the main VPC"
  value       = aws_vpc.main_vpc.id
}

output "vpc_cidr" {
  description = "CIDR block of the VPC"
  value       = aws_vpc.main_vpc.cidr_block
}

output "availability_zones" {
  description = "Availability Zones used by the network"
  value       = var.availability_zones
}

output "internet_gateway_id" {
  description = "ID of the Internet Gateway"
  value       = aws_internet_gateway.IGW.id
}

output "public_subnet_ids" {
  description = "Map of public subnet IDs by Availability Zone"
  value = {
    for az, subnet in aws_subnet.public_subnet :
    az => subnet.id
  }
}

output "private_app_subnet_ids" {
  description = "Map of private application subnet IDs by Availability Zone"
  value = {
    for az, subnet in aws_subnet.private_app_subnet :
    az => subnet.id
  }
}

output "private_db_subnet_ids" {
  description = "Map of private database subnet IDs by Availability Zone"
  value = {
    for az, subnet in aws_subnet.private_db_subnet :
    az => subnet.id
  }
}

output "nat_gateway_ids" {
  description = "Map of NAT Gateway IDs by Availability Zone"
  value = {
    for az, nat in aws_nat_gateway.NGW :
    az => nat.id
  }
}

output "public_route_table_id" {
  description = "ID of the public route table"
  value       = aws_route_table.public_table.id
}

output "private_app_route_table_ids" {
  description = "Map of private application route table IDs"
  value = {
    for az, rt in aws_route_table.private_app_table :
    az => rt.id
  }
}

output "private_db_route_table_ids" {
  description = "Map of private database route table IDs"
  value = {
    for az, rt in aws_route_table.private_db_table :
    az => rt.id
  }
}
