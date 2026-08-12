# Three buckets: static frontend, model weights, MLflow artifacts.
# All private; CloudFront reaches the frontend via Origin Access Control.

locals {
  buckets = {
    frontend  = "${var.name}-frontend-${var.suffix}"
    models    = "${var.name}-models-${var.suffix}"
    artifacts = "${var.name}-mlflow-artifacts-${var.suffix}"
  }
}

resource "aws_s3_bucket" "this" {
  for_each = local.buckets

  bucket        = each.value
  force_destroy = true # teardown-friendly
}

resource "aws_s3_bucket_public_access_block" "this" {
  for_each = aws_s3_bucket.this

  bucket = each.value.id

  block_public_acls       = true
  block_public_policy     = false # CloudFront OAC policy is attached later
  ignore_public_acls      = true
  restrict_public_buckets = false
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  for_each = aws_s3_bucket.this

  bucket = each.value.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}
