#!/usr/bin/env python3
"""Playwright screenshot hook for 20_cdc_ringosc (common/scripts/make_screenshots_common.sh)."""

import time
from typing import Any

SHOT_IDS = ["01", "02", "03", "04", "05", "06"]
DEFAULT_MIN_HISTORY = 3

READ_UI_JS = """() => ({
  hwText: document.getElementById('hw-badge')?.textContent || '',
  swText: document.getElementById('sw-badge')?.textContent || '',
  histLen: (typeof histCount === 'number') ? histCount : 0,
  freqText: document.getElementById('kpi-f')?.textContent || '',
  roPill: document.getElementById('ro-pill')?.textContent || '',
  tempText: document.getElementById('kpi-t')?.textContent || '',
  tcText: document.getElementById('kpi-tc')?.textContent || '',
  dtText: document.getElementById('kpi-dt')?.textContent || '',
  winKs: [...document.querySelectorAll('#win-tbl tbody tr')].map(r => Number(r.dataset.k)),
  aliasKs: [...document.querySelectorAll('#win-tbl tbody tr.alias')].map(r => Number(r.dataset.k)),
  sweep: (typeof state !== 'undefined') ? state.sweep : [],
  busy: (typeof state !== 'undefined') ? state.busy : '',
  evtRows: document.querySelectorAll('#evt-tbl tbody tr').length,
  lvlOn: document.querySelectorAll('#evt-tbl tbody .flg.on').length
})"""


def _num(txt: str) -> float:
    t = "".join(ch for ch in txt.replace("−", "-").split()[0] if ch in "+-.0123456789")
    return float(t) if t not in ("", "+", "-") else float("nan")


def _ensure_unfrozen(page) -> None:
    if page.evaluate("() => Boolean(state && state.frozen)"):
        page.click("#btn-freeze")
        page.wait_for_timeout(150)


def _wait_js(page, expr: str, timeout_s: float, what: str) -> None:
    t_end = time.monotonic() + timeout_s
    while time.monotonic() < t_end:
        if page.evaluate(expr):
            return
        time.sleep(0.2)
    raise AssertionError(f"Timeout: {what}")


def _wait_idle(page, timeout_s: float, what: str) -> None:
    _wait_js(page, "() => !!state.busy", 10, what + " (Start)")   # erst warten, bis der Lauf begonnen hat
    _wait_js(page, "() => !state.busy", timeout_s, what)
    page.wait_for_timeout(2300)          # naechster History-Poll (2 s) zeichnet Tabelle und Kurven


def _v_overview(snap: dict[str, Any], st: dict[str, Any]) -> str:
    f = _num(snap["freqText"])
    assert 50.0 < f < 300.0, f"Ringfrequenz unplausibel: {snap['freqText']!r}"
    assert "RING AN" in snap["roPill"], snap["roPill"]
    assert st["temp_c"] is not None, "XADC-Temperatur fehlt"
    return f"Overview: ring {snap['freqText']}, {snap['tempText']}, {snap['histLen']} freq points"


def _v_window(snap: dict[str, Any], st: dict[str, Any]) -> str:
    w = st.get("last_window") or {}
    assert w.get("k") == 1 and not w.get("aliasing"), f"Letztes Fenster nicht k=1: {w}"
    assert 20.0 < w["dt_ps"] < 500.0, f"dt unplausibel: {w['dt_ps']}"
    assert abs(w["cnt_dev_ppm"]) < 1000, f"Zaehlung weicht ab: {w['cnt_dev_ppm']} ppm"
    return f"Window k=1: dt {w['dt_ps']:.2f} ps, count dev {w['cnt_dev_ppm']:+.0f} ppm"


def _v_series(snap: dict[str, Any], _st: dict[str, Any]) -> str:
    ks = snap["winKs"]
    assert all(k in ks for k in range(6)), f"Serie k=0..5 unvollstaendig: {ks}"
    assert snap["aliasKs"] and set(snap["aliasKs"]) == {0}, f"Aliasing nur bei k=0 erwartet: {snap['aliasKs']}"
    return f"k series 0..5, aliasing at k=0, last dt {snap['dtText']}"


def _make_drift_validator(is_live: bool):
    def _v(snap: dict[str, Any], st: dict[str, Any]) -> str:
        d = st.get("drift") or {}
        if not is_live:
            tc = d.get("tempco_ppm_per_c")
            assert tc is not None and -480 < tc < -320, f"Mock-Tempco erwartet ~-400 ppm/C: {d}"
        return f"Drift: {snap['tcText']} over {d.get('n')} points, dT {d.get('t_span_c') or 0:.2f} C"
    return _v


def _make_rng_validator(is_live: bool):
    def _v(snap: dict[str, Any], _st: dict[str, Any]) -> str:
        sw = {p["exp"]: p for p in snap["sweep"]}
        assert len(sw) >= 10, f"Sweep unvollstaendig: {sorted(sw)}"
        if not is_live:
            assert sw[0]["corr"] > 0.4, f"exp 0 erwartet stark positiv: {sw[0]}"
            assert abs(sw[15]["corr"]) < 0.1, f"exp 15 erwartet unkorreliert: {sw[15]}"
        return "RNG sweep: " + " ".join(f"{e}:{p['corr']:+.2f}" for e, p in sorted(sw.items()) if p["corr"] is not None)
    return _v


def _v_events(snap: dict[str, Any], _st: dict[str, Any]) -> str:
    assert snap["evtRows"] >= 5, f"Zu wenige Events: {snap['evtRows']}"
    assert snap["lvlOn"] >= 2, "Keine Pegelwechsel (LVL) im Log"
    return f"Event log: {snap['evtRows']} rows with level logging at k=20"


def run_shots(page, ctx: dict[str, Any]) -> None:
    base_url = ctx["base_url"]
    is_live = bool(ctx.get("is_live", False))
    want_shot = ctx.get("want_shot", lambda _s: True)
    freeze_and_save = ctx["freeze_and_save"]
    api_post = ctx["api_post"]

    api_post("/api/ctrl", {"ro_en": 1, "div_k": 5, "one_ff": 0, "rng_en": 1, "rng_exp": 13, "log_lvl": 0})
    page.goto(base_url, wait_until="domcontentloaded", timeout=15000)
    page.wait_for_selector("#btn-freeze", timeout=10000)
    ctx["wait_ready"](page, min_history=3)

    if want_shot("01"):
        _ensure_unfrozen(page)
        page.wait_for_timeout(2500)
        freeze_and_save(page, "01_20_cdc_ringosc.png", _v_overview, min_history=3, shot_id="01")

    if want_shot("02"):
        _ensure_unfrozen(page)
        api_post("/api/ctrl", {"div_k": 1})
        page.fill("#win-ms", "2000")
        page.click("#btn-win")
        _wait_idle(page, 15, "Fenster k=1")
        freeze_and_save(page, "02_20_cdc_ringosc.png", _v_window, min_history=3, shot_id="02")

    if want_shot("03"):
        _ensure_unfrozen(page)
        page.fill("#win-ms", "1000")
        page.click("#btn-kseries")
        _wait_idle(page, 40, "k-Serie")
        freeze_and_save(page, "03_20_cdc_ringosc.png", _v_series, min_history=3, shot_id="03")

    if want_shot("04"):
        _ensure_unfrozen(page)
        if not is_live:
            api_post("/api/history", {"clear": "freq"})
            for i in range(45):                     # Mock: Chip von 50 auf 60 C heizen, 4 s je Schritt
                api_post("/api/mock", {"temp_c": 60.0, "skip_s": 4.0})
                time.sleep(0.3)
        page.wait_for_timeout(2500)
        freeze_and_save(page, "04_20_cdc_ringosc.png", _make_drift_validator(is_live), min_history=3, shot_id="04")

    if want_shot("05"):
        _ensure_unfrozen(page)
        page.select_option("#sweep-s", "8" if is_live else "1")
        page.click("#btn-rng-sweep")
        _wait_idle(page, 200 if is_live else 40, "RNG-Sweep")
        freeze_and_save(page, "05_20_cdc_ringosc.png", _make_rng_validator(is_live), min_history=3, shot_id="05")

    if want_shot("06"):
        _ensure_unfrozen(page)
        page.click("#btn-evt-clear")
        page.wait_for_timeout(300)
        api_post("/api/ctrl", {"div_k": 20, "log_lvl": 1})
        page.wait_for_timeout(3500)
        freeze_and_save(page, "06_20_cdc_ringosc.png", _v_events, min_history=3, shot_id="06")
        _ensure_unfrozen(page)
        api_post("/api/ctrl", {"log_lvl": 0, "div_k": 5})
