# Global TF Variables 
variable "guacsrv_ami" {}
variable "guacsrv_instance_type" {}
variable "bastion_ami" {}
variable "bastion_instance_type" {}
variable "certificate_arn" {}
#added by DARPA (eboucher)
variable "guac_pub_subnet1_id" {
  type = string
  description = "ID of the first subnet"
  validation {
    condition = data.guac_pub_subnet1_id.vpc_id == data.guac_pub_subnet2_id.vpc_id
    error_message = "Subnets must be in the same VPC"
  }
}
variable "guac_pub_subnet2_id" {
  type = string
  description = "ID of the second subnet"
  validation {
    condition = data.guac_pub_subnet2_id.vpc_id == data.guac_pub_subnet1_id.vpc_id
    error_message = "Subnets must be in the same VPC"
  }
}
variable "s3_bucket_name" {
    default = "guacamole_source_001"
}
variable  "guac_admin_username" {
    default = "guacadmin"
}
variable  "guac_admin_password" {}
variable  "domain_name" {}
variable  "region" {}
variable  "availability_zones" {}