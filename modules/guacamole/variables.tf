# Global TF Variables 
variable "guacsrv_ami" {
  default = "ami-0e2c8caa4b6378d8c"
}
variable "guacsrv_instance_type" {
  default = "t2.medium"
}
variable "certificate_arn" {}

#added by DARPA (eboucher)
variable "guac_pub_subnet1_id" {
  type        = string
  description = "ID of the first subnet from VPC"
  # validation {
  #   condition = data.guac_pub_subnet1_id.vpc_id == data.guac_pub_subnet2_id.vpc_id
  #   error_message = "Subnets must be in the same VPC"
  # }
}
variable "guac_pub_subnet2_id" {
  type        = string
  description = "ID of the second subnet from VPC"
  # validation {
  #   condition = data.guac_pub_subnet2_id.vpc_id == data.guac_pub_subnet1_id.vpc_id
  #   error_message = "Subnets must be in the same VPC"
  # }
}
variable "s3_bucket_name" {
  default = "guacamole-source-001"
}
variable "guac_admin_username" {
  default = "guacadmin"
}
variable "guac_admin_password" {
  default = "!!guacpasswd!!"
  validation {
    condition     = length(var.guac_admin_password) <= 12 && can(regex("^[a-zA-Z0-9]+$", var.guac_admin_password))
    error_message = "Password must be alphanumeric (uppercase/lowercase letters and numbers only) and no more than 12 characters."
  }
}
variable "region" {
  default = "us-east-1"
}
variable "availability_zones" {
  default = ["us-east-1a", "us-east-1b"]
}
variable "use_rds" {
  type    = bool
  default = false
}
#for RDS only##
variable "guac_db_host" {
  default     = "localhost:1234"
  description = "RDS endpoint including port (host:port). Only required when use_rds = true."
}
variable "guac_db_address" {
  default     = "localhost"
  description = "RDS hostname without port. Only required when use_rds = true."
}
variable "guac_db_name" {
  default = "guacamoledb"
}
variable "guac_db_username" {
  default = "guacamole_user"
}
variable "guac_db_password" {
  #default     = null
  default     = "!!guacDBacce$$!!"
  description = "RDS database password. Only required when use_rds = true."
}

variable "internal_lb" {
  type        = bool
  default     = false
  description = "Set to true to make the ALB internal-only (accessible via Tailscale overlay)"
}

variable "associate_public_ip" {
  type        = bool
  default     = true
  description = "Whether to assign a public IP to the Guac instance"
}

variable "guac_target_instances" {
  type = list(object({
    instance_id = string
    protocol    = string # "rdp" or "ssh"
    username    = string
    password    = optional(string) # required for rdp, or ssh with password auth
    private_key = optional(string) # for ssh with key-based auth
    port        = optional(number) # defaults to 3389 (rdp) / 22 (ssh)
    name        = optional(string) # defaults to the instance's "Name" tag
  }))
  default     = []
  description = "EC2 instances to auto-register as Guacamole connections. Each entry is resolved to the instance's private IP at plan time; supply either 'password' or 'private_key' depending on protocol."
}

variable "volume_tags" {
  type        = map(string)
  default     = {}
  description = "Tags for the Guacamole server's EBS volumes (provider default_tags do not apply to volumes)"
}

#for SAML SSO only##
variable "enable_saml" {
  type        = bool
  default     = false
  description = "Enable SAML SSO for the Guacamole web interface. Requires saml_idp_metadata_url and saml_public_url."
}

variable "saml_idp_metadata_url" {
  type        = string
  default     = null
  description = "URL of the identity provider's SAML metadata XML. Must be reachable from the Guacamole server."
}

variable "saml_public_url" {
  type        = string
  default     = null
  description = "URL users reach Guacamole on, on port 443 with no path (e.g. https://guac.example.com). Must match the host name in the ACS URL registered with the IdP."

  validation {
    condition     = var.saml_public_url == null || can(regex("^https://[A-Za-z0-9.-]+$", var.saml_public_url))
    error_message = "saml_public_url must look like https://guac.example.com, with no port, path or trailing slash."
  }
}

variable "saml_entity_id" {
  type        = string
  default     = null
  description = "SAML entity ID (audience) of this Guacamole server. Defaults to saml_public_url."
}

variable "saml_group_attribute" {
  type        = string
  default     = "groups"
  description = "SAML assertion attribute that carries the user's group names"

  validation {
    condition     = can(regex("^[A-Za-z0-9:/._-]+$", var.saml_group_attribute))
    error_message = "saml_group_attribute may only contain letters, numbers and the characters : / . _ -"
  }
}

variable "saml_auto_redirect" {
  type        = bool
  default     = false
  description = "Send unauthenticated users straight to the IdP. When false the login page stays, with an SSO link, so the local admin can still sign in if the IdP is down."
}

variable "saml_admin_users" {
  type        = list(string)
  default     = []
  description = "SAML usernames (the NameID, case-insensitive) granted Guacamole administrator rights. Removing a name revokes them on the next apply."
}

variable "saml_admin_groups" {
  type        = list(string)
  default     = []
  description = "SAML group names (values of saml_group_attribute, case-sensitive) granted Guacamole administrator rights. Removing a name revokes them on the next apply."
}
