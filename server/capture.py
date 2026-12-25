"""Low-latency PC screen capture thread using mss + libjpeg-turbo (simplejpeg) with Pillow fallback."""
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


@dataclass
class CaptureConfig:
    monitor: int = 1  # 1-indexed monitor in mss (0 = all combined)
    fps: int = 45
    quality: int = 62
    max_width: int = 1024
    draw_cursor: bool = True


class ScreenCapturer:
    """Captures the selected desktop monitor in a background thread when viewers exist."""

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
        except Exception as exc:  # pragma: no cover - hardware dependent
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
            self._thread.join(timeout=1.5)
            self._thread = None

    def add_viewer(self) -> None:
        with self._lock:
            self._viewer_count += 1

    def remove_viewer(self) -> None:
        with self._lock:
            self._viewer_count = max(0, self._viewer_count - 1)
            if self._viewer_count == 0:
                self.actual_fps = 0.0

    def wait_for_frame(self, last_seq: int, timeout: float = 0.25) -> tuple[int, bytes]:
        with self._frame_event:
            if self._frame_seq == last_seq:
                self._frame_event.wait(timeout=timeout)
            return self._frame_seq, self._latest_jpeg

    def _encode_fast(
        self, raw, mon: dict[str, int], cfg: CaptureConfig
    ) -> tuple[bytes, int, int]:
        if HAS_SIMPLEJPEG and np is not None and simplejpeg is not None:
            # mss returns BGRA buffer
            arr = np.frombuffer(raw.bgra, dtype=np.uint8).reshape((raw.height, raw.width, 4))
            # Fast integer stride downscale when ~2x larger, or smooth slice downscale
            step = 1
            if raw.width > cfg.max_width:
                step = max(1, int(round(raw.width / float(cfg.max_width))))
                if step > 1:
                    arr = arr[::step, ::step]
                else:
                    # Exact fractional resize via Pillow only when needed
                    img = Image.frombytes("RGB", raw.size, raw.bgra, "raw", "BGRX")
                    scale = cfg.max_width / float(img.width)
                    img = img.resize(
                        (cfg.max_width, max(1, int(img.height * scale))),
                        Image.Resampling.BILINEAR,
                    )
                    arr_rgb = np.ascontiguousarray(img)
                    if cfg.draw_cursor:
                        pos = get_cursor_pos()
                        if pos is not None:
                            cx = int((pos[0] - mon["left"]) * scale)
                            cy = int((pos[1] - mon["top"]) * scale)
                            h, w = arr_rgb.shape[:2]
                            if 3 <= cx < w - 3 and 3 <= cy < h - 3:
                                arr_rgb[cy - 3 : cy + 4, cx - 3 : cx + 4] = (255, 255, 255)
                    data = simplejpeg.encode_jpeg(
                        arr_rgb,
                        quality=cfg.quality,
                        colorspace="RGB",
                        colorsubsampling="420",
                        fastdct=True,
                    )
                    return data, arr_rgb.shape[1], arr_rgb.shape[0]

            # Direct BGRA -> JPEG in libjpeg-turbo (zero RGB copy!)
            frame_bgra = np.ascontiguousarray(arr)
            if cfg.draw_cursor:
                pos = get_cursor_pos()
                if pos is not None:
                    cx = (pos[0] - mon["left"]) // step
                    cy = (pos[1] - mon["top"]) // step
                    h, w = frame_bgra.shape[:2]
                    if 4 <= cx < w - 4 and 4 <= cy < h - 4:
                        frame_bgra[cy - 4 : cy + 5, cx - 4 : cx + 5, :3] = 255
                        frame_bgra[cy - 1 : cy + 2, cx - 1 : cx + 2, :3] = (40, 220, 255)
            data = simplejpeg.encode_jpeg(
                frame_bgra,
                quality=cfg.quality,
                colorspace="BGRA",
                colorsubsampling="420",
                fastdct=True,
            )
            return data, frame_bgra.shape[1], frame_bgra.shape[0]

        # Pillow fallback
        img = Image.frombytes("RGB", raw.size, raw.bgra, "raw", "BGRX")
        scale = 1.0
        if img.width > cfg.max_width:
            scale = cfg.max_width / float(img.width)
            new_size = (cfg.max_width, max(1, int(img.height * scale)))
            img = img.resize(new_size, Image.Resampling.BILINEAR)
        if cfg.draw_cursor:
            pos = get_cursor_pos()
            if pos is not None:
                cx = int((pos[0] - mon["left"]) * scale)
                cy = int((pos[1] - mon["top"]) * scale)
                if 0 <= cx < img.width and 0 <= cy < img.height:
                    draw = ImageDraw.Draw(img)
                    r = 5
                    draw.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(255, 255, 255), outline=(20, 20, 28))
        buf = io.BytesIO()
        img.save(buf, format="JPEG", quality=cfg.quality, subsampling=2)
        return buf.getvalue(), img.width, img.height

    def _loop(self) -> None:
        fps_count = 0
        fps_window_ts = time.monotonic()

        with mss.mss() as sct:
            while self._running:
                with self._lock:
                    viewers = self._viewer_count
                    cfg = CaptureConfig(**self.config.__dict__)

                if viewers == 0:
                    time.sleep(0.06)
                    fps_count = 0
                    fps_window_ts = time.monotonic()
                    continue

                t0 = time.monotonic()
                try:
                    monitors = sct.monitors
                    mon_idx = cfg.monitor if 0 <= cfg.monitor < len(monitors) else 1
                    mon = monitors[mon_idx]
                    raw = sct.grab(mon)
                    data, out_w, out_h = self._encode_fast(raw, mon, cfg)

                    with self._frame_event:
                        self._latest_jpeg = data
                        self._frame_seq += 1
                        self.last_frame_kb = round(len(data) / 1024.0, 1)
                        self.last_width = out_w
                        self.last_height = out_h
                        self.last_error = ""
                        self._frame_event.notify_all()

                    fps_count += 1
                    now = time.monotonic()
                    elapsed_w = now - fps_window_ts
                    if elapsed_w >= 0.75:
                        self.actual_fps = round(fps_count / elapsed_w, 1)
                        fps_count = 0
                        fps_window_ts = now
                except Exception as exc:
                    self.last_error = str(exc)
                    time.sleep(0.1)
                    continue

                frame_budget = 1.0 / max(5, cfg.fps)
                spent = time.monotonic() - t0
                sleep_time = frame_budget - spent
                if sleep_time > 0.001:
                    time.sleep(sleep_time)

    def snapshot(self) -> dict[str, object]:
        with self._lock:
            return {
                "monitor": self.config.monitor,
                "fps": self.config.fps,
                "quality": self.config.quality,
                "max_width": self.config.max_width,
                "draw_cursor": self.config.draw_cursor,
                "encoder": self.encoder,
                "actual_fps": self.actual_fps,
                "viewers": self._viewer_count,
                "last_frame_kb": self.last_frame_kb,
                "resolution": f"{self.last_width}x{self.last_height}" if self.last_width else "",
                "error": self.last_error,
            }
