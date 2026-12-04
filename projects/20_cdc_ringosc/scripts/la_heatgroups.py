#!/usr/bin/env python3
"""DSView-CSV einer Heizgruppen-Sequenz (Dashboard "Gruppen-Sequenz"): Wirkung je Gruppe.
Jede Heizphase wird gegen ihre eigene Basis gemessen (letzte Sekunde davor).
Aufruf: la_heatgroups.py datei.csv [ch_dut ch_ref ch_heat = 0 1 2]"""
import sys, csv

f = sys.argv[1]
cd, cr, ch = (int(x) for x in sys.argv[2:5]) if len(sys.argv) >= 5 else (0, 1, 2)
W = 0.010                                   # Fenster 10 ms
NAMES = ["G0", "G1", "G2", "G3", "alle"]    # Reihenfolge wie heatseq_plan()

win, heat, prev, t_end = {}, [], None, 0.0
with open(f, newline="") as fh:
    for row in csv.reader(fh):
        if not row or row[0].startswith(";"):
            continue
        try:
            t = float(row[0]); v = (int(row[1 + cd]), int(row[1 + cr]), int(row[1 + ch]))
        except (ValueError, IndexError):
            continue
        if prev is not None:
            k = int(t / W)
            for c, o in ((0, 0), (1, 3)):
                if v[c] == 1 and prev[c] == 0:
                    w = win.setdefault(k, [0, None, None, 0, None, None])
                    w[o] += 1
                    if w[o + 1] is None: w[o + 1] = t
                    w[o + 2] = t
            if v[2] != prev[2]:
                heat.append((t, v[2]))
        prev, t_end = v, t

def fq(n, t0, t1):
    return (n - 1) / (t1 - t0) if n > 2 and t1 > t0 else None
pts = []
for k in sorted(win):
    w = win[k]; a, b = fq(*w[0:3]), fq(*w[3:6])
    if a and b:
        pts.append(((k + 0.5) * W, a, b))

def mean(a, b, i):
    s = [p[i] for p in pts if a <= p[0] < b]
    return sum(s) / len(s) if s else None
def ppm(x, base):
    return (x / base - 1) * 1e6 if x and base else None

ons = [t for t, v in heat if v == 1]
offs = [t for t, v in heat if v == 0]
rows = []
for n, t_on in enumerate(ons):
    t_off = next((t for t in offs if t > t_on), None)
    full = t_off is not None
    t_stop = t_off if full else t_end
    r = {"name": NAMES[n] if n < len(NAMES) else f"#{n + 1}", "dur": t_stop - t_on, "full": full}
    for nm, i in (("dut", 1), ("ref", 2)):
        base = mean(t_on - 1.0, t_on - 0.02, i)
        fast = ppm(mean(t_on + 0.01, t_on + 0.03, i), base)      # 10..30 ms: Spannung eingeschwungen
        end = ppm(mean(t_stop - 1.0, t_stop - 0.02, i), base)
        back = ppm(mean(t_off + 0.01, t_off + 0.03, i), mean(t_stop - 1.0, t_stop - 0.02, i)) if full else None
        r[nm] = (fast, end, (end - fast) if fast is not None and end is not None else None, back)
    rows.append(r)

fmt = lambda x: f"{x:+8.0f}" if x is not None else "      --"
print(f"Datei {f}: {len(pts)} Fenster, {len(ons)} Heizphasen, Basis DUT {mean(0, 1e9, 1) * 1024 / 1e6:.4f} MHz")
print("Werte in ppm gegen die letzte Sekunde vor der jeweiligen Heizphase")
print("Phase  Dauer |     DUT: schnell   Ende  Waerme  aus-Sprung |     REF: schnell   Ende  Waerme  aus-Sprung | DUT-REF schnell")
for r in rows:
    d, q = r["dut"], r["ref"]
    diff = (d[0] - q[0]) if d[0] is not None and q[0] is not None else None
    print(f"{r['name']:5s} {r['dur']:5.1f}s{'' if r['full'] else '*'}|          {fmt(d[0])}{fmt(d[1])}{fmt(d[2])}  {fmt(d[3])}  |"
          f"          {fmt(q[0])}{fmt(q[1])}{fmt(q[2])}  {fmt(q[3])}  | {fmt(diff)}")
single = [r for r in rows[:4] if r["full"]]
if len(single) == 4 and len(rows) >= 5:
    for nm in ("dut", "ref"):
        s = sum(r[nm][0] for r in single)
        a = rows[4][nm][0]
        print(f"Summe G0..G3 schnell {nm.upper()}: {s:+.0f} ppm, 'alle' gemessen {a:+.0f} ppm, Verhaeltnis {a / s:.3f}")
if any(not r["full"] for r in rows):
    print("* Phase ohne Ausschaltflanke (Aufnahme zu kurz): Ende = Aufnahmeende, kein aus-Sprung")
