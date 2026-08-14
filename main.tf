terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# Get the latest Ubuntu 22.04 AMI automatically.
# WHY: hardcoding an AMI ID would mean your code silently uses an outdated,
# unpatched image months from now. Looking it up dynamically keeps you current
# every time you run `terraform apply` — a small security habit with real impact.
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical (official Ubuntu publisher)

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }
}

# ---------- NETWORKING (Task 2) ----------

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags = { Name = "wordpress-vpc" }
}

# The ONLY door between the internet and this VPC.
resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "wordpress-igw" }
}

# Public subnets — WHY: this is the only tier allowed to face the internet
# directly, and it will hold ONLY the ALB. Nothing that stores data or runs
# application code lives here.
resource "aws_subnet" "public" {
  count                   = 2
  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.public_subnet_cidrs[count.index]
  availability_zone       = var.availability_zones[count.index]
  map_public_ip_on_launch = true
  tags = { Name = "public-subnet-${count.index + 1}" }
}

# Private app subnets — WHY: WordPress/EC2 lives here specifically so it has
# NO direct internet route in. Task 2 requires this explicitly.
resource "aws_subnet" "app" {
  count             = 2
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.app_subnet_cidrs[count.index]
  availability_zone = var.availability_zones[count.index]
  tags = { Name = "app-subnet-${count.index + 1}" }
}

# Private DB subnets — WHY: separate even from the app subnets, so the
# database has its own dedicated, most-restricted network segment. Task 3
# explicitly forbids public accessibility on RDS; this is how that's enforced
# at the network layer (SGs enforce it again at the firewall layer — two locks).
resource "aws_subnet" "db" {
  count             = 2
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.db_subnet_cidrs[count.index]
  availability_zone = var.availability_zones[count.index]
  tags = { Name = "db-subnet-${count.index + 1}" }
}

# Public route table -> Internet Gateway.
# WHY a route table matters: a subnet being "public" is really just a LABEL
# until a route table sends its 0.0.0.0/0 (all) traffic to the IGW. This
# resource is what actually makes the public subnets public.
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }
  tags = { Name = "public-rt" }
}

resource "aws_route_table_association" "public" {
  count          = 2
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# NAT Gateway — WHY (see the big explanation above the code block):
# lets the PRIVATE app subnet reach OUT to the internet (to install
# Apache/PHP/download WordPress, required by Task 4) without ever letting the
# internet reach IN. Must sit in a public subnet and needs a static IP (EIP).
resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "wordpress-nat-eip" }
}

resource "aws_nat_gateway" "nat" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public[0].id
  tags          = { Name = "wordpress-nat" }
  depends_on    = [aws_internet_gateway.igw]
}

# Private route table -> NAT Gateway.
# WHY the DB subnets do NOT get this route table: the database should have
# ZERO route to the internet in either direction — it never needs to download
# anything, and giving it outbound access would be an unnecessary attack
# surface with no benefit. Only the app subnets are attached below.
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.nat.id
  }
  tags = { Name = "private-rt" }
}

resource "aws_route_table_association" "app" {
  count          = 2
  subnet_id      = aws_subnet.app[count.index].id
  route_table_id = aws_route_table.private.id
}

# ---------- SECURITY GROUPS (Task 2) — the defense-in-depth chain ----------

# Layer 1: ALB SG — the only SG in this whole project allowed to accept
# traffic from "anywhere," because it's the one thing DESIGNED to be public.
resource "aws_security_group" "alb_sg" {
  name        = "alb-sg"
  description = "Allow HTTP from the internet"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "HTTP from anywhere"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { Name = "alb-sg" }
}

# Layer 2: EC2 SG — WHY it references alb_sg.id instead of a CIDR block:
# "security_groups = [aws_security_group.alb_sg.id]" means "only traffic that
# is literally coming from something wearing the ALB security group is
# allowed in." This is stronger than allowing the VPC's IP range, because it
# specifically requires the traffic to have passed through the ALB.
resource "aws_security_group" "ec2_sg" {
  name        = "ec2-sg"
  description = "Allow HTTP only from ALB, SSH only from trusted IP"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "HTTP from ALB only"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb_sg.id]
  }

  ingress {
    description = "SSH from trusted IP only — WHY: Task 2 explicitly forbids open SSH; this restricts management access to a specific known IP instead of the whole internet"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.ssh_allowed_cidr]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { Name = "ec2-sg" }
}

# Layer 3: RDS SG — WHY it references ec2_sg.id: the database should ONLY
# ever hear from the WordPress servers, never from the ALB, never from the
# internet, never from anything else in the VPC. This is the final lock in
# the chain, and it's the one your rubric checks most closely (Task 3:
# "Do NOT enable public accessibility on the RDS instance").
resource "aws_security_group" "rds_sg" {
  name        = "rds-sg"
  description = "Allow MySQL only from EC2 servers"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "MySQL from EC2 only"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.ec2_sg.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { Name = "rds-sg" }
}