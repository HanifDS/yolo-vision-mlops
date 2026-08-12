# MLflow tracking server.
# Backend store: Postgres (RDS in AWS, the postgres container locally).
# Artifact root: S3 in AWS, a local volume in docker-compose.
FROM python:3.11-slim

RUN pip install --no-cache-dir \
    mlflow==2.19.0 \
    psycopg2-binary==2.9.10 \
    boto3==1.35.76

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 5000

ENTRYPOINT ["/entrypoint.sh"]
