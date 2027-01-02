# VPC module: three tiers (public, private app, private data) across two AZs
#-- vpc
#-- internet gateway
#-- subnets
#-- route table
#-- route table association
#-- nat gateway
#-- eip
#-- s3 endpoint

data "aws_region" "current" {}

#-- vpc

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name = "${var.environment}-vpc"
  }
}

#-- internet gateway

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.environment}-igw"
  }
}

#-- subnets
# the /22 splits into eight /25 blocks: public 0-1, app 2-3, data 4-5 (6-7 spare).
# the + 2 and + 4 offsets only work with exactly two AZs (checked in variables.tf).

resource "aws_subnet" "public" {
  for_each = var.availability_zones

  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(aws_vpc.main.cidr_block, 3, each.value)
  availability_zone = each.key

  tags = {
    Name = "${var.environment}-public-${each.key}-subnet"
    Type = "public"
  }
}

resource "aws_subnet" "private_app" {
  for_each = var.availability_zones

  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(aws_vpc.main.cidr_block, 3, each.value + 2)
  availability_zone = each.key

  tags = {
    Name = "${var.environment}-private-${each.key}-app-subnet"
    Type = "private"
  }
}

resource "aws_subnet" "private_data" {
  for_each = var.availability_zones

  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(aws_vpc.main.cidr_block, 3, each.value + 4)
  availability_zone = each.key

  tags = {
    Name = "${var.environment}-private-${each.key}-data-subnet"
    Type = "private"
  }
}

#-- route table

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = {
    Name = "${var.environment}-public-rt"
  }
}

resource "aws_route_table" "private_app" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.ngw.id
  }

  tags = {
    Name = "${var.environment}-private-app-rt"
  }
}

# no internet route on purpose: RDS and Redis only answer connections from the app tier.
resource "aws_route_table" "private_data" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.environment}-private-data-rt"
  }
}

#-- route table association

resource "aws_route_table_association" "public" {
  for_each = var.availability_zones

  subnet_id      = aws_subnet.public[each.key].id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "private_app" {
  for_each = var.availability_zones

  subnet_id      = aws_subnet.private_app[each.key].id
  route_table_id = aws_route_table.private_app.id
}

resource "aws_route_table_association" "private_data" {
  for_each = var.availability_zones

  subnet_id      = aws_subnet.private_data[each.key].id
  route_table_id = aws_route_table.private_data.id
}

#-- nat gateway
# one NAT to save cost: if its AZ fails, tasks in both AZs lose outbound access.
# needed because Outline calls Cognito's login domain, which VPC endpoints don't support.

resource "aws_nat_gateway" "ngw" {
  subnet_id     = aws_subnet.public[keys(var.availability_zones)[0]].id
  depends_on    = [aws_internet_gateway.igw]
  allocation_id = aws_eip.ngw.id

  tags = {
    Name = "${var.environment}-nat-gw"
  }
}

#-- eip

resource "aws_eip" "ngw" {
  domain = "vpc"

  tags = {
    Name = "${var.environment}-nat-eip"
  }
}

#-- s3 endpoint
# free gateway endpoint: keeps ECR image layers and attachments off the NAT's per-GB charge.

resource "aws_vpc_endpoint" "s3" {
  vpc_id          = aws_vpc.main.id
  service_name    = "com.amazonaws.${data.aws_region.current.region}.s3"
  route_table_ids = [aws_route_table.private_app.id]

  tags = {
    Name = "${var.environment}-vpc-endpoint-s3"
  }
}

