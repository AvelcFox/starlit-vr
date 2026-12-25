import * as THREE from "../vendor/three.module.min.js";
import { CozyAmbience } from "./ambience.js";
import { DemoScreen } from "./demo_screen.js";
import { createEnvironments } from "./environments.js";
import { StereoRenderer } from "./stereo.js";

// ---------- DOM helpers ----------
const $ = (id) => document.getElementById(id);
const toastEl = $("toast");
let toastTimer = null;
function toast(msg, ms = 2200) {
  toastEl.textContent = msg;
  toastEl.classList.add("show");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => toastEl.classList.remove("show"), ms);
}

// ---------- App State ----------
const state = {
  appMode: "cinema", // "cinema" | "trinus"
  stereo: false, // SBS barrel distortion VR goggles view
  env: "cabin", // "cabin" | "starlit" | "void"
  source: "demo", // "demo" | "pc" | "file" | "url"
  trinusLayout: "mono-dup", // "mono-dup" | "sbs"
  mouseLook: false,
  sensitivity: 11,
  invertY: false,
  screenSize: 1.0,
  screenDist: 5.2,
  screenCurve: 0.32,
  roomLight: 0.72,
  fov: 76,
  ipdMm: 64,
  distortion: 0.22,
  gazeEnabled: true,
  rttMs: null,
  streamFps: 0,
  gyroAvailable: false,
  gyroEnabled: false,
  drawerOpen: false,
};

// ---------- Three.js Setup ----------
const canvas = $("vr-canvas");
const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, powerPreference: "high-performance" });
renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.toneMappingExposure = 1.08;

const scene = new THREE.Scene();
scene.background = new THREE.Color("#070912");

const camera = new THREE.PerspectiveCamera(state.fov, window.innerWidth / window.innerHeight, 0.1, 140);
camera.position.set(0, 1.55, 0);

const stereoRenderer = new StereoRenderer(renderer);
const environments = createEnvironments();
Object.values(environments).forEach((env) => {
  env.group.visible = env.name === state.env;
  scene.add(env.group);
});

// Ambience sound synth
const ambience = new CozyAmbience();

// ---------- Media Sources & Textures ----------
const demoScreen = new DemoScreen(1280, 720);
const demoTexture = new THREE.CanvasTexture(demoScreen.canvas);
demoTexture.colorSpace = THREE.SRGBColorSpace;

const pcCanvas = document.createElement("canvas");
pcCanvas.width = 1280;
pcCanvas.height = 720;
const pcCtx = pcCanvas.getContext("2d");
const pcTexture = new THREE.CanvasTexture(pcCanvas);
pcTexture.colorSpace = THREE.SRGBColorSpace;
pcTexture.minFilter = THREE.LinearFilter;
pcTexture.magFilter = THREE.LinearFilter;

const videoEl = document.createElement("video");
videoEl.playsInline = true;
videoEl.crossOrigin = "anonymous";
videoEl.loop = true;
const videoTexture = new THREE.VideoTexture(videoEl);
videoTexture.colorSpace = THREE.SRGBColorSpace;

// Small canvas to sample screen average color for real-time Ambilight
const ambiCanvas = document.createElement("canvas");
ambiCanvas.width = 16;
ambiCanvas.height = 9;
const ambiCtx = ambiCanvas.getContext("2d", { willReadFrequently: true });
const targetAmbiColor = new THREE.Color("#9b72ff");
const currentAmbiColor = new THREE.Color("#9b72ff");
let ambiFrameCounter = 0;

function activeTexture() {
  if (state.source === "pc") return pcTexture;
  if (state.source === "file" || state.source === "url") return videoTexture;
  return demoTexture;
}

// ---------- Curved Cinema Screen Mesh ----------
let cinemaScreenMesh = null;
let cinemaBezelMesh = null;
const cinemaGroup = new THREE.Group();
scene.add(cinemaGroup);

function rebuildCinemaScreen() {
  if (cinemaScreenMesh) {
    cinemaGroup.remove(cinemaScreenMesh);
    cinemaScreenMesh.geometry.dispose();
  }
  if (cinemaBezelMesh) {
    cinemaGroup.remove(cinemaBezelMesh);
    cinemaBezelMesh.geometry.dispose();
  }

  const width = 6.8 * state.screenSize;
  const height = width * (9 / 16);
  const dist = state.screenDist;
  const curve = Math.max(0.02, state.screenCurve);
  const thetaLen = curve * 1.45;
  const radius = width / thetaLen;

  const geo = new THREE.CylinderGeometry(
    radius,
    radius,
    height,
    40,
    1,
    true,
    Math.PI - thetaLen / 2,
    thetaLen
  );
  // Flip X so video reads left-to-right from inside the cylinder
  geo.scale(-1, 1, 1);
  // Recenter Z so screen sits cleanly at distance = -dist
  const zOffset = radius - dist;
  geo.translate(0, 2.35, zOffset);

  const mat = new THREE.MeshBasicMaterial({
    map: activeTexture(),
    side: THREE.DoubleSide,
  });
  cinemaScreenMesh = new THREE.Mesh(geo, mat);
  cinemaGroup.add(cinemaScreenMesh);

  // Subtle dark glowing bezel frame behind screen
  const bGeo = new THREE.CylinderGeometry(
    radius + 0.08,
    radius + 0.08,
    height + 0.16,
    40,
    1,
    true,
    Math.PI - thetaLen / 2 - 0.015,
    thetaLen + 0.03
  );
  bGeo.scale(-1, 1, 1);
  bGeo.translate(0, 2.35, zOffset - 0.02);
  cinemaBezelMesh = new THREE.Mesh(
    bGeo,
    new THREE.MeshBasicMaterial({ color: "#0b0e18", side: THREE.DoubleSide })
  );
  cinemaGroup.add(cinemaBezelMesh);
}
rebuildCinemaScreen();

// ---------- Trinus VR Head-Locked Visor ----------
const trinusScene = new THREE.Scene();
trinusScene.background = new THREE.Color("#000000");
const trinusCam = new THREE.PerspectiveCamera(88, window.innerWidth / window.innerHeight, 0.05, 20);
const trinusPlaneLeftMat = new THREE.MeshBasicMaterial({ map: pcTexture, side: THREE.DoubleSide });
const trinusPlaneRightMat = new THREE.MeshBasicMaterial({ map: pcTexture, side: THREE.DoubleSide });
const trinusGeo = new THREE.PlaneGeometry(3.2, 1.8);
const trinusLeftMesh = new THREE.Mesh(trinusGeo, trinusPlaneLeftMat);
trinusLeftMesh.position.set(0, 0, -1.8);
const trinusRightScene = new THREE.Scene();
trinusRightScene.background = new THREE.Color("#000000");
const trinusRightMesh = new THREE.Mesh(trinusGeo, trinusPlaneRightMat);
trinusRightMesh.position.set(0, 0, -1.8);
trinusScene.add(trinusLeftMesh);
trinusRightScene.add(trinusRightMesh);

function updateTrinusTextureUV() {
  if (state.trinusLayout === "sbs") {
    // Left half to left eye, right half to right eye via UV cloning
    const texL = activeTexture().clone();
    texL.needsUpdate = true;
    texL.repeat.set(0.5, 1);
    texL.offset.set(0, 0);
    const texR = activeTexture().clone();
    texR.needsUpdate = true;
    texR.repeat.set(0.5, 1);
    texR.offset.set(0.5, 0);
    trinusPlaneLeftMat.map = texL;
    trinusPlaneRightMat.map = texR;
  } else {
    const tex = activeTexture();
    trinusPlaneLeftMat.map = tex;
    trinusPlaneRightMat.map = tex;
  }
  trinusPlaneLeftMat.needsUpdate = true;
  trinusPlaneRightMat.needsUpdate = true;
}

// ---------- VR 3D Gaze Dock (floating buttons under screen in Cinema VR mode) ----------
const gazeGroup = new THREE.Group();
const gazeTargets = [];
function makeGazeButton(label, x, action) {
  const c = document.createElement("canvas");
  c.width = 256;
  c.height = 96;
  const ctx = c.getContext("2d");
  ctx.fillStyle = "rgba(15, 20, 40, 0.85)";
  ctx.beginPath();
  ctx.roundRect(6, 6, 244, 84, 24);
  ctx.fill();
  ctx.strokeStyle = "rgba(155, 114, 255, 0.65)";
  ctx.lineWidth = 4;
  ctx.stroke();
  ctx.fillStyle = "#eef1fb";
  ctx.font = "700 28px -apple-system, BlinkMacSystemFont, sans-serif";
  ctx.textAlign = "center";
  ctx.textBaseline = "middle";
  ctx.fillText(label, 128, 49);

  const tex = new THREE.CanvasTexture(c);
  const mesh = new THREE.Mesh(
    new THREE.PlaneGeometry(0.92, 0.34),
    new THREE.MeshBasicMaterial({ map: tex, transparent: true, opacity: 0.88 })
  );
  mesh.position.set(x, 0.72, -3.5);
  mesh.rotation.x = -0.22;
  mesh.userData = { action, label };
  gazeGroup.add(mesh);
  gazeTargets.push(mesh);
}

makeGazeButton("⟳ Центр", -1.56, () => recenterView());
makeGazeButton("🌌 Сцена", -0.52, () => cycleEnv());
makeGazeButton("▶ / ⏸", 0.52, () => togglePlay());
makeGazeButton("🥽 Trinus", 1.56, () => setAppMode(state.appMode === "cinema" ? "trinus" : "cinema"));
scene.add(gazeGroup);

const raycaster = new THREE.Raycaster();
const centerNDC = new THREE.Vector2(0, 0);
let gazeHitObj = null;
let gazeDwell = 0;

// ---------- Head Tracking (iOS Gyroscope + Drag Fallback) ----------
const euler = new THREE.Euler();
const qDevice = new THREE.Quaternion();
const qScreen = new THREE.Quaternion();
const qWorld = new THREE.Quaternion(-Math.sqrt(0.5), 0, 0, Math.sqrt(0.5)); // -PI/2 X
const qRecenterYaw = new THREE.Quaternion();
const zee = new THREE.Vector3(0, 0, 1);

let rawAlpha = 0, rawBeta = 90, rawGamma = 0;
let dragYaw = 0, dragPitch = 0;
let isDragging = false;
let lastPointer = { x: 0, y: 0 };
let needsRecenter = false;
let lastGyroSend = 0;

function onDeviceOrientation(e) {
  if (e.alpha == null || e.beta == null || e.gamma == null) return;
  state.gyroAvailable = true;
  rawAlpha = e.alpha;
  rawBeta = e.beta;
  rawGamma = e.gamma;
}

async function enableGyroPermission() {
  if (typeof DeviceOrientationEvent !== "undefined" && typeof DeviceOrientationEvent.requestPermission === "function") {
    try {
      const res = await DeviceOrientationEvent.requestPermission();
      if (res === "granted") {
        window.addEventListener("deviceorientation", onDeviceOrientation, true);
        state.gyroEnabled = true;
        toast("Гироскоп подключён ✓");
        return true;
      } else {
        toast("Доступ к гироскопу отклонён — используй свайп");
        return false;
      }
    } catch {
      toast("Для гироскопа открой HTTPS-ссылку сервера");
      return false;
    }
  } else if (typeof DeviceOrientationEvent !== "undefined") {
    window.addEventListener("deviceorientation", onDeviceOrientation, true);
    state.gyroEnabled = true;
    return true;
  }
  return false;
}

function recenterView() {
  dragYaw = 0;
  dragPitch = 0;
  needsRecenter = true;
  sendControl({ t: "recenter" });
  toast("Центр сброшен ⟳", 1400);
}

function updateCameraPose() {
  if (state.gyroEnabled && state.gyroAvailable) {
    const orientAngle = ((screen.orientation && screen.orientation.angle) || window.orientation || 0) * Math.PI / 180;
    euler.set(
      THREE.MathUtils.degToRad(rawBeta),
      THREE.MathUtils.degToRad(rawAlpha),
      -THREE.MathUtils.degToRad(rawGamma),
      "YXZ"
    );
    qDevice.setFromEuler(euler);
    qDevice.multiply(qWorld);
    qScreen.setFromAxisAngle(zee, -orientAngle);
    qDevice.multiply(qScreen);

    if (needsRecenter) {
      const forward = new THREE.Vector3(0, 0, -1).applyQuaternion(qDevice);
      const yawAngle = Math.atan2(forward.x, -forward.z);
      qRecenterYaw.setFromAxisAngle(new THREE.Vector3(0, 1, 0), yawAngle);
      needsRecenter = false;
    }
    camera.quaternion.copy(qRecenterYaw).multiply(qDevice);
  } else {
    euler.set(dragPitch, dragYaw, 0, "YXZ");
    camera.quaternion.setFromEuler(euler);
  }

  // Send 60Hz orientation to PC for Trinus VR Mouse Look
  const now = performance.now();
  if (now - lastGyroSend >= 16 && wsControl && wsControl.readyState === WebSocket.OPEN) {
    lastGyroSend = now;
    const eOut = new THREE.Euler().setFromQuaternion(camera.quaternion, "YXZ");
    sendControl({
      t: "ori",
      y: +(eOut.y * 180 / Math.PI).toFixed(2),
      p: +(eOut.x * 180 / Math.PI).toFixed(2),
      r: +(eOut.z * 180 / Math.PI).toFixed(2),
      trinus: state.appMode === "trinus",
    });
  }
}

// Drag fallback for mouse / hand-held viewing
canvas.addEventListener("pointerdown", (e) => {
  isDragging = true;
  lastPointer.x = e.clientX;
  lastPointer.y = e.clientY;
});
window.addEventListener("pointermove", (e) => {
  if (!isDragging) return;
  const dx = e.clientX - lastPointer.x;
  const dy = e.clientY - lastPointer.y;
  lastPointer.x = e.clientX;
  lastPointer.y = e.clientY;
  dragYaw -= dx * 0.0045;
  dragPitch = Math.max(-1.15, Math.min(1.15, dragPitch - dy * 0.0045));
});
window.addEventListener("pointerup", () => {
  isDragging = false;
});

// ---------- WebSocket Control & PC Stream ----------
let wsControl = null;
let wsStream = null;
let streamFrameCount = 0;
let streamFpsTs = performance.now();
let decodingFrame = false;

function wsBase() {
  const proto = location.protocol === "https:" ? "wss:" : "ws:";
  return `${proto}//${location.host}`;
}

function sendControl(obj) {
  if (wsControl && wsControl.readyState === WebSocket.OPEN) {
    wsControl.send(JSON.stringify(obj));
  }
}

function connectControl() {
  if (wsControl) wsControl.close();
  wsControl = new WebSocket(`${wsBase()}/ws/control`);
  wsControl.onopen = () => {
    $("conn-dot").className = "dot ok";
    $("conn-label").textContent = "ПК подключён";
    sendMeta();
  };
  wsControl.onmessage = (ev) => {
    try {
      const msg = JSON.parse(ev.data);
      if (msg.t === "pong") {
        state.rttMs = Math.round(performance.now() - msg.ts);
        sendControl({ t: "meta", rtt_ms: state.rttMs });
      } else if (msg.t === "recenter") {
        recenterView();
      } else if (msg.t === "hello" || msg.t === "config" || msg.t === "tracking") {
        if (msg.tracking) {
          state.mouseLook = !!msg.tracking.enabled;
          $("mouse-look-toggle").checked = state.mouseLook;
          if (typeof msg.tracking.sensitivity === "number") {
            state.sensitivity = msg.tracking.sensitivity;
            $("sens-slider").value = state.sensitivity;
            $("sens-val").textContent = String(state.sensitivity);
          }
          $("invert-y-toggle").checked = !!msg.tracking.invert_y;
        }
        if (msg.monitors && $("monitor-select")) {
          const sel = $("monitor-select");
          sel.innerHTML = "";
          msg.monitors.forEach((m) => {
            const opt = document.createElement("option");
            opt.value = String(m.id);
            opt.textContent = m.name;
            sel.appendChild(opt);
          });
          if (msg.capture) sel.value = String(msg.capture.monitor);
        }
      }
    } catch {}
  };
  wsControl.onclose = () => {
    $("conn-dot").className = "dot warn";
    $("conn-label").textContent = "Оффлайн / повтор…";
    setTimeout(connectControl, 2500);
  };
}

function connectStream() {
  if (wsStream && wsStream.readyState <= WebSocket.OPEN) return;
  wsStream = new WebSocket(`${wsBase()}/ws/stream`);
  wsStream.binaryType = "blob";
  wsStream.onopen = () => toast("Стрим с ПК подключён");
  wsStream.onmessage = async (ev) => {
    if (decodingFrame) return; // Drop frame if busy to keep latency minimal
    decodingFrame = true;
    try {
      const bitmap = await createImageBitmap(ev.data);
      if (pcCanvas.width !== bitmap.width || pcCanvas.height !== bitmap.height) {
        pcCanvas.width = bitmap.width;
        pcCanvas.height = bitmap.height;
      }
      pcCtx.drawImage(bitmap, 0, 0);
      bitmap.close();
      pcTexture.needsUpdate = true;

      streamFrameCount++;
      const now = performance.now();
      if (now - streamFpsTs >= 1000) {
        state.streamFps = Math.round((streamFrameCount * 1000) / (now - streamFpsTs));
        streamFrameCount = 0;
        streamFpsTs = now;
      }
    } catch {
      // fallback ignore malformed frame
    } finally {
      decodingFrame = false;
    }
  };
  wsStream.onclose = () => {
    state.streamFps = 0;
    if (state.source === "pc" || state.appMode === "trinus") {
      setTimeout(connectStream, 1500);
    }
  };
}

function disconnectStream() {
  if (wsStream) {
    const s = wsStream;
    wsStream = null;
    s.close();
  }
  state.streamFps = 0;
}

function sendMeta() {
  sendControl({
    t: "meta",
    mode: state.appMode,
    env: state.env,
    ua: /iPhone|iPad|iPod/i.test(navigator.userAgent) ? "iPhone" : "Desktop",
    rtt_ms: state.rttMs,
  });
}

setInterval(() => {
  if (wsControl && wsControl.readyState === WebSocket.OPEN) {
    sendControl({ t: "ping", ts: performance.now() });
  }
  updateStatsPill();
}, 1500);

function updateStatsPill() {
  const parts = [];
  if (state.source === "pc" || state.appMode === "trinus") {
    parts.push(`${state.streamFps} FPS`);
  } else {
    parts.push(state.env.toUpperCase());
  }
  if (state.rttMs != null) parts.push(`${state.rttMs} ms`);
  if (state.mouseLook && state.appMode === "trinus") parts.push("🖱 ON");
  $("stats-pill").textContent = parts.join(" · ");
}

// ---------- Mode & Source Switching ----------
function setEnv(name) {
  state.env = name;
  Object.values(environments).forEach((env) => {
    env.group.visible = env.name === name;
  });
  document.querySelectorAll("[data-env]").forEach((btn) => {
    btn.classList.toggle("active", btn.dataset.env === name);
  });
  // Gentle ambience preset matching scene
  if (name === "cabin") {
    ambience.setLevel("fire", 0.35);
    ambience.setLevel("space", 0.0);
    $("amb-fire").value = "0.35";
    $("amb-space").value = "0";
  } else if (name === "starlit") {
    ambience.setLevel("fire", 0.0);
    ambience.setLevel("space", 0.28);
    $("amb-fire").value = "0";
    $("amb-space").value = "0.28";
  } else {
    ambience.setLevel("fire", 0.0);
    ambience.setLevel("space", 0.0);
    $("amb-fire").value = "0";
    $("amb-space").value = "0";
  }
  sendMeta();
}

function cycleEnv() {
  const order = ["cabin", "starlit", "void"];
  const next = order[(order.indexOf(state.env) + 1) % order.length];
  setEnv(next);
  const labels = { cabin: "Кабина у озера", starlit: "Звёздная палуба", void: "OLED IMAX" };
  toast(`Сцена: ${labels[next]}`, 1400);
}

function setSource(src) {
  state.source = src;
  document.querySelectorAll("[data-source]").forEach((b) => b.classList.toggle("active", b.dataset.source === src));
  if (src === "pc") {
    connectStream();
  } else if (state.appMode !== "trinus") {
    disconnectStream();
  }
  if (cinemaScreenMesh) {
    cinemaScreenMesh.material.map = activeTexture();
    cinemaScreenMesh.material.needsUpdate = true;
  }
  updateTrinusTextureUV();
}

function setStereo(on) {
  state.stereo = !!on;
  $("stereo-btn").classList.toggle("stereo-on", state.stereo);
  $("vr-overlay").classList.toggle("visible", state.stereo);
  $("vr-exit-hint").classList.toggle("visible", state.stereo);
  $("hud-top").classList.toggle("dimmed", state.stereo);
  if (state.stereo) {
    setDrawerOpen(false);
    // Request fullscreen where supported (Chrome/Desktop/iPad)
    if (document.documentElement.requestFullscreen && !document.fullscreenElement) {
      document.documentElement.requestFullscreen().catch(() => {});
    }
  }
}

function setAppMode(mode) {
  state.appMode = mode;
  $("mode-cinema-btn").classList.toggle("active", mode === "cinema");
  $("mode-trinus-btn").classList.toggle("trinus-active", mode === "trinus");

  if (mode === "trinus") {
    if (state.source === "demo") {
      setSource("pc");
    } else {
      connectStream();
    }
    updateTrinusTextureUV();
    if (!state.stereo) setStereo(true);
    toast("Режим Trinus VR: прямой стрим с ПК", 2200);
  } else {
    if (state.mouseLook) {
      state.mouseLook = false;
      $("mouse-look-toggle").checked = false;
      sendControl({ t: "mouse_toggle", enabled: false });
    }
    toast("Режим кинозала", 1500);
  }
  sendMeta();
  updateStatsPill();
}

function togglePlay() {
  if (state.source === "file" || state.source === "url") {
    if (videoEl.paused) {
      videoEl.play().catch(() => {});
      toast("▶ Воспроизведение", 1000);
    } else {
      videoEl.pause();
      toast("⏸ Пауза", 1000);
    }
  } else {
    toast("Выбери видеофайл или URL в меню", 1500);
  }
}

function setDrawerOpen(open) {
  state.drawerOpen = open;
  $("drawer").classList.toggle("open", open);
}

// ---------- Ambilight Sampling ----------
function updateAmbilight(envObj) {
  if (!envObj || !envObj.ambilight) return;
  ambiFrameCounter++;
  if (ambiFrameCounter % 6 !== 0) {
    envObj.ambilight.color.lerp(targetAmbiColor, 0.08);
    return;
  }
  let srcCanvas = null;
  if (state.source === "pc") srcCanvas = pcCanvas;
  else if (state.source === "demo") srcCanvas = demoScreen.canvas;
  else if ((state.source === "file" || state.source === "url") && videoEl.readyState >= 2) srcCanvas = videoEl;

  if (!srcCanvas) return;
  try {
    ambiCtx.drawImage(srcCanvas, 0, 0, 16, 9);
    const data = ambiCtx.getImageData(0, 0, 16, 9).data;
    let r = 0, g = 0, b = 0, n = 0;
    for (let i = 0; i < data.length; i += 4) {
      r += data[i];
      g += data[i + 1];
      b += data[i + 2];
      n++;
    }
    targetAmbiColor.setRGB((r / n) / 255, (g / n) / 255, (b / n) / 255);
  } catch {
    // CORS-tainted external video URLs gracefully keep last color
  }
  currentAmbiColor.lerp(targetAmbiColor, 0.14);
  envObj.ambilight.color.copy(currentAmbiColor);
}

// ---------- Resize & Main Loop ----------
function handleResize() {
  const w = window.innerWidth;
  const h = window.innerHeight;
  const pr = Math.min(window.devicePixelRatio || 1, 2);
  renderer.setPixelRatio(pr);
  renderer.setSize(w, h, false);
  camera.aspect = w / Math.max(1, h);
  camera.fov = state.fov;
  camera.updateProjectionMatrix();
  stereoRenderer.resize(w, h, pr);
}
window.addEventListener("resize", handleResize);
handleResize();

let lastTime = performance.now();
function animate(now) {
  requestAnimationFrame(animate);
  const t = now * 0.001;
  const dt = Math.min(0.1, (now - lastTime) * 0.001);
  lastTime = now;

  if (state.source === "demo") {
    demoScreen.update(t);
    demoTexture.needsUpdate = true;
  }

  updateCameraPose();

  const w = window.innerWidth;
  const h = window.innerHeight;
  stereoRenderer.ipd = state.ipdMm / 1000;
  stereoRenderer.k1 = state.distortion;

  if (state.appMode === "trinus" && state.stereo) {
    // Direct low-latency Trinus visor (left & right eye render the flat/SBS PC stream)
    const halfW = w / 2;
    trinusCam.aspect = halfW / Math.max(1, h);
    trinusCam.fov = Math.max(55, Math.min(110, state.fov));
    trinusCam.updateProjectionMatrix();

    renderer.setScissorTest(false);
    renderer.setRenderTarget(stereoRenderer.rtLeft);
    renderer.clear();
    renderer.render(trinusScene, trinusCam);

    renderer.setRenderTarget(stereoRenderer.rtRight);
    renderer.clear();
    renderer.render(trinusRightScene, trinusCam);

    renderer.setRenderTarget(null);
    renderer.setScissorTest(true);
    renderer.clear();

    stereoRenderer.material.uniforms.k1.value = stereoRenderer.k1;
    stereoRenderer.material.uniforms.k2.value = stereoRenderer.k2;
    stereoRenderer.material.uniforms.chroma.value = stereoRenderer.chroma;
    stereoRenderer.material.uniforms.zoom.value = stereoRenderer.zoom;

    stereoRenderer.material.uniforms.tEye.value = stereoRenderer.rtLeft.texture;
    renderer.setViewport(0, 0, halfW, h);
    renderer.setScissor(0, 0, halfW, h);
    renderer.render(stereoRenderer.quadScene, stereoRenderer.quadCam);

    stereoRenderer.material.uniforms.tEye.value = stereoRenderer.rtRight.texture;
    renderer.setViewport(halfW, 0, halfW, h);
    renderer.setScissor(halfW, 0, halfW, h);
    renderer.render(stereoRenderer.quadScene, stereoRenderer.quadCam);
    renderer.setScissorTest(false);
    renderer.setViewport(0, 0, w, h);
  } else {
    const activeEnv = environments[state.env];
    activeEnv.update(t, state.roomLight);
    updateAmbilight(activeEnv);

    // Show floating 3D gaze dock only in VR stereo cinema mode
    gazeGroup.visible = state.stereo && state.gazeEnabled;
    if (gazeGroup.visible) {
      raycaster.setFromCamera(centerNDC, camera);
      const hits = raycaster.intersectObjects(gazeTargets);
      const retL = $("reticle-left");
      const retR = $("reticle-right");
      if (hits.length > 0) {
        const hit = hits[0].object;
        if (hit !== gazeHitObj) {
          gazeHitObj = hit;
          gazeDwell = 0;
        } else {
          gazeDwell += dt;
          if (gazeDwell >= 1.15) {
            hit.userData.action();
            gazeDwell = -0.8; // cooldown
          }
        }
        retL.classList.add("active");
        retR.classList.add("active");
      } else {
        gazeHitObj = null;
        gazeDwell = 0;
        retL.classList.remove("active");
        retR.classList.remove("active");
      }
    }

    if (state.stereo) {
      stereoRenderer.render(scene, camera, w, h);
    } else {
      renderer.render(scene, camera);
    }
  }
}
requestAnimationFrame(animate);

// ---------- Wire UI Events ----------
$("enter-cinema-btn").addEventListener("click", async () => {
  ambience.unlock();
  await enableGyroPermission();
  $("splash").classList.add("hidden");
  setAppMode("cinema");
  setStereo(false);
  connectControl();
});

$("enter-vr-btn").addEventListener("click", async () => {
  ambience.unlock();
  await enableGyroPermission();
  $("splash").classList.add("hidden");
  setAppMode("cinema");
  setStereo(true);
  connectControl();
});

$("enter-trinus-btn").addEventListener("click", async () => {
  ambience.unlock();
  await enableGyroPermission();
  $("splash").classList.add("hidden");
  setAppMode("trinus");
  connectControl();
});

$("mode-cinema-btn").addEventListener("click", () => setAppMode("cinema"));
$("mode-trinus-btn").addEventListener("click", () => setAppMode("trinus"));
$("stereo-btn").addEventListener("click", () => setStereo(!state.stereo));
$("recenter-btn").addEventListener("click", () => recenterView());
$("settings-btn").addEventListener("click", () => setDrawerOpen(!state.drawerOpen));
$("close-drawer-btn").addEventListener("click", () => setDrawerOpen(false));
$("vr-exit-hint").addEventListener("click", () => {
  setStereo(false);
  setDrawerOpen(true);
});

// Drawer tabs
document.querySelectorAll(".dtab").forEach((tab) => {
  tab.addEventListener("click", () => {
    document.querySelectorAll(".dtab").forEach((t) => t.classList.remove("active"));
    document.querySelectorAll(".tab-pane").forEach((p) => p.classList.remove("active"));
    tab.classList.add("active");
    $(`pane-${tab.dataset.tab}`).classList.add("active");
  });
});

// Scene buttons
document.querySelectorAll("[data-env]").forEach((btn) => {
  btn.addEventListener("click", () => setEnv(btn.dataset.env));
});

// Content source buttons
document.querySelectorAll("[data-source]").forEach((btn) => {
  btn.addEventListener("click", () => setSource(btn.dataset.source));
});

// Local file picker
$("file-input").addEventListener("change", (e) => {
  const file = e.target.files && e.target.files[0];
  if (!file) return;
  const objUrl = URL.createObjectURL(file);
  videoEl.src = objUrl;
  videoEl.play().catch(() => {});
  setSource("file");
  toast(`Открыто: ${file.name}`);
});

// Stream URL loader
$("load-url-btn").addEventListener("click", () => {
  const url = $("url-input").value.trim();
  if (!url) return;
  videoEl.src = url;
  videoEl.play().catch(() => toast("Нажми Play чтобы запустить видео"));
  setSource("url");
  toast("URL загружен");
});

$("play-pause-btn").addEventListener("click", togglePlay);
$("mute-video-btn").addEventListener("click", () => {
  videoEl.muted = !videoEl.muted;
  $("mute-video-btn").textContent = videoEl.muted ? "🔇 Звук выкл" : "🔊 Звук вкл";
});

// Monitor selector
$("monitor-select").addEventListener("change", (e) => {
  sendControl({ t: "set_config", monitor: Number(e.target.value) });
});

// Screen & optics sliders
function bindSlider(id, valId, fmt, onChange) {
  const el = $(id);
  el.addEventListener("input", () => {
    const v = parseFloat(el.value);
    if (valId) $(valId).textContent = fmt(v);
    onChange(v);
  });
}

bindSlider("size-slider", "size-val", (v) => `${Math.round(v * 100)}%`, (v) => {
  state.screenSize = v;
  rebuildCinemaScreen();
});
bindSlider("dist-slider", "dist-val", (v) => `${v.toFixed(1)} м`, (v) => {
  state.screenDist = v;
  rebuildCinemaScreen();
});
bindSlider("curve-slider", "curve-val", (v) => `${Math.round(v * 100)}%`, (v) => {
  state.screenCurve = v;
  rebuildCinemaScreen();
});
bindSlider("light-slider", "light-val", (v) => `${Math.round(v * 100)}%`, (v) => {
  state.roomLight = v;
});
bindSlider("fov-slider", "fov-val", (v) => `${Math.round(v)}°`, (v) => {
  state.fov = v;
  camera.fov = v;
  camera.updateProjectionMatrix();
});
bindSlider("ipd-slider", "ipd-val", (v) => `${Math.round(v)} мм`, (v) => {
  state.ipdMm = v;
});
bindSlider("distort-slider", "distort-val", (v) => v.toFixed(2), (v) => {
  state.distortion = v;
});

// Ambience sliders
bindSlider("amb-fire", null, (v) => v, (v) => ambience.setLevel("fire", v));
bindSlider("amb-rain", null, (v) => v, (v) => ambience.setLevel("rain", v));
bindSlider("amb-space", null, (v) => v, (v) => ambience.setLevel("space", v));

// Trinus controls
document.querySelectorAll("[data-layout]").forEach((btn) => {
  btn.addEventListener("click", () => {
    state.trinusLayout = btn.dataset.layout;
    document.querySelectorAll("[data-layout]").forEach((b) => b.classList.toggle("active", b === btn));
    updateTrinusTextureUV();
  });
});

$("mouse-look-toggle").addEventListener("change", (e) => {
  state.mouseLook = e.target.checked;
  sendControl({ t: "mouse_toggle", enabled: state.mouseLook });
  toast(state.mouseLook ? "Head-Track мышь включена 🖱" : "Head-Track мышь выключена");
});

$("invert-y-toggle").addEventListener("change", (e) => {
  state.invertY = e.target.checked;
  sendControl({ t: "set_config", invert_y: state.invertY });
});

bindSlider("sens-slider", "sens-val", (v) => String(v), (v) => {
  state.sensitivity = v;
  sendControl({ t: "set_config", sensitivity: v });
});

$("gaze-toggle").addEventListener("change", (e) => {
  state.gazeEnabled = e.target.checked;
});

// Initial connection check on splash
connectControl();
setEnv("cabin");
