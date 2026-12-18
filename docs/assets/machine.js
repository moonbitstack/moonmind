/* Live decision machine: mounts the press control panel + proof console and
   drives every frame through the compiled MoonBit engine (mind_reset,
   mind_step). No decision logic is implemented in this file. */

import { t } from "./shared.js";

const DEFAULTS = { health: 0.78, distance: 0.55, threat: 0.62 };
const SEED_FRAMES = 16;

const BT_ROWS = [
  { key: "root", label: "Selector" },
  { key: "wounded", label: "Seq · wounded ?" },
  { key: "attack", label: "Seq · threat_close ?" },
  { key: "patrol", label: "Seq · patrol route" },
];

const STATES = [
  { key: "Patrol", no: "01" },
  { key: "Alert", no: "02" },
  { key: "Engage", no: "03" },
  { key: "Retreat", no: "04" },
];

const ACTIONS = ["Strike", "Retreat", "Hold"];

function clamp01(v) {
  const n = Number(v);
  if (!Number.isFinite(n)) return 0;
  return Math.min(1, Math.max(0, n));
}

function machineMarkup() {
  const btRows = BT_ROWS.map(
    (r) =>
      '<div class="bt-node off" data-row="' + r.key + '"><i class="dot"></i><span class="name">' +
      r.label + '</span><span class="res">—</span></div>',
  ).join("");
  const stateCells = STATES.map(
    (s) =>
      '<div class="state-cell" data-state="' + s.key + '"><span>' + s.no + "</span>" +
      s.key + "</div>",
  ).join("");
  const utilRows = ACTIONS.map(
    (name) =>
      '<div class="u-row" data-a="' + name + '"><span>' + name +
      '</span><span class="track"><i class="fill"></i></span><span class="val">0.000</span></div>',
  ).join("");
  const traceCells = new Array(64).fill('<i></i>').join("");
  return (
    '<div class="inks">' +
      '<h3><span data-i18n="m_inputs">Input inks</span><span data-i18n="m_dials">3 dials</span></h3>' +
      '<label class="dial"><span class="lab"><span data-i18n="m_health">Health</span><output data-out="health">0.78</output></span>' +
        '<input type="range" data-in="health" min="0" max="1" step="0.01" value="0.78" aria-label="Health"></label>' +
      '<label class="dial"><span class="lab"><span data-i18n="m_distance">Distance</span><output data-out="distance">0.55</output></span>' +
        '<input type="range" data-in="distance" min="0" max="1" step="0.01" value="0.55" aria-label="Distance"></label>' +
      '<label class="dial"><span class="lab"><span data-i18n="m_threat">Threat</span><output data-out="threat">0.62</output></span>' +
        '<input type="range" data-in="threat" min="0" max="1" step="0.01" value="0.62" aria-label="Threat"></label>' +
      '<button class="press-btn" data-act="step" type="button" data-i18n="m_press">Print a frame</button>' +
      '<p class="fine" data-i18n="m_fine">Every dial feeds the shared blackboard; the frame is computed by the compiled MoonBit engine — behavior tree tick, HFSM dispatch and utility scoring.</p>' +
    "</div>" +
    '<div class="proof">' +
      '<div class="proof-top">' +
        '<span><span data-i18n="m_frame">Frame</span> <b data-m="frame">#0000</b> · dt 16.0 ms</span>' +
        '<span><span data-i18n="m_status">Status</span> <em data-m="status">—</em> · ' +
          '<span data-i18n="m_state">State</span> <b data-m="state">—</b> · ' +
          '<span data-i18n="m_event">Event</span> <b data-m="event">—</b></span>' +
      "</div>" +
      '<div class="verdict-row">' +
        '<div class="verdict" aria-live="polite">' +
          '<div class="cap" data-i18n="m_picks">The machine picks</div>' +
          '<div class="word" data-m="best">—</div>' +
          '<div class="sub" data-m="sub">—</div>' +
          '<div class="bar"><i data-m="bar" style="width:0%"></i></div>' +
        "</div>" +
        '<div class="ticket" aria-hidden="true">' +
          '<div class="tk-top"><span data-i18n="m_ticket">Frame ticket</span><span>16 ms</span></div>' +
          '<div class="tk-score" data-m="ticket-score">0.000</div>' +
          '<div class="tk-sub" data-i18n="m_ticket_score">Utility score</div>' +
          "<dl>" +
            '<div><dt data-i18n="m_ticket_frame">Frame</dt><dd data-m="ticket-frame">#0000</dd></div>' +
            '<div><dt data-i18n="m_ticket_state">State</dt><dd data-m="ticket-state">—</dd></div>' +
            '<div><dt data-i18n="m_ticket_pick">Pick</dt><dd data-m="ticket-pick">—</dd></div>' +
          "</dl>" +
        "</div>" +
      "</div>" +
      '<div class="proof-route"><span class="lane-t" data-i18n="m_route">BT route</span><code data-m="route">—</code></div>' +
      '<div class="lanes">' +
        '<div class="lane"><div class="lane-t"><span data-i18n="m_bt_lane">BT lane</span><b>Selector / root</b></div>' +
          '<div class="bt-path">' + btRows + "</div></div>" +
        '<div class="lane"><div class="lane-t"><span data-i18n="m_hfsm_lane">HFSM lane</span><b>Alive → Patrol · Alert · Engage · Retreat</b></div>' +
          '<div class="state-grid">' + stateCells + "</div>" +
          '<div class="state-line"><span><span data-i18n="m_history">history</span> <b data-m="history">—</b></span><span>leaf → parent bubbling</span></div></div>' +
      "</div>" +
      '<div class="lane"><div class="lane-t"><span data-i18n="m_util_lane">Utility lane</span><b>score = Π v(x)^w · 0–1</b></div>' +
        '<div class="u-rows">' + utilRows + "</div></div>" +
      '<div class="trace-wrap"><div class="lane-t"><span data-i18n="m_trace">Selected action · last 64 frames</span><span data-i18n="m_trace_end">→ time</span></div>' +
        '<div class="trace" data-trace>' + traceCells + "</div>" +
        '<div class="mini-legend">' +
          '<span><i style="background:#ff5b2b"></i><span data-i18n="m_strike">Strike</span></span>' +
          '<span><i style="background:#8298ff"></i><span data-i18n="m_retreat">Retreat</span></span>' +
          '<span><i style="background:#f3cf3f"></i><span data-i18n="m_hold">Hold</span></span>' +
        "</div></div>" +
    "</div>"
  );
}

export function mountMachine(root, engine, options) {
  const opts = options || {};
  root.innerHTML = machineMarkup();
  const $ = (sel) => root.querySelector(sel);
  const inputs = {
    health: $('[data-in="health"]'),
    distance: $('[data-in="distance"]'),
    threat: $('[data-in="threat"]'),
  };
  const outputs = {
    health: $('[data-out="health"]'),
    distance: $('[data-out="distance"]'),
    threat: $('[data-out="threat"]'),
  };
  const btNodes = {};
  root.querySelectorAll(".bt-node").forEach((n) => { btNodes[n.dataset.row] = n; });
  const stateCells = Array.from(root.querySelectorAll(".state-cell"));
  const uRows = Array.from(root.querySelectorAll(".u-row"));
  const traceCells = Array.from(root.querySelectorAll(".trace i"));
  const listeners = [];

  let samples = [];
  let results = [];
  let lastResult = null;

  function paintRange(el) {
    el.style.setProperty("--pct", (Number(el.value) * 100).toFixed(1) + "%");
  }
  function readInputs() {
    return {
      health: clamp01(inputs.health.value),
      distance: clamp01(inputs.distance.value),
      threat: clamp01(inputs.threat.value),
    };
  }
  function writeInputs(next, silent) {
    inputs.health.value = String(clamp01(next.health));
    inputs.distance.value = String(clamp01(next.distance));
    inputs.threat.value = String(clamp01(next.threat));
    ["health", "distance", "threat"].forEach((k) => {
      paintRange(inputs[k]);
      outputs[k].textContent = Number(inputs[k].value).toFixed(2);
    });
    if (!silent) {
      /* nothing else; caller drives the engine */
    }
  }
  function parseEngine(raw) {
    const data = JSON.parse(raw);
    if (!data || !data.ok) throw new Error("engine returned an error frame");
    return data;
  }

  function render(result, reason) {
    if (!result) return;
    lastResult = result;
    const padded = "#" + String(result.frame).padStart(4, "0");
    $('[data-m="frame"]').textContent = padded;
    $('[data-m="status"]').textContent = result.bt_status;
    $('[data-m="state"]').textContent = result.state;
    $('[data-m="event"]').textContent = result.event || "—";

    $('[data-m="best"]').textContent = result.best;
    $('[data-m="sub"]').textContent = t("m_utility_sub", { v: Number(result.best_score).toFixed(3) });
    $('[data-m="bar"]').style.width = (clamp01(result.best_score) * 100).toFixed(1) + "%";
    $('[data-m="ticket-score"]').textContent = Number(result.best_score).toFixed(3);
    $('[data-m="ticket-frame"]').textContent = padded;
    $('[data-m="ticket-state"]').textContent = result.state;
    $('[data-m="ticket-pick"]').textContent = result.best;
    $('[data-m="route"]').textContent = result.bt_route;

    const rowMap = {};
    (result.bt_rows || []).forEach((r) => { rowMap[r.key] = r.result; });
    BT_ROWS.forEach((spec) => {
      const node = btNodes[spec.key];
      if (!node) return;
      const res = rowMap[spec.key] || "—";
      node.classList.remove("ok", "run", "fail", "off");
      if (res === "OK") node.classList.add("ok");
      else if (res === "RUN") node.classList.add("run");
      else if (res === "FAIL") node.classList.add("fail");
      else node.classList.add("off");
      node.querySelector(".res").textContent = res;
    });

    stateCells.forEach((cell) => {
      cell.classList.toggle("on", cell.dataset.state === result.state);
    });
    $('[data-m="history"]').textContent = (result.history || []).join(" → ");

    const scores = {};
    (result.scores || []).forEach((s) => { scores[s.name] = s.score; });
    uRows.forEach((row) => {
      const name = row.dataset.a;
      const score = Number(scores[name] || 0);
      row.classList.toggle("win", name === result.best);
      row.querySelector(".val").textContent = score.toFixed(3);
      row.querySelector(".fill").style.width = (clamp01(score) * 100).toFixed(1) + "%";
    });

    const offset = 64 - results.length;
    traceCells.forEach((cell, i) => {
      const idx = i - offset;
      cell.className = "";
      if (idx >= 0 && idx < results.length) {
        const pick = String(results[idx].best || "").toLowerCase();
        if (pick === "strike" || pick === "retreat" || pick === "hold") cell.className = pick;
      }
    });

    listeners.forEach((cb) => cb(result, results.slice(), reason || "render"));
  }

  function replay(reason) {
    if (samples.length === 0) {
      samples = [{ ...DEFAULTS }];
    }
    engine.mind_reset();
    results = [];
    for (const s of samples) {
      results.push(parseEngine(engine.mind_step(s.health, s.distance, s.threat)));
    }
    render(results[results.length - 1], reason || "replay");
  }

  function resetWith(next, seedFrames, reason) {
    const val = {
      health: clamp01(next && next.health != null ? next.health : DEFAULTS.health),
      distance: clamp01(next && next.distance != null ? next.distance : DEFAULTS.distance),
      threat: clamp01(next && next.threat != null ? next.threat : DEFAULTS.threat),
    };
    writeInputs(val, true);
    const frames = Math.max(1, Math.min(64, seedFrames || SEED_FRAMES));
    samples = [];
    for (let i = 0; i < frames; i++) samples.push({ ...val });
    replay(reason || "reset");
  }

  function setInputs(next) {
    const val = {
      health: clamp01(next && next.health != null ? next.health : inputs.health.value),
      distance: clamp01(next && next.distance != null ? next.distance : inputs.distance.value),
      threat: clamp01(next && next.threat != null ? next.threat : inputs.threat.value),
    };
    writeInputs(val, true);
    if (samples.length === 0) {
      samples = [{ ...val }];
    } else {
      samples[samples.length - 1] = { ...val };
    }
    replay("input");
  }

  function step(reason) {
    const val = readInputs();
    samples.push({ ...val });
    if (samples.length > 64) samples.shift();
    const result = parseEngine(engine.mind_step(val.health, val.distance, val.threat));
    results.push(result);
    if (results.length > 64) results.shift();
    render(result, reason || "step");
    return result;
  }

  let pendingFrame = false;
  Object.keys(inputs).forEach((key) => {
    const el = inputs[key];
    paintRange(el);
    outputs[key].textContent = Number(el.value).toFixed(2);
    el.addEventListener("input", () => {
      paintRange(el);
      outputs[key].textContent = Number(el.value).toFixed(2);
      if (pendingFrame) return;
      pendingFrame = true;
      const run = () => {
        pendingFrame = false;
        const next = readInputs();
        if (samples.length === 0) samples = [{ ...next }];
        else samples[samples.length - 1] = { ...next };
        replay("input");
      };
      if (window.requestAnimationFrame) window.requestAnimationFrame(run);
      else window.setTimeout(run, 16);
    });
  });

  $('[data-act="step"]').addEventListener("click", () => step("step"));
  window.addEventListener("mm:lang", () => { if (lastResult) render(lastResult, "lang"); });

  const controller = {
    engine,
    getInputs: readInputs,
    setInputs,
    resetWith,
    step,
    reset: () => resetWith(DEFAULTS, SEED_FRAMES, "reset"),
    onRender(cb) { listeners.push(cb); },
    getLast: () => lastResult,
  };

  if (opts.seed !== false) controller.resetWith(DEFAULTS, SEED_FRAMES, "init");
  return controller;
}
