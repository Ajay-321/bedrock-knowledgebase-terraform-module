output "uploaded_keys" {
  description = "Map of local filename to S3 key for every uploaded document."
  value       = { for k, v in aws_s3_object.docs : k => v.key }
}

output "docs_hash" {
  description = "MD5 hash of all uploaded document contents combined. Changes whenever any file is added, removed, or modified — use this to trigger downstream re-ingestion."
  value       = md5(join(",", [for k, v in aws_s3_object.docs : v.etag]))
}
