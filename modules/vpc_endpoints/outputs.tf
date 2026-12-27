output "general_interface_sg_id" {
  description = "Security group ID attached to general interface endpoints (VPC-CIDR ingress)."
  value       = aws_security_group.general_interface.id
}

output "bedrock_interface_sg_id" {
  description = "Security group ID attached to Bedrock and AOSS interface endpoints (Lambda-SG ingress only)."
  value       = aws_security_group.bedrock_interface.id
}

# ─── Gateway Endpoints ────────────────────────────────────────────────────────
output "s3_gateway_endpoint_id" {
  description = "ID of the S3 Gateway VPC endpoint (empty string if not enabled)."
  value       = var.enable_s3_gateway_endpoint ? aws_vpc_endpoint.s3_gateway[0].id : ""
}

output "dynamodb_gateway_endpoint_id" {
  description = "ID of the DynamoDB Gateway VPC endpoint (empty string if not enabled)."
  value       = var.enable_dynamodb_gateway_endpoint ? aws_vpc_endpoint.dynamodb_gateway[0].id : ""
}

# ─── General Interface Endpoints ──────────────────────────────────────────────
output "interface_endpoint_ids" {
  description = "Map of service suffix → VPC endpoint ID for general interface endpoints."
  value       = { for k, v in aws_vpc_endpoint.interface : k => v.id }
}

# ─── Bedrock Interface Endpoints ──────────────────────────────────────────────
output "bedrock_endpoint_ids" {
  description = "Map of service suffix → VPC endpoint ID for Bedrock interface endpoints."
  value       = { for k, v in aws_vpc_endpoint.bedrock : k => v.id }
}

# ─── AOSS Endpoints ───────────────────────────────────────────────────────────
output "aoss_interface_endpoint_id" {
  description = "ID of the AOSS control-plane Interface VPC endpoint."
  value       = aws_vpc_endpoint.aoss.id
}

output "aoss_endpoint_id" {
  description = "ID of the aws_opensearchserverless_vpc_endpoint (data-plane). Pass this to the aoss module's vpc_endpoint_id variable."
  value       = aws_opensearchserverless_vpc_endpoint.aoss.id
}
