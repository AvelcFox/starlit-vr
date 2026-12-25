"""Ultra-low-latency PC screen capture using DXGI (dxcam) + libjpeg-turbo (simplejpeg) with mss/Pillow fallbacks."""
from __future__ import annotations

import io
import threading
import time
from dataclasses import dataclass

import mss
from PIL import Image, ImageDraw

from .mouse_bridge import get_cursor_pos

try:
    import numpy as np
    import simplejpeg

    HAS_SIMPLEJPEG = True
except Exception:
    np = None  # type: ignore[assignment]
    simplejpeg = None  # type: ignore[assignment]
    HAS_SIMPLEJPEG = False

try:
    import dxcam

    HAS_DXCAM = True
except Exception:
    dxcam = None  # type: ignore[assignment]
    HAS_DXCAM = False


@dataclass
class CaptureConfig:
    monitor: int = 1  # 1-indexed monitor in mss (0 = all combined)
    fps: int = 30
    quality: int = 72
    max_width: int = 1920
    draw_cursor: bool = True


class ScreenCapturer:
    """Captures the selected desktop monitor via DXGI GPU (dxcam) when available, else mss."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self.config = CaptureConfig()
        self._running = False
        self._thread: threading.Thread | None = None
        self._latest_jpeg: bytes = b""
        self._frame_seq: int = 0
        self._frame_event = threading.Condition()
        self._viewer_count: int = 0
        self.actual_fps: float = 0.0
        self.last_frame_kb: float = 0.0
        self.last_width: int = 0
        self.last_height: int = 0
        self.last_error: str = ""
        self.backend: str = "dxcam" if (HAS_DXCAM and HAS_SIMPLEJPEG) else "mss"
        self.encoder: str = "simplejpeg" if HAS_SIMPLEJPEG else "pillow"
        self._monitors_cache: list[dict[str, object]] = []
        self._refresh_monitors()

    def _refresh_monitors(self) -> None:
        try:
            with mss.mss() as sct:
                mons: list[dict[str, object]] = []
                for idx, m in enumerate(sct.monitors):
                    label = (
                        f"All Displays ({m['width']}x{m['height']})"
                        if idx == 0
                        else f"Display {idx} ({m['width']}x{m['height']})"
                    )
                    mons.append(
                        {
                            "id": idx,
                            "name": label,
                            "left": m["left"],
                            "top": m["top"],
                            "width": m["width"],
                            "height": m["height"],
                        }
                    )
                self._monitors_cache = mons
        except Exception as exc:  # pragma: no cover
            self.last_error = str(exc)

    def get_monitors(self) -> list[dict[str, object]]:
        self._refresh_monitors()
        return list(self._monitors_cache)

    def set_config(self, **kwargs: object) -> CaptureConfig:
        with self._lock:
            for key, value in kwargs.items():
                if hasattr(self.config, key):
                    current = getattr(self.config, key)
                    if isinstance(current, bool):
                        setattr(self.config, key, bool(value))
                    elif isinstance(current, int):
                        setattr(self.config, key, int(value))
            self.config.fps = max(5, min(60, self.config.fps))
            self.config.quality = max(25, min(95, self.config.quality))
            self.config.max_width = max(480, min(1920, self.config.max_width))
            return CaptureConfig(**self.config.__dict__)

    def start(self) -> None:
        if self._running:
            return
        self._running = True
        self._thread = threading.Thread(target=self._loop, name="screen-capture", daemon=True)
        self._thread.start()

    def stop(self) -> None:
        self._running = False
        with self._frame_event:
            self._frame_event.notify_all()
        if self._thread:
            self._thread.join(timeout=2.0)
            self._thread = None

    def add_viewer(self) -> None:
        with self._lock:
            self._viewer_count += 1

    def remove_viewer(self) -> None:
        with self._lock:
            self._viewer_count = max(0, self._viewer_count - 1)
            if self._viewer_count == 0:
                self.actual_fps = 0.0

    def wait_for_frame(self, last_seq: int, timeout: float = 0.2) -> tuple[int, bytes]:
        with self._frame_event:
            if self._frame_seq == last_seq:
                self._frame_event.wait(timeout=timeout)
            return self._frame_seq, self._latest_jpeg

    def _encode_bgra_array(
        self, arr, mon_left: int, mon_top: int, cfg: CaptureConfig
    ) -> tuple[bytes, int, int]:
        h, w = arr.shape[:2]
        step = 1
        if w > cfg.max_width:
            if w / float(cfg.max_width) >= 1.7:
                # Ultra-fast exact integer stride downscale (e.g. 1920 -> 960)
                step = max(2, int(round(w / float(cfg.max_width))))
                arr = arr[::step, ::step]
            else:
                # Smooth bilinear resize to exact target width (e.g. 1920 -> 1280 crisp 720p!)
                scale = cfg.max_width / float(w)
                new_h = max(1, int(h * scale))
                img = Image.frombuffer("RGBA", (w, h), np.ascontiguousarray(arr), "raw", "BGRA", 0, 1)
                img = img.resize((cfg.max_width, new_h), Image.Resampling.BILINEAR)
                arr_rgba = np.array(img, dtype=np.uint8, copy=True)
                if cfg.draw_cursor:
                    pos = get_cursor_pos()
                    if pos is not None:
                        cx = int((pos[0] - mon_left) * scale)
                        cy = int((pos[1] - mon_top) * scale)
                        if 4 <= cx < cfg.max_width - 4 and 4 <= cy < new_h - 4:
                            arr_rgba[cy - 4 : cy + 5, cx - 4 : cx + 5, :3] = 255
                            arr_rgba[cy - 1 : cy + 2, cx - 1 : cx + 2, :3] = (40, 220, 255)
                subsampling = "444" if cfg.quality >= 85 else "420"
                data = simplejpeg.encode_jpeg(
                    arr_rgba,
                    quality=cfg.quality,
                    colorspace="RGBA",
                    colorsubsampling=subsampling,
                    fastdct=True,
                )
                return data, cfg.max_width, new_h
        frame = np.ascontiguousarray(arr)
        if cfg.draw_cursor:
            pos = get_cursor_pos()
            if pos is not None:
                cx = (pos[0] - mon_left) // step
                cy = (pos[1] - mon_top) // step
                fh, fw = frame.shape[:2]
                if 4 <= cx < fw - 4 and 4 <= cy < fh - 4:
                    frame[cy - 4 : cy + 5, cx - 4 : cx + 5, :3] = 255
                    frame[cy - 1 : cy + 2, cx - 1 : cx + 2, :3] = (40, 220, 255)
        subsampling = "444" if cfg.quality >= 85 else "420"
        data = simplejpeg.encode_jpeg(
            frame,
            quality=cfg.quality,
            colorspace="BGRA",
            colorsubsampling=subsampling,
            fastdct=True,
        )
        return data, frame.shape[1], frame.shape[0]

    def _publish(self, data: bytes, out_w: int, out_h: int) -> None:
        with self._frame_event:
            self._latest_jpeg = data
            self._frame_seq += 1
            self.last_frame_kb = round(len(data) / 1024.0, 1)
            self.last_width = out_w
            self.last_height = out_h
            self.last_error = ""
            self._frame_event.notify_all()

    def _loop_dxcam(self) -> bool:
        """High-speed DXGI GPU capture loop (50-60 FPS on 1080p)."""
        cam = None
        active_output = -1
        active_fps = 0
        fps_count = 0
        fps_window_ts = time.perf_counter()

        try:
            while self._running:
                with self._lock:
                    viewers = self._viewer_count
                    cfg = CaptureConfig(**self.config.__dict__)

                if viewers == 0:
                    if cam is not None:
                        try:
                            cam.stop()
                        except Exception:
                            pass
                        cam = None
                        active_output = -1
                    time.sleep(0.06)
                    fps_count = 0
                    fps_window_ts = time.perf_counter()
                    continue

                output_idx = max(0, cfg.monitor - 1) if cfg.monitor > 0 else 0
                if cam is None or output_idx != active_output or cfg.fps != active_fps:
                    if cam is not None:
                        try:
                            cam.stop()
                        except Exception:
                            pass
                    cam = dxcam.create(output_idx=output_idx, output_color="BGRA")
                    cam.start(target_fps=cfg.fps, video_mode=True)
                    active_output = output_idx
                    active_fps = cfg.fps
                    self.backend = "dxcam"

                t0 = time.perf_counter()
                frame = cam.get_latest_frame()
                if frame is None:
                    time.sleep(0.004)
                    continue

                mon = self._monitors_cache[min(cfg.monitor, len(self._monitors_cache) - 1)] if self._monitors_cache else {"left": 0, "top": 0}
                data, out_w, out_h = self._encode_bgra_array(frame, int(mon["left"]), int(mon["top"]), cfg)
                self._publish(data, out_w, out_h)

                fps_count += 1
                now = time.perf_counter()
                elapsed = now - fps_window_ts
                if elapsed >= 0.75:
                    self.actual_fps = round(fps_count / elapsed, 1)
                    fps_count = 0
                    fps_window_ts = now

                budget = 1.0 / max(5, cfg.fps)
                sleep_t = budget - (time.perf_counter() - t0)
                if sleep_t > 0.001:
                    time.sleep(sleep_t)
            return True
        except Exception as exc:
            self.last_error = f"dxcam fallback: {exc}"
            self.backend = "mss"
            return False
        finally:
            if cam is not None:
                try:
                    cam.stop()
                except Exception:
                    pass

    def _loop_mss(self) -> None:
        fps_count = 0
        fps_window_ts = time.perf_counter()
        with mss.mss() as sct:
            while self._running:
                with self._lock:
                    viewers = self._viewer_count
                    cfg = CaptureConfig(**self.config.__dict__)
                if viewers == 0:
                    time.sleep(0.06)
                    fps_count = 0
                    fps_window_ts = time.perf_counter()
                    continue
                t0 = time.perf_counter()
                try:
                    monitors = sct.monitors
                    mon = monitors[cfg.monitor if 0 <= cfg.monitor < len(monitors) else 1]
                    raw = sct.grab(mon)
                    if HAS_SIMPLEJPEG and np is not None:
                        arr = np.frombuffer(raw.bgra, dtype=np.uint8).reshape((raw.height, raw.width, 4))
                        data, out_w, out_h = self._encode_bgra_array(arr, int(mon["left"]), int(mon["top"]), cfg)
                    else:
                        img = Image.frombytes("RGB", raw.size, raw.bgra, "raw", "BGRX")
                        scale = 1.0
                        if img.width > cfg.max_width:
                            scale = cfg.max_width / float(img.width)
                            img = img.resize((cfg.max_width, max(1, int(img.height * scale))), Image.Resampling.BILINEAR)
                        if cfg.draw_cursor:
                            pos = get_cursor_pos()
                            if pos is not None:
                                cx = int((pos[0] - mon["left"]) * scale)
                                cy = int((pos[1] - mon["top"]) * scale)
                                if 0 <= cx < img.width and 0 <= cy < img.height:
                                    ImageDraw.Draw(img).ellipse((cx - 5, cy - 5, cx + 5, cy + 5), fill=(255, 255, 255))
                        buf = io.BytesIO()
                        img.save(buf, format="JPEG", quality=cfg.quality, subsampling=2)
                        data, out_w, out_h = buf.getvalue(), img.width, img.height
                    self._publish(data, out_w, out_h)
                    fps_count += 1
                    now = time.perf_counter()
                    if now - fps_window_ts >= 0.75:
                        self.actual_fps = round(fps_count / (now - fps_window_ts), 1)
                        fps_count = 0
                        fps_window_ts = now
                except Exception as exc:
                    self.last_error = str(exc)
                    time.sleep(0.1)
                    continue
                sleep_t = (1.0 / max(5, cfg.fps)) - (time.perf_counter() - t0)
                if sleep_t > 0.001:
                    time.sleep(sleep_t)

    def _loop(self) -> None:
        if HAS_DXCAM and HAS_SIMPLEJPEG:
            ok = self._loop_dxcam()
            if ok or not self._running:
                return
        self._loop_mss()

    def snapshot(self) -> dict[str, object]:
        with self._lock:
            return {
                "monitor": self.config.monitor,
                "fps": self.config.fps,
                "quality": self.config.quality,
                "max_width": self.config.max_width,
                "draw_cursor": self.config.draw_cursor,
                "backend": self.backend,
                "encoder": self.encoder,
                "actual_fps": self.actual_fps,
                "viewers": self._viewer_count,
                "last_frame_kb": self.last_frame_kb,
                "resolution": f"{self.last_width}x{self.last_height}" if self.last_width else "",
                "error": self.last_error,
            }
