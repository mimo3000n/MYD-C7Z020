#!/usr/bin/env python3
from __future__ import annotations

import mmap
import os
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


EVT_STATUS_OVF_BIT = 15  # Standardlayout (common/rtl/evt_log.v status_word, ab Projekt 17)


def decode_evt_status(raw: int, overflow_bit: int = EVT_STATUS_OVF_BIT) -> tuple[int, int, int]:
    """Dekodiert EVT_STATUS (AXI 0x20) -> (count, overflow, dropped).

    Layout: [14:0] count (obere Bits 0), [15] overflow, [31:16] dropped (saturiert).
    overflow_bit=8 nur fuer Projekt-18-Bitstreams < 0x18040000.
    """
    val = int(raw) & 0xFFFFFFFF
    return val & ((1 << overflow_bit) - 1), (val >> overflow_bit) & 0x01, (val >> 16) & 0xFFFF


class DevMemRegFile:
    """Direkter 32-Bit-Registerzugriff über /dev/mem.

    Zugriff über eine 32-Bit-memoryview: genau ein Lese-/Schreibzugriff pro Register.
    Nicht struct.pack_into verwenden: CPython füllt den Zielbereich zuerst mit Nullen
    und schreibt dann byteweise - am AXI-Slave steht das Register ~2 us lang auf 0
    (Projekt 19: PRE_n = CLR_n = 0 an beiden 7474-FFs). unpack_from liest byteweise.
    """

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
        if self._offset % 4:
            raise ValueError(f"Basisadresse nicht 32-Bit-ausgerichtet: 0x{base_addr:X}")
        self._u32 = memoryview(self._mem).cast("I")

    def rd32(self, reg_offset: int) -> int:
        return self._u32[(self._offset + reg_offset) >> 2]

    def wr32(self, reg_offset: int, value: int) -> None:
        self._u32[(self._offset + reg_offset) >> 2] = int(value) & 0xFFFFFFFF

    def close(self) -> None:
        try:
            self._u32.release()
            self._mem.close()
        finally:
            os.close(self._fd)


class EventPoller:
    """Pollt ein Hardware-Ereignis-Log, entpackt 32-Bit-Zeitstempel und drosselt Fehler-Logs."""

    def reset_time(self) -> None:
        """Neue Zeitbasis, wenn der HW-Zeitzaehler neu startet (evt_log haengt an soft_reset).

        Ohne diesen Aufruf haelt note_now() den Neustart fuer einen 32-Bit-Ueberlauf
        und alle folgenden t_us liegen ~42,9 s zu hoch.
        """
        with self._lock:
            self._ts_high = 0
            self._now_ext = None
            self._last_raw_ts = None
            self._last_t_us = None

    def reset_delta(self) -> None:
        """Setzt die Delta-Zeitbasis für nachfolgende Ereignisse zurück."""
        with self._lock:
            self._last_t_us = None

    def __init__(self, read_fn: Callable[[], int], tag: str = "evt", log_interval_s: float = 5.0) -> None:
        self._read_fn = read_fn
        self._lock = threading.Lock()
        self._tag = tag
        self._log_interval_s = float(log_interval_s)
        self._last_err_t = 0.0
        self._suppressed = 0
        self._ts_high = 0
        self._now_ext: Optional[int] = None
        self._last_raw_ts: Optional[int] = None
        self._last_t_us: Optional[float] = None
        self._stop_evt: Optional[threading.Event] = None
        self._thread: Optional[threading.Thread] = None

    def note_now(self, raw_now: int) -> int:
        """Aktualisiert den 32-Bit-Wrap-Zähler anhand der aktuellen Hardware-Zeit (REG_TIME_NOW)."""
        now32 = int(raw_now) & 0xFFFFFFFF
        if self._now_ext is None:
            self._now_ext = now32
        else:
            prev_now32 = self._now_ext & 0xFFFFFFFF
            if now32 < prev_now32:
                self._ts_high += (1 << 32)
            self._now_ext = self._ts_high + now32
        return self._now_ext

    def unwrap_us(self, raw_ts: int, tick_hz: float = 100_000_000.0) -> tuple[float, float]:
        ts32 = int(raw_ts) & 0xFFFFFFFF
        if self._now_ext is not None:
            now32 = self._now_ext & 0xFFFFFFFF
            age32 = (now32 - ts32) & 0xFFFFFFFF
            if age32 >= (1 << 31):
                age_signed = age32 - (1 << 32)
            else:
                age_signed = age32
            ev_ext = self._now_ext - age_signed
            t_us = (ev_ext * 1_000_000.0) / float(tick_hz)
        else:
            if self._last_raw_ts is not None and ts32 < self._last_raw_ts:
                self._ts_high += (1 << 32)
            self._last_raw_ts = ts32
            t_us = ((self._ts_high + ts32) * 1_000_000.0) / float(tick_hz)

        dt_us = 0.0 if self._last_t_us is None else max(0.0, t_us - self._last_t_us)
        self._last_t_us = t_us
        return t_us, dt_us

    def poll_once(self) -> Optional[int]:
        try:
            return self._read_fn()
        except Exception as exc:
            now = time.monotonic()
            if now - self._last_err_t >= self._log_interval_s:
                sup = f" ({self._suppressed} unterdrückt)" if self._suppressed else ""
                print(f"[{self._tag}] poll error{sup}: {exc}", file=sys.stderr)
                self._last_err_t = now
                self._suppressed = 0
            else:
                self._suppressed += 1
            return None

    def start(self, interval_s: float = 0.025) -> None:
        if self._thread is None:
            stop_evt = threading.Event()
            self._stop_evt = stop_evt
            self._thread = threading.Thread(
                target=self._loop,
                args=(stop_evt, float(interval_s)),
                name=f"{self._tag}-poller",
                daemon=True,
            )
            self._thread.start()

    def stop(self) -> None:
        if self._thread is not None:
            if self._stop_evt is not None:
                self._stop_evt.set()
            self._thread.join(timeout=1.0)
            self._thread = None
            self._stop_evt = None

    def _loop(self, stop_evt: threading.Event, interval_s: float) -> None:
        while not stop_evt.is_set():
            self.poll_once()
            stop_evt.wait(interval_s)
