#!/usr/bin/env python3
"""Playwright screenshot hook for 18_d_flipflop."""

from typing import Any

SHOT_IDS = ["01", "02", "03", "04", "05", "06", "07"]

READ_UI_JS = """() => ({
  hwText: document.getElementById('hw-badge')?.textContent || '',
  swText: document.getElementById('sw-badge')?.textContent || '',
  mode: document.getElementById('mode-sel')?.value || '0',
  qText: document.getElementById('st-q')?.textContent || '',
  histLen: (typeof histCount === 'number') ? histCount : 0,
  sweepN: document.querySelectorAll('#sweep-strip .sw-cell').length,
  sweepSu: document.querySelectorAll('#sweep-strip .sw-su').length,
  sweepHo: document.querySelectorAll('#sweep-strip .sw-ho').length,
  sweepViolVals: [...document.querySelectorAll('#sweep-strip .sw-su b, #sweep-strip .sw-ho b')].map(b => Number(b.textContent)),
  stimText: document.getElementById('stim-res')?.textContent || '',
  nandShown: getComputedStyle(document.getElementById('schem-nand') || document.body).display !== 'none'
    && !!document.getElementById('schem-nand'),
  nand: Object.fromEntries(['clk', 'd', 'q', 'v-g1', 'v-g2', 'v-g3', 'v-g4', 'v-g5', 'v-g6']
    .map(k => [k, Number(document.getElementById('nd-' + k)?.textContent ?? -1)]))
})"""


def _make_validator(label: str):
    def _validate(snap: dict[str, Any], _st: dict[str, Any]) -> str:
        return (
            f"{label} (mode={snap.get('mode', '?')}, "
            f"Q={snap.get('qText', '?')}, hist={snap.get('histLen', 0)})"
        )
    return _validate


def _sweep_validator(snap: dict[str, Any], _st: dict[str, Any]) -> str:
    n, su, ho = snap.get("sweepN", 0), snap.get("sweepSu", 0), snap.get("sweepHo", 0)
    assert (n, su, ho) == (33, 4, 3), f"Sweep unerwartet: {n} Zellen, Setup {su}, Hold {ho} (erwartet 33/4/3)"
    return f"Stimulus sweep -16..+16, mode 1, window 4/3 (setup {su}, hold {ho})"


def _lfsr_stat_validator(snap: dict[str, Any], _st: dict[str, Any]) -> str:
    n, su, ho = snap.get("sweepN", 0), snap.get("sweepSu", 0), snap.get("sweepHo", 0)
    vals = snap.get("sweepViolVals", [])
    assert (n, su, ho) == (33, 4, 3), f"LFSR-Sweep unerwartet: {n} Zellen, Setup {su}, Hold {ho} (erwartet 33/4/3)"
    assert "32 Laeufe" in snap.get("stimText", ""), f"Statistik-Text fehlt: {snap.get('stimText')!r}"
    assert any(0 < v < 100 for v in vals), f"LFSR: keine gemischten Q-Werte in den Verletzungen: {vals}"
    return f"LFSR sweep x32, mode 1, window 4/3, Q=1 in % at violations: {vals}"


def _make_nand_validator(is_live: bool):
    """6-NAND-Ansicht: Gatterwerte muessen zu D/CLK/Q passen (74x74-Gleichungen)."""
    def _validate(snap: dict[str, Any], _st: dict[str, Any]) -> str:
        assert snap.get("nandShown"), "6-NAND-Ansicht ist nicht sichtbar"
        n = snap.get("nand", {})
        d, clk, q = n.get("d"), n.get("clk"), n.get("q")
        g = [n.get(f"v-g{i}") for i in range(1, 7)]
        g2 = 0 if (clk and q) else 1
        g3 = 0 if (clk and not q) else 1
        g4 = 0 if (g3 and d) else 1
        g1 = 0 if (g4 and g2) else 1
        exp = [g1, g2, g3, g4, q, 1 - q]
        assert g == exp, f"6-NAND inkonsistent: D={d} CLK={clk} Q={q} G={g} erwartet {exp}"
        if is_live:
            assert (d, clk, q) == (1, 1, 1), f"live erwartet D=1 CLK=1 Q=1 nach Flanke, ist {d}/{clk}/{q}"
        return f"6-NAND view D={d} CLK={clk} Q={q} G1..G6={''.join(map(str, g))}"
    return _validate


def _ensure_unfrozen(page) -> None:
    is_frozen = page.evaluate(
        "() => Boolean((typeof state !== 'undefined' ? state : window.state)?.frozen)"
    )
    if is_frozen:
        page.click("#btn-freeze")
        page.wait_for_timeout(150)


def run_shots(page, ctx: dict[str, Any]) -> None:
    base_url = ctx["base_url"]
    is_live = bool(ctx.get("is_live", False))
    want_shot = ctx.get("want_shot", lambda _s: True)
    freeze_and_save = ctx["freeze_and_save"]
    wait_ready = ctx.get("wait_ready")
    settle_ms = 450 if is_live else 250

    page.goto(base_url, wait_until="domcontentloaded", timeout=15000)
    page.wait_for_selector("#btn-freeze", timeout=10000)
    if callable(wait_ready):
        wait_ready(page, min_history=0)

    if want_shot("01"):
        _ensure_unfrozen(page)
        if page.locator("#mode-sel").count() > 0:
            page.select_option("#mode-sel", "0")
            page.wait_for_timeout(settle_ms)
        freeze_and_save(
            page,
            "01_18_d_flipflop.png",
            _make_validator("Initial D-Latch view"),
            min_history=0,
            shot_id="01",
        )

    if want_shot("02"):
        _ensure_unfrozen(page)
        if page.locator("#mode-sel").count() > 0:
            page.select_option("#mode-sel", "1")
            page.wait_for_timeout(settle_ms)
        freeze_and_save(
            page,
            "02_18_d_flipflop.png",
            _make_validator("Master-Slave mode"),
            min_history=0,
            shot_id="02",
        )

    if want_shot("03"):
        _ensure_unfrozen(page)
        if page.locator("#btn-apply-win").count() > 0:
            page.fill("#setup-num", "4")
            page.fill("#hold-num", "3")
            page.click("#btn-apply-win")
            page.wait_for_timeout(settle_ms)
            page.click("#btn-d")
            page.wait_for_timeout(settle_ms)
        freeze_and_save(
            page,
            "03_18_d_flipflop.png",
            _make_validator("Setup/Hold window set, D toggle without edge (no violation)"),
            min_history=0,
            shot_id="03",
        )

    if want_shot("04"):
        _ensure_unfrozen(page)
        if page.locator("#btn-bounce").count() > 0:
            page.click("#btn-bounce")
            page.wait_for_timeout(settle_ms)
        freeze_and_save(
            page,
            "04_18_d_flipflop.png",
            _make_validator("Bounce burst view"),
            min_history=0,
            shot_id="04",
        )

    if want_shot("05"):
        _ensure_unfrozen(page)
        hw = int(str(page.evaluate("() => (state.st && state.st.version) || '0x0'")), 16)
        if hw < 0x18050000:
            page.wait_for_timeout(1500)  # vor 0x18050000: laufenden Prell-Burst aus Bild 04 abwarten (1 s)
        page.select_option("#mode-sel", "1")
        page.select_option("#viol-sel", "0")
        page.fill("#setup-num", "4")
        page.fill("#hold-num", "3")
        page.click("#btn-apply-win")
        page.wait_for_timeout(settle_ms)
        page.select_option("#stim-d", "1")
        page.click("#btn-sweep")
        page.wait_for_function(
            "() => document.querySelectorAll('#sweep-strip .sw-cell').length === 33", timeout=15000)
        page.wait_for_timeout(settle_ms)
        freeze_and_save(
            page,
            "05_18_d_flipflop.png",
            _sweep_validator,
            min_history=0,
            shot_id="05",
        )

    if want_shot("06"):
        _ensure_unfrozen(page)
        page.select_option("#mode-sel", "1")
        page.wait_for_timeout(settle_ms)
        cur = page.evaluate("() => state.st")
        if cur.get("en_in"):
            page.click("#btn-en")  # CLK auf 0
            page.wait_for_timeout(settle_ms)
        if not cur.get("d_in"):
            page.click("#btn-d")  # D auf 1, lange vor der Flanke (kein Setup-Problem)
            page.wait_for_timeout(settle_ms)
        page.click("#btn-en")  # steigende Flanke: Q uebernimmt D=1
        page.wait_for_timeout(settle_ms)
        page.click("#btn-view-nand")
        page.wait_for_timeout(settle_ms)
        freeze_and_save(
            page,
            "06_18_d_flipflop.png",
            _make_nand_validator(is_live),
            min_history=0,
            shot_id="06",
        )
        _ensure_unfrozen(page)
        page.click("#btn-view-block")

    if want_shot("07"):
        _ensure_unfrozen(page)
        page.select_option("#mode-sel", "1")
        page.select_option("#viol-sel", "3")
        page.fill("#setup-num", "4")
        page.fill("#hold-num", "3")
        page.click("#btn-apply-win")
        page.wait_for_timeout(settle_ms)
        page.select_option("#stim-d", "1")
        page.select_option("#sweep-rep", "32")
        page.click("#btn-sweep")
        page.wait_for_function(
            "() => (document.getElementById('stim-res')?.textContent || '').includes('32 Laeufe')", timeout=60000)
        page.wait_for_timeout(settle_ms)
        freeze_and_save(
            page,
            "07_18_d_flipflop.png",
            _lfsr_stat_validator,
            min_history=0,
            shot_id="07",
        )
        _ensure_unfrozen(page)
        page.select_option("#viol-sel", "0")
        page.select_option("#sweep-rep", "1")
