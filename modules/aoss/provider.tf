terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.11"
    }
    opensearch = {
      source  = "opensearch-project/opensearch"
      version = "~> 2.3.0"
    }
  }
}

# The opensearch provider is configured here using the collection endpoint that
# this module creates. Terraform resolves the URL lazily — the collection is
# created first, then the endpoint is used to authenticate for index creation
# in the same apply run.
#
# Because this module owns a provider block it cannot be used with for_each or
# count. Use one named module call per KB collection (same pattern as the
# reference implementation: module "aoss_policy_kb", module "aoss_warranty_kb").
provider "opensearch" {
  url         = aws_opensearchserverless_collection.this.collection_endpoint
  healthcheck = false
}
