"""alu_model.py - Python-Modell der 8-Bit-Scheiben-ALU (21_alu8_slice, Stufe 1)

Unabhaengig vom Verilog formuliert (Ganzzahlen mit/ohne Vorzeichen). Dazu die
BIST-Vorhersage: MISR-Signatur und Stuck-at-Fehlerzahl fuer jede OP-Maske und
Injektion, ohne die 2 M Vektoren auf dem Board durchzurechnen. Das geht, weil die
MISR linear ueber GF(2) ist: sig(Folge) = M^n * sig0 XOR Beitrag(Folge), und ein
Stuck-at-Bit aendert jedes Wort um einen Summanden (w & m bzw. ~w & m).
Die Tabellen am Dateiende erzeugt sw/gen_tables.py (Pruefung: --check).
"""

N_VEC = 131072                      # Vektoren je OP: {cin, b, a}
POLY = 0x04C11DB7
SIG_INIT = 0xFFFFFFFF
OPS = ("ADD", "ADC", "SUB", "SBC", "AND", "OR", "XOR", "NOT",
       "LSL", "LSR", "ASR", "ROL", "ROR", "INC", "DEC", "PASS")
INJ_NAMES = ("R0", "R1", "R2", "R3", "R4", "R5", "R6", "R7", "N", "Z", "C", "V")
INJ_POS = tuple(range(8)) + (11, 10, 9, 8)   # Bitposition im 16-Bit-Wort {upd, N Z C V, R}


def _s8(x: int) -> int:
    return x - 256 if x & 0x80 else x


def alu(a: int, b: int, op: int, cin: int) -> tuple[int, int, int]:
    """(r, flags, upd); flags/upd als 4 Bit {N, Z, C, V}."""
    c = v = 0
    upd = 0b1100
    if op in (0, 1, 13):
        y = 1 if op == 13 else b
        k = cin if op == 1 else 0
        u = a + y + k
        c = int(u > 255)
        v = int(not -128 <= _s8(a) + _s8(y) + k <= 127)
        r, upd = u & 0xFF, 0b1111
    elif op in (2, 3, 14):
        y = 1 if op == 14 else b
        bw = (1 - cin) if op == 3 else 0
        u = a - y - bw
        c = int(u >= 0)
        v = int(not -128 <= _s8(a) - _s8(y) - bw <= 127)
        r, upd = u & 0xFF, 0b1111
    elif op == 4:
        r = a & b
    elif op == 5:
        r = a | b
    elif op == 6:
        r = a ^ b
    elif op == 7:
        r = ~a & 0xFF
    elif op == 15:
        r = a
    else:
        upd = 0b1110
        if op == 8:
            r, c = (a << 1) & 0xFF, a >> 7
        elif op == 9:
            r, c = a >> 1, a & 1
        elif op == 10:
            r, c = (a >> 1) | (a & 0x80), a & 1
        elif op == 11:
            r, c = ((a << 1) | cin) & 0xFF, a >> 7
        else:
            r, c = (a >> 1) | (cin << 7), a & 1
    flags = (int(r >= 0x80) << 3) | (int(r == 0) << 2) | (c << 1) | v
    return r, flags, upd


def word(a: int, b: int, op: int, cin: int) -> int:
    r, f, u = alu(a, b, op, cin)
    return (u << 12) | (f << 8) | r


def slices(a: int, b: int, op: int, cin: int) -> dict:
    """Sicht auf die beiden 4-Bit-Scheiben wie im Verbund (B-Auswahl, Cin, Modus)."""
    bx, ci, mode = b, 0, "add"
    if op == 1:
        ci = cin
    elif op == 2:
        bx, ci = ~b & 0xFF, 1
    elif op == 3:
        bx, ci = ~b & 0xFF, cin
    elif 4 <= op <= 7:
        mode = "log"
    elif op in (8, 11):
        bx, ci = a, (cin if op == 11 else 0)
    elif op in (9, 10, 12):
        mode = "shr"
    elif op == 13:
        bx, ci = 0, 1
    elif op == 14:
        bx = 0xFF
    elif op == 15:
        bx = 0
    r = alu(a, b, op, cin)[0]
    out = {"mode": mode}
    c_in = ci
    for name, sh in (("lo", 0), ("hi", 4)):
        an, bn, fn = (a >> sh) & 15, (bx >> sh) & 15, (r >> sh) & 15
        p = int((an ^ bn) == 15)
        g = 0
        for i in range(3, -1, -1):          # G = g3 | p3 g2 | p3 p2 g1 | p3 p2 p1 g0
            gi = (an >> i) & (bn >> i) & 1
            pp = all(((an ^ bn) >> j) & 1 for j in range(i + 1, 4))
            g |= gi & int(pp)
        cout = int(an + bn + c_in > 15) if mode == "add" else 0
        out[name] = {"a": an, "b": bn, "f": fn, "cin": c_in if mode == "add" else 0,
                     "cout": cout, "p": p, "g": g, "z": int(fn == 0)}
        c_in = cout
    out["h"] = out["lo"]["cout"]
    return out


def misr_step(sig: int, w: int) -> int:
    return (((sig << 1) & 0xFFFFFFFF) ^ (POLY if sig >> 31 else 0)) ^ w


def mat_apply(cols, x: int) -> int:
    y, i = 0, 0
    while x:
        if x & 1:
            y ^= cols[i]
        x >>= 1
        i += 1
    return y


def expected_sig(opmask: int, inj_mode: int = 0, inj_sel: int = 0) -> int:
    """Signatur, die der BIST fuer diese Maske und Injektion liefern muss."""
    on = inj_mode in (1, 2) and 0 <= inj_sel <= 11
    sig = SIG_INIT
    for op in range(16):
        if not (opmask >> op) & 1:
            continue
        c = SIG_C[op]
        if on:                               # sa0: w ^ (w&m), sa1: w ^ m ^ (w&m)
            c ^= SIG_D[op][inj_sel]
            if inj_mode == 2:
                c ^= SIG_K[inj_sel]
        sig = mat_apply(SIG_M, sig) ^ c
    return sig


def predict_errors(opmask: int, inj_mode: int = 0, inj_sel: int = 0) -> tuple[int, int]:
    """(Fehlerzahl, err_map) fuer Stuck-at am Vergleichspunkt."""
    if inj_mode not in (1, 2) or not 0 <= inj_sel <= 11:
        return 0, 0
    total, emap = 0, 0
    for op in range(16):
        if (opmask >> op) & 1:
            ones = ONES[op][inj_sel]
            n = ones if inj_mode == 1 else N_VEC - ones
            total += n
            emap |= (1 if n else 0) << op
    return total, emap


def first_error(opmask: int, inj_mode: int, inj_sel: int):
    """(first_in, first_out) wie ST_FIRST_IN/ST_FIRST_OUT, oder None."""
    if inj_mode not in (1, 2) or not 0 <= inj_sel <= 11:
        return None
    m = 1 << INJ_POS[inj_sel]
    for op in range(16):
        if not (opmask >> op) & 1:
            continue
        ones = ONES[op][inj_sel]
        if (inj_mode == 1 and ones == 0) or (inj_mode == 2 and ones == N_VEC):
            continue
        for idx in range(N_VEC):
            a, b, cin = idx & 255, (idx >> 8) & 255, idx >> 16
            w = word(a, b, op, cin)
            got = (w & ~m) if inj_mode == 1 else (w | m)
            if got != w:
                return (cin << 20) | (op << 16) | (b << 8) | a, (w << 16) | got
    return None


# @@TABELLEN-BEGIN (erzeugt von sw/gen_tables.py, nicht von Hand aendern)
SIG_C = (0xA0FCA3F6, 0x52C7A449, 0x1312270B, 0x863871DC, 0xED4CDAF9, 0xB769A2E7, 0xA3324185, 0x80DCC2F2, 0x08055787, 0x3D37B351, 0x5D55D537, 0xA4829EB6, 0xF26E1615, 0xAB07E17F, 0x7A243AEB, 0x373E8234,)
SIG_M = (0x58F46C0C, 0xB1E8D818, 0x6710AD87, 0xCE215B0E, 0x9883ABAB, 0x35C64AE1, 0x6B8C95C2, 0xD7192B84, 0xAAF34ABF, 0x512788C9, 0xA24F1192, 0x405F3E93, 0x80BE7D26, 0x05BDE7FB, 0x0B7BCFF6, 0x16F79FEC, 0x2DEF3FD8, 0x5BDE7FB0, 0xB7BCFF60, 0x6BB8E377, 0xD771C6EE, 0xAA22906B, 0x50843D61, 0xA1087AC2, 0x46D1E833, 0x8DA3D066, 0x1F86BD7B, 0x3F0D7AF6, 0x7E1AF5EC, 0xFC35EBD8, 0xFCAACA07, 0xFD9489B9,)
SIG_D = (
    (0x19FF5260, 0x32B639A7, 0x081F6148, 0xF7C2691E, 0x503A9EB0, 0x5A5F6FA5, 0x79E4DAD4, 0xAE11EC06, 0xCE9416B6, 0x7A526AB3, 0x7B42F402, 0xEDB96D77,),
    (0xB5D3C64D, 0x8B8E0B49, 0x296A9DC1, 0x429274E6, 0xB18EB567, 0x06A6C693, 0x42EAC631, 0xCB9E1D85, 0x8CED4334, 0x2EC89619, 0xF12E4657, 0xE1F05980,),
    (0x19FF5260, 0x7040F6EE, 0xAC80A300, 0x421A1E11, 0x3101AB8E, 0xF47339F3, 0x405F3E78, 0x908C3FA4, 0x2A0A0A4F, 0xD186D259, 0x78F64743, 0x8929D0B0,),
    (0x7E3F16DB, 0x3506E9B6, 0x969F1C84, 0x49B9CA8B, 0x57281AE6, 0x20F648E0, 0x2B078455, 0x29FFF1F3, 0x967D245E, 0xE2E79E62, 0x918C923E, 0x09D2B5CC,),
    (0x610958D5, 0x0A60DECB, 0xCCC5B9E3, 0xA4B0AEBB, 0xFCF5C74A, 0x5C52E50E, 0xB31F1F7F, 0x85DBF775, 0x7BB79AE8, 0x08FF94EF, 0x00000000, 0x00000000,),
    (0x78F60AB5, 0xFAC456C6, 0x7194B6FD, 0x53C5FA67, 0x5585B982, 0xFA77CCAC, 0xF435D299, 0x43C610C8, 0x2F657A5C, 0x2B15F0DB, 0x00000000, 0x00000000,),
    (0x19FF5260, 0xF0A4880D, 0xBD510F1E, 0xF77554DC, 0xA9707EC8, 0xA62529A2, 0x472ACDE6, 0xC61DE7BD, 0x54D2E0B4, 0xD186D259, 0x00000000, 0x00000000,),
    (0x71086B89, 0x405F9171, 0xAA33D728, 0x44A0A8B7, 0xBB27C6FE, 0x6AE7EED9, 0xDA7B4EFA, 0x0E0EE7E6, 0xE0EE7E60, 0xB1383738, 0x00000000, 0x00000000,),
    (0x00000000, 0x71086B89, 0xA24F4663, 0x15467AE5, 0x0280C36A, 0x61CCA9F4, 0xF34BAECC, 0xFD3F66BF, 0xEBB9D64D, 0x484CA0A8, 0x08D919DF, 0x00000000,),
    (0x69A396F5, 0xC601570F, 0x82C0BE01, 0x18732A7D, 0x3CD2EBB3, 0x7E7F9EC2, 0x2183008D, 0x00000000, 0x00000000, 0x8F06D724, 0xEC1E8950, 0x00000000,),
    (0x69A396F5, 0xC601570F, 0x82C0BE01, 0x18732A7D, 0x3CD2EBB3, 0x7E7F9EC2, 0x2183008D, 0x4306011A, 0x2364677C, 0x8F06D724, 0xEC1E8950, 0x00000000,),
    (0xAC2C942D, 0x71086B89, 0xA24F4663, 0x15467AE5, 0x0280C36A, 0x61CCA9F4, 0xF34BAECC, 0xFD3F66BF, 0xEBB9D64D, 0x48E7FDB4, 0x08D919DF, 0x00000000,),
    (0x69A396F5, 0xC601570F, 0x82C0BE01, 0x18732A7D, 0x3CD2EBB3, 0x7E7F9EC2, 0x2183008D, 0x745BF035, 0x5BF85355, 0x6FFCD100, 0xEC1E8950, 0x00000000,),
    (0x71086B89, 0xA24F4663, 0x15467AE5, 0x0280C36A, 0x61CCA9F4, 0xF34BAECC, 0xFD3F66BF, 0x860C0234, 0x46C8CEF8, 0xB1383738, 0x589C1B9C, 0xA29B1625,),
    (0x71086B89, 0x3157FAF8, 0x77E98F15, 0xE5D01382, 0xD652717B, 0xA4514008, 0x4BB9D403, 0x4A0F950F, 0xB3FD262C, 0x86BD4671, 0xB65FC036, 0xD32D05C9,),
    (0xBAE4BB1F, 0xD3472DEA, 0x88C3B3A9, 0x014061B5, 0x30E654FA, 0x79A5D766, 0xFCFF3D84, 0x4306011A, 0x2364677C, 0x09BB9155, 0x00000000, 0x00000000,),
)
SIG_K = (0xCBECD096, 0x9318BC9B, 0x22F06481, 0x45E0C902, 0x8BC19204, 0x134239BF, 0x2684737E, 0x4D08E6FC, 0xC38A191C, 0x61C50C8E, 0x30E28647, 0x9A11CDF8,)
ONES = (
    (65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 512, 65280, 32768),
    (65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 512, 65536, 32768),
    (65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 512, 65792, 32768),
    (65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 512, 65536, 32768),
    (32768, 32768, 32768, 32768, 32768, 32768, 32768, 32768, 32768, 13122, 0, 0),
    (98304, 98304, 98304, 98304, 98304, 98304, 98304, 98304, 98304, 2, 0, 0),
    (65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 512, 0, 0),
    (65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 512, 0, 0),
    (0, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 1024, 65536, 0),
    (65536, 65536, 65536, 65536, 65536, 65536, 65536, 0, 0, 1024, 65536, 0),
    (65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 1024, 65536, 0),
    (65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 512, 65536, 0),
    (65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 512, 65536, 0),
    (65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 512, 512, 512),
    (65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 512, 130560, 512),
    (65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 65536, 512, 0, 0),
)
# @@TABELLEN-END
