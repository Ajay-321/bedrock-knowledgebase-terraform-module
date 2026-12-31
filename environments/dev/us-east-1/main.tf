locals {
  # vpc_endpoints uses count = 0/1 — guard the output access.
  aoss_vpce_id = var.vpc_endpoints_enabled ? module.vpc_endpoints[0].aoss_endpoint_id : ""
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
module "s3_object" {
  source = "../../../modules/s3_object"

  bedrock_knowledgebase_bucket = module.s3_bucket.bucket_ids[var.bedrock_knowledge_bases["kb"].s3_bucket_key]
  s3_prefix                    = var.bedrock_knowledge_bases["kb"].s3_folder_prefix

  depends_on = [module.s3_bucket]
}

# ─── VPC Endpoints ────────────────────────────────────────────────────────────
module "vpc_endpoints" {
  count  = var.vpc_endpoints_enabled ? 1 : 0
  source = "../../../modules/vpc_endpoints"

  vpc_id     = var.lambda_vpc_id
  subnet_ids = var.vpc_endpoint_subnet_ids
  vpc_cidr   = var.vpc_endpoint_vpc_cidr

  lambda_security_group_id    = var.compute_security_group_id
  agentcore_security_group_id = ""

  name_prefix = var.project_prefix

  enable_s3_gateway_endpoint       = var.enable_s3_gateway_endpoint
  enable_dynamodb_gateway_endpoint = var.enable_dynamodb_gateway_endpoint

  interface_endpoints = var.vpc_endpoint_interface_services
  bedrock_endpoints   = var.vpc_endpoint_bedrock_services

  common_tags = var.common_tags
}

# ─── TEMPORARY — restores the old module.aoss provider so Terraform can ───────
# destroy the orphaned opensearch_index.this["kb"] still in state.
# This block will be removed once the apply completes and state is clean.
module "aoss" {
  source = "../../../modules/aoss"

  collection_name       = var.bedrock_knowledge_bases["kb"].aoss_collection_name
  kms_key_arn           = module.kms_key.key_arn
  aws_region            = var.aws_region
  allow_public          = var.aoss_allow_public
  vpc_endpoint_id       = local.aoss_vpce_id
  additional_principals = var.bedrock_knowledge_bases["kb"].additional_principals
  common_tags           = var.common_tags

  indexes = {
    kb = {
      vector_index_name = var.bedrock_knowledge_bases["kb"].vector_index_name
      vector_dimension  = var.bedrock_knowledge_bases["kb"].vector_dimension
      kb_role_arn       = "arn:aws:iam::689351349581:role/${var.bedrock_knowledge_bases["kb"].bedrock_iam_role_name}"
    }
  }
}

# ─── COMMENTED OUT — pending clean destroy of orphaned state ──────────────────
# The resources below were previously deployed under different module addresses
# (module.aoss, module.iam, module.bedrock_kb). Apply this file as-is first to
# let Terraform destroy the orphaned state entries cleanly.
# Then uncomment everything below and apply again to recreate fresh.
# ──────────────────────────────────────────────────────────────────────────────

# module "iam_kb" {
#   source        = "../../../modules/iam"
#   role_name     = var.bedrock_knowledge_bases["kb"].bedrock_iam_role_name
#   s3_bucket_arn = module.s3_bucket.bucket_arns[var.bedrock_knowledge_bases["kb"].s3_bucket_key]
#   kms_key_arn   = module.kms_key.key_arn
#
#   opensearch_collection_arn = null
#   embedding_model_arn       = "arn:aws:bedrock:${var.aws_region}::foundation-model/${var.bedrock_knowledge_bases["kb"].kb_model_id}"
#   tags                      = var.common_tags
# }

# module "aoss_kb" {
#   source = "../../../modules/aoss"
#
#   collection_name = var.bedrock_knowledge_bases["kb"].aoss_collection_name
#   kms_key_arn     = module.kms_key.key_arn
#   aws_region      = var.aws_region
#
#   allow_public    = var.aoss_allow_public
#   vpc_endpoint_id = local.aoss_vpce_id
#
#   indexes = {
#     kb = {
#       vector_index_name = var.bedrock_knowledge_bases["kb"].vector_index_name
#       vector_dimension  = var.bedrock_knowledge_bases["kb"].vector_dimension
#       kb_role_arn       = module.iam_kb.role_arn
#     }
#   }
#
#   additional_principals = var.bedrock_knowledge_bases["kb"].additional_principals
#   common_tags           = var.common_tags
# }

# module "bedrock_kb" {
#   source = "../../../modules/bedrock_kb"
#
#   knowledge_bases = {
#     for key, kb in var.bedrock_knowledge_bases : key => {
#       kb_name           = kb.kb_name
#       kb_model_id       = kb.kb_model_id
#       collection_arn    = module.aoss_kb.collection_arn
#       vector_index_name = kb.vector_index_name
#       kb_role_arn       = module.iam_kb.role_arn
#       s3_bucket_arn     = module.s3_bucket.bucket_arns[kb.s3_bucket_key]
#       s3_folder_prefix  = kb.s3_folder_prefix
#       chunking_strategy = kb.chunking_strategy
#
#       fixed_size_max_tokens         = kb.fixed_size_max_tokens
#       fixed_size_overlap_percentage = kb.fixed_size_overlap_percentage
#
#       hierarchical_overlap_tokens    = kb.hierarchical_overlap_tokens
#       hierarchical_parent_max_tokens = kb.hierarchical_parent_max_tokens
#       hierarchical_child_max_tokens  = kb.hierarchical_child_max_tokens
#
#       semantic_max_tokens                      = kb.semantic_max_tokens
#       semantic_buffer_size                     = kb.semantic_buffer_size
#       semantic_breakpoint_percentile_threshold = kb.semantic_breakpoint_percentile_threshold
#     }
#   }
#
#   common_tags = var.common_tags
#
#   depends_on = [module.aoss_kb]
# }
