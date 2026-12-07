#!/usr/bin/env python3
"""Playwright-Screenshot-Hook fuer 19_ttl_7474 (Mock und Board liefern dieselben Werte)."""
from typing import Any

SHOT_IDS = ["01", "02", "03", "04", "05", "06", "07", "08", "09", "10"]
DEFAULT_MIN_HISTORY = 3

READ_UI_JS = """() => ({
  hwText: document.getElementById('hw-badge')?.textContent || '',
  swText: document.getElementById('sw-badge')?.textContent || '',
  histLen: (typeof histCount === 'number') ? histCount : 0,
  st: (typeof state !== 'undefined' && state.st) ? state.st : null,
  ff: (typeof state !== 'undefined') ? state.ff : 0,
  pill: document.getElementById('hdr-pill')?.textContent || '',
  foot: document.getElementById('nd-foot')?.textContent || '',
  gvals: [0, 1, 2, 3, 4, 5].map(i => Number(document.getElementById('gval-' + i)?.textContent ?? -1)),
  orange: [0, 1, 2, 3, 4, 5].filter(i => document.getElementById('gbody-' + i)?.getAttribute('stroke') === '#f59e0b'),
  pattern: document.getElementById('stim-res')?.dataset.pattern || '',
  tau: Number(document.getElementById('meta-res')?.dataset.tau || 0),
  metaText: document.getElementById('meta-res')?.textContent || '',
  profText: document.getElementById('meta-prof')?.textContent || '',
  gdDim: document.getElementById('gd-grid')?.classList.contains('dim') ?? null,
  gdSel: [0, 1, 2, 3, 4, 5].map(k => [Number(document.getElementById(`gd-${k}-r`)?.value), Number(document.getElementById(`gd-${k}-f`)?.value)]),
  bars: document.querySelectorAll('#hist-svg .hbar').length
})"""


def nand_next(g, d, cp, pre, clr):
    return [1 - (pre & g[3] & g[1]), 1 - (g[0] & clr & cp), 1 - (g[1] & cp & g[3]),
            1 - (g[2] & clr & d), 1 - (pre & g[1] & g[5]), 1 - (g[4] & g[2] & clr)]


def _gates(snap: dict[str, Any]) -> tuple[list[int], list[int]]:
    st = snap.get("st") or {}
    ff = snap.get("ff", 1)
    g = st.get("g1" if ff == 1 else "g2") or []
    p, e = st.get("pins", {}), st.get("eff", {})
    k = "1" if ff == 1 else "2"
    nxt = nand_next(g, e.get("d" + k, 0), e.get("cp" + k, 0), p.get(f"pre{k}_n", 1), p.get(f"clr{k}_n", 1))
    assert snap.get("gvals") == g, f"Schaltbild {snap.get('gvals')} != API {g}"
    return g, nxt


def _v_rest(snap, _st):
    g, nxt = _gates(snap)
    assert g == nxt and g == [0, 1, 1, 1, 0, 1], f"Ruhezustand erwartet, G={g}"
    assert snap["gdDim"] is True and snap["gdSel"] == [[1, 1]] * 6, ("je Gatter aus: Auswahl 1/1 und abgeblendet", snap["gdDim"], snap["gdSel"])
    return "Ruhezustand FF1: G1..G6=011101, Q=0, beide Modelle gleich; je Gatter aus (1/1, abgeblendet)"


def _v_capture(snap, _st):
    g, nxt = _gates(snap)
    s = snap["st"]["status"]
    assert g == nxt and g[4] == 1 and g[5] == 0 and s["q1b"] == 1, f"Q1=1 erwartet, G={g}, V={s['q1b']}"
    return f"D1=1, dann CP1: beide Modelle Q1=1, G1..G6={''.join(map(str, g))}"


def _v_step(snap, _st):
    g, nxt = _gates(snap)
    assert g != nxt and snap["orange"], f"unruhiger Zustand mit aktiven Gattern erwartet, G={g}"
    assert snap["st"]["gate_run"] == 0, "Gatter sollten eingefroren sein"
    return f"Einzelschritt: G={''.join(map(str, g))}, naechster Schritt schaltet {', '.join(f'G{i + 1}' for i in snap['orange'])}"


def _v_race(snap, _st):
    assert snap["st"]["osc_flag"] == 1 and snap["pill"] == "SCHWINGT", f"Schwingen erwartet: {snap['pill']}"
    return "Rennen D1+CP1 in einem Zugriff: Ausgangs-Latch schwingt (osc_flag)"


def _v_sweep(snap, _st):
    assert snap["pattern"] == "NNNNXAAA", f"Sweep-Muster {snap['pattern']!r} != 'NNNNXAAA'"
    return "Sweep D->1, offset -4..+3: Gatter NNNNXAAA (Setup 1 Schritt, Hold 0)"


def _v_meta(snap, _st):
    assert snap["bars"] >= 8 and 1.5 < snap["tau"] < 4.0, f"Histogramm/tau unplausibel: {snap['bars']} / {snap['tau']}"
    assert "ungelöst: 0" in snap["metaText"], snap["metaText"]
    return f"Metastabilitaet, Jitter p=1/4: {snap['metaText']}"


def _v_chain(snap, _st):
    s = snap["st"]
    assert s["chain"] == 1 and snap["ff"] == 2, "Kette und FF2-Ansicht erwartet"
    assert s["g1"][4] == 1 and s["g2"][4] == 1 and s["status"]["q2b"] == 1, f"Q1=Q2=1 erwartet: {s['g1']} {s['g2']}"
    return "Kette FF1->FF2 nach zwei CP1-Pulsen: Q1=Q2=1, Ansicht FF2"


def _v_inert(snap, _st):
    s = snap["st"]
    want = "N" * 16 + "X" + "A" * 12
    assert s["gate_n"] == 4 and s["gate_inert"] == 1, f"Laufzeit 4 + Traegheit erwartet: {s['gate_n']} / {s['gate_inert']}"
    assert snap["pattern"] == want, f"Sweep-Muster {snap['pattern']!r} != {want!r}"
    assert snap["bars"] >= 5 and snap["tau"] > 0 and "ungelöst: 0" in snap["metaText"], snap["metaText"]
    return f"Laufzeit 4, Traegheit: Sweep -16..+12 nur Offset 0 schwingt; {snap['metaText']}"


def _v_gd(snap, _st):
    s = snap["st"]
    want = "N" * 5 + "X" + "A" * 11
    assert s["gate_gd_en"] == 1 and s["gate_gd"][3] == [1, 4], f"G4 1/4 erwartet: {s['gate_gd']}"
    assert snap["gdDim"] is False and snap["gdSel"] == s["gate_gd"], ("Auswahl = Board, nicht abgeblendet", snap["gdDim"], snap["gdSel"])
    assert snap["pattern"] == want, f"Sweep-Muster {snap['pattern']!r} != {want!r}"
    assert "bei Offset -3" in snap["metaText"] and "ungelöst: 0" in snap["metaText"], snap["metaText"]
    assert snap["bars"] >= 3 and snap["tau"] > 0, snap["metaText"]
    return f"G4 steigend 1 / fallend 4: Rennfenster bei -3; {snap['metaText']}"


def _v_prof(snap, _st):
    import re
    s, t = snap["st"], snap["profText"]
    assert s["gate_gd_en"] == 1 and s["gate_gd"][4] == [3, 3], f"G5 3/3 erwartet: {s['gate_gd']}"
    m = re.search(r"Wechsel G1…G6 ([\d. ]+) · Eingangslatch ruhig nach ([\d.]+), Ausgang \+([\d.]+)", t)
    assert m, f"Profilzeile fehlt: {t!r}"
    tg = [float(x) for x in m.group(1).split()]
    assert len(tg) == 6 and tg[2] + tg[3] > tg[4] + tg[5], f"Eingangslatch sollte oefter wechseln: {tg}"
    assert float(m.group(3)) > 3.0, f"Ausgang mit G5 3/3 sollte > 3 Takte nach dem Eingang ruhig werden: {t}"
    assert "bei Offset 0" in snap["metaText"] and "ungelöst: 0" in snap["metaText"], snap["metaText"]
    return f"Unruhe-Profil G5 3/3: {t}"


def _unfreeze(page) -> None:
    if page.evaluate("() => Boolean(state.frozen)"):
        page.click("#btn-freeze")
        page.wait_for_timeout(100)


def _post(page, url: str, body: dict) -> None:
    page.evaluate("([u, b]) => postJson(u, b)", [url, body])


def run_shots(page, ctx: dict[str, Any]) -> None:
    want = ctx.get("want_shot", lambda _s: True)
    save = ctx["freeze_and_save"]
    ms = 450 if ctx.get("is_live") else 250
    page.goto(ctx["base_url"], wait_until="domcontentloaded", timeout=15000)
    page.wait_for_selector("#btn-freeze", timeout=10000)
    if callable(ctx.get("wait_ready")):
        ctx["wait_ready"](page, min_history=0)

    def base() -> None:
        _unfreeze(page)
        _post(page, "/api/ctrl", {"soft_reset": 1, "clear_cnt": 1, "chain": 0, "jit_en": 0, "jit_p": 1,
                                  "gate_run": 1, "viol_policy": 0, "gate_dly": 0, "gate_inert": 0,
                                  "gate_gd_en": 0, "gate_gd": [[1, 1]] * 6})
        _post(page, "/api/pins", {"pre1_n": 1, "clr1_n": 1, "pre2_n": 1, "clr2_n": 1, "d1": 0, "cp1": 0,
                                  "d2": 0, "cp2": 0, "setup_win": 0, "hold_win": 0})
        page.click("#btn-ff1")
        page.wait_for_timeout(ms)

    if want("01"):
        base()
        save(page, "01_19_ttl_7474.png", _v_rest, min_history=0, shot_id="01")
    if want("02"):
        base()
        page.click("#pin-d1"); page.wait_for_timeout(ms)
        page.click("#pin-cp1"); page.wait_for_timeout(ms)
        save(page, "02_19_ttl_7474.png", _v_capture, min_history=0, shot_id="02")
    if want("03"):
        base()
        page.click("#pin-d1"); page.wait_for_timeout(ms)
        page.click("#btn-gate-run"); page.wait_for_timeout(ms)
        page.click("#pin-cp1"); page.wait_for_timeout(ms)
        page.click("#btn-gstep1"); page.wait_for_timeout(ms)
        save(page, "03_19_ttl_7474.png", _v_step, min_history=0, shot_id="03")
    if want("04"):
        base()
        page.click("#btn-race"); page.wait_for_timeout(ms + 300)
        save(page, "04_19_ttl_7474.png", _v_race, min_history=0, shot_id="04")
    if want("05"):
        base()
        page.select_option("#stim-d", "1"); page.fill("#sw-from", "-4"); page.fill("#sw-to", "3")
        page.select_option("#sweep-rep", "1")
        page.click("#btn-sweep")
        page.wait_for_function("() => (document.getElementById('stim-res').dataset.pattern || '').length === 8", timeout=60000)
        save(page, "05_19_ttl_7474.png", _v_sweep, min_history=0, shot_id="05")
    if want("06"):
        base()
        _post(page, "/api/ctrl", {"jit_en": 1, "jit_p": 1})
        page.wait_for_timeout(ms)
        page.select_option("#meta-runs", "1000")
        page.evaluate("() => { delete document.getElementById('meta-res').dataset.tau; }")
        page.click("#btn-meta")
        page.wait_for_function("() => document.getElementById('meta-res').dataset.tau !== undefined", timeout=180000)
        save(page, "06_19_ttl_7474.png", _v_meta, min_history=0, shot_id="06")
    if want("07"):
        base()
        _post(page, "/api/ctrl", {"chain": 1})
        page.click("#pin-d1"); page.wait_for_timeout(ms)
        page.click("#btn-cp-pulse"); page.wait_for_timeout(ms)
        page.click("#btn-cp-pulse"); page.wait_for_timeout(ms)
        page.click("#btn-ff2"); page.wait_for_timeout(ms)
        save(page, "07_19_ttl_7474.png", _v_chain, min_history=0, shot_id="07")
    if want("08"):
        base()
        _post(page, "/api/ctrl", {"gate_dly": 4, "gate_inert": 1, "soft_reset": 1})
        page.wait_for_timeout(ms)
        page.select_option("#gate-dly", "4")
        page.select_option("#stim-d", "1"); page.fill("#sw-from", "-16"); page.fill("#sw-to", "12")
        page.select_option("#sweep-rep", "1")
        page.click("#btn-sweep")
        page.wait_for_function("() => (document.getElementById('stim-res').dataset.pattern || '').length === 29", timeout=60000)
        _post(page, "/api/ctrl", {"jit_en": 1, "jit_p": 1})
        page.wait_for_timeout(ms)
        page.select_option("#meta-runs", "1000")
        page.evaluate("() => { delete document.getElementById('meta-res').dataset.tau; }")
        page.click("#btn-meta")
        page.wait_for_function("() => document.getElementById('meta-res').dataset.tau !== undefined", timeout=180000)
        save(page, "08_19_ttl_7474.png", _v_inert, min_history=0, shot_id="08")
    if want("09"):
        base()
        gd = [[1, 1]] * 3 + [[1, 4]] + [[1, 1]] * 2
        _post(page, "/api/ctrl", {"gate_gd": gd, "gate_gd_en": 1, "soft_reset": 1})
        page.wait_for_timeout(ms)
        page.select_option("#stim-d", "1"); page.fill("#sw-from", "-8"); page.fill("#sw-to", "8")
        page.select_option("#sweep-rep", "1")
        page.click("#btn-sweep")
        page.wait_for_function("() => (document.getElementById('stim-res').dataset.pattern || '').length === 17", timeout=60000)
        _post(page, "/api/ctrl", {"jit_en": 1, "jit_p": 1})
        page.wait_for_timeout(ms)
        page.select_option("#meta-runs", "1000")
        page.evaluate("() => { delete document.getElementById('meta-res').dataset.tau; }")
        page.click("#btn-meta")
        page.wait_for_function("() => document.getElementById('meta-res').dataset.tau !== undefined", timeout=180000)
        save(page, "09_19_ttl_7474.png", _v_gd, min_history=0, shot_id="09")
    if want("10"):
        base()
        gd = [[1, 1]] * 4 + [[3, 3], [1, 1]]
        _post(page, "/api/ctrl", {"gate_gd": gd, "gate_gd_en": 1, "soft_reset": 1})
        page.wait_for_timeout(ms)
        page.select_option("#stim-d", "1"); page.fill("#sw-from", "-8"); page.fill("#sw-to", "8")
        page.select_option("#sweep-rep", "1")
        page.click("#btn-sweep")
        page.wait_for_function("() => (document.getElementById('stim-res').dataset.pattern || '').length === 17", timeout=60000)
        _post(page, "/api/ctrl", {"jit_en": 1, "jit_p": 1})
        page.wait_for_timeout(ms)
        page.select_option("#meta-runs", "1000")
        page.evaluate("() => { delete document.getElementById('meta-res').dataset.tau; }")
        page.click("#btn-meta")
        page.wait_for_function("() => document.getElementById('meta-res').dataset.tau !== undefined", timeout=240000)
        save(page, "10_19_ttl_7474.png", _v_prof, min_history=0, shot_id="10")
    base()
