const state = {
  frozen: false,
  history: [],
  maxSamples: 140,
  last: null,
};

const api = {
  async status() {
    const r = await fetch("/api/status", { cache: "no-store" });
    return r.json();
  },
  async ctrl(payload) {
    const r = await fetch("/api/ctrl", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
    return r.json();
  },
  async inputs(payload) {
    const r = await fetch("/api/inputs", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
    return r.json();
  },
};

function renderSchematic(d) {
  const strokeQ = d.q ? "#22c55e" : "#64748b";
  const strokeQn = d.q_n ? "#22c55e" : "#64748b";
  const fbFromQ = d.invalid ? "#ef4444" : strokeQ;
  const fbFromQn = d.invalid ? "#ef4444" : strokeQn;
  const gateName = d.mode === 0 ? "NOR" : "NAND";

  let gateBlock = `
    <rect x="130" y="32" width="72" height="38" rx="8" fill="#182230" stroke="#38bdf8" stroke-width="1.8"/>
    <text x="166" y="55" text-anchor="middle" fill="#e6edf5" font-size="12" font-weight="600">${gateName}</text>
    <rect x="130" y="104" width="72" height="38" rx="8" fill="#182230" stroke="#38bdf8" stroke-width="1.8"/>
    <text x="166" y="127" text-anchor="middle" fill="#e6edf5" font-size="12" font-weight="600">${gateName}</text>
  `;

  if (d.mode === 2) {
    const enCol = d.en ? "#22c55e" : "#64748b";
    gateBlock = `
      <line x1="62" y1="162" x2="112" y2="162" stroke="${enCol}" stroke-width="2"/>
      <text x="36" y="166" text-anchor="middle" fill="${enCol}" font-size="11" font-weight="600">EN=${d.en}</text>
      <line x1="112" y1="48" x2="112" y2="162" stroke="${enCol}" stroke-width="1.5" stroke-dasharray="3 2"/>
      <line x1="112" y1="48" x2="130" y2="48" stroke="${enCol}" stroke-width="1.5"/>
      <line x1="112" y1="120" x2="130" y2="120" stroke="${enCol}" stroke-width="1.5"/>
      <circle cx="112" cy="120" r="2.6" fill="${enCol}"/>
      <rect x="130" y="32" width="72" height="38" rx="8" fill="#182230" stroke="#38bdf8" stroke-width="1.8"/>
      <text x="166" y="55" text-anchor="middle" fill="#e6edf5" font-size="11" font-weight="600">G-NAND</text>
      <rect x="130" y="104" width="72" height="38" rx="8" fill="#182230" stroke="#38bdf8" stroke-width="1.8"/>
      <text x="166" y="127" text-anchor="middle" fill="#e6edf5" font-size="11" font-weight="600">G-NAND</text>
    `;
  }

  document.getElementById("svg-container").innerHTML = `
    <svg viewBox="0 0 336 178" xmlns="http://www.w3.org/2000/svg">
      <text x="18" y="45" fill="#e6edf5" font-size="12" font-weight="600">${d.mode === 1 ? "/" : ""}S=${d.s_eff}</text>
      <text x="18" y="137" fill="#e6edf5" font-size="12" font-weight="600">${d.mode === 1 ? "/" : ""}R=${d.r_eff}</text>

      <!-- Primaere Eingaenge S / R -->
      <line x1="48" y1="41" x2="130" y2="41" stroke="${d.s_eff ? "#38bdf8" : "#64748b"}" stroke-width="2"/>
      <line x1="48" y1="133" x2="130" y2="133" stroke="${d.r_eff ? "#38bdf8" : "#64748b"}" stroke-width="2"/>

      <!-- Ausgaenge Q / /Q -->
      <line x1="202" y1="51" x2="288" y2="51" stroke="${strokeQ}" stroke-width="2.2"/>
      <line x1="202" y1="123" x2="288" y2="123" stroke="${strokeQn}" stroke-width="2.2"/>

      <!-- Rueckkopplung Q -> unteres Gatter (oben im Mittelkanal, ohne Block-Ueberlappung) -->
      <circle cx="246" cy="51" r="3" fill="${fbFromQ}"/>
      <polyline points="246,51 246,84 96,84 96,113 130,113" fill="none" stroke="${fbFromQ}" stroke-width="1.7"/>

      <!-- Rueckkopplung /Q -> oberes Gatter (unten im Mittelkanal, ohne Block-Ueberlappung) -->
      <circle cx="230" cy="123" r="3" fill="${fbFromQn}"/>
      <polyline points="230,123 230,90 84,90 84,61 130,61" fill="none" stroke="${fbFromQn}" stroke-width="1.7"/>

      ${gateBlock}

      <text x="295" y="55" fill="${strokeQ}" font-size="12" font-weight="700">Q=${d.q}</text>
      <text x="295" y="127" fill="${strokeQn}" font-size="12" font-weight="700">/Q=${d.q_n}</text>
    </svg>
  `;
}

function renderTruthTable(d) {
  const head = document.getElementById("tbl-head");
  const body = document.getElementById("tbl-body");
  const hint = document.getElementById("tbl-hint");

  let rows = [];
  if (d.mode === 0) {
    hint.textContent = "Active-High NOR";
    head.innerHTML = "<th>S</th><th>R</th><th>Wirkung</th><th>Q</th><th>/Q</th>";
    rows = [
      { s: 0, r: 0, en: d.en, act: "HOLD", q: d.q, qn: d.q_n },
      { s: 1, r: 0, en: d.en, act: "SET", q: 1, qn: 0 },
      { s: 0, r: 1, en: d.en, act: "RESET", q: 0, qn: 1 },
      { s: 1, r: 1, en: d.en, act: "INVALID", q: 0, qn: 0 },
    ];
  } else if (d.mode === 1) {
    hint.textContent = "Active-Low NAND";
    head.innerHTML = "<th>/S</th><th>/R</th><th>Wirkung</th><th>Q</th><th>/Q</th>";
    rows = [
      { s: 1, r: 1, en: d.en, act: "HOLD", q: d.q, qn: d.q_n },
      { s: 0, r: 1, en: d.en, act: "SET", q: 1, qn: 0 },
      { s: 1, r: 0, en: d.en, act: "RESET", q: 0, qn: 1 },
      { s: 0, r: 0, en: d.en, act: "INVALID", q: 1, qn: 1 },
    ];
  } else {
    hint.textContent = "Gated SR (EN-gesteuert)";
    head.innerHTML = "<th>EN</th><th>S</th><th>R</th><th>Wirkung</th><th>Q</th>";
    rows = [
      { s: d.s, r: d.r, en: 0, act: "LOCKED", q: d.q, qn: d.q_n },
      { s: 0, r: 0, en: 1, act: "HOLD", q: d.q, qn: d.q_n },
      { s: 1, r: 0, en: 1, act: "SET", q: 1, qn: 0 },
      { s: 0, r: 1, en: 1, act: "RESET", q: 0, qn: 1 },
      { s: 1, r: 1, en: 1, act: "INVALID", q: 1, qn: 1 },
    ];
  }

  body.innerHTML = "";
  for (const row of rows) {
    const isMatch =
      row.s === d.s && row.r === d.r && (d.mode !== 2 || row.en === d.en);
    const tr = document.createElement("tr");
    tr.className = "clickable" + (isMatch ? " active-row" : "");
    tr.innerHTML =
      d.mode === 2
        ? `<td>${row.en}</td><td>${row.s}</td><td>${row.r}</td><td>${row.act}</td><td>${row.q}</td>`
        : `<td>${row.s}</td><td>${row.r}</td><td>${row.act}</td><td>${row.q}</td><td>${row.qn}</td>`;
    tr.addEventListener("click", async () => {
      const next = await api.inputs({ s: row.s, r: row.r, en: row.en });
      applyData(next);
    });
    body.appendChild(tr);
  }
}

function drawWaveform() {
  const _hist = (state && Array.isArray(state.history)) ? state.history : [];
  const curMode = (typeof window._lastMode === "number") ? window._lastMode : (_hist.length ? _hist[_hist.length - 1].mode : 0);
  const canvas = document.getElementById("wave-canvas");
  const rect = canvas.parentElement.getBoundingClientRect();
  const dpr = window.devicePixelRatio || 1;
  const w = Math.max(120, Math.floor(rect.width));
  const h = Math.max(80, Math.floor(rect.height));

  if (canvas.width !== w * dpr || canvas.height !== h * dpr) {
    canvas.width = w * dpr;
    canvas.height = h * dpr;
  }

  const ctx = canvas.getContext("2d");
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  ctx.clearRect(0, 0, w, h);

  const channels = [
    { key: "en_eff", label: "EN", color: "#38bdf8" },
    { key: "s_eff", label: (curMode === 1 ? "/S" : "S"), color: "#22c55e" },
    { key: "r_eff", label: (curMode === 1 ? "/R" : "R"), color: "#f59e0b" },
    { key: "q", label: "Q", color: "#34d399" },
    { key: "q_n", label: "/Q", color: "#60a5fa" },
    { key: "invalid", label: "INV", color: "#ef4444" },
    { key: "race_flag", label: "RACE", color: "#c084fc" },
  ];

  const leftPad = 38;
  const plotW = Math.max(20, w - leftPad - 8);
  const stepX = plotW / Math.max(1, state.maxSamples - 1);
  const laneH = h / channels.length;
  const samples = state.history;

  channels.forEach((ch, idx) => {
    const y0 = idx * laneH;
    ctx.strokeStyle = "#1e293b";
    ctx.lineWidth = 1;
    ctx.beginPath();
    ctx.moveTo(leftPad, y0 + laneH - 2);
    ctx.lineTo(w - 6, y0 + laneH - 2);
    ctx.stroke();

    ctx.fillStyle = ch.color;
    ctx.font = "10px ui-monospace, monospace";
    ctx.fillText(ch.label, 4, y0 + laneH * 0.65);

    if (samples.length > 1) {
      ctx.strokeStyle = ch.color;
      ctx.lineWidth = 1.6;
      ctx.beginPath();
      samples.forEach((pt, i) => {
        const val = pt[ch.key] ? 1 : 0;
        const yHigh = y0 + 5;
        const yLow = y0 + laneH - 6;
        const y = val ? yHigh : yLow;
        const x = leftPad + i * stepX;
        if (i === 0) {
          ctx.moveTo(x, y);
        } else {
          const prevVal = samples[i - 1][ch.key] ? 1 : 0;
          if (prevVal !== val) ctx.lineTo(x, samples[i - 1][ch.key] ? yHigh : yLow);
          ctx.lineTo(x, y);
        }
      });
      ctx.stroke();
    }
  });

  const MODE_TAGS = ["NOR", "NAND", "GATED"];
  const mN = state.history.length;
  if (mN > 1) {
    ctx.save();
    try {
      ctx.setLineDash([3, 3]);
      ctx.strokeStyle = "#f59e0b";
      ctx.fillStyle = "#f59e0b";
      ctx.lineWidth = 1;
      ctx.font = "10px monospace";
      let row0RightX = -1e9;
      for (let i = 1; i < mN; i++) {
        if (state.history[i].mode !== undefined && state.history[i - 1].mode !== undefined &&
            state.history[i].mode !== state.history[i - 1].mode) {
          const mx = leftPad + i * stepX;
          ctx.beginPath();
          ctx.moveTo(mx, 2);
          ctx.lineTo(mx, h - 2);
          ctx.stroke();
          const _mw = Math.max(ctx.measureText ? ctx.measureText(MODE_TAGS[state.history[i].mode] || "").width : 0, String(MODE_TAGS[state.history[i].mode] || "").length * 6) + 4;
          let _my = 11;
          if ((Math.min(mx + 3, w - 38)) < row0RightX + 4) { _my = 22; } else { row0RightX = (Math.min(mx + 3, w - 38)) + _mw; }
          ctx.fillText(MODE_TAGS[state.history[i].mode] || "", Math.min(mx + 3, w - 38), _my);
        }
      }
    } finally {
      ctx.restore();
    }
  }
}

function setLed(id, val, cls) {
  const el = document.getElementById(id);
  el.querySelector(".v").textContent = String(val);
  el.className = "led" + (val ? ` ${cls}` : "");
}

function applyData(d) {
  window._lastMode = d.mode;
  state.last = d;
  const hwBadge = document.getElementById("ver-badge");
  hwBadge.textContent = `HW ${d.version}`;
  const mismatch = d.hw_version_expected && d.version !== d.hw_version_expected;
  hwBadge.style.borderColor = mismatch ? "var(--warn)" : "";
  hwBadge.style.color = mismatch ? "var(--warn)" : "";
  hwBadge.title = mismatch ? `Erwartet ${d.hw_version_expected} (Vivado-Build ausstehend)` : "Bitstream aktuell";
  const rb = document.getElementById("btn-race"); if (rb) rb.textContent = d.mode === 1 ? "Race (00→11)" : d.mode === 2 ? "Race (EN 1→0)" : "Race (11→00)";
  const bs = document.getElementById("btn-bounce-s"); if (bs) bs.textContent = d.mode === 1 ? "Prell-Demo /S" : "Prell-Demo S";
  const br = document.getElementById("btn-bounce-r"); if (br) br.textContent = d.mode === 1 ? "Prell-Demo /R" : "Prell-Demo R";
  const swBadge = document.getElementById("sw-ver-badge");
  if (swBadge) swBadge.textContent = d.sw_version ? `SW v${d.sw_version}` : "SW n/a";
  const tsBadge = document.getElementById("build-ts-badge");
  if (tsBadge && d.build_ts) {
    tsBadge.textContent = `Build ${d.build_ts}`;
    tsBadge.title = `USR_ACCESSE2 @ 0x1C = ${d.build_ts_raw || ""}`;
  }
  document.getElementById("seq-val").textContent = d.event_seq;
  document.getElementById("op-pill").textContent = d.last_op_name;
  document.getElementById("mode-lbl").textContent =
    d.mode === 0 ? "NOR (Active-High)" : d.mode === 1 ? "NAND (Active-Low)" : "Gated SR (EN)";
  document.getElementById("bounce-lbl").style.display = d.bounce_active ? "inline" : "none";

  document.querySelectorAll(".mode-btn").forEach((b) => {
    b.classList.toggle("active", Number(b.dataset.mode) === d.mode);
  });
  document.querySelectorAll(".pol-btn").forEach((b) => {
    b.classList.toggle("active", Number(b.dataset.pol) === d.race_policy);
  });

  document.getElementById("btn-s").textContent = `${d.mode === 1 ? "/S" : "S"}: ${d.s}`;
  document.getElementById("btn-r").textContent = `${d.mode === 1 ? "/R" : "R"}: ${d.r}`;
  document.getElementById("btn-en").textContent = `EN: ${d.en}`;
  document.getElementById("btn-s").classList.toggle("active", Boolean(d.s));
  document.getElementById("btn-r").classList.toggle("active", Boolean(d.r));
  document.getElementById("btn-en").classList.toggle("active", Boolean(d.en));

  setLed("led-q", d.q, "on-ok");
  setLed("led-qn", d.q_n, "on-ok");
  setLed("led-inv", d.invalid, "on-err");
  setLed("led-race", d.race_flag, "on-race");
  setLed("led-en", d.en_eff, "on-warn");

  document.getElementById("cnt-chg").textContent = d.change_cnt;
  document.getElementById("cnt-inv").textContent = d.invalid_cnt;
  document.getElementById("cnt-race").textContent = d.race_cnt;

  renderSchematic(d);
  renderTruthTable(d);

  if (!state.frozen) {
    state.history.push(d);
    if (state.history.length > state.maxSamples) state.history.shift();
  }
  drawWaveform();

  const wfT = document.getElementById("waveform-title") || (document.querySelectorAll ? [...document.querySelectorAll(".panel-title,.card-title,h2,h3,span,div")] : []).find(e => e.children.length === 0 && /^WAVEFORM\s*\(/i.test(e.textContent.trim()));
  if (wfT) wfT.textContent = d.mode === 1 ? "WAVEFORM (EN, /S, /R, Q, /Q, INV, RACE)" : "WAVEFORM (EN, S, R, Q, /Q, INV, RACE)";
  const isBounceLocked = (d.mode === 2 && !d.en_eff);
  const btns = (document.querySelectorAll ? [...document.querySelectorAll("button")] : []);
  const bS = document.getElementById("btn-bounce-s") || btns.find(b => /Prell-Demo\s+\/?S\b/.test(b.textContent));
  const bR = document.getElementById("btn-bounce-r") || btns.find(b => /Prell-Demo\s+\/?R\b/.test(b.textContent));
  for (const [b, sig] of [[bS, "S"], [bR, "R"]]) {
    if (!b) continue;
    b.textContent = d.mode === 1 ? `Prell-Demo /${sig}` : (isBounceLocked ? `Prell-Demo ${sig} (gesperrt)` : `Prell-Demo ${sig}`);
    b.classList.toggle("locked", isBounceLocked);
    b.title = isBounceLocked ? `EN=0: Latch gesperrt (LOCKED) – das Prellen ist an ${sig} sichtbar, ändert Q aber nicht` : "";
  }
}

function bindEvents() {
  document.querySelectorAll(".mode-btn").forEach((b) => {
    b.addEventListener("click", async () => applyData(await api.ctrl({ mode: Number(b.dataset.mode) })));
  });
  document.querySelectorAll(".pol-btn").forEach((b) => {
    b.addEventListener("click", async () => applyData(await api.ctrl({ race_policy: Number(b.dataset.pol) })));
  });
  document.getElementById("btn-s").addEventListener("click", async () => {
    const cur = state.last ? state.last.s : 0;
    applyData(await api.inputs({ s: cur ? 0 : 1 }));
  });
  document.getElementById("btn-r").addEventListener("click", async () => {
    const cur = state.last ? state.last.r : 0;
    applyData(await api.inputs({ r: cur ? 0 : 1 }));
  });
  document.getElementById("btn-en").addEventListener("click", async () => {
    const cur = state.last ? state.last.en : 1;
    applyData(await api.inputs({ en: cur ? 0 : 1 }));
  });
  document.getElementById("btn-race").addEventListener("click", async () => {
    const mode = state.last ? state.last.mode : 0;
    if (mode === 2) {
      await api.inputs({ s: 1, r: 1, en: 1 });
      await api.inputs({ en: 0 });
      applyData(await api.inputs({ s: 0, r: 0 }));
      return;
    }
    const invLvl = mode === 1 ? 0 : 1;
    await api.inputs({ s: invLvl, r: invLvl, en: 1 });
    applyData(await api.ctrl({ sim_release: 1 }));
  });
  document.getElementById("btn-bounce-s").addEventListener("click", async () => {
    await api.inputs({ bounce_target: 0 });
    applyData(await api.ctrl({ bounce_trig: 1 }));
  });
  document.getElementById("btn-bounce-r").addEventListener("click", async () => {
    await api.inputs({ bounce_target: 1 });
    applyData(await api.ctrl({ bounce_trig: 1 }));
  });
  document.getElementById("btn-clr").addEventListener("click", async () => {
    applyData(await api.ctrl({ clear_cnt: 1 }));
  });
  document.getElementById("btn-rst").addEventListener("click", async () => {
    applyData(await api.ctrl({ soft_reset: 1 }));
  });
  document.getElementById("btn-freeze").addEventListener("click", (e) => {
    state.frozen = !state.frozen;
    e.target.classList.toggle("active", state.frozen);
    e.target.textContent = state.frozen ? "Frozen" : "Hold Freeze";
  });

  const ro = new ResizeObserver(() => drawWaveform());
  ro.observe(document.getElementById("wave-canvas").parentElement);
}

async function poll() {
  try {
    const d = await api.status();
    applyData(d);
  } catch (_) {}
}

bindEvents();
poll();
setInterval(poll, 120);
