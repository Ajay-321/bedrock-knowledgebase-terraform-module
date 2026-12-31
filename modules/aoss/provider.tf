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
      source                = "opensearch-project/opensearch"
      version               = "~> 2.3.0"
      configuration_aliases = [opensearch.this]
    }
  }
}
