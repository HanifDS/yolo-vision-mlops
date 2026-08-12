#!/bin/sh
# Builds the Postgres URI from env vars so the password can arrive as an
# ECS secret (from SSM) rather than being baked into the task definition.
set -eu

exec mlflow server \
  --backend-store-uri "postgresql://${MLFLOW_DB_USER}:${MLFLOW_DB_PASSWORD}@${MLFLOW_DB_HOST}:${MLFLOW_DB_PORT:-5432}/${MLFLOW_DB_NAME}" \
  --default-artifact-root "${MLFLOW_ARTIFACT_ROOT}" \
  --host 0.0.0.0 \
  --port 5000
