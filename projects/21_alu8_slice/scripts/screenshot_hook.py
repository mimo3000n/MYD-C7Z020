#!/usr/bin/env python3
"""Playwright screenshot hook for 21_alu8_slice (Stufe 1: Verhaltensmodell, BIST)."""

from typing import Any

SHOT_IDS = ["01", "02", "03", "04", "05", "06", "07"]
DEFAULT_MIN_HISTORY = 0

READ_UI_JS = """() => ({
  hwText: document.getElementById('hw-badge')?.textContent || '',
  swText: document.getElementById('sw-badge')?.textContent || '',
  histLen: 0,
  rText: document.getElementById('num-r')?.textContent || '',
  modelCheck: document.getElementById('model-check')?.textContent || '',
  jsCheck: document.getElementById('js-check')?.textContent || '',
  stState: document.getElementById('st-state')?.textContent || '',
  sigOk: document.getElementById('st-sig-ok')?.textContent || '',
  errOk: document.getElementById('st-err-ok')?.textContent || '',
  srText: document.getElementById('t-sr')?.textContent || ''
})"""


def _flags(st: dict[str, Any]) -> str:
    f = st["result"]["flags"]
    return "".join(k.upper() for k in "nzcv" if f[k]) or "-"


def _op_validator(label: str, r: int, flags: str, extra=None):
    def _validate(snap: dict[str, Any], st: dict[str, Any]) -> str:
        res = st["result"]
        assert res["r"] == r, f"{label}: R={res['r']:02X}, erwartet {r:02X}"
        assert _flags(st) == flags, f"{label}: Flags {_flags(st)}, erwartet {flags}"
        assert st["model_check"]["ok"] == 1, f"{label}: Modellabweichung {st['model_check']['diff']}"
        assert "✓" in snap.get("modelCheck", "") and "✓" in snap.get("jsCheck", ""), f"{label}: Pruefmarken {snap}"
        if extra:
            extra(snap, st)
        return f"{label}: R=0x{r:02X} Flags {flags}, H={res['h']}, Modell/JS ok"
    return _validate


def _bist_validator(label: str, err: int):
    def _validate(snap: dict[str, Any], st: dict[str, Any]) -> str:
        t = st["selftest"]
        assert t["done"] and not t["busy"], f"{label}: BIST nicht fertig ({t})"
        assert t["err_cnt"] == err == t["expected"]["err_cnt"], f"{label}: Fehler {t['err_cnt']} / {t['expected']['err_cnt']}"
        assert t["sig_ok"] == 1 and t["err_ok"] == 1, f"{label}: Vorhersage passt nicht ({t})"
        assert snap.get("sigOk") == "✓" and snap.get("errOk") == "✓", f"{label}: UI-Haken fehlen ({snap})"
        return f"{label}: {t['vec_cnt']} Vektoren, {t['err_cnt']} Fehler, sig 0x{t['sig']:08X} = Vorhersage"
    return _validate


def _ensure_unfrozen(page) -> None:
    if page.evaluate("() => Boolean(window.state && window.state.frozen)"):
        page.click("#btn-freeze")
        page.wait_for_timeout(150)


def _operands(page, ctx, a: int, b: int, op: int, cin: int, settle: int) -> None:
    ctx["api_post"]("/api/operands", {"a": a, "b": b, "op": op, "cin": cin})
    page.wait_for_timeout(settle)


def _bist(page, ctx, ops: list[int], mode: int, sel: int) -> None:
    """Maske und Injektion in der UI setzen und dort starten; das Ende ueber die API abwarten
    (live dauert der BIST nur ~21 ms), dann warten, bis die UI genau diesen Lauf anzeigt."""
    page.click("#mask-none")
    for op in ops:
        page.click(f"#mask-{op}")
    page.select_option("#inj-sel", str(sel) if mode else "-1")
    if mode:
        page.select_option("#inj-mode", str(mode))
    page.click("#btn-st-start")
    page.wait_for_function("() => window.state.pending === 0", timeout=10000)   # POST /api/selftest fertig
    t: dict[str, Any] = {}
    for _ in range(200):
        t = ctx["api_get"]("/api/status")["selftest"]
        if t["done"] and not t["busy"]:
            break
        page.wait_for_timeout(100)
    assert t.get("done"), f"BIST endet nicht: {t}"
    page.wait_for_function(
        "(s) => { const t = (window.state.st || {}).selftest || {}; return t.done === 1 && t.sig === s; }",
        arg=t["sig"], timeout=10000)
    page.wait_for_timeout(200)


def run_shots(page, ctx: dict[str, Any]) -> None:
    want_shot = ctx.get("want_shot", lambda _s: True)
    save = ctx["freeze_and_save"]
    settle = 450 if ctx.get("is_live") else 300

    page.goto(ctx["base_url"], wait_until="domcontentloaded", timeout=15000)
    page.wait_for_selector("#btn-freeze", timeout=10000)
    if callable(ctx.get("wait_ready")):
        ctx["wait_ready"](page, min_history=0)

    ops = [  # (ID, A, B, OP, Cin, R, Flags, Text)
        ("01", 0x3C, 0x0F, 0, 0, 0x4B, "-", "ADD 3C+0F, C4=1 between slices"),
        ("02", 0xFF, 0x01, 0, 0, 0x00, "ZC", "ADD FF+01, carry ripples through both slices"),
        ("03", 0x7F, 0x01, 0, 0, 0x80, "NV", "ADD 7F+01, signed overflow"),
        ("04", 0x00, 0x01, 2, 0, 0xFF, "N", "SUB 00-01, borrow -> C=0"),
    ]
    for sid, a, b, op, cin, r, flg, txt in ops:
        if want_shot(sid):
            _ensure_unfrozen(page)
            _operands(page, ctx, a, b, op, cin, settle)
            save(page, f"{sid}_21_alu8_slice.png", _op_validator(txt, r, flg), min_history=0, shot_id=sid)

    if want_shot("05"):
        _ensure_unfrozen(page)
        _operands(page, ctx, 0x31, 0x00, 9, 0, settle)

        def _sr(snap, _st):
            assert snap.get("srText", "").startswith("sr: A4=1"), f"Rechtsverbindung nicht aktiv: {snap.get('srText')!r}"
        save(page, "05_21_alu8_slice.png", _op_validator("LSR 31 via right link sr_in/sr_out", 0x18, "C", _sr),
             min_history=0, shot_id="05")

    if want_shot("06"):
        _ensure_unfrozen(page)
        _operands(page, ctx, 0x3C, 0x0F, 0, 0, settle)
        _bist(page, ctx, list(range(16)), 0, 0)
        save(page, "06_21_alu8_slice.png", _bist_validator("BIST all 16 ops PASS", 0), min_history=0, shot_id="06")

    if want_shot("07"):
        _ensure_unfrozen(page)
        _bist(page, ctx, [0], 1, 0)
        save(page, "07_21_alu8_slice.png", _bist_validator("BIST ADD with R0 stuck-at-0", 65536),
             min_history=0, shot_id="07")
        _ensure_unfrozen(page)
        page.select_option("#inj-sel", "-1")
        page.click("#mask-all")


def teardown(ctx: dict[str, Any]) -> None:
    """Board nach --live wieder in einen neutralen Zustand bringen."""
    ctx["api_post"]("/api/operands", {"a": 0, "b": 0, "op": 0, "cin": 0})
