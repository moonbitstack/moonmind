/* Playground controller: presets, the scripted 60-frame reel and the frame
   ledger. The reel only scripts perception inputs; every decision row comes
   from the compiled engine through the machine controller. */

import { t } from "./shared.js";

const PRESETS = {
  calm: { nameKey: "lab_preset_calm", health: 0.86, distance: 0.8, threat: 0.18 },
  firefight: { nameKey: "lab_preset_firefight", health: 0.74, distance: 0.35, threat: 0.66 },
  laststand: { nameKey: "lab_preset_laststand", health: 0.24, distance: 0.25, threat: 0.82 },
  scout: { nameKey: "lab_preset_scout", health: 0.6, distance: 0.62, threat: 0.38 },
};

const REEL_KEYS = [
  { at: 0, health: 0.86, distance: 0.8, threat: 0.18 },
  { at: 14, health: 0.74, distance: 0.35, threat: 0.66 },
  { at: 30, health: 0.24, distance: 0.25, threat: 0.82 },
  { at: 44, health: 0.72, distance: 0.52, threat: 0.42 },
  { at: 59, health: 0.9, distance: 0.76, threat: 0.2 },
];

function clamp01(v) {
  const n = Number(v);
  if (!Number.isFinite(n)) return 0;
  return Math.min(1, Math.max(0, n));
}

function sampleReel(index) {
  const i = Math.max(0, Math.min(59, index));
  let a = REEL_KEYS[0];
  let b = REEL_KEYS[REEL_KEYS.length - 1];
  for (let k = 0; k < REEL_KEYS.length - 1; k++) {
    if (i >= REEL_KEYS[k].at && i <= REEL_KEYS[k + 1].at) {
      a = REEL_KEYS[k];
      b = REEL_KEYS[k + 1];
      break;
    }
  }
  const span = Math.max(1, b.at - a.at);
  const f = (i - a.at) / span;
  return {
    health: clamp01(a.health + (b.health - a.health) * f),
    distance: clamp01(a.distance + (b.distance - a.distance) * f),
    threat: clamp01(a.threat + (b.threat - a.threat) * f),
  };
}

export function initLab(engine, controller) {
  const statusEl = document.getElementById("lab-status");
  const ledgerBody = document.getElementById("ledger-body");
  const ledgerEmpty = document.getElementById("ledger-empty");
  const ledgerScroll = document.getElementById("ledger-scroll");
  const runBtn = document.querySelector('[data-lab="run"]');
  const stopBtn = document.querySelector('[data-lab="stop"]');
  const resetBtn = document.querySelector('[data-lab="reset"]');
  const presetBtns = Array.from(document.querySelectorAll("[data-lab-preset]"));

  if (!statusEl || !ledgerBody || !runBtn || !stopBtn || !resetBtn) return;

  let statusKey = "lab_status_idle";
  let statusVars = null;
  let playing = false;
  let timer = null;
  let reelIndex = 0;
  let reelRows = 0;
  let rowCount = 0;

  function setStatus(key, vars) {
    statusKey = key;
    statusVars = vars || null;
    statusEl.textContent = t(key, vars);
  }
  function clearLedger() {
    ledgerBody.innerHTML = "";
    rowCount = 0;
    if (ledgerEmpty) ledgerEmpty.hidden = false;
  }
  function cell(text, cls) {
    const td = document.createElement("td");
    if (cls) td.className = cls;
    td.textContent = text;
    return td;
  }
  function appendRow(result) {
    if (!result) return;
    if (ledgerEmpty) ledgerEmpty.hidden = true;
    const tr = document.createElement("tr");
    tr.appendChild(cell("#" + String(result.frame).padStart(4, "0")));
    tr.appendChild(cell(
      Number(result.health).toFixed(2) + " · " + Number(result.distance).toFixed(2) + " · " + Number(result.threat).toFixed(2),
      "num",
    ));
    tr.appendChild(cell(result.bt_status));
    tr.appendChild(cell(result.state + " / " + (result.event || "—"), "state"));
    tr.appendChild(cell(result.best + " " + Number(result.best_score).toFixed(3), "pick"));
    tr.appendChild(cell(result.bt_route));
    ledgerBody.appendChild(tr);
    rowCount += 1;
    while (ledgerBody.children.length > 80) ledgerBody.removeChild(ledgerBody.firstElementChild);
    if (ledgerScroll) ledgerScroll.scrollTop = ledgerScroll.scrollHeight;
  }

  function stop(updateLabel) {
    if (timer) {
      clearInterval(timer);
      timer = null;
    }
    const wasPlaying = playing;
    playing = false;
    if (runBtn) runBtn.setAttribute("aria-pressed", "false");
    if (stopBtn) stopBtn.setAttribute("aria-pressed", "false");
    if (updateLabel && wasPlaying) {
      setStatus("lab_status_done");
    }
  }

  function updateAvailability() {
    const hasEngine = !!engine && !!controller;
    [runBtn, resetBtn, stopBtn].concat(presetBtns).forEach((b) => {
      if (b) b.disabled = !hasEngine;
    });
    if (!hasEngine) {
      setStatus("lab_status_engine_missing");
    }
  }

  if (controller) {
    controller.onRender((result, results, reason) => {
      if (engine && controller && reason === "lang") {
        /* language change: ledger rows already carry computed names */
      }
      if (reason === "step" && playing) {
        appendRow(result);
        reelRows = rowCount;
      }
    });
  }

  presetBtns.forEach((btn) => {
    btn.addEventListener("click", () => {
      if (!controller) return;
      stop(false);
      const preset = PRESETS[btn.dataset.labPreset];
      if (!preset) return;
      clearLedger();
      controller.resetWith(preset, 12, "reset");
      appendRow(controller.getLast());
      presetBtns.forEach((b) => b.classList.toggle("on", b === btn));
      setStatus("lab_status_preset", { name: t(preset.nameKey) });
    });
  });

  runBtn.addEventListener("click", () => {
    if (!controller || playing) return;
    clearLedger();
    presetBtns.forEach((b) => b.classList.remove("on"));
    reelIndex = 0;
    reelRows = 0;
    controller.resetWith(sampleReel(0), 1, "reset");
    appendRow(controller.getLast());
    reelRows = 1;
    reelIndex = 1;
    if (reelIndex > 59) {
      setStatus("lab_status_done");
      return;
    }
    playing = true;
    runBtn.setAttribute("aria-pressed", "true");
    setStatus("lab_status_running", { n: String(reelRows) });
    timer = setInterval(() => {
      if (!playing || !controller) return;
      const next = sampleReel(reelIndex);
      controller.setInputs(next);
      controller.step("step");
      reelIndex += 1;
      if (reelIndex >= 60 || reelRows >= 60) {
        stop(false);
        setStatus("lab_status_done");
      } else {
        setStatus("lab_status_running", { n: String(reelRows) });
      }
    }, 130);
  });

  stopBtn.addEventListener("click", () => {
    if (!playing) return;
    stop(false);
    setStatus("lab_status_idle");
  });

  resetBtn.addEventListener("click", () => {
    if (!controller) return;
    stop(false);
    clearLedger();
    presetBtns.forEach((b) => b.classList.remove("on"));
    controller.reset();
    appendRow(controller.getLast());
    setStatus("lab_status_idle");
  });

  window.addEventListener("mm:lang", () => {
    if (!engine || !controller) return;
    statusEl.textContent = statusKey === "lab_status_running" && statusVars
      ? t(statusKey, statusVars)
      : t(statusKey, statusVars || undefined);
  });

  updateAvailability();
  setStatus(controller && engine ? "lab_status_idle" : "lab_status_engine_missing");
}
