resource "aws_vpc" "main_vpc" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-vpc"
  })
}

resource "aws_subnet" "public_subnet" {
  for_each = local.public_subnets

  vpc_id                  = aws_vpc.main_vpc.id
  cidr_block              = each.value.cidr
  availability_zone       = each.value.az
  map_public_ip_on_launch = false

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-public_subnet-${each.key}"
    Tier = "Public"
  })
}


resource "aws_subnet" "private_app_subnet" {
  for_each = local.private_app_subnets

  vpc_id                  = aws_vpc.main_vpc.id
  cidr_block              = each.value.cidr
  availability_zone       = each.value.az
  map_public_ip_on_launch = false

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-private-app-${each.key}"
    Tier = "Private-App"
  })
}


resource "aws_subnet" "private_db_subnet" {
  for_each = local.private_db_subnets

  vpc_id                  = aws_vpc.main_vpc.id
  cidr_block              = each.value.cidr
  availability_zone       = each.value.az
  map_public_ip_on_launch = false

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-private-db-${each.key}"
    Tier = "Private-Database"
  })
}

resource "aws_internet_gateway" "IGW" {
  vpc_id = aws_vpc.main_vpc.id

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-igw"
  })
}

resource "aws_eip" "nat" {
  for_each = var.enable_nat_gateways ? local.public_subnets : {}

  domain = "vpc"

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-nat-eip-${each.key}"
  })

  depends_on = [
    aws_internet_gateway.IGW
  ]
}

resource "aws_nat_gateway" "NGW" {
  for_each = var.enable_nat_gateways ? local.public_subnets : {}

  allocation_id = aws_eip.nat[each.key].id
  subnet_id     = aws_subnet.public_subnet[each.key].id

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-nat-${each.key}"
  })

  depends_on = [
    aws_internet_gateway.IGW
  ]
}

resource "aws_route_table" "public_table" {
  vpc_id = aws_vpc.main_vpc.id

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-public-rt"
  })
}

resource "aws_route" "public_route" {
  route_table_id         = aws_route_table.public_table.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.IGW.id
}

resource "aws_route_table_association" "public" {
  for_each = local.public_subnets

  subnet_id      = aws_subnet.public_subnet[each.key].id
  route_table_id = aws_route_table.public_table.id
}


resource "aws_route_table" "private_app_table" {
  for_each = local.private_app_subnets

  vpc_id = aws_vpc.main_vpc.id

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-private-app-rt-${each.key}"
  })
}

resource "aws_route" "private_app_route" {
  for_each = var.enable_nat_gateways ? local.private_app_subnets : {}

  route_table_id         = aws_route_table.private_app_table[each.key].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.NGW[each.key].id
}

resource "aws_route_table_association" "private_app" {
  for_each = local.private_app_subnets

  subnet_id      = aws_subnet.private_app_subnet[each.key].id
  route_table_id = aws_route_table.private_app_table[each.key].id
}

resource "aws_route_table" "private_db_table" {
  for_each = local.private_db_subnets

  vpc_id = aws_vpc.main_vpc.id

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-private-db-rt-${each.key}"
  })
}

resource "aws_route_table_association" "private_db" {
  for_each = local.private_db_subnets

  subnet_id      = aws_subnet.private_db_subnet[each.key].id
  route_table_id = aws_route_table.private_db_table[each.key].id
}

# VPC flow logs: who talked to whom, for network troubleshooting.
resource "aws_cloudwatch_log_group" "flow_logs" {
  name              = "/${var.name_prefix}/vpc-flow-logs"
  retention_in_days = 14

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-vpc-flow-logs"
    Tier = "Networking"
  })
}

resource "aws_iam_role" "flow_logs" {
  name = "${var.name_prefix}-flow-logs-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "vpc-flow-logs.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-flow-logs-role"
    Tier = "Networking"
  })
}

resource "aws_iam_role_policy" "flow_logs" {
  name = "${var.name_prefix}-flow-logs-policy"
  role = aws_iam_role.flow_logs.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "logs:CreateLogStream",
        "logs:PutLogEvents",
        "logs:DescribeLogGroups",
        "logs:DescribeLogStreams",
      ]
      Resource = "${aws_cloudwatch_log_group.flow_logs.arn}:*"
    }]
  })
}

resource "aws_flow_log" "main_vpc" {
  vpc_id               = aws_vpc.main_vpc.id
  traffic_type         = "ALL"
  log_destination_type = "cloud-watch-logs"
  log_destination      = aws_cloudwatch_log_group.flow_logs.arn
  iam_role_arn         = aws_iam_role.flow_logs.arn

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-vpc-flow-log"
    Tier = "Networking"
  })
}
