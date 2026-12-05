#!/usr/bin/env python3
"""Lock-in-Auswertung fuer periodisches Heizen (HW >= 0x2004, CTRL2[15:12] > 0).
DSView-CSV (compressed) mit CH0 = DUT/1024 (J13-7), CH1 = REF/1024 (J13-2), CH2 = Heizphase (J13-6).
Je Heizperiode (steigende Flanke bis steigende Flanke) wird die Frequenz um Mittelwert und Trend
der Nachbarperioden bereinigt und auf eine mittlere Periode gefaltet. Modell der gefalteten Kurve:
    y = a * Rechteck  +  b * (Antwort 1. Ordnung, Zeitkonstante tau) + c
a = sofortiger Sprung (Spannung), b = thermischer Hub fuer einen sehr langen Sprung, tau = Zeitkonstante.
Aufruf: la_lockin.py datei.csv [fenster_ms=1] [ch_dut ch_ref ch_heat = 0 1 2]"""
import sys, csv, math, signal
signal.signal(signal.SIGPIPE, signal.SIG_DFL)   # Ausgabe in head ohne Traceback

f = sys.argv[1]
W = (float(sys.argv[2]) if len(sys.argv) > 2 else 1.0) * 1e-3
cd, cr, ch = (int(x) for x in sys.argv[3:6]) if len(sys.argv) >= 6 else (0, 1, 2)

win, rise, prev = {}, [], None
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
            if v[2] == 1 and prev[2] == 0:
                rise.append(t)
        prev = v

def fq(n, t0, t1):
    return (n - 1) / (t1 - t0) if n > 2 and t1 > t0 else None
pts = []
for k in sorted(win):
    w = win[k]; a, b = fq(*w[0:3]), fq(*w[3:6])
    if a and b:
        pts.append(((k + 0.5) * W, a, b))
if len(rise) < 4:
    sys.exit(f"Zu wenige Heizperioden ({max(0, len(rise) - 1)} vollstaendig, mindestens 3 noetig)")
T = sorted(rise[i + 1] - rise[i] for i in range(len(rise) - 1))[(len(rise) - 1) // 2]
K = max(20, min(400, int(T / W)))

# Perioden: Mittelwert je Periode, dann Trend aus den Nachbarperioden (zentrale Differenz)
per = []
j = 0
for i in range(len(rise) - 1):
    a, b = rise[i], rise[i + 1]
    while j < len(pts) and pts[j][0] < a:
        j += 1
    sel = []
    jj = j
    while jj < len(pts) and pts[jj][0] < b:
        sel.append(pts[jj]); jj += 1
    if sel:
        per.append((a, b, sel, sum(p[1] for p in sel) / len(sel), sum(p[2] for p in sel) / len(sel)))

acc = {1: [0.0] * K, 2: [0.0] * K}; cnt = [0] * K
used = 0
for i in range(1, len(per) - 1):
    a, b, sel, md, mr = per[i]
    tc = (a + b) / 2
    for idx, m, mp, mn in ((1, md, per[i - 1][3], per[i + 1][3]), (2, mr, per[i - 1][4], per[i + 1][4])):
        tp, tn = (per[i - 1][0] + per[i - 1][1]) / 2, (per[i + 1][0] + per[i + 1][1]) / 2
        slope = (mn - mp) / (tn - tp)
        for t, fd, fr in sel:
            x = fd if idx == 1 else fr
            base = m + slope * (t - tc)
            ph = (t - a) / (b - a)
            bi = min(K - 1, int(ph * K))
            acc[idx][bi] += (x / base - 1) * 1e6
            if idx == 1:
                cnt[bi] += 1
    used += 1
if used == 0:
    sys.exit("Zu wenige Perioden fuer die Trendbereinigung")
y = {i: [acc[i][k] / cnt[k] if cnt[k] else 0.0 for k in range(K)] for i in (1, 2)}
phs = [(k + 0.5) / K for k in range(K)]
u = [1.0 if p < 0.5 else 0.0 for p in phs]

def first_order(tau):
    h = T / 2; e = math.exp(-h / tau)
    y0 = e / (1 + e)                       # periodischer Zustand am Periodenbeginn
    out = []
    for p in phs:
        t = p * T
        if t < h:
            out.append(1 - (1 - y0) * math.exp(-t / tau))
        else:
            y1 = 1 - (1 - y0) * e
            out.append(y1 * math.exp(-(t - h) / tau))
    return out

def fit(yv):
    best = None
    mu = sum(u) / K; my = sum(yv) / K
    uc = [x - mu for x in u]; yc = [x - my for x in yv]
    for g in range(240):
        tau = 1e-4 * (10 * T / 1e-4) ** (g / 239)
        v = first_order(tau); mv = sum(v) / K; vc = [x - mv for x in v]
        suu = sum(x * x for x in uc); svv = sum(x * x for x in vc); suv = sum(p * q for p, q in zip(uc, vc))
        suy = sum(p * q for p, q in zip(uc, yc)); svy = sum(p * q for p, q in zip(vc, yc))
        det = suu * svv - suv * suv
        if abs(det) < 1e-12:
            continue
        a = (suy * svv - svy * suv) / det; b = (svy * suu - suy * suv) / det
        r = sum((q - a * p - b * s) ** 2 for p, s, q in zip(uc, vc, yc))
        if best is None or r < best[0]:
            best = (r, a, b, tau)
    r, a, b, tau = best
    return a, b, tau, math.sqrt(r / K)

def lockin(yv):
    X = 2 / K * sum(v * math.sin(2 * math.pi * p) for v, p in zip(yv, phs))
    Y = 2 / K * sum(v * math.cos(2 * math.pi * p) for v, p in zip(yv, phs))
    return math.hypot(X, Y), math.degrees(math.atan2(Y, X))

fold = f.rsplit(".", 1)[0] + "_fold.tsv"
with open(fold, "w") as o:
    o.write(f"# T_s={T:.6f} perioden={used}\n# phase\tdut_ppm\tref_ppm\n")
    for k in range(K):
        o.write(f"{phs[k]:.5f}\t{y[1][k]:.2f}\t{y[2][k]:.2f}\n")
print(f"Datei {f}  ->  Faltung {fold}")
print(f"Periode {T:.4f} s, {len(rise) - 1} volle Perioden, {used} ausgewertet, {K} Phasen-Bins zu {T / K * 1e3:.2f} ms")
print("Lock-in (Grundwelle; Rechteck 'an' = Sinus-Phase 0):")
for nm, i in (("DUT", 1), ("REF", 2)):
    amp, phd = lockin(y[i])
    print(f"  {nm}: Amplitude {amp:7.1f} ppm, Phase {phd:+7.1f} Grad")
print("Modell  y = a*Rechteck + b*(1. Ordnung, tau):")
for nm, i in (("DUT", 1), ("REF", 2)):
    a, b, tau, rms = fit(y[i])
    tt = f"{tau * 1e3:8.1f} ms" if tau < 1 else f"{tau:8.3f} s "
    print(f"  {nm}: a (Spannung) {a:+8.0f} ppm   b (Waerme) {b:+8.0f} ppm   tau {tt}   Rest rms {rms:5.1f} ppm")
print("Gefaltete Periode (ppm, 20 Abschnitte; erste Haelfte = Heizer an):")
step = K // 20
for s in range(20):
    lo, hi = s * step, (s + 1) * step
    d = sum(y[1][lo:hi]) / step; r = sum(y[2][lo:hi]) / step
    print(f"  {lo / K * T:7.3f}-{hi / K * T:7.3f} s  {'an ' if s < 10 else 'aus'}  DUT {d:+8.0f}  REF {r:+8.0f}  DUT-REF {d - r:+6.0f}")
