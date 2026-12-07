#!/usr/bin/env python3
"""hw_smoke.py - Board-Kurztest 19_ttl_7474 ohne Dashboard (laeuft am Board).

Prueft Version, Grundfunktion und das AXI-Rennen, misst das Setup/Hold-Fenster
des 6-NAND-Modells per Stimulus und die Aufloesezeit der Metastabilitaet mit Jitter.
Aufruf: python3 hw_smoke.py [--runs N] [--jit-p 0..3]
"""
import argparse
import math
import os
import sys
import time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "common_py"))
from fpga_common import DevMemRegFile, decode_usr_access_ts  # noqa: E402

CTRL, PINS, STATUS, GATES, VIOL, MISM, VER, TS = 0x00, 0x04, 0x08, 0x0C, 0x10, 0x14, 0x18, 0x1C
STIM, STIM_RES, SETTLE = 0x34, 0x38, 0x3C
RUN, W1P_RST, W1P_CLR = 0x40, 0x100, 0x200
ok_all = True


def chk(cond, msg):
    global ok_all
    ok_all &= bool(cond)
    print(("OK   " if cond else "FAIL ") + msg)


def expected_version(path):
    v = dict(line.strip().split("=", 1) for line in open(path) if "=" in line)
    return (int(v["HW_PROJ"], 16) << 24) | (int(v["HW_MAJOR"]) << 16) | int(v["HW_PATCH"])


def reset(r, ctrl=RUN):
    r.wr32(PINS, 0xCC)
    r.wr32(CTRL, ctrl | W1P_RST | W1P_CLR)
    time.sleep(0.001)


def stim(r, off, d):
    r.wr32(STIM, (off & 0xFF) | ((d & 1) << 8) | 0x200)
    time.sleep(0.0001)          # Stimulus dauert hoechstens 2,3 us
    for _ in range(2000):
        v = r.rd32(STIM_RES)
        if v & 1 and not (v >> 1) & 1:
            return {"qb": (v >> 4) & 1, "qg": (v >> 5) & 1, "osc": (v >> 6) & 1,
                    "su": (v >> 2) & 1, "settle": v >> 16}
    raise RuntimeError("Stimulus haengt (busy bleibt 1)")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--runs", type=int, default=1000)
    ap.add_argument("--jit-p", type=int, default=1, choices=range(4))
    a = ap.parse_args()
    r = DevMemRegFile(0x43C00000)

    ver, exp = r.rd32(VER), expected_version(os.path.join(os.path.dirname(os.path.abspath(__file__)), "VERSION"))
    print(f"HW 0x{ver:08X}  erwartet 0x{exp:08X}  Build {decode_usr_access_ts(r.rd32(TS))}")
    chk(ver == exp, "1 Version passt zu VERSION")

    reset(r)
    r.wr32(PINS, 0xCD)
    r.wr32(PINS, 0xCF)
    time.sleep(0.001)
    st, g = r.rd32(STATUS), r.rd32(GATES)
    chk(st & 1 and (st >> 4) & 1 and (g >> 16) & 1, "2 D1, dann CP1 (zwei Zugriffe): Q1=1 in beiden Modellen")
    chk(r.rd32(SETTLE) & 0xFFFF == 3, "2 Einschwingen nach der Flanke: 3 Gatterschritte")

    reset(r)
    r.wr32(PINS, 0xCF)
    time.sleep(0.001)
    g = r.rd32(GATES)
    chk(g >> 31 and not (g >> 16) & 1, "3 D1+CP1 in einem Zugriff: Gatter schwingt (osc_flag)")
    reset(r)
    chk(not r.rd32(GATES) >> 31, "3 soft_reset beruhigt das Gatter")

    print("\n4 Setup/Hold-Fenster des Gattermodells (offset = t_D - t_CP in 10 ns)")
    print("   D   off  Gatter        Verhalten  Schritte")
    for d in (1, 0):
        for off in range(-4, 4):
            reset(r)
            stim(r, -4, 1 - d)
            s = stim(r, off, d)
            res = "SCHWINGT" if s["osc"] else ("neu" if s["qg"] == d else "alt")
            print(f"   {d}  {off:+3d}   {res:<12}  {'neu' if s['qb'] == d else 'alt':<9}  {s['settle']}")

    print(f"\n5 Metastabilitaet mit Jitter p=1/{2 ** (a.jit_p + 1)}: {a.runs} x D=1 im Flankentakt")
    reset(r, RUN | 0x08 | (a.jit_p << 4))
    hist, ones, osc = {}, 0, 0
    for _ in range(a.runs):
        stim(r, -4, 0)
        s = stim(r, 0, 1)
        hist[s["settle"]] = hist.get(s["settle"], 0) + 1
        ones += s["qg"]
        osc += s["osc"]
    n = float(a.runs)
    print(f"   P(Q=1) = {ones / n:.3f}   ungeloest nach 64 Schritten: {osc}")
    ks = sorted(hist)
    for k in ks:
        print(f"   {k:4d} Schritte: {hist[k]:5d}  {'#' * max(1, int(60 * hist[k] / n)) if hist[k] else ''}")
    # Ausklingen: P(Unruhe > k) ~ exp(-k / tau), Fit ueber k >= 5 mit mind. 10 Faellen im Rest
    pts = [(k, sum(v for kk, v in hist.items() if kk > k)) for k in range(5, max(hist) + 1)]
    pts = [(k, math.log(c / n)) for k, c in pts if c >= 10]
    tau = None
    if len(pts) >= 3:
        mk = sum(k for k, _ in pts) / len(pts)
        ml = sum(l for _, l in pts) / len(pts)
        slope = sum((k - mk) * (l - ml) for k, l in pts) / sum((k - mk) ** 2 for k, _ in pts)
        if slope < 0:
            tau = -1 / slope
            print(f"   Ausklingkonstante tau = {-1 / slope:.2f} Schritte = {-10 / slope:.1f} ns"
                  f" (Fit ueber k = {pts[0][0]}..{pts[-1][0]})")
    # Rest nach 64 Schritten ist Statistik, kein Fehler: erwartet n * exp(-64 / tau) (MTBF-Prinzip)
    exp_osc = n * math.exp(-64 / tau) if tau else 0.0
    print(f"   ungeloest erwartet: {exp_osc:.2f} (n * exp(-64/tau)), gemessen: {osc}")
    chk(osc <= 3 + 3 * exp_osc, "5 ungeloeste Faelle im Rahmen der Statistik")

    # 6 Gatterlaufzeit 4 Schritte (ab 0x1902): Rennfenster bei D->1
    #   Transport: 2*4-1 = 7 Offsets schwingen, Traegheit: nur der Offset 0
    if ver >= 0x19020000:
        for inert, want in ((0, "N" * 13 + "X" * 7 + "A" * 9), (1, "N" * 16 + "X" + "A" * 12)):
            reset(r, RUN | (inert << 7) | (4 << 12))
            pat = ""
            for off in range(-16, 13):
                stim(r, -16, 0)
                s = stim(r, off, 1)
                pat += "X" if s["osc"] else ("N" if s["qg"] else "A")
            chk(pat == want, f"6 Laufzeit 4, {'Traegheit' if inert else 'Transport'}: {pat}")

    # 7 Laufzeit je Gatter und Flanke (ab 0x1903, GDLY 0x40): nur die Eingangslatches entscheiden
    if ver >= 0x19030000:
        def gd_word(cfg):
            w = 0
            for k, (rise, fall) in enumerate(cfg):
                w |= ((rise - 1) | (fall - 1) << 2) << (4 * k)
            return 1 << 31 | w

        def sweep():
            pat = ""
            for off in range(-8, 9):
                stim(r, -16, 0)
                s = stim(r, off, 1)
                pat += "X" if s["osc"] else ("N" if s["qg"] else "A")
            return pat
        base = [(1, 1)] * 6
        r.wr32(0x40, gd_word([(2, 1)] * 6))
        chk(r.rd32(0x40) == 0x8011_1111, f"7 GDLY zurueckgelesen: 0x{r.rd32(0x40):08X}")
        for name, k, rf, want in (("alle 1/1", 0, (1, 1), "N" * 8 + "X" + "A" * 8),
                                  ("G5 ↑4 ↓1", 4, (4, 1), "N" * 8 + "X" + "A" * 8),
                                  ("G4 ↑1 ↓4", 3, (1, 4), "N" * 5 + "X" + "A" * 11),
                                  ("G3 ↑1 ↓4", 2, (1, 4), "N" * 12 + "A" * 5)):
            cfg = list(base)
            cfg[k] = rf
            r.wr32(0x40, gd_word(cfg))
            reset(r)
            pat = sweep()
            chk(pat == want, f"7 je Gatter {name}: Sweep -8..+8 {pat}")
        r.wr32(0x40, 0)

    # 8 Unruhe-Profil FF1 (ab 0x1904): sauberer Stimulus mit bekannten Werten, dann Rennen mit Jitter
    if ver >= 0x19040000:
        reset(r)
        stim(r, -16, 0)
        stim(r, -8, 1)
        tg, tt, lo = r.rd32(0x44), r.rd32(0x48), r.rd32(0x4C)
        want_tg = 1 | 1 << 5 | 0 << 10 | 1 << 15 | 1 << 20 | 1 << 25
        chk((tg, tt, lo) == (want_tg, 12 << 16 | 10, 2),
            f"8 Profil D->1 sauber: TG 0x{tg:08X} T 0x{tt:08X} LO {lo} (erwartet 0x{want_tg:08X} 0x000C000A 2)")
        reset(r, RUN | 0x08 | (1 << 4))     # Jitter an, p = 1/4
        acc = [0] * 6
        for _ in range(300):
            stim(r, -16, 0)
            stim(r, 0, 1)
            v = r.rd32(0x44)
            for k in range(6):
                acc[k] += (v >> (5 * k)) & 31
        chk(acc[2] + acc[3] > acc[4] + acc[5],
            "8 Rennen p=1/4: Wechsel G1..G6 je Rennen " + " ".join(f"{a / 300:.2f}" for a in acc)
            + " (Eingangslatch G3/G4 > Ausgangslatch G5/G6)")

    reset(r)
    print("\nALL_OK" if ok_all else "\nFEHLER")
    r.close()
    return 0 if ok_all else 1


if __name__ == "__main__":
    sys.exit(main())
