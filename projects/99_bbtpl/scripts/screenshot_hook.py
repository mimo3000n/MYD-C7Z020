#!/usr/bin/env python3
"""Playwright screenshot hook fuer 99_bbtpl (Grundbaustein-Vorlage)."""

from typing import Any

SHOT_IDS = ["01", "02", "03"]
DEFAULT_MIN_HISTORY = 4

READ_UI_JS = """() => ({
  hwText: document.getElementById('hw-badge')?.textContent || '',
  swText: document.getElementById('sw-badge')?.textContent || '',
  histLen: (typeof histCount === 'number') ? histCount : 0,
  ttRows: document.querySelectorAll('#tt-body tr').length,
  evRows: document.querySelectorAll('#ev-body tr').length,
  onesIn: document.querySelectorAll('#in-bits .bit button.one').length,
  autoIn: document.querySelectorAll('#in-bits .bit button.auto.on').length,
  onesOut: document.querySelectorAll('#out-bits .led.one').length,
  x: (state.st || {}).x, y: (state.st || {}).y
})"""


def _popcount(v: int) -> int:
    return bin(v & 0xFFFF).count("1")


def _io_validator(label: str, min_tt: int = 1):
    """UI muss genau den Statuswerten entsprechen (Bits ein/aus, Tabelle gefuellt)."""
    def _validate(snap: dict[str, Any], _st: dict[str, Any]) -> str:
        x, y = int(snap.get("x") or 0), int(snap.get("y") or 0)
        assert snap.get("onesIn") == _popcount(x), f"Eingangsbits {snap.get('onesIn')} != popcount(x={x:#06x})"
        assert snap.get("onesOut") == _popcount(y), f"Ausgangs-LEDs {snap.get('onesOut')} != popcount(y={y:#06x})"
        assert snap.get("ttRows", 0) >= min_tt, f"Wahrheitstabelle: {snap.get('ttRows')} < {min_tt} Zeilen"
        return f"{label} (x={x:#06x}, y={y:#06x}, table {snap.get('ttRows')}, events {snap.get('evRows')})"
    return _validate


def _unfreeze(page) -> None:
    if page.evaluate("() => Boolean(state.frozen)"):
        page.click("#btn-freeze")
        page.wait_for_timeout(150)


def run_shots(page, ctx: dict[str, Any]) -> None:
    post, want, save = ctx["api_post"], ctx.get("want_shot", lambda _s: True), ctx["freeze_and_save"]
    settle = 700 if ctx.get("is_live") else 450
    post("/api/ctrl", {"soft_reset": 1, "clear_events": 1})
    page.goto(ctx["base_url"], wait_until="domcontentloaded", timeout=15000)
    page.wait_for_selector("#btn-freeze", timeout=10000)
    ctx["wait_ready"](page)

    if want("01"):
        _unfreeze(page)
        page.wait_for_timeout(settle)
        save(page, "01_99_bbtpl.png", _io_validator("Reset state"), shot_id="01")

    if want("02"):
        _unfreeze(page)
        for b in (0, 1, 6, 7, 8, 9, 14, 15):
            page.click(f"#ib-{b}")
            page.wait_for_timeout(120)
        page.click("#cfg-la_y")
        page.wait_for_timeout(settle)
        save(page, "02_99_bbtpl.png", _io_validator("Bits set by click, J13 config", 4), shot_id="02")

    if want("03"):
        _unfreeze(page)
        post("/api/inputs", {"x": 0, "mask": 0x000F})
        post("/api/ctrl", {"run": 1, "div": 24, "clear_cnt": 1})
        page.wait_for_timeout(4000)
        post("/api/ctrl", {"run": 0})
        page.wait_for_timeout(settle)
        save(page, "03_99_bbtpl.png", _io_validator("Auto count on x[3:0]", 8), shot_id="03")


def teardown(ctx: dict[str, Any]) -> None:
    ctx["api_post"]("/api/ctrl", {"run": 0, "soft_reset": 1})
