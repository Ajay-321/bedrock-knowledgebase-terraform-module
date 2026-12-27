# ─── Common ───────────────────────────────────────────────────────────────────
variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "common_tags" {
  type        = map(string)
  default     = {}
  description = "Common tags to apply to all AWS resources"
}

# ─── KMS ──────────────────────────────────────────────────────────────────────
variable "kms_key_id" {
  type        = string
  description = "Custom KMS Key Id for encryption"
  default     = ""
}

# ─── S3 ───────────────────────────────────────────────────────────────────────
variable "buckets" {
  description = "Map of S3 buckets"
  type = map(object({
    bucket_name = string
    versioning  = optional(bool, false)
    use_kms     = optional(bool, false)
    tags        = optional(map(string), {})
  }))
}

variable "kb_s3_bucket_name_prefix" {
  description = "Name prefix used to locate the Knowledge Base S3 bucket in the s3_objects module."
  type        = string
  default     = ""
}

variable "bedrock_knowledgebase_bucket" {
  description = "Key into the buckets map that holds the KB data source bucket."
  type        = string
  default     = "bedrock_knowledgebase_bucket"
}

# ─── Bedrock Knowledge Base ───────────────────────────────────────────────────
variable "kb_model_id" {
  description = "The ID of the foundational model used by the knowledge base."
  type        = string
  default     = "amazon.titan-embed-text-v2:0"
}

variable "kb_name" {
  description = "The knowledge base name."
  type        = string
  default     = "resourceKB"
}

variable "kb_oss_collection_name" {
  description = "The name of the OSS collection for the knowledge base."
  type        = string
  default     = "bedrock-resource-kb"
}

variable "vector_dimension" {
  description = "The dimension of the vectors produced by the model."
  type        = number
  default     = 1024
}

variable "vector_index_name" {
  type        = string
  description = "OpenSearch Serverless index name for the Bedrock Knowledge Base."
}

variable "bedrock_iam_role_name" {
  type        = string
  description = "IAM role name with Bedrock and OpenSearch Serverless access."
}

variable "chunking_strategy" {
  type        = string
  description = "Chunking strategy to use (DEFAULT, FIXED_SIZE, HIERARCHICAL, SEMANTIC, NONE)"
  default     = "FIXED_SIZE"
  validation {
    condition     = contains(["DEFAULT", "FIXED_SIZE", "HIERARCHICAL", "SEMANTIC", "NONE"], var.chunking_strategy)
    error_message = "Chunking strategy must be one of: DEFAULT, FIXED_SIZE, HIERARCHICAL, SEMANTIC, NONE"
  }
}

variable "s3_folder_prefix" {
  description = "S3 folder prefix for knowledge base data source. Leave empty to process entire bucket."
  type        = string
  default     = ""
}

# Fixed Size Chunking
variable "fixed_size_max_tokens" {
  type    = number
  default = 1000
}

variable "fixed_size_overlap_percentage" {
  type    = number
  default = 20
}

# Hierarchical Chunking
variable "hierarchical_overlap_tokens" {
  type    = number
  default = 70
}

variable "hierarchical_parent_max_tokens" {
  type    = number
  default = 1000
}

variable "hierarchical_child_max_tokens" {
  type    = number
  default = 500
}

# Semantic Chunking
variable "semantic_max_tokens" {
  type    = number
  default = 512
}

variable "semantic_buffer_size" {
  type    = number
  default = 1
}

variable "semantic_breakpoint_percentile_threshold" {
  type    = number
  default = 75
}

variable "s3_objects_trigger" {
  description = "Trigger value from S3 objects module to force ingestion job when files change."
  type        = string
  default     = ""
}

variable "gha_role_name" {
  description = "Role name of the GitHub Actions OIDC role."
  type        = string
  default     = ""
}

variable "project_prefix" {
  description = "Short prefix used in resource Name tags (e.g. 'myapp-dev')."
  type        = string
  default     = ""
}

# ─── VPC Endpoints ────────────────────────────────────────────────────────────
variable "vpc_endpoints_enabled" {
  description = "Set to true to create VPC endpoints for private connectivity."
  type        = bool
  default     = false
}

variable "lambda_vpc_id" {
  description = "VPC ID where VPC endpoints and the OpenSearch private collection will be created."
  type        = string
  default     = ""
}

variable "vpc_endpoint_subnet_ids" {
  description = "Private subnet IDs for Interface endpoint ENIs (one per AZ recommended)."
  type        = list(string)
  default     = []
}

variable "vpc_endpoint_vpc_cidr" {
  description = "VPC CIDR block used for the general interface endpoint security group ingress rule."
  type        = string
  default     = ""
}

# General interface endpoints: ssm, kms, logs, monitoring, sqs, secretsmanager, ecr.api, ecr.dkr, etc.
variable "vpc_endpoint_interface_services" {
  description = "Service name suffixes for general Interface VPC endpoints. Full service name: com.amazonaws.<region>.<suffix>."
  type        = set(string)
  default     = []
}

# Bedrock-specific interface endpoints: bedrock, bedrock-runtime, bedrock-agent, etc.
variable "vpc_endpoint_bedrock_services" {
  description = "Service name suffixes for Bedrock Interface VPC endpoints. Full service name: com.amazonaws.<region>.<suffix>."
  type        = set(string)
  default     = ["bedrock", "bedrock-runtime", "bedrock-agent", "bedrock-agent-runtime"]
}

variable "enable_s3_gateway_endpoint" {
  description = "Create a Gateway VPC endpoint for S3."
  type        = bool
  default     = true
}

variable "enable_dynamodb_gateway_endpoint" {
  description = "Create a Gateway VPC endpoint for DynamoDB."
  type        = bool
  default     = true
}

# Optional — only needed when a known compute SG should be the sole source for
# Bedrock/AOSS endpoint ingress. Leave empty for a KB-only deployment.
variable "compute_security_group_id" {
  description = "Optional security group ID of the compute resource (Lambda, ECS task) that calls Bedrock. When set, the Bedrock endpoint SG restricts ingress to this SG. When empty, falls back to VPC CIDR ingress."
  type        = string
  default     = ""
}
