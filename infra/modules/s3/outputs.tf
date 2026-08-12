output "frontend_bucket_id" {
  value = aws_s3_bucket.this["frontend"].id
}

output "frontend_bucket_name" {
  value = aws_s3_bucket.this["frontend"].bucket
}

output "frontend_bucket_arn" {
  value = aws_s3_bucket.this["frontend"].arn
}

output "frontend_bucket_regional_domain_name" {
  value = aws_s3_bucket.this["frontend"].bucket_regional_domain_name
}

output "models_bucket_name" {
  value = aws_s3_bucket.this["models"].bucket
}

output "models_bucket_arn" {
  value = aws_s3_bucket.this["models"].arn
}

output "artifacts_bucket_name" {
  value = aws_s3_bucket.this["artifacts"].bucket
}

output "artifacts_bucket_arn" {
  value = aws_s3_bucket.this["artifacts"].arn
}
