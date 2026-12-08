#!/usr/bin/env python3
"""Web-Backend fuer 19_ttl_7474 auf MYD-C7Z020-V2 (AXI 0x43C00000).

Zwei 7474-Haelften, je als 6-NAND-Gattermodell und als Verhaltensmodell.
--mock nutzt ttl7474_sim.py, ein taktgenaues Python-Modell derselben Registerkarte.
Registerzugriffe immer als ein 32-Bit-Zugriff (fpga_common.DevMemRegFile): ein
Zwischenwert in PINS waere fuer das Gattermodell ein echter Pegelwechsel.
"""
from __future__ import annotations

import argparse
import math
import sys
import threading
import time
from contextlib import contextmanager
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
CLK_HZ = 100_000_000.0
MIN_HW_VERSION = 0x19010000

REG_CTRL, REG_PINS, REG_STATUS, REG_GATES = 0x00, 0x04, 0x08, 0x0C
REG_VIOL_CNT, REG_MISM_CNT, REG_VERSION, REG_BUILD_TS = 0x10, 0x14, 0x18, 0x1C
EVT_STATUS, EVT_TS, EVT_DATA, EVT_CTRL, TIME_NOW = 0x20, 0x24, 0x28, 0x2C, 0x30
REG_STIM, REG_STIM_RES, REG_SETTLE = 0x34, 0x38, 0x3C
REG_GDLY = 0x40                  # ab HW 0x1903: Laufzeit je Gatter und Flanke
GDLY_MIN_HW = 0x19030000         # aeltere HW spiegelt 0x40 auf CTRL: dort nie zugreifen
REG_PROF_TG, REG_PROF_T, REG_PROF_LO = 0x44, 0x48, 0x4C   # ab HW 0x1904: Unruhe-Profil FF1
PROF_MIN_HW = 0x19040000

CTRL_FIELDS = (("viol_policy", 0, 3), ("chain", 2, 1), ("jit_en", 3, 1), ("jit_p", 4, 3), ("gate_run", 6, 1),
               ("gate_inert", 7, 1), ("gate_dly", 12, 15))   # gate_inert/gate_dly ab HW 0x1902
W1P_BITS = (("soft_reset", 8), ("clear_cnt", 9), ("step_clk", 10), ("gate_step", 11))
PIN_NAMES = ("d1", "cp1", "pre1_n", "clr1_n", "d2", "cp2", "pre2_n", "clr2_n")
# Reihenfolge beim Schreiben mehrerer Pins: erst PRE/CLR, dann D, zuletzt CP,
# damit eine Anfrage nicht selbst ein Rennen D/CP oder PRE/CLR erzeugt.
PIN_ORDER = ("pre1_n", "clr1_n", "pre2_n", "clr2_n", "d1", "d2", "cp1", "cp2")
STATUS_BITS = ("q1s", "q1ns", "q2s", "q2ns", "q1b", "q2b", "busy1", "busy2", "osc1", "osc2",
               "viol_flag", "mism_flag", "viol_tgl", "mism_tgl", "chain", "stim_busy")
GATE_NAMES = ("G1", "G2", "G3", "G4", "G5", "G6")


def load_version_info(version_or_dir: Path | None = None) -> dict[str, Any]:
    target = version_or_dir if version_or_dir is not None else HERE
    if target.is_dir():
        cand = target / "VERSION"
        ver_file = cand if cand.is_file() else target.parent / "VERSION"
    else:
        ver_file = target
    return _base_load_version_info(ver_file)


def decode_status(st16: int) -> dict[str, int]:
    return {name: (st16 >> i) & 1 for i, name in enumerate(STATUS_BITS)}


def decode_gates(raw: int) -> dict[str, Any]:
    return {
        "g1": [(raw >> i) & 1 for i in range(6)],
        "g2": [(raw >> (8 + i)) & 1 for i in range(6)],
        "stable1": (raw >> 16) & 1,
        "stable2": (raw >> 17) & 1,
        "eff": {"d1": (raw >> 24) & 1, "cp1": (raw >> 25) & 1, "d2": (raw >> 26) & 1, "cp2": (raw >> 27) & 1},
        "osc_flag": (raw >> 31) & 1,
    }


def decode_prof(tg: int, tt: int, lo: int, off: int) -> dict[str, Any]:
    """Unruhe-Profil des letzten Stimulus; Zeiten relativ zur CP-Flanke (None = kein Wechsel)."""
    te = -off if off < 0 else 0
    t_in, t_out = tt & 0x1FF, (tt >> 16) & 0x1FF
    return {"tg": [(tg >> (5 * k)) & 0x1F for k in range(6)],
            "t_in": t_in - te if t_in else None, "t_out": t_out - te if t_out else None, "g2lo": lo & 0xFFFF}


def summarize_prof(profs: list) -> dict[str, Any] | None:
    """Unruhe-Profil ueber alle aufgeloesten Rennen: mittlere Wechsel je Gatter, wann Eingangs- und
    Ausgangslatch ruhig werden, und ob der G2-Zustand waehrend der Unruhe den Ausgang vorhersagt."""
    if not profs:
        return None
    m = len(profs)
    tins = [p["t_in"] for _, _, p in profs if p["t_in"] is not None]
    dts = [p["t_out"] - p["t_in"] for _, _, p in profs if p["t_in"] is not None and p["t_out"] is not None]
    hi = [q for q, s, p in profs if s and p["g2lo"] * 2 > s]       # G2 meist 0 -> Q = 1 erwartet
    lo = [q for q, s, p in profs if s and p["g2lo"] * 2 <= s]
    return {"n": m, "tg_mean": [round(sum(p["tg"][k] for _, _, p in profs) / m, 2) for k in range(6)],
            "t_in_mean": round(sum(tins) / len(tins), 2) if tins else None,
            "dt_out_mean": round(sum(dts) / len(dts), 2) if dts else None,
            "dt_out_min": min(dts) if dts else None, "dt_out_max": max(dts) if dts else None,
            "g2lo_hi": {"n": len(hi), "p_q1": round(sum(hi) / len(hi), 3) if hi else None},
            "g2lo_lo": {"n": len(lo), "p_q1": round(sum(lo) / len(lo), 3) if lo else None}}


def decode_stim_res(r: int) -> dict[str, int]:
    off = (r >> 8) & 0xFF
    return {"done": r & 1, "busy": (r >> 1) & 1, "setup": (r >> 2) & 1, "hold": (r >> 3) & 1,
            "qb": (r >> 4) & 1, "qg": (r >> 5) & 1, "osc": (r >> 6) & 1,
            "offset": off - 256 if off & 0x80 else off, "settle": (r >> 16) & 0xFFFF}


def fit_tau(hist: dict[int, int], n: int, k_min: int = 5, min_tail: int = 10) -> dict[str, Any] | None:
    """Ausklingkonstante aus P(Unruhe > k) ~ exp(-k / tau), lineare Regression auf ln P."""
    if n <= 0 or not hist:
        return None
    pts = [(k, sum(v for kk, v in hist.items() if kk > k)) for k in range(k_min, max(hist) + 1)]
    pts = [(k, math.log(c / n)) for k, c in pts if c >= min_tail]
    if len(pts) < 3:
        return None
    mk = sum(k for k, _ in pts) / len(pts)
    ml = sum(v for _, v in pts) / len(pts)
    den = sum((k - mk) ** 2 for k, _ in pts)
    slope = sum((k - mk) * (v - ml) for k, v in pts) / den
    if slope >= 0:
        return None
    return {"tau_steps": -1.0 / slope, "tau_ns": -10.0 / slope, "k_from": pts[0][0], "k_to": pts[-1][0],
            "points": [{"k": k, "ln_p": v} for k, v in pts]}


class Ttl7474Backend:
    def __init__(self, mock: bool = False, addr: int = AXI_BASE) -> None:
        self.mock = mock
        self._io_lock = threading.RLock()
        self._evt_lock = threading.Lock()
        self._events: list[dict[str, Any]] = []
        self._next_id = 1
        self._log_pause = 0             # > 0: meta/sweep laufen, Poller liest das FIFO nicht
        self._evt_overflow = 0
        self._evt_dropped = 0
        self._closed = False
        if mock:
            from ttl7474_sim import Ttl7474Sim
            self._regs = Ttl7474Sim(hw_version=int(load_version_info(HERE)["hw_version_expected_int"]))
        else:
            from fpga_common import DevMemRegFile
            self._regs = DevMemRegFile(addr)
        self._poller = EventPoller(self._poll_once, tag="ttl7474", log_interval_s=5.0)
        self._poller.start(0.025)

    # ---------------- Registerzugriff ----------------
    def _rd(self, off: int) -> int:
        with self._io_lock:
            return self._regs.rd32(off)

    def _wr(self, off: int, val: int) -> None:
        with self._io_lock:
            self._regs.wr32(off, val)

    def _hw_ok(self) -> bool:
        return self._rd(REG_VERSION) >= MIN_HW_VERSION

    # ---------------- Event-Log ----------------
    def drain_hw_fifo(self) -> int:
        if self._closed or self._log_pause or not self._hw_ok():
            return 0
        n = 0
        with self._io_lock:
            self._poller.note_now(self._rd(TIME_NOW))
            for _ in range(128):
                occ, self._evt_overflow, self._evt_dropped = decode_evt_status(self._rd(EVT_STATUS))
                if occ == 0:
                    break
                ts, data = self._rd(EVT_TS), self._rd(EVT_DATA)
                self._wr(EVT_CTRL, 0x01)
                t_us, dt_us = self._poller.unwrap_us(ts, tick_hz=CLK_HZ)
                st16 = data & 0xFFFF
                ev = {"id": 0, "seq": (data >> 16) & 0xFFFF, "raw_ticks": ts, "raw_data": data,
                      "t_us": t_us, "dt_us": dt_us, "status_16": st16}
                ev.update(decode_status(st16))
                with self._evt_lock:
                    ev["id"] = self._next_id
                    self._next_id += 1
                    self._events.append(ev)
                    if len(self._events) > 2000:
                        del self._events[: len(self._events) - 2000]
                n += 1
        return n

    @contextmanager
    def _log_paused(self, label: str):
        """Event-Log waehrend eines Laufs anhalten: Ein Lauf erzeugt ~16 Events je Rennen, das FIFO
        (64) laeuft sofort ueber und das Abholen kostet den Lauf ueber das GIL ein Drittel Zeit.
        Danach FIFO loeschen und eine Zeile 'N Events nicht protokolliert' ins Log schreiben."""
        self.drain_hw_fifo()                      # was vor dem Lauf anfiel, bleibt im Log
        with self._evt_lock:
            self._log_pause += 1
        with self._io_lock:
            d0 = decode_evt_status(self._rd(EVT_STATUS))[2]
        try:
            yield
        finally:
            with self._io_lock:
                occ, _ovf, d1 = decode_evt_status(self._rd(EVT_STATUS))
                self._wr(EVT_CTRL, 0x02)          # clr_log: FIFO, overflow und dropped auf 0
                now = self._poller.note_now(self._rd(TIME_NOW))
            n = occ + max(0, d1 - d0)
            with self._evt_lock:
                self._log_pause -= 1
                self._evt_overflow = self._evt_dropped = 0
                if n:
                    ge = "mindestens " if d1 == 0xFFFF else ""
                    self._events.append({"id": self._next_id, "t_us": now * 1e6 / CLK_HZ, "dt_us": 0.0,
                                         "note": f"{label}: {ge}{n} Events nicht protokolliert",
                                         "suppressed": n})
                    self._next_id += 1
            self._poller.reset_delta()

    def _poll_once(self) -> None:
        if not self._closed:
            self.drain_hw_fifo()

    def events_payload(self, since_id: int = 0, limit: int = 200) -> dict[str, Any]:
        self.drain_hw_fifo()
        with self._evt_lock:
            items = [e for e in self._events if e["id"] > since_id]
        return {"events": items[-limit:] if limit > 0 else items,
                "overflow": self._evt_overflow, "dropped": self._evt_dropped}

    # ---------------- Status ----------------
    def get_status(self) -> dict[str, Any]:
        self.drain_hw_fifo()
        with self._io_lock:
            ctrl, pins, status, gates = (self._rd(a) for a in (REG_CTRL, REG_PINS, REG_STATUS, REG_GATES))
            viol, mism, settle = self._rd(REG_VIOL_CNT), self._rd(REG_MISM_CNT), self._rd(REG_SETTLE)
            hw_ver, build_ts, now = self._rd(REG_VERSION), self._rd(REG_BUILD_TS), self._rd(TIME_NOW)
        self._poller.note_now(now)
        extra: dict[str, Any] = {"mock": self.mock, "hw_ok": hw_ver >= MIN_HW_VERSION}
        extra.update({k: (ctrl >> sh) & m for k, sh, m in CTRL_FIELDS})
        gd = self._rd_gdly() if hw_ver >= GDLY_MIN_HW else 0
        extra["gate_gd_en"] = gd >> 31
        extra["gate_gd"] = [[((gd >> (4 * k)) & 3) + 1, ((gd >> (4 * k + 2)) & 3) + 1] for k in range(6)]
        extra["gate_n"] = 4 if extra["gate_gd_en"] else (extra["gate_dly"] or 1)
        extra["pins"] = {n: (pins >> i) & 1 for i, n in enumerate(PIN_NAMES)}
        extra["setup_win"], extra["hold_win"] = (pins >> 8) & 0xF, (pins >> 12) & 0xF
        extra["status"] = decode_status(status & 0xFFFF)
        extra["status_16"], extra["event_seq"] = status & 0xFFFF, (status >> 16) & 0xFFFF
        extra.update(decode_gates(gates))
        extra.update({"viol_cnt": viol, "mism_cnt": mism, "settle_last": settle & 0xFFFF,
                      "settle_max": settle >> 16, "ticks_now": now,
                      "event_count": len(self._events), "evt_overflow": self._evt_overflow,
                      "evt_dropped": self._evt_dropped})
        return build_status_payload(ver_info=load_version_info(HERE), hw_ver_raw=hw_ver,
                                    build_ts_raw=build_ts, extra=extra)

    # ---------------- Steuerung ----------------
    def set_ctrl(self, data: dict[str, Any]) -> dict[str, Any]:
        with self._io_lock:
            cur = self._rd(REG_CTRL)
            word = 0
            if "gate_dly" in data and not 0 <= int(data["gate_dly"]) <= 15:
                raise ValueError("gate_dly ausserhalb 0..15")
            for k, sh, m in CTRL_FIELDS:
                word |= (int(data.get(k, (cur >> sh) & m)) & m) << sh
            if "gate_gd_en" in data or "gate_gd" in data:
                self._wr_gdly(data)
            pulses = sum(1 << b for k, b in W1P_BITS if k != "gate_step" and data.get(k))
            if data.get("clear_events"):
                self._wr(EVT_CTRL, 0x02)
                with self._evt_lock:
                    self._events.clear()
                self._evt_overflow = self._evt_dropped = 0
                self._poller.reset_delta()
            self._wr(REG_CTRL, word | pulses)
            if data.get("soft_reset") and hasattr(self._poller, "reset_time"):
                self._poller.reset_time()      # soft_reset startet den evt_log-Zeitzaehler bei 0
            for _ in range(max(0, min(64, int(data.get("gate_steps", 1 if data.get("gate_step") else 0))))):
                self._wr(REG_CTRL, word | (1 << 11))
        return self.get_status()

    def set_pins(self, data: dict[str, Any]) -> dict[str, Any]:
        """Pins setzen. Mehrere Aenderungen: einzeln in PIN_ORDER; together=1: ein Zugriff (Rennen)."""
        with self._io_lock:
            cur = self._rd(REG_PINS)
            word = cur & 0xFFFF
            for k, sh in (("setup_win", 8), ("hold_win", 12)):
                if k in data:
                    word = (word & ~(0xF << sh)) | ((int(data[k]) & 0xF) << sh)
            want = {n: (1 if int(data[n]) else 0) for n in PIN_NAMES if n in data}
            if word != (cur & 0xFFFF):
                self._wr(REG_PINS, word)
            if data.get("together"):
                for n, v in want.items():
                    i = PIN_NAMES.index(n)
                    word = (word & ~(1 << i)) | (v << i)
                self._wr(REG_PINS, word)
            else:
                for n in PIN_ORDER:
                    if n in want:
                        i = PIN_NAMES.index(n)
                        new = (word & ~(1 << i)) | (want[n] << i)
                        if new != word:
                            word = new
                            self._wr(REG_PINS, word)
        return self.get_status()

    # ---------------- Stimulus und Messreihen ----------------
    def _stim_raw(self, off: int, d: int) -> dict[str, int]:
        with self._io_lock:
            self._wr(REG_STIM, (off & 0xFF) | (d << 8) | (1 << 9))
            if not self.mock:
                time.sleep(0.0001)        # Stimulus dauert hoechstens 2,3 us; kein altes done lesen
            for _ in range(5000):
                r = self._rd(REG_STIM_RES)
                if (r & 1) and not (r & 2):
                    return decode_stim_res(r)
        raise RuntimeError("Stimulus: Timeout")

    def _gate_n(self) -> int:
        """Zeitbasis in Schritten: CTRL[15:12] (0 = 1), mit Laufzeit je Gatter fest 4 (wie der Kern)."""
        with self._io_lock:
            if self._rd(REG_VERSION) >= GDLY_MIN_HW and self._rd(REG_GDLY) >> 31:
                return 4
            return ((self._rd(REG_CTRL) >> 12) & 0xF) or 1

    def _hw_ver(self) -> int:
        if getattr(self, "_hw_ver_c", None) is None:
            self._hw_ver_c = self._rd(REG_VERSION)
        return self._hw_ver_c

    def _rd_gdly(self) -> int:
        return self._rd(REG_GDLY)

    def _wr_gdly(self, data: dict[str, Any]) -> None:
        """GDLY schreiben (Lock gehalten). gate_gd: 6 Paare [steigend, fallend] je 1..4 fuer G1..G6."""
        if self._rd(REG_VERSION) < GDLY_MIN_HW:
            raise ValueError("Laufzeit je Gatter braucht HW >= 0x19030000")
        cur = self._rd(REG_GDLY)
        en = int(data.get("gate_gd_en", cur >> 31)) & 1
        word = cur & 0xFFFFFF
        if "gate_gd" in data:
            pairs = data["gate_gd"]
            if len(pairs) != 6:
                raise ValueError("gate_gd braucht 6 Paare [steigend, fallend]")
            word = 0
            for k, pr in enumerate(pairs):
                r, f = int(pr[0]), int(pr[1])
                if not (1 <= r <= 4 and 1 <= f <= 4):
                    raise ValueError(f"{GATE_NAMES[k]}: Laufzeit ausserhalb 1..4")
                word |= ((r - 1) | (f - 1) << 2) << (4 * k)
        self._wr(REG_GDLY, en << 31 | word)

    def stim(self, data: dict[str, Any]) -> dict[str, Any]:
        """Ein Stimulus an FF1: D wechselt offset Takte gegen die Flanke (negativ = vorher).
        prep=1 (Standard): vorher Q1 = 1-d herstellen, damit 'neu' und 'alt' unterscheidbar sind."""
        off = max(-128, min(127, int(data.get("offset", 0))))
        d = 1 if int(data.get("d", 1)) else 0
        with self._io_lock:
            if int(data.get("prep", 1)):
                self._stim_raw(-4 * self._gate_n(), 1 - d)
            r = self._stim_raw(off, d)
            if int(data.get("profile", 1)) and self._hw_ver() >= PROF_MIN_HW:
                r["prof"] = decode_prof(self._rd(REG_PROF_TG), self._rd(REG_PROF_T), self._rd(REG_PROF_LO), off)
        r["d"] = d
        r["gate"] = "osc" if r["osc"] else ("new" if r["qg"] == d else "old")
        r["beh"] = "new" if r["qb"] == d else "old"
        return r

    def sweep(self, data: dict[str, Any]) -> dict[str, Any]:
        """Stimulus fuer jeden Offset from..to (max. -64..+64), je Offset repeat-mal (1..64)."""
        lo, hi = max(-64, int(data.get("from", -6))), min(64, int(data.get("to", 4)))
        d = 1 if int(data.get("d", 1)) else 0
        rep = max(1, min(64, int(data.get("repeat", 1))))
        if lo > hi:
            raise ValueError("from > to")
        if (hi - lo + 1) * rep > 4096:
            raise ValueError("Sweep zu gross: (to - from + 1) * repeat > 4096")
        res = []
        with self._log_paused(f"Sweep {lo} … {hi} ×{rep}"):
            sw_runs = [[self.stim({"offset": o, "d": d, "profile": 0}) for _ in range(rep)]
                       for o in range(lo, hi + 1)]
        for o, runs in zip(range(lo, hi + 1), sw_runs):
            res.append({"offset": o, "n": rep,
                        "new": sum(x["gate"] == "new" for x in runs),
                        "old": sum(x["gate"] == "old" for x in runs),
                        "osc": sum(x["osc"] for x in runs),
                        "beh_new": sum(x["beh"] == "new" for x in runs),
                        "setup_n": sum(x["setup"] for x in runs), "hold_n": sum(x["hold"] for x in runs),
                        "settle_mean": sum(x["settle"] for x in runs) / rep,
                        "settle_max": max(x["settle"] for x in runs)})
        st = self.get_status()
        return {"d": d, "repeat": rep, "jit_en": st["jit_en"], "jit_p": st["jit_p"],
                "setup_win": st["setup_win"], "hold_win": st["hold_win"],
                "viol_policy": st["viol_policy"], "results": res}

    def meta(self, data: dict[str, Any]) -> dict[str, Any]:
        """Metastabilitaets-Statistik: runs x Stimulus bei offset (Standard: Rennen), Histogramm + tau."""
        n = max(10, min(5000, int(data.get("runs", 500))))
        d = 1 if int(data.get("d", 1)) else 0
        gn = self._gate_n()
        off = max(-64, min(64, int(data.get("offset", 0 if d else -gn))))
        hist: dict[int, int] = {}
        q1 = osc = 0
        profs = []
        with self._log_paused(f"Meta {n} Rennen"):
            runs = [self.stim({"offset": off, "d": d}) for _ in range(n)]
        for r in runs:
            hist[r["settle"]] = hist.get(r["settle"], 0) + 1
            q1 += r["qg"]
            osc += r["osc"]
            if "prof" in r and not r["osc"]:
                profs.append((r["qg"], r["settle"], r["prof"]))
        st = self.get_status()
        # Fit ab 5 Laufzeiten; je Gatter zaehlt die mittlere eingestellte Laufzeit (alle 1/1 -> k ab 5),
        # nicht die Zeitbasis 4 und nicht die laengste: eine langsame Flanke abseits des Rennens
        # verlaengert den Schwanz nicht
        if st["gate_gd_en"]:
            k_min = round(5 * sum(sum(p) for p in st["gate_gd"]) / 12)
        else:
            k_min = 5 * gn
        fit = fit_tau(hist, n, k_min=k_min)
        if fit:
            # mit Laufzeit je Gatter gibt es keine gemeinsame Laufzeit, auf die sich tau beziehen liesse
            fit["tau_gates"] = None if st["gate_gd_en"] else fit["tau_steps"] / gn
        return {"runs": n, "d": d, "offset": off, "jit_en": st["jit_en"], "jit_p": st["jit_p"],
                "gate_n": gn, "gate_inert": st["gate_inert"], "window_steps": 48 + 16 * gn,
                "gate_gd_en": st["gate_gd_en"], "gate_gd": st["gate_gd"],
                "p_q1": q1 / n, "unresolved": osc,
                "hist": [{"k": k, "n": hist[k]} for k in sorted(hist)], "fit": fit,
                "profile": summarize_prof(profs)}

    def close(self) -> None:
        self._closed = True
        self._poller.stop()
        with self._io_lock:
            self._regs.close()


def main() -> None:
    ap = argparse.ArgumentParser(description="19_ttl_7474 Web-Server")
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8080)
    ap.add_argument("--addr", type=lambda x: int(x, 0), default=AXI_BASE)
    ap.add_argument("--mock", action="store_true", help="taktgenaues Python-Modell statt /dev/mem")
    args = ap.parse_args()

    backend = Ttl7474Backend(mock=args.mock, addr=args.addr)
    ver_path = HERE / "VERSION" if (HERE / "VERSION").is_file() else HERE.parent / "VERSION"
    handler = make_handler(
        HERE / "web_ui", ver_path, backend.get_status,
        events_fn=lambda since_id, limit: backend.events_payload(since_id=since_id, limit=limit),
        post_handlers={"/api/ctrl": backend.set_ctrl, "/api/pins": backend.set_pins,
                       "/api/stim": backend.stim, "/api/sweep": backend.sweep, "/api/meta": backend.meta},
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
