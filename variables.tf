variable "aws_region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "us-east-1"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidrs" {
  description = "CIDRs for the 2 public subnets (for the ALB)"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]
}

variable "app_subnet_cidrs" {
  description = "CIDRs for the 2 private app subnets (for EC2/WordPress)"
  type        = list(string)
  default     = ["10.0.11.0/24", "10.0.12.0/24"]
}

variable "db_subnet_cidrs" {
  description = "CIDRs for the 2 private DB subnets (for RDS)"
  type        = list(string)
  default     = ["10.0.21.0/24", "10.0.22.0/24"]
}

variable "availability_zones" {
  description = "Two AZs to spread resources across — WHY: if one AWS data center (AZ) has an outage, the other keeps serving traffic. This is what 'highly available' actually means in practice."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]
}

variable "instance_type" {
  description = "EC2 instance type for WordPress servers"
  type        = string
  default     = "t2.micro"
}

variable "db_instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t3.micro"
}

variable "db_name" {
  description = "WordPress database name"
  type        = string
  default     = "wordpressdb"
}

variable "db_username" {
  description = "Master username for RDS"
  type        = string
  default     = "wpadmin"
}

variable "db_password" {
  description = "Master password for RDS — set in terraform.tfvars, NEVER given a default here, so it can't accidentally ship with the code"
  type        = string
  sensitive   = true
}

variable "ssh_allowed_cidr" {
  description = "Your IP address (as x.x.x.x/32) allowed to SSH into EC2. WHY 0.0.0.0/0 is wrong for real use: it means 'anyone on the internet can attempt SSH,' which directly contradicts Task 2's requirement that SSH be limited to trusted management IPs."
  type        = string
  default     = "0.0.0.0/0"
}