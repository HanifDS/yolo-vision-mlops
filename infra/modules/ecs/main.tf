# ECS cluster (Fargate) running four services:
#   backend    x2  — YOLO inference API, behind the ALB, discoverable internally
#   mlflow     x1  — tracking server, behind the ALB (IP-restricted listener)
#   prometheus x1  — internal only, finds backend tasks via Cloud Map DNS
#   grafana    x1  — behind the ALB (IP-restricted listener)

resource "aws_ecs_cluster" "this" {
  name = "${var.name}-cluster"
}

# ---------------------------------------------------------------------------
# Service discovery: <service>.<name>.local inside the VPC
# ---------------------------------------------------------------------------
resource "aws_service_discovery_private_dns_namespace" "this" {
  name = "${var.name}.local"
  vpc  = var.vpc_id
}

resource "aws_service_discovery_service" "this" {
  for_each = toset(["backend", "mlflow", "prometheus"])

  name = each.value

  dns_config {
    namespace_id   = aws_service_discovery_private_dns_namespace.this.id
    routing_policy = "MULTIVALUE"

    dns_records {
      type = "A"
      ttl  = 10
    }
  }

  health_check_custom_config {
    failure_threshold = 1
  }
}

# ---------------------------------------------------------------------------
# Logs
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "this" {
  for_each = toset(["backend", "mlflow", "prometheus", "grafana"])

  name              = "/ecs/${var.name}-${each.value}"
  retention_in_days = 7
}

# ---------------------------------------------------------------------------
# Task definitions
# ---------------------------------------------------------------------------
resource "aws_ecs_task_definition" "backend" {
  family                   = "${var.name}-backend"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 2048
  memory                   = 8192 # YOLO + torch + video frames need headroom
  execution_role_arn       = var.execution_role_arn
  task_role_arn            = var.backend_task_role_arn

  container_definitions = jsonencode([{
    name      = "backend"
    image     = "${var.ecr_repo_urls["backend"]}:latest"
    essential = true

    portMappings = [{ containerPort = 5000, protocol = "tcp" }]

    environment = [
      { name = "MODEL_NAME", value = "yolov8n.pt" },
      { name = "MODEL_S3_URI", value = var.model_s3_uri },
      { name = "MODEL_VERSION", value = "v1" },
      { name = "DEFAULT_CONFIDENCE", value = "0.5" },
      { name = "MAX_VIDEO_MB", value = "50" },
      { name = "MAX_VIDEO_SECONDS", value = "15" }, # must finish inside CloudFront's 60s window
      { name = "SAMPLE_FPS", value = "5" },
      { name = "AWS_DEFAULT_REGION", value = var.region },
    ]

    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.this["backend"].name
        "awslogs-region"        = var.region
        "awslogs-stream-prefix" = "backend"
      }
    }
  }])
}

resource "aws_ecs_task_definition" "mlflow" {
  family                   = "${var.name}-mlflow"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 512
  memory                   = 1024
  execution_role_arn       = var.execution_role_arn
  task_role_arn            = var.mlflow_task_role_arn

  container_definitions = jsonencode([{
    name      = "mlflow"
    image     = "${var.ecr_repo_urls["mlflow"]}:latest"
    essential = true

    portMappings = [{ containerPort = 5000, protocol = "tcp" }]

    environment = [
      { name = "MLFLOW_DB_HOST", value = var.db_host },
      { name = "MLFLOW_DB_PORT", value = "5432" },
      { name = "MLFLOW_DB_NAME", value = var.db_name },
      { name = "MLFLOW_DB_USER", value = var.db_username },
      { name = "MLFLOW_ARTIFACT_ROOT", value = "s3://${var.artifacts_bucket_name}/" },
      { name = "AWS_DEFAULT_REGION", value = var.region },
    ]

    secrets = [
      { name = "MLFLOW_DB_PASSWORD", valueFrom = var.db_password_param_arn },
    ]

    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.this["mlflow"].name
        "awslogs-region"        = var.region
        "awslogs-stream-prefix" = "mlflow"
      }
    }
  }])
}

resource "aws_ecs_task_definition" "prometheus" {
  family                   = "${var.name}-prometheus"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 256
  memory                   = 1024
  execution_role_arn       = var.execution_role_arn
  task_role_arn            = var.monitoring_task_role_arn

  container_definitions = jsonencode([{
    name      = "prometheus"
    image     = "${var.ecr_repo_urls["prometheus"]}:latest"
    essential = true

    portMappings = [{ containerPort = 9090, protocol = "tcp" }]

    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.this["prometheus"].name
        "awslogs-region"        = var.region
        "awslogs-stream-prefix" = "prometheus"
      }
    }
  }])
}

resource "aws_ecs_task_definition" "grafana" {
  family                   = "${var.name}-grafana"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 512
  memory                   = 1024
  execution_role_arn       = var.execution_role_arn
  task_role_arn            = var.monitoring_task_role_arn

  container_definitions = jsonencode([{
    name      = "grafana"
    image     = "${var.ecr_repo_urls["grafana"]}:latest"
    essential = true

    portMappings = [{ containerPort = 3000, protocol = "tcp" }]

    environment = [
      { name = "PROMETHEUS_URL", value = "http://prometheus.${var.name}.local:9090" },
    ]

    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.this["grafana"].name
        "awslogs-region"        = var.region
        "awslogs-stream-prefix" = "grafana"
      }
    }
  }])
}

# ---------------------------------------------------------------------------
# Services
# ---------------------------------------------------------------------------
resource "aws_ecs_service" "backend" {
  name            = "${var.name}-backend"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.backend.arn
  desired_count   = 2
  launch_type     = "FARGATE"

  # Generous grace: first health check triggers the model download + load
  health_check_grace_period_seconds = 300

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [var.security_group_id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = var.backend_tg_arn
    container_name   = "backend"
    container_port   = 5000
  }

  service_registries {
    registry_arn = aws_service_discovery_service.this["backend"].arn
  }
}

resource "aws_ecs_service" "mlflow" {
  name            = "${var.name}-mlflow"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.mlflow.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  health_check_grace_period_seconds = 120

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [var.security_group_id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = var.mlflow_tg_arn
    container_name   = "mlflow"
    container_port   = 5000
  }

  service_registries {
    registry_arn = aws_service_discovery_service.this["mlflow"].arn
  }
}

resource "aws_ecs_service" "prometheus" {
  name            = "${var.name}-prometheus"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.prometheus.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [var.security_group_id]
    assign_public_ip = false
  }

  service_registries {
    registry_arn = aws_service_discovery_service.this["prometheus"].arn
  }
}

resource "aws_ecs_service" "grafana" {
  name            = "${var.name}-grafana"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.grafana.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  health_check_grace_period_seconds = 120

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [var.security_group_id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = var.grafana_tg_arn
    container_name   = "grafana"
    container_port   = 3000
  }
}
