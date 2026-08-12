output "cluster_name" {
  value = aws_ecs_cluster.this.name
}

output "service_names" {
  value = [
    aws_ecs_service.backend.name,
    aws_ecs_service.mlflow.name,
    aws_ecs_service.prometheus.name,
    aws_ecs_service.grafana.name,
  ]
}
