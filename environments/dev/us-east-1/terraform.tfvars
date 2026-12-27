aws_region = "us-east-1"

common_tags = {
  Environment = "Dev"
  Project     = "Agentic AI"
}

# ─── KMS ──────────────────────────────────────────────────────────────────────
# kms_alias_name  = "dev-us-east-1-kms-key"
# kms_description = "Key used for Encryption"

# ─── S3 ───────────────────────────────────────────────────────────────────────
buckets = {
  "bedrock_knowledgebase_bucket" = {
    bucket_name = "bedrock-knowledgebase-bucket-dev-us-east-1"
    versioning  = false
    use_kms     = true
  }
}

# Key into the buckets map above that holds the KB data source bucket.
bedrock_knowledgebase_bucket = "bedrock_knowledgebase_bucket"

# ─── Bedrock Knowledge Base ───────────────────────────────────────────────────
vector_index_name      = "dev-bedrock-knowledge-base-default-index"
kb_name                = "dev-bedrock-knowledge-base"
chunking_strategy      = "DEFAULT"
kb_model_id            = "amazon.titan-embed-text-v2:0"
kb_oss_collection_name = "dev-bedrock-kb-coll"
s3_folder_prefix       = "input"
bedrock_iam_role_name  = "Development-BedrockExecutionRole"
vector_dimension       = 1024
project_prefix         = "myapp-dev"

# ─── VPC Endpoints ────────────────────────────────────────────────────────────
vpc_endpoints_enabled = true

lambda_vpc_id           = "vpc-0e16693753294c783"                  # replace with your VPC ID
vpc_endpoint_vpc_cidr   = "10.0.0.0/16"                        # replace with your VPC CIDR
vpc_endpoint_subnet_ids = ["subnet-0c256d3841d8a43fb", "subnet-0a4f96bb8153913c3"] # private subnets, one per AZ

# General interface endpoints (port 443 open to VPC CIDR)
vpc_endpoint_interface_services = ["ssm", "kms", "sqs", "logs", "monitoring", "secretsmanager", "ecr.api", "ecr.dkr", "xray", "execute-api"]

# Bedrock interface endpoints (ingress restricted to compute SG or VPC CIDR)
vpc_endpoint_bedrock_services = ["bedrock", "bedrock-runtime", "bedrock-agent", "bedrock-agent-runtime", "bedrock-agentcore"]

# Optional: set to your Lambda/ECS task SG to restrict Bedrock endpoint ingress
# to that SG only. Leave empty ("") for KB-only deployments — falls back to VPC CIDR.
compute_security_group_id = "" # e.g. "sg-0abc123456789"

enable_s3_gateway_endpoint       = true
enable_dynamodb_gateway_endpoint = true
