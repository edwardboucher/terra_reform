output "guacamole_admin_pass" {
    value = random_string.db_pass.result
    description = "used for 'guacadmin' and db pass"
}

output "guacamole_admin_username" {
    value = var.guac_admin_username
    description = "used for possible 'guacadmin' replacement"
}