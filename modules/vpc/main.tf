terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  required_version = ">= 1.2.0"
}

# No provider block: inherits the caller's aws provider (and its default_tags).
# var.region is kept for interface compatibility with terra_reform.

locals {
  suffix = random_string.random_suffix.result

  # One shared NAT gateway, or one per public subnet (= one per AZ).
  nat_count = var.usePrivateNAT ? (var.nat_gateway_per_az ? max(var.public_subnet_count, 1) : 1) : 0

  # With per-AZ NAT each private subnet gets its own route table, so it can
  # use the NAT gateway in its own AZ; otherwise they share one table.
  private_route_table_count = local.nat_count > 1 ? var.private_subnet_count : 1
}

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = merge(var.tags, { "Name" : "base-vpc-dev-${local.suffix}" })
}

resource "aws_subnet" "public" {
  count      = var.public_subnet_count
  vpc_id     = aws_vpc.this.id
  cidr_block = cidrsubnet(var.vpc_cidr, var.subnet_prefix, count.index)
  #cidr_block              = local.public_subnet_cidrs
  availability_zone       = element(data.aws_availability_zones.available.names, count.index)
  map_public_ip_on_launch = true
  tags                    = merge(var.tags, { "Name" : "Public-${count.index + 1}" })
}

resource "aws_subnet" "private" {
  count      = var.private_subnet_count
  vpc_id     = aws_vpc.this.id
  cidr_block = cidrsubnet(var.vpc_cidr, var.subnet_prefix, count.index + var.public_subnet_count)
  #cidr_block        = local.private_subnet_cidrs
  availability_zone = element(data.aws_availability_zones.available.names, count.index)
  tags              = merge(var.tags, { "Name" : "Private-${count.index + 1}" })
}

# # Generate subnet CIDR blocks dynamically
# locals {
#   public_subnet_cidrs  = cidrsubnets(var.vpc_cidr, var.public_subnet_count + var.private_subnet_count)[0:var.public_subnet_count]
#   private_subnet_cidrs = cidrsubnets(var.vpc_cidr, var.public_subnet_count + var.private_subnet_count)[var.public_subnet_count:]
# }

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = merge(var.tags, { Name = "igw-${local.suffix}" })
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  tags   = merge(var.tags, { "Name" : "Public Route Table ${local.suffix}" })
}

resource "aws_route" "public_internet_access" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

resource "aws_route_table_association" "public" {
  count          = length(aws_subnet.public)
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

resource "aws_flow_log" "this" {
  log_destination = aws_cloudwatch_log_group.this.arn
  iam_role_arn    = aws_iam_role.this.arn
  vpc_id          = aws_vpc.this.id
  traffic_type    = "ALL"
  tags            = var.tags
}

resource "aws_cloudwatch_log_group" "this" {
  name              = "${var.name}-vpc-logs-${local.suffix}"
  retention_in_days = var.log_retention
  tags              = var.tags
}

resource "aws_iam_role" "this" {
  name = "${var.name}-flow-log-role-${local.suffix}"
  tags = var.tags
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "vpc-flow-logs.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy" "this" {
  role = aws_iam_role.this.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = [
        "logs:CreateLogStream",
        "logs:PutLogEvents",
        "logs:DescribeLogGroups",
        "logs:DescribeLogStreams",
      ]
      Effect = "Allow"
      Resource = [
        aws_cloudwatch_log_group.this.arn,
        "${aws_cloudwatch_log_group.this.arn}:*",
      ]
    }]
  })
}

# Keep the VPC's default (main) route table empty; private subnets get their
# own explicit route table below so the NAT route is managed in one place only.
resource "aws_default_route_table" "default" {
  default_route_table_id = aws_vpc.this.default_route_table_id

  route = []

  tags = merge(var.tags, { Name = "Default Route Table ${local.suffix}" })
}

resource "aws_route_table" "private" {
  count  = local.private_route_table_count
  vpc_id = aws_vpc.this.id
  tags = merge(var.tags, {
    Name = local.private_route_table_count > 1 ? "Private Route Table ${count.index + 1} ${local.suffix}" : "Private Route Table ${local.suffix}"
  })
}

# Earlier versions had a single, un-indexed private route table.
moved {
  from = aws_route_table.private
  to   = aws_route_table.private[0]
}

resource "aws_route_table_association" "private" {
  count          = var.private_subnet_count
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private[count.index % local.private_route_table_count].id
}

resource "aws_eip" "nat" {
  count  = local.nat_count
  domain = "vpc"
  tags = merge(var.tags, {
    Name = local.nat_count > 1 ? "nat-eip-${count.index + 1}-${local.suffix}" : "nat-eip-${local.suffix}"
  })
}

resource "aws_nat_gateway" "private_nat" {
  count             = local.nat_count
  connectivity_type = "public"
  allocation_id     = aws_eip.nat[count.index].id
  subnet_id         = try(aws_subnet.public[count.index].id, null) # checked by the precondition below
  tags = merge(var.tags, {
    Name = local.nat_count > 1 ? "gw_NAT_${count.index + 1}_${local.suffix}" : "gw_NAT_${local.suffix}"
  })
  depends_on = [aws_internet_gateway.this]

  lifecycle {
    precondition {
      condition     = var.public_subnet_count >= 1
      error_message = "usePrivateNAT needs at least one public subnet to hold the NAT gateway."
    }
  }
}

# Route table i uses the NAT gateway in the same AZ when there is one per AZ.
resource "aws_route" "private_nat" {
  count                  = local.nat_count > 0 ? local.private_route_table_count : 0
  route_table_id         = aws_route_table.private[count.index].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.private_nat[count.index % local.nat_count].id
}
