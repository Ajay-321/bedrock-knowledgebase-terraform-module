terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    opensearch = {
      source  = "opensearch-project/opensearch"
      version = "~> 2.3.0"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.11"
    }
  }

  required_version = "~> 1.12.0"
}

provider "aws" {
  region = var.aws_region
}

# ─── OpenSearch providers — one aliased block per KB collection ───────────────
# The opensearch provider must be configured with the collection endpoint URL.
# Provider blocks cannot use for_each, so one block per KB is declared here.
# The URL is only known after the collection is created; Terraform resolves it
# lazily on the apply pass that creates the index.
#
# When adding a new KB entry to var.bedrock_knowledge_bases:
#   1. Add a matching provider "opensearch" block below with a new alias.
#   2. Pass it to the module.aoss call via providers = { opensearch.this = opensearch.<alias> }.
provider "opensearch" {
  alias       = "kb"
  url         = module.aoss["kb"].collection_endpoint
  healthcheck = false
}
