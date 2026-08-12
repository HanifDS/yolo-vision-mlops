output "execution_role_arn" {
  value = aws_iam_role.execution.arn
}

output "backend_task_role_arn" {
  value = aws_iam_role.backend.arn
}

output "mlflow_task_role_arn" {
  value = aws_iam_role.mlflow.arn
}

output "monitoring_task_role_arn" {
  value = aws_iam_role.monitoring.arn
}

output "github_actions_role_arn" {
  value = aws_iam_role.github_actions.arn
}
