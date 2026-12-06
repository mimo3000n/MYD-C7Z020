#!/usr/bin/env python3
"""Web backend for 18_d_flipflop on MYD-C7Z020-V2 (0x43C00000)."""

import argparse
import mmap
import os
import struct
import sys
import threading
import time
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
for cand in (HERE / "common_py", HERE.parent.parent / "common" / "py"):
    if cand.is_dir() and str(cand) not in sys.path:
        sys.path.insert(0, str(cand))

from fpga_common import EVT_STATUS_OVF_BIT, EventPoller, decode_evt_status, decode_usr_access_ts  # noqa: E402
from web_base import (  # noqa: E402
    ReusableThreadingHTTPServer,
    build_status_payload,
    load_version_info as _base_load_version_info,
    make_handler,
)

AXI_BASE = 0x43C00000
AXI_SPAN = 0x10000

REG_CTRL = 0x00
REG_INPUTS = 0x04
REG_STATUS = 0x08
REG_VIOL_CNT = 0x0C
REG_CDC_CNT = 0x10
REG_CHANGE_CNT = 0x14
REG_VERSION = 0x18
REG_BUILD_TS = 0x1C
EVT_STATUS = 0x20
EVT_TS = 0x24
EVT_DATA = 0x28
EVT_CTRL = 0x2C
TIME_NOW = 0x30
REG_STIM = 0x34
REG_STIM_RES = 0x38
MIN_STIM_HW = 0x18020000
MIN_TGL_HW = 0x18030000   # STATUS[9]/[10]: viol_tgl / cdc_tgl
MIN_EVTSTAT_HW = 0x18040000   # EVT_STATUS im common-Layout (overflow Bit 15 statt 8)

CLK_HZ = 100_000_000.0
MIN_HW_VERSION = 0x18000000


def stim_model(offset: int, d: int, mode: int, ce_en: int, su: int, ho: int,
               policy: int, q_old: int, rst: int = 0) -> dict[str, int]:
    """Verhalten des Stimulus-Generators wie im RTL (fuer --mock und Tests)."""
    if mode == 0:                                   # Latch: am Ende CLK=1, transparent
        return {"setup": 0, "hold": 0, "q": d}
    if mode in (2, 3) and rst:                      # synchroner/asynchroner Reset
        return {"setup": 0, "hold": 0, "q": 0}
    if mode in (2, 3) and not ce_en:                # Flanke nicht aktiv
        return {"setup": 0, "hold": 0, "q": q_old}
    setup = 1 if (su > 0 and -su < offset <= 0) else 0
    hold = 1 if (not setup and ho > 0 and 1 <= offset <= ho) else 0
    vval = {1: 0, 2: 1, 3: 0}.get(policy)
    if setup:
        q = q_old if vval is None else vval
    elif hold:
        q = (1 - d) if vval is None else vval
    elif mode == 1:                                 # Master schliesst an der Flanke
        q = d if offset < 0 else 1 - d
    else:
        q = d if offset <= 0 else 1 - d
    return {"setup": setup, "hold": hold, "q": q}


def load_version_info(version_or_dir: Path | None = None) -> dict[str, Any]:
    target = version_or_dir if version_or_dir is not None else HERE
    if target.is_dir():
        cand = target / "VERSION"
        ver_file = cand if cand.is_file() else target.parent / "VERSION"
    else:
        ver_file = target
    return _base_load_version_info(ver_file)


class DFlipFlopBackend:
    def __init__(self, mock: bool = False, addr: int = AXI_BASE) -> None:
        self.mock = mock
        self.addr = addr
        self._io_lock = threading.Lock()
        self._evt_lock = threading.Lock()
        self._events: list[dict[str, Any]] = []
        self._next_id = 1
        self._closed = False

        self._mem: mmap.mmap | None = None
        self._fd: int | None = None

        self._mock_ctrl = 0x0020  # ce_en=1, mode=0, viol_policy=0
        self._mock_inputs = 0x0000
        self._mock_viol_cnt = 0
        self._mock_cdc_cnt = 0
        self._mock_change_cnt = 0
        self._mock_seq = 0
        self._mock_ticks = 10_000_000
        self._mock_version = int(load_version_info(HERE)["hw_version_expected_int"])  # folgt VERSION
        self._mock_build_ts = 0x0E34C826
        self._mock_stim = 0
        self._mock_stim_res = 0
        self._mock_lfsr = 0xACE1   # wie RTL: Policy 3 liefert im Mock ein Pseudozufallsbit
        self._mock_viol_tgl = 0
        self._mock_cdc_tgl = 0
        self._evt_tgl_prev: int | None = 0 if self.mock else None
        self._evt_overflow = 0
        self._evt_dropped = 0

        if not self.mock:
            fd = os.open("/dev/mem", os.O_RDWR | os.O_SYNC)
            try:
                self._fd = fd
                self._mem = mmap.mmap(
                    fd,
                    AXI_SPAN,
                    mmap.MAP_SHARED,
                    mmap.PROT_READ | mmap.PROT_WRITE,
                    offset=self.addr,
                )
            except Exception:
                os.close(fd)
                raise

        if not self.mock and self._rd32(REG_VERSION) >= MIN_TGL_HW:
            self._evt_tgl_prev = (self._rd32(REG_STATUS) >> 9) & 0x03
        self._poller = EventPoller(self._poll_hw_once, tag="dff18", log_interval_s=5.0)
        self._poller.start(0.025)

    def _rd32(self, offset: int) -> int:
        with self._io_lock:
            if self.mock:
                self._mock_ticks += 2_500_000
                if offset == REG_CTRL:
                    return self._mock_ctrl
                if offset == REG_INPUTS:
                    return self._mock_inputs
                if offset == REG_STATUS:
                    status_16 = self._compute_mock_status_16()
                    return ((self._mock_seq & 0xFFFF) << 16) | status_16
                if offset == REG_VIOL_CNT:
                    return self._mock_viol_cnt & 0xFFFFFFFF
                if offset == REG_CDC_CNT:
                    return self._mock_cdc_cnt & 0xFFFFFFFF
                if offset == REG_CHANGE_CNT:
                    return self._mock_change_cnt & 0xFFFFFFFF
                if offset == REG_VERSION:
                    return self._mock_version
                if offset == REG_BUILD_TS:
                    return self._mock_build_ts
                if offset == EVT_STATUS:
                    return 0
                if offset == EVT_TS:
                    return 0
                if offset == EVT_DATA:
                    return 0
                if offset == REG_STIM:
                    return self._mock_stim
                if offset == REG_STIM_RES:
                    return self._mock_stim_res
                if offset == TIME_NOW:
                    return self._mock_ticks & 0xFFFFFFFF
                return 0

            assert self._mem is not None
            raw = self._mem[offset : offset + 4]
            return struct.unpack("<I", raw)[0]

    def _wr32(self, offset: int, value: int) -> None:
        with self._io_lock:
            val = value & 0xFFFFFFFF
            if self.mock:
                if offset == REG_CTRL:
                    w1p_clear = val & 0x0080
                    w1p_rst = val & 0x0040
                    w1p_bounce = val & 0x0200
                    self._mock_ctrl = (val & 0x003F) | (0x0002 if w1p_bounce else 0)
                    if w1p_clear:
                        self._mock_viol_cnt = 0
                        self._mock_cdc_cnt = 0
                        self._mock_change_cnt = 0
                    if w1p_rst:
                        self._mock_inputs = 0
                        self._mock_ctrl = 0x0020
                        self._mock_ticks = 0    # wie HW: soft_reset setzt den evt_log-Zeitzaehler zurueck
                    if w1p_bounce:
                        self._mock_change_cnt = (self._mock_change_cnt + 2) & 0xFFFFFFFF
                        self._push_mock_event(self._mock_ticks)
                elif offset == REG_INPUTS:
                    prev = self._mock_inputs
                    self._mock_inputs = val & 0x0FFF
                    if self._mock_inputs != prev:
                        self._mock_cdc_cnt = (self._mock_cdc_cnt + 1) & 0xFFFFFFFF
                        self._mock_cdc_tgl ^= 1
                        mode = self._mock_ctrl & 0x03
                        if mode == 0 and ((self._mock_inputs & 0x02) != 0):
                            self._mock_change_cnt = (self._mock_change_cnt + 1) & 0xFFFFFFFF
                        elif mode in (2, 3):
                            self._mock_change_cnt = (self._mock_change_cnt + 1) & 0xFFFFFFFF
                        setup_w = (self._mock_inputs >> 4) & 0x0F
                        hold_w = (self._mock_inputs >> 8) & 0x0F
                        if (setup_w > 0 or hold_w > 0) and ((self._mock_ctrl >> 2) & 0x03) != 0:
                            self._mock_viol_cnt = (self._mock_viol_cnt + 1) & 0xFFFFFFFF
                            self._mock_viol_tgl ^= 1
                        self._push_mock_event(self._mock_ticks)
                elif offset == REG_STIM:
                    self._mock_stim_write(val)
                elif offset == EVT_CTRL:
                    if val & 0x02:
                        with self._evt_lock:
                            self._events.clear()
                return

            assert self._mem is not None
            self._mem[offset : offset + 4] = struct.pack("<I", val)

    def _compute_mock_status_16(self) -> int:
        mode = self._mock_ctrl & 0x03
        d_in = self._mock_inputs & 0x01
        en_in = (self._mock_inputs >> 1) & 0x01
        master_q = d_in if en_in == 0 else ((self._mock_change_cnt >> 1) & 0x01)
        slave_q = master_q if en_in == 1 else (self._mock_change_cnt & 0x01)
        q = (d_in if en_in else (self._mock_change_cnt & 0x01)) if mode == 0 else slave_q
        q_n = 0 if q else 1
        changed = 1 if (self._mock_change_cnt & 0x01) else 0
        viol_flag = 1 if self._mock_viol_cnt > 0 else 0
        cdc_flag = 1 if self._mock_cdc_cnt > 0 else 0
        return (
            (q & 0x01)
            | ((q_n & 0x01) << 1)
            | ((mode & 0x03) << 2)
            | ((master_q & 0x01) << 4)
            | ((slave_q & 0x01) << 5)
            | ((changed & 0x01) << 6)
            | ((viol_flag & 0x01) << 7)
            | ((cdc_flag & 0x01) << 8)
            | ((self._mock_viol_tgl & 0x01) << 9)
            | ((self._mock_cdc_tgl & 0x01) << 10)
        )

    def _evt_hits(self, status_16: int, tgl_hw: bool) -> tuple[int, int]:
        """Hat DIESES Event eine Verletzung/CDC-Aenderung? (unter _evt_lock aufrufen)

        Ab HW 0x18030000 kippen STATUS[9]/[10] bei jeder Verletzung bzw. jedem d_in-Wechsel;
        ein Event zaehlt, wenn sein Bit vom vorherigen Event abweicht. Aeltere HW: sticky Flags.
        """
        if not tgl_hw:
            return (status_16 >> 7) & 0x01, (status_16 >> 8) & 0x01
        tgl = (status_16 >> 9) & 0x03
        prev, self._evt_tgl_prev = self._evt_tgl_prev, tgl
        if prev is None:
            return 0, 0
        diff = tgl ^ prev
        return diff & 0x01, (diff >> 1) & 0x01

    def _push_mock_event(self, ticks: int) -> None:
        self._mock_seq = (self._mock_seq + 1) & 0xFFFF
        status_16 = self._compute_mock_status_16()
        raw_ticks = ticks & 0xFFFFFFFF
        t_us, dt_us = self._poller.unwrap_us(raw_ticks, tick_hz=CLK_HZ)
        with self._evt_lock:
            viol_hit, cdc_hit = self._evt_hits(status_16, True)
            ev = {
                "id": self._next_id,
                "seq": self._mock_seq,
                "raw_ticks": raw_ticks,
                "t_us": t_us,
                "dt_us": dt_us,
                "status_16": status_16,
                "q": status_16 & 0x01,
                "q_n": (status_16 >> 1) & 0x01,
                "mode": (status_16 >> 2) & 0x03,
                "master_q": (status_16 >> 4) & 0x01,
                "slave_q": (status_16 >> 5) & 0x01,
                "viol_flag": (status_16 >> 7) & 0x01,
                "cdc_flag": (status_16 >> 8) & 0x01,
                "viol_hit": viol_hit,
                "cdc_hit": cdc_hit,
            }
            self._next_id += 1
            self._events.append(ev)
            if len(self._events) > 2000:
                del self._events[: len(self._events) - 2000]

    def _note_evt_status(self, st: int, hw_ver: int) -> int:
        """EVT_STATUS dekodieren, overflow/dropped merken, Fuellstand zurueckgeben."""
        ovf_bit = EVT_STATUS_OVF_BIT if hw_ver >= MIN_EVTSTAT_HW else 8
        occ, self._evt_overflow, self._evt_dropped = decode_evt_status(st, ovf_bit)
        return occ

    def drain_hw_fifo(self) -> int:
        if self.mock:
            return 0
        hw_ver = self._rd32(REG_VERSION)
        if hw_ver < MIN_HW_VERSION:
            return 0
        drained = 0
        for _ in range(128):
            occ = self._note_evt_status(self._rd32(EVT_STATUS), hw_ver)
            if occ == 0:
                break
            raw_ts = self._rd32(EVT_TS)
            raw_data = self._rd32(EVT_DATA)
            self._wr32(EVT_CTRL, 0x01)
            t_us, dt_us = self._poller.unwrap_us(raw_ts, tick_hz=CLK_HZ)
            status_16 = raw_data & 0xFFFF
            seq = (raw_data >> 16) & 0xFFFF
            with self._evt_lock:
                viol_hit, cdc_hit = self._evt_hits(status_16, hw_ver >= MIN_TGL_HW)
                self._events.append(
                    {
                        "id": self._next_id,
                        "seq": seq,
                        "raw_ticks": raw_ts,
                        "raw_data": raw_data,
                        "t_us": t_us,
                        "dt_us": dt_us,
                        "status_16": status_16,
                        "q": status_16 & 0x01,
                        "q_n": (status_16 >> 1) & 0x01,
                        "mode": (status_16 >> 2) & 0x03,
                        "master_q": (status_16 >> 4) & 0x01,
                        "slave_q": (status_16 >> 5) & 0x01,
                        "viol_flag": (status_16 >> 7) & 0x01,
                        "cdc_flag": (status_16 >> 8) & 0x01,
                        "viol_hit": viol_hit,
                        "cdc_hit": cdc_hit,
                    }
                )
                self._next_id += 1
                if len(self._events) > 2000:
                    del self._events[: len(self._events) - 2000]
            drained += 1
        return drained

    def _poll_hw_once(self) -> None:
        if self._closed or self.mock:
            return
        self.drain_hw_fifo()

    def get_status(self) -> dict[str, Any]:
        if not self.mock:
            self.drain_hw_fifo()
        ctrl = self._rd32(REG_CTRL)
        inputs = self._rd32(REG_INPUTS)
        status = self._rd32(REG_STATUS)
        viol_cnt = self._rd32(REG_VIOL_CNT)
        cdc_cnt = self._rd32(REG_CDC_CNT)
        change_cnt = self._rd32(REG_CHANGE_CNT)
        hw_ver = self._rd32(REG_VERSION)
        build_ts_raw = self._rd32(REG_BUILD_TS)
        ticks_now = self._rd32(TIME_NOW)
        self._poller.note_now(ticks_now)

        status_16 = status & 0xFFFF
        seq = (status >> 16) & 0xFFFF
        ver_info = load_version_info(HERE)
        payload = build_status_payload(
            ver_info=ver_info,
            hw_ver_raw=hw_ver,
            build_ts_raw=build_ts_raw,
            extra={
                "mock": self.mock,
                "mode": ctrl & 0x03,
                "viol_policy": (ctrl >> 2) & 0x03,
                "async_rst_sel": (ctrl >> 4) & 0x01,
                "ce_en": (ctrl >> 5) & 0x01,
                "d_in": inputs & 0x01,
                "en_in": (inputs >> 1) & 0x01,
                "rst_in": (inputs >> 2) & 0x01,
                "bounce_target": (inputs >> 3) & 0x01,
                "setup_win": (inputs >> 4) & 0x0F,
                "hold_win": (inputs >> 8) & 0x0F,
                "q": status_16 & 0x01,
                "q_n": (status_16 >> 1) & 0x01,
                "master_q": (status_16 >> 4) & 0x01,
                "slave_q": (status_16 >> 5) & 0x01,
                "changed": (status_16 >> 6) & 0x01,
                "viol_flag": (status_16 >> 7) & 0x01,
                "cdc_flag": (status_16 >> 8) & 0x01,
                "event_seq": seq,
                "viol_cnt": viol_cnt,
                "cdc_cnt": cdc_cnt,
                "change_cnt": change_cnt,
                "ticks_now": ticks_now,
                "event_count": len(self._events),
                "evt_overflow": self._evt_overflow,
                "evt_dropped": self._evt_dropped,
            },
        )
        return payload

    def _mock_stim_write(self, val: int) -> None:
        self._mock_stim = val & 0x1FF
        if not (val & 0x200):
            return
        off = val & 0xFF
        off = off - 256 if off & 0x80 else off
        ctrl, inp = self._mock_ctrl, self._mock_inputs
        r = stim_model(off, (val >> 8) & 1, ctrl & 3, (ctrl >> 5) & 1,
                       (inp >> 4) & 0xF, (inp >> 8) & 0xF, (ctrl >> 2) & 3,
                       self._compute_mock_status_16() & 1, (inp >> 2) & 1)
        if (r["setup"] or r["hold"]) and ((ctrl >> 2) & 3) == 3:
            for _ in range(7):   # LFSR (x^16+x^14+x^13+x^11+1) weiterdrehen, wie zwischen zwei AXI-Zugriffen
                fb = ((self._mock_lfsr >> 15) ^ (self._mock_lfsr >> 13) ^ (self._mock_lfsr >> 12) ^ (self._mock_lfsr >> 10)) & 1
                self._mock_lfsr = ((self._mock_lfsr << 1) | fb) & 0xFFFF
            r["q"] = self._mock_lfsr & 1
        if r["setup"] or r["hold"]:
            self._mock_viol_cnt = (self._mock_viol_cnt + 1) & 0xFFFFFFFF
            self._mock_viol_tgl ^= 1
        self._mock_stim_res = ((off & 0xFF) << 8) | (r["q"] << 4) | (r["hold"] << 3) | (r["setup"] << 2) | 1

    def stim(self, data: dict[str, Any]) -> dict[str, Any]:
        """Ein Stimulus: D wechselt offset Takte gegen die Flanke (negativ = vorher)."""
        if self._rd32(REG_VERSION) < MIN_STIM_HW:
            raise RuntimeError("Stimulus braucht HW >= 0x18020000")
        off = max(-128, min(127, int(data.get("offset", 0))))
        d = 1 if int(data.get("d", 1)) else 0
        self._wr32(REG_STIM, (off & 0xFF) | (d << 8) | (1 << 9))
        for _ in range(5000):
            r = self._rd32(REG_STIM_RES)
            if (r & 1) and not (r & 2):
                break
        else:
            raise RuntimeError("Stimulus: Timeout")
        return {"offset": off, "d": d, "setup": (r >> 2) & 1, "hold": (r >> 3) & 1, "q": (r >> 4) & 1}

    def sweep(self, data: dict[str, Any]) -> dict[str, Any]:
        """Stimulus fuer jeden Offset von 'from' bis 'to' (max. -64..+64), je Offset 'repeat'-mal (1..64).

        Pro Offset: setup/hold/q des letzten Laufs (wie bisher) plus Statistik n, q1, su_n, ho_n.
        Mit Policy 3 (LFSR) zeigt q1/n, wie oft Q nach einer Verletzung zufaellig 1 wurde.
        """
        lo = max(-64, int(data.get("from", -16)))
        hi = min(64, int(data.get("to", 16)))
        d = 1 if int(data.get("d", 1)) else 0
        rep_n = max(1, min(64, int(data.get("repeat", 1))))
        if lo > hi:
            raise ValueError("from > to")
        if (hi - lo + 1) * rep_n > 4096:
            raise ValueError("Sweep zu gross: (to - from + 1) * repeat > 4096")
        results = []
        for o in range(lo, hi + 1):
            runs = [self.stim({"offset": o, "d": d}) for _ in range(rep_n)]
            r = dict(runs[-1])
            r.update({"n": rep_n, "q1": sum(x["q"] for x in runs),
                      "su_n": sum(x["setup"] for x in runs), "ho_n": sum(x["hold"] for x in runs)})
            results.append(r)
        ctrl, inp = self._rd32(REG_CTRL), self._rd32(REG_INPUTS)
        return {"mode": ctrl & 3, "ce_en": (ctrl >> 5) & 1, "viol_policy": (ctrl >> 2) & 3,
                "setup_win": (inp >> 4) & 0xF, "hold_win": (inp >> 8) & 0xF, "d": d,
                "repeat": rep_n, "results": results}

    def events_payload(self, since_id: int = 0, limit: int = 200) -> dict[str, Any]:
        """Antwort fuer /api/events: Events plus overflow/dropped aus EVT_STATUS."""
        evs = self.get_events(since_id=since_id, limit=limit)
        return {"events": evs, "overflow": self._evt_overflow, "dropped": self._evt_dropped}

    def get_events(self, since_id: int = 0, limit: int = 200) -> list[dict[str, Any]]:
        if not self.mock:
            self.drain_hw_fifo()
        with self._evt_lock:
            items = [ev for ev in self._events if ev["id"] > since_id]
            return items[-limit:] if limit > 0 else items

    def set_ctrl(self, data: dict[str, Any]) -> dict[str, Any]:
        cur = self._rd32(REG_CTRL)
        mode = int(data.get("mode", cur & 0x03)) & 0x03
        viol_policy = int(data.get("viol_policy", (cur >> 2) & 0x03)) & 0x03
        async_rst_sel = 1 if int(data.get("async_rst_sel", (cur >> 4) & 0x01)) else 0
        ce_en = 1 if int(data.get("ce_en", (cur >> 5) & 0x01)) else 0
        soft_reset = 1 if data.get("soft_reset") else 0
        clear_cnt = 1 if data.get("clear_cnt") else 0
        step_clk = 1 if data.get("step_clk") else 0
        bounce_trig = 1 if data.get("bounce_trig") else 0

        if data.get("clear_events"):
            self._wr32(EVT_CTRL, 0x02)
            with self._evt_lock:
                self._events.clear()
                self._evt_overflow = 0
                self._evt_dropped = 0
            self._poller.reset_delta()

        word = (
            mode
            | (viol_policy << 2)
            | (async_rst_sel << 4)
            | (ce_en << 5)
            | (soft_reset << 6)
            | (clear_cnt << 7)
            | (step_clk << 8)
            | (bounce_trig << 9)
        )
        self._wr32(REG_CTRL, word)
        if soft_reset and hasattr(self._poller, "reset_time"):
            self._poller.reset_time()      # soft_reset startet den evt_log-Zeitzaehler bei 0
        return self.get_status()

    def set_inputs(self, data: dict[str, Any]) -> dict[str, Any]:
        cur = self._rd32(REG_INPUTS)
        d_in = 1 if int(data.get("d_in", cur & 0x01)) else 0
        en_in = 1 if int(data.get("en_in", (cur >> 1) & 0x01)) else 0
        rst_in = 1 if int(data.get("rst_in", (cur >> 2) & 0x01)) else 0
        bounce_target = 1 if int(data.get("bounce_target", (cur >> 3) & 0x01)) else 0
        setup_win = int(data.get("setup_win", (cur >> 4) & 0x0F)) & 0x0F
        hold_win = int(data.get("hold_win", (cur >> 8) & 0x0F)) & 0x0F

        word = (
            d_in
            | (en_in << 1)
            | (rst_in << 2)
            | (bounce_target << 3)
            | (setup_win << 4)
            | (hold_win << 8)
        )
        self._wr32(REG_INPUTS, word)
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


def main() -> None:
    parser = argparse.ArgumentParser(description="18_d_flipflop web server")
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=8080)
    parser.add_argument("--addr", type=lambda x: int(x, 0), default=AXI_BASE)
    parser.add_argument("--mock", action="store_true")
    args = parser.parse_args()

    backend = DFlipFlopBackend(mock=args.mock, addr=args.addr)
    web_dir = HERE / "web_ui"
    ver_path = HERE / "VERSION" if (HERE / "VERSION").is_file() else HERE.parent / "VERSION"

    def _events_fn(since_id: int, limit: int) -> dict[str, Any]:
        return backend.events_payload(since_id=since_id, limit=limit)

    handler = make_handler(
        web_dir,
        ver_path,
        backend.get_status,
        events_fn=_events_fn,
        post_handlers={
            "/api/ctrl": backend.set_ctrl,
            "/api/inputs": backend.set_inputs,
            "/api/stim": backend.stim,
            "/api/sweep": backend.sweep,
        },
    )
    server = ReusableThreadingHTTPServer((args.host, args.port), handler)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
        backend.close()


if __name__ == "__main__":
    main()
