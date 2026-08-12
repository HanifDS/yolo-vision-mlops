variable "name" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "public_subnet_ids" {
  type = list(string)
}

variable "allowed_ip_cidr" {
  description = "CIDR allowed to reach MLflow (:5000) and Grafana (:3000)"
  type        = string
}
