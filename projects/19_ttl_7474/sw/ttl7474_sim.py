#!/usr/bin/env python3
"""ttl7474_sim.py - taktgenaues Python-Modell von axi_ttl_7474 (fuer --mock und Tests).

Bildet ttl_7474_core, ttl7474_nand, ttl7474_beh, evt_detect und evt_log Takt fuer Takt
nach (gleicher xorshift64-Startwert, gleiche Registerkarte). Jeder AXI-Zugriff laesst
die Zeit um step_per_access Takte weiterlaufen (am Board liegen ~1-3 us dazwischen).
"""
from __future__ import annotations

M64 = (1 << 64) - 1
OSC_LIM = 256
G_INIT = (0, 1, 1, 1, 0, 1)          # G1..G6 im Ruhezustand (CP=0, D=0, Q=0)
M14 = 0x3FFF                          # Laufzeitkette je Gatter (ttl7474_nand.v, ab 0x1902)


class Nand:
    """Eine 7474-Haelfte (ttl7474_nand.v): Gatterwerte g, Transportkette dl, Traegheitszaehler cnt.

    Ab 0x1903 hat jedes Gatter eine eigene Laufzeit steigend (nr) und fallend (nf). Die
    Konfiguration ist registriert und wirkt einen Takt nach dem Schreiben (wie im RTL)."""

    def __init__(self):
        self.g = list(G_INIT)
        self.dl = [M14 if v else 0 for v in G_INIT]
        self.cnt = [0] * 6
        self.inert, self.nr, self.nf = 0, (1,) * 6, (1,) * 6
        self.cfg_q = (0, (1,) * 6, (1,) * 6)

    def stable(self, nx):
        if tuple(self.g) != nx:
            return 0
        if self.inert:
            return 1
        for k in range(6):
            m = (1 << (max(self.nr[k], self.nf[k]) - 1)) - 1
            if (self.dl[k] ^ (M14 if self.g[k] else 0)) & m:
                return 0
        return 1

    def _tap(self, k, n, nx):
        return nx[k] if n == 1 else (self.dl[k] >> (n - 2)) & 1

    def clock(self, nx, cfg_in, gstep, hold):
        cfg = (self.inert, self.nr, self.nf)
        if cfg != self.cfg_q:
            self.dl = [M14 if v else 0 for v in self.g]
            self.cnt = [0] * 6
        elif gstep:
            g = list(self.g)
            for k in range(6):
                if (hold >> k) & 1:
                    continue
                nr, nf = self.nr[k], self.nf[k]
                if self.inert:
                    if nx[k] == self.g[k]:
                        self.cnt[k] = 0
                    elif self.cnt[k] + 1 >= (nr if nx[k] else nf):
                        g[k], self.cnt[k] = nx[k], 0
                    else:
                        self.cnt[k] += 1
                else:
                    tr, tf = self._tap(k, nr, nx), self._tap(k, nf, nx)
                    g[k] = (tr | tf) if nr <= nf else (tr & tf)
                    self.dl[k] = ((self.dl[k] << 1) | nx[k]) & M14
            self.g = g
        self.cfg_q = cfg
        self.inert, self.nr, self.nf = cfg_in


def nand_next(g, d, cp, pre, clr):
    """Naechster Zustand der 6 NAND3 (Index 0..5 = G1..G6, 4 = Q, 5 = /Q)."""
    return (1 - (pre & g[3] & g[1]), 1 - (g[0] & clr & cp), 1 - (g[1] & cp & g[3]),
            1 - (g[2] & clr & d), 1 - (pre & g[1] & g[5]), 1 - (g[4] & g[2] & clr))


class Beh:
    """Verhaltensmodell einer 7474-Haelfte (ttl7474_beh.v)."""

    def __init__(self):
        self.q_s = self.d_prev = self.cp_prev = self.hold_armed = 0
        self.d_age = self.clk_age = 0xFF
        self._nxt = None

    def comb(self, d, cp, pre, clr, policy, su_w, ho_w, rnd):
        async_on = (not pre) or (not clr)
        edge = bool(cp and not self.cp_prev and not async_on)
        d_chg = d != self.d_prev
        age = 0 if d_chg else self.d_age
        su = int(edge and su_w != 0 and age < su_w)
        ho = int(bool(self.hold_armed and not async_on and d_chg and self.clk_age <= ho_w))
        vval = {1: 0, 2: 1, 3: rnd}.get(policy, self.q_s)
        if not clr:
            q_nxt = 0
        elif not pre:
            q_nxt = 1
        elif ho:
            q_nxt = vval
        elif edge:
            q_nxt = vval if su else d
        else:
            q_nxt = self.q_s
        q = 1 if not pre else (0 if not clr else self.q_s)
        q_n = 1 if not clr else (0 if not pre else 1 - self.q_s)
        self._nxt = (q_nxt, d, cp, edge, d_chg, su, ho, ho_w)
        return q, q_n, su, ho

    def update(self):
        q_nxt, d, cp, edge, d_chg, su, ho, ho_w = self._nxt
        clk_age = self.clk_age
        self.q_s, self.d_prev, self.cp_prev = q_nxt, d, cp
        if d_chg:
            self.d_age = 1
        elif self.d_age != 0xFF:
            self.d_age += 1
        if edge:
            self.clk_age = 1
            self.hold_armed = int(ho_w != 0 and not su)
        else:
            if clk_age != 0xFF:
                self.clk_age = clk_age + 1
            if ho or clk_age >= ho_w:
                self.hold_armed = 0


class Ttl7474Sim:
    """Registermodell von axi_ttl_7474 mit rd32/wr32 wie fpga_common.DevMemRegFile."""

    def __init__(self, hw_version: int = 0x19010000, step_per_access: int = 300):
        self.hw_version = hw_version
        self.step_per_access = step_per_access
        self.build_ts = 0x2E3A5ACF
        # AXI-Register
        self.ctrl, self.pins, self.setup_win, self.hold_win = 0x40, 0xCC, 0, 0
        self.stim_off, self.stim_d = 0, 0
        self.pulse = {}
        self.event_seq = 0
        # Kern
        self.s1 = self.s2 = 0xCC
        self.rng = 0x9E3779B97F4A7C15
        self.dly = 0
        self.gd_en, self.gd = 0, 0       # GDLY 0x40 (ab 0x1903)
        self.nand = [Nand(), Nand()]
        self.g1_q = tuple(G_INIT)
        self.osc_lim = OSC_LIM
        self.beh = [Beh(), Beh()]
        self.step_cnt = self.sr_cnt = 0
        self.viol_tgl = self.mism_tgl = 0
        self.viol_cnt = self.mism_cnt = 0
        self._soft_reset_core()
        # Event-Log
        self.armed, self.prev_status, self.wr_pending = 0, 0, None
        self._log_reset()

    @property
    def g(self):
        return [self.nand[0].g, self.nand[1].g]

    def gn(self) -> int:
        """Zeitbasis in Schritten: CTRL[15:12] (0 = 1), mit Laufzeit je Gatter fest 4."""
        return 4 if self.gd_en else (self.dly or 1)

    def nand_cfg(self):
        """(inert, nr, nf) je Gatter wie die Eingaenge von ttl7474_nand.v."""
        inert = (self.ctrl >> 7) & 1
        if self.gd_en:
            nr = tuple(((self.gd >> (4 * k)) & 3) + 1 for k in range(6))
            nf = tuple(((self.gd >> (4 * k + 2)) & 3) + 1 for k in range(6))
            return inert, nr, nf
        return inert, (self.dly or 1,) * 6, (self.dly or 1,) * 6

    def _soft_reset_core(self):
        self.qs = [0, 1, 0, 1]                      # q1s q1ns q2s q2ns
        self.step_cnt = 0
        self.unst = [0, 0]
        self.settle_last = self.settle_max = 0
        self.viol_flag = self.mism_flag = self.osc_flag = 0
        self.mism_prev = self.osc_prev = 0
        self.m_s = [0, 0]
        self.st_state = self.st_t = self.st_td = self.st_te = self.st_end = 0
        self.st_dv = self.st_clk = self.st_dtgt = 0
        self.stim_busy = self.stim_done = self.stim_su = self.stim_ho = 0
        self.stim_qb = self.stim_qg = self.stim_osc = self.stim_settle = 0
        self._prof_reset()

    def _prof_reset(self):
        """Unruhe-Profil von FF1 (ab 0x1904): Wechsel je Gatter, letzte Wechsel, Schritte mit G2 = 0."""
        self.prof_tg = [0] * 6
        self.prof_t_in = self.prof_t_out = self.prof_g2lo = 0

    def _log_reset(self):
        self.tick = 0
        self.fifo = []
        self.overflow = 0
        self.dropped = 0

    # ---------------- ein Takt ----------------
    def _status_word(self, st, q1b, q2b, osc):
        return (self.qs[0] | self.qs[1] << 1 | self.qs[2] << 2 | self.qs[3] << 3 | q1b << 4 | q2b << 5
                | (1 - st[0]) << 6 | (1 - st[1]) << 7 | osc[0] << 8 | osc[1] << 9 | self.viol_flag << 10
                | self.mism_flag << 11 | self.viol_tgl << 12 | self.mism_tgl << 13
                | ((self.ctrl >> 2) & 1) << 14 | self.stim_busy << 15)

    def _comb(self):
        p = self.pulse
        ctrl = self.ctrl
        policy, chain, jit_en, jit_p, gate_run = ctrl & 3, (ctrl >> 2) & 1, (ctrl >> 3) & 1, (ctrl >> 4) & 3, (ctrl >> 6) & 1
        soft = p.get("soft_reset", 0)
        pin = self.s2
        bit = lambda n: (pin >> n) & 1  # noqa: E731
        clr_force = soft or self.sr_cnt != 0
        clr1, clr2 = bit(3) & (not clr_force), bit(7) & (not clr_force)
        act = self.st_state != 0
        d1 = self.st_dv if act else bit(0)
        cp1 = int((self.st_clk if act else bit(1)) or self.step_cnt != 0)
        cp2 = cp1 if chain else bit(5)
        g1, g2 = self.g
        d2g = g1[4] if chain else bit(4)
        rnd63, rnd62 = (self.rng >> 63) & 1, (self.rng >> 62) & 1
        q1b, q1nb, su1, ho1 = self.beh[0].comb(d1, cp1, bit(2), int(clr1), policy, self.setup_win, self.hold_win, rnd63)
        d2b = q1b if chain else bit(4)
        q2b, q2nb, su2, ho2 = self.beh[1].comb(d2b, cp2, bit(6), int(clr2), policy, self.setup_win, self.hold_win, rnd62)
        r = [(self.rng >> s) & 0xFFF for s in (0, 12, 24, 36)]
        hold = r[0] & (r[1] if jit_p >= 1 else 0xFFF) & (r[2] if jit_p >= 2 else 0xFFF) & (r[3] if jit_p == 3 else 0xFFF)
        hold = hold if jit_en else 0
        n1 = nand_next(g1, d1, cp1, bit(2), int(clr1))
        n2 = nand_next(g2, d2g, cp2, bit(6), int(clr2))
        st = (self.nand[0].stable(n1), self.nand[1].stable(n2))
        lim = self.osc_lim            # registriert wie in ttl_7474_core.v (ab 0x19020001)
        osc = (int(self.unst[0] >= lim), int(self.unst[1] >= lim))
        m1 = int((g1[4], g1[5]) != (q1b, q1nb)) if st[0] else self.m_s[0]
        m2 = int((g2[4], g2[5]) != (q2b, q2nb)) if st[1] else self.m_s[1]
        mism = int(gate_run and (m1 or m2))
        c = dict(soft=soft, gstep=int(gate_run or p.get("gate_step", 0)), hold=hold, n=(n1, n2), st=st,
                 osc=osc, m=(m1, m2), mism=mism, viol=int(su1 or ho1 or su2 or ho2), su1=su1, ho1=ho1,
                 q1b=q1b, q2b=q2b, d=(d1, d2g), cp=(cp1, cp2))
        c["status"] = self._status_word(st, q1b, q2b, osc)
        return c

    def _clock(self):
        c = self._comb()
        p = self.pulse
        soft = c["soft"]
        # evt_detect / evt_log (rst_n des Logs = ARESETN && !soft_reset)
        wr = self.wr_pending
        self.wr_pending = None
        if soft:
            self._log_reset()
        else:
            do_pop = p.get("evt_pop", 0) and self.fifo and not p.get("evt_clr", 0)
            if p.get("evt_clr", 0):
                self.fifo, self.overflow, self.dropped = [], 0, 0
            else:
                if do_pop:
                    self.fifo.pop(0)
                if wr is not None:
                    if len(self.fifo) < 64:
                        self.fifo.append((self.tick, wr))
                    else:
                        self.overflow = 1
                        self.dropped = min(self.dropped + 1, 0xFFFF)
            self.tick = (self.tick + 1) & 0xFFFFFFFF
        if wr is not None:
            self.event_seq = (self.event_seq + 1) & 0xFFFF
        arm = not soft
        if not arm:
            self.armed, self.prev_status = 0, c["status"]
        elif not self.armed:
            self.armed, self.prev_status = 1, c["status"]
        elif c["status"] != self.prev_status:
            self.prev_status = c["status"]
            self.wr_pending = (self.event_seq << 16) | c["status"]
        # Gatter und Verhaltensmodell (nur rst_n)
        for i in (0, 1):
            self.nand[i].clock(c["n"][i], self.nand_cfg(), c["gstep"],
                               (c["hold"] >> (6 * i)) & 0x3F)
        self.beh[0].update()
        self.beh[1].update()
        self.osc_lim = OSC_LIM * self.gn()
        mprev = self.mism_prev
        # Block mit rst_c
        if soft:
            self._soft_reset_core()
        else:
            self._clock_core(c)
        # Block mit rst_n
        self.s1, self.s2 = self.pins, self.s1
        self.sr_cnt = 8 * self.gn() if soft else max(self.sr_cnt - 1, 0)
        x1 = self.rng ^ ((self.rng << 13) & M64)
        x2 = x1 ^ (x1 >> 7)
        self.rng = x2 ^ ((x2 << 17) & M64)
        new_mism = c["mism"] and not mprev and not soft
        if c["viol"] and not soft:
            self.viol_tgl ^= 1
        if new_mism:
            self.mism_tgl ^= 1
        if p.get("clear_cnt", 0):
            self.viol_cnt = self.mism_cnt = 0
        else:
            if c["viol"] and not soft:
                self.viol_cnt = (self.viol_cnt + 1) & 0xFFFFFFFF
            if new_mism:
                self.mism_cnt = (self.mism_cnt + 1) & 0xFFFFFFFF
        self.pulse = {}

    def _clock_core(self, c):
        p = self.pulse
        st = c["st"]                # Gatter sind schon weitergeschaltet: _g_prev = Stand vor dem Takt
        if st[0]:
            self.qs[0], self.qs[1] = self._g_prev[0][4], self._g_prev[0][5]
        if st[1]:
            self.qs[2], self.qs[3] = self._g_prev[1][4], self._g_prev[1][5]
        if p.get("step_clk", 0):
            self.step_cnt = 8
        elif self.step_cnt:
            self.step_cnt -= 1
        if st[0]:
            if self.unst[0]:
                self.settle_last = self.unst[0]
                self.settle_max = max(self.settle_max, self.unst[0])
            self.unst[0] = 0
        elif c["gstep"] and self.unst[0] != 0xFFFF:
            self.unst[0] += 1
        if st[1]:
            self.unst[1] = 0
        elif c["gstep"] and self.unst[1] != 0xFFFF:
            self.unst[1] += 1
        osc_any = c["osc"][0] or c["osc"][1]
        if c["viol"]:
            self.viol_flag = 1
        if c["mism"] and not self.mism_prev:
            self.mism_flag = 1
        if osc_any and not self.osc_prev:
            self.osc_flag = 1
        self.mism_prev, self.osc_prev = c["mism"], int(osc_any)
        self.m_s = list(c["m"])
        if p.get("clear_cnt", 0):
            self.viol_flag = self.mism_flag = self.osc_flag = 0
            self.settle_max = 0
        if self.st_state == 0:
            if p.get("stim_arm", 0):
                off = self.stim_off - 256 if self.stim_off & 0x80 else self.stim_off
                a = abs(off)
                self.st_dtgt, self.st_dv, self.st_clk, self.st_t = self.stim_d, 1 - self.stim_d, 0, 0
                self.st_td, self.st_te = (0, a) if off < 0 else (a, 0)
                self.st_end = a + 48 + 16 * self.gn()
                self.stim_busy, self.stim_done, self.stim_su, self.stim_ho = 1, 0, 0, 0
                self.stim_settle, self.st_state = 0, 1
                self._prof_reset()
        elif self.st_state == 1:
            if self.st_t == 15 + 16 * self.gn():
                self.st_t, self.st_state = 0, 2
            else:
                self.st_t += 1
        else:
            t = self.st_t
            self.st_t += 1
            if t == self.st_td:
                self.st_dv = self.st_dtgt
            if t == self.st_te:
                self.st_clk = 1
            if c["su1"]:
                self.stim_su = 1
            if c["ho1"]:
                self.stim_ho = 1
            if not st[0] and self.stim_settle != 0xFFFF:
                self.stim_settle += 1
            g = self._g_prev[0]
            if not st[0] and not g[1] and self.prof_g2lo != 0xFFFF:
                self.prof_g2lo += 1
            chg = [g[k] != self.g1_q[k] for k in range(6)]
            if any(chg[:4]):
                self.prof_t_in = t
            if any(chg[4:]):
                self.prof_t_out = t
            for k in range(6):
                if chg[k] and self.prof_tg[k] != 31:
                    self.prof_tg[k] += 1
            if t == self.st_end:
                self.st_state, self.stim_busy, self.stim_done = 0, 0, 1
                self.stim_qb, self.stim_qg, self.stim_osc = c["q1b"], self._g_prev[0][4], 1 - st[0]

    # ---------------- AXI ----------------
    def run(self, n: int) -> None:
        for _ in range(n):
            self._g_prev = (tuple(self.g[0]), tuple(self.g[1]))
            self._clock()
            self.g1_q = self._g_prev[0]          # wie g1_q <= g1 im Kern (jeden Takt)

    def wr32(self, off: int, val: int) -> None:
        val &= 0xFFFFFFFF
        a = off & 0x7C
        if a == 0x00:
            self.ctrl, self.dly = val & 0xFF, (val >> 12) & 0xF
            for b, k in ((8, "soft_reset"), (9, "clear_cnt"), (10, "step_clk"), (11, "gate_step")):
                if (val >> b) & 1:
                    self.pulse[k] = 1
        elif a == 0x04:
            self.pins, self.setup_win, self.hold_win = val & 0xFF, (val >> 8) & 0xF, (val >> 12) & 0xF
        elif a == 0x2C:
            if val & 1:
                self.pulse["evt_pop"] = 1
            if val & 2:
                self.pulse["evt_clr"] = 1
        elif a == 0x40:
            self.gd_en, self.gd = (val >> 31) & 1, val & 0xFFFFFF
        elif a == 0x34:
            self.stim_off, self.stim_d = val & 0xFF, (val >> 8) & 1
            if (val >> 9) & 1:
                self.pulse["stim_arm"] = 1
        self.run(self.step_per_access)

    def rd32(self, off: int) -> int:
        self.run(self.step_per_access)
        a = off & 0x7C
        c = self._comb()
        g1, g2 = self.g
        if a == 0x00:
            return self.dly << 12 | self.ctrl
        if a == 0x04:
            return self.hold_win << 12 | self.setup_win << 8 | self.pins
        if a == 0x08:
            return self.event_seq << 16 | c["status"]
        if a == 0x0C:
            gv = lambda g: sum(b << k for k, b in enumerate(g))  # noqa: E731
            eff = c["d"][0] | c["cp"][0] << 1 | c["d"][1] << 2 | c["cp"][1] << 3
            return (self.osc_flag << 31 | eff << 24 | c["st"][1] << 17 | c["st"][0] << 16
                    | gv(g2) << 8 | gv(g1))
        if a == 0x10:
            return self.viol_cnt
        if a == 0x14:
            return self.mism_cnt
        if a == 0x18:
            return self.hw_version
        if a == 0x1C:
            return self.build_ts
        if a == 0x20:
            return self.dropped << 16 | self.overflow << 15 | len(self.fifo)
        if a == 0x24:
            return self.fifo[0][0] if self.fifo else 0
        if a == 0x28:
            return self.fifo[0][1] if self.fifo else 0
        if a == 0x30:
            return self.tick
        if a == 0x34:
            return self.stim_d << 8 | self.stim_off
        if a == 0x38:
            return (self.stim_settle << 16 | self.stim_off << 8 | self.stim_osc << 6 | self.stim_qg << 5
                    | self.stim_qb << 4 | self.stim_ho << 3 | self.stim_su << 2 | self.stim_busy << 1
                    | self.stim_done)
        if a == 0x3C:
            return self.settle_max << 16 | self.settle_last
        if a == 0x40:
            return self.gd_en << 31 | self.gd
        if a == 0x44:
            return sum(v << (5 * k) for k, v in enumerate(self.prof_tg))
        if a == 0x48:
            return self.prof_t_out << 16 | self.prof_t_in
        if a == 0x4C:
            return self.prof_g2lo
        return 0

    def close(self) -> None:
        pass
