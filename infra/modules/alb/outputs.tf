output "security_group_id" {
  value = aws_security_group.alb.id
}

output "dns_name" {
  value = aws_lb.this.dns_name
}

output "backend_tg_arn" {
  value = aws_lb_target_group.backend.arn
}

output "mlflow_tg_arn" {
  value = aws_lb_target_group.mlflow.arn
}

output "grafana_tg_arn" {
  value = aws_lb_target_group.grafana.arn
}
