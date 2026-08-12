output "app_url" {
  description = "The app — open this in a browser"
  value       = "https://${module.cloudfront.domain_name}"
}

output "mlflow_url" {
  description = "MLflow UI (only reachable from your allowed IP)"
  value       = "http://${module.alb.dns_name}:5000"
}

output "grafana_url" {
  description = "Grafana (only reachable from your allowed IP, login admin/admin)"
  value       = "http://${module.alb.dns_name}:3000"
}

output "alb_dns_name" {
  value = module.alb.dns_name
}

output "ecr_repository_urls" {
  value = module.ecr.repository_urls
}

output "github_actions_role_arn" {
  description = "Set as AWS_ROLE_ARN variable in the GitHub repo"
  value       = module.iam.github_actions_role_arn
}

output "frontend_bucket_name" {
  description = "Set as FRONTEND_BUCKET variable in the GitHub repo"
  value       = module.s3.frontend_bucket_name
}

output "cloudfront_distribution_id" {
  description = "Set as CLOUDFRONT_ID variable in the GitHub repo"
  value       = module.cloudfront.distribution_id
}

output "rds_endpoint" {
  value = module.rds.address
}
