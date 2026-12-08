variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
}

variable "public_subnet_count" {
  description = "Number of public subnets, spread across AZs"
  type        = number
  default     = 2

  validation {
    condition     = var.public_subnet_count >= 0 && floor(var.public_subnet_count) == var.public_subnet_count
    error_message = "public_subnet_count must be a whole number, 0 or more."
  }
}

variable "private_subnet_count" {
  description = "Number of private subnets, spread across AZs"
  type        = number
  default     = 2

  validation {
    condition     = var.private_subnet_count >= 0 && floor(var.private_subnet_count) == var.private_subnet_count
    error_message = "private_subnet_count must be a whole number, 0 or more."
  }
}

variable "subnet_prefix" {
  description = "Subnet prefix size for dividing the VPC CIDR"
  type        = number
  default     = 8
}

variable "name" {
  description = "Name prefix for resources"
  type        = string
}

variable "tags" {
  description = "Tags to be applied to all resources"
  type        = map(string)
  default     = {}
}

variable "log_retention" {
  description = "Retention period for VPC flow logs in days"
  type        = number
  default     = 7
}

variable "region" {
  description = "where"
  type        = string
  default     = "us-east-1"
}

variable "usePrivateNAT" {
  description = "add NAT to private subnets"
  type        = bool
  default     = false
}

variable "nat_gateway_per_az" {
  description = "With usePrivateNAT, create one NAT gateway per public subnet (one per AZ) instead of a single shared one. More resilient, but each NAT gateway is billed."
  type        = bool
  default     = false
}
