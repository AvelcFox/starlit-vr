"""Win32 SendInput mouse-look bridge for Trinus VR mode."""
from __future__ import annotations

import ctypes
import sys
import threading
import time
from dataclasses import dataclass

IS_WINDOWS = sys.platform == "win32"

if IS_WINDOWS:
    LONG = ctypes.c_long
    DWORD = ctypes.c_ulong
    ULONG_PTR = ctypes.POINTER(ctypes.c_ulong)
    MOUSEEVENTF_MOVE = 0x0001
    INPUT_MOUSE = 0

    class MOUSEINPUT(ctypes.Structure):
        _fields_ = [
            ("dx", LONG),
            ("dy", LONG),
            ("mouseData", DWORD),
            ("dwFlags", DWORD),
            ("time", DWORD),
            ("dwExtraInfo", ctypes.c_size_t),
        ]

    class _INPUT_UNION(ctypes.Union):
        _fields_ = [("mi", MOUSEINPUT)]

    class INPUT(ctypes.Structure):
        _fields_ = [("type", DWORD), ("union", _INPUT_UNION)]

    class POINT(ctypes.Structure):
        _fields_ = [("x", LONG), ("y", LONG)]


def get_cursor_pos() -> tuple[int, int] | None:
    if not IS_WINDOWS:
        return None
    pt = POINT()
    if ctypes.windll.user32.GetCursorPos(ctypes.byref(pt)):
        return int(pt.x), int(pt.y)
    return None


def send_relative_mouse(dx: int, dy: int) -> None:
    if not IS_WINDOWS or (dx == 0 and dy == 0):
        return
    inp = INPUT(
        type=INPUT_MOUSE,
        union=_INPUT_UNION(
            mi=MOUSEINPUT(
                dx=int(dx),
                dy=int(dy),
                mouseData=0,
                dwFlags=MOUSEEVENTF_MOVE,
                time=0,
                dwExtraInfo=0,
            )
        ),
    )
    ctypes.windll.user32.SendInput(1, ctypes.byref(inp), ctypes.sizeof(INPUT))


def _angle_delta(current: float, previous: float) -> float:
    """Smallest signed angular difference in degrees across +/-180 wrap."""
    delta = (current - previous + 180.0) % 360.0 - 180.0
    return delta


@dataclass
class TrackingConfig:
    enabled: bool = False
    sensitivity: float = 11.0  # px per degree
    deadzone: float = 0.12  # degrees
    invert_y: bool = False
    smoothing: float = 0.35  # 0 = raw, 0.85 = heavy smoothing


class HeadTrackBridge:
    """Converts iPhone 3DOF orientation updates into smooth Windows mouse look."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self.config = TrackingConfig()
        self._last_yaw: float | None = None
        self._last_pitch: float | None = None
        self._smooth_dx: float = 0.0
        self._smooth_dy: float = 0.0
        self._rem_x: float = 0.0
        self._rem_y: float = 0.0
        self._last_packet_ts: float = 0.0
        self.last_yaw: float = 0.0
        self.last_pitch: float = 0.0
        self.last_roll: float = 0.0
        self.packets_per_sec: float = 0.0
        self._pkt_count: int = 0
        self._pkt_window_ts: float = time.monotonic()

    def reset_origin(self) -> None:
        with self._lock:
            self._last_yaw = None
            self._last_pitch = None
            self._smooth_dx = 0.0
            self._smooth_dy = 0.0
            self._rem_x = 0.0
            self._rem_y = 0.0

    def set_config(self, **kwargs: object) -> TrackingConfig:
        with self._lock:
            for key, value in kwargs.items():
                if hasattr(self.config, key):
                    current = getattr(self.config, key)
                    if isinstance(current, bool):
                        setattr(self.config, key, bool(value))
                    elif isinstance(current, float):
                        setattr(self.config, key, float(value))
            if "enabled" in kwargs and kwargs["enabled"]:
                # Re-anchor on enable so the cursor never jumps wildly
                self._last_yaw = None
                self._last_pitch = None
                self._rem_x = 0.0
                self._rem_y = 0.0
            return TrackingConfig(**self.config.__dict__)

    def update(self, yaw: float, pitch: float, roll: float, trinus_active: bool) -> None:
        now = time.monotonic()
        with self._lock:
            self.last_yaw = float(yaw)
            self.last_pitch = float(pitch)
            self.last_roll = float(roll)
            self._last_packet_ts = now
            self._pkt_count += 1
            elapsed = now - self._pkt_window_ts
            if elapsed >= 0.5:
                self.packets_per_sec = round(self._pkt_count / elapsed, 1)
                self._pkt_count = 0
                self._pkt_window_ts = now

            if not self.config.enabled or not trinus_active:
                self._last_yaw = yaw
                self._last_pitch = pitch
                self._smooth_dx = 0.0
                self._smooth_dy = 0.0
                self._rem_x = 0.0
                self._rem_y = 0.0
                return

            if self._last_yaw is None or self._last_pitch is None:
                self._last_yaw = yaw
                self._last_pitch = pitch
                return

            dyaw = _angle_delta(yaw, self._last_yaw)
            dpitch = _angle_delta(pitch, self._last_pitch)
            self._last_yaw = yaw
            self._last_pitch = pitch

            # Guard against sensor glitch spikes
            if abs(dyaw) > 35.0 or abs(dpitch) > 35.0:
                return

            if abs(dyaw) < self.config.deadzone:
                dyaw = 0.0
            if abs(dpitch) < self.config.deadzone:
                dpitch = 0.0

            # Rotating head right (negative yaw delta in standard screen coords) moves mouse right (+dx)
            raw_dx = -dyaw * self.config.sensitivity
            raw_dy = (dpitch if self.config.invert_y else -dpitch) * self.config.sensitivity

            alpha = max(0.05, min(1.0, 1.0 - self.config.smoothing))
            self._smooth_dx = self._smooth_dx * (1.0 - alpha) + raw_dx * alpha
            self._smooth_dy = self._smooth_dy * (1.0 - alpha) + raw_dy * alpha

            total_x = self._smooth_dx + self._rem_x
            total_y = self._smooth_dy + self._rem_y
            move_x = int(round(total_x))
            move_y = int(round(total_y))
            self._rem_x = total_x - move_x
            self._rem_y = total_y - move_y

        send_relative_mouse(move_x, move_y)

    def snapshot(self) -> dict[str, object]:
        now = time.monotonic()
        with self._lock:
            active = (now - self._last_packet_ts) < 1.5
            return {
                "enabled": self.config.enabled,
                "sensitivity": self.config.sensitivity,
                "deadzone": self.config.deadzone,
                "invert_y": self.config.invert_y,
                "smoothing": self.config.smoothing,
                "active": active,
                "pps": self.packets_per_sec if active else 0.0,
                "yaw": round(self.last_yaw, 1),
                "pitch": round(self.last_pitch, 1),
                "roll": round(self.last_roll, 1),
            }
