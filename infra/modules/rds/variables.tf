variable "name" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "private_subnet_ids" {
  type = list(string)
}

variable "source_security_group_id" {
  description = "Security group allowed to connect (the ECS tasks SG)"
  type        = string
}

variable "db_username" {
  type    = string
  default = "mlflow"
}
