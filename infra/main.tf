data "aws_caller_identity" "current" {}

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  name   = var.project_name
  azs    = slice(data.aws_availability_zones.available.names, 0, 2)
  suffix = data.aws_caller_identity.current.account_id
}

# ---------------------------------------------------------------------------
# Networking
# ---------------------------------------------------------------------------
module "vpc" {
  source = "./modules/vpc"

  name = local.name
  cidr = "10.0.0.0/16"
  azs  = local.azs
}

# ---------------------------------------------------------------------------
# Container registry + buckets
# ---------------------------------------------------------------------------
module "ecr" {
  source = "./modules/ecr"

  name         = local.name
  repositories = ["backend", "mlflow", "prometheus", "grafana"]
}

module "s3" {
  source = "./modules/s3"

  name   = local.name
  suffix = local.suffix
}

# ---------------------------------------------------------------------------
# Load balancer (public) and the shared security group for ECS tasks.
# The tasks SG lives at the root to avoid a module cycle:
# RDS needs it as a source, ECS needs RDS's endpoint.
# ---------------------------------------------------------------------------
module "alb" {
  source = "./modules/alb"

  name              = local.name
  vpc_id            = module.vpc.vpc_id
  public_subnet_ids = module.vpc.public_subnet_ids
  allowed_ip_cidr   = var.allowed_ip_cidr
}

resource "aws_security_group" "ecs_tasks" {
  name_prefix = "${local.name}-tasks-"
  description = "ECS tasks: traffic from ALB + task-to-task"
  vpc_id      = module.vpc.vpc_id

  ingress {
    description     = "Backend + MLflow from ALB"
    from_port       = 5000
    to_port         = 5000
    protocol        = "tcp"
    security_groups = [module.alb.security_group_id]
  }

  ingress {
    description     = "Grafana from ALB"
    from_port       = 3000
    to_port         = 3000
    protocol        = "tcp"
    security_groups = [module.alb.security_group_id]
  }

  ingress {
    description = "Task-to-task (Prometheus scrapes, Grafana queries)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    self        = true
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  lifecycle {
    create_before_destroy = true
  }
}

# ---------------------------------------------------------------------------
# Database (MLflow backend store)
# ---------------------------------------------------------------------------
module "rds" {
  source = "./modules/rds"

  name                     = local.name
  vpc_id                   = module.vpc.vpc_id
  private_subnet_ids       = module.vpc.private_subnet_ids
  source_security_group_id = aws_security_group.ecs_tasks.id
  db_username              = var.db_username
}

# ---------------------------------------------------------------------------
# IAM: task roles + GitHub Actions OIDC deploy role
# ---------------------------------------------------------------------------
module "iam" {
  source = "./modules/iam"

  name                  = local.name
  ecr_repo_arns         = values(module.ecr.repository_arns)
  models_bucket_arn     = module.s3.models_bucket_arn
  artifacts_bucket_arn  = module.s3.artifacts_bucket_arn
  frontend_bucket_arn   = module.s3.frontend_bucket_arn
  db_password_param_arn = module.rds.password_param_arn
  github_repo           = var.github_repo
}

# ---------------------------------------------------------------------------
# ECS cluster + services
# ---------------------------------------------------------------------------
module "ecs" {
  source = "./modules/ecs"

  name                     = local.name
  region                   = var.aws_region
  vpc_id                   = module.vpc.vpc_id
  private_subnet_ids       = module.vpc.private_subnet_ids
  security_group_id        = aws_security_group.ecs_tasks.id
  ecr_repo_urls            = module.ecr.repository_urls
  execution_role_arn       = module.iam.execution_role_arn
  backend_task_role_arn    = module.iam.backend_task_role_arn
  mlflow_task_role_arn     = module.iam.mlflow_task_role_arn
  monitoring_task_role_arn = module.iam.monitoring_task_role_arn
  backend_tg_arn           = module.alb.backend_tg_arn
  mlflow_tg_arn            = module.alb.mlflow_tg_arn
  grafana_tg_arn           = module.alb.grafana_tg_arn
  db_host                  = module.rds.address
  db_name                  = module.rds.db_name
  db_username              = module.rds.username
  db_password_param_arn    = module.rds.password_param_arn
  artifacts_bucket_name    = module.s3.artifacts_bucket_name
  model_s3_uri             = var.model_s3_uri

  # Target groups must be attached to a listener before services can register
  depends_on = [module.alb]
}

# ---------------------------------------------------------------------------
# CloudFront: S3 frontend + /predict + /health routed to the ALB
# ---------------------------------------------------------------------------
module "cloudfront" {
  source = "./modules/cloudfront"

  name                                 = local.name
  frontend_bucket_id                   = module.s3.frontend_bucket_id
  frontend_bucket_arn                  = module.s3.frontend_bucket_arn
  frontend_bucket_regional_domain_name = module.s3.frontend_bucket_regional_domain_name
  alb_dns_name                         = module.alb.dns_name
}
