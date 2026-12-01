import time

SHOT_IDS = ("01", "02", "03", "04", "05")
MOCK_URL = "http://127.0.0.1:18080"
MOCK_CMD = ["python3", "{proj}/sw/sr_latch_web.py", "--mock", "--host", "{host}", "--port", "{port}"]
LIVE_URL = "http://192.168.50.2:8080"
DEFAULT_MIN_HISTORY = 140

READ_UI_JS = """() => {
    const st = (typeof state !== 'undefined') ? state : window.state;
    const direct = document.querySelector('#hw-badge, #hw-ver, #ver-hw, #badge-hw');
    const byText = [...document.querySelectorAll('header *, .topbar *, nav *, .badge, span, div')]
        .find(el => el.children.length === 0 && /^HW\\s+/i.test(el.textContent.trim()));
    const hwEl = direct || byText;
    const hist = (st && Array.isArray(st.history)) ? st.history : [];
    return {
        hwText: hwEl ? hwEl.textContent.trim() : '',
        modes: hist.map(h => h.mode),
        qs: hist.map(h => h.q),
        history: hist.map(h => ({ mode: h.mode, q: h.q, en_eff: (h.en_eff !== undefined ? h.en_eff : (h.en !== undefined ? h.en : 0)) })),
        histLen: hist.length
    };
}"""


def wait_bounce_done(ctx, timeout_s: float = 3.5) -> None:
    deadline = time.monotonic() + timeout_s
    while time.monotonic() < deadline:
        if ctx["api_get"]("/api/status").get("bounce_active", 0) == 0:
            return
        time.sleep(0.08)
    raise AssertionError("Prell-Burst (bounce_active) wurde nicht innerhalb von 3.5 s beendet.")


def _dlatch_sequence(page, ctx) -> None:
    # Doppelter ctrl-Aufruf wie im Ursprungsskript (Soft-Reset + nachfolgendes Bereinigen ggf. entstandener Reset-Events)
    ctx["api_post"]("/api/ctrl", {"mode": 3, "clear_cnt": 1, "clear_events": 1, "soft_reset": 1})
    ctx["api_post"]("/api/ctrl", {"mode": 3, "clear_cnt": 1, "clear_events": 1})
    page.goto(ctx["base_url"], wait_until="domcontentloaded")
    ctx["api_post"]("/api/inputs", {"d": 0, "en": 1})
    ctx["wait_ready"](page, 20)
    ctx["api_post"]("/api/inputs", {"d": 1, "en": 1})
    time.sleep(1.8)
    ctx["api_post"]("/api/inputs", {"d": 0, "en": 1})
    time.sleep(1.8)
    ctx["api_post"]("/api/inputs", {"d": 1, "en": 1})
    time.sleep(1.8)
    ctx["api_post"]("/api/inputs", {"bounce_target": 0})
    ctx["api_post"]("/api/ctrl", {"bounce_trig": 1})
    wait_bounce_done(ctx)
    time.sleep(1.8)
    ctx["api_post"]("/api/inputs", {"d": 0, "en": 0})


def shot_01(page, ctx) -> None:
    ctx["api_post"]("/api/ctrl", {"mode": 0, "race_policy": 0, "soft_reset": 1, "clear_cnt": 1})
    page.goto(ctx["base_url"], wait_until="domcontentloaded")
    ctx["wait_ready"](page, 115)
    ctx["api_post"]("/api/inputs", {"s": 1, "r": 0})
    time.sleep(0.45)
    ctx["api_post"]("/api/inputs", {"s": 0, "r": 0})
    ctx["wait_ready"](page, 140)

    def check_01(s, st):
        assert st.get("mode") == 0, f"Bild 01: Erwartet NOR-Modus (0), ist {st.get('mode')}"
        assert st.get("q") == 1, f"Bild 01: Erwartet gesetzten Ausgang Q=1, ist Q={st.get('q')}"
        return f"history={s['histLen']}, mode=NOR, Q=1 (HOLD)"

    ctx["freeze_and_save"](page, "01_nor_overview.png", check_01, min_history=140, shot_id="01")


def shot_02(page, ctx) -> None:
    ctx["api_post"]("/api/ctrl", {"mode": 2, "race_policy": 0, "soft_reset": 1, "clear_cnt": 1})
    page.goto(ctx["base_url"], wait_until="domcontentloaded")
    ctx["wait_ready"](page, 115)
    ctx["api_post"]("/api/inputs", {"s": 1, "r": 1, "en": 1})
    time.sleep(0.48)
    ctx["api_post"]("/api/inputs", {"en": 0})
    time.sleep(0.45)
    ctx["api_post"]("/api/inputs", {"s": 0, "r": 0})
    ctx["wait_ready"](page, 140)

    def check_02(s, st):
        assert st.get("mode") == 2, f"Bild 02: Erwartet GATED-Modus (2), ist {st.get('mode')}"
        assert st.get("race_cnt", 0) >= 1, f"Bild 02: Kein Gated-Race gezaehlt (race_cnt={st.get('race_cnt')})"
        return f"history={s['histLen']}, mode=GATED, race_cnt={st.get('race_cnt')}"

    ctx["freeze_and_save"](page, "02_gated_sr_race.png", check_02, min_history=140, shot_id="02")


def shot_03(page, ctx) -> None:
    ctx["api_post"]("/api/ctrl", {"mode": 0, "race_policy": 0, "soft_reset": 1, "clear_cnt": 1})
    page.goto(ctx["base_url"], wait_until="domcontentloaded")
    ctx["wait_ready"](page, 20)
    for m in (1, 2, 0):
        ctx["api_post"]("/api/ctrl", {"mode": m})
        time.sleep(1.85)
    ctx["api_post"]("/api/inputs", {"s": 1, "r": 1})
    time.sleep(0.80)
    ctx["api_post"]("/api/ctrl", {"sim_release": 1})
    time.sleep(0.85)
    ctx["api_post"]("/api/ctrl", {"mode": 2})
    time.sleep(1.85)
    ctx["api_post"]("/api/inputs", {"s": 1, "r": 1, "en": 1})
    time.sleep(0.80)
    ctx["api_post"]("/api/inputs", {"en": 0})
    time.sleep(0.80)
    ctx["api_post"]("/api/inputs", {"s": 0, "r": 0})
    time.sleep(0.80)
    ctx["api_post"]("/api/ctrl", {"mode": 0})
    time.sleep(1.85)
    for tgt, exp_q in ((0, 1), (1, 0)):
        ctx["api_post"]("/api/inputs", {"bounce_target": tgt})
        ctx["api_post"]("/api/ctrl", {"bounce_trig": 1})
        wait_bounce_done(ctx)
        q_now = ctx["api_get"]("/api/status").get("q")
        assert q_now == exp_q, f"Bild 03: Prell-Demo bounce_target={tgt} ergab Q={q_now}, erwartet Q={exp_q}"
        time.sleep(0.55)
    ctx["wait_ready"](page, 140)

    def check_03(s, st):
        modes, qs = s["modes"], s["qs"]
        t_idx = [i for i in range(1, len(modes)) if modes[i] != modes[i - 1]]
        assert len(t_idx) >= 5, f"Bild 03: Zu wenige Moduswechsel in History ({len(t_idx)} < 5)"
        min_gap = min(b - a for a, b in zip(t_idx, t_idx[1:]))
        assert min_gap >= 7, f"Bild 03: Moduswechsel zu dicht beieinander (min_gap={min_gap} < 7 Samples)"
        assert st.get("race_cnt", 0) >= 2, f"Bild 03: Erwartet >= 2 Races (NOR + Gated), ist {st.get('race_cnt')}"
        tail_q = qs[t_idx[-1]:]
        has_rise = any(tail_q[i - 1] == 0 and tail_q[i] == 1 for i in range(1, len(tail_q)))
        has_fall = any(tail_q[i - 1] == 1 and tail_q[i] == 0 for i in range(1, len(tail_q)))
        assert has_rise and has_fall, f"Bild 03: Kein vollstaendiger Q-Uebergang 0->1->0 im NOR-Prellabschnitt: {tail_q}"
        summary = f"history={s['histLen']}, transitions={len(t_idx)}, min_gap={min_gap}, races={st.get('race_cnt')}, bounce_Q=0->1->0"
        print(f"   Self-Check OK: {summary}")
        return summary

    ctx["freeze_and_save"](page, "03_waveform_mode_markers.png", check_03, min_history=140, shot_id="03")


def shot_04(page, ctx) -> None:
    _dlatch_sequence(page, ctx)
    ctx["wait_ready"](page, 140)
    time.sleep(0.35)
    ctx["wait_ready"](page, 25)

    def check_04(s, st):
        assert st.get("mode") == 3, f"Bild 04: Erwartet mode=3 (DLATCH), ist {st.get('mode')}"
        assert st.get("last_op_name") == "LOCKED", f"Bild 04: Erwartet LOCKED bei EN=0, ist {st.get('last_op_name')}"
        hist = s.get("history", [])
        qs = [h["q"] for h in hist if h.get("mode") == 3 and h.get("en_eff", h.get("en")) == 1]
        q_flips = sum(1 for i in range(1, len(qs)) if qs[i] != qs[i - 1])
        assert q_flips >= 2, f"Bild 04: Erwartet >= 2 Q-Wechsel bei mode=3 & EN=1, ist {q_flips} (qs={qs})"
        return f"mode=DLATCH(3), q={st.get('q')}, dlatch_en1_flips={q_flips}, op={st.get('last_op_name')}, chg={st.get('change_cnt')}"

    ctx["freeze_and_save"](page, "04_dlatch_bounce.png", check_04, min_history=140, shot_id="04")


def shot_05(page, ctx) -> None:
    _dlatch_sequence(page, ctx)
    ctx["wait_ready"](page, 25)
    for _ in range(4):
        ctx["api_post"]("/api/inputs", {"d": 1, "en": 1})
        time.sleep(0.06)
        ctx["api_post"]("/api/inputs", {"d": 0, "en": 1})
        time.sleep(0.06)
    ctx["api_post"]("/api/inputs", {"en": 0})
    time.sleep(0.35)

    # #btn-freeze liegt in #sample-controls und wird bei #tab-events ausgeblendet -> vor Tab-Wechsel einfrieren
    btn_freeze = page.locator("#btn-freeze").first
    assert btn_freeze.count() >= 1, "Freeze-Button wurde im DOM nicht gefunden"
    assert btn_freeze.is_visible(), "Freeze-Button ist vor dem Tab-Wechsel nicht sichtbar"
    btn_freeze.click()

    tab_events = page.locator("#tab-events").first
    assert tab_events.count() >= 1, "Tab #tab-events wurde im DOM nicht gefunden"
    assert tab_events.is_visible(), "Tab #tab-events ist nicht sichtbar"
    tab_events.click()
    time.sleep(0.5)

    def check_05(s, st):
        ev_resp = ctx["api_get"]("/api/events?since=0&limit=500")
        evs = ev_resp.get("events", [])
        assert len(evs) >= 4, f"Bild 05: Erwartet >= 4 Ereignisse, erhalten {len(evs)}"
        return f"events={len(evs)}, overflow={ev_resp.get('overflow', 0)}, dropped={ev_resp.get('dropped', 0)}"

    ctx["freeze_and_save"](page, "05_event_log.png", check_05, min_history=0, shot_id="05", require_freeze=False)

def run_shots(page, ctx) -> None:
    if ctx["want_shot"]("01"):
        shot_01(page, ctx)
    if ctx["want_shot"]("02"):
        shot_02(page, ctx)
    if ctx["want_shot"]("03"):
        shot_03(page, ctx)
    if ctx["want_shot"]("04"):
        shot_04(page, ctx)
    if ctx["want_shot"]("05"):
        shot_05(page, ctx)


def teardown(ctx) -> None:
    ctx["api_post"]("/api/ctrl", {"mode": 0, "race_policy": 0, "soft_reset": 1})
