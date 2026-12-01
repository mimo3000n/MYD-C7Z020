#!/usr/bin/env python3
from __future__ import annotations

import mmap
import os
import struct
import sys
import threading
import time
from typing import Callable, Optional


def decode_usr_access_ts(raw: int) -> str:
    """Dekodiert das 32-Bit-Xilinx-USR_ACCESSE2-Format."""
    val = int(raw) & 0xFFFFFFFF
    if val in (0, 0xFFFFFFFF):
        return "n/a"
    day = (val >> 27) & 0x1F
    month = (val >> 23) & 0x0F
    year = 2000 + ((val >> 17) & 0x3F)
    hour = (val >> 12) & 0x1F
    minute = (val >> 6) & 0x3F
    second = val & 0x3F
    return f"{year:04d}-{month:02d}-{day:02d} {hour:02d}:{minute:02d}:{second:02d}"


class DevMemRegFile:
    """Direkter 32-Bit-Registerzugriff über /dev/mem."""

    def __init__(self, base_addr: int, span: int = 0x10000) -> None:
        self.base_addr = base_addr
        self.span = span
        page_size = os.sysconf("SC_PAGE_SIZE")
        self._page_base = (base_addr // page_size) * page_size
        self._offset = base_addr - self._page_base
        map_len = ((self._offset + span + page_size - 1) // page_size) * page_size
        self._fd = os.open("/dev/mem", os.O_RDWR | os.O_SYNC)
        self._mem = mmap.mmap(
            self._fd,
            map_len,
            mmap.MAP_SHARED,
            mmap.PROT_READ | mmap.PROT_WRITE,
            offset=self._page_base,
        )

    def rd32(self, reg_offset: int) -> int:
        pos = self._offset + reg_offset
        return struct.unpack_from("<I", self._mem, pos)[0]

    def wr32(self, reg_offset: int, value: int) -> None:
        pos = self._offset + reg_offset
        struct.pack_into("<I", self._mem, pos, int(value) & 0xFFFFFFFF)

    def close(self) -> None:
        try:
            self._mem.close()
        finally:
            os.close(self._fd)


class EventPoller:
    """Hintergrund-Poller mit 32-Bit-Timestamp-Abwicklung und gedrosseltem Fehler-Log."""

    def __init__(
        self,
        drain_fn: Callable[[], int],
        poll_interval_s: float = 0.025,
        log_interval_s: float = 10.0,
        tag: str = "fpga_common",
    ) -> None:
        self._drain_fn = drain_fn
        self._poll_interval_s = poll_interval_s
        self._log_interval_s = log_interval_s
        self._tag = tag
        self._stop_evt = threading.Event()
        self._thread: Optional[threading.Thread] = None
        self._ts_high = 0
        self._last_raw_ts: Optional[int] = None
        self._last_t_us: Optional[float] = None
        self._last_now: Optional[int] = None

    def start(self) -> None:
        if self._thread is None:
            self._thread = threading.Thread(target=self._run, name="evt-poller", daemon=True)
            self._thread.start()

    def stop(self) -> None:
        self._stop_evt.set()
        if self._thread is not None:
            self._thread.join(timeout=1.0)

    def note_now(self, raw_now: int) -> int:
        """Aktualisiert den 32-Bit-Wrap-Zähler anhand eines aktuellen Zeitstempels."""
        now32 = int(raw_now) & 0xFFFFFFFF
        if self._last_now is not None and now32 < self._last_now:
            self._ts_high += (1 << 32)
        self._last_now = now32
        return self._ts_high + now32

    def unwrap_us(self, raw_ts: int, tick_hz: float = 100_000_000.0) -> tuple[float, float]:
        ts32 = int(raw_ts) & 0xFFFFFFFF
        if self._last_raw_ts is not None and ts32 < self._last_raw_ts:
            self._ts_high += (1 << 32)
        self._last_raw_ts = ts32
        if self._last_now is None or ts32 >= self._last_now:
            self._last_now = ts32
        t_us = ((self._ts_high + ts32) / tick_hz) * 1_000_000.0
        dt_us = 0.0 if self._last_t_us is None else max(0.0, t_us - self._last_t_us)
        self._last_t_us = t_us
        return t_us, dt_us

    def _run(self) -> None:
        last_err = ""
        last_log = 0.0
        while not self._stop_evt.is_set():
            try:
                self._drain_fn()
                last_err = ""
            except Exception as exc:
                msg = f"{type(exc).__name__}: {exc}"
                now = time.monotonic()
                if msg != last_err or (now - last_log) >= self._log_interval_s:
                    print(f"[{self._tag}] _poll_loop error: {msg}", file=sys.stderr, flush=True)
                    last_err = msg
                    last_log = now
            self._stop_evt.wait(self._poll_interval_s)
