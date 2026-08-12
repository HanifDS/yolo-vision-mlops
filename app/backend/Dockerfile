# ---------------------------------------------------------------------------
# YOLOv8 inference API — model weights are NOT baked in; the container pulls
# them from S3 at startup (MODEL_S3_URI) or auto-downloads yolov8n for dev.
# ---------------------------------------------------------------------------
FROM python:3.11-slim

# libgl/glib are required by opencv (pulled in by ultralytics)
RUN apt-get update \
    && apt-get install -y --no-install-recommends libgl1 libglib2.0-0 curl \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /srv

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt \
        --extra-index-url https://download.pytorch.org/whl/cpu

COPY app.py .

# Run as non-root
RUN useradd -m appuser && chown -R appuser /srv
USER appuser

EXPOSE 5000

HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 \
    CMD curl -sf http://localhost:5000/health || exit 1

# 2 workers is right for a small Fargate task; scale out with more tasks,
# not more workers. Long timeout because first request may load the model.
CMD ["gunicorn", "--bind", "0.0.0.0:5000", "--workers", "2", \
     "--timeout", "120", "app:app"]
