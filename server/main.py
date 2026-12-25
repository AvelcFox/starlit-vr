"""StarlitVR — FastAPI PC streaming & Trinus VR head-tracking companion server."""
from __future__ import annotations

import asyncio
import io
import json
import sys
import time
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Any

import qrcode
import uvicorn
from fastapi import FastAPI, Query, Request, WebSocket, WebSocketDisconnect
from fastapi.responses import FileResponse, JSONResponse, Response
from fastapi.staticfiles import StaticFiles

from .capture import ScreenCapturer
from .mouse_bridge import HeadTrackBridge
from .tls import ensure_tls_cert, get_lan_ips

BASE_DIR = Path(__file__).resolve().parent.parent
WEB_DIR = BASE_DIR / "web"
CERT_DIR = BASE_DIR / "server" / "certs"

HTTP_PORT = 8080
HTTPS_PORT = 8443

capturer = ScreenCapturer()
tracker = HeadTrackBridge()

control_clients: set[WebSocket] = set()
client_meta: dict[WebSocket, dict[str, Any]] = {}


def _primary_ip() -> str:
    return get_lan_ips()[0]


def _make_qr_png(url: str) -> bytes:
    qr = qrcode.QRCode(border=2, box_size=8)
    qr.add_data(url)
    qr.make(fit=True)
    img = qr.make_image(fill_color="#0d111d", back_color="#ffffff")
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return buf.getvalue()


def _print_banner(lan_ips: list[str]) -> None:
    ip = lan_ips[0]
    https_url = f"https://{ip}:{HTTPS_PORT}"
    host_url = f"http://localhost:{HTTP_PORT}/host"
    print("\n" + "=" * 64)
    print("  ★ StarlitVR Companion Server")
    print("=" * 64)
    print(f"  PC Control Panel :  {host_url}")
    print(f"  iPhone VR (HTTPS):  {https_url}")
    print(f"  iPhone VR (HTTP) :  http://{ip}:{HTTP_PORT}")
    print("-" * 64)
    print("  Scan this QR code with your iPhone Camera (Safari):")
    print("  (Accept the local self-signed warning once to enable Gyro VR)\n")
    try:
        qr = qrcode.QRCode(border=1)
        qr.add_data(https_url)
        qr.make(fit=True)
        qr.print_ascii(invert=True)
    except Exception:
        pass
    print("=" * 64 + "\n")


async def _broadcast_json(payload: dict[str, Any]) -> None:
    if not control_clients:
        return
    dead: list[WebSocket] = []
    text = json.dumps(payload)
    for ws in list(control_clients):
        try:
            await ws.send_text(text)
        except Exception:
            dead.append(ws)
    for ws in dead:
        control_clients.discard(ws)
        client_meta.pop(ws, None)


@asynccontextmanager
async def lifespan(_app: FastAPI):
    capturer.start()
    try:
        yield
    finally:
        capturer.stop()
        tracker.set_config(enabled=False)


app = FastAPI(title="StarlitVR", lifespan=lifespan)


@app.middleware("http")
async def add_no_cache(request: Request, call_next):
    response = await call_next(request)
    if request.url.path.endswith((".html", ".js", ".css", ".json")):
        response.headers["Cache-Control"] = "no-cache"
    return response


@app.get("/")
async def index():
    return FileResponse(WEB_DIR / "index.html")


@app.get("/host")
async def host_dashboard():
    return FileResponse(WEB_DIR / "host.html")


@app.get("/api/info")
async def api_info():
    ips = get_lan_ips()
    ip = ips[0]
    clients = [
        {
            "mode": meta.get("mode", "cinema"),
            "env": meta.get("env", "cabin"),
            "ua": meta.get("ua", "browser"),
            "rtt_ms": meta.get("rtt_ms"),
        }
        for meta in client_meta.values()
    ]
    return JSONResponse(
        {
            "lan_ips": ips,
            "https_url": f"https://{ip}:{HTTPS_PORT}",
            "http_url": f"http://{ip}:{HTTP_PORT}",
            "host_url": f"http://localhost:{HTTP_PORT}/host",
            "monitors": capturer.get_monitors(),
            "capture": capturer.snapshot(),
            "tracking": tracker.snapshot(),
            "clients": clients,
        }
    )


@app.get("/api/qr")
async def api_qr(target: str = Query("https")):
    ip = _primary_ip()
    url = f"https://{ip}:{HTTPS_PORT}" if target == "https" else f"http://{ip}:{HTTP_PORT}"
    return Response(content=_make_qr_png(url), media_type="image/png")


@app.post("/api/config")
async def api_config(request: Request):
    body = await request.json()
    capture_keys = {"monitor", "fps", "quality", "max_width", "draw_cursor"}
    track_keys = {"enabled", "sensitivity", "deadzone", "invert_y", "smoothing"}

    cap_updates = {k: v for k, v in body.items() if k in capture_keys}
    trk_updates = {k: v for k, v in body.items() if k in track_keys}

    if cap_updates:
        capturer.set_config(**cap_updates)
    if trk_updates:
        tracker.set_config(**trk_updates)

    snap = {"capture": capturer.snapshot(), "tracking": tracker.snapshot()}
    await _broadcast_json({"t": "config", **snap})
    return JSONResponse(snap)


@app.post("/api/mouse/toggle")
async def api_mouse_toggle(request: Request):
    body = {}
    try:
        body = await request.json()
    except Exception:
        pass
    enabled = body.get("enabled")
    if enabled is None:
        enabled = not tracker.config.enabled
    tracker.set_config(enabled=bool(enabled))
    snap = tracker.snapshot()
    await _broadcast_json({"t": "tracking", "tracking": snap})
    return JSONResponse(snap)


@app.post("/api/recenter")
async def api_recenter():
    tracker.reset_origin()
    await _broadcast_json({"t": "recenter"})
    return JSONResponse({"ok": True})


@app.websocket("/ws/stream")
async def ws_stream(ws: WebSocket):
    await ws.accept()
    capturer.add_viewer()
    last_seq = 0
    last_sent_ts = 0.0
    loop = asyncio.get_running_loop()
    try:
        while True:
            seq, frame = await loop.run_in_executor(None, capturer.wait_for_frame, last_seq, 0.25)
            if seq != last_seq and frame:
                last_seq = seq
                # Enforce smooth server-side send pacing so iPhone WebSocket queue never bloats
                min_interval = 1.0 / max(5, capturer.config.fps)
                now = time.perf_counter()
                wait_left = min_interval - (now - last_sent_ts)
                if wait_left > 0.002:
                    await asyncio.sleep(wait_left)
                await ws.send_bytes(frame)
                last_sent_ts = time.perf_counter()
            else:
                await asyncio.sleep(0.005)
    except (WebSocketDisconnect, RuntimeError, OSError):
        pass
    finally:
        capturer.remove_viewer()


@app.websocket("/ws/control")
async def ws_control(ws: WebSocket):
    await ws.accept()
    control_clients.add(ws)
    client_meta[ws] = {"mode": "cinema", "env": "cabin", "ua": "device", "rtt_ms": None}
    await ws.send_text(
        json.dumps(
            {
                "t": "hello",
                "capture": capturer.snapshot(),
                "tracking": tracker.snapshot(),
                "monitors": capturer.get_monitors(),
            }
        )
    )
    try:
        while True:
            raw = await ws.receive_text()
            msg = json.loads(raw)
            msg_type = msg.get("t")

            if msg_type == "ori":
                tracker.update(
                    yaw=float(msg.get("y", 0.0)),
                    pitch=float(msg.get("p", 0.0)),
                    roll=float(msg.get("r", 0.0)),
                    trinus_active=bool(msg.get("trinus", False)),
                )
            elif msg_type == "ping":
                await ws.send_text(json.dumps({"t": "pong", "ts": msg.get("ts", time.time())}))
            elif msg_type == "meta":
                meta = client_meta.get(ws, {})
                for key in ("mode", "env", "ua", "rtt_ms"):
                    if key in msg:
                        meta[key] = msg[key]
                client_meta[ws] = meta
            elif msg_type == "recenter":
                tracker.reset_origin()
            elif msg_type == "mouse_toggle":
                tracker.set_config(enabled=bool(msg.get("enabled", False)))
                await _broadcast_json({"t": "tracking", "tracking": tracker.snapshot()})
            elif msg_type == "set_config":
                cap_keys = {"monitor", "fps", "quality", "max_width", "draw_cursor"}
                trk_keys = {"enabled", "sensitivity", "deadzone", "invert_y", "smoothing"}
                cap_u = {k: v for k, v in msg.items() if k in cap_keys}
                trk_u = {k: v for k, v in msg.items() if k in trk_keys}
                if cap_u:
                    capturer.set_config(**cap_u)
                if trk_u:
                    tracker.set_config(**trk_u)
                await _broadcast_json(
                    {"t": "config", "capture": capturer.snapshot(), "tracking": tracker.snapshot()}
                )
    except (WebSocketDisconnect, RuntimeError, OSError, json.JSONDecodeError):
        pass
    finally:
        control_clients.discard(ws)
        client_meta.pop(ws, None)
        if not control_clients:
            # Safety killswitch: never leave mouse tracking stuck on disconnect
            tracker.set_config(enabled=False)


# Mount static web assets last so explicit routes take priority
app.mount("/", StaticFiles(directory=str(WEB_DIR), html=True), name="web")


async def _run_dual_servers() -> None:
    lan_ips = get_lan_ips()
    cert_path, key_path = ensure_tls_cert(CERT_DIR, lan_ips)
    _print_banner(lan_ips)

    http_cfg = uvicorn.Config(
        app,
        host="0.0.0.0",
        port=HTTP_PORT,
        log_level="warning",
        access_log=False,
    )
    https_cfg = uvicorn.Config(
        app,
        host="0.0.0.0",
        port=HTTPS_PORT,
        ssl_certfile=str(cert_path),
        ssl_keyfile=str(key_path),
        log_level="warning",
        access_log=False,
    )
    http_server = uvicorn.Server(http_cfg)
    https_server = uvicorn.Server(https_cfg)
    await asyncio.gather(http_server.serve(), https_server.serve())


def main() -> None:
    try:
        asyncio.run(_run_dual_servers())
    except KeyboardInterrupt:
        print("\nStarlitVR stopped.")
        sys.exit(0)


if __name__ == "__main__":
    main()
