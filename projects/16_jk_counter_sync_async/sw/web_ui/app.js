(() => {
  "use strict";

  const POLL_MS = 40;
  const MAX_SAMPLES = 220;

  let lastState = null;
  let lastSeq = -1;
  let holdWave = false;
  let inFlight = false;
  let tailTicks = 24;
  let lastClkVis = -1;
  let tableDir = -1;
  const samples = [];

  const $ = (id) => document.getElementById(id);
  const bin4 = (v) => (v & 0xF).toString(2).padStart(4, "0");
  const hex1 = (v) => (v & 0xF).toString(16).toUpperCase();

  function buildDualSvg() {
    const svg = $("dual-svg");
    const ns = "http://www.w3.org/2000/svg";
    const el = (tag, attrs = {}, text = null) => {
      const n = document.createElementNS(ns, tag);
      for (const [k, v] of Object.entries(attrs)) n.setAttribute(k, v);
      if (text !== null) n.textContent = text;
      return n;
    };

    svg.innerHTML = "";
    const xs = [115, 290, 465, 640];

    svg.appendChild(el("rect", { x: 8, y: 6, width: 764, height: 145, rx: 8, fill: "#0f1727", stroke: "#1f304b" }));
    svg.appendChild(el("text", { x: 18, y: 22, fill: "#86efac", "font-size": 11, "font-weight": 700 }, "SYNCHRONOUS 4-BIT JK COUNTER (gemeinsamer CLK, parallele Carry-Logik)"));

    svg.appendChild(el("rect", { x: 8, y: 162, width: 764, height: 147, rx: 8, fill: "#0f1727", stroke: "#1f304b" }));
    svg.appendChild(el("text", { x: 18, y: 178, fill: "#fde68a", "font-size": 11, "font-weight": 700 }, "ASYNCHRONOUS RIPPLE 4-BIT JK COUNTER (J=K=1, verketteter Takt mit tpd-Verzögerung)"));

    svg.appendChild(el("text", { x: 18, y: 132, fill: "#38bdf8", "font-size": 10.5, "font-weight": 700 }, "CLK"));
    svg.appendChild(el("line", { id: "w-sync-clk", x1: 48, y1: 128, x2: 640, y2: 128, stroke: "#2b4263", "stroke-width": 2.4 }));

    for (let i = 0; i < 4; i++) {
      const x = xs[i];
      svg.appendChild(el("line", { id: `w-sync-clk-${i}`, x1: x, y1: 128, x2: x, y2: 106, stroke: "#2b4263", "stroke-width": 2 }));

      if (i > 0) {
        svg.appendChild(el("line", { id: `w-sync-jk-${i}`, x1: xs[i - 1] + 54, y1: 68, x2: x - 44, y2: 68, stroke: "#2b4263", "stroke-width": 2.2 }));
        if (i >= 2) {
          svg.appendChild(el("rect", { id: `and-sync-${i}`, x: x - 92, y: 57, width: 32, height: 22, rx: 4, fill: "#131e31", stroke: "#334b6e" }));
          svg.appendChild(el("text", { x: x - 76, y: 71, fill: "#93c5fd", "font-size": 9.5, "text-anchor": "middle", "font-weight": 700 }, "&"));
        }
      } else {
        svg.appendChild(el("line", { id: "w-sync-jk-0", x1: 46, y1: 68, x2: x - 44, y2: 68, stroke: "#22c55e", "stroke-width": 2.2 }));
        svg.appendChild(el("text", { x: 22, y: 72, fill: "#86efac", "font-size": 10.5, "font-weight": 700 }, "1"));
      }

      svg.appendChild(el("rect", { id: `ff-sync-${i}`, x: x - 44, y: 36, width: 98, height: 70, rx: 6, fill: "#152033", stroke: "#324766", "stroke-width": 1.6 }));
      svg.appendChild(el("text", { x: x + 5, y: 52, fill: "#93c5fd", "font-size": 10.5, "text-anchor": "middle", "font-weight": 700 }, `SYNC FF${i}`));
      svg.appendChild(el("text", { x: x - 36, y: 72, fill: "#cbd5e1", "font-size": 10 }, "J=K"));
      svg.appendChild(el("text", { x: x + 5, y: 100, fill: "#38bdf8", "font-size": 9.5, "text-anchor": "middle" }, "▲ CLK"));
      svg.appendChild(el("text", { id: `val-sync-${i}`, x: x + 36, y: 74, fill: "#64748b", "font-size": 15, "text-anchor": "middle", "font-weight": 800, "font-family": "monospace" }, "0"));
      svg.appendChild(el("text", { x: x + 36, y: 89, fill: "#64748b", "font-size": 9, "text-anchor": "middle" }, `Q${i}`));
    }

    svg.appendChild(el("text", { x: 18, y: 274, fill: "#38bdf8", "font-size": 10.5, "font-weight": 700 }, "CLK"));
    svg.appendChild(el("line", { id: "w-async-clk-0", x1: 48, y1: 270, x2: xs[0] - 44, y2: 270, stroke: "#2b4263", "stroke-width": 2.4 }));

    for (let i = 0; i < 4; i++) {
      const x = xs[i];
      if (i > 0) {
        const px = xs[i - 1] + 54;
        svg.appendChild(el("line", { id: `w-rip-a-${i - 1}`, x1: px, y1: 270, x2: px + 18, y2: 270, stroke: "#2b4263", "stroke-width": 2.2 }));
        svg.appendChild(el("rect", { id: `tpd-box-${i - 1}`, x: px + 18, y: 256, width: 42, height: 28, rx: 5, fill: "#141d2e", stroke: "#3b4c68", "stroke-width": 1.5 }));
        svg.appendChild(el("text", { id: `tpd-txt-${i - 1}`, x: px + 39, y: 274, fill: "#94a3b8", "font-size": 10, "text-anchor": "middle", "font-weight": 700 }, `tpd${i}`));
        svg.appendChild(el("line", { id: `w-rip-b-${i - 1}`, x1: px + 60, y1: 270, x2: x - 44, y2: 270, stroke: "#2b4263", "stroke-width": 2.2 }));
      }

      svg.appendChild(el("rect", { id: `ff-async-${i}`, x: x - 44, y: 196, width: 98, height: 86, rx: 6, fill: "#152033", stroke: "#324766", "stroke-width": 1.6 }));
      svg.appendChild(el("text", { x: x + 5, y: 212, fill: "#fcd34d", "font-size": 10.5, "text-anchor": "middle", "font-weight": 700 }, `RIPPLE FF${i}`));
      svg.appendChild(el("text", { x: x - 36, y: 243, fill: "#fde68a", "font-size": 9.5, "font-weight": 700 }, "J=K=1"));
      svg.appendChild(el("text", { x: x - 36, y: 273, fill: "#38bdf8", "font-size": 9.5 }, "▶ C"));
      svg.appendChild(el("text", { id: `val-async-${i}`, x: x + 36, y: 244, fill: "#64748b", "font-size": 15, "text-anchor": "middle", "font-weight": 800, "font-family": "monospace" }, "0"));
      svg.appendChild(el("text", { x: x + 36, y: 259, fill: "#64748b", "font-size": 9, "text-anchor": "middle" }, `Q${i}`));
      svg.appendChild(el("text", { id: `ce-async-${i}`, x: x + 5, y: 274, fill: "#475569", "font-size": 9, "text-anchor": "middle" }, "idle"));
    }
  }

  function updateDualSvg(st) {
    const qS = st.status.q_sync, qA = st.status.q_async;
    const jkS = st.jk.sync_jk, tpdP = st.status.tpd_pending;
    const lastCe = st.jk.last_ff_ce;
    const clkColor = st.status.clk_vis ? "#38bdf8" : "#2b4263";

    $("w-sync-clk").setAttribute("stroke", clkColor);
    $("w-async-clk-0").setAttribute("stroke", clkColor);

    for (let i = 0; i < 4; i++) {
      const bitS = (qS >> i) & 1, bitA = (qA >> i) & 1;
      const jkBit = (jkS >> i) & 1;
      const diff = (bitS !== bitA) && (st.ctrl.mode_sel === 2);

      $(`w-sync-clk-${i}`).setAttribute("stroke", clkColor);
      $(`w-sync-jk-${i}`).setAttribute("stroke", jkBit ? "#22c55e" : "#2b4263");
      const andEl = $(`and-sync-${i}`);
      if (andEl) andEl.setAttribute("stroke", jkBit ? "#22c55e" : "#334b6e");

      $(`ff-sync-${i}`).setAttribute("stroke", bitS ? "#22c55e" : "#324766");
      $(`ff-sync-${i}`).setAttribute("fill", bitS ? "#122922" : "#152033");
      $(`val-sync-${i}`).textContent = String(bitS);
      $(`val-sync-${i}`).setAttribute("fill", bitS ? "#4ade80" : "#64748b");

      $(`ff-async-${i}`).setAttribute("stroke", diff ? "#ef4444" : (bitA ? "#f59e0b" : "#324766"));
      $(`ff-async-${i}`).setAttribute("fill", diff ? "#2b161b" : (bitA ? "#2a2012" : "#152033"));
      $(`val-async-${i}`).textContent = String(bitA);
      $(`val-async-${i}`).setAttribute("fill", diff ? "#fca5a5" : (bitA ? "#fbbf24" : "#64748b"));

      const isLast = (lastCe >> i) & 1;
      $(`ce-async-${i}`).textContent = isLast ? "TOGGLED" : "idle";
      $(`ce-async-${i}`).setAttribute("fill", isLast ? "#38bdf8" : "#475569");

      if (i < 3) {
        const pend = (tpdP >> i) & 1;
        $(`tpd-box-${i}`).setAttribute("stroke", pend ? "#ef4444" : "#3b4c68");
        $(`tpd-box-${i}`).setAttribute("fill", pend ? "#451a1a" : "#141d2e");
        $(`tpd-txt-${i}`).setAttribute("fill", pend ? "#fecaca" : "#94a3b8");
        $(`w-rip-a-${i}`).setAttribute("stroke", pend ? "#f59e0b" : "#2b4263");
        $(`w-rip-b-${i}`).setAttribute("stroke", pend ? "#ef4444" : "#2b4263");
      }
    }
  }

  function rippleSequence(start, dir) {
    let cur = start & 0xF;
    const hops = [];
    for (let bit = 0; bit < 4; bit++) {
      const bitVal = (cur >> bit) & 1;
      const carry = dir ? (bitVal === 0) : (bitVal === 1);
      cur ^= (1 << bit);
      hops.push(cur);
      if (!carry) break;
    }
    return hops;
  }

  function buildStateTable(dir = 0) {
    tableDir = dir;
    const tag = dir ? "DOWN" : "UP";
    const ths = document.querySelectorAll(".state-table thead th");
    if (ths.length >= 6) {
      ths[4].textContent = `Hops (${tag})`;
      ths[5].textContent = `Ripple-Übergang (${tag})`;
    }
    const tbody = $("state-tbody");
    tbody.innerHTML = "";
    for (let v = 0; v < 16; v++) {
      const hops = rippleSequence(v, dir);
      const c = dir ? (~v & 0xF) : v;
      const jkBits = `${(c & 7) === 7 ? 1 : 0}${(c & 3) === 3 ? 1 : 0}${c & 1}1`;
      const chain = [bin4(v), ...hops.map((h) => bin4(h))].join("→");
      const tr = document.createElement("tr");
      tr.dataset.val = String(v);
      if (hops.length === 4) tr.classList.add("row-worst");
      tr.innerHTML = `<td>${v}</td><td>0x${hex1(v)}</td><td>${bin4(v)}</td><td>${jkBits}</td><td>${hops.length} FF</td><td>${chain}</td>`;
      tr.addEventListener("click", () => postLoad({ load_val: v, load_pulse: true }));
      tbody.appendChild(tr);
    }
  }

  function buildBitLeds() {
    for (const id of ["sync-leds", "async-leds"]) {
      const el = $(id);
      el.innerHTML = "";
      for (let b = 3; b >= 0; b--) {
        const d = document.createElement("div");
        d.className = "bit-led";
        d.dataset.bit = String(b);
        d.textContent = "0";
        el.appendChild(d);
      }
    }
  }

  function renderState(st) {
    lastState = st;
    const { ctrl, status, jk, trace, counters } = st;

    $("pill-mode").textContent = `${ctrl.mode_name} · ${ctrl.dir_name}`;
    $("pill-ver").textContent = st.version;

    const pRip = $("pill-ripple");
    pRip.textContent = status.ripple_busy ? "RIPPLE BUSY" : "RIPPLE IDLE";
    pRip.className = `pill ${status.ripple_busy ? "pill-busy" : "pill-off"}`;

    const pMis = $("pill-mismatch");
    if (ctrl.mode_sel === 2) {
      pMis.textContent = status.mismatch ? `GLITCH (${hex1(status.q_sync)}≠${hex1(status.q_async)})` : "SYNC = ASYNC";
      pMis.className = `pill ${status.mismatch ? "pill-err" : "pill-ok"}`;
    } else {
      pMis.textContent = "SINGLE BANK";
      pMis.className = "pill pill-off";
    }

    const pOvr = $("pill-overrun");
    pOvr.textContent = status.overrun_flag ? `OVERRUN (${counters.overrun_cnt})` : "NO OVERRUN";
    pOvr.className = `pill ${status.overrun_flag ? "pill-err" : "pill-off"}`;

    const lamp = $("lbl-clk-vis");
    lamp.textContent = status.clk_vis ? "CLK 1" : "CLK 0";
    lamp.classList.toggle("on", status.clk_vis);

    $("sync-hex").textContent = `0x${hex1(status.q_sync)}`;
    $("sync-dec").textContent = String(status.q_sync);
    $("async-hex").textContent = `0x${hex1(status.q_async)}`;
    $("async-dec").textContent = String(status.q_async);

    $("box-sync").classList.toggle("dim", ctrl.mode_sel === 1);
    $("box-async").classList.toggle("dim", ctrl.mode_sel === 0);
    $("box-async").classList.toggle("mismatch", status.mismatch && ctrl.mode_sel === 2);

    $("sync-rco-tag").className = `mini-tag ${status.sync_rco ? "lit-green" : ""}`;
    $("async-busy-tag").className = `mini-tag ${status.ripple_busy ? "lit-amber" : ""}`;

    $("sync-jk-bin").textContent = bin4(jk.sync_jk);
    $("sync-next-bin").textContent = bin4(jk.sync_next);
    $("tpd-pend-bin").textContent = status.tpd_pending.toString(2).padStart(3, "0");

    const toggledFFs = [];
    for (let b = 0; b < 4; b++) if ((jk.last_ff_ce >> b) & 1) toggledFFs.push(`FF${b}`);
    $("last-ff-str").textContent = toggledFFs.length ? toggledFFs.join(",") : "—";

    const syncLeds = $("sync-leds").children;
    const asyncLeds = $("async-leds").children;
    for (let idx = 0; idx < 4; idx++) {
      const bit = 3 - idx;
      const bS = (status.q_sync >> bit) & 1;
      const bA = (status.q_async >> bit) & 1;
      const diff = (bS !== bA) && (ctrl.mode_sel === 2);
      syncLeds[idx].textContent = String(bS);
      syncLeds[idx].className = `bit-led ${bS ? "on-sync" : ""}`;
      asyncLeds[idx].textContent = String(bA);
      asyncLeds[idx].className = `bit-led ${bA ? "on-async" : ""} ${diff ? "bit-diff" : ""}`;
    }

    document.querySelectorAll("#seg-mode button").forEach((b) =>
      b.classList.toggle("active", Number(b.dataset.mode) === ctrl.mode_sel)
    );
    document.querySelectorAll("#seg-dir button").forEach((b) =>
      b.classList.toggle("active", Number(b.dataset.dir) === ctrl.dir)
    );
    if (document.activeElement !== $("sel-tpd")) $("sel-tpd").value = String(ctrl.tpd_sel);
    if (document.activeElement !== $("sel-speed")) $("sel-speed").value = String(ctrl.speed_sel);

    const btnAuto = $("btn-auto");
    btnAuto.textContent = ctrl.enable ? "⏸ Pause" : "▶ Auto";
    btnAuto.classList.toggle("running", ctrl.enable);
    $("btn-substep").classList.toggle("highlight", ctrl.tpd_sel === 7 && status.ripple_busy);
    $("btn-mclk").textContent = ctrl.manual_clk ? "CLK HIGH" : "CLK LOW";

    $("cnt-clk").textContent = String(counters.clk_cnt);
    $("cnt-glitch").textContent = String(counters.glitch_cnt);
    $("cnt-overrun").textContent = String(counters.overrun_cnt);

    const tc = $("trace-chain");
    if (trace.hop_count === 0) {
      tc.innerHTML = `<span class="hop-chip hop-start">${bin4(trace.start)} (${hex1(trace.start)})</span> <span class="hop-arrow">· kein Übergang aktiv</span>`;
    } else {
      const parts = [`<span class="hop-chip hop-start">${bin4(trace.start)} (${hex1(trace.start)})</span>`];
      trace.hops.forEach((h, idx) => {
        const isFinal = idx === trace.hops.length - 1;
        parts.push(`<span class="hop-arrow">→</span>`);
        parts.push(`<span class="hop-chip ${isFinal ? "hop-final" : "hop-glitch"}">${bin4(h)} (${hex1(h)})${isFinal ? "" : " ⚡"}</span>`);
      });
      tc.innerHTML = parts.join("");
    }

    if (ctrl.dir !== tableDir) buildStateTable(ctrl.dir);
    document.querySelectorAll("#state-tbody tr").forEach((tr) => {
      const v = Number(tr.dataset.val);
      const isS = v === status.q_sync, isA = v === status.q_async;
      tr.classList.remove("row-sync", "row-async", "row-both");
      if (isS && isA) tr.classList.add("row-both");
      else if (isS) tr.classList.add("row-sync");
      else if (isA) tr.classList.add("row-async");
    });

    updateDualSvg(st);
    pushWaveformSample(st);
  }

  function pushWaveformSample(st) {
    const clkVis = st.status.clk_vis ? 1 : 0;
    const seqChanged = st.status.event_seq !== lastSeq;
    const clkChanged = clkVis !== lastClkVis;
    lastSeq = st.status.event_seq;
    lastClkVis = clkVis;

    if (holdWave) return;

    const active = st.ctrl.enable || st.status.ripple_busy || seqChanged || clkChanged;
    if (active) tailTicks = 24;

    if (samples.length >= 2 && !active && tailTicks <= 0) {
      drawWaveform();
      return;
    }

    if (seqChanged && st.ctrl.tpd_sel <= 1 && st.ctrl.mode_sel !== 0 && st.trace.hop_count > 1) {
      for (let i = 0; i < st.trace.hops.length; i++) {
        const h = st.trace.hops[i];
        samples.push({
          clk: i === 0 ? 1 : 0,
          s: st.status.q_sync,
          a: h,
          diff: (st.status.q_sync !== h) ? 1 : 0,
          busy: i === st.trace.hops.length - 1 ? 0 : 1,
        });
      }
    } else {
      samples.push({
        clk: clkVis,
        s: st.status.q_sync,
        a: st.status.q_async,
        diff: (st.status.mismatch && st.ctrl.mode_sel === 2) ? 1 : 0,
        busy: st.status.ripple_busy ? 1 : 0,
      });
      if (samples.length === 1) samples.push({ ...samples[0] });
    }
    if (!active && tailTicks > 0) tailTicks--;
    while (samples.length > MAX_SAMPLES) samples.shift();
    drawWaveform();
  }

  const CHANNELS = [
    { label: "CLK",     color: "#38bdf8", get: (p) => p.clk },
    { label: "SYNC Q0", color: "#22c55e", get: (p) => (p.s >> 0) & 1 },
    { label: "SYNC Q1", color: "#22c55e", get: (p) => (p.s >> 1) & 1 },
    { label: "SYNC Q2", color: "#22c55e", get: (p) => (p.s >> 2) & 1 },
    { label: "SYNC Q3", color: "#22c55e", get: (p) => (p.s >> 3) & 1 },
    { label: "ASYN Q0", color: "#f59e0b", get: (p) => (p.a >> 0) & 1 },
    { label: "ASYN Q1", color: "#f59e0b", get: (p) => (p.a >> 1) & 1 },
    { label: "ASYN Q2", color: "#f59e0b", get: (p) => (p.a >> 2) & 1 },
    { label: "ASYN Q3", color: "#f59e0b", get: (p) => (p.a >> 3) & 1 },
    { label: "GLITCH",  color: "#ef4444", get: (p) => p.diff || p.busy },
  ];

  function drawWaveform() {
    const canvas = $("wave-canvas");
    const rect = canvas.getBoundingClientRect();
    if (rect.width < 10 || rect.height < 10) return;

    const dpr = window.devicePixelRatio || 1;
    const w = Math.floor(rect.width * dpr), h = Math.floor(rect.height * dpr);
    if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }

    const ctx = canvas.getContext("2d");
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    const W = rect.width, H = rect.height;

    ctx.fillStyle = "#090e17";
    ctx.fillRect(0, 0, W, H);

    const labelW = 68, plotW = W - labelW - 6;
    const rowH = H / CHANNELS.length;
    const stepX = plotW / Math.max(MAX_SAMPLES - 1, 1);

    for (let i = 0; i < samples.length; i++) {
      const x = labelW + i * stepX, p = samples[i];
      if (p.diff || p.busy) {
        ctx.fillStyle = p.diff ? "rgba(239, 68, 68, 0.17)" : "rgba(245, 158, 11, 0.12)";
        ctx.fillRect(x, 0, Math.max(stepX, 2), H);
      }
      if (i > 0 && p.clk === 1 && samples[i - 1].clk === 0) {
        ctx.strokeStyle = "rgba(56, 189, 248, 0.22)";
        ctx.lineWidth = 1;
        ctx.beginPath(); ctx.moveTo(x, 0); ctx.lineTo(x, H); ctx.stroke();
      }
    }

    ctx.font = "600 10px 'JetBrains Mono', monospace";
    ctx.textBaseline = "middle";

    CHANNELS.forEach((ch, idx) => {
      const yTop = idx * rowH, yMid = yTop + rowH / 2;
      const yHi = yTop + rowH * 0.22, yLo = yTop + rowH * 0.78;

      ctx.strokeStyle = (idx === 1 || idx === 5 || idx === 9) ? "#273752" : "#151f30";
      ctx.lineWidth = 1;
      ctx.beginPath(); ctx.moveTo(0, yTop); ctx.lineTo(W, yTop); ctx.stroke();

      ctx.fillStyle = ch.color;
      ctx.fillText(ch.label, 6, yMid);
      if (samples.length < 2) return;

      ctx.strokeStyle = ch.color;
      ctx.lineWidth = 1.7;
      ctx.beginPath();
      for (let i = 0; i < samples.length; i++) {
        const x = labelW + i * stepX;
        const y = ch.get(samples[i]) ? yHi : yLo;
        if (i === 0) ctx.moveTo(x, y);
        else {
          const prevY = ch.get(samples[i - 1]) ? yHi : yLo;
          if (prevY !== y) ctx.lineTo(x, prevY);
          ctx.lineTo(x, y);
        }
      }
      ctx.stroke();
    });

    const badge = holdWave ? "HOLD" : (tailTicks > 0 || (lastState && lastState.ctrl.enable) ? "LIVE" : "AUTO-FREEZE");
    const badgeCol = holdWave ? "#ef4444" : (badge === "LIVE" ? "#38bdf8" : "#64748b");
    ctx.font = "700 9.5px 'JetBrains Mono', monospace";
    ctx.fillStyle = badgeCol;
    ctx.textAlign = "right";
    ctx.fillText(badge, W - 8, 10);
    ctx.textAlign = "left";
  }

  async function postCtrl(payload) {
    try {
      const r = await fetch("/api/ctrl", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(payload) });
      if (r.ok) renderState(await r.json());
    } catch (e) { console.error(e); }
  }

  async function postLoad(payload) {
    try {
      const r = await fetch("/api/load", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(payload) });
      if (r.ok) renderState(await r.json());
    } catch (e) { console.error(e); }
  }

  async function poll() {
    if (inFlight) return;
    inFlight = true;
    try {
      const r = await fetch("/api/status");
      if (r.ok) renderState(await r.json());
    } catch (_) {
    } finally { inFlight = false; }
  }

  function bindEvents() {
    document.querySelectorAll("#seg-mode button").forEach((b) =>
      b.addEventListener("click", () => postCtrl({ mode_sel: Number(b.dataset.mode) }))
    );
    document.querySelectorAll("#seg-dir button").forEach((b) =>
      b.addEventListener("click", () => postCtrl({ dir: Number(b.dataset.dir) }))
    );
    $("sel-tpd").addEventListener("change", (e) => postCtrl({ tpd_sel: Number(e.target.value) }));
    $("sel-speed").addEventListener("change", (e) => postCtrl({ speed_sel: Number(e.target.value) }));

    $("btn-auto").addEventListener("click", () => postCtrl({ enable: lastState ? !lastState.ctrl.enable : true }));
    $("btn-step").addEventListener("click", () => postCtrl({ step: true }));
    $("btn-substep").addEventListener("click", () => postCtrl({ sub_step: true }));
    $("btn-mclk").addEventListener("click", () => postCtrl({ manual_clk: lastState ? !lastState.ctrl.manual_clk : true }));
    $("btn-reset").addEventListener("click", () => postCtrl({ soft_reset: true, enable: false }));
    $("btn-clrcnt").addEventListener("click", () => postCtrl({ clear_cnt: true }));

    document.querySelectorAll(".btn-jump").forEach((b) =>
      b.addEventListener("click", async () => {
        await postCtrl({ enable: false, dir: Number(b.dataset.dir), mode_sel: 2 });
        await postLoad({ load_val: Number(b.dataset.jump), load_pulse: true });
      })
    );
    $("btn-preset").addEventListener("click", () => postLoad({ preset_all: true }));
    $("btn-clear").addEventListener("click", () => postLoad({ clear_all: true }));

    $("btn-hold").addEventListener("click", () => {
      holdWave = !holdWave;
      if (!holdWave) tailTicks = 24;
      $("btn-hold").textContent = holdWave ? "▶ Resume" : "⏸ Hold";
      $("btn-hold").classList.toggle("active-hold", holdWave);
      drawWaveform();
    });
    $("btn-clrwave").addEventListener("click", () => {
      samples.length = 0;
      tailTicks = 24;
      if (lastState) {
        const s0 = {
          clk: lastState.status.clk_vis ? 1 : 0,
          s: lastState.status.q_sync,
          a: lastState.status.q_async,
          diff: (lastState.status.mismatch && lastState.ctrl.mode_sel === 2) ? 1 : 0,
          busy: lastState.status.ripple_busy ? 1 : 0,
        };
        samples.push(s0, { ...s0 });
      }
      drawWaveform();
    });

    document.querySelectorAll(".tab-btn").forEach((b) =>
      b.addEventListener("click", () => {
        document.querySelectorAll(".tab-btn").forEach((x) => x.classList.remove("active"));
        document.querySelectorAll(".tab-pane").forEach((x) => x.classList.remove("active"));
        b.classList.add("active");
        $(`tab-${b.dataset.tab}`).classList.add("active");
      })
    );
    $("sel-yosys").addEventListener("change", (e) => {
      const url = `/schematics/${e.target.value}`;
      $("obj-yosys").setAttribute("data", url);
      $("lnk-yosys").setAttribute("href", url);
    });

    new ResizeObserver(() => drawWaveform()).observe($("wave-wrap"));
  }

  buildDualSvg();
  buildBitLeds();
  buildStateTable();
  bindEvents();
  poll();
  setInterval(poll, POLL_MS);
})();
