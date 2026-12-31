locals {
  # Resolve the docs directory.
  # When docs_path is not provided, default to bedrock_knowledgebase_docs/
  # relative to the root module (the environment directory calling this module).
  docs_dir = var.docs_path != "" ? var.docs_path : "${path.root}/bedrock_knowledgebase_docs"

  # Enumerate every file under the docs directory recursively.
  files = fileset(local.docs_dir, "**/*")

  content_type_map = {
    "txt"  = "text/plain"
    "pdf"  = "application/pdf"
    "doc"  = "application/msword"
    "docx" = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    "html" = "text/html"
    "htm"  = "text/html"
    "md"   = "text/markdown"
    "json" = "application/json"
    "csv"  = "text/csv"
  }
}

# Upload every file into the KB bucket under the configured prefix.
resource "aws_s3_object" "docs" {
  for_each = local.files

  bucket = var.bedrock_knowledgebase_bucket
  key    = "${var.s3_prefix}/${each.value}"
  source = "${local.docs_dir}/${each.value}"
  etag   = filemd5("${local.docs_dir}/${each.value}")

  content_type = lookup(
    local.content_type_map,
    lower(reverse(split(".", each.value))[0]),
    "application/octet-stream"
  )
}
