> Vendored from terra_reform `modules/vpc` @ a971fc2 (2026-10-28). Local change: embedded `provider "aws"` block removed so the caller's default_tags apply.

Terraform VPC Module
This module creates an AWS Virtual Private Cloud (VPC) with a configurable number of public and private subnets (2 of each by default) spread across Availability Zones, an Internet Gateway for public subnet connectivity, optional NAT Gateway(s) for private subnet outbound access, and VPC Flow Logs for traffic monitoring.

Resources Created
VPC:

Creates a VPC with DNS support and hostnames enabled.
Subnets:

Public Subnets (public_subnet_count, default 2): Assigned public IPs and connected to the Internet Gateway.
Private Subnets (private_subnet_count, default 2): Reserved for internal resources.
Either count may be 0 or more.
Internet Gateway:

Provides internet access for resources in the public subnets.
Route Tables:

One route table for public subnets with a route to the Internet Gateway.
One route table for private subnets (explicitly associated). When usePrivateNAT = true it gets a 0.0.0.0/0 route to the NAT Gateway.
With nat_gateway_per_az = true, each private subnet gets its own route table that points at the NAT Gateway in its own AZ.
The VPC's default route table is kept empty.
NAT Gateway (optional, usePrivateNAT = true):

A single public NAT Gateway with an Elastic IP in the first public subnet, giving the private subnets outbound internet access.
Set nat_gateway_per_az = true for one NAT Gateway per public subnet (one per AZ), so losing one AZ doesn't cut off the others. Each NAT Gateway is billed hourly.
VPC Flow Logs:

Captures traffic flow for monitoring and troubleshooting. Logs are stored in a CloudWatch Log Group.
CloudWatch Log Group:

Stores VPC flow logs with a customizable retention period. Named <name>-vpc-logs-<random suffix>.
IAM Role:

Enables VPC Flow Logs to write to CloudWatch. Named <name>-flow-log-role-<random suffix>, so several copies of the module can share an account.

Usage Example
Create a main.tf file and use the module as follows:

module "vpc" {
  source = "github.com/edwardboucher/terra_reform/modules/vpc"
  public_subnet_count = 2
  private_subnet_count = 2
  region        = "us-east-1"
  vpc_cidr      = "10.0.0.0/16"
  name          = "my-vpc"
  tags          = { "Environment" = "Dev" }
  log_retention = 14
  usePrivateNAT = true
  # nat_gateway_per_az = true  # one NAT Gateway per AZ
}

Run the following commands to deploy:

Initialize Terraform:

terraform init
Plan the Deployment:

terraform plan
Apply the Configuration:

terraform apply

Module Inputs
Variable	Type	Default	Description
vpc_cidr	string	N/A	CIDR block for the VPC.
subnet_prefix	number	4	Subnet prefix size for dividing the VPC CIDR.
name	string	N/A	Prefix for naming resources.
tags	map(string)	{}	Tags applied to all resources.
log_retention	number	7	Number of days to retain VPC flow logs in CloudWatch.
public_subnet_count	number	2	Number of public subnets (0 or more; at least 1 with usePrivateNAT).
private_subnet_count	number	2	Number of private subnets (0 or more).
usePrivateNAT	bool	false	Create a NAT Gateway and route private subnets through it.
nat_gateway_per_az	bool	false	With usePrivateNAT, one NAT Gateway per public subnet/AZ instead of one shared.
region	string	us-east-1	Unused; the caller's aws provider decides the region. Kept for compatibility.

Module Outputs
Output	Description
vpc_id	The ID of the created VPC.
public_subnet_ids	The IDs of the created public subnets.
private_subnet_ids	The IDs of the created private subnets.
vpc_cidr_block	The CIDR block of the VPC.
nat_gateway_ids	The IDs of the NAT Gateways (empty without usePrivateNAT).
public_subnet_cidr01/02, private_subnet_cidr01/02	One-item list with that subnet's CIDR, or an empty list if it doesn't exist.


Next Steps for Expansion
Support Multiple AZs:

Extend the module to deploy subnets across all available Availability Zones.
Custom Route Tables for Private Subnets:

Create separate route tables for private subnets for more granular control.
Add Security Groups:

Include default security groups for public and private resources.
Support Multiple Flow Log Destinations:

Extend Flow Logs to support S3 storage or other destinations.
Make Tags More Dynamic:

Allow user-defined tags to be applied at different resource levels.
Optimization Opportunities
Parameterize Resources: Add optional parameters for advanced features (e.g., enabling NAT Gateways or custom flow log destinations).
Add Lifecycle Policies: Manage resource updates or deletions using lifecycle settings.
Enhance Logging Options: Support JSON format and destination options for flow logs.
Cost Optimization: Include usage of free-tier friendly resources for testing environments.
Contributing
Feel free to raise issues or submit pull requests to enhance this module. Contributions are welcome!

License
This module is open-source and licensed under the MIT License.