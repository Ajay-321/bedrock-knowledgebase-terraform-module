locals {
  # vpc_endpoints uses count = 0/1, so outputs are accessed via [0].
  # This local provides a safe empty default when VPC endpoints are disabled.
  aoss_vpce_id = var.vpc_endpoints_enabled ? module.vpc_endpoints[0].aoss_endpoint_id : ""
}

# Used to pass the Terraform runner identity into the AOSS data access policy
# so it can create the KNN index during apply.
data "aws_caller_identity" "current" {}

# ─── KMS Key ──────────────────────────────────────────────────────────────────
module "kms_key" {
  source                  = "../../../modules/kms"
  key_alias               = "${var.project_prefix}-kms-key"
  key_description         = "KMS key for Bedrock KB, S3, and OpenSearch encryption"
  deletion_window_in_days = 7
  enable_key_rotation     = true
  tags                    = var.common_tags
}

# ─── S3 Buckets ───────────────────────────────────────────────────────────────
module "s3_bucket" {
  source      = "../../../modules/s3_buckets"
  buckets     = var.buckets
  aws_region  = var.aws_region
  kms_key_id  = module.kms_key.key_id
  common_tags = var.common_tags
}

# ─── S3 Objects (KB documents) ────────────────────────────────────────────────
# Uploads every file from bedrock_knowledgebase_docs/ at the repo root into
# the KB bucket under the input/ prefix. The docs_hash output changes whenever
# any file changes — wire it into bedrock_kb to force re-ingestion on updates.
module "s3_object" {
  source = "../../../modules/s3_object"

  bedrock_knowledgebase_bucket = module.s3_bucket.bucket_ids[var.bedrock_knowledgebase_bucket]
  s3_prefix                    = var.s3_folder_prefix != "" ? var.s3_folder_prefix : "input"

  depends_on = [module.s3_bucket]
}

# ─── IAM Role for Bedrock KB ──────────────────────────────────────────────────
module "iam" {
  source        = "../../../modules/iam"
  role_name     = var.bedrock_iam_role_name
  s3_bucket_arn = module.s3_bucket.bucket_arns[var.bedrock_knowledgebase_bucket]
  kms_key_arn   = module.kms_key.key_arn

  # Wildcard ARN breaks the circular dependency:
  # collection ARN is only known after AOSS is created, which needs the role ARN first.
  opensearch_collection_arn = null
  embedding_model_arn       = "arn:aws:bedrock:${var.aws_region}::foundation-model/${var.kb_model_id}"
  tags                      = var.common_tags
}

# ─── VPC Endpoints ────────────────────────────────────────────────────────────
# Created before AOSS so the AOSS data-plane VPC endpoint ID (aoss_endpoint_id)
# is available to wire into the AOSS network policy (allow_public = false + SourceVPCEs).
module "vpc_endpoints" {
  count  = var.vpc_endpoints_enabled ? 1 : 0
  source = "../../../modules/vpc_endpoints"

  vpc_id     = var.lambda_vpc_id
  subnet_ids = var.vpc_endpoint_subnet_ids
  vpc_cidr   = var.vpc_endpoint_vpc_cidr

  # Optional — leave empty ("") for a KB-only deployment with no known caller SG.
  # When set, the Bedrock/AOSS endpoint SG restricts ingress to this SG only
  # (principle of least privilege). When empty, falls back to VPC CIDR ingress.
  lambda_security_group_id    = var.compute_security_group_id
  agentcore_security_group_id = ""

  name_prefix = var.project_prefix

  enable_s3_gateway_endpoint       = var.enable_s3_gateway_endpoint
  enable_dynamodb_gateway_endpoint = var.enable_dynamodb_gateway_endpoint

  interface_endpoints = var.vpc_endpoint_interface_services
  bedrock_endpoints   = var.vpc_endpoint_bedrock_services

  common_tags = var.common_tags
}

# ─── OpenSearch Serverless Collection (private) ───────────────────────────────
# allow_public = false puts the collection in private/VPC mode.
# vpc_endpoint_id passes the AOSS data-plane VPC endpoint ID into the network
# policy so only traffic arriving via that endpoint is accepted.
module "aoss" {
  source = "../../../modules/aoss"

  collection_name = var.kb_oss_collection_name
  kms_key_arn     = module.kms_key.key_arn
  aws_region      = var.aws_region

  allow_public    = !var.vpc_endpoints_enabled
  vpc_endpoint_id = local.aoss_vpce_id

  indexes = {
    "kb" = {
      vector_index_name = var.vector_index_name
      vector_dimension  = var.vector_dimension
      kb_role_arn       = module.iam.role_arn
    }
  }

  # Pass the Terraform runner ARN so it can create the KNN index via the
  # opensearch provider during apply. The KB role is already included via
  # the indexes map — additional_principals covers the runner identity only.
  additional_principals = [data.aws_caller_identity.current.arn]
  common_tags           = var.common_tags
}

# ─── Bedrock Knowledge Base ───────────────────────────────────────────────────
module "bedrock_kb" {
  source = "../../../modules/bedrock_kb"

  knowledge_bases = {
    "kb" = {
      kb_name           = var.kb_name
      kb_model_id       = var.kb_model_id
      collection_arn    = module.aoss.collection_arn
      vector_index_name = var.vector_index_name
      kb_role_arn       = module.iam.role_arn
      s3_bucket_arn     = module.s3_bucket.bucket_arns[var.bedrock_knowledgebase_bucket]
      s3_folder_prefix  = var.s3_folder_prefix
      chunking_strategy = var.chunking_strategy

      fixed_size_max_tokens         = var.fixed_size_max_tokens
      fixed_size_overlap_percentage = var.fixed_size_overlap_percentage

      hierarchical_overlap_tokens    = var.hierarchical_overlap_tokens
      hierarchical_parent_max_tokens = var.hierarchical_parent_max_tokens
      hierarchical_child_max_tokens  = var.hierarchical_child_max_tokens

      semantic_max_tokens                      = var.semantic_max_tokens
      semantic_buffer_size                     = var.semantic_buffer_size
      semantic_breakpoint_percentile_threshold = var.semantic_breakpoint_percentile_threshold
    }
  }

  common_tags = var.common_tags
}
