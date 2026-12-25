"""Low-latency PC screen capture thread using mss + Pillow JPEG encoding."""
from __future__ import annotations

import io
import threading
import time
from dataclasses import dataclass

import mss
from PIL import Image, ImageDraw

from .mouse_bridge import get_cursor_pos


@dataclass
class CaptureConfig:
    monitor: int = 1  # 1-indexed monitor in mss (0 = all combined)
    fps: int = 30
    quality: int = 68
    max_width: int = 1280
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

    def wait_for_frame(self, last_seq: int, timeout: float = 0.5) -> tuple[int, bytes]:
        with self._frame_event:
            if self._frame_seq == last_seq:
                self._frame_event.wait(timeout=timeout)
            return self._frame_seq, self._latest_jpeg

    def _loop(self) -> None:
        fps_count = 0
        fps_window_ts = time.monotonic()
        buf = io.BytesIO()

        with mss.mss() as sct:
            while self._running:
                with self._lock:
                    viewers = self._viewer_count
                    cfg = CaptureConfig(**self.config.__dict__)

                if viewers == 0:
                    time.sleep(0.08)
                    fps_count = 0
                    fps_window_ts = time.monotonic()
                    continue

                t0 = time.monotonic()
                try:
                    monitors = sct.monitors
                    mon_idx = cfg.monitor if 0 <= cfg.monitor < len(monitors) else 1
                    mon = monitors[mon_idx]
                    raw = sct.grab(mon)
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
                                r = max(4, int(6 * scale) + 2)
                                draw.ellipse(
                                    (cx - r, cy - r, cx + r, cy + r),
                                    fill=(255, 255, 255),
                                    outline=(20, 20, 28),
                                    width=2,
                                )

                    buf.seek(0)
                    buf.truncate(0)
                    img.save(buf, format="JPEG", quality=cfg.quality, subsampling=1)
                    data = buf.getvalue()

                    with self._frame_event:
                        self._latest_jpeg = data
                        self._frame_seq += 1
                        self.last_frame_kb = round(len(data) / 1024.0, 1)
                        self.last_width = img.width
                        self.last_height = img.height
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
                    time.sleep(0.15)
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
                "actual_fps": self.actual_fps,
                "viewers": self._viewer_count,
                "last_frame_kb": self.last_frame_kb,
                "resolution": f"{self.last_width}x{self.last_height}" if self.last_width else "",
                "error": self.last_error,
            }
