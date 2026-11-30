(() => {
  const calls = [], seenEls = new Map();
  const hookCtx = (g) => {
    if (g && typeof g.fillText === "function" && !g._wFill) {
      g._wFill = true;
      const orig = g.fillText.bind(g);
      g.fillText = (t, x, y, ...r) => { calls.push({ text: String(t), x, y }); return orig(t, x, y, ...r); };
    }
    return g;
  };
  if (typeof ctx !== "undefined") hookCtx(ctx);
  const attachCL = (el) => {
    if (!el || (el.classList && typeof el.classList.contains === "function")) return el;
    const s = new Set();
    el.classList = { add: (c) => s.add(c), remove: (c) => s.delete(c), contains: (c) => s.has(c),
      toggle: (c, f) => (f === undefined ? (s.has(c) ? (s.delete(c), false) : (s.add(c), true)) : (f ? (s.add(c), true) : (s.delete(c), false))) };
    return el;
  };
  const mkEl = (id, lbl = "") => attachCL({ id, textContent: lbl, innerHTML: "", title: "", disabled: false });
  const origById = document.getElementById.bind(document);
  const extra = { "waveform-title": mkEl("waveform-title", "WAVEFORM (EN, S, R, Q, /Q, INV, RACE)"), "btn-bounce-s": mkEl("btn-bounce-s", "Prell-Demo S"), "btn-bounce-r": mkEl("btn-bounce-r", "Prell-Demo R") };
  document.getElementById = (id) => {
    const el = attachCL(origById(id) || extra[id] || null);
    if (el) { seenEls.set(id, el); if (typeof el.getContext === "function" && !el._wCtx) { el._wCtx = true; const og = el.getContext.bind(el); el.getContext = (...a) => hookCtx(og(...a)); } }
    return el;
  };
  const allHtml = () => [...seenEls.values()].map((e) => `${e.innerHTML || ""}\n${e.textContent || ""}`).join("\n");
  const st = { version: "0x17010003", hw_version_expected: "0x17010003", sw_version: "1.0.13", build_ts_raw: "0xF5B49121", build_ts: "2026-11-30 09:04:33", mode: 1, mode_name: "NAND", race_policy: 0, race_policy_name: "Q0", s: 0, r: 0, en: 1, bounce_target: 0, s_eff: 0, r_eff: 0, en_eff: 1, q: 1, q_n: 1, q_prev: 0, invalid: 1, race_flag: 0, changed: 0, last_op: 4, last_op_name: "INVALID", event_seq: 1, change_cnt: 0, invalid_cnt: 1, race_cnt: 0, bounce_active: 0 };
  applyData(st); drawWaveform();
  if (!allHtml().includes("/S=") || !allHtml().includes("/R=")) throw new Error("K2: NAND-Schaltbild ohne /S= oder /R=");
  if (!calls.some((c) => c.text === "/S") || !calls.some((c) => c.text === "/R")) throw new Error("K2: NAND-Spuren /S, /R fehlen");
  if (!document.getElementById("waveform-title").textContent.includes("/S, /R")) throw new Error("K2: Waveform-Titel ohne /S, /R");
  calls.length = 0; applyData({ ...st, mode: 0, mode_name: "NOR", invalid: 0, last_op: 1, last_op_name: "HOLD" }); drawWaveform();
  if (allHtml().includes("/S=") || !calls.some((c) => c.text === "S")) throw new Error("K2: NOR zeigt fälschlich /S");
  state.history = Array.from({ length: 140 }, (_, i) => ({ mode: i < 128 ? 0 : (i < 130 ? 1 : (i < 132 ? 2 : 0)), en: 1, s: 0, r: 0, q: 0, q_n: 1, inv: 0, race: 0 }));
  calls.length = 0; drawWaveform();
  const mc = calls.filter((c) => c.text === "NAND" || c.text === "GATED" || c.text === "NOR");
  if (mc.length < 3 || mc[0].y !== 11 || mc[1].y !== 22 || mc[2].y !== 11) throw new Error("K1: Erwartet y=[11, 22, 11], erhalten: " + JSON.stringify(mc));
  applyData({ ...st, mode: 2, mode_name: "GATED", en: 0, en_eff: 0, invalid: 0, last_op: 6, last_op_name: "LOCKED" });
  const bS = document.getElementById("btn-bounce-s");
  if (!bS.classList.contains("locked") || !bS.textContent.includes("(gesperrt)") || bS.disabled || !bS.title.includes("LOCKED")) throw new Error("K3: EN=0 Markierung fehlt");
  applyData({ ...st, mode: 2, mode_name: "GATED", en: 1, en_eff: 1, invalid: 0, last_op: 1, last_op_name: "HOLD" });
  if (bS.classList.contains("locked") || bS.textContent.includes("(gesperrt)")) throw new Error("K3: .locked bei EN=1 nicht entfernt");
})();
  const st = { version: "0x17020000", hw_version_expected: "0x17020000", sw_version: "1.1.0", build_ts_raw: "0xF5B4C8B8", build_ts: "2026-11-30 17:43:00", race_policy: 0, race_policy_name: "Q0", bounce_target: 0, q_prev: 0, changed: 0, event_seq: 1, change_cnt: 0, invalid_cnt: 0, race_cnt: 0, bounce_active: 0 };
  applyData({ ...st, mode: 3, mode_name: "DLATCH", s: 1, r: 0, en: 1, en_eff: 1, invalid: 0, last_op: 2, last_op_name: "SET", q: 1, q_n: 0 });
  if (!document.getElementById("svg-container").innerHTML.includes("D=1") || !document.getElementById("btn-race").disabled) {
    throw new Error("D-Latch: Schaltbild-Pin D=1 oder deaktivierter Race-Button fehlt");
  }
  state.events = [{ id: 1, t_us: 1200, dt_us: 50, op: "SET", mode: 3, s: 1, r: 0, en: 1, q: 1 }];
  setEvtView(true);
  if (!document.getElementById("evt-tbody").innerHTML.includes("#1")) {
    throw new Error("Ereignis-Log: Tabellenzeile #1 fehlt");
  }
  setEvtView(false);
