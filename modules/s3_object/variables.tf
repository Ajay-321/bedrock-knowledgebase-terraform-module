variable "bedrock_knowledgebase_bucket" {
  description = "Name of the S3 bucket to upload KB documents into."
  type        = string
}

variable "s3_prefix" {
  description = "S3 key prefix under which all documents are uploaded (no trailing slash)."
  type        = string
  default     = "input"
}

variable "docs_path" {
  description = "Absolute or relative path to the local directory containing KB documents. Defaults to bedrock_knowledgebase_docs/ at the repo root."
  type        = string
  default     = ""
}
