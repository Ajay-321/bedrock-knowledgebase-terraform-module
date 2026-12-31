data "aws_region" "this" {}

# Auto-discover route tables associated with the provided subnets.
# This allows Gateway endpoints (S3, DynamoDB) to add routes automatically
# without requiring the caller to pass route_table_ids explicitly.
data "aws_route_tables" "private" {
  vpc_id = var.vpc_id

  filter {
    name   = "association.subnet-id"
    values = var.subnet_ids
  }
}

locals {
  region          = data.aws_region.this.region
  route_table_ids = tolist(data.aws_route_tables.private.ids)
}

# ─── Security Group: General Interface Endpoints ──────────────────────────────
# Allows port 443 from the full VPC CIDR. Used by non-Bedrock interface endpoints
# (SSM, KMS, CloudWatch Logs, SQS, Secrets Manager, ECR, etc.)
resource "aws_security_group" "general_interface" {
  name        = "${var.name_prefix}-general-vpce-sg"
  description = "Allow HTTPS from VPC CIDR to general Interface VPC endpoints"
  vpc_id      = var.vpc_id

  ingress {
    description = "HTTPS from VPC"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    description = "Allow all egress"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.common_tags, { Name = "${var.name_prefix}-general-vpce-sg" })
}

# ─── Security Group: Bedrock & AOSS Interface Endpoints ───────────────────────
# When a compute SG is provided (lambda_security_group_id / agentcore_security_group_id),
# ingress is restricted to those SGs only — tightest posture, recommended for
# Lambda / ECS workloads where the caller SG is known.
# When no compute SG is provided (pure KB deployment, no Lambda), ingress falls
# back to the full VPC CIDR — same behaviour as the general interface SG.
locals {
  # Collect only the non-empty compute SG IDs supplied by the caller.
  compute_sg_ids = compact([
    var.lambda_security_group_id,
    var.agentcore_security_group_id,
  ])

  # True when at least one compute SG was provided.
  use_sg_source = length(local.compute_sg_ids) > 0
}

resource "aws_security_group" "bedrock_interface" {
  name        = "${var.name_prefix}-bedrock-runtime-vpce-sg"
  description = "Allow HTTPS to Bedrock and AOSS Interface VPC endpoints"
  vpc_id      = var.vpc_id

  # SG-source ingress rule — created only when at least one compute SG is supplied.
  dynamic "ingress" {
    for_each = local.use_sg_source ? [1] : []
    content {
      description     = "HTTPS from compute security group(s)"
      from_port       = 443
      to_port         = 443
      protocol        = "tcp"
      security_groups = local.compute_sg_ids
    }
  }

  # CIDR-source ingress rule — fallback when no compute SG is supplied.
  dynamic "ingress" {
    for_each = local.use_sg_source ? [] : [1]
    content {
      description = "HTTPS from VPC CIDR (no compute SG supplied)"
      from_port   = 443
      to_port     = 443
      protocol    = "tcp"
      cidr_blocks = [var.vpc_cidr]
    }
  }

  egress {
    description = "Allow all egress"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.common_tags, { Name = "${var.name_prefix}-bedrock-vpce-sg" })
}

# ─── Gateway Endpoint: S3 ─────────────────────────────────────────────────────
# Free, no SG/subnet needed. Routes S3 traffic inside the VPC fabric.
resource "aws_vpc_endpoint" "s3_gateway" {
  count = var.enable_s3_gateway_endpoint ? 1 : 0

  vpc_id            = var.vpc_id
  service_name      = "com.amazonaws.${local.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = local.route_table_ids

  tags = merge(var.common_tags, { Name = "${var.name_prefix}-s3-gateway-vpce" })
}

# ─── Gateway Endpoint: DynamoDB ───────────────────────────────────────────────
# Free, no SG/subnet needed. Routes DynamoDB traffic inside the VPC fabric.
resource "aws_vpc_endpoint" "dynamodb_gateway" {
  count = var.enable_dynamodb_gateway_endpoint ? 1 : 0

  vpc_id            = var.vpc_id
  service_name      = "com.amazonaws.${local.region}.dynamodb"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = local.route_table_ids

  tags = merge(var.common_tags, { Name = "${var.name_prefix}-dynamodb-gateway-vpce" })
}

# ─── Interface Endpoints: General Services ────────────────────────────────────
# e.g. ssm, kms, logs, monitoring, sqs, secretsmanager, ecr.api, ecr.dkr
resource "aws_vpc_endpoint" "interface" {
  for_each = var.interface_endpoints

  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.${local.region}.${each.key}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = var.subnet_ids
  security_group_ids  = [aws_security_group.general_interface.id]
  private_dns_enabled = true

  tags = merge(var.common_tags, { Name = "${var.name_prefix}-${each.key}-vpce" })
}

# ─── Interface Endpoints: Bedrock Services ────────────────────────────────────
# bedrock, bedrock-runtime, bedrock-agent, bedrock-agent-runtime
# Uses the tighter Lambda-only security group (ref: AWS sample pattern).
resource "aws_vpc_endpoint" "bedrock" {
  for_each = var.bedrock_endpoints

  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.${local.region}.${each.key}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = var.subnet_ids
  security_group_ids  = [aws_security_group.bedrock_interface.id]
  private_dns_enabled = true

  tags = merge(var.common_tags, { Name = "${var.name_prefix}-${each.key}-vpce" })
}

# ─── AOSS AZ filtering ────────────────────────────────────────────────────────
# com.amazonaws.<region>.aoss is not available in every AZ.
# Look up which AZs the service supports and filter the caller-supplied subnets
# down to only those that are in a supported AZ.
data "aws_vpc_endpoint_service" "aoss" {
  service_name = "com.amazonaws.${local.region}.aoss"
}

data "aws_subnet" "provided" {
  for_each = toset(var.subnet_ids)
  id       = each.value
}

locals {
  aoss_supported_subnet_ids = [
    for id in var.subnet_ids :
    id if contains(data.aws_vpc_endpoint_service.aoss.availability_zones, data.aws_subnet.provided[id].availability_zone)
  ]
}

# ─── Interface Endpoint: AOSS Control Plane ───────────────────────────────────
# Standard VPC Interface endpoint for the AOSS management/control-plane API.
# Uses the Bedrock/Lambda security group — same access pattern.
# Subnets are filtered to those whose AZ is supported by the AOSS endpoint service.
resource "aws_vpc_endpoint" "aoss" {
  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.${local.region}.aoss"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = local.aoss_supported_subnet_ids
  security_group_ids  = [aws_security_group.bedrock_interface.id]
  private_dns_enabled = true

  tags = merge(var.common_tags, { Name = "${var.name_prefix}-aoss-vpce" })
}

# ─── AOSS Data-Plane VPC Endpoint for private aoss collection ─────────────────────────────────────────────
# Its ID is what the AOSS network policy SourceVPCEs field accepts.
# Pass this to the aoss module's vpc_endpoint_id variable.
resource "aws_opensearchserverless_vpc_endpoint" "aoss" {
  name               = "${var.name_prefix}-aoss-vpce"
  vpc_id             = var.vpc_id
  subnet_ids         = local.aoss_supported_subnet_ids
  security_group_ids = [aws_security_group.bedrock_interface.id]
}
