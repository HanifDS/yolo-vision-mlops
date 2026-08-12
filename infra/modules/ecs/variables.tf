variable "name" {
  type = string
}

variable "region" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "private_subnet_ids" {
  type = list(string)
}

variable "security_group_id" {
  type = string
}

variable "ecr_repo_urls" {
  description = "Map of repo key (backend/mlflow/prometheus/grafana) to repository URL"
  type        = map(string)
}

variable "execution_role_arn" {
  type = string
}

variable "backend_task_role_arn" {
  type = string
}

variable "mlflow_task_role_arn" {
  type = string
}

variable "monitoring_task_role_arn" {
  type = string
}

variable "backend_tg_arn" {
  type = string
}

variable "mlflow_tg_arn" {
  type = string
}

variable "grafana_tg_arn" {
  type = string
}

variable "db_host" {
  type = string
}

variable "db_name" {
  type = string
}

variable "db_username" {
  type = string
}

variable "db_password_param_arn" {
  type = string
}

variable "artifacts_bucket_name" {
  type = string
}

variable "model_s3_uri" {
  type    = string
  default = ""
}
