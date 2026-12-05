locals {
  mime_types = {
    "css"      = "text/css"
    "html"     = "text/html"
    "ico"      = "image/vnd.microsoft.icon"
    "js"       = "application/javascript"
    "json"     = "application/json"
    "map"      = "application/json"
    "png"      = "image/png"
    "svg"      = "image/svg+xml"
    "txt"      = "text/plain"
    "wav"      = "audio/wav"
    "jpg"      = "image/jpeg"
    "yaml"     = "text/yaml"
    "yml"      = "text/yaml"
    "sh"       = "text/x-shellscript"
    "template" = "text/template"
    "md"       = "text/md"
    "py"       = "application/x-python-code"
  }
}

resource "aws_s3_bucket" "b" {
  #bucket        = var.s3_bucket_name
  bucket        = "quac-source-${random_string.seed_string.result}"
  force_destroy = true
  tags = {
    Name        = "guac-source-${random_string.seed_string.result}"
    Environment = "dev"
  }
}

# #move all files to s3 with folders
resource "aws_s3_object" "content" {
  for_each = fileset("${path.module}/myfiles/push-to-docker-host/", "**/*.*")

  bucket       = aws_s3_bucket.b.id
  key          = each.key
  source       = "${path.module}/myfiles/push-to-docker-host/${each.key}"
  content_type = lookup(tomap(local.mime_types), element(split(".", each.key), length(split(".", each.key)) - 1))
  etag         = filemd5("${path.module}/myfiles/push-to-docker-host/${each.key}")
}

resource "aws_iam_role" "s3_role_guac" {
  name               = "guac_role"
  assume_role_policy = data.aws_iam_policy_document.guac_role_assume_role_policy.json

  # Combined Inline Policy for EC2 Describe and SSM Get Permissions
  inline_policy {
    name = "guac_inline_policy"

    policy = jsonencode({
      Version = "2012-10-17"
      Statement = [
        {
          Action = [
            "s3:GetBucketLocation",
            "s3:ListAllMyBuckets"
          ]
          Effect   = "Allow",
          Resource = "arn:aws:s3:::*"
        },
        {
          Action = [
            "s3:*"
          ]
          Effect = "Allow",
          Resource = [
            "${aws_s3_bucket.b.arn}",
            "${aws_s3_bucket.b.arn}/*"
          ]
        },
        {
          Effect = "Allow"
          Action = [
            "ec2:Describe*",
            "ssm:GetParameter",
            "ssm:GetParameters",
            "ssm:GetParametersByPath"
          ]
          Resource = [
            "*",
            "arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter/guac/*" # Adjust this as needed
          ]
        },
      ]
    })
  }
}

# Assume Role Policy for guac
data "aws_iam_policy_document" "guac_role_assume_role_policy" {
  statement {
    actions = ["sts:AssumeRole"]

    # Only the guac-server1 instance profile assumes this role; it grants s3:*
    # on the bucket holding connections.json (target credentials).
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

# Instance Profile for EC2 Instances
resource "aws_iam_instance_profile" "guac_profile" {
  name = "guac_profile"
  role = aws_iam_role.s3_role_guac.name
}

# Lets SSM Agent (pre-installed on the Ubuntu AMI) register with Systems
# Manager, so guac-server1 can be reached with "aws ssm send-command" instead
# of opening SSH — used by connections_sync.tf to re-run
# guac_add_connections.sh without recreating the instance.
resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.s3_role_guac.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

##############################################

resource "random_string" "db_pass" {
  length  = 16
  special = true
  upper   = true
  lower   = true
  numeric = true
}

locals {
  template_vars = merge(local.saml_template_vars, {
    db_pass             = random_string.db_pass.result
    guac_admin_username = var.guac_admin_username
  })
}

locals {
  template_vars_rds = merge(local.saml_template_vars, {
    db_pass             = var.guac_db_password
    db_user             = var.guac_db_username
    db_host             = var.guac_db_address
    db_name             = var.guac_db_name
    guac_admin_username = var.guac_admin_username
  })
}

resource "aws_s3_object" "compose-yaml" {
  count      = var.use_rds ? 0 : 1
  bucket     = aws_s3_bucket.b.id
  acl        = "private"
  key        = "docker-compose.yml"
  content    = templatefile("${path.module}/myfiles/docker-compose.yml.tpl", local.template_vars)
  depends_on = [aws_s3_object.content]
}

resource "aws_s3_object" "compose-yaml-rds" {
  count      = var.use_rds ? 1 : 0
  bucket     = aws_s3_bucket.b.id
  acl        = "private"
  key        = "docker-compose.yml"
  content    = templatefile("${path.module}/myfiles/docker-compose-rds.yml.tpl", local.template_vars_rds)
  depends_on = [aws_s3_object.content]
}

##############################################

locals {
  guac_connections = [
    for i, t in var.guac_target_instances : {
      name     = coalesce(t.name, lookup(data.aws_instance.guac_targets[tostring(i)].tags, "Name", t.instance_id))
      protocol = t.protocol
      parameters = merge(
        {
          hostname = data.aws_instance.guac_targets[tostring(i)].private_ip
          port     = tostring(coalesce(t.port, t.protocol == "rdp" ? 3389 : 22))
          username = t.username
        },
        t.password != null ? { password = t.password } : {},
        t.private_key != null ? { "private-key" = t.private_key } : {},
        t.protocol == "rdp" ? { security = "any", "ignore-cert" = "true" } : {},
      )
    }
  ]
}

# Synced down onto the instance alongside docker-compose.yml (see the
# recursive "aws s3 cp" in guacdeploy.sh) and consumed by
# guac_add_connections.sh after "docker compose up -d".
resource "aws_s3_object" "connections-json" {
  bucket     = aws_s3_bucket.b.id
  acl        = "private"
  key        = "connections.json"
  content    = jsonencode(local.guac_connections)
  depends_on = [aws_s3_object.content]
}