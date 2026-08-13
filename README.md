# YOLO Vision MLOps

Real-time object detection powered by YOLOv8, with experiment tracking (MLflow), monitoring (Prometheus + Grafana), and full AWS infrastructure managed by Terraform.

## Architecture

- **Backend** -- Flask + Gunicorn serving a YOLOv8n model via `/predict` and `/health` endpoints
- **Frontend** -- Static HTML/JS drag-and-drop interface served by nginx (locally) or S3 + CloudFront (AWS)
- **MLflow** -- Experiment tracking backed by Postgres
- **Prometheus + Grafana** -- Request metrics, latency, and error rate dashboards
- **CI/CD** -- GitHub Actions builds Docker images, pushes to ECR, and redeploys ECS on every push to `main`

## Run locally

```bash
make up          # builds and starts all six containers
make test-api    # quick health check + sample prediction
make down        # stops everything
```

Then open:

| Service    | URL                    |
|------------|------------------------|
| Frontend   | http://localhost:8080   |
| Backend    | http://localhost:5000   |
| MLflow     | http://localhost:5001   |
| Grafana    | http://localhost:3000   |
| Prometheus | http://localhost:9090   |

## Deploy to AWS

```bash
make init                    # download Terraform providers
make plan                    # preview what will be created
make apply                   # build the infrastructure
make outputs                 # grab values for GitHub
```

Set four GitHub repo **variables** (Settings > Secrets and variables > Actions > Variables):

| Variable          | Value from `make outputs`          |
|-------------------|------------------------------------|
| `AWS_REGION`      | your region (e.g. `eu-west-2`)     |
| `AWS_ROLE_ARN`    | `github_actions_role_arn`          |
| `FRONTEND_BUCKET` | `frontend_bucket_name`             |
| `CLOUDFRONT_ID`   | `cloudfront_distribution_id`       |

Push to `main` and the pipeline builds, pushes, and deploys automatically.

## Tear down

```bash
make destroy     # removes all AWS resources
```
