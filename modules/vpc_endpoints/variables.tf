variable "vpc_id" {
  description = "VPC ID in which to create all endpoints."
  type        = string
}

variable "subnet_ids" {
  description = "Subnet IDs for Interface endpoint ENIs (one per AZ recommended)."
  type        = list(string)
}

variable "vpc_cidr" {
  description = "VPC CIDR block. Used for the general interface endpoint security group ingress rule (port 443)."
  type        = string
}

variable "lambda_security_group_id" {
  description = "Optional security group ID of the compute resource (Lambda, ECS task, EC2) that calls Bedrock/AOSS. When provided, the Bedrock endpoint SG restricts ingress to this SG only. When empty, ingress falls back to the VPC CIDR (same as the general interface endpoint SG)."
  type        = string
  default     = ""
}

variable "agentcore_security_group_id" {
  description = "Security group ID of the Bedrock AgentCore runtime container. Added to Bedrock interface endpoint ingress so the container can call Bedrock APIs via VPC endpoint instead of NAT."
  type        = string
  default     = ""
}

variable "name_prefix" {
  description = "Prefix for resource Name tags (e.g. 'efm-digiadvisor-dev')."
  type        = string
}

# ─── Gateway Endpoints (free, no SG/subnet required) ─────────────────────────
variable "enable_s3_gateway_endpoint" {
  description = "Create a Gateway VPC endpoint for S3. Adds a route to all route_table_ids."
  type        = bool
  default     = true
}

variable "enable_dynamodb_gateway_endpoint" {
  description = "Create a Gateway VPC endpoint for DynamoDB. Adds a route to all route_table_ids."
  type        = bool
  default     = true
}

# ─── General Interface Endpoints ──────────────────────────────────────────────
# e.g. ssm, kms, logs, monitoring, sqs, secretsmanager, ecr.api, ecr.dkr
# A security group allowing port 443 from the VPC CIDR is attached.
variable "interface_endpoints" {
  description = "Set of AWS service name suffixes for general Interface VPC endpoints. Full service name becomes com.amazonaws.<region>.<suffix>."
  type        = set(string)
  default     = []
}

# ─── Bedrock Interface Endpoints ──────────────────────────────────────────────
# A tighter security group allowing port 443 only from the Lambda SG is attached.
variable "bedrock_endpoints" {
  description = "Set of Bedrock service name suffixes for Interface VPC endpoints. Full service name becomes com.amazonaws.<region>.<suffix>."
  type        = set(string)
  default     = ["bedrock", "bedrock-runtime", "bedrock-agent", "bedrock-agent-runtime"]
}

variable "common_tags" {
  description = "Tags applied to all resources."
  type        = map(string)
  default     = {}
}
