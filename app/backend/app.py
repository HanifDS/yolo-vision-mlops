"""
YOLOv8 inference API.

Endpoints:
  POST /predict   -> multipart image upload, returns detections JSON
  GET  /health    -> 200 when the model is loaded (used by ALB target group)
  GET  /metrics   -> Prometheus exposition format (scraped by Prometheus)

Model loading strategy (MLOps: weights are NOT baked into the image):
  1. If MODEL_S3_URI is set (e.g. s3://my-bucket/models/production/best.pt),
     the weights are downloaded from S3 at startup using the ECS task role.
  2. Otherwise falls back to MODEL_NAME (default "yolov8n.pt"), which
     ultralytics auto-downloads — handy for local dev / docker-compose.
"""

import logging
import os
import time

from flask import Flask, jsonify, request
from flask_cors import CORS
from prometheus_client import (
    CONTENT_TYPE_LATEST,
    Counter,
    Gauge,
    Histogram,
    generate_latest,
)
from PIL import Image

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(name)s %(message)s",
)
log = logging.getLogger("yolo-api")

# ---------------------------------------------------------------------------
# Config (all injected via env vars — set by ECS task definition / compose)
# ---------------------------------------------------------------------------
MODEL_S3_URI = os.getenv("MODEL_S3_URI", "")          # s3://bucket/key.pt
MODEL_NAME = os.getenv("MODEL_NAME", "yolov8n.pt")     # local-dev fallback
MODEL_VERSION = os.getenv("MODEL_VERSION", "dev")      # stamped by pipeline
MODEL_LOCAL_PATH = "/tmp/model.pt"
DEFAULT_CONFIDENCE = float(os.getenv("DEFAULT_CONFIDENCE", "0.5"))
MAX_UPLOAD_MB = int(os.getenv("MAX_UPLOAD_MB", "10"))

# ---------------------------------------------------------------------------
# Prometheus metrics
# ---------------------------------------------------------------------------
REQUESTS = Counter(
    "yolo_requests_total", "Prediction requests", ["status"]
)
LATENCY = Histogram(
    "yolo_inference_seconds", "Inference latency in seconds",
    buckets=(0.05, 0.1, 0.25, 0.5, 1.0, 2.5, 5.0),
)
DETECTIONS = Counter(
    "yolo_detections_total", "Objects detected", ["class_name"]
)
MODEL_INFO = Gauge(
    "yolo_model_info", "Currently loaded model", ["version", "source"]
)

app = Flask(__name__)
app.config["MAX_CONTENT_LENGTH"] = MAX_UPLOAD_MB * 1024 * 1024
CORS(app)  # frontend is served from a different origin (CloudFront / nginx)

_model = None


def _download_from_s3(s3_uri: str, dest: str) -> None:
    import boto3  # imported lazily so local dev doesn't need AWS creds

    bucket, _, key = s3_uri.removeprefix("s3://").partition("/")
    log.info("Downloading model from s3://%s/%s", bucket, key)
    boto3.client("s3").download_file(bucket, key, dest)


def get_model():
    """Load the model once, on first use."""
    global _model
    if _model is None:
        from ultralytics import YOLO

        if MODEL_S3_URI:
            _download_from_s3(MODEL_S3_URI, MODEL_LOCAL_PATH)
            source, path = "s3", MODEL_LOCAL_PATH
        else:
            source, path = "local", MODEL_NAME
        t0 = time.time()
        _model = YOLO(path)
        MODEL_INFO.labels(version=MODEL_VERSION, source=source).set(1)
        log.info("Model %s loaded from %s in %.1fs",
                 MODEL_VERSION, source, time.time() - t0)
    return _model


# ---------------------------------------------------------------------------
# Routes
# ---------------------------------------------------------------------------
@app.get("/health")
def health():
    try:
        get_model()
        return jsonify(status="ok", model_version=MODEL_VERSION), 200
    except Exception as exc:  # noqa: BLE001
        log.exception("Health check failed")
        return jsonify(status="error", detail=str(exc)), 503


@app.get("/metrics")
def metrics():
    return generate_latest(), 200, {"Content-Type": CONTENT_TYPE_LATEST}


@app.post("/predict")
def predict():
    if "image" not in request.files:
        REQUESTS.labels(status="bad_request").inc()
        return jsonify(error="Send an image file in the 'image' field"), 400

    try:
        conf = float(request.form.get("confidence", DEFAULT_CONFIDENCE))
        conf = min(max(conf, 0.05), 0.95)
    except ValueError:
        conf = DEFAULT_CONFIDENCE

    try:
        image = Image.open(request.files["image"].stream).convert("RGB")
    except Exception:  # noqa: BLE001
        REQUESTS.labels(status="bad_request").inc()
        return jsonify(error="File is not a readable image"), 400

    model = get_model()
    t0 = time.time()
    with LATENCY.time():
        results = model.predict(image, conf=conf, verbose=False)
    elapsed_ms = round((time.time() - t0) * 1000, 1)

    result = results[0]
    detections = []
    for box in result.boxes:
        class_name = result.names[int(box.cls)]
        DETECTIONS.labels(class_name=class_name).inc()
        x1, y1, x2, y2 = (round(v, 1) for v in box.xyxy[0].tolist())
        detections.append({
            "class": class_name,
            "confidence": round(float(box.conf), 3),
            "box": [x1, y1, x2, y2],
        })

    REQUESTS.labels(status="ok").inc()
    return jsonify({
        "detections": detections,
        "count": len(detections),
        "inference_ms": elapsed_ms,
        "image_size": {"width": image.width, "height": image.height},
        "model_version": MODEL_VERSION,
        "confidence_threshold": conf,
    })


if __name__ == "__main__":
    # Local dev only — production runs under gunicorn (see Dockerfile)
    app.run(host="0.0.0.0", port=5000, debug=True)
