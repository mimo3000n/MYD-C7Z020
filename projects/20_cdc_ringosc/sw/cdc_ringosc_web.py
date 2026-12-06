#!/usr/bin/env python3
"""Web backend for 20_cdc_ringosc on MYD-C7Z020-V2 (0x43C00000).

Ringoszillator als echte asynchrone Quelle: Frequenz (RO_FREQ), Synchronisierer-Flanken
(CDC_CNT), Uneinigkeit zweier paralleler Abtastpfade (DIS_CNT -> Abtastfenster dt),
Jitter-RNG und Chiptemperatur/VCCINT aus dem XADC (Linux-IIO).
Ab HW 0x2003_0000: BTI-Steuerung (CTRL2 0x40: Heizgruppen, REF-Ring, DUT parken, Messtor)
und eine Heizgruppen-Sequenz fuer Messungen mit dem Logikanalysator an J13.
"""

import argparse
import math
import mmap
import os
import random
import struct
import sys
import threading
import time
from pathlib import Path
from typing import Any, Optional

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

REG_CTRL = 0x00
REG_WIN = 0x04
REG_STATUS = 0x08
REG_RO_FREQ = 0x0C
REG_CDC_CNT = 0x10
REG_DIS_CNT = 0x14
REG_VERSION = 0x18
REG_BUILD_TS = 0x1C
EVT_STATUS = 0x20
EVT_TS = 0x24
EVT_DATA = 0x28
EVT_CTRL = 0x2C
TIME_NOW = 0x30
REG_RNG_DATA = 0x34
REG_RNG_CNT = 0x38
REG_RNG_RAW = 0x3C
REG_CTRL2 = 0x40            # ab HW 0x2003_0000 (BTI-Test)
REG_REF_CNT = 0x44
REG_S_DUT = 0x48
REG_S_REF = 0x4C
REG_S_SEQ = 0x50
REG_GATE_CNT = 0x54
REG_BTI_INFO = 0x58         # {heat_tap, meas_now, 10'd0, Gruppen[19:16], FF je Gruppe[15:0]}

CLK_HZ = 100_000_000.0
FREQ_PRESCALE = 16          # RO_FREQ zaehlt Flanken von ro/16
GATE_S = 1.0                # Torzeit des Frequenzzaehlers in HW
MIN_HW_VERSION = 0x20020000  # Registerkarte des Ringoszillators (ab 0x2002_0000)
BTI_MIN_HW_VERSION = 0x20030000  # CTRL2, REF-Ring, Heizer (ab 0x2003_0000)
HEATPER_MIN_HW_VERSION = 0x20040000  # periodisches Heizen CTRL2[15:12] (ab 0x2004_0000)
K_MAX = 23

# CTRL-Bits
C_RO_EN, C_ONE_FF, C_CLEAR, C_WIN_START, C_RNG_EN, C_SOFT_RST, C_LOG_LVL = 0, 1, 7, 8, 9, 14, 15
# CTRL2-Bits (0x40)
C2_DUT_DC, C2_REF_BURST, C2_REF_CONT = 0, 1, 2
C2_MEAS_SH, C2_HEAT_SH, C2_PER_SH = 4, 8, 12
C2_MASK = 0xFFF7
HEAT_PER_MAX = 12            # Periode 2^(n+20) Takte: n=1 21 ms ... n=12 42,9 s


def heat_period_s(n: int) -> float:
    """Periode des Heiz-Rechtecks fuer CTRL2[15:12] = n (0 = dauernd)."""
    return float(1 << (n + 20)) / CLK_HZ if n else 0.0
REF_MODES = {"off": 0, "burst": 1 << C2_REF_BURST, "cont": 1 << C2_REF_CONT}
HEATSEQ_DWELL_MAX = 60

IIO_DIR = Path("/sys/bus/iio/devices/iio:device0")

# Mock-Modell (Werte vom Board, 03.12.2026: 108,6 MHz bei 50 C, dt ~ 92,5 ps).
# Temperatur- und Spannungskoeffizient sind ANNAHMEN, bis das Board sie misst.
MOCK_F0 = 108.6e6
MOCK_T0 = 50.0
MOCK_V0 = 1.000
MOCK_TC_PPM_PER_C = -400.0
MOCK_VC_PPM_PER_MV = 1500.0 / 10.0   # +1500 ppm je 10 mV
MOCK_NOISE_PPM = 20.0
MOCK_DT_PS = 92.5
# RNG-Modell: Phase von ro/2 laeuft je Abtastung um f*Ts weiter, plus normalverteiltes
# Frequenzrauschen pro Abtastintervall. Effektiver Parameter (kein physikalischer Messwert),
# angepasst an die Board-Messung: Korrelation +0,61 bei exp 0, ~0 ab exp 13.
MOCK_FREQ_NOISE = 100e-6     # an Board-Messung 03.12.2026 angepasst (Korrelation ~0 ab exp 13)
MOCK_RNG_SIM_MAX = 512        # hoechstens so viele Abtastungen je Aufruf exakt simulieren
# BTI-Modell (Board 04.12.2026: REF +7300 ppm gegen DUT, alle 4 Heizgruppen -2,5 mV VCCINT).
MOCK_REF_PPM = 7300.0
MOCK_HEAT_MV_PER_GROUP = 2.5 / 4
MOCK_HEAT_C_PER_GROUP = 0.5   # ANNAHME, bis die 30-s-Messung die Erwaermung liefert
MOCK_HEAT_FF = 4096


def heatseq_plan(base: int) -> list[tuple[str, int]]:
    """Gruppen-Sequenz: Basis, jede Gruppe einzeln mit Pause dahinter, alle, Pause."""
    base &= ~((0xF << C2_HEAT_SH) | (0xF << C2_PER_SH))     # Sequenz heizt immer dauernd
    plan = [("Basis", base)]
    for g in range(4):
        plan += [(f"G{g} an", base | (1 << (C2_HEAT_SH + g))), (f"G{g} aus", base)]
    plan += [("alle an", base | (0xF << C2_HEAT_SH)), ("alle aus", base)]
    return plan


def load_version_info(version_or_dir: Optional[Path] = None) -> dict[str, Any]:
    target = version_or_dir if version_or_dir is not None else HERE
    if target.is_dir():
        cand = target / "VERSION"
        ver_file = cand if cand.is_file() else target.parent / "VERSION"
    else:
        ver_file = target
    return _base_load_version_info(ver_file)


def counted_toggle_rate(toggle_hz: float, fs_hz: float = CLK_HZ) -> float:
    """Flanken pro Sekunde, die ein mit fs abgetasteter Rechteck-Pegel zeigt.

    Unter fs (eine Flanke pro Abtastung hoechstens) ist das die wahre Rate; darueber faltet
    sich die Rate zurueck (Aliasing): x = Halbperioden pro Abtastung mod 2, Wechsel-
    wahrscheinlichkeit pro Abtastung = Dreiecksfunktion von x.
    """
    x = math.fmod(toggle_hz / fs_hz, 2.0)
    return fs_hz * (x if x <= 1.0 else 2.0 - x)


def window_analysis(ro_hz: float, k: int, win_s: float, cdc: int, dis: int) -> dict[str, Any]:
    """Messfenster auswerten: wahre Flanken, erwartete Zaehlung, Abtastfenster dt."""
    toggle_hz = ro_hz / float(1 << k) if ro_hz > 0 else 0.0
    true_edges = toggle_hz * win_s
    expect_cnt = counted_toggle_rate(toggle_hz) * win_s
    dt_ps = (dis / true_edges * 1e4) if true_edges > 0 else None   # 10 ns = 1e4 ps
    return {
        "toggle_hz": toggle_hz,
        "true_edges": true_edges,
        "expected_cnt": expect_cnt,
        "cnt_dev_ppm": ((cdc - expect_cnt) / expect_cnt * 1e6) if expect_cnt > 0 else None,
        "aliasing": toggle_hz >= CLK_HZ,
        "dt_ps": dt_ps,
        "dt_err_ps": (math.sqrt(dis) / true_edges * 1e4) if true_edges > 0 and dis > 0 else None,
    }


def solve3(a: list[list[float]], b: list[float]) -> Optional[list[float]]:
    """3x3-Gleichungssystem (Gauss mit Pivotsuche), None wenn singulaer."""
    m = [row[:] + [b[i]] for i, row in enumerate(a)]
    for c in range(3):
        p = max(range(c, 3), key=lambda r: abs(m[r][c]))
        if abs(m[p][c]) < 1e-12:
            return None
        m[c], m[p] = m[p], m[c]
        for r in range(3):
            if r != c:
                f = m[r][c] / m[c][c]
                m[r] = [x - f * y for x, y in zip(m[r], m[c])]
    return [m[i][3] / m[i][i] for i in range(3)]


def drift_fit(points: list[dict[str, Any]]) -> dict[str, Any]:
    """f = f0 * (1 + a*(T-Tm) + b*(V-Vm)): a in ppm/C, b in ppm/mV (b nur bei genug V-Spanne)."""
    pts = [p for p in points if p.get("hz") and p.get("temp_c") is not None]
    res: dict[str, Any] = {"n": len(pts), "tempco_ppm_per_c": None, "vco_ppm_per_mv": None}
    if len(pts) < 10:
        return res
    ts = [p["temp_c"] for p in pts]
    vs = [p["vccint_v"] * 1000.0 if p.get("vccint_v") is not None else 0.0 for p in pts]
    fs = [p["hz"] for p in pts]
    fm, tm, vm = sum(fs) / len(fs), sum(ts) / len(ts), sum(vs) / len(vs)
    res.update({"t_span_c": max(ts) - min(ts), "v_span_mv": max(vs) - min(vs), "f_mean_hz": fm})
    y = [(f - fm) / fm * 1e6 for f in fs]          # ppm
    dt = [t - tm for t in ts]
    dv = [v - vm for v in vs]
    if res["t_span_c"] < 1.0:
        return res
    if res["v_span_mv"] >= 3.0:
        sol = solve3(
            [[len(y), sum(dt), sum(dv)],
             [sum(dt), sum(x * x for x in dt), sum(x * z for x, z in zip(dt, dv))],
             [sum(dv), sum(x * z for x, z in zip(dt, dv)), sum(z * z for z in dv)]],
            [sum(y), sum(x * w for x, w in zip(dt, y)), sum(z * w for z, w in zip(dv, y))])
        if sol is not None:
            res["tempco_ppm_per_c"], res["vco_ppm_per_mv"] = sol[1], sol[2]
            return res
    sxx = sum(x * x for x in dt)
    res["tempco_ppm_per_c"] = sum(x * w for x, w in zip(dt, y)) / sxx
    return res


def rng_stats(bits: list[int], words: list[int]) -> dict[str, Any]:
    """Einfache Guetemasse fuer die RNG-Bits (kein Ersatz fuer NIST SP 800-22)."""
    n = len(bits)
    res: dict[str, Any] = {"n_bits": n, "n_words": len(words),
                           "last_words": [f"{w:08X}" for w in words[-8:]]}
    if n < 64:
        return res
    ones = sum(bits)
    mean = ones / n
    res["ones_frac"] = mean
    var = mean * (1 - mean)
    if var > 0:
        res["serial_corr"] = sum((bits[i] - mean) * (bits[i + 1] - mean) for i in range(n - 1)) / ((n - 1) * var)
        best = (0.0, 0)
        ab = bits[-4096:]                 # Autokorrelation ueber die letzten 4096 Bits (Rechenzeit am A9)
        na = len(ab)
        for lag in range(2, 65):
            if na - lag < 32:
                break
            c = sum((ab[i] - mean) * (ab[i + lag] - mean) for i in range(na - lag)) / ((na - lag) * var)
            if abs(c) > abs(best[0]):
                best = (c, lag)
        res["max_autocorr"], res["max_autocorr_lag"] = best
    runs, longest, cur = 1, 1, 1
    for i in range(1, n):
        if bits[i] == bits[i - 1]:
            cur += 1
            longest = max(longest, cur)
        else:
            runs += 1
            cur = 1
    res["runs"], res["runs_expected"], res["longest_run"] = runs, 1 + 2 * ones * (n - ones) / n, longest
    if len(words) >= 64:
        cnt = [0] * 256
        for w in words:
            for s in (0, 8, 16, 24):
                cnt[(w >> s) & 0xFF] += 1
        e = len(words) * 4 / 256.0
        res["chi2_bytes"] = sum((c - e) ** 2 / e for c in cnt)   # Erwartung ~255 (+-23)
    return res


class Xadc:
    """Chiptemperatur und VCCINT ueber den Linux-IIO-Treiber des XADC."""

    def __init__(self, base: Path = IIO_DIR) -> None:
        self.base = base

    def _f(self, name: str) -> float:
        return float((self.base / name).read_text().strip())

    def read(self) -> tuple[Optional[float], Optional[float]]:
        t = v = None
        try:
            t = (self._f("in_temp0_raw") + self._f("in_temp0_offset")) * self._f("in_temp0_scale") / 1000.0
        except (OSError, ValueError):
            pass
        try:
            v = self._f("in_voltage0_vccint_raw") * self._f("in_voltage0_vccint_scale") / 1000.0
        except (OSError, ValueError):
            pass
        return t, v


class MockHw:
    """Verhaltensmodell der Register fuer --mock (virtuelle Zeit, skip() fuer Tests)."""

    def __init__(self, hw_version: int) -> None:
        self.version = hw_version
        self.offset_s = 0.0
        self.t0 = time.monotonic()
        self.ctrl = (4 << 10) | (10 << 2)   # Reset-Werte wie RTL: k=10, rng_exp=4
        self.win_ms = 1000
        self.temp_c, self.temp_target, self.vccint_v = MOCK_T0, MOCK_T0, MOCK_V0
        self.ro_on_t: Optional[float] = None
        self.on_iv: list[list[Optional[float]]] = []   # Ein-Intervalle [start, ende|None]
        self.gate_t0 = 0.0                             # Torzeit-Raster wie RTL (ab Reset)
        self.win_t0: Optional[float] = None
        self.win_len = 1.0
        self.win_k, self.win_one_ff = 10, 0
        self.win_done = 0
        self.cdc = self.dis = 0
        self.rng_cnt = self.rng_raw = self.rng_data = 0
        self.rng_t: Optional[float] = None
        self.rng_phase, self.rng_b0 = 0.123, None
        self.seq = 0
        self.events: list[tuple[int, int]] = []   # (ticks, data)
        self.last_status = 0
        self.rnd = random.Random(20)
        self.freq_gate, self.freq_val = -1, 0
        self.ctrl2 = 0
        self.ctrl2_t = self.now()
        self._last_phys = self.now()
        self.tick0 = 0.0                               # Start des evt_log-Zeitzaehlers (soft_reset setzt neu)

    def heat_phase(self) -> int:
        n = (self.ctrl2 >> C2_PER_SH) & 0xF
        if not n:
            return 1
        return 0 if int((self.now() - self.ctrl2_t) / (heat_period_s(n) / 2)) % 2 else 1

    def heat_groups(self) -> int:
        return bin((self.ctrl2 >> C2_HEAT_SH) & 0xF).count("1") * self.heat_phase()

    def vcc(self) -> float:
        return self.vccint_v - MOCK_HEAT_MV_PER_GROUP * 1e-3 * self.heat_groups()

    def _ppm(self) -> float:
        return MOCK_TC_PPM_PER_C * (self.temp_c - MOCK_T0) + MOCK_VC_PPM_PER_MV * (self.vcc() - MOCK_V0) * 1000.0

    def now(self) -> float:
        return time.monotonic() - self.t0 + self.offset_s

    def skip(self, s: float) -> None:
        self.offset_s += s

    def ro_hz(self, t: Optional[float] = None) -> float:
        if not (self.ctrl >> C_RO_EN) & 1:
            return 0.0
        return MOCK_F0 * (1.0 + self._ppm() * 1e-6)

    def ref_hz(self) -> float:
        if not (self.ctrl2 >> C2_REF_CONT) & 1:
            return 0.0
        return MOCK_F0 * (1.0 + MOCK_REF_PPM * 1e-6) * (1.0 + self._ppm() * 1e-6)

    def _physics(self) -> None:
        t = self.now()
        dt = max(0.0, t - self._last_phys)
        self._last_phys = t
        a = 1.0 - math.exp(-dt / 20.0)               # Zeitkonstante 20 s
        target = self.temp_target + MOCK_HEAT_C_PER_GROUP * self.heat_groups()
        self.temp_c += (target - self.temp_c) * a
        self._update_window(t)
        self._log_status()

    def _update_window(self, t: float) -> None:
        if self.win_t0 is None:
            return
        el = min(t - self.win_t0, self.win_len)
        hz = self.ro_hz()
        a = window_analysis(hz, self.win_k, el, 0, 0)
        self.cdc = int(a["expected_cnt"])
        self.dis = int(a["true_edges"] * MOCK_DT_PS / 1e4)
        if t - self.win_t0 >= self.win_len:
            self.win_t0 = None
            self.win_done = 1

    def _update_rng(self, t: float) -> None:
        """Rohbits = Pegel von ro/2 zu den Abtastzeitpunkten, danach Von Neumann wie im RTL."""
        if not (self.ctrl >> C_RNG_EN) & 1:
            self.rng_t = None
            return
        if self.rng_t is None:
            self.rng_t = t
            return
        ts = (1 << ((self.ctrl >> 10) & 0x0F)) / CLK_HZ
        raw = int((t - self.rng_t) / ts)
        if raw <= 0:
            return
        self.rng_t += raw * ts
        self.rng_raw = (self.rng_raw + raw) & 0xFFFFFFFF
        f2 = self.ro_hz() / 2.0
        if f2 <= 0.0:
            return                                     # Ring steht: konstante Rohbits, keine Ausgabe
        step, sig = f2 * ts, f2 * ts * MOCK_FREQ_NOISE
        skip = max(0, raw - MOCK_RNG_SIM_MAX)
        if skip:
            self.rng_phase += skip * step + self.rnd.gauss(0.0, sig * math.sqrt(skip))
            self.rng_b0 = None
        out = pairs = 0
        for _ in range(raw - skip):
            self.rng_phase += step + self.rnd.gauss(0.0, sig)
            bit = 1 if (self.rng_phase % 1.0) < 0.5 else 0
            if self.rng_b0 is None:
                self.rng_b0 = bit
                continue
            pairs += 1
            if bit != self.rng_b0:
                self.rng_data = ((self.rng_data << 1) | self.rng_b0) & 0xFFFFFFFF
                out += 1
            self.rng_b0 = None
        self.rng_phase %= 1.0
        est = int(skip / 2 * (out / pairs)) if (skip and pairs) else 0
        self.rng_cnt = (self.rng_cnt + out + est) & 0xFFFFFFFF

    def status16(self) -> int:
        c = self.ctrl
        busy = 1 if self.win_t0 is not None else 0
        fv = 1 if self.now() - self.gate_t0 >= GATE_S else 0   # wie RTL: bleibt nach der ersten Torzeit gesetzt
        lvl = 0
        if (c >> C_LOG_LVL) & 1 and self.ro_on_t is not None:   # Pegel von async_q (ro / 2^(k+1))
            lvl = int((self.now() - self.ro_on_t) * self.ro_hz() / (1 << ((c >> 2) & 0x1F))) & 1
        c2 = self.ctrl2
        heat = 1 if (c2 >> C2_HEAT_SH) & 0xF else 0
        return ((c >> C_RO_EN) & 1) | (lvl << 1) | (busy << 2) | (((c >> C_ONE_FF) & 1) << 3) | (fv << 4) \
            | (((c >> C_RNG_EN) & 1) << 6) | (self.win_done << 7) | ((c2 & 0x7) << 8) | (heat << 11)

    def ticks(self) -> int:
        return int((self.now() - self.tick0) * CLK_HZ) & 0xFFFFFFFF

    def _log_status(self) -> None:
        st = self.status16()
        if st != self.last_status:
            self.last_status = st
            self.events.append((self.ticks(), (self.seq << 16) | st))
            self.seq = (self.seq + 1) & 0xFFFF
            del self.events[:-64]

    def rd(self, off: int) -> int:
        self._physics()
        if off == REG_CTRL:
            return self.ctrl
        if off == REG_WIN:
            return self.win_ms
        if off == REG_STATUS:
            return (self.seq << 16) | self.status16()
        if off == REG_RO_FREQ:
            # Wie RTL: Ergebnis der letzten vollstaendigen Torzeit, anteilig zur Ein-Zeit des Rings
            g = int((self.now() - self.gate_t0) / GATE_S) - 1
            if g < 0:
                return 0
            if g != self.freq_gate:
                a, b = self.gate_t0 + g * GATE_S, self.gate_t0 + (g + 1) * GATE_S
                on = sum(max(0.0, min(b, e if e is not None else b) - max(a, st)) for st, e in self.on_iv)
                noise = 1.0 + self.rnd.gauss(0.0, MOCK_NOISE_PPM) * 1e-6
                f_on = MOCK_F0 * (1.0 + self._ppm() * 1e-6)
                self.freq_gate, self.freq_val = g, int(f_on * noise * on / FREQ_PRESCALE)
            return self.freq_val
        if off == REG_CDC_CNT:
            return self.cdc & 0xFFFFFFFF
        if off == REG_DIS_CNT:
            return self.dis & 0xFFFFFFFF
        if off == REG_VERSION:
            return self.version
        if off == REG_BUILD_TS:
            return 0x1E350212
        if off == EVT_STATUS:
            return len(self.events)
        if off == EVT_TS:
            return self.events[0][0] if self.events else 0
        if off == EVT_DATA:
            return self.events[0][1] if self.events else 0
        if off == TIME_NOW:
            return self.ticks()
        if off in (REG_RNG_DATA, REG_RNG_CNT, REG_RNG_RAW):
            self._update_rng(self.now())
        if off == REG_RNG_DATA:
            return self.rng_data
        if off == REG_RNG_CNT:
            return self.rng_cnt
        if off == REG_RNG_RAW:
            return self.rng_raw
        if off == REG_CTRL2:
            return self.ctrl2
        if off == REG_REF_CNT:
            return int(self.ref_hz() * GATE_S / FREQ_PRESCALE)
        if off == REG_BTI_INFO:
            return (self.heat_phase() << 29) | (4 << 16) | MOCK_HEAT_FF
        return 0

    def wr(self, off: int, val: int) -> None:
        self._physics()
        if off == REG_CTRL:
            was_on = (self.ctrl >> C_RO_EN) & 1
            if (val >> C_SOFT_RST) & 1:
                self.cdc = self.dis = self.rng_cnt = self.rng_raw = self.rng_data = 0
                self.win_t0, self.win_done, self.events = None, 0, []
                self.gate_t0, self.freq_gate, self.freq_val = self.now(), -1, 0
                self.tick0 = self.now()                # wie HW: evt_log haengt an soft_reset
            k = min((val >> 2) & 0x1F, K_MAX)
            self.ctrl = (val & ~((1 << C_CLEAR) | (1 << C_WIN_START) | (1 << C_SOFT_RST) | (0x1F << 2))) | (k << 2)
            on = (self.ctrl >> C_RO_EN) & 1
            if on and not was_on:
                self.ro_on_t = self.now()
                self.on_iv.append([self.ro_on_t, None])
                del self.on_iv[:-8]
            if not on and was_on:
                self.ro_on_t = None
                if self.on_iv:
                    self.on_iv[-1][1] = self.now()
            if (val >> C_CLEAR) & 1:
                self.cdc = self.dis = self.rng_cnt = self.rng_raw = self.rng_data = 0
                self.win_t0, self.win_done = None, 0
            elif (val >> C_WIN_START) & 1:
                self.win_t0, self.win_done, self.cdc, self.dis = self.now(), 0, 0, 0
                self.win_len = max(1, self.win_ms) / 1000.0
                self.win_k, self.win_one_ff = k, (val >> C_ONE_FF) & 1
        elif off == REG_WIN:
            self.win_ms = val & 0xFFFF
        elif off == REG_CTRL2:
            self.ctrl2 = val & C2_MASK
            self.ctrl2_t = self.now()
        elif off == EVT_CTRL:
            if val & 0x02:
                self.events = []
            elif val & 0x01 and self.events:
                self.events.pop(0)
        self._log_status()

    def xadc(self) -> tuple[Optional[float], Optional[float]]:
        self._physics()
        return self.temp_c + self.rnd.gauss(0.0, 0.05), self.vcc() + self.rnd.gauss(0.0, 0.0003)


class RingOscBackend:
    def __init__(self, mock: bool = False, addr: int = AXI_BASE, iio_dir: Path = IIO_DIR,
                 start_poller: bool = True) -> None:
        self.mock = mock
        self._io_lock = threading.Lock()
        self._data_lock = threading.Lock()
        self._closed = False
        self._mem: Optional[mmap.mmap] = None
        self._fd: Optional[int] = None
        self._mockhw: Optional[MockHw] = None
        self._xadc = Xadc(iio_dir)
        if mock:
            self._mockhw = MockHw(int(load_version_info(HERE)["hw_version_expected_int"]))
        else:
            fd = os.open("/dev/mem", os.O_RDWR | os.O_SYNC)
            try:
                self._fd = fd
                self._mem = mmap.mmap(fd, AXI_SPAN, mmap.MAP_SHARED,
                                      mmap.PROT_READ | mmap.PROT_WRITE, offset=addr)
            except Exception:
                os.close(fd)
                raise
        self._events: list[dict[str, Any]] = []
        self._next_id = 1
        self._evt_overflow = 0
        self._evt_dropped = 0
        self._freq_hist: list[dict[str, Any]] = []
        self._windows: list[dict[str, Any]] = []
        self._last_freq_raw: Optional[int] = None
        self._last_freq_t = 0.0
        self._freq_skip = 1          # erstes Torfenster nach dem Einschalten ist angeschnitten
        self._win_pending: Optional[dict[str, Any]] = None
        self._rng_bits: list[int] = []
        self._rng_words: list[int] = []
        self._rng_last_cnt: Optional[int] = None
        self._last_slow = 0.0
        self._ctrl2_own: Optional[int] = None       # zuletzt vom Dashboard geschriebenes CTRL2
        self._seq: Optional[dict[str, Any]] = None  # laufende Heizgruppen-Sequenz
        self._seq_last: Optional[dict[str, Any]] = None
        self._poller = EventPoller(self._poll_once, tag="ro20", log_interval_s=5.0)
        if start_poller:
            self._poller.start(0.025)

    # ---------------- Registerzugriff ----------------
    def _rd32(self, off: int) -> int:
        with self._io_lock:
            if self._mockhw is not None:
                return self._mockhw.rd(off) & 0xFFFFFFFF
            assert self._mem is not None
            return struct.unpack("<I", self._mem[off:off + 4])[0]

    def _wr32(self, off: int, val: int) -> None:
        with self._io_lock:
            if self._mockhw is not None:
                self._mockhw.wr(off, int(val) & 0xFFFFFFFF)
                return
            assert self._mem is not None
            self._mem[off:off + 4] = struct.pack("<I", int(val) & 0xFFFFFFFF)

    def _now(self) -> float:
        return self._mockhw.now() if self._mockhw is not None else time.monotonic()

    def _read_xadc(self) -> tuple[Optional[float], Optional[float]]:
        if self._mockhw is not None:
            with self._io_lock:
                return self._mockhw.xadc()
        return self._xadc.read()

    def layout_ok(self) -> bool:
        return (self._rd32(REG_VERSION) >> 16) >= (MIN_HW_VERSION >> 16)

    def bti_ok(self) -> bool:
        return (self._rd32(REG_VERSION) >> 16) >= (BTI_MIN_HW_VERSION >> 16)

    def heatper_ok(self) -> bool:
        return (self._rd32(REG_VERSION) >> 16) >= (HEATPER_MIN_HW_VERSION >> 16)

    # ---------------- Hintergrund ----------------
    def _poll_once(self) -> None:
        if self._closed or not self.layout_ok():
            return
        self.drain_hw_fifo()
        self._capture_rng()
        self.heatseq_step()
        now = self._now()
        if now - self._last_slow >= 0.25:
            self._last_slow = now
            self.sample_once()

    def drain_hw_fifo(self) -> int:
        drained = 0
        for _ in range(128):
            occ, self._evt_overflow, self._evt_dropped = decode_evt_status(self._rd32(EVT_STATUS))
            if occ == 0:
                break
            raw_ts, raw_data = self._rd32(EVT_TS), self._rd32(EVT_DATA)
            self._wr32(EVT_CTRL, 0x01)
            t_us, dt_us = self._poller.unwrap_us(raw_ts, tick_hz=CLK_HZ)
            st = raw_data & 0xFFFF
            with self._data_lock:
                self._events.append({
                    "id": self._next_id, "seq": (raw_data >> 16) & 0xFFFF, "raw_ticks": raw_ts,
                    "t_us": t_us, "dt_us": dt_us, "status_16": st,
                    "ro_en": st & 1, "lvl": (st >> 1) & 1, "win_busy": (st >> 2) & 1,
                    "one_ff": (st >> 3) & 1, "freq_valid": (st >> 4) & 1, "dis_tgl": (st >> 5) & 1,
                    "rng_en": (st >> 6) & 1, "win_done": (st >> 7) & 1,
                    "dut_dc": (st >> 8) & 1, "ref_burst": (st >> 9) & 1, "ref_cont": (st >> 10) & 1,
                    "heat_on": (st >> 11) & 1,
                })
                self._next_id += 1
                del self._events[:-2000]
            drained += 1
        return drained

    def _capture_rng(self) -> None:
        cnt = self._rd32(REG_RNG_CNT)
        if self._rng_last_cnt is None or cnt < self._rng_last_cnt:
            self._rng_last_cnt = cnt
            return
        if cnt - self._rng_last_cnt >= 32:
            w = self._rd32(REG_RNG_DATA)
            self._rng_last_cnt = cnt
            with self._data_lock:
                self._rng_words.append(w)
                self._rng_bits.extend((w >> (31 - i)) & 1 for i in range(32))
                del self._rng_words[:-4096]
                del self._rng_bits[:-32768]

    def sample_once(self) -> None:
        """Frequenz (bei neuem Torfenster) und Fensterergebnis mit XADC-Werten festhalten."""
        ctrl = self._rd32(REG_CTRL)
        st = self._rd32(REG_STATUS) & 0xFFFF
        raw = self._rd32(REG_RO_FREQ)
        now = self._now()
        if not (ctrl & 1) or not (st >> 4) & 1 or raw == 0:
            # Ring aus oder letzte Torzeit ohne Ring: das naechste Ergebnis ist angeschnitten
            # (freq_valid bleibt im RTL nach der ersten Torzeit gesetzt, auch bei Ring aus)
            self._freq_skip, self._last_freq_raw = 1, None
        elif raw != self._last_freq_raw or now - self._last_freq_t >= 1.5 * GATE_S:
            self._last_freq_raw, self._last_freq_t = raw, now
            if self._freq_skip:
                self._freq_skip = 0
            else:
                t_c, v = self._read_xadc()
                with self._data_lock:
                    self._freq_hist.append({"t": round(now, 3), "hz": raw * FREQ_PRESCALE / GATE_S,
                                            "temp_c": t_c, "vccint_v": v})
                    del self._freq_hist[:-3600]
        busy, done = (st >> 2) & 1, (st >> 7) & 1
        if busy and self._win_pending is None:
            self._win_pending = {"k": (ctrl >> 2) & 0x1F, "one_ff": (ctrl >> 1) & 1,
                                 "win_ms": self._rd32(REG_WIN) or 1, "t_start": round(now, 3)}
        if done and self._win_pending is not None:
            self._finish_window(self._win_pending)
            self._win_pending = None

    def _finish_window(self, w: dict[str, Any]) -> None:
        cdc, dis = self._rd32(REG_CDC_CNT), self._rd32(REG_DIS_CNT)
        hz = self._rd32(REG_RO_FREQ) * FREQ_PRESCALE / GATE_S   # Torfenster, das das Messfenster ueberlappt
        t_c, v = self._read_xadc()
        res = dict(w)
        res.update({"cdc": cdc, "dis": dis, "ro_hz": hz, "temp_c": t_c, "vccint_v": v})
        res.update(window_analysis(hz, w["k"], w["win_ms"] / 1000.0, cdc, dis))
        with self._data_lock:
            self._windows.append(res)
            del self._windows[:-200]

    # ---------------- API ----------------
    def get_status(self) -> dict[str, Any]:
        ctrl, win = self._rd32(REG_CTRL), self._rd32(REG_WIN)
        status, raw_f = self._rd32(REG_STATUS), self._rd32(REG_RO_FREQ)
        hw_ver, ts = self._rd32(REG_VERSION), self._rd32(REG_BUILD_TS)
        ticks = self._rd32(TIME_NOW)
        self._poller.note_now(ticks)
        st = status & 0xFFFF
        k = (ctrl >> 2) & 0x1F
        t_c, v = self._read_xadc()
        ro_hz = raw_f * FREQ_PRESCALE / GATE_S
        with self._data_lock:
            last_win = self._windows[-1] if self._windows else None
            n_hist = len(self._freq_hist)
            fit = drift_fit(self._freq_hist[-600:])
        tog = ro_hz / float(1 << k) if ro_hz else 0.0
        bti = self.bti_status(hw_ver, ro_hz)
        return build_status_payload(load_version_info(HERE), hw_ver, ts, extra={
            "mock": self.mock, "layout_ok": (hw_ver >> 16) >= (MIN_HW_VERSION >> 16),
            "ro_en": ctrl & 1, "one_ff": (ctrl >> 1) & 1, "div_k": k,
            "rng_en": (ctrl >> 9) & 1, "rng_exp": (ctrl >> 10) & 0x0F, "log_lvl": (ctrl >> 15) & 1,
            "win_ms": win, "win_busy": (st >> 2) & 1, "win_done": (st >> 7) & 1,
            "freq_valid": (st >> 4) & 1, "ro_freq_raw": raw_f, "ro_hz": ro_hz,
            "stage_delay_ps": (1e12 / (2 * 15 * ro_hz)) if ro_hz else None,
            "async_toggle_hz": tog, "aliasing": tog >= CLK_HZ,
            "cdc_cnt": self._rd32(REG_CDC_CNT), "dis_cnt": self._rd32(REG_DIS_CNT),
            "rng_data": f"{self._rd32(REG_RNG_DATA):08X}", "rng_cnt": self._rd32(REG_RNG_CNT),
            "rng_raw": self._rd32(REG_RNG_RAW),
            "temp_c": t_c, "vccint_v": v, "event_seq": (status >> 16) & 0xFFFF,
            "ticks_now": ticks, "event_count": len(self._events),
            "evt_overflow": self._evt_overflow, "evt_dropped": self._evt_dropped,
            "last_window": last_win, "freq_points": n_hist, "drift": fit, "bti": bti,
        })

    def bti_status(self, hw_ver: Optional[int] = None, ro_hz: Optional[float] = None) -> dict[str, Any]:
        if hw_ver is None:
            hw_ver = self._rd32(REG_VERSION)
        if (hw_ver >> 16) < (BTI_MIN_HW_VERSION >> 16):
            return {"ok": False}
        c2 = self._rd32(REG_CTRL2)
        info = self._rd32(REG_BTI_INFO)
        ref_hz = self._rd32(REG_REF_CNT) * FREQ_PRESCALE / GATE_S
        heat = (c2 >> C2_HEAT_SH) & 0xF
        mode = "cont" if (c2 >> C2_REF_CONT) & 1 else ("burst" if (c2 >> C2_REF_BURST) & 1 else "off")
        per_ok = (hw_ver >> 16) >= (HEATPER_MIN_HW_VERSION >> 16)
        per = (c2 >> C2_PER_SH) & 0xF if per_ok else 0
        seq = self._seq
        return {
            "ok": True, "ctrl2": c2, "ctrl2_hex": f"0x{c2:03X}",
            "foreign": self._ctrl2_own is not None and c2 != self._ctrl2_own,
            "dut_dc": c2 & 1, "ref_mode": mode, "meas_exp": (c2 >> C2_MEAS_SH) & 0xF,
            "heat_en": heat, "heat_groups": bin(heat).count("1"), "heat_on": 1 if heat else 0,
            "groups_total": (info >> 16) & 0xF, "ff_per_group": info & 0xFFFF,
            "meas_now": (info >> 30) & 1,
            "per_ok": per_ok, "heat_per": per, "heat_period_s": heat_period_s(per),
            "heat_phase": ((info >> 29) & 1) if per_ok else (1 if heat else 0),
            "ref_hz": ref_hz, "ref_cnt": self._rd32(REG_REF_CNT),
            "dut_ref_ppm": ((ro_hz / ref_hz - 1.0) * 1e6) if ro_hz and ref_hz else None,
            "s_dut": self._rd32(REG_S_DUT), "s_ref": self._rd32(REG_S_REF),
            "s_seq": self._rd32(REG_S_SEQ), "gate_cnt": self._rd32(REG_GATE_CNT),
            "seq": self._seq_view(seq if seq is not None else self._seq_last),
        }

    def _seq_view(self, seq: Optional[dict[str, Any]]) -> Optional[dict[str, Any]]:
        if seq is None:
            return None
        i = seq["i"]
        left = None
        if seq["running"] and i < len(seq["plan"]):
            left = max(0.0, seq["t0"] + (i + 1) * seq["dwell_s"] - self._now())
        return {"running": seq["running"], "step": min(i + 1, len(seq["plan"])), "n": len(seq["plan"]),
                "label": seq["plan"][min(i, len(seq["plan"]) - 1)][0], "dwell_s": seq["dwell_s"],
                "t_left": left, "log": list(seq["log"]), "stopped": seq.get("stopped", False)}

    def _write_ctrl2(self, val: int) -> None:
        val &= C2_MASK
        self._wr32(REG_CTRL2, val)
        self._ctrl2_own = val

    def set_ctrl2(self, data: dict[str, Any]) -> dict[str, Any]:
        """CTRL2 feldweise setzen (Lesen-Aendern-Schreiben); nur ab HW 0x2003_0000."""
        if not self.bti_ok():
            raise ValueError("HW ohne BTI-Register (ab 0x20030000)")
        if self._seq is not None and self._seq["running"]:
            raise ValueError("Heizgruppen-Sequenz laeuft - zuerst stoppen")
        c2 = self._rd32(REG_CTRL2)
        if "heat_en" in data:
            h = int(data["heat_en"])
            if not 0 <= h <= 15:
                raise ValueError(f"heat_en={h} ausserhalb 0..15")
            c2 = (c2 & ~(0xF << C2_HEAT_SH)) | (h << C2_HEAT_SH)
        if "ref_mode" in data:
            m = str(data["ref_mode"])
            if m not in REF_MODES:
                raise ValueError(f"ref_mode={m!r}: erlaubt sind {', '.join(REF_MODES)}")
            c2 = (c2 & ~((1 << C2_REF_BURST) | (1 << C2_REF_CONT))) | REF_MODES[m]
        if "dut_dc" in data:
            c2 = (c2 & ~1) | (1 if int(data["dut_dc"]) else 0)
        if "meas_exp" in data:
            e = int(data["meas_exp"])
            if not 0 <= e <= 15:
                raise ValueError(f"meas_exp={e} ausserhalb 0..15")
            c2 = (c2 & ~(0xF << C2_MEAS_SH)) | (e << C2_MEAS_SH)
        if "heat_per" in data:
            n = int(data["heat_per"])
            if not 0 <= n <= HEAT_PER_MAX:
                raise ValueError(f"heat_per={n} ausserhalb 0..{HEAT_PER_MAX}")
            if n and not self.heatper_ok():
                raise ValueError("HW ohne periodisches Heizen (ab 0x20040000)")
            c2 = (c2 & ~(0xF << C2_PER_SH)) | (n << C2_PER_SH)
        self._write_ctrl2(c2)
        return self.get_status()

    def heatseq(self, data: dict[str, Any]) -> dict[str, Any]:
        """Heizgruppen-Sequenz starten/stoppen; die Schritte schaltet heatseq_step() im Poller."""
        if not self.bti_ok():
            raise ValueError("HW ohne BTI-Register (ab 0x20030000)")
        if data.get("stop"):
            if self._seq is not None and self._seq["running"]:
                self._finish_seq(stopped=True)
            return self.get_status()
        if self._seq is not None and self._seq["running"]:
            raise ValueError("Heizgruppen-Sequenz laeuft bereits")
        dwell = float(data.get("dwell_s", 5))
        if not 1 <= dwell <= HEATSEQ_DWELL_MAX:
            raise ValueError(f"dwell_s={dwell} ausserhalb 1..{HEATSEQ_DWELL_MAX}")
        c2 = self._rd32(REG_CTRL2)
        base = (c2 & ~((1 << C2_REF_BURST) | 1)) | (1 << C2_REF_CONT)   # REF dauernd, DUT laeuft
        self._seq = {"running": True, "plan": heatseq_plan(base), "dwell_s": dwell, "i": -1,
                     "t0": self._now(), "log": []}
        self.heatseq_step()
        return self.get_status()

    def heatseq_step(self) -> None:
        seq = self._seq
        if seq is None or not seq["running"]:
            return
        i = int((self._now() - seq["t0"]) / seq["dwell_s"])
        if i >= len(seq["plan"]):
            self._finish_seq()
            return
        if i != seq["i"]:
            seq["i"] = i
            label, val = seq["plan"][i]
            self._write_ctrl2(val)
            seq["log"].append({"step": i + 1, "label": label, "ctrl2": f"0x{val:03X}",
                               "t_rel": round(self._now() - seq["t0"], 3),
                               "wall": time.strftime("%H:%M:%S", time.localtime()) + f".{int(time.time() * 1000) % 1000:03d}"})

    def _finish_seq(self, stopped: bool = False) -> None:
        seq = self._seq
        if seq is None:
            return
        base = seq["plan"][0][1]
        self._write_ctrl2(base)          # Heizer sicher aus, REF bleibt dauernd
        seq["running"], seq["stopped"] = False, stopped
        seq["i"] = len(seq["plan"])
        self._seq_last, self._seq = seq, None

    def events_payload(self, since_id: int = 0, limit: int = 200) -> dict[str, Any]:
        self.drain_hw_fifo()
        with self._data_lock:
            items = [e for e in self._events if e["id"] > since_id]
        return {"events": items[-limit:], "overflow": self._evt_overflow, "dropped": self._evt_dropped}

    def set_ctrl(self, data: dict[str, Any]) -> dict[str, Any]:
        cur = self._rd32(REG_CTRL)
        def bit(name: str, pos: int) -> int:
            return (1 if int(data.get(name, (cur >> pos) & 1)) else 0) << pos
        k = int(data.get("div_k", (cur >> 2) & 0x1F))
        exp = int(data.get("rng_exp", (cur >> 10) & 0x0F))
        if not 0 <= k <= K_MAX:
            raise ValueError(f"div_k={k} ausserhalb 0..{K_MAX}")
        if not 0 <= exp <= 15:
            raise ValueError(f"rng_exp={exp} ausserhalb 0..15")
        word = bit("ro_en", C_RO_EN) | bit("one_ff", C_ONE_FF) | (k << 2) | bit("rng_en", C_RNG_EN) \
            | (exp << 10) | bit("log_lvl", C_LOG_LVL)
        if data.get("clear"):
            word |= 1 << C_CLEAR
        if data.get("soft_reset"):
            word |= 1 << C_SOFT_RST
        if data.get("clear_events"):
            self._wr32(EVT_CTRL, 0x02)
            with self._data_lock:
                self._events.clear()
            self._poller.reset_delta()
        self._wr32(REG_CTRL, word)
        if data.get("soft_reset") and hasattr(self._poller, "reset_time"):
            self._poller.reset_time()      # soft_reset startet den evt_log-Zeitzaehler bei 0
        if data.get("clear") or data.get("soft_reset"):
            with self._data_lock:
                self._rng_bits.clear()
                self._rng_words.clear()
            self._rng_last_cnt = None
        return self.get_status()

    def start_window(self, data: dict[str, Any]) -> dict[str, Any]:
        ms = int(data.get("ms", self._rd32(REG_WIN) or 1000))
        if not 1 <= ms <= 65535:
            raise ValueError(f"ms={ms} ausserhalb 1..65535")
        cur = self._rd32(REG_CTRL)
        if not cur & 1:
            raise ValueError("Ring ist aus - zuerst ro_en=1")
        self.sample_once()          # fertiges Fenster abschliessen, bevor ein neues es ueberschreibt
        self._wr32(REG_WIN, ms)
        self._wr32(REG_CTRL, cur | (1 << C_WIN_START))
        self._win_pending = {"k": (cur >> 2) & 0x1F, "one_ff": (cur >> 1) & 1, "win_ms": ms,
                             "t_start": round(self._now(), 3)}
        return self.get_status()

    def history(self, data: dict[str, Any]) -> dict[str, Any]:
        clr = data.get("clear")
        if clr:
            with self._data_lock:
                if clr != "windows":
                    self._freq_hist.clear()
                if clr != "freq":
                    self._windows.clear()
        n = max(1, min(3600, int(data.get("n", 600))))
        with self._data_lock:
            return {"freq": self._freq_hist[-n:], "windows": self._windows[-50:],
                    "drift": drift_fit(self._freq_hist[-n:])}

    def rng(self, data: dict[str, Any]) -> dict[str, Any]:
        if data.get("clear"):
            with self._data_lock:
                self._rng_bits.clear()
                self._rng_words.clear()
        with self._data_lock:
            bits, words = list(self._rng_bits[-8192:]), list(self._rng_words[-1024:])
        res = rng_stats(bits, words)
        res["raw"], res["cnt"] = self._rd32(REG_RNG_RAW), self._rd32(REG_RNG_CNT)
        res["yield"] = (res["cnt"] / res["raw"]) if res["raw"] else None   # ideal 0,25
        return res

    def mock_ctl(self, data: dict[str, Any]) -> dict[str, Any]:
        """Nur --mock: Temperatur-Ziel / VCCINT setzen, virtuelle Zeit vorstellen."""
        if self._mockhw is None:
            raise ValueError("/api/mock gibt es nur mit --mock")
        with self._io_lock:
            if "temp_c" in data:
                self._mockhw.temp_target = float(data["temp_c"])
            if "vccint_v" in data:
                self._mockhw.vccint_v = float(data["vccint_v"])
            if "skip_s" in data:
                self._mockhw.skip(max(0.0, min(3600.0, float(data["skip_s"]))))
        return {"ok": True, "temp_target": self._mockhw.temp_target, "vccint_v": self._mockhw.vccint_v}

    def close(self) -> None:
        self._closed = True
        self._poller.stop()
        if self._seq is not None and self._seq["running"]:
            self._finish_seq(stopped=True)   # Heizer nicht eingeschaltet zuruecklassen
        with self._io_lock:
            if self._mem is not None:
                self._mem.close()
                self._mem = None
            if self._fd is not None:
                os.close(self._fd)
                self._fd = None


def post_handlers(backend: RingOscBackend) -> dict[str, Any]:
    return {"/api/ctrl": backend.set_ctrl, "/api/window": backend.start_window,
            "/api/history": backend.history, "/api/rng": backend.rng, "/api/mock": backend.mock_ctl,
            "/api/ctrl2": backend.set_ctrl2, "/api/heatseq": backend.heatseq}


def main() -> None:
    parser = argparse.ArgumentParser(description="20_cdc_ringosc web server")
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=8080)
    parser.add_argument("--addr", type=lambda x: int(x, 0), default=AXI_BASE)
    parser.add_argument("--mock", action="store_true")
    args = parser.parse_args()

    backend = RingOscBackend(mock=args.mock, addr=args.addr)
    ver_path = HERE / "VERSION" if (HERE / "VERSION").is_file() else HERE.parent / "VERSION"
    handler = make_handler(HERE / "web_ui", ver_path, backend.get_status,
                           events_fn=lambda s, n: backend.events_payload(since_id=s, limit=n),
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
