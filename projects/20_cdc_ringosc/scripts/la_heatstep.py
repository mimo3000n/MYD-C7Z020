#!/usr/bin/env python3
"""DSView-CSV (compressed): DUT/REF-Frequenz in Fenstern, Sprungantwort auf heat_on.
Aufruf: la_heatstep.py datei.csv [fenster_ms=10] [ch_dut ch_ref ch_heat = 0 1 2]"""
import sys, csv

f = sys.argv[1]
W = (float(sys.argv[2]) if len(sys.argv) > 2 else 10.0) * 1e-3
cd, cr, ch = (int(x) for x in sys.argv[3:6]) if len(sys.argv) >= 6 else (0, 1, 2)

win = {}                      # idx -> [n_d, t0_d, t1_d, n_r, t0_r, t1_r]
heat, prev = [], None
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
        prev = v

def freq(n, t0, t1):
    return (n - 1) / (t1 - t0) if n > 2 and t1 > t0 else None

pts = []
for k in sorted(win):
    w = win[k]; fd = freq(*w[0:3]); fr = freq(*w[3:6])
    if fd and fr:
        pts.append(((k + 0.5) * W, fd, fr))
if not pts:
    sys.exit("Keine Flanken gefunden")

t_on = next((t for t, v in heat if v == 1), None)
t_off = next((t for t, v in heat if v == 0 and t_on and t > t_on), None)
base = [p for p in pts if t_on is None or p[0] < t_on - W]
bd = sum(p[1] for p in base) / len(base); br = sum(p[2] for p in base) / len(base)
out = f.rsplit(".", 1)[0] + f"_{int(W * 1e3)}ms.tsv"
with open(out, "w") as o:
    o.write("t_s\tdut_ppm\tref_ppm\tdiff_ppm\n")
    for t, fd, fr in pts:
        pd, pr = (fd / bd - 1) * 1e6, (fr / br - 1) * 1e6
        o.write(f"{t:.4f}\t{pd:.2f}\t{pr:.2f}\t{pd - pr:.2f}\n")

print(f"Datei {f}: {len(pts)} Fenster zu {W * 1e3:.0f} ms, Ausgabe {out}")
print(f"Basis: DUT {bd * 1024 / 1e6:.4f} MHz, REF {br * 1024 / 1e6:.4f} MHz, REF/DUT {(br / bd - 1) * 1e6:+.0f} ppm")
print("heat_on-Flanken:", ", ".join(f"{t:.4f} s -> {v}" for t, v in heat) or "keine")
if t_on and t_off:
    def avg(a, b, i):
        s = [p[i] for p in pts if a <= p[0] < b]
        return sum(s) / len(s) if s else float("nan")
    for name, i, b in (("DUT", 1, bd), ("REF", 2, br)):
        ppm = lambda x: (x / b - 1) * 1e6
        step = ppm(avg(t_on, t_on + 0.05, i))
        end = ppm(avg(t_off - 0.5, t_off, i))
        tr = [(p[0] - t_on, ppm(p[i])) for p in pts if t_on <= p[0] < t_off]
        def t_at(fr):
            lim = fr * end
            return next((dt for dt, v in tr if (v - lim) * (1 if end > 0 else -1) >= 0), None)
        t10, t63, t90 = t_at(0.10), t_at(0.63), t_at(0.90)
        fmt = lambda x: f"{x:.3f} s" if x is not None else "--"
        print(f"{name}: erste 50 ms {step:+.1f} ppm, Ende Heizphase {end:+.1f} ppm, "
              f"t10 {fmt(t10)}, t63 {fmt(t63)}, t90 {fmt(t90)}")
try:
    import matplotlib; matplotlib.use("Agg"); import matplotlib.pyplot as plt
    ts = [p[0] for p in pts]
    plt.figure(figsize=(11, 5))
    plt.plot(ts, [(p[1] / bd - 1) * 1e6 for p in pts], lw=0.8, label="DUT")
    plt.plot(ts, [(p[2] / br - 1) * 1e6 for p in pts], lw=0.8, label="REF")
    for t, v in heat:
        plt.axvline(t, color="red" if v else "gray", ls="--", lw=0.8)
    plt.xlabel("t [s]"); plt.ylabel("Frequenz [ppm zur Basis]"); plt.grid(alpha=0.3); plt.legend()
    png = out.rsplit(".", 1)[0] + ".png"; plt.tight_layout(); plt.savefig(png, dpi=120)
    print("Grafik:", png)
except ImportError:
    print("matplotlib fehlt - nur TSV")
