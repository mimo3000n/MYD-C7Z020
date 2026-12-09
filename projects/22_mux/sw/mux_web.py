#!/usr/bin/env python3
"""Web backend fuer 22_mux (Grundbaustein-Vorlage) auf dem MYD-C7Z020-V2 (0x43C00000)."""

import argparse
import mmap
import os
import struct
import sys
import threading
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
for cand in (HERE / "common_py", HERE.parent.parent / "common" / "py"):
    if cand.is_dir() and str(cand) not in sys.path:
        sys.path.insert(0, str(cand))

from fpga_common import EventPoller, decode_evt_status  # noqa: E402
from web_base import (  # noqa: E402
    ReusableThreadingHTTPServer,
    build_status_payload,
    load_version_info as _base_load_version_info,
    make_handler,
)

AXI_BASE = 0x43C00000
AXI_SPAN = 0x10000
REG_CTRL, REG_INPUTS, REG_STATUS, REG_ERR_CNT = 0x00, 0x04, 0x08, 0x0C
REG_APPLIED, REG_LA_CFG, REG_VERSION, REG_BUILD_TS = 0x10, 0x14, 0x18, 0x1C
EVT_STATUS, EVT_TS, EVT_DATA, EVT_CTRL, TIME_NOW = 0x20, 0x24, 0x28, 0x2C, 0x30
REG_AUX, REG_AUTO_CNT, REG_SNAP = 0x34, 0x38, 0x3C
CLK_HZ = 100_000_000.0
MIN_HW_VERSION = 0x22000000

# --- Projektspezifisch: Bitfelder und Kernmodell (Mock, Tests, Dashboard) ---
IO_SPEC: dict[str, Any] = {
    "title": "Multiplexer: mux2 und mux4 in vier Schreibweisen",
    "inputs": [
        {"name": "d", "lsb": 0, "width": 4, "label": "d[3:0] (Daten)"},
        {"name": "sel", "lsb": 4, "width": 2, "label": "sel[1:0] (Auswahl)"},
    ],
    "outputs": [
        {"name": "mux2", "lsb": 0, "width": 1, "label": "mux2: sel[0] ? d1 : d0"},
        {"name": "tern", "lsb": 3, "width": 1, "label": "mux4 ? : verschachtelt"},
        {"name": "case", "lsb": 4, "width": 1, "label": "mux4 case"},
        {"name": "idx", "lsb": 5, "width": 1, "label": "mux4 d[sel]"},
        {"name": "gate", "lsb": 6, "width": 1, "label": "mux4 UND-ODER"},
    ],
    "cfg": [],
}


def core_model(x: int, cfg: int) -> tuple[int, int, int]:
    """Verhaltensmodell des Kerns: (y, err, aux) - muss zu rtl/mux_core.v passen."""
    d, sel = x & 0xF, (x >> 4) & 0x3
    m4 = (d >> sel) & 1                 # mux4: Bit sel von d
    m2 = (d >> (sel & 1)) & 1           # mux2: sel[0] waehlt d0/d1
    return m2 | (m4 << 3) | (m4 << 4) | (m4 << 5) | (m4 << 6), 0, 0
# -----------------------------------------------------------------------------


def pdep(val: int, mask: int) -> int:
    """Verteilt die unteren Bits von val der Reihe nach auf die gesetzten Bits von mask (wie RTL)."""
    out, k = 0, 0
    for i in range(16):
        if (mask >> i) & 1:
            out |= ((val >> k) & 1) << i
            k += 1
    return out


def pack_fields(fields: list[dict[str, Any]], data: dict[str, Any], cur: int) -> int:
    """Setzt benannte Bitfelder (aus IO_SPEC) in ein Wort; fehlende Felder bleiben."""
    for f in fields:
        if f["name"] in data:
            m = ((1 << f["width"]) - 1) << f["lsb"]
            cur = (cur & ~m) | ((int(data[f["name"]]) << f["lsb"]) & m)
    return cur


def unpack_fields(fields: list[dict[str, Any]], word: int) -> dict[str, int]:
    return {f["name"]: (word >> f["lsb"]) & ((1 << f["width"]) - 1) for f in fields}


def load_version_info(version_or_dir: Path | None = None) -> dict[str, Any]:
    target = version_or_dir if version_or_dir is not None else HERE
    if target.is_dir():
        cand = target / "VERSION"
        target = cand if cand.is_file() else target.parent / "VERSION"
    return _base_load_version_info(target)


class CoreBackend:
    def __init__(self, mock: bool = False, addr: int = AXI_BASE) -> None:
        self.mock = mock
        self._io_lock = threading.Lock()
        self._evt_lock = threading.Lock()
        self._events: list[dict[str, Any]] = []
        self._next_id = 1
        self._closed = False
        self._evt_overflow = 0
        self._evt_dropped = 0
        self._mem: mmap.mmap | None = None
        self._fd: int | None = None
        # Mock-Zustand (Registerbild wie RTL)
        self._m = {"ctrl": 0, "inputs": 0, "cfg": 0, "auto": 0, "err": 0, "seq": 0,
                   "ticks": 10_000_000, "pre": 0, "x": 0, "y": core_model(0, 0)[0]}
        self._mock_version = int(load_version_info(HERE)["hw_version_expected_int"])
        if not mock:
            fd = os.open("/dev/mem", os.O_RDWR | os.O_SYNC)
            try:
                self._fd = fd
                self._mem = mmap.mmap(fd, AXI_SPAN, mmap.MAP_SHARED,
                                      mmap.PROT_READ | mmap.PROT_WRITE, offset=addr)
            except Exception:
                os.close(fd)
                raise
        self._poller = EventPoller(self._poll_hw_once, tag="mux", log_interval_s=5.0)
        self._poller.start(0.025)

    # ---- Mock: Zeit laeuft je Lesezugriff 25 ms weiter ----------------------
    def _mock_step(self, n: int) -> None:
        m = self._m
        m["auto"] = (m["auto"] + n) & 0xFFFFFFFF
        self._mock_apply()

    def _mock_apply(self) -> None:
        m = self._m
        mask, x_in = m["inputs"] >> 16, m["inputs"] & 0xFFFF
        x = (x_in & ~mask & 0xFFFF) | pdep(m["auto"], mask)
        y, err, _aux = core_model(x, m["cfg"])
        running = m["ctrl"] & 1
        if y != m["y"] and not running:
            m["x"], m["y"] = x, y
            self._push_event(m["ticks"], y)
        m["x"], m["y"] = x, y
        if err:
            m["err"] = (m["err"] + 1) & 0xFFFFFFFF

    def _mock_rd(self, off: int) -> int:
        m = self._m
        m["ticks"] = (m["ticks"] + 2_500_000) & 0xFFFFFFFF
        if m["ctrl"] & 1:
            div = (m["ctrl"] >> 12) & 0x1F
            m["pre"] += 2_500_000
            n, m["pre"] = m["pre"] >> div, m["pre"] & ((1 << div) - 1)
            self._mock_step(n)
        regs = {
            REG_CTRL: m["ctrl"], REG_INPUTS: m["inputs"],
            REG_STATUS: ((m["seq"] & 0xFFFF) << 16) | m["y"], REG_ERR_CNT: m["err"],
            REG_APPLIED: ((m["auto"] & 0xFFFF) << 16) | m["x"], REG_LA_CFG: m["cfg"],
            REG_VERSION: self._mock_version, REG_BUILD_TS: 0x0E34C826,
            TIME_NOW: m["ticks"], REG_AUX: core_model(m["x"], m["cfg"])[2], REG_AUTO_CNT: m["auto"],
            REG_SNAP: (m["x"] << 16) | m["y"],
        }
        return regs.get(off, 0)

    def _mock_wr(self, off: int, val: int) -> None:
        m = self._m
        if off == REG_CTRL:
            if val & 0x40:     # soft_reset
                m.update(ctrl=0, inputs=0, cfg=0, auto=0, err=0, pre=0, ticks=0)
                self._mock_apply()
                return
            m["ctrl"] = val & 0x1F001
            if val & 0x80:
                m["auto"], m["err"] = 0, 0
            if val & 0x100:
                m["auto"] = (m["auto"] + 1) & 0xFFFFFFFF
            self._mock_apply()
        elif off == REG_INPUTS:
            m["inputs"] = val
            self._mock_apply()
        elif off == REG_LA_CFG:
            m["cfg"] = val & 0xFF
            self._mock_apply()
        elif off == EVT_CTRL and val & 0x02:
            with self._evt_lock:
                self._events.clear()

    # ---- Registerzugriff ------------------------------------------------------
    def _rd32(self, off: int) -> int:
        with self._io_lock:
            if self.mock:
                return self._mock_rd(off)
            assert self._mem is not None
            return struct.unpack("<I", self._mem[off:off + 4])[0]

    def _wr32(self, off: int, value: int) -> None:
        with self._io_lock:
            if self.mock:
                self._mock_wr(off, value & 0xFFFFFFFF)
                return
            assert self._mem is not None
            self._mem[off:off + 4] = struct.pack("<I", value & 0xFFFFFFFF)

    # ---- Events ---------------------------------------------------------------
    def _push_event(self, raw_ticks: int, status_16: int, seq: int | None = None) -> None:
        if seq is None:
            self._m["seq"] = (self._m["seq"] + 1) & 0xFFFF
            seq = self._m["seq"]
        t_us, dt_us = self._poller.unwrap_us(raw_ticks & 0xFFFFFFFF, tick_hz=CLK_HZ)
        ev = {"seq": seq, "raw_ticks": raw_ticks & 0xFFFFFFFF, "t_us": t_us, "dt_us": dt_us,
              "status_16": status_16, **unpack_fields(IO_SPEC["outputs"], status_16)}
        with self._evt_lock:
            ev["id"] = self._next_id
            self._next_id += 1
            self._events.append(ev)
            if len(self._events) > 2000:
                del self._events[: len(self._events) - 2000]

    def drain_hw_fifo(self) -> int:
        if self.mock or self._rd32(REG_VERSION) < MIN_HW_VERSION:
            return 0
        n = 0
        for _ in range(128):
            occ, self._evt_overflow, self._evt_dropped = decode_evt_status(self._rd32(EVT_STATUS))
            if occ == 0:
                break
            raw_ts, raw_data = self._rd32(EVT_TS), self._rd32(EVT_DATA)
            self._wr32(EVT_CTRL, 0x01)
            self._push_event(raw_ts, raw_data & 0xFFFF, (raw_data >> 16) & 0xFFFF)
            n += 1
        return n

    def _poll_hw_once(self) -> None:
        if not self._closed and not self.mock:
            self.drain_hw_fifo()

    def events_payload(self, since_id: int = 0, limit: int = 200) -> dict[str, Any]:
        if not self.mock:
            self.drain_hw_fifo()
        with self._evt_lock:
            evs = [e for e in self._events if e["id"] > since_id][-limit:]
        return {"events": evs, "overflow": self._evt_overflow, "dropped": self._evt_dropped}

    # ---- API ------------------------------------------------------------------
    def get_status(self) -> dict[str, Any]:
        if not self.mock:
            self.drain_hw_fifo()
        ctrl, inputs = self._rd32(REG_CTRL), self._rd32(REG_INPUTS)
        status, snap = self._rd32(REG_STATUS), self._rd32(REG_SNAP)
        cfg, ticks = self._rd32(REG_LA_CFG), self._rd32(TIME_NOW)
        self._poller.note_now(ticks)
        x, y = snap >> 16, snap & 0xFFFF   # ein Zugriff: x und y gehoeren zusammen
        return build_status_payload(
            ver_info=load_version_info(HERE),
            hw_ver_raw=self._rd32(REG_VERSION),
            build_ts_raw=self._rd32(REG_BUILD_TS),
            extra={
                "mock": self.mock, "spec": IO_SPEC,
                "run": ctrl & 1, "div": (ctrl >> 12) & 0x1F,
                "x_in": inputs & 0xFFFF, "mask": inputs >> 16, "x": x, "y": y,
                "in": unpack_fields(IO_SPEC["inputs"], x),
                "out": unpack_fields(IO_SPEC["outputs"], y),
                "cfg": cfg & 0xFF, "cfg_fields": unpack_fields(IO_SPEC["cfg"], cfg),
                "err_cnt": self._rd32(REG_ERR_CNT), "aux": self._rd32(REG_AUX),
                "auto_cnt": self._rd32(REG_AUTO_CNT), "event_seq": status >> 16,
                "ticks_now": ticks, "event_count": len(self._events),
                "evt_overflow": self._evt_overflow, "evt_dropped": self._evt_dropped,
            },
        )

    def set_ctrl(self, data: dict[str, Any]) -> dict[str, Any]:
        cur = self._rd32(REG_CTRL)
        run = 1 if int(data.get("run", cur & 1)) else 0
        div = int(data.get("div", (cur >> 12) & 0x1F))
        if not 0 <= div <= 31:
            raise ValueError("div 0..31")
        if data.get("clear_events"):
            self._wr32(EVT_CTRL, 0x02)
            with self._evt_lock:
                self._events.clear()
            self._evt_overflow = self._evt_dropped = 0
            self._poller.reset_delta()
        word = (run | (0x40 if data.get("soft_reset") else 0) | (0x80 if data.get("clear_cnt") else 0)
                | (0x100 if data.get("step") else 0) | (div << 12))
        self._wr32(REG_CTRL, word)
        if data.get("soft_reset"):
            self._poller.reset_time()
        return self.get_status()

    def set_inputs(self, data: dict[str, Any]) -> dict[str, Any]:
        """{"x": int, "mask": int} roh oder benannte Felder aus IO_SPEC["inputs"]."""
        cur = self._rd32(REG_INPUTS)
        x_in = pack_fields(IO_SPEC["inputs"], data, int(data.get("x", cur & 0xFFFF)))
        mask = int(data.get("mask", cur >> 16))
        if not (0 <= x_in <= 0xFFFF and 0 <= mask <= 0xFFFF):
            raise ValueError("x/mask 16 Bit")
        self._wr32(REG_INPUTS, (mask << 16) | x_in)
        return self.get_status()

    def set_cfg(self, data: dict[str, Any]) -> dict[str, Any]:
        cur = self._rd32(REG_LA_CFG) & 0xFF
        cfg = pack_fields(IO_SPEC["cfg"], data, int(data.get("cfg", cur)))
        if not 0 <= cfg <= 0xFF:
            raise ValueError("cfg 8 Bit")
        self._wr32(REG_LA_CFG, cfg)
        return self.get_status()

    def close(self) -> None:
        self._closed = True
        self._poller.stop()
        with self._io_lock:
            if self._mem is not None:
                self._mem.close()
                self._mem = None
            if self._fd is not None:
                os.close(self._fd)
                self._fd = None


def make_app_handler(backend: CoreBackend) -> Any:
    ver_path = HERE / "VERSION" if (HERE / "VERSION").is_file() else HERE.parent / "VERSION"
    return make_handler(
        HERE / "web_ui", ver_path, backend.get_status,
        events_fn=lambda since_id, limit: backend.events_payload(since_id=since_id, limit=limit),
        post_handlers={"/api/ctrl": backend.set_ctrl, "/api/inputs": backend.set_inputs,
                       "/api/cfg": backend.set_cfg},
    )


def main() -> None:
    parser = argparse.ArgumentParser(description="22_mux web server")
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=8080)
    parser.add_argument("--addr", type=lambda v: int(v, 0), default=AXI_BASE)
    parser.add_argument("--mock", action="store_true")
    args = parser.parse_args()
    backend = CoreBackend(mock=args.mock, addr=args.addr)
    server = ReusableThreadingHTTPServer((args.host, args.port), make_app_handler(backend))
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
        backend.close()


if __name__ == "__main__":
    main()
