#!/usr/bin/env python3
"""gen_tables.py - erzeugt die BIST-Tabellen in sw/alu_model.py neu (Option --check: nur pruefen).

SIG_C[op]      MISR-Beitrag der 131072 Woerter von op bei Startzustand 0
SIG_M          32 Spalten von L^131072 (L = ein MISR-Schritt ohne Eingabe)
SIG_D[op][k]   MISR-Beitrag der Woerter (w & m_k), Startzustand 0
SIG_K[k]       MISR-Beitrag von 131072 x m_k (konstant, fuer sa1)
ONES[op][k]    wie oft Bit k (R0..R7, N, Z, C, V) bei op gleich 1 ist
"""
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import alu_model as am  # noqa: E402


def build() -> str:
    masks = [1 << p for p in am.INJ_POS]
    sig_c, sig_d, ones = [], [], []
    for op in range(16):
        c, d, n = 0, [0] * 12, [0] * 12
        for idx in range(am.N_VEC):
            w = am.word(idx & 255, (idx >> 8) & 255, op, idx >> 16)
            c = am.misr_step(c, w)
            for k, m in enumerate(masks):
                d[k] = am.misr_step(d[k], w & m)
                n[k] += 1 if w & m else 0
        sig_c.append(c)
        sig_d.append(tuple(d))
        ones.append(tuple(n))
    sig_k = []
    for m in masks:
        s = 0
        for _ in range(am.N_VEC):
            s = am.misr_step(s, m)
        sig_k.append(s)
    cols = [1 << i for i in range(32)]           # L^1, dann 17x quadrieren -> L^131072
    cols = [am.misr_step(x, 0) for x in cols]
    for _ in range(17):
        cols = [am.mat_apply(cols, x) for x in cols]
    h = lambda t: "(" + ", ".join(f"0x{x:08X}" for x in t) + ",)"
    lines = ["SIG_C = " + h(sig_c), "SIG_M = " + h(cols),
             "SIG_D = (\n" + "".join(f"    {h(t)},\n" for t in sig_d) + ")",
             "SIG_K = " + h(sig_k),
             "ONES = (\n" + "".join(f"    {tuple(t)},\n" for t in ones) + ")"]
    return "\n".join(lines) + "\n"


def main() -> int:
    p = HERE / "alu_model.py"
    src = p.read_text()
    b = "# @@TABELLEN-BEGIN (erzeugt von sw/gen_tables.py, nicht von Hand aendern)\n"
    e = "# @@TABELLEN-END\n"
    assert src.count(b) == 1 and src.count(e) == 1, "NICHT_GEFUNDEN: Tabellen-Marker"
    i, j = src.index(b) + len(b), src.index(e)
    new = build()
    if "--check" in sys.argv:
        if src[i:j] != new:
            print("TABLES_STALE: sw/gen_tables.py ausfuehren")
            return 1
        print("TABLES_OK")
        return 0
    p.write_text(src[:i] + new + src[j:])
    print("TABLES_WRITTEN")
    return 0


if __name__ == "__main__":
    sys.exit(main())
