"""
YOLOv8 inference API.

Endpoints:
  POST /predict        -> multipart image upload, returns detections JSON
  POST /predict-video  -> multipart MP4 upload, returns annotated MP4
  GET  /health         -> 200 when the model is loaded (used by ALB target group)
  GET  /metrics        -> Prometheus exposition format (scraped by Prometheus)

Model loading strategy (MLOps: weights are NOT baked into the image):
  1. If MODEL_S3_URI is set (e.g. s3://my-bucket/models/production/best.pt),
     the weights are downloaded from S3 at startup using the ECS task role.
  2. Otherwise falls back to MODEL_NAME (default "yolov8n.pt"), which
     ultralytics auto-downloads — handy for local dev / docker-compose.
"""

import json
import logging
import os
import subprocess
import tempfile
import time

from flask import Flask, jsonify, request, send_file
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

# Video processing knobs
MAX_VIDEO_MB = int(os.getenv("MAX_VIDEO_MB", "50"))
MAX_VIDEO_SECONDS = int(os.getenv("MAX_VIDEO_SECONDS", "30"))  # longer clips are trimmed
SAMPLE_FPS = float(os.getenv("SAMPLE_FPS", "5"))  # YOLO runs this many times per second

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
app.config["MAX_CONTENT_LENGTH"] = max(MAX_UPLOAD_MB, MAX_VIDEO_MB) * 1024 * 1024
# expose_headers lets the browser read the video-stats headers cross-origin
CORS(app, expose_headers=[
    "X-Total-Frames", "X-Frames-Processed", "X-Detections",
    "X-Classes", "X-Processing-Ms", "X-Model-Version",
])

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


def _draw_boxes(frame, boxes, names):
    """Draw cached detections onto a BGR frame with cv2."""
    import cv2

    h, w = frame.shape[:2]
    lw = max(2, round(w / 400))
    font_scale = max(0.5, w / 1600)
    for cls_id, conf_val, (x1, y1, x2, y2) in boxes:
        color = _CLASS_COLORS[cls_id % len(_CLASS_COLORS)]
        cv2.rectangle(frame, (x1, y1), (x2, y2), color, lw)
        label = f"{names[cls_id]} {conf_val:.0%}"
        (tw, th), _ = cv2.getTextSize(label, cv2.FONT_HERSHEY_SIMPLEX, font_scale, lw)
        ly = y1 - th - 6 if y1 - th - 6 > 0 else y1 + 2
        cv2.rectangle(frame, (x1, ly), (x1 + tw + 6, ly + th + 6), color, -1)
        cv2.putText(frame, label, (x1 + 3, ly + th),
                    cv2.FONT_HERSHEY_SIMPLEX, font_scale, (11, 15, 20), lw)
    return frame


# BGR colours matching the frontend palette vibe
_CLASS_COLORS = [
    (153, 211, 52), (250, 165, 96), (182, 114, 244), (36, 191, 251),
    (250, 139, 167), (113, 113, 248), (191, 212, 45), (60, 146, 251),
    (252, 132, 192), (128, 222, 74),
]


@app.post("/predict-video")
def predict_video():
    """Annotate an uploaded video. YOLO runs on SAMPLE_FPS frames/sec;
    between samples the last boxes are re-drawn so playback stays smooth."""
    import cv2

    if "video" not in request.files:
        REQUESTS.labels(status="bad_request").inc()
        return jsonify(error="Send a video file in the 'video' field"), 400

    try:
        conf = float(request.form.get("confidence", DEFAULT_CONFIDENCE))
        conf = min(max(conf, 0.05), 0.95)
    except ValueError:
        conf = DEFAULT_CONFIDENCE

    model = get_model()
    t0 = time.time()

    with tempfile.TemporaryDirectory() as tmp:
        src_path = os.path.join(tmp, "in.mp4")
        raw_path = os.path.join(tmp, "raw.mp4")   # cv2 output (mp4v)
        out_path = os.path.join(tmp, "out.mp4")   # H.264, browser-friendly
        request.files["video"].save(src_path)

        cap = cv2.VideoCapture(src_path)
        if not cap.isOpened():
            REQUESTS.labels(status="bad_request").inc()
            return jsonify(error="File is not a readable video"), 400

        fps = cap.get(cv2.CAP_PROP_FPS) or 30
        width = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
        height = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
        stride = max(1, round(fps / SAMPLE_FPS))
        max_frames = int(fps * MAX_VIDEO_SECONDS)

        writer = cv2.VideoWriter(
            raw_path, cv2.VideoWriter_fourcc(*"mp4v"), fps, (width, height)
        )

        names = {}
        last_boxes = []          # [(cls_id, conf, (x1,y1,x2,y2)), ...]
        class_counts = {}        # class name -> max simultaneous count
        total_detections = 0
        frame_idx = 0
        processed = 0

        while frame_idx < max_frames:
            ok, frame = cap.read()
            if not ok:
                break

            if frame_idx % stride == 0:
                result = model.predict(frame, conf=conf, verbose=False)[0]
                names = result.names
                last_boxes = []
                frame_counts = {}
                for box in result.boxes:
                    cls_id = int(box.cls)
                    cls_name = result.names[cls_id]
                    DETECTIONS.labels(class_name=cls_name).inc()
                    x1, y1, x2, y2 = (int(v) for v in box.xyxy[0].tolist())
                    last_boxes.append((cls_id, float(box.conf), (x1, y1, x2, y2)))
                    frame_counts[cls_name] = frame_counts.get(cls_name, 0) + 1
                total_detections += len(last_boxes)
                for cls_name, n in frame_counts.items():
                    class_counts[cls_name] = max(class_counts.get(cls_name, 0), n)
                processed += 1

            if last_boxes:
                frame = _draw_boxes(frame, last_boxes, names)
            writer.write(frame)
            frame_idx += 1

        cap.release()
        writer.release()

        if frame_idx == 0:
            REQUESTS.labels(status="bad_request").inc()
            return jsonify(error="Could not read any frames from the video"), 400

        # Re-encode to H.264 so browsers can actually play it
        subprocess.run(
            ["ffmpeg", "-y", "-loglevel", "error", "-i", raw_path,
             "-c:v", "libx264", "-pix_fmt", "yuv420p",
             "-movflags", "+faststart", out_path],
            check=True,
        )

        elapsed_ms = round((time.time() - t0) * 1000)
        REQUESTS.labels(status="ok").inc()
        log.info("Video: %d frames, %d sampled, %d detections, %dms",
                 frame_idx, processed, total_detections, elapsed_ms)

        # Read into memory before the temp dir is cleaned up
        import io
        with open(out_path, "rb") as f:
            payload = io.BytesIO(f.read())

        response = send_file(payload, mimetype="video/mp4",
                             download_name="annotated.mp4")
        response.headers["X-Total-Frames"] = str(frame_idx)
        response.headers["X-Frames-Processed"] = str(processed)
        response.headers["X-Detections"] = str(total_detections)
        response.headers["X-Classes"] = json.dumps(class_counts)
        response.headers["X-Processing-Ms"] = str(elapsed_ms)
        response.headers["X-Model-Version"] = MODEL_VERSION
        return response


if __name__ == "__main__":
    # Local dev only — production runs under gunicorn (see Dockerfile)
    app.run(host="0.0.0.0", port=5000, debug=True)
