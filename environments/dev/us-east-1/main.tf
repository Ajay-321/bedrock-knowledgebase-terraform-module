locals {
  # vpc_endpoints uses count = 0/1 — guard the output access.
  aoss_vpce_id = var.vpc_endpoints_enabled ? module.vpc_endpoints[0].aoss_endpoint_id : ""

  # Build the AOSS collection ARN map so bedrock_kb can reference each
  # collection by its knowledge base key without a circular dependency.
  aoss_collection_arns = {
    kb = module.aoss_kb.collection_arn
  }
}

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
# the KB bucket under the configured prefix.
module "s3_object" {
  source = "../../../modules/s3_object"

  bedrock_knowledgebase_bucket = module.s3_bucket.bucket_ids[var.bedrock_knowledge_bases["kb"].s3_bucket_key]
  s3_prefix                    = var.bedrock_knowledge_bases["kb"].s3_folder_prefix

  depends_on = [module.s3_bucket]
}

# ─── IAM Role — KB ────────────────────────────────────────────────────────────
module "iam_kb" {
  source        = "../../../modules/iam"
  role_name     = var.bedrock_knowledge_bases["kb"].bedrock_iam_role_name
  s3_bucket_arn = module.s3_bucket.bucket_arns[var.bedrock_knowledge_bases["kb"].s3_bucket_key]
  kms_key_arn   = module.kms_key.key_arn

  # null → wildcard ARN inside the module to avoid the circular dependency
  # (role ARN needed to create collection, collection ARN needed to scope role).
  opensearch_collection_arn = null
  embedding_model_arn       = "arn:aws:bedrock:${var.aws_region}::foundation-model/${var.bedrock_knowledge_bases["kb"].kb_model_id}"
  tags                      = var.common_tags
}

# ─── VPC Endpoints ────────────────────────────────────────────────────────────
# Created before AOSS so the AOSS data-plane VPC endpoint ID is available
# to wire into each collection's network policy (SourceVPCEs).
module "vpc_endpoints" {
  count  = var.vpc_endpoints_enabled ? 1 : 0
  source = "../../../modules/vpc_endpoints"

  vpc_id     = var.lambda_vpc_id
  subnet_ids = var.vpc_endpoint_subnet_ids
  vpc_cidr   = var.vpc_endpoint_vpc_cidr

  # Leave empty for KB-only deployments — falls back to VPC CIDR ingress.
  # Set to your Lambda/ECS task SG to restrict Bedrock/AOSS endpoint ingress.
  lambda_security_group_id    = var.compute_security_group_id
  agentcore_security_group_id = ""

  name_prefix = var.project_prefix

  enable_s3_gateway_endpoint       = var.enable_s3_gateway_endpoint
  enable_dynamodb_gateway_endpoint = var.enable_dynamodb_gateway_endpoint

  interface_endpoints = var.vpc_endpoint_interface_services
  bedrock_endpoints   = var.vpc_endpoint_bedrock_services

  common_tags = var.common_tags
}

# ─── AOSS Collection — KB ─────────────────────────────────────────────────────
# Each KB gets its own dedicated collection + index.
# Provider blocks cannot use for_each, so one named module call per KB is
# required (same pattern as the reference implementation).
# The aliased opensearch provider is passed in via the providers argument so
# the module does not own any provider configuration itself — this is what
# allows future for_each usage if Terraform lifts the restriction.
#
# additional_principals must list every IAM identity that needs direct index
# access beyond the KB service role (which is wired via the indexes map):
#   - The Terraform runner role (ec2-demo-role) so the opensearch provider can
#     authenticate to AOSS during apply to create the KNN index.
#   - Any SageMaker roles, IAM users, or CI pipeline roles from tfvars.
module "aoss_kb" {
  source = "../../../modules/aoss"

  providers = {
    opensearch.this = opensearch.kb
  }

  collection_name = var.bedrock_knowledge_bases["kb"].aoss_collection_name
  kms_key_arn     = module.kms_key.key_arn
  aws_region      = var.aws_region

  allow_public    = var.aoss_allow_public
  vpc_endpoint_id = local.aoss_vpce_id

  indexes = {
    kb = {
      vector_index_name = var.bedrock_knowledge_bases["kb"].vector_index_name
      vector_dimension  = var.bedrock_knowledge_bases["kb"].vector_dimension
      kb_role_arn       = module.iam_kb.role_arn
    }
  }

  additional_principals = var.bedrock_knowledge_bases["kb"].additional_principals
  common_tags           = var.common_tags
}

# ─── Bedrock Knowledge Base ───────────────────────────────────────────────────
module "bedrock_kb" {
  source = "../../../modules/bedrock_kb"

  knowledge_bases = {
    for key, kb in var.bedrock_knowledge_bases : key => {
      kb_name           = kb.kb_name
      kb_model_id       = kb.kb_model_id
      collection_arn    = local.aoss_collection_arns[key]
      vector_index_name = kb.vector_index_name
      kb_role_arn       = module.iam_kb.role_arn
      s3_bucket_arn     = module.s3_bucket.bucket_arns[kb.s3_bucket_key]
      s3_folder_prefix  = kb.s3_folder_prefix
      chunking_strategy = kb.chunking_strategy

      fixed_size_max_tokens         = kb.fixed_size_max_tokens
      fixed_size_overlap_percentage = kb.fixed_size_overlap_percentage

      hierarchical_overlap_tokens    = kb.hierarchical_overlap_tokens
      hierarchical_parent_max_tokens = kb.hierarchical_parent_max_tokens
      hierarchical_child_max_tokens  = kb.hierarchical_child_max_tokens

      semantic_max_tokens                      = kb.semantic_max_tokens
      semantic_buffer_size                     = kb.semantic_buffer_size
      semantic_breakpoint_percentile_threshold = kb.semantic_breakpoint_percentile_threshold
    }
  }

  common_tags = var.common_tags

  depends_on = [module.aoss_kb]
}
