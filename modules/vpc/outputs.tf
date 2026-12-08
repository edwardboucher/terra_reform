output "vpc_id" {
  description = "The ID of the VPC"
  value       = aws_vpc.this.id
}

output "vpc_cidr_block" {
  description = "The CIDR of the VPC (BIG)"
  value       = aws_vpc.this.cidr_block
}

output "public_subnet_ids" {
  description = "The IDs of the public subnets"
  value       = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  description = "The IDs of the private subnets"
  value       = aws_subnet.private[*].id
}

output "nat_gateway_ids" {
  description = "The IDs of the NAT gateways (empty when usePrivateNAT is false)"
  value       = aws_nat_gateway.private_nat[*].id
}

# Single-subnet CIDR outputs, kept for compatibility. Each is a one-item list,
# or an empty list when that subnet does not exist.
output "public_subnet_cidr01" {
  value = try([aws_subnet.public[0].cidr_block], [])
}

output "private_subnet_cidr01" {
  value = try([aws_subnet.private[0].cidr_block], [])
}

output "public_subnet_cidr02" {
  value = try([aws_subnet.public[1].cidr_block], [])
}

output "private_subnet_cidr02" {
  value = try([aws_subnet.private[1].cidr_block], [])
}
