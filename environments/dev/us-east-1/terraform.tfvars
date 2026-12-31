aws_region     = "us-east-1"
project_prefix = "myapp-dev"

common_tags = {
  Environment = "Dev"
  Project     = "Agentic AI"
}

# ─── S3 ───────────────────────────────────────────────────────────────────────
buckets = {
  "bedrock_knowledgebase_bucket" = {
    bucket_name = "bedrock-knowledgebase-bucket-dev-us-east-1"
    versioning  = false
    use_kms     = true
  }
}

# ─── Bedrock Knowledge Bases ──────────────────────────────────────────────────
# Each entry creates: IAM role + AOSS collection + KNN index + Bedrock KB.
#
# additional_principals must include every IAM identity that needs direct
# index access:
#   - The Terraform runner role (ec2-demo-role) so the opensearch provider
#     can authenticate to AOSS during apply to create the KNN index.
#   - Any SageMaker roles, IAM users, or CI roles that query the index directly.
#
# The Bedrock KB service role (bedrock_iam_role_name) is added automatically
# via the indexes map — do not duplicate it here.
bedrock_knowledge_bases = {
  "kb" = {
    kb_name               = "dev-bedrock-knowledge-base"
    kb_model_id           = "amazon.titan-embed-text-v2:0"
    bedrock_iam_role_name = "Development-BedrockExecutionRole"
    aoss_collection_name  = "dev-bedrock-kb-coll"
    vector_index_name     = "dev-bedrock-knowledge-base-default-index"
    vector_dimension      = 1024
    chunking_strategy     = "DEFAULT"
    s3_bucket_key         = "bedrock_knowledgebase_bucket"
    s3_folder_prefix      = "input"

    # Add the EC2 runner role so it can create the KNN index via the
    # opensearch provider during terraform apply.
    # Add the Bedrock KB service role so Bedrock can validate the collection
    # during KB creation — without this, CreateKnowledgeBase returns 401.
    additional_principals = [
      "arn:aws:iam::689351349581:role/ec2-demo-role",
      "arn:aws:iam::689351349581:role/Development-BedrockExecutionRole",
    ]
  }
}

# ─── AOSS ─────────────────────────────────────────────────────────────────────
# false = private collection. Bedrock accesses it via SourceServices in the
# network policy. VPC workloads access it via the AOSS data-plane VPC endpoint.
aoss_allow_public = false

# ─── VPC Endpoints ────────────────────────────────────────────────────────────
vpc_endpoints_enabled = true

lambda_vpc_id           = "vpc-0e16693753294c783"
vpc_endpoint_vpc_cidr   = "10.0.0.0/16"
vpc_endpoint_subnet_ids = ["subnet-0c256d3841d8a43fb", "subnet-0a4f96bb8153913c3"]

# General interface endpoints — empty for now, add others when required
vpc_endpoint_interface_services = []

# Bedrock interface endpoints
vpc_endpoint_bedrock_services = ["bedrock", "bedrock-runtime", "bedrock-agent", "bedrock-agent-runtime", "bedrock-agentcore"]

# Leave empty for KB-only deployments — Bedrock endpoint SG falls back to VPC CIDR ingress.
# Set to your Lambda/ECS SG ID to restrict Bedrock endpoint ingress to that SG only.
compute_security_group_id = ""

enable_s3_gateway_endpoint       = false
enable_dynamodb_gateway_endpoint = false
