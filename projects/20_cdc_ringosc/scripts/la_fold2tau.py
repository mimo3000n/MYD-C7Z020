#!/usr/bin/env python3
"""Zwei-Zeitkonstanten-Modell fuer gefaltete Lock-in-Perioden (*_fold.tsv aus la_lockin.py).
    y = a*Rechteck + b1*(1. Ordnung, tau1) + b2*(1. Ordnung, tau2) + c      (tau1 < tau2)
Je Datei einzeln, danach gemeinsam: gleiche tau1, tau2 fuer alle Dateien, Amplituden je Datei.
Aufruf: la_fold2tau.py a_fold.tsv [b_fold.tsv ...]"""
import sys, math

def load(fn):
    T, ph, d, r = None, [], [], []
    for line in open(fn):
        if line.startswith("# T_s="):
            T = float(line.split()[1].split("=")[1])
        if line.startswith("#") or not line.strip():
            continue
        a, b, c = line.split("\t")
        ph.append(float(a)); d.append(float(b)); r.append(float(c))
    return T, ph, d, r

def first_order(tau, T, ph):
    h = T / 2; e = math.exp(-h / tau); y0 = e / (1 + e); y1 = 1 - (1 - y0) * e
    return [1 - (1 - y0) * math.exp(-p * T / tau) if p * T < h else y1 * math.exp(-(p * T - h) / tau) for p in ph]

def center(v):
    m = sum(v) / len(v)
    return [x - m for x in v]

def solve(cols, y):
    """Kleinste Quadrate y ~ sum k_i*cols_i (alle zentriert); liefert (k, Restquadratsumme)."""
    n = len(cols)
    A = [[sum(p * q for p, q in zip(cols[i], cols[j])) for j in range(n)] for i in range(n)]
    b = [sum(p * q for p, q in zip(cols[i], y)) for i in range(n)]
    M = [A[i][:] + [b[i]] for i in range(n)]
    for c in range(n):                                   # Gauss mit Pivot
        piv = max(range(c, n), key=lambda r: abs(M[r][c]))
        if abs(M[piv][c]) < 1e-12:
            return None, float("inf")
        M[c], M[piv] = M[piv], M[c]
        for r in range(n):
            if r != c:
                fct = M[r][c] / M[c][c]
                M[r] = [x - fct * z for x, z in zip(M[r], M[c])]
    k = [M[i][n] / M[i][i] for i in range(n)]
    res = sum((yy - sum(k[i] * cols[i][j] for i in range(n))) ** 2 for j, yy in enumerate(y))
    return k, res

files = sys.argv[1:]
if not files:
    sys.exit(__doc__)
data = [load(f) for f in files]
Tmin = min(d[0] for d in data)
grid = [2e-3 * (3 * Tmin / 2e-3) ** (g / 59) for g in range(60)]
cache = [{t: center(first_order(t, T, ph)) for t in grid} for T, ph, _, _ in data]
U = [center([1.0 if p < 0.5 else 0.0 for p in ph]) for _, ph, _, _ in data]
Y = [(center(d), center(r)) for _, _, d, r in data]
fmt_t = lambda t: f"{t * 1e3:7.1f} ms" if t < 1 else f"{t:7.3f} s "
name = lambda f: f.rsplit("/", 1)[-1].replace("_fold.tsv", "")

print("Einzeln je Datei (1 tau zum Vergleich, dann 2 tau):")
for fi, f in enumerate(files):
    K = len(Y[fi][0])
    for ring, yi in (("DUT", 0), ("REF", 1)):
        y = Y[fi][yi]
        one = min(((solve([U[fi], cache[fi][t]], y)[1], t, solve([U[fi], cache[fi][t]], y)[0]) for t in grid), key=lambda x: x[0])
        best = None
        for i, t1 in enumerate(grid):
            for t2 in grid[i + 1:]:
                k, r = solve([U[fi], cache[fi][t1], cache[fi][t2]], y)
                if k and (best is None or r < best[0]):
                    best = (r, t1, t2, k)
        r, t1, t2, k = best
        print(f"  {name(f):14s} {ring}  1 tau: a {one[2][0]:+6.0f} b {one[2][1]:+5.0f} tau {fmt_t(one[1])} rms {math.sqrt(one[0] / K):4.1f}"
              f"  |  2 tau: a {k[0]:+6.0f}  b1 {k[1]:+5.0f} @ {fmt_t(t1)}  b2 {k[2]:+5.0f} @ {fmt_t(t2)}  rms {math.sqrt(r / K):4.1f}")

if len(files) > 1:
    best = None
    for i, t1 in enumerate(grid):
        for t2 in grid[i + 1:]:
            tot, ks = 0.0, []
            for fi in range(len(files)):
                for yi in (0, 1):
                    k, r = solve([U[fi], cache[fi][t1], cache[fi][t2]], Y[fi][yi])
                    tot += r; ks.append((k, r))
            if best is None or tot < best[0]:
                best = (tot, t1, t2, ks)
    tot, t1, t2, ks = best
    print()
    print(f"Gemeinsam: tau1 = {fmt_t(t1).strip()}, tau2 = {fmt_t(t2).strip()} fuer alle Dateien")
    print("  Datei           Ring        a      b1(tau1)   b2(tau2)   rms")
    for fi, f in enumerate(files):
        K = len(Y[fi][0])
        for yi, ring in ((0, "DUT"), (1, "REF")):
            k, r = ks[2 * fi + yi]
            print(f"  {name(f):14s}  {ring}  {k[0]:+8.0f}   {k[1]:+8.0f}   {k[2]:+8.0f}   {math.sqrt(r / K):5.1f}")
