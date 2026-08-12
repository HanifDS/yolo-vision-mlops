# mlops-project command runner
#
# Local:   make up / make down / make test-api
# AWS:     make init -> make apply -> set GitHub vars -> git push -> deployed
# Cleanup: make destroy

PROJECT ?= mlops
INFRA   := infra
TF      := terraform -chdir=$(INFRA)

# MLflow + Grafana are locked to this IP. Auto-detected; override with
#   make apply MY_IP=1.2.3.4
MY_IP   ?= $(shell curl -s https://checkip.amazonaws.com)
TF_ARGS  = -var "allowed_ip_cidr=$(MY_IP)/32"

# Smoke-test target; override for AWS:
#   make test-api URL=https://dxxxx.cloudfront.net
URL     ?= http://localhost:5000

.PHONY: help up down logs ps test-api init fmt validate plan apply destroy outputs deploy-fe

help:
	@grep -E '^[a-z-]+:' Makefile | sed 's/:.*//' | sort | uniq

# ── Local development ──────────────────────────────────────────────────
up:
	docker compose up -d --build

down:
	docker compose down

logs:
	docker compose logs -f backend

ps:
	docker compose ps

test-api:
	@echo "── /health ──"
	@curl -sf $(URL)/health && echo
	@echo "── /predict (sample street scene) ──"
	@curl -sL https://ultralytics.com/images/bus.jpg -o /tmp/yolo-test.jpg
	@curl -s -F image=@/tmp/yolo-test.jpg -F confidence=0.4 $(URL)/predict | python3 -m json.tool

# ── Terraform ──────────────────────────────────────────────────────────
init:
	$(TF) init

fmt:
	$(TF) fmt -recursive

validate:
	$(TF) validate

plan:
	$(TF) plan $(TF_ARGS)

apply:
	$(TF) apply $(TF_ARGS)

destroy:
	$(TF) destroy $(TF_ARGS)

outputs:
	$(TF) output

# ── Frontend (manual deploy — CI does this automatically on push) ─────
deploy-fe:
	aws s3 sync app/frontend "s3://$$($(TF) output -raw frontend_bucket_name)" --delete --exclude Dockerfile
	aws cloudfront create-invalidation --distribution-id "$$($(TF) output -raw cloudfront_distribution_id)" --paths "/*"
