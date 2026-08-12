variable "name" {
  type = string
}

variable "ecr_repo_arns" {
  type = list(string)
}

variable "models_bucket_arn" {
  type = string
}

variable "artifacts_bucket_arn" {
  type = string
}

variable "frontend_bucket_arn" {
  type = string
}

variable "db_password_param_arn" {
  type = string
}

variable "github_repo" {
  description = "owner/repo allowed to assume the deploy role"
  type        = string
}
