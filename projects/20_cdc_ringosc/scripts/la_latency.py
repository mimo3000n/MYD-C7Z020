#!/usr/bin/env python3
"""DSView-CSV: CDC-Latenz async_q -> sync_lvl in Takten von clk.
Aufruf: la_latency.py datei.csv [ch_async ch_sync ch_clk]  (Default 0 1 2)"""
import sys, csv, bisect, collections

f = sys.argv[1]
ca, cs, cc = (int(x) for x in sys.argv[2:5]) if len(sys.argv) >= 5 else (0, 1, 2)

t, va, vs, vc = [], [], [], []
with open(f, newline="") as fh:
    for row in csv.reader(fh):
        if not row or row[0].startswith(";"):
            continue
        try:
            tt = float(row[0])
            a, s, c = int(row[1 + ca]), int(row[1 + cs]), int(row[1 + cc])
        except (ValueError, IndexError):
            continue                     # Kopfzeile o. Ae.
        t.append(tt); va.append(a); vs.append(s); vc.append(c)

def edges(v):
    return [(t[i], v[i]) for i in range(1, len(v)) if v[i] != v[i - 1]]

ea, es = edges(va), edges(vs)
clk_r = [tt for tt, lv in edges(vc) if lv == 1]
if len(clk_r) < 3:
    sys.exit("Kein Takt auf ch_clk gefunden")
T = (clk_r[-1] - clk_r[0]) / (len(clk_r) - 1)
es_t = [tt for tt, _ in es]

hist, ph = collections.Counter(), collections.defaultdict(list)
for ta, lv in ea:
    j = bisect.bisect_right(es_t, ta)
    while j < len(es) and es[j][1] != lv:
        j += 1
    if j >= len(es) or es[j][0] - ta > 20 * T:
        continue
    ts = es[j][0]
    n = bisect.bisect_right(clk_r, ts) - bisect.bisect_right(clk_r, ta)
    k = bisect.bisect_right(clk_r, ta) - 1
    if k < 0:
        continue
    hist[n] += 1
    ph[n].append((ta - clk_r[k]) / T)

tot = sum(hist.values())
print(f"Datei: {f}")
print(f"Takt: {1e-6 / T:.3f} MHz (T = {T * 1e9:.2f} ns), Flanken ausgewertet: {tot}")
print("Takte | Anzahl |   %   | Phase der async-Flanke (min..max, in T)")
for n in sorted(hist):
    p = ph[n]
    print(f"{n:5d} | {hist[n]:6d} | {100 * hist[n] / tot:5.1f} | "
          f"{min(p):.2f} .. {max(p):.2f}  " + "#" * round(40 * hist[n] / tot))
