const MAX_SAMPLES = 180;
const MODE_META = {
  0: { name: "NOR (Active-High)", hint: "Active-High NOR (1,1 = INVALID)", invOut: 0 },
  1: { name: "NAND (Active-Low)", hint: "Active-Low NAND (0,0 = INVALID)", invOut: 1 },
  2: { name: "Gated SR (EN-gesteuert)", hint: "EN=1: wie NOR · EN=0: gesperrt", invOut: 1 },
  3: { name: "D-Latch (Transparent)", hint: "EN=1: Q folgt D · EN=0: Q gehalten", invOut: 0 },
};
const OP_COLORS = {
  INIT: "#8fa2b8", HOLD: "#38bdf8", SET: "#22c55e", RESET: "#22c55e",
  INVALID: "#ef4444", RACE: "#c084fc", LOCKED: "#f59e0b",
};
const state = {
  data: null, history: [], frozen: false, events: [],
  evtView: false, evtWindowUs: 1000000, evtOverflow: 0, evtDropped: 0, lastEvtId: 0,
};
const $ = (id) => document.getElementById(id);
const bitCol = (v, warn = false) => (warn ? "#f59e0b" : (v ? "#22c55e" : "#64748b"));

function renderSvg(d) {
  const isNand = d.mode === 1, isGated = d.mode === 2, isDlatch = d.mode === 3;
  const sSig = (d.s_eff ?? d.s) ? 1 : 0;
  const rSig = (d.r_eff ?? d.r) ? 1 : 0;
  const enSig = (d.en_eff ?? d.en) ? 1 : 0;
  const qVal = d.q ? 1 : 0;
  const qnVal = d.q_n ? 1 : 0;
  const sLbl = isNand ? `/S=${sSig}` : (isDlatch ? `D=${sSig}` : `S=${sSig}`);
  const rLbl = isNand ? `/R=${rSig}` : `R=${rSig}`;
  const invLbl = isNand ? "(1,1)" : "(0,0)";
  const qCol = d.invalid ? "#ef4444" : (d.race_flag ? "#c084fc" : bitCol(qVal));
  const qnCol = d.invalid ? "#ef4444" : (d.race_flag ? "#c084fc" : bitCol(qnVal));
  const usesNandLatch = isNand || isGated || isDlatch;
  const topGateName = usesNandLatch ? "NAND A" : "NOR A";
  const botGateName = usesNandLatch ? "NAND B" : "NOR B";

  let leftStage = "";
  if (isDlatch) {
    const dNot = 1 - sSig;
    const gA = (sSig & enSig) ? 0 : 1;
    const gB = (dNot & enSig) ? 0 : 1;
    leftStage = `
      <text x="16" y="58" fill="${bitCol(sSig)}" font-size="12" font-weight="700">${sLbl}</text>
      <path d="M 60 54 L 158 54 M 92 54 L 92 140 L 106 140" fill="none" stroke="${bitCol(sSig)}" stroke-width="2.2"/>
      <rect x="106" y="128" width="30" height="24" rx="4" fill="#182230" stroke="${bitCol(dNot)}" stroke-width="1.5"/>
      <text x="121" y="144" text-anchor="middle" fill="#e6edf5" font-size="10" font-weight="700">NOT</text>
      <line x1="136" y1="140" x2="158" y2="140" stroke="${bitCol(dNot)}" stroke-width="2"/>
      <text x="16" y="96" fill="${bitCol(enSig)}" font-size="12" font-weight="700">EN=${enSig}</text>
      <path d="M 60 92 L 150 92 L 150 62 L 158 62 M 150 92 L 150 132 L 158 132" fill="none" stroke="${bitCol(enSig)}" stroke-width="1.8"/>
      <rect x="158" y="42" width="36" height="24" rx="4" fill="#182230" stroke="${bitCol(gA)}" stroke-width="1.5"/>
      <text x="176" y="58" text-anchor="middle" fill="#e6edf5" font-size="10" font-weight="700">NAND</text>
      <rect x="158" y="128" width="36" height="24" rx="4" fill="#182230" stroke="${bitCol(gB)}" stroke-width="1.5"/>
      <text x="176" y="144" text-anchor="middle" fill="#e6edf5" font-size="10" font-weight="700">NAND</text>
      <line x1="194" y1="54" x2="206" y2="54" stroke="${bitCol(gA)}" stroke-width="2.2"/>
      <line x1="194" y1="140" x2="206" y2="140" stroke="${bitCol(gB)}" stroke-width="2.2"/>
    `;
  } else if (isGated) {
    const gA = (sSig & enSig) ? 0 : 1;
    const gB = (rSig & enSig) ? 0 : 1;
    leftStage = `
      <text x="16" y="58" fill="${bitCol(sSig)}" font-size="12" font-weight="700">${sLbl}</text>
      <line x1="60" y1="54" x2="158" y2="54" stroke="${bitCol(sSig)}" stroke-width="2.2"/>
      <rect x="158" y="42" width="36" height="24" rx="4" fill="#182230" stroke="${bitCol(gA)}" stroke-width="1.5"/>
      <text x="176" y="58" text-anchor="middle" fill="#e6edf5" font-size="10" font-weight="700">NAND</text>
      <text x="16" y="144" fill="${bitCol(rSig)}" font-size="12" font-weight="700">${rLbl}</text>
      <line x1="60" y1="140" x2="158" y2="140" stroke="${bitCol(rSig)}" stroke-width="2.2"/>
      <rect x="158" y="128" width="36" height="24" rx="4" fill="#182230" stroke="${bitCol(gB)}" stroke-width="1.5"/>
      <text x="176" y="144" text-anchor="middle" fill="#e6edf5" font-size="10" font-weight="700">NAND</text>
      <text x="16" y="96" fill="${bitCol(enSig)}" font-size="12" font-weight="700">EN=${enSig}</text>
      <path d="M 60 92 L 146 92 L 146 62 L 158 62 M 146 92 L 146 132 L 158 132" fill="none" stroke="${bitCol(enSig)}" stroke-width="1.8"/>
      <line x1="194" y1="54" x2="206" y2="54" stroke="${bitCol(gA)}" stroke-width="2.2"/>
      <line x1="194" y1="140" x2="206" y2="140" stroke="${bitCol(gB)}" stroke-width="2.2"/>
    `;
  } else if (isNand) {
    leftStage = `
      <text x="16" y="58" fill="${bitCol(sSig)}" font-size="12" font-weight="700">${sLbl}</text>
      <line x1="60" y1="54" x2="206" y2="54" stroke="${bitCol(sSig)}" stroke-width="2.2"/>
      <text x="16" y="144" fill="${bitCol(rSig)}" font-size="12" font-weight="700">${rLbl}</text>
      <line x1="60" y1="140" x2="206" y2="140" stroke="${bitCol(rSig)}" stroke-width="2.2"/>
    `;
  } else {
    leftStage = `
      <text x="16" y="62" fill="${bitCol(sSig)}" font-size="12" font-weight="700">${sLbl}</text>
      <path d="M 60 58 L 124 58 L 124 144 L 206 144" fill="none" stroke="${bitCol(sSig)}" stroke-width="2.2"/>
      <text x="16" y="144" fill="${bitCol(rSig)}" font-size="12" font-weight="700">${rLbl}</text>
      <path d="M 60 140 L 98 140 L 98 46 L 206 46" fill="none" stroke="${bitCol(rSig)}" stroke-width="2.2"/>
    `;
  }

  $("svg-container").innerHTML = `<svg viewBox="0 0 390 192" xmlns="http://www.w3.org/2000/svg">
    ${leftStage}
    <rect x="206" y="38" width="76" height="36" rx="6" fill="#182230" stroke="${qCol}" stroke-width="2"/>
    <text x="244" y="60" text-anchor="middle" fill="#e6edf5" font-size="12" font-weight="700">${topGateName}</text>
    <rect x="206" y="116" width="76" height="36" rx="6" fill="#182230" stroke="${qnCol}" stroke-width="2"/>
    <text x="244" y="138" text-anchor="middle" fill="#e6edf5" font-size="12" font-weight="700">${botGateName}</text>
    <line x1="282" y1="56" x2="342" y2="56" stroke="${qCol}" stroke-width="2.5"/>
    <text x="348" y="60" fill="${qCol}" font-size="12" font-weight="700">Q=${qVal}</text>
    <line x1="282" y1="134" x2="342" y2="134" stroke="${qnCol}" stroke-width="2.5"/>
    <text x="348" y="138" fill="${qnCol}" font-size="12" font-weight="700">/Q=${qnVal}</text>
    <path d="M 304 56 L 304 102 L 198 102 L 198 130 L 206 130" fill="none" stroke="${qCol}" stroke-width="1.6" stroke-dasharray="4 2"/>
    <path d="M 316 134 L 316 88 L 194 88 L 194 62 L 206 62" fill="none" stroke="${qnCol}" stroke-width="1.6" stroke-dasharray="4 2"/>
    <text x="195" y="178" text-anchor="middle" fill="${d.invalid ? "#ef4444" : (d.race_flag ? "#c084fc" : "#8fa2b8")}" font-size="11">${d.invalid ? `INVALID ${invLbl}` : (d.race_flag ? `RACE (${d.race_policy_name})` : `Op: ${d.last_op_name}`)}</text>
  </svg>`;
}

function renderTable(d) {
  const isNand = d.mode === 1, isDlatch = d.mode === 3;
  $("tbl-hint").textContent = (MODE_META[d.mode] || MODE_META[0]).hint;
  if (isDlatch) {
    $("tbl-head").innerHTML = "<th>EN</th><th>D</th><th>Q</th><th>/Q</th><th>Funktion</th>";
    const rows = [
      { en: 1, d: 0, q: "0", qn: "1", fn: "Transparent (RESET)" },
      { en: 1, d: 1, q: "1", qn: "0", fn: "Transparent (SET)" },
      { en: 0, d: 0, q: "Q", qn: "/Q", fn: "Gespeichert (LOCKED)" },
      { en: 0, d: 1, q: "Q", qn: "/Q", fn: "Gespeichert (LOCKED)" },
    ];
    $("tbl-body").innerHTML = rows.map((r) => {
      const act = d.en === r.en && d.s === r.d;
      return `<tr class="clickable ${act ? "active-row" : ""}" data-en="${r.en}" data-s="${r.d}" data-r="0">
        <td>${r.en}</td><td>${r.d}</td><td>${r.q}</td><td>${r.qn}</td><td>${r.fn}</td></tr>`;
    }).join("");
    return;
  }
  const sHdr = isNand ? "/S" : "S", rHdr = isNand ? "/R" : "R";
  $("tbl-head").innerHTML = `<th>${sHdr}</th><th>${rHdr}</th><th>Q</th><th>/Q</th><th>Funktion</th>`;
  const rows = isNand ? [
    { s: 1, r: 1, q: "Q", qn: "/Q", fn: "Speichern (Hold)" },
    { s: 0, r: 1, q: "1", qn: "0", fn: "Setzen (Set)" },
    { s: 1, r: 0, q: "0", qn: "1", fn: "Rücksetzen (Reset)" },
    { s: 0, r: 0, q: "1", qn: "1", fn: "Ungültig (Invalid)" },
  ] : [
    { s: 0, r: 0, q: "Q", qn: "/Q", fn: "Speichern (Hold)" },
    { s: 1, r: 0, q: "1", qn: "0", fn: "Setzen (Set)" },
    { s: 0, r: 1, q: "0", qn: "1", fn: "Rücksetzen (Reset)" },
    { s: 1, r: 1, q: "0", qn: "0", fn: "Ungültig (Invalid)" },
  ];
  $("tbl-body").innerHTML = rows.map((r) => {
    const act = d.s === r.s && d.r === r.r;
    return `<tr class="clickable ${act ? "active-row" : ""}" data-s="${r.s}" data-r="${r.r}">
      <td>${r.s}</td><td>${r.r}</td><td>${r.q}</td><td>${r.qn}</td><td>${r.fn}</td></tr>`;
  }).join("");
}

function setLed(id, val, cls) {
  const el = $(id);
  el.querySelector(".v").textContent = val;
  el.className = "led" + (cls ? " " + cls : "");
}

function applyData(d) {
  state.data = d;
  const isNand = d.mode === 1, isDlatch = d.mode === 3;
  $("ver-badge").textContent = `HW ${d.version}`;
  if (d.sw_version) $("sw-ver-badge").textContent = `SW v${d.sw_version}`;
  if (d.build_ts) $("build-ts-badge").textContent = `Build ${d.build_ts}`;
  $("seq-val").textContent = d.event_seq;
  const pill = $("op-pill");
  pill.textContent = d.last_op_name;
  pill.style.color = OP_COLORS[d.last_op_name] || "#e6edf5";
  $("mode-lbl").textContent = (MODE_META[d.mode] || MODE_META[0]).name;
  $("bounce-lbl").style.display = d.bounce_active ? "inline" : "none";
  document.querySelectorAll(".mode-btn").forEach((b) => b.classList.toggle("active", Number(b.dataset.mode) === d.mode));
  document.querySelectorAll(".pol-btn").forEach((b) => {
    b.classList.toggle("active", Number(b.dataset.pol) === d.race_policy);
    b.disabled = isDlatch;
    b.classList.toggle("locked", isDlatch);
    b.title = isDlatch ? "Im D-Latch-Modus gibt es keinen S/R-Race-Zustand." : "";
  });
  $("btn-s").textContent = `${isDlatch ? "D" : (isNand ? "/S" : "S")}: ${d.s}`;
  $("btn-r").style.display = isDlatch ? "none" : "inline-block";
  $("btn-r").textContent = `${isNand ? "/R" : "R"}: ${d.r}`;
  $("btn-en").textContent = `EN: ${d.en}`;
  $("btn-en").classList.toggle("active", d.en === 1);
  const raceBtn = $("btn-race");
  raceBtn.disabled = isDlatch;
  raceBtn.classList.toggle("locked", isDlatch);
  raceBtn.textContent = isDlatch ? "Race (n/a im D-Latch)" : (d.mode === 2 ? "Race (EN 1→0)" : (isNand ? "Race (00→11)" : "Race (11→00)"));
  raceBtn.title = isDlatch ? "Im D-Latch-Modus gibt es keinen S/R-Race-Zustand." : "";
  const locked = (d.mode === 2 || isDlatch) && d.en === 0;
  for (const [id, base, tgt] of [["btn-bounce-s", isDlatch ? "Prell-Demo D" : "Prell-Demo S", 0], ["btn-bounce-r", "Prell-Demo R", 1]]) {
    const b = $(id);
    if (isDlatch && tgt === 1) { b.style.display = "none"; continue; }
    b.style.display = "inline-block";
    b.classList.toggle("locked", locked);
    b.textContent = locked ? `${base} (gesperrt)` : base;
    b.title = locked ? "Gesperrt: EN=0 (LOCKED). Erst EN=1 setzen." : "";
  }
  setLed("led-q", d.q, d.invalid ? "on-err" : (d.race_flag ? "on-race" : (d.q ? "on-ok" : "")));
  setLed("led-qn", d.q_n, d.invalid ? "on-err" : (d.race_flag ? "on-race" : (d.q_n ? "on-ok" : "")));
  setLed("led-inv", d.invalid, d.invalid ? "on-err" : "");
  setLed("led-race", d.race_flag, d.race_flag ? "on-race" : "");
  setLed("led-en", d.en_eff ?? d.en, (d.en_eff ?? d.en) ? "on-ok" : "on-warn");
  $("cnt-chg").textContent = d.change_cnt;
  $("cnt-inv").textContent = d.invalid_cnt;
  $("cnt-race").textContent = d.race_cnt;
  if (!state.frozen) {
    state.history.push({ mode: d.mode, en: d.en_eff ?? d.en, s: d.s_eff ?? d.s, r: d.r_eff ?? d.r, q: d.q, q_n: d.q_n, inv: d.invalid, race: d.race_flag });
    if (state.history.length > MAX_SAMPLES) state.history.shift();
  }
  renderSvg(d);
  renderTable(d);
  drawWaveform();
}

function drawWaveform() {
  const c = $("wave-canvas");
  if (!c || typeof c.getContext !== "function") return;
  const ctx = c.getContext("2d");
  if (!ctx) return;
  const rect = c.parentElement ? c.parentElement.getBoundingClientRect() : { width: 640, height: 220 };
  const w = Math.max(200, rect.width || 640), h = Math.max(120, rect.height || 220);
  const dpr = window.devicePixelRatio || 1;
  c.width = Math.round(w * dpr); c.height = Math.round(h * dpr);
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  ctx.clearRect(0, 0, w, h);
  const hist = state.history;
  if (!hist.length) return;
  const isNand = (state.data?.mode ?? hist[hist.length - 1].mode) === 1;
  const isDlatch = (state.data?.mode ?? hist[hist.length - 1].mode) === 3;
  const sLbl = isDlatch ? "D" : (isNand ? "/S" : "S"), rLbl = isNand ? "/R" : "R";
  if ($("waveform-title")) $("waveform-title").textContent = isDlatch ? "Waveform (EN, D, Q, /Q, RACE)" : `Waveform (EN, ${sLbl}, ${rLbl}, Q, /Q, INV, RACE)`;
  const traces = isDlatch
    ? [{ k: "en", lbl: "EN", col: "#38bdf8" }, { k: "s", lbl: "D", col: "#fbbf24" }, { k: "q", lbl: "Q", col: "#22c55e" }, { k: "q_n", lbl: "/Q", col: "#34d399" }, { k: "race", lbl: "RACE", col: "#c084fc" }]
    : [{ k: "en", lbl: "EN", col: "#38bdf8" }, { k: "s", lbl: sLbl, col: "#fbbf24" }, { k: "r", lbl: rLbl, col: "#fb923c" }, { k: "q", lbl: "Q", col: "#22c55e" }, { k: "q_n", lbl: "/Q", col: "#34d399" }, { k: "inv", lbl: "INV", col: "#ef4444" }, { k: "race", lbl: "RACE", col: "#c084fc" }];
  const topPad = 24, botPad = 10, leftPad = 42, plotW = Math.max(40, w - leftPad - 10), rowH = Math.max(16, (h - topPad - botPad) / traces.length);
  const stepX = plotW / Math.max(1, MAX_SAMPLES - 1), xOff = leftPad + Math.max(0, MAX_SAMPLES - hist.length) * stepX;
  let mStagger = 0;
  for (let i = 1; i < hist.length; i++) {
    if (hist[i].mode !== hist[i - 1].mode) {
      const mx = xOff + i * stepX, mName = hist[i].mode === 1 ? "NAND" : (hist[i].mode === 2 ? "GATED" : (hist[i].mode === 3 ? "DLATCH" : "NOR"));
      const my = 11 + (mStagger % 2) * 11; mStagger++;
      ctx.save(); ctx.strokeStyle = "#475569"; ctx.setLineDash([3, 3]); ctx.beginPath(); ctx.moveTo(mx, topPad - 6); ctx.lineTo(mx, h - botPad); ctx.stroke();
      ctx.setLineDash([]); ctx.fillStyle = "#38bdf8"; ctx.font = "10px monospace"; ctx.fillText(mName, mx + 3, my); ctx.restore();
    }
  }
  traces.forEach((tr, idx) => {
    const baseY = topPad + idx * rowH + rowH * 0.72, amp = Math.max(6, rowH * 0.52);
    ctx.fillStyle = tr.col; ctx.font = "10px monospace"; ctx.fillText(tr.lbl, 6, baseY);
    ctx.strokeStyle = tr.col; ctx.lineWidth = 1.8; ctx.beginPath();
    hist.forEach((pt, i) => {
      const px = xOff + i * stepX, py = baseY - (pt[tr.k] ? amp : 0);
      if (i === 0) ctx.moveTo(px, py);
      else { const prevY = baseY - (hist[i - 1][tr.k] ? amp : 0); if (prevY !== py) ctx.lineTo(px, prevY); ctx.lineTo(px, py); }
    });
    ctx.stroke();
  });
}

function updateEvtWarn() {
  const el = $("evt-warn");
  if (!el) return;
  if (state.evtOverflow || state.evtDropped > 0) {
    el.style.display = "block";
    el.textContent = `FIFO-Überlauf: ${state.evtDropped} Ereignisse verworfen (64-Einträge-LUTRAM-FIFO).`;
  } else {
    el.style.display = "none";
  }
}

function drawEventTimeline() {
  const c = $("evt-canvas");
  if (!c || typeof c.getContext !== "function") return;
  const ctx = c.getContext("2d");
  if (!ctx) return;
  const rect = c.parentElement ? c.parentElement.getBoundingClientRect() : { width: 520, height: 112 };
  const w = Math.max(160, rect.width || 520), h = Math.max(96, rect.height || 112);
  const dpr = window.devicePixelRatio || 1;
  c.width = Math.round(w * dpr); c.height = Math.round(h * dpr);
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  ctx.clearRect(0, 0, w, h);
  const latestUs = state.events.length ? state.events[state.events.length - 1].t_us : 0;
  const startUs = Math.max(0, latestUs - state.evtWindowUs);
  const spanUs = Math.max(1, state.evtWindowUs);
  const plotLeft = 36, plotW = Math.max(40, w - plotLeft - 12);
  const xOf = (t) => plotLeft + ((Math.max(startUs, Math.min(latestUs, t)) - startUs) / spanUs) * plotW;

  ctx.fillStyle = "#8fa2b8"; ctx.font = "10px monospace";
  ctx.fillText(`Fenster: ${(state.evtWindowUs / 1e6).toFixed(0)}s · ${state.events.length} Einträge`, 8, 12);

  const lanes = [
    { lbl: "S/D", base: 34, col: "#38bdf8", val: (e) => (e.s ? 1 : 0) },
    { lbl: "R",   base: 56, col: "#f59e0b", val: (e) => (e.mode === 3 ? 0 : (e.r ? 1 : 0)) },
    { lbl: "Q",   base: 78, col: "#22c55e", val: (e) => (e.q ? 1 : 0) },
  ];
  const winEvs = state.events.filter((e) => e.t_us >= startUs);
  for (const ln of lanes) {
    ctx.fillStyle = ln.col;
    ctx.fillText(ln.lbl, 8, ln.base - 2);
    ctx.strokeStyle = "#243042"; ctx.lineWidth = 1;
    ctx.beginPath(); ctx.moveTo(plotLeft, ln.base); ctx.lineTo(plotLeft + plotW, ln.base); ctx.stroke();
    if (winEvs.length) {
      ctx.strokeStyle = ln.col; ctx.lineWidth = 1.6;
      ctx.beginPath();
      let prevY = ln.base - (ln.val(winEvs[0]) ? 11 : 0);
      ctx.moveTo(plotLeft, prevY);
      for (const ev of winEvs) {
        const x = xOf(ev.t_us);
        const y = ln.base - (ln.val(ev) ? 11 : 0);
        if (y !== prevY) { ctx.lineTo(x, prevY); prevY = y; }
        ctx.lineTo(x, y);
      }
      ctx.lineTo(plotLeft + plotW, prevY);
      ctx.stroke();
    }
  }

  for (const ev of winEvs) {
    const x = xOf(ev.t_us);
    ctx.strokeStyle = OP_COLORS[ev.op] || "#38bdf8";
    ctx.lineWidth = 1.5;
    ctx.beginPath(); ctx.moveTo(x, 18); ctx.lineTo(x, h - 8); ctx.stroke();
  }
}

function renderEventList() {
  const tb = $("evt-tbody");
  if (!tb) return;
  const mShort = { 0: "NOR", 1: "NAND", 2: "GATED", 3: "DLATCH" };
  const recent = state.events.slice(-60).reverse();
  tb.innerHTML = recent.map((e) => {
    const pin = (e.mode === 3 ? `D=${e.s}` : `S=${e.s}/R=${e.r}`) + ` E=${e.en}`;
    return `<tr><td>#${e.id}</td><td>${(e.t_us / 1000).toFixed(2)}</td><td>${e.dt_us}</td><td>${e.op}</td><td>${mShort[e.mode] || "NOR"}</td><td>${pin}</td><td>${e.q}</td></tr>`;
  }).join("");
  updateEvtWarn();
  drawEventTimeline();
}

async function pollEvents() {
  if (typeof fetch !== "function") return;
  try {
    const r = await fetch(`/api/events?since=${state.lastEvtId}&limit=500`);
    if (!r.ok) return;
    const p = await r.json();
    state.evtOverflow = p.overflow || 0;
    state.evtDropped = p.dropped || 0;
    for (const ev of (p.events || [])) {
      state.events.push(ev);
      if (ev.id > state.lastEvtId) state.lastEvtId = ev.id;
    }
    if (state.events.length > 2000) state.events = state.events.slice(-2000);
    if (state.evtView) renderEventList();
  } catch (_) {}
}

function setEvtView(active) {
  state.evtView = active;
  if ($("tab-sample")) $("tab-sample").classList.toggle("active", !active);
  if ($("tab-events")) $("tab-events").classList.toggle("active", active);
  if ($("sample-view")) $("sample-view").style.display = active ? "none" : "block";
  if ($("sample-controls")) $("sample-controls").style.display = active ? "none" : "flex";
  if ($("events-view")) $("events-view").style.display = active ? "flex" : "none";
  if ($("events-controls")) $("events-controls").style.display = active ? "flex" : "none";
  if (active) { pollEvents(); renderEventList(); }
}

async function postJson(url, body) {
  const r = await fetch(url, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
  if (r.ok) applyData(await r.json());
}
async function poll() {
  try { const r = await fetch("/api/status"); if (r.ok) applyData(await r.json()); } catch (_) {}
}

document.querySelectorAll(".mode-btn").forEach((b) => b.addEventListener("click", () => postJson("/api/ctrl", { mode: Number(b.dataset.mode) })));
document.querySelectorAll(".pol-btn").forEach((b) => b.addEventListener("click", () => { if (!b.disabled) postJson("/api/ctrl", { race_policy: Number(b.dataset.pol) }); }));
$("btn-s").addEventListener("click", () => state.data && postJson("/api/inputs", { s: state.data.s ? 0 : 1 }));
$("btn-r").addEventListener("click", () => state.data && postJson("/api/inputs", { r: state.data.r ? 0 : 1 }));
$("btn-en").addEventListener("click", () => state.data && postJson("/api/inputs", { en: state.data.en ? 0 : 1 }));
$("btn-race").addEventListener("click", async () => {
  const m = state.data ? state.data.mode : 0;
  if (m === 3) return;
  if (m === 2) { await postJson("/api/inputs", { s: 1, r: 1, en: 1 }); await postJson("/api/inputs", { en: 0 }); await postJson("/api/inputs", { s: 0, r: 0 }); return; }
  const p = m === 1 ? 0 : 1;
  await postJson("/api/inputs", { s: p, r: p, en: 1 }); await postJson("/api/ctrl", { sim_release: 1 });
});
$("btn-bounce-s").addEventListener("click", async () => { await postJson("/api/inputs", { bounce_target: 0 }); await postJson("/api/ctrl", { bounce_trig: 1 }); });
$("btn-bounce-r").addEventListener("click", async () => { await postJson("/api/inputs", { bounce_target: 1 }); await postJson("/api/ctrl", { bounce_trig: 1 }); });
$("btn-clr").addEventListener("click", () => postJson("/api/ctrl", { clear_cnt: 1 }));
$("btn-rst").addEventListener("click", () => postJson("/api/ctrl", { soft_reset: 1 }));
$("btn-freeze").addEventListener("click", () => { state.frozen = !state.frozen; $("btn-freeze").classList.toggle("active", state.frozen); $("btn-freeze").textContent = state.frozen ? "Unfreeze" : "Hold Freeze"; });
$("tab-sample")?.addEventListener("click", () => setEvtView(false));
$("tab-events")?.addEventListener("click", () => setEvtView(true));
document.querySelectorAll(".win-btn").forEach((b) => b.addEventListener("click", () => {
  state.evtWindowUs = Number(b.dataset.win);
  document.querySelectorAll(".win-btn").forEach((x) => x.classList.toggle("active", x === b));
  renderEventList();
}));
$("btn-evt-clr")?.addEventListener("click", async () => {
  state.events = []; state.lastEvtId = 0; state.evtOverflow = 0; state.evtDropped = 0;
  await postJson("/api/ctrl", { clear_events: 1 });
  renderEventList();
});

if (typeof ResizeObserver !== "undefined" && $("svg-container")) {
  new ResizeObserver(() => { drawWaveform(); if (state.evtView) drawEventTimeline(); }).observe($("svg-container"));
}
if (typeof setInterval === "function") { setInterval(poll, 250); setInterval(pollEvents, 250); }
poll();
