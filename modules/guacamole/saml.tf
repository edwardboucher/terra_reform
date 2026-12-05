# Optional SAML SSO for the Guacamole web interface (var.enable_saml).
#
# Nothing here is tied to the instance's user_data: changing user_data would
# stop and start a running server. The compose file and nginx template are
# rendered from the same variables, and sync_saml below applies them to the
# running server over SSM, on first boot and on every later change.

locals {
  saml_entity_id = coalesce(var.saml_entity_id, var.saml_public_url, "unset")

  saml_template_vars = {
    saml_enabled          = var.enable_saml
    saml_idp_metadata_url = coalesce(var.saml_idp_metadata_url, "unset")
    saml_public_url       = coalesce(var.saml_public_url, "unset")
    saml_entity_id        = local.saml_entity_id
    saml_group_attribute  = var.saml_group_attribute
    # Providers are tried in this order. SAML first redirects to the IdP on
    # sight; SAML last keeps the login form and shows an SSO link beside it.
    saml_extension_priority = var.saml_auto_redirect ? "saml" : "*, saml"
  }

  # Empty when SAML is off, so disabling it also revokes the admins it granted.
  saml_admins = {
    # Lowercased because the SAML extension lowercases every NameID. Group names
    # keep their case, so they must match the IdP exactly.
    users  = var.enable_saml ? [for u in var.saml_admin_users : lower(u)] : []
    groups = var.enable_saml ? var.saml_admin_groups : []
  }

  saml_compose_content = var.use_rds ? aws_s3_object.compose-yaml-rds[0].content : aws_s3_object.compose-yaml[0].content
}

resource "aws_s3_object" "saml-admins-json" {
  bucket     = aws_s3_bucket.b.id
  acl        = "private"
  key        = "saml_admins.json"
  content    = jsonencode(local.saml_admins)
  depends_on = [aws_s3_object.content]
}

# Recreates the containers whose settings changed, then reconciles the admins.
# nginx is restarted because it only resolves "guacamole" when it starts, and a
# recreated container can come back on a new IP.
# Runs after sync_connections because both need the first boot to have finished.
resource "null_resource" "sync_saml" {
  triggers = {
    compose_hash = md5(local.saml_compose_content)
    nginx_hash   = filemd5("${path.module}/myfiles/push-to-docker-host/nginx/templates-saml/guacamole.conf.template")
    script_hash  = filemd5("${path.module}/myfiles/push-to-docker-host/guac_saml_admins.sh")
    admins_hash  = md5(jsonencode(local.saml_admins))
    instance_id  = aws_instance.guac-server1.id
  }

  depends_on = [
    aws_s3_object.compose-yaml,
    aws_s3_object.compose-yaml-rds,
    aws_s3_object.content,
    aws_s3_object.saml-admins-json,
    null_resource.sync_connections,
  ]

  lifecycle {
    precondition {
      condition     = !var.enable_saml || (var.saml_idp_metadata_url != null && var.saml_public_url != null)
      error_message = "enable_saml = true requires saml_idp_metadata_url and saml_public_url."
    }
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      set -euo pipefail
      INSTANCE_ID="${aws_instance.guac-server1.id}"
      REGION="${var.region}"
      S3_URI="s3://${aws_s3_bucket.b.bucket}"

      echo "Waiting for SSM registration on $INSTANCE_ID..."
      for i in $(seq 1 24); do
        STATUS=$(aws ssm describe-instance-information --region "$REGION" \
          --filters "Key=InstanceIds,Values=$INSTANCE_ID" \
          --query "InstanceInformationList[0].PingStatus" --output text 2>/dev/null || echo "None")
        if [ "$STATUS" = "Online" ]; then
          break
        fi
        sleep 5
      done

      PARAMS_FILE=$(mktemp)
      trap 'rm -f "$PARAMS_FILE"' EXIT
      jq -n \
        --arg wait "cloud-init status --wait >/dev/null || true" \
        --arg sync "set -e; cd /guacamole-docker-compose; aws s3 cp $S3_URI/docker-compose.yml .; aws s3 cp $S3_URI/nginx/ ./nginx/ --recursive; aws s3 cp $S3_URI/saml_admins.json .; aws s3 cp $S3_URI/guac_saml_admins.sh .; docker compose up -d; docker compose restart nginx; bash ./guac_saml_admins.sh '${var.guac_admin_username}' '${var.guac_admin_password}' ./saml_admins.json" \
        '{commands: [$wait, $sync]}' > "$PARAMS_FILE"

      CMD_ID=$(aws ssm send-command --region "$REGION" \
        --instance-ids "$INSTANCE_ID" \
        --document-name "AWS-RunShellScript" \
        --parameters "file://$PARAMS_FILE" \
        --query "Command.CommandId" --output text)

      # Polled here because "aws ssm wait" gives up after 100 seconds, which
      # is shorter than the first boot this command may have to wait out.
      for i in $(seq 1 120); do
        RESULT=$(aws ssm get-command-invocation --region "$REGION" --command-id "$CMD_ID" --instance-id "$INSTANCE_ID" \
          --query "Status" --output text 2>/dev/null || echo "Pending")
        case "$RESULT" in
          Pending|InProgress|Delayed) sleep 10 ;;
          *) break ;;
        esac
      done

      aws ssm get-command-invocation --region "$REGION" --command-id "$CMD_ID" --instance-id "$INSTANCE_ID" \
        --query "{Status:Status,StdOut:StandardOutputContent,StdErr:StandardErrorContent}" --output json
      [ "$RESULT" = "Success" ]
    EOT
  }
}
