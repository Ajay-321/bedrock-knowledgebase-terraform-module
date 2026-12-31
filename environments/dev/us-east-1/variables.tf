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

variable "project_prefix" {
  description = "Short prefix used in resource Name tags (e.g. 'myapp-dev')."
  type        = string
  default     = ""
}

# ─── KMS ──────────────────────────────────────────────────────────────────────
variable "kms_key_id" {
  type        = string
  description = "Existing KMS key ID to use. Leave empty to let the kms module create one."
  default     = ""
}

# ─── S3 ───────────────────────────────────────────────────────────────────────
variable "buckets" {
  description = "Map of S3 buckets to create."
  type = map(object({
    bucket_name = string
    versioning  = optional(bool, false)
    use_kms     = optional(bool, false)
    tags        = optional(map(string), {})
  }))
}

# ─── Bedrock Knowledge Bases ──────────────────────────────────────────────────
# Single map drives all KB resources: IAM role, AOSS collection, index, and KB.
# Each entry creates one dedicated AOSS collection + index + Bedrock KB.
variable "bedrock_knowledge_bases" {
  description = "Map of Bedrock Knowledge Base configurations. Each entry creates one AOSS collection, one KNN index, and one Bedrock KB with its S3 data source."
  type = map(object({
    kb_name               = string
    kb_model_id           = optional(string, "amazon.titan-embed-text-v2:0")
    bedrock_iam_role_name = string
    aoss_collection_name  = string
    vector_index_name     = string
    vector_dimension      = optional(number, 1024)
    chunking_strategy     = optional(string, "DEFAULT")
    s3_bucket_key         = string
    s3_folder_prefix      = optional(string, "input")

    # IAM principals (beyond the KB role itself) to include in the AOSS data
    # access policy. Add the Terraform runner role, SageMaker roles, IAM users,
    # or any other identity that needs to read/write the index directly.
    additional_principals = optional(list(string), [])

    # Fixed-size chunking
    fixed_size_max_tokens         = optional(number, 1000)
    fixed_size_overlap_percentage = optional(number, 20)

    # Hierarchical chunking
    hierarchical_overlap_tokens    = optional(number, 70)
    hierarchical_parent_max_tokens = optional(number, 1000)
    hierarchical_child_max_tokens  = optional(number, 500)

    # Semantic chunking
    semantic_max_tokens                      = optional(number, 512)
    semantic_buffer_size                     = optional(number, 1)
    semantic_breakpoint_percentile_threshold = optional(number, 75)
  }))
}

# ─── AOSS ─────────────────────────────────────────────────────────────────────
variable "aoss_allow_public" {
  description = "Set to false (recommended) to keep the AOSS collection private. Bedrock accesses it via SourceServices in the network policy. VPC workloads access it via the AOSS data-plane VPC endpoint. Set to true only for testing without VPC endpoints."
  type        = bool
  default     = false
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

variable "vpc_endpoint_interface_services" {
  description = "Service name suffixes for general Interface VPC endpoints (ssm, kms, logs, etc.)."
  type        = set(string)
  default     = []
}

variable "vpc_endpoint_bedrock_services" {
  description = "Service name suffixes for Bedrock Interface VPC endpoints."
  type        = set(string)
  default     = ["bedrock", "bedrock-runtime", "bedrock-agent", "bedrock-agent-runtime"]
}

variable "enable_s3_gateway_endpoint" {
  description = "Create a free S3 Gateway VPC endpoint."
  type        = bool
  default     = true
}

variable "enable_dynamodb_gateway_endpoint" {
  description = "Create a free DynamoDB Gateway VPC endpoint."
  type        = bool
  default     = true
}

variable "compute_security_group_id" {
  description = "Optional SG ID of the compute resource (Lambda, ECS task) that calls Bedrock. When set, Bedrock/AOSS endpoint SG restricts ingress to this SG only. When empty, falls back to VPC CIDR ingress."
  type        = string
  default     = ""
}
