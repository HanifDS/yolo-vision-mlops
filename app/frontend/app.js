/* Vision Console — YOLOv8 detection UI
 *
 * API base resolution:
 *   - window.API_BASE, if a deploy injects it (e.g. a <script> tag written
 *     by the pipeline), wins.
 *   - Same-origin "" works when the ALB routes /predict to the backend.
 *   - localhost:5000 is the docker-compose / local-dev fallback.
 */
const API_BASE =
  window.API_BASE ??
  (["localhost", "127.0.0.1"].includes(location.hostname) &&
  location.port !== "5000"
    ? "http://localhost:5000"
    : "");

// ── DOM ────────────────────────────────────────────────────────────────
const $ = (id) => document.getElementById(id);
const dropzone = $("dropzone");
const fileInput = $("fileInput");
const stage = $("stage");
const canvas = $("canvas");
const videoEl = $("videoEl");
const ctx = canvas.getContext("2d");
const scanline = $("scanline");
const confSlider = $("confSlider");
const confValue = $("confValue");
const labelToggle = $("labelToggle");
const detectBtn = $("detectBtn");
const resetBtn = $("resetBtn");
const emptyState = $("emptyState");
const classSummary = $("classSummary");
const detectionList = $("detectionList");
const apiStatus = $("apiStatus");

// ── State ──────────────────────────────────────────────────────────────
let currentImage = null; // HTMLImageElement at natural resolution
let currentFile = null;
let isVideo = false;
let detections = [];
let activeIndex = -1;

// ── Class colors: deterministic, readable on dark imagery ─────────────
const PALETTE = [
  "#34d399", "#60a5fa", "#f472b6", "#fbbf24", "#a78bfa",
  "#f87171", "#2dd4bf", "#fb923c", "#c084fc", "#4ade80",
  "#38bdf8", "#e879f9", "#facc15", "#fca5a5", "#86efac",
];
const classColor = (name) => {
  let h = 0;
  for (const ch of name) h = (h * 31 + ch.charCodeAt(0)) >>> 0;
  return PALETTE[h % PALETTE.length];
};

// ── API health pill ────────────────────────────────────────────────────
async function checkHealth() {
  try {
    const r = await fetch(`${API_BASE}/health`);
    const body = await r.json();
    if (r.ok) {
      apiStatus.dataset.state = "online";
      apiStatus.querySelector(".status-text").textContent =
        `API online · model ${body.model_version ?? "?"}`;
      return;
    }
    throw new Error();
  } catch {
    apiStatus.dataset.state = "offline";
    apiStatus.querySelector(".status-text").textContent = "API unreachable";
  }
}
checkHealth();
setInterval(checkHealth, 30_000);

// ── File handling ──────────────────────────────────────────────────────
function acceptFile(file) {
  if (!file) return;

  if (file.type.startsWith("video/")) {
    if (file.size > 50 * 1024 * 1024) {
      return toast("Video is over 50 MB — try a shorter clip.");
    }
    currentFile = file;
    isVideo = true;
    detections = [];
    activeIndex = -1;
    canvas.hidden = true;
    videoEl.hidden = false;
    videoEl.src = URL.createObjectURL(file);
    dropzone.hidden = true;
    stage.hidden = false;
    detectBtn.querySelector(".btn-label").textContent = "Detect in video";
    renderResults(null);
    return;
  }

  if (!file.type.startsWith("image/")) {
    return toast("That doesn't look like an image or video file.");
  }
  if (file.size > 10 * 1024 * 1024) {
    return toast("Image is over 10 MB — try a smaller one.");
  }
  currentFile = file;
  isVideo = false;
  canvas.hidden = false;
  videoEl.hidden = true;
  detectBtn.querySelector(".btn-label").textContent = "Detect objects";
  const img = new Image();
  img.onload = () => {
    currentImage = img;
    detections = [];
    activeIndex = -1;
    dropzone.hidden = true;
    stage.hidden = false;
    draw();
    renderResults(null);
  };
  img.src = URL.createObjectURL(file);
}

dropzone.addEventListener("click", () => fileInput.click());
$("browseBtn").addEventListener("click", (e) => {
  e.stopPropagation();
  fileInput.click();
});
fileInput.addEventListener("change", () => acceptFile(fileInput.files[0]));

["dragover", "dragenter"].forEach((ev) =>
  dropzone.addEventListener(ev, (e) => {
    e.preventDefault();
    dropzone.classList.add("dragover");
  })
);
["dragleave", "drop"].forEach((ev) =>
  dropzone.addEventListener(ev, (e) => {
    e.preventDefault();
    dropzone.classList.remove("dragover");
  })
);
dropzone.addEventListener("drop", (e) =>
  acceptFile(e.dataTransfer.files[0])
);
// Also allow dropping / pasting anywhere once an image is loaded
document.addEventListener("paste", (e) => {
  const item = [...e.clipboardData.items].find((i) =>
    i.type.startsWith("image/")
  );
  if (item) acceptFile(item.getAsFile());
});

// ── Drawing ────────────────────────────────────────────────────────────
function draw() {
  if (!currentImage) return;
  canvas.width = currentImage.naturalWidth;
  canvas.height = currentImage.naturalHeight;
  ctx.drawImage(currentImage, 0, 0);

  // Line weight that stays visible whatever the image resolution is
  const lw = Math.max(2, Math.round(canvas.width / 400));
  const fontPx = Math.max(13, Math.round(canvas.width / 70));
  ctx.font = `600 ${fontPx}px ui-monospace, Menlo, monospace`;
  ctx.textBaseline = "top";

  detections.forEach((d, i) => {
    const [x1, y1, x2, y2] = d.box;
    const color = classColor(d.class);
    const isActive = i === activeIndex;

    ctx.lineWidth = isActive ? lw * 2 : lw;
    ctx.strokeStyle = color;
    ctx.strokeRect(x1, y1, x2 - x1, y2 - y1);

    if (isActive) {
      ctx.fillStyle = color + "22";
      ctx.fillRect(x1, y1, x2 - x1, y2 - y1);
    }

    if (labelToggle.checked) {
      const label = `${d.class} ${(d.confidence * 100).toFixed(0)}%`;
      const padX = fontPx * 0.4;
      const w = ctx.measureText(label).width + padX * 2;
      const h = fontPx * 1.5;
      const ly = y1 - h < 0 ? y1 : y1 - h; // keep label inside the frame
      ctx.fillStyle = color;
      ctx.fillRect(x1 - ctx.lineWidth / 2, ly, w, h);
      ctx.fillStyle = "#0b0f14";
      ctx.fillText(label, x1 + padX - ctx.lineWidth / 2, ly + fontPx * 0.25);
    }
  });
}

// ── Detection request ──────────────────────────────────────────────────
async function detect() {
  if (!currentFile) return;
  detectBtn.disabled = true;
  detectBtn.querySelector(".btn-label").textContent =
    isVideo ? "Processing video…" : "Detecting…";
  scanline.hidden = false;

  try {
    if (isVideo) {
      await detectVideo();
    } else {
      await detectImage();
    }
  } catch (err) {
    toast(err.message || "Detection failed — is the API running?");
  } finally {
    detectBtn.disabled = false;
    detectBtn.querySelector(".btn-label").textContent =
      isVideo ? "Detect in video" : "Detect objects";
    scanline.hidden = true;
  }
}

async function detectImage() {
  const form = new FormData();
  form.append("image", currentFile);
  form.append("confidence", confSlider.value);

  const r = await fetch(`${API_BASE}/predict`, { method: "POST", body: form });
  if (!r.ok) {
    const err = await r.json().catch(() => ({}));
    throw new Error(err.error || `API returned ${r.status}`);
  }
  const data = await r.json();
  detections = data.detections;
  activeIndex = -1;
  draw();
  renderResults(data);
}

async function detectVideo() {
  const form = new FormData();
  form.append("video", currentFile);
  form.append("confidence", confSlider.value);

  const r = await fetch(`${API_BASE}/predict-video`, { method: "POST", body: form });
  if (!r.ok) {
    const err = await r.json().catch(() => ({}));
    throw new Error(err.error || `API returned ${r.status}`);
  }

  // Annotated MP4 comes back as the body; stats ride in the headers
  const blob = await r.blob();
  videoEl.src = URL.createObjectURL(blob);
  videoEl.play().catch(() => {});

  const classes = JSON.parse(r.headers.get("X-Classes") || "{}");
  renderVideoResults({
    detections: Number(r.headers.get("X-Detections") || 0),
    framesProcessed: Number(r.headers.get("X-Frames-Processed") || 0),
    totalFrames: Number(r.headers.get("X-Total-Frames") || 0),
    processingMs: Number(r.headers.get("X-Processing-Ms") || 0),
    modelVersion: r.headers.get("X-Model-Version") || "?",
    classes,
  });
}
detectBtn.addEventListener("click", detect);

// ── Video results panel ────────────────────────────────────────────────
function renderVideoResults(v) {
  detectionList.innerHTML = "";
  classSummary.innerHTML = "";

  $("statCount").textContent = v.detections;
  $("statLatency").textContent = `${(v.processingMs / 1000).toFixed(1)} s`;
  $("statModel").textContent = v.modelVersion;

  const classNames = Object.keys(v.classes);
  emptyState.hidden = classNames.length > 0;
  if (!classNames.length) {
    emptyState.innerHTML =
      "<p>No objects found in this video at this threshold.</p>" +
      '<p class="hint">Try lowering the confidence slider and detecting again.</p>';
    return;
  }

  // Per-class chips: peak simultaneous count per class
  Object.entries(v.classes)
    .sort((a, b) => b[1] - a[1])
    .forEach(([cls, n]) => {
      const chip = document.createElement("span");
      chip.className = "class-chip";
      chip.innerHTML = `<span class="swatch" style="background:${classColor(cls)}"></span>
        ${cls} <span class="count">×${n}</span>`;
      classSummary.appendChild(chip);
    });

  const note = document.createElement("li");
  note.className = "detection-item";
  note.innerHTML = `<span class="cls">YOLO ran on ${v.framesProcessed} of
    ${v.totalFrames} frames — boxes carry between samples.</span>`;
  detectionList.appendChild(note);
}

// ── Results panel ──────────────────────────────────────────────────────
function renderResults(data) {
  detectionList.innerHTML = "";
  classSummary.innerHTML = "";

  if (!data) {
    emptyState.hidden = false;
    $("statCount").textContent = "–";
    $("statLatency").textContent = "–";
    $("statModel").textContent = "–";
    return;
  }

  $("statCount").textContent = data.count;
  $("statLatency").textContent = `${data.inference_ms} ms`;
  $("statModel").textContent = data.model_version;
  emptyState.hidden = data.count > 0;
  if (data.count === 0) {
    emptyState.innerHTML =
      "<p>No objects found at this threshold.</p>" +
      '<p class="hint">Try lowering the confidence slider and detecting again.</p>';
    return;
  }

  // Per-class chips, most frequent first
  const counts = {};
  for (const d of detections) counts[d.class] = (counts[d.class] || 0) + 1;
  Object.entries(counts)
    .sort((a, b) => b[1] - a[1])
    .forEach(([cls, n]) => {
      const chip = document.createElement("span");
      chip.className = "class-chip";
      chip.innerHTML = `<span class="swatch" style="background:${classColor(cls)}"></span>
        ${cls} <span class="count">×${n}</span>`;
      classSummary.appendChild(chip);
    });

  // Individual detections, highest confidence first
  [...detections.keys()]
    .sort((a, b) => detections[b].confidence - detections[a].confidence)
    .forEach((i) => {
      const d = detections[i];
      const li = document.createElement("li");
      li.className = "detection-item";
      li.innerHTML = `<span class="swatch" style="background:${classColor(d.class)}"></span>
        <span class="cls">${d.class}</span>
        <span class="conf-bar"><i style="width:${d.confidence * 100}%"></i></span>
        <span class="conf">${(d.confidence * 100).toFixed(1)}%</span>`;
      li.addEventListener("mouseenter", () => setActive(i));
      li.addEventListener("mouseleave", () => setActive(-1));
      li.addEventListener("click", () => setActive(activeIndex === i ? -1 : i));
      detectionList.appendChild(li);
    });
}

function setActive(i) {
  activeIndex = i;
  [...detectionList.children].forEach((el, idx) =>
    el.classList.toggle("active", idx === i && i !== -1)
  );
  draw();
}

// ── Controls ───────────────────────────────────────────────────────────
confSlider.addEventListener("input", () => {
  confValue.textContent = Number(confSlider.value).toFixed(2);
});
labelToggle.addEventListener("change", draw);
resetBtn.addEventListener("click", () => {
  currentImage = null;
  currentFile = null;
  isVideo = false;
  detections = [];
  videoEl.pause();
  videoEl.removeAttribute("src");
  videoEl.hidden = true;
  canvas.hidden = false;
  detectBtn.querySelector(".btn-label").textContent = "Detect objects";
  stage.hidden = true;
  dropzone.hidden = false;
  fileInput.value = "";
  renderResults(null);
  emptyState.innerHTML =
    "<p>Detections will appear here.</p>" +
    '<p class="hint">Try a busy street scene — every person, car and traffic light gets its own box.</p>';
});

// ── Toast ──────────────────────────────────────────────────────────────
let toastTimer;
function toast(msg) {
  document.querySelector(".toast")?.remove();
  const el = document.createElement("div");
  el.className = "toast";
  el.textContent = msg;
  document.body.appendChild(el);
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => el.remove(), 4000);
}
