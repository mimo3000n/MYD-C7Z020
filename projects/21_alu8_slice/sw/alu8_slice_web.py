#!/usr/bin/env python3
"""Web backend for 21_alu8_slice on MYD-C7Z020-V2 (0x43C00000).

Registerkarte (Stufe 1): siehe rtl/axi_alu8_slice.v. Modell und BIST-Vorhersage: alu_model.py.
"""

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
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import alu_model as am  # noqa: E402
from fpga_common import EVT_STATUS_OVF_BIT, EventPoller, decode_evt_status  # noqa: E402
from web_base import (  # noqa: E402
    ReusableThreadingHTTPServer,
    build_status_payload,
    load_version_info as _base_load_version_info,
    make_handler,
)

AXI_BASE = 0x43C00000
AXI_SPAN = 0x10000

REG_CTRL = 0x00
REG_OPERANDS = 0x04
REG_RESULT = 0x08
REG_FLAGS = 0x0C
REG_STATUS = 0x10
REG_ST_STATUS = 0x14
REG_VERSION = 0x18
REG_BUILD_TS = 0x1C
EVT_STATUS = 0x20
EVT_TS = 0x24
EVT_DATA = 0x28
EVT_CTRL = 0x2C
TIME_NOW = 0x30
REG_ST_ERR = 0x34
REG_ST_FIRST_IN = 0x38
REG_ST_FIRST_OUT = 0x3C
REG_ST_SIG = 0x40
REG_ST_PROGRESS = 0x44
REG_ST_INJECT = 0x48
REG_ST_OPMASK = 0x4C
REG_ST_VEC = 0x50

CLK_HZ = 100_000_000.0
MIN_HW_VERSION = 0x21000000
MOCK_BIST_S = 1.0          # Mock: so lange "laeuft" der Selbsttest (Fortschritt fuer die UI)


def load_version_info(version_or_dir: Path | None = None) -> dict[str, Any]:
    target = version_or_dir if version_or_dir is not None else HERE
    if target.is_dir():
        cand = target / "VERSION"
        ver_file = cand if cand.is_file() else target.parent / "VERSION"
    else:
        ver_file = target
    return _base_load_version_info(ver_file)


def flags_dict(f4: int) -> dict[str, int]:
    return {"n": (f4 >> 3) & 1, "z": (f4 >> 2) & 1, "c": (f4 >> 1) & 1, "v": f4 & 1}


def decode_status16(st16: int) -> dict[str, Any]:
    """STATUS[15:0] = {flags N Z C V, op, R}."""
    f4, op = (st16 >> 12) & 0xF, (st16 >> 8) & 0xF
    return {"r": st16 & 0xFF, "op": op, "op_name": am.OPS[op], "flags": flags_dict(f4)}


def _int_field(data: dict[str, Any], key: str, cur: int, lo: int, hi: int) -> int:
    if key not in data:
        return cur
    val = int(data[key], 0) if isinstance(data[key], str) else int(data[key])
    if not lo <= val <= hi:
        raise ValueError(f"{key}={val} ausserhalb {lo}..{hi}")
    return val


class MockRegs:
    """Registerbank wie rtl/axi_alu8_slice.v, Kern und BIST aus alu_model."""

    def __init__(self, hw_version: int) -> None:
        self.version = hw_version
        self.build_ts = 0x0E34C826
        self.ops = 0                    # OPERANDS
        self.model = 0
        self.opmask = 0xFFFF
        self.inject = 0
        self.ticks = 10_000_000
        self.seq = 0
        self.disp = self._core(0)       # (RESULT, FLAGS) des letzten manuellen Stands
        self.events: list[tuple[int, int]] = []   # Event-FIFO wie evt_log: (ticks, data)
        self.evt_ovf = 0
        self.evt_dropped = 0
        self._held16 = 0
        self._st_reset()

    def _st_reset(self) -> None:
        self.st = {"busy": 0, "done": 0, "pass": 0, "aborted": 0, "err": 0, "map": 0,
                   "fin": 0, "fout": 0, "sig": am.SIG_INIT, "vec": 0, "t0": 0.0,
                   "mask": 0xFFFF, "im": 0, "isel": 0}

    @staticmethod
    def _core(ops: int) -> tuple[int, int]:
        a, b, op, cin = ops & 0xFF, (ops >> 8) & 0xFF, (ops >> 16) & 0xF, (ops >> 20) & 1
        r, f, u = am.alu(a, b, op, cin)
        s = am.slices(a, b, op, cin)
        flg = (f | (u << 4) | (s["h"] << 8) | (s["lo"]["p"] << 9) | (s["lo"]["g"] << 10)
               | (s["hi"]["p"] << 11) | (s["hi"]["g"] << 12) | (s["lo"]["z"] << 13) | (s["hi"]["z"] << 14))
        return r, flg

    def _status16(self) -> int:
        r, flg = self.disp
        return ((flg & 0xF) << 12) | (((self.ops >> 16) & 0xF) << 8) | r if not self.st["busy"] else self._held16

    def _tick(self) -> None:
        st = self.st
        self.ticks = (self.ticks + 2_500_000) & 0xFFFFFFFF
        if st["busy"] and time.monotonic() - st["t0"] >= MOCK_BIST_S:
            m, im, isel = st["mask"], st["im"], st["isel"]
            err, emap = am.predict_errors(m, im, isel)
            fe = am.first_error(m, im, isel) if err else None
            st.update(busy=0, done=1, err=err, map=emap, sig=am.expected_sig(m, im, isel),
                      vec=bin(m).count("1") * am.N_VEC, fin=fe[0] if fe else 0, fout=fe[1] if fe else 0)
            st["pass"] = int(err == 0 and st["vec"] > 0)
            self._apply_ops()

    def _progress(self) -> int:
        st = self.st
        if not st["busy"]:
            return 0
        ops_on = [o for o in range(16) if (st["mask"] >> o) & 1]
        if not ops_on:
            return 0
        frac = min(0.999, (time.monotonic() - st["t0"]) / MOCK_BIST_S)
        pos = int(frac * len(ops_on) * am.N_VEC)
        op, idx = ops_on[pos // am.N_VEC], pos % am.N_VEC
        return ((idx >> 16) << 20) | (op << 16) | (idx & 0xFFFF)

    def _apply_ops(self) -> None:
        if self.st["busy"]:
            return
        prev = self._status16()
        self.disp = self._core(self.ops)
        cur = self._status16()
        if cur != prev:
            if len(self.events) >= 64:
                self.evt_ovf = 1
                self.evt_dropped = (self.evt_dropped + 1) & 0xFFFF
            else:
                self.events.append((self.ticks, ((self.seq & 0xFFFF) << 16) | cur))
            self.seq = (self.seq + 1) & 0xFFFF

    def rd(self, off: int) -> int:
        self._tick()
        st = self.st
        table = {
            REG_CTRL: self.model << 4,
            REG_OPERANDS: self.ops,
            REG_RESULT: self.disp[0],
            REG_FLAGS: self.disp[1],
            REG_STATUS: ((self.seq & 0xFFFF) << 16) | self._status16(),
            REG_ST_STATUS: (st["map"] << 16) | (st["aborted"] << 3) | (st["pass"] << 2)
                           | (st["done"] << 1) | st["busy"],
            REG_VERSION: self.version,
            REG_BUILD_TS: self.build_ts,
            EVT_STATUS: (self.evt_dropped << 16) | (self.evt_ovf << EVT_STATUS_OVF_BIT) | len(self.events),
            EVT_TS: self.events[0][0] if self.events else 0,
            EVT_DATA: self.events[0][1] if self.events else 0,
            TIME_NOW: self.ticks,
            REG_ST_ERR: st["err"],
            REG_ST_FIRST_IN: st["fin"],
            REG_ST_FIRST_OUT: st["fout"],
            REG_ST_SIG: st["sig"],
            REG_ST_PROGRESS: self._progress(),
            REG_ST_INJECT: self.inject,
            REG_ST_OPMASK: self.opmask,
            REG_ST_VEC: st["vec"] if not st["busy"] else 0,
        }
        return table.get(off, 0) & 0xFFFFFFFF

    def wr(self, off: int, val: int) -> None:
        self._tick()
        st = self.st
        if off == REG_CTRL:
            if val & 0x01:                                  # soft_reset
                self._st_reset()
                self.events.clear()
                self.evt_ovf = self.evt_dropped = 0
                self.ticks = 0
            self.model = (val >> 4) & 0x7
            if val & 0x04 and not st["busy"]:               # st_start
                self._held16 = self._status16()
                st.update(busy=1, done=0, aborted=0, err=0, map=0, fin=0, fout=0, vec=0,
                          sig=am.SIG_INIT, t0=time.monotonic(), mask=self.opmask,
                          im=self.inject & 0x3, isel=(self.inject >> 4) & 0xF)
                st["pass"] = 0
            if val & 0x08 and st["busy"]:                   # st_abort
                st.update(busy=0, aborted=1)
                self._apply_ops()
        elif off == REG_OPERANDS:
            self.ops = val & 0x001FFFFF
            self._apply_ops()
        elif off == EVT_CTRL:
            if val & 0x01 and self.events:
                self.events.pop(0)
            if val & 0x02:
                self.events.clear()
                self.evt_ovf = self.evt_dropped = 0
        elif off == REG_ST_INJECT:
            self.inject = val & 0xF3
        elif off == REG_ST_OPMASK:
            self.opmask = val & 0xFFFF


class Alu8SliceBackend:
    def __init__(self, mock: bool = False, addr: int = AXI_BASE) -> None:
        self.mock = mock
        self.addr = addr
        self._io_lock = threading.Lock()
        self._evt_lock = threading.Lock()
        self._events: list[dict[str, Any]] = []
        self._next_id = 1
        self._closed = False
        self._evt_overflow = 0
        self._evt_dropped = 0
        self._mem: mmap.mmap | None = None
        self._fd: int | None = None
        self._mock: MockRegs | None = None
        if mock:
            self._mock = MockRegs(int(load_version_info(HERE)["hw_version_expected_int"]))
        else:
            fd = os.open("/dev/mem", os.O_RDWR | os.O_SYNC)
            try:
                self._fd = fd
                self._mem = mmap.mmap(fd, AXI_SPAN, mmap.MAP_SHARED,
                                      mmap.PROT_READ | mmap.PROT_WRITE, offset=self.addr)
            except Exception:
                os.close(fd)
                raise
        self._poller = EventPoller(self._poll_hw_once, tag="alu21", log_interval_s=5.0)
        self._poller.start(0.025)

    # ---------------- Registerzugriff ----------------
    def _rd32(self, offset: int) -> int:
        with self._io_lock:
            if self._mock is not None:
                return self._mock.rd(offset)
            assert self._mem is not None
            return struct.unpack("<I", self._mem[offset : offset + 4])[0]

    def _wr32(self, offset: int, value: int) -> None:
        with self._io_lock:
            if self._mock is not None:
                self._mock.wr(offset, value & 0xFFFFFFFF)
                return
            assert self._mem is not None
            self._mem[offset : offset + 4] = struct.pack("<I", value & 0xFFFFFFFF)

    def _hw_ok(self) -> bool:
        return (self._rd32(REG_VERSION) >> 24) == (MIN_HW_VERSION >> 24)

    # ---------------- Event-Log ----------------
    def drain_hw_fifo(self) -> int:
        if not self._hw_ok():
            return 0
        drained = 0
        for _ in range(128):
            occ, self._evt_overflow, self._evt_dropped = decode_evt_status(self._rd32(EVT_STATUS), EVT_STATUS_OVF_BIT)
            if occ == 0:
                break
            raw_ts = self._rd32(EVT_TS)
            raw_data = self._rd32(EVT_DATA)
            self._wr32(EVT_CTRL, 0x01)
            t_us, dt_us = self._poller.unwrap_us(raw_ts, tick_hz=CLK_HZ)
            st16 = raw_data & 0xFFFF
            ev = {"id": 0, "seq": (raw_data >> 16) & 0xFFFF, "raw_ticks": raw_ts, "raw_data": raw_data,
                  "t_us": t_us, "dt_us": dt_us, "status_16": st16}
            ev.update(decode_status16(st16))
            with self._evt_lock:
                ev["id"] = self._next_id
                self._next_id += 1
                self._events.append(ev)
                if len(self._events) > 2000:
                    del self._events[: len(self._events) - 2000]
            drained += 1
        return drained

    def _poll_hw_once(self) -> None:
        if not self._closed:
            self.drain_hw_fifo()

    def events_payload(self, since_id: int = 0, limit: int = 200) -> dict[str, Any]:
        evs = self.get_events(since_id=since_id, limit=limit)
        return {"events": evs, "overflow": self._evt_overflow, "dropped": self._evt_dropped}

    def get_events(self, since_id: int = 0, limit: int = 200) -> list[dict[str, Any]]:
        self.drain_hw_fifo()
        with self._evt_lock:
            items = [ev for ev in self._events if ev["id"] > since_id]
            return items[-limit:] if limit > 0 else items

    # ---------------- Status ----------------
    def _selftest_view(self) -> dict[str, Any]:
        stst = self._rd32(REG_ST_STATUS)
        mask = self._rd32(REG_ST_OPMASK) & 0xFFFF
        inj = self._rd32(REG_ST_INJECT)
        im, isel = inj & 0x3, (inj >> 4) & 0xF
        busy, done = stst & 1, (stst >> 1) & 1
        fin, fout = self._rd32(REG_ST_FIRST_IN), self._rd32(REG_ST_FIRST_OUT)
        prog = self._rd32(REG_ST_PROGRESS)
        err, sig, vec = self._rd32(REG_ST_ERR), self._rd32(REG_ST_SIG), self._rd32(REG_ST_VEC)
        exp_err, exp_map = am.predict_errors(mask, im, isel)
        exp = {"sig": am.expected_sig(mask, im, isel), "err_cnt": exp_err,
               "err_map": exp_map, "vec_cnt": bin(mask).count("1") * am.N_VEC}
        ops_on = [o for o in range(16) if (mask >> o) & 1]
        p_op, p_idx = (prog >> 16) & 0xF, ((prog >> 20) & 1) << 16 | (prog & 0xFFFF)
        frac = 0.0
        if busy and ops_on and p_op in ops_on:
            frac = (ops_on.index(p_op) * am.N_VEC + p_idx) / (len(ops_on) * am.N_VEC)

        def w16(w: int) -> dict[str, Any]:
            return {"r": w & 0xFF, "flags": flags_dict((w >> 8) & 0xF), "upd": flags_dict((w >> 12) & 0xF)}

        view = {
            "busy": busy, "done": done, "pass": (stst >> 2) & 1, "aborted": (stst >> 3) & 1,
            "err_cnt": err, "err_map": (stst >> 16) & 0xFFFF, "sig": sig, "vec_cnt": vec,
            "opmask": mask, "inject": {"mode": im, "sel": isel,
                                       "name": am.INJ_NAMES[isel] if isel < 12 else "-"},
            "progress": round(frac, 4), "expected": exp,
            "first_in": {"a": fin & 0xFF, "b": (fin >> 8) & 0xFF, "op": (fin >> 16) & 0xF,
                         "cin": (fin >> 20) & 1},
            "first_out": {"exp": w16(fout >> 16), "got": w16(fout & 0xFFFF)},
        }
        if done:                      # Vergleich mit der Vorhersage (gilt fuer die Werte beim Start)
            view["sig_ok"] = int(sig == exp["sig"])
            view["err_ok"] = int(err == exp_err and view["err_map"] == exp_map and vec == exp["vec_cnt"])
        return view

    def get_status(self) -> dict[str, Any]:
        self.drain_hw_fifo()
        ops = self._rd32(REG_OPERANDS)
        res, flg, status = self._rd32(REG_RESULT), self._rd32(REG_FLAGS), self._rd32(REG_STATUS)
        hw_ver, build_ts_raw = self._rd32(REG_VERSION), self._rd32(REG_BUILD_TS)
        ticks_now = self._rd32(TIME_NOW)
        self._poller.note_now(ticks_now)
        a, b, op, cin = ops & 0xFF, (ops >> 8) & 0xFF, (ops >> 16) & 0xF, (ops >> 20) & 1
        st = self._selftest_view()
        r = res & 0xFF
        model = am.slices(a, b, op, cin)
        mr, mf, mu = am.alu(a, b, op, cin)
        hw_sl = {"lo": {"p": (flg >> 9) & 1, "g": (flg >> 10) & 1, "z": (flg >> 13) & 1},
                 "hi": {"p": (flg >> 11) & 1, "g": (flg >> 12) & 1, "z": (flg >> 14) & 1}}
        sl = {"mode": model["mode"], "h": (flg >> 8) & 1}
        for k in ("lo", "hi"):
            sl[k] = dict(model[k])
            sl[k].update(hw_sl[k])
            sl[k]["f"] = (r >> (0 if k == "lo" else 4)) & 0xF
        sl["hi"]["cin"] = sl["h"] if model["mode"] == "add" else 0
        diff = []
        if not st["busy"]:            # Anzeige haelt waehrend des BIST den alten Stand
            if r != mr:
                diff.append("r")
            if (flg & 0xF) != mf:
                diff.append("flags")
            if ((flg >> 4) & 0xF) != mu:
                diff.append("upd")
            if sl["h"] != model["h"]:
                diff.append("h")
            diff += [f"{k}.{q}" for k in ("lo", "hi") for q in ("p", "g", "z") if hw_sl[k][q] != model[k][q]]
        return build_status_payload(
            ver_info=load_version_info(HERE),
            hw_ver_raw=hw_ver,
            build_ts_raw=build_ts_raw,
            extra={
                "mock": self.mock,
                "hw_ok": int((hw_ver >> 24) == (MIN_HW_VERSION >> 24)),
                "operands": {"a": a, "b": b, "op": op, "op_name": am.OPS[op], "cin": cin},
                "result": {"r": r, "r_signed": r - 256 if r & 0x80 else r,
                           "flags": flags_dict(flg & 0xF), "upd": flags_dict((flg >> 4) & 0xF),
                           "h": (flg >> 8) & 1},
                "slices": sl,
                "model_check": {"ok": int(not diff), "diff": diff},
                "selftest": st,
                "model": (self._rd32(REG_CTRL) >> 4) & 0x7,
                "event_seq": (status >> 16) & 0xFFFF,
                "status_16": status & 0xFFFF,
                "ticks_now": ticks_now,
                "event_count": len(self._events),
                "evt_overflow": self._evt_overflow,
                "evt_dropped": self._evt_dropped,
                "ops": list(am.OPS),
                "inj_names": list(am.INJ_NAMES),
            },
        )

    # ---------------- POST ----------------
    def set_operands(self, data: dict[str, Any]) -> dict[str, Any]:
        """{a, b, op, cin} (fehlende Felder bleiben) -> ein einziger Schreibzugriff auf OPERANDS."""
        cur = self._rd32(REG_OPERANDS)
        a = _int_field(data, "a", cur & 0xFF, 0, 255)
        b = _int_field(data, "b", (cur >> 8) & 0xFF, 0, 255)
        if isinstance(data.get("op"), str) and data["op"].upper() in am.OPS:
            data = dict(data, op=am.OPS.index(data["op"].upper()))
        op = _int_field(data, "op", (cur >> 16) & 0xF, 0, 15)
        cin = _int_field(data, "cin", (cur >> 20) & 1, 0, 1)
        self._wr32(REG_OPERANDS, (cin << 20) | (op << 16) | (b << 8) | a)
        return self.get_status()

    def selftest(self, data: dict[str, Any]) -> dict[str, Any]:
        """{action: start|abort, opmask?, inject?: {mode, sel}}."""
        action = data.get("action", "start")
        if action == "abort":
            self._wr32(REG_CTRL, 0x08)
            return self.get_status()
        if action != "start":
            raise ValueError(f"action={action!r}: erlaubt sind start, abort")
        if self._rd32(REG_ST_STATUS) & 1:
            raise RuntimeError("Selbsttest laeuft bereits")
        mask = _int_field(data, "opmask", self._rd32(REG_ST_OPMASK) & 0xFFFF, 0, 0xFFFF)
        inj = data.get("inject", {}) or {}
        if not isinstance(inj, dict):
            raise ValueError("inject muss ein Objekt {mode, sel} sein")
        cur = self._rd32(REG_ST_INJECT)
        im = _int_field(inj, "mode", cur & 0x3, 0, 2)
        isel = _int_field(inj, "sel", (cur >> 4) & 0xF, 0, 12)
        if isel == 12 and im:
            raise ValueError("Injektion auf C4 kommt mit dem Gattermodell (Stufe 2)")
        self._wr32(REG_ST_OPMASK, mask)
        self._wr32(REG_ST_INJECT, (isel << 4) | im)
        self._wr32(REG_CTRL, (((self._rd32(REG_CTRL) >> 4) & 0x7) << 4) | 0x04)
        return self.get_status()

    def set_ctrl(self, data: dict[str, Any]) -> dict[str, Any]:
        if data.get("clear_events"):
            self._wr32(EVT_CTRL, 0x02)
            with self._evt_lock:
                self._events.clear()
                self._evt_overflow = 0
                self._evt_dropped = 0
            self._poller.reset_delta()
        model = _int_field(data, "model", (self._rd32(REG_CTRL) >> 4) & 0x7, 0, 0)
        soft_reset = 1 if data.get("soft_reset") else 0
        self._wr32(REG_CTRL, (model << 4) | soft_reset)
        if soft_reset:
            with self._evt_lock:
                self._events.clear()
            if hasattr(self._poller, "reset_time"):
                self._poller.reset_time()      # soft_reset startet den evt_log-Zeitzaehler bei 0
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


def post_handlers(backend: Alu8SliceBackend) -> dict[str, Any]:
    return {"/api/operands": backend.set_operands, "/api/selftest": backend.selftest,
            "/api/ctrl": backend.set_ctrl}


def main() -> None:
    parser = argparse.ArgumentParser(description="21_alu8_slice web server")
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=8080)
    parser.add_argument("--addr", type=lambda x: int(x, 0), default=AXI_BASE)
    parser.add_argument("--mock", action="store_true")
    args = parser.parse_args()

    backend = Alu8SliceBackend(mock=args.mock, addr=args.addr)
    web_dir = HERE / "web_ui"
    ver_path = HERE / "VERSION" if (HERE / "VERSION").is_file() else HERE.parent / "VERSION"
    handler = make_handler(web_dir, ver_path, backend.get_status,
                           events_fn=lambda since_id, limit: backend.events_payload(since_id=since_id, limit=limit),
                           post_handlers=post_handlers(backend))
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
