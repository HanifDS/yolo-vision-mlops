variable "project_name" {
  description = "Prefix for all resource names. Keep as 'mlops' unless you also edit monitoring/prometheus/prometheus.yml (it references backend.mlops.local)."
  type        = string
  default     = "mlops"
}

variable "aws_region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "eu-west-2"
}

variable "allowed_ip_cidr" {
  description = "Your IP in CIDR form (e.g. 81.2.3.4/32). MLflow and Grafana are only reachable from this address."
  type        = string
}

variable "github_repo" {
  description = "GitHub repo allowed to deploy via OIDC, as 'owner/repo' (e.g. hanif/mlops-project)"
  type        = string
}

variable "db_username" {
  description = "Master username for the MLflow Postgres database"
  type        = string
  default     = "mlflow"
}

variable "model_s3_uri" {
  description = "Optional s3://bucket/key.pt of trained weights. Empty = backend auto-downloads yolov8n (fine for first deploy)."
  type        = string
  default     = ""
}
