/* Decision terrain: renders the utility envelope computed by the compiled
   MoonBit engine (mind_field / mind_probe). The canvas only draws the arrays
   the library returns; every score and winner comes from MoonBit. */

import { t } from "./shared.js";

const GRID = 56;
const PRESETS = {
  calm: { health: 0.86, distance: 0.8, threat: 0.18 },
  firefight: { health: 0.74, distance: 0.35, threat: 0.66 },
  laststand: { health: 0.24, distance: 0.25, threat: 0.82 },
  scout: { health: 0.6, distance: 0.62, threat: 0.38 },
};
const PRESET_ORDER = ["calm", "firefight", "laststand", "scout"];
const ACTIONS = ["Strike", "Retreat", "Hold"];
const REGION_KEYS = { Strike: "strike", Retreat: "retreat", Hold: "hold" };

function clamp01(v) {
  const n = Number(v);
  if (!Number.isFinite(n)) return 0;
  return Math.min(1, Math.max(0, n));
}

function terrainMarkup() {
  const rows = ACTIONS.map(
    (name) =>
      '<div class="srow" data-a="' + name + '"><span>' + name +
      '</span><span class="track"><i class="fill"></i></span><span class="v">0.000</span></div>',
  ).join("");
  return (
    '<div class="map-card">' +
      '<div class="map-top">' +
        '<span><b>Plate 01</b> — <span data-i18n="t_plate">utility envelope / action terrain</span></span>' +
        '<span class="pin-inline">' +
          '<span data-i18n="t_threat_x">Threat x</span> <b data-t="pt">0.62</b>' +
          '<span data-i18n="t_distance_y">Distance y</span> <b data-t="pd">0.55</b>' +
          '<span data-i18n="t_health_short">health</span> <b data-t="ph">0.78</b>' +
        "</span>" +
      "</div>" +
      '<div class="map-wrap"><canvas data-t="canvas" aria-label="Decision terrain: threat on the horizontal axis, distance on the vertical axis. Click to probe the utility selector."></canvas></div>' +
      '<div class="map-key">' +
        '<span><i class="kc"></i><span data-i18n="t_legend_regions">Argmax regions</span></span>' +
        '<span><i class="kl"></i><span data-i18n="t_legend_contours">Utility contours</span></span>' +
        '<span><i class="kd"></i><span data-i18n="t_legend_watershed">Decision watershed</span></span>' +
        '<span><i class="kt"></i><span data-i18n="t_legend_summit">Summit · confidence peak</span></span>' +
        '<span><i class="kp"></i><span data-i18n="t_legend_reading">Current reading</span></span>' +
      "</div>" +
    "</div>" +
    '<aside class="reading">' +
      '<div class="cap" data-i18n="t_reading">Reading · plotted position</div>' +
      '<h3 data-t="best">—</h3>' +
      '<div class="score-line"><span class="k" data-i18n="t_score_label">Utility score · weighted power mean</span><span class="v" data-t="bestScore">0.000</span></div>' +
      '<div class="score-rows">' + rows + "</div>" +
      '<div class="ctl"><div class="lab"><span data-i18n="t_health_param">Health · terrain parameter</span><b data-t="healthVal">0.78</b></div>' +
        '<input type="range" data-in="health" min="0" max="1" step="0.01" value="0.78" aria-label="Health parameter"></div>' +
      '<div class="presets" role="group" aria-label="Saved readings">' +
        '<button type="button" data-preset="calm" data-i18n="t_preset_calm">Calm patrol</button>' +
        '<button type="button" data-preset="firefight" data-i18n="t_preset_firefight">Firefight</button>' +
        '<button type="button" data-preset="laststand" data-i18n="t_preset_laststand">Last stand</button>' +
        '<button type="button" data-preset="scout" data-i18n="t_preset_scout">Scout sweep</button>' +
      "</div>" +
      '<div class="records">' +
        '<div class="record"><div class="k" data-i18n="t_threat_x">Threat x</div><div class="v"><em data-t="tx">0.62</em></div></div>' +
        '<div class="record"><div class="k" data-i18n="t_distance_y">Distance y</div><div class="v"><em data-t="ty">0.55</em></div></div>' +
      "</div>" +
      '<button class="advance" data-act="advance" type="button" data-i18n="t_advance">Advance one frame · trace path</button>' +
      '<div class="reading-note">' +
        '<span class="cap" data-i18n="t_how_k">How to read it</span>' +
        '<p data-i18n="t_how">Threat runs along x and distance along y; tinted fills mark the action that wins. Click or drag the map to move the probe — the engine rescores every point.</p>' +
      "</div>" +
    "</aside>"
  );
}

export function mountTerrain(root, engine) {
  root.innerHTML = terrainMarkup();
  const $ = (sel) => root.querySelector(sel);
  const cv = $('[data-t="canvas"]');
  const ctx = cv.getContext("2d");
  const base = document.createElement("canvas");
  const bctx = base.getContext("2d");
  const tint = document.createElement("canvas");
  const tctx = tint.getContext("2d");
  const healthInput = $('[data-in="health"]');
  const presetButtons = Array.from(root.querySelectorAll("[data-preset]"));
  const sRows = Array.from(root.querySelectorAll(".srow"));

  let W = 0;
  let H = 0;
  let DPR = 1;
  let PAD = { l: 44, r: 16, t: 18, b: 34 };
  let state = { health: 0.78, distance: 0.55, threat: 0.62 };
  let trail = [{ ...state }];
  let field = null;
  let fieldHealth = null;
  let routeFrom = { ...state };
  let routeTo = PRESETS.calm;
  let routeIdx = -1;
  let routeStep = 0;

  function palette() {
    const dark = document.documentElement.dataset.theme === "dark";
    return dark
      ? {
          paper: [22, 19, 17],
          ink: [242, 232, 210],
          cont: [226, 205, 160],
          grid: [242, 232, 210],
          regions: { Strike: [255, 91, 43], Retreat: [127, 143, 255], Hold: [244, 220, 99] },
          alpha: 58,
        }
      : {
          paper: [241, 232, 212],
          ink: [22, 20, 18],
          cont: [95, 82, 62],
          grid: [22, 20, 18],
          regions: { Strike: [255, 74, 23], Retreat: [34, 55, 200], Hold: [243, 207, 63] },
          alpha: 48,
        };
  }
  function rgba(rgb, a) { return "rgba(" + rgb[0] + "," + rgb[1] + "," + rgb[2] + "," + a + ")"; }
  function mapRect() { return { x: PAD.l, y: PAD.t, w: W - PAD.l - PAD.r, h: H - PAD.t - PAD.b }; }
  function toPx(threat, distance) {
    const R = mapRect();
    return [R.x + threat * R.w, R.y + (1 - distance) * R.h];
  }
  function fromPx(px, py) {
    const R = mapRect();
    return [clamp01((px - R.x) / R.w), clamp01(1 - (py - R.y) / R.h)];
  }

  /* ---------- marching squares over the engine's score grid ---------- */
  function march(grid, gw, gh, level, emit) {
    for (let y = 0; y < gh - 1; y++) {
      for (let x = 0; x < gw - 1; x++) {
        const v00 = grid[y * gw + x];
        const v10 = grid[y * gw + x + 1];
        const v11 = grid[(y + 1) * gw + x + 1];
        const v01 = grid[(y + 1) * gw + x];
        const idx = (v00 > level ? 1 : 0) | (v10 > level ? 2 : 0) | (v11 > level ? 4 : 0) | (v01 > level ? 8 : 0);
        if (idx === 0 || idx === 15) continue;
        const top = [x + (level - v00) / (v10 - v00 || 1e-9), y];
        const right = [x + 1, y + (level - v10) / (v11 - v10 || 1e-9)];
        const bottom = [x + (level - v01) / (v11 - v01 || 1e-9), y + 1];
        const left = [x, y + (level - v00) / (v01 - v00 || 1e-9)];
        const segs = [];
        switch (idx) {
          case 1: case 14: segs.push([left, top]); break;
          case 2: case 13: segs.push([top, right]); break;
          case 3: case 12: segs.push([left, right]); break;
          case 4: case 11: segs.push([right, bottom]); break;
          case 6: case 9: segs.push([top, bottom]); break;
          case 7: case 8: segs.push([left, bottom]); break;
          case 5: segs.push([left, top]); segs.push([right, bottom]); break;
          case 10: segs.push([top, right]); segs.push([left, bottom]); break;
          default: break;
        }
        for (const seg of segs) emit(seg[0], seg[1]);
      }
    }
  }

  function fieldScore(name, gx, gy) {
    const arr = field[REGION_KEYS[name]];
    const n = field.n;
    const x0 = Math.min(n - 1, Math.max(0, Math.floor(gx)));
    const y0 = Math.min(n - 1, Math.max(0, Math.floor(gy)));
    const x1 = Math.min(n - 1, x0 + 1);
    const y1 = Math.min(n - 1, y0 + 1);
    const fx = Math.min(1, Math.max(0, gx - x0));
    const fy = Math.min(1, Math.max(0, gy - y0));
    const a = arr[y0 * n + x0];
    const b = arr[y0 * n + x1];
    const c = arr[y1 * n + x0];
    const d = arr[y1 * n + x1];
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy;
  }

  /* ---------- load the field from the engine ---------- */
  function loadField() {
    if (field && fieldHealth === state.health) return;
    const raw = JSON.parse(engine.mind_field(GRID, state.health));
    if (!raw || !raw.ok) throw new Error("mind_field failed");
    field = raw;
    fieldHealth = state.health;
  }

  function buildTerrain() {
    loadField();
    const pal = palette();
    const n = field.n;
    const R = mapRect();
    const regions = pal.regions;

    // 1) region tint sampled from the engine's score arrays
    const TW = 150;
    const TH = Math.max(60, Math.round(150 * R.h / R.w));
    if (tint.width !== TW || tint.height !== TH) { tint.width = TW; tint.height = TH; }
    const img = tctx.createImageData(TW, TH);
    for (let y = 0; y < TH; y++) {
      const gy = (y + 0.5) / TH * n - 0.5;
      for (let x = 0; x < TW; x++) {
        const gx = (x + 0.5) / TW * n - 0.5;
        let best = "Strike";
        let bestV = -1;
        for (const name of ACTIONS) {
          const v = fieldScore(name, gx, gy);
          if (v > bestV) { bestV = v; best = name; }
        }
        const c = regions[best];
        const o = (y * TW + x) * 4;
        img.data[o] = c[0];
        img.data[o + 1] = c[1];
        img.data[o + 2] = c[2];
        img.data[o + 3] = pal.alpha;
      }
    }
    tctx.putImageData(img, 0, 0);

    // 2) draw base sheet
    base.width = W * DPR;
    base.height = H * DPR;
    bctx.setTransform(DPR, 0, 0, DPR, 0, 0);
    bctx.clearRect(0, 0, W, H);
    bctx.fillStyle = rgba(pal.paper, 1);
    bctx.fillRect(0, 0, W, H);
    bctx.imageSmoothingEnabled = true;
    bctx.drawImage(tint, R.x, R.y, R.w, R.h);

    // halftone screen: punch tiny paper dots through the ink layer
    bctx.save();
    bctx.beginPath();
    bctx.rect(R.x, R.y, R.w, R.h);
    bctx.clip();
    bctx.globalCompositeOperation = "destination-out";
    const cell = 6.5;
    const rad = 1.35;
    bctx.fillStyle = "rgba(0,0,0,.34)";
    for (let yy = R.y + 3, row = 0; yy < R.y + R.h + cell; yy += cell, row++) {
      for (let xx = R.x + (row % 2 ? cell / 2 : 0) + 3; xx < R.x + R.w + cell; xx += cell) {
        bctx.beginPath();
        bctx.arc(xx, yy, rad, 0, Math.PI * 2);
        bctx.fill();
      }
    }
    bctx.restore();

    // graticule
    bctx.lineWidth = 1;
    bctx.strokeStyle = rgba(pal.grid, 0.11);
    for (let gi = 0; gi <= 5; gi++) {
      const fx = R.x + R.w * gi / 5;
      const fy = R.y + R.h * gi / 5;
      bctx.beginPath(); bctx.moveTo(fx + 0.5, R.y); bctx.lineTo(fx + 0.5, R.y + R.h); bctx.stroke();
      bctx.beginPath(); bctx.moveTo(R.x, fy + 0.5); bctx.lineTo(R.x + R.w, fy + 0.5); bctx.stroke();
    }

    // contours and watershed from the engine fields
    const total = n * n;
    const env = new Float32Array(total);
    const dSR = new Float32Array(total);
    const dSH = new Float32Array(total);
    const dRH = new Float32Array(total);
    for (let i = 0; i < total; i++) {
      const s = field.strike[i];
      const r = field.retreat[i];
      const h = field.hold[i];
      env[i] = Math.max(s, r, h);
      dSR[i] = s - r;
      dSH[i] = s - h;
      dRH[i] = r - h;
    }
    const gxToPx = (gx) => R.x + gx / (n - 1) * R.w;
    const gyToPx = (gy) => R.y + gy / (n - 1) * R.h;
    for (let pass = 0; pass < 2; pass++) {
      bctx.beginPath();
      for (let lv = 0.05; lv <= 0.96; lv += 0.05) {
        const major = Math.abs(lv * 10 - Math.round(lv * 10)) < 1e-6;
        if ((pass === 0) !== !major) continue;
        const level = Math.round(lv * 100) / 100;
        march(env, n, n, level, (a, b) => {
          bctx.moveTo(gxToPx(a[0]), gyToPx(a[1]));
          bctx.lineTo(gxToPx(b[0]), gyToPx(b[1]));
        });
      }
      bctx.strokeStyle = rgba(pal.cont, pass === 0 ? 0.3 : 0.78);
      bctx.lineWidth = pass === 0 ? 0.8 : 1.25;
      bctx.stroke();
    }
    bctx.beginPath();
    [dSR, dSH, dRH].forEach((diff) => {
      march(diff, n, n, 0, (a, b) => {
        bctx.moveTo(gxToPx(a[0]), gyToPx(a[1]));
        bctx.lineTo(gxToPx(b[0]), gyToPx(b[1]));
      });
    });
    bctx.strokeStyle = rgba(pal.ink, 0.55);
    bctx.lineWidth = 1.2;
    bctx.setLineDash([5, 4]);
    bctx.stroke();
    bctx.setLineDash([]);

    // frame and axes
    bctx.strokeStyle = rgba(pal.ink, 0.92);
    bctx.lineWidth = 1.3;
    bctx.strokeRect(R.x + 0.5, R.y + 0.5, R.w, R.h);
    bctx.strokeRect(R.x - 3.5, R.y - 3.5, R.w + 7, R.h + 7);
    bctx.fillStyle = rgba(pal.ink, 0.74);
    bctx.font = "700 8.5px 'Space Mono', monospace";
    bctx.textAlign = "center";
    bctx.textBaseline = "top";
    for (let ti = 0; ti <= 5; ti++) {
      const tx = R.x + R.w * ti / 5;
      bctx.beginPath(); bctx.moveTo(tx + 0.5, R.y + R.h); bctx.lineTo(tx + 0.5, R.y + R.h + 5); bctx.stroke();
      bctx.fillText((ti / 5).toFixed(1), tx, R.y + R.h + 8);
    }
    bctx.textAlign = "right";
    bctx.textBaseline = "middle";
    for (let hi = 0; hi <= 5; hi++) {
      const hy = R.y + R.h * (1 - hi / 5);
      bctx.beginPath(); bctx.moveTo(R.x, hy + 0.5); bctx.lineTo(R.x - 5, hy + 0.5); bctx.stroke();
      bctx.fillText((hi / 5).toFixed(1), R.x - 8, hy);
    }
    bctx.font = "700 8px 'Space Mono', monospace";
    bctx.textAlign = "right";
    bctx.textBaseline = "bottom";
    bctx.fillText("THREAT →", R.x + R.w, 12);
    bctx.save();
    bctx.translate(11, R.y);
    bctx.rotate(-Math.PI / 2);
    bctx.textAlign = "left";
    bctx.textBaseline = "top";
    bctx.fillText("DISTANCE ↑", 0, 0);
    bctx.restore();

    // summit tags: highest envelope cell per region
    const best = {
      Strike: { v: -1, gx: 0, gy: 0 },
      Retreat: { v: -1, gx: 0, gy: 0 },
      Hold: { v: -1, gx: 0, gy: 0 },
    };
    for (let gy = 0; gy < n; gy++) {
      for (let gx = 0; gx < n; gx++) {
        let win = "Strike";
        let wv = -1;
        for (const name of ACTIONS) {
          const v = fieldScore(name, gx, gy);
          if (v > wv) { wv = v; win = name; }
        }
        if (wv > best[win].v) best[win] = { v: wv, gx, gy };
      }
    }
    bctx.font = "700 8px 'Space Mono', monospace";
    ACTIONS.forEach((name) => {
      const p = best[name];
      if (!p || p.v < 0) return;
      const px = Math.max(R.x + 52, Math.min(R.x + R.w - 52, gxToPx(p.gx)));
      const py = Math.max(R.y + 24, Math.min(R.y + R.h - 26, gyToPx(p.gy)));
      const c = regions[name];
      bctx.fillStyle = rgba(c, 0.98);
      bctx.beginPath();
      bctx.moveTo(px, py - 6);
      bctx.lineTo(px + 5, py + 4);
      bctx.lineTo(px - 5, py + 4);
      bctx.closePath();
      bctx.fill();
      bctx.strokeStyle = rgba(pal.ink, 0.75);
      bctx.lineWidth = 1.2;
      bctx.stroke();
      const label = name.toUpperCase() + " " + p.v.toFixed(2);
      const wLabel = bctx.measureText(label).width + 12;
      bctx.fillStyle = rgba(pal.paper, 0.94);
      bctx.fillRect(px - wLabel / 2, py + 7, wLabel, 14);
      bctx.strokeStyle = rgba(pal.ink, 0.8);
      bctx.lineWidth = 1;
      bctx.strokeRect(px - wLabel / 2 + 0.5, py + 7.5, wLabel - 1, 13);
      bctx.fillStyle = rgba(pal.ink, 0.95);
      bctx.textAlign = "center";
      bctx.textBaseline = "top";
      bctx.fillText(label, px, py + 10);
    });
    drawOverlay();
  }

  function drawOverlay() {
    const pal = palette();
    const R = mapRect();
    ctx.setTransform(DPR, 0, 0, DPR, 0, 0);
    ctx.clearRect(0, 0, W, H);
    ctx.drawImage(base, 0, 0, W, H);
    if (trail.length > 1) {
      ctx.beginPath();
      trail.forEach((pt, i) => {
        const p = toPx(pt.threat, pt.distance);
        if (i === 0) ctx.moveTo(p[0], p[1]);
        else ctx.lineTo(p[0], p[1]);
      });
      ctx.strokeStyle = rgba(pal.regions.Strike, 0.85);
      ctx.lineWidth = 1.6;
      ctx.setLineDash([2, 4]);
      ctx.stroke();
      ctx.setLineDash([]);
      trail.slice(0, -1).forEach((pt) => {
        const p = toPx(pt.threat, pt.distance);
        ctx.fillStyle = rgba(pal.paper, 0.95);
        ctx.strokeStyle = rgba(pal.regions.Strike, 0.95);
        ctx.lineWidth = 1.2;
        ctx.beginPath();
        ctx.arc(p[0], p[1], 2.4, 0, Math.PI * 2);
        ctx.fill();
        ctx.stroke();
      });
    }
    const p = toPx(state.threat, state.distance);
    ctx.strokeStyle = rgba(pal.ink, 0.45);
    ctx.lineWidth = 1;
    ctx.setLineDash([2, 3]);
    ctx.beginPath(); ctx.moveTo(R.x, p[1] + 0.5); ctx.lineTo(R.x + R.w, p[1] + 0.5); ctx.stroke();
    ctx.beginPath(); ctx.moveTo(p[0] + 0.5, R.y); ctx.lineTo(p[0] + 0.5, R.y + R.h); ctx.stroke();
    ctx.setLineDash([]);
    ctx.fillStyle = rgba(pal.paper, 0.96);
    ctx.beginPath(); ctx.arc(p[0], p[1], 9.5, 0, Math.PI * 2); ctx.fill();
    ctx.strokeStyle = rgba(pal.ink, 0.98);
    ctx.lineWidth = 1.8;
    ctx.beginPath(); ctx.arc(p[0], p[1], 9.5, 0, Math.PI * 2); ctx.stroke();
    ctx.fillStyle = rgba(pal.regions.Strike, 1);
    ctx.beginPath(); ctx.arc(p[0], p[1], 3.6, 0, Math.PI * 2); ctx.fill();
    ctx.strokeStyle = rgba(pal.ink, 0.85);
    ctx.lineWidth = 1.2;
    ctx.beginPath();
    ctx.moveTo(p[0] - 15, p[1]); ctx.lineTo(p[0] - 10, p[1]);
    ctx.moveTo(p[0] + 10, p[1]); ctx.lineTo(p[0] + 15, p[1]);
    ctx.moveTo(p[0], p[1] - 15); ctx.lineTo(p[0], p[1] - 10);
    ctx.moveTo(p[0], p[1] + 10); ctx.lineTo(p[0], p[1] + 15);
    ctx.stroke();
  }

  function updateReading(probe) {
    const result = probe || JSON.parse(engine.mind_probe(state.health, state.distance, state.threat));
    if (!result || !result.ok) throw new Error("mind_probe failed");
    $('[data-t="best"]').textContent = result.best;
    $('[data-t="bestScore"]').textContent = Number(result.best_score).toFixed(3);
    const scores = {};
    (result.scores || []).forEach((s) => { scores[s.name] = s.score; });
    sRows.forEach((row) => {
      const name = row.dataset.a;
      const v = Number(scores[name] || 0);
      row.classList.toggle("win", name === result.best);
      row.querySelector(".fill").style.width = (clamp01(v) * 100).toFixed(1) + "%";
      row.querySelector(".v").textContent = v.toFixed(3);
    });
    $('[data-t="pt"]').textContent = state.threat.toFixed(2);
    $('[data-t="pd"]').textContent = state.distance.toFixed(2);
    $('[data-t="ph"]').textContent = state.health.toFixed(2);
    $('[data-t="healthVal"]').textContent = state.health.toFixed(2);
    $('[data-t="tx"]').textContent = state.threat.toFixed(2);
    $('[data-t="ty"]').textContent = state.distance.toFixed(2);
    healthInput.style.setProperty("--pct", (state.health * 100).toFixed(1) + "%");
    healthInput.value = String(state.health);
    presetButtons.forEach((b) => {
      const p = PRESETS[b.dataset.preset];
      const same = p && Math.abs(p.health - state.health) < 1e-6 && Math.abs(p.distance - state.distance) < 1e-6 && Math.abs(p.threat - state.threat) < 1e-6;
      b.classList.toggle("on", !!same);
    });
  }

  function refresh(full) {
    if (full) buildTerrain();
    else drawOverlay();
    updateReading();
  }

  function resize() {
    const rect = cv.parentElement.getBoundingClientRect();
    const cssW = Math.max(200, Math.round(rect.width));
    const ratio = cssW < 560 ? 1.08 : 0.615;
    const cssH = Math.round(cssW * ratio);
    DPR = Math.min(window.devicePixelRatio || 1, 2);
    cv.width = cssW * DPR;
    cv.height = cssH * DPR;
    cv.style.height = cssH + "px";
    W = cssW;
    H = cssH;
    buildTerrain();
    updateReading();
  }

  healthInput.addEventListener("input", () => {
    state.health = clamp01(healthInput.value);
    trail = [{ ...state }];
    routeStep = 0;
    buildTerrain();
    updateReading();
  });

  presetButtons.forEach((btn) => {
    btn.addEventListener("click", () => {
      const p = PRESETS[btn.dataset.preset];
      if (!p) return;
      state = { ...p };
      trail = [{ ...state }];
      routeStep = 0;
      healthInput.value = String(state.health);
      buildTerrain();
      updateReading();
    });
  });

  $('[data-act="advance"]').addEventListener("click", () => {
    if (routeStep === 0) {
      routeFrom = { ...state };
      routeIdx = (routeIdx + 1) % PRESET_ORDER.length;
      routeTo = PRESETS[PRESET_ORDER[routeIdx]];
      const targetPreset = PRESET_ORDER[routeIdx];
      presetButtons.forEach((b) => b.classList.toggle("on", b.dataset.preset === targetPreset && false));
      /* keep marker state-driven; field changes are checked below */
    }
    routeStep += 1;
    const k = Math.min(1, routeStep / 10);
    const prevHealth = state.health;
    state = {
      health: routeFrom.health + (routeTo.health - routeFrom.health) * k,
      distance: routeFrom.distance + (routeTo.distance - routeFrom.distance) * k,
      threat: routeFrom.threat + (routeTo.threat - routeFrom.threat) * k,
    };
    trail.push({ ...state });
    if (trail.length > 32) trail.shift();
    if (routeStep >= 10) routeStep = 0;
    healthInput.value = String(state.health);
    if (Math.abs(prevHealth - state.health) > 1e-9) buildTerrain();
    else drawOverlay();
    updateReading();
  });

  /* pointer probing */
  let dragging = false;
  function pointFromEvent(e) {
    const r = cv.getBoundingClientRect();
    const px = (e.clientX - r.left) / r.width * W;
    const py = (e.clientY - r.top) / r.height * H;
    return fromPx(px, py);
  }
  cv.addEventListener("pointerdown", (e) => {
    dragging = true;
    cv.setPointerCapture(e.pointerId);
    const p = pointFromEvent(e);
    state.threat = p[0];
    state.distance = p[1];
    trail = [{ ...state }];
    routeStep = 0;
    refresh(false);
  });
  cv.addEventListener("pointermove", (e) => {
    if (!dragging) return;
    const p = pointFromEvent(e);
    state.threat = p[0];
    state.distance = p[1];
    trail.push({ ...state });
    if (trail.length > 32) trail.shift();
    refresh(false);
  });
  cv.addEventListener("pointerup", () => { dragging = false; });
  cv.addEventListener("pointercancel", () => { dragging = false; });

  let resizeTimer = null;
  window.addEventListener("resize", () => {
    clearTimeout(resizeTimer);
    resizeTimer = setTimeout(resize, 140);
  });
  window.addEventListener("mm:theme", () => {
    if (W > 0) buildTerrain();
  });
  window.addEventListener("mm:lang", () => {
    /* static data-i18n labels are already updated; values stay numeric */
  });

  field = null;
  fieldHealth = null;
  trail = [{ ...state }];
  if (document.fonts && document.fonts.ready) {
    document.fonts.ready.then(() => resize()).catch(() => resize());
  } else {
    resize();
  }
  setTimeout(() => {
    if (!W) resize();
  }, 320);

  return {
    state: () => ({ ...state }),
    probe: () => JSON.parse(engine.mind_probe(state.health, state.distance, state.threat)),
  };
}
