/* Shared state for the moonmind site: interface language, four-state theme
   with IANA time zone, selection guards, copy buttons, reveal animations and
   the loader for the compiled MoonBit engine. */

export const store = {
  get(key) {
    try {
      return sessionStorage.getItem(key);
    } catch (err) {
      return null;
    }
  },
  set(key, value) {
    try {
      sessionStorage.setItem(key, value);
    } catch (err) {
      /* storage disabled: keep in-memory defaults */
    }
  },
};

const LANGS = {
  en: {
    skip_link: "Skip to content",
    nav_home: "Home",
    nav_guide: "Guide",
    nav_api: "API",
    nav_playground: "Playground",
    nav_github: "GitHub repository",
    tools: "Display",
    theme_label: "Sheet mode",
    theme_system: "Follow system",
    theme_light: "Paper (light)",
    theme_dark: "Ink (dark)",
    theme_scheduled: "Scheduled 07:00–19:00",
    tz_label: "IANA time zone",
    tz_placeholder: "e.g. Asia/Shanghai",
    theme_note: "First visit follows the system. A manual choice lasts the session; scheduled uses paper 07:00–19:00 in your zone and ink at night.",
    theme_state_current: "Current sheet: {mode}",
    theme_state_scheduled: "Scheduled · {tz} is {hour} ({period})",
    sheet_paper: "paper",
    sheet_ink: "ink",
    period_day: "paper by day",
    period_night: "ink by night",
    lang_toggle: "中文",
    lang_aria: "Switch interface language to Chinese",
    copy: "Copy",
    copied: "Copied",
    engine_missing_title: "Engine not built yet",
    engine_missing_body: "The live demo runs the MoonBit library compiled to JS. Build the browser glue first, then serve the docs folder:",
    m_inputs: "Input inks",
    m_dials: "3 dials",
    m_health: "Health",
    m_distance: "Distance",
    m_threat: "Threat",
    m_press: "Print a frame",
    m_fine: "Every dial feeds the shared blackboard; the frame is computed by the compiled MoonBit engine — behavior tree tick, HFSM dispatch and utility scoring.",
    m_sec_note: "Turn three dials. The press prints its pick for this frame.",
    m_picks: "The machine picks",
    m_utility_sub: "utility {v} · weighted geometric mean",
    m_frame: "Frame",
    m_status: "Status",
    m_state: "State",
    m_event: "Event",
    m_route: "BT route",
    m_bt_lane: "BT lane",
    m_hfsm_lane: "HFSM lane",
    m_util_lane: "Utility lane",
    m_trace: "Selected action · last 64 frames",
    m_trace_end: "→ time",
    m_history: "history",
    m_ticket: "Frame ticket",
    m_ticket_score: "Utility score",
    m_ticket_pick: "Pick",
    m_ticket_frame: "Frame",
    m_ticket_state: "State",
    m_hold: "Hold",
    m_strike: "Strike",
    m_retreat: "Retreat",
    t_sec_note: "Click the map. Every point answers with the action utility scoring would take.",
    t_plate: "utility envelope / action terrain",
    t_reading: "Reading · plotted position",
    t_score_label: "Utility score · weighted power mean",
    t_how_k: "How to read it",
    t_how: "Threat runs along x and distance along y; tinted fills mark the action that wins. Click or drag the map to move the probe — the engine rescores every point.",
    t_health_param: "Health · terrain parameter",
    t_threat_x: "Threat x",
    t_distance_y: "Distance y",
    t_pick: "Picked action",
    t_health_short: "health",
    t_legend_regions: "Argmax regions",
    t_legend_contours: "Utility contours",
    t_legend_watershed: "Decision watershed",
    t_legend_summit: "Summit · confidence peak",
    t_legend_reading: "Current reading",
    t_preset_calm: "Calm patrol",
    t_preset_firefight: "Firefight",
    t_preset_laststand: "Last stand",
    t_preset_scout: "Scout sweep",
    t_advance: "Advance one frame · trace path",
    t_bt_route: "BT route",
    t_hfsm_stage: "HFSM stage",
    t_event: "event",
    lab_title: "The decision lab",
    lab_lede: "Drive the compiled mix: three perception dials, a scripted patrol reel and a live ledger. Every cell is produced by the MoonBit packages, not by page code.",
    lab_reel: "Reel",
    lab_preset_calm: "Calm patrol",
    lab_preset_firefight: "Firefight",
    lab_preset_laststand: "Last stand",
    lab_preset_scout: "Scout sweep",
    lab_run: "Play 60 frames",
    lab_stop: "Stop",
    lab_reset: "Reset",
    lab_status_idle: "Ready. Adjust the dials, press a preset or play the reel.",
    lab_status_running: "Playing frame {n} / 60 …",
    lab_status_done: "Reel finished at frame 60. Scroll the ledger for the full trace.",
    lab_status_preset: "Preset loaded: {name}.",
    lab_status_engine_missing: "Engine unavailable — build docs/engine/moonmind.js first.",
    ledger_title: "Frame ledger",
    ledger_empty: "No frames yet. Press “Print a frame” or play the reel.",
    th_frame: "Frame",
    th_inputs: "H · D · T",
    th_status: "BT status",
    th_state: "HFSM state / event",
    th_pick: "Utility pick",
    th_bt: "BT route",
    lab_note: "Auto-play is a scripted sequence of perception inputs; the decisions it shows come from the engine on every step.",
  },
  zh: {
    skip_link: "跳到正文",
    nav_home: "主页",
    nav_guide: "指南",
    nav_api: "API 参考",
    nav_playground: "演算场",
    nav_github: "GitHub 仓库",
    tools: "显示",
    theme_label: "纸面模式",
    theme_system: "跟随系统",
    theme_light: "纸面（浅色）",
    theme_dark: "墨版（深色）",
    theme_scheduled: "定时 07:00–19:00",
    tz_label: "IANA 时区",
    tz_placeholder: "例如 Asia/Shanghai",
    theme_note: "首次访问跟随系统；手动选择在本次会话保持有效；定时模式在你的时区 07:00–19:00 用纸面，夜间切墨版。",
    theme_state_current: "当前纸面：{mode}",
    theme_state_scheduled: "定时模式 · {tz} 当前 {hour}（{period}）",
    sheet_paper: "纸面",
    sheet_ink: "墨版",
    period_day: "白天纸面",
    period_night: "夜间墨版",
    lang_toggle: "EN",
    lang_aria: "Switch interface language to English",
    copy: "复制",
    copied: "已复制",
    engine_missing_title: "引擎尚未生成",
    engine_missing_body: "交互演示运行的是本库编译出的 MoonBit 引擎。请先构建浏览器胶水包，再托管 docs 目录：",
    m_inputs: "输入旋钮",
    m_dials: "3 旋钮",
    m_health: "生命值",
    m_distance: "距离",
    m_threat: "威胁度",
    m_press: "印一帧",
    m_fine: "三个旋钮写入共享黑板；每一帧都由编译后的 MoonBit 引擎计算——行为树 tick、HFSM dispatch 与效用评分。",
    m_sec_note: "拨动三枚旋钮，印版会给出这一帧的选择。",
    m_picks: "机器选择",
    m_utility_sub: "效用 {v} · 加权几何平均",
    m_frame: "帧",
    m_status: "状态",
    m_state: "HFSM",
    m_event: "事件",
    m_route: "行为树路径",
    m_bt_lane: "行为树通道",
    m_hfsm_lane: "分层状态机通道",
    m_util_lane: "效用评分通道",
    m_trace: "选中动作 · 最近 64 帧",
    m_trace_end: "→ 时间",
    m_history: "历史",
    m_ticket: "帧票据",
    m_ticket_score: "效用分",
    m_ticket_pick: "选择",
    m_ticket_frame: "帧号",
    m_ticket_state: "状态",
    m_hold: "警戒",
    m_strike: "出击",
    m_retreat: "撤退",
    t_sec_note: "点击地图，每个落点都会给出效用评分将采取的动作。",
    t_plate: "效用包络 / 动作地形",
    t_reading: "读数 · 标定位置",
    t_score_label: "效用分 · 加权幂平均",
    t_how_k: "怎么读图",
    t_how: "横轴是威胁度，纵轴是距离；着色区域表示胜出的动作。点击或拖动地图移动探针，每个落点的分数都由引擎重算。",
    t_health_param: "生命值 · 地形参数",
    t_threat_x: "威胁度 x",
    t_distance_y: "距离 y",
    t_pick: "选中动作",
    t_health_short: "生命",
    t_legend_regions: "动作优势区",
    t_legend_contours: "效用等高线",
    t_legend_watershed: "决策分水岭",
    t_legend_summit: "峰顶 · 置信极值",
    t_legend_reading: "当前读数",
    t_preset_calm: "平静巡逻",
    t_preset_firefight: "交火",
    t_preset_laststand: "背水一战",
    t_preset_scout: "侦察扫描",
    t_advance: "前进一帧 · 描出路径",
    t_bt_route: "行为树路径",
    t_hfsm_stage: "HFSM 阶段",
    t_event: "事件",
    lab_title: "决策演算场",
    lab_lede: "驱动编译后的决策核：三枚感知旋钮、一段脚本化巡逻胶片与实时台账。每一格都由 MoonBit 包算出，不是页面脚本的替身。",
    lab_reel: "胶片",
    lab_preset_calm: "平静巡逻",
    lab_preset_firefight: "交火",
    lab_preset_laststand: "背水一战",
    lab_preset_scout: "侦察扫描",
    lab_run: "连播 60 帧",
    lab_stop: "停止",
    lab_reset: "重置",
    lab_status_idle: "就绪。可调旋钮、点预设或播放胶片。",
    lab_status_running: "正在播放第 {n} / 60 帧…",
    lab_status_done: "胶片播放到第 60 帧。滚动台账查看完整轨迹。",
    lab_status_preset: "已载入预设：{name}。",
    lab_status_engine_missing: "引擎不可用——请先构建 docs/engine/moonmind.js。",
    ledger_title: "帧台账",
    ledger_empty: "还没有帧。点击“印一帧”或播放胶片。",
    th_frame: "帧",
    th_inputs: "生 · 距 · 胁",
    th_status: "行为树状态",
    th_state: "HFSM 状态 / 事件",
    th_pick: "效用选择",
    th_bt: "行为树路径",
    lab_note: "连播只是一段脚本化的感知输入序列；页面每一步展示的决策仍由引擎实时算出。",
  },
};

let currentLang = "en";
let currentTheme = "system";
let currentTz = "UTC";
let reduceMotion = false;

export function getLang() {
  return currentLang;
}

export function t(key, vars) {
  const dict = LANGS[currentLang] || LANGS.en;
  let value = dict[key];
  if (value == null) value = LANGS.en[key];
  if (value == null) return key;
  if (vars) {
    for (const k of Object.keys(vars)) value = value.replace("{" + k + "}", vars[k]);
  }
  return value;
}

function detectLang() {
  const saved = store.get("mm.lang");
  if (saved === "zh" || saved === "en") return saved;
  let first = "";
  try {
    if (navigator.languages && navigator.languages.length) first = navigator.languages[0];
    else first = navigator.language || "";
  } catch (err) {
    first = "";
  }
  first = String(first || "").toLowerCase();
  if (first.indexOf("zh") === 0) return "zh";
  if (first.indexOf("en") === 0) return "en";
  return "en";
}

let applyingLang = false;

export function applyLang() {
  if (applyingLang) return;
  applyingLang = true;
  const dict = LANGS[currentLang] || LANGS.en;
  document.documentElement.lang = currentLang === "zh" ? "zh-CN" : "en";
  document.querySelectorAll("[data-i18n]").forEach((el) => {
    const key = el.getAttribute("data-i18n");
    const value = (dict[key] != null ? dict[key] : LANGS.en[key]);
    if (value != null) el.textContent = value;
  });
  document.querySelectorAll("[data-i18n-placeholder]").forEach((el) => {
    const key = el.getAttribute("data-i18n-placeholder");
    const value = (dict[key] != null ? dict[key] : LANGS.en[key]);
    if (value != null) el.setAttribute("placeholder", value);
  });
  document.querySelectorAll("[data-i18n-aria]").forEach((el) => {
    const key = el.getAttribute("data-i18n-aria");
    const value = (dict[key] != null ? dict[key] : LANGS.en[key]);
    if (value != null) el.setAttribute("aria-label", value);
  });
  const btn = document.getElementById("lang-toggle");
  if (btn) {
    btn.textContent = t("lang_toggle");
    btn.setAttribute("aria-label", t("lang_aria"));
  }
  window.dispatchEvent(new CustomEvent("mm:lang"));
  applyingLang = false;
}

export function setLang(lang) {
  currentLang = lang === "zh" ? "zh" : "en";
  store.set("mm.lang", currentLang);
  applyLang();
}

/* ---------- four-state theme: system / light / dark / scheduled ---------- */

function hourInZone(tz) {
  try {
    const parts = new Intl.DateTimeFormat("en-US", {
      timeZone: tz,
      hour: "2-digit",
      hourCycle: "h23",
    }).formatToParts(new Date());
    const hourPart = parts.find((p) => p.type === "hour");
    if (hourPart) return parseInt(hourPart.value, 10) % 24;
  } catch (err) {
    /* fall through to local time */
  }
  return new Date().getHours();
}

export function applyTheme() {
  const root = document.documentElement;
  let dark;
  if (currentTheme === "light") dark = false;
  else if (currentTheme === "dark") dark = true;
  else if (currentTheme === "scheduled") dark = !(hourInZone(currentTz) >= 7 && hourInZone(currentTz) < 19);
  else dark = window.matchMedia("(prefers-color-scheme: dark)").matches;
  const sheet = dark ? "dark" : "light";
  if (root.dataset.theme !== sheet) root.dataset.theme = sheet;
  root.dataset.themeMode = currentTheme;
  const sel = document.getElementById("theme-select");
  if (sel && sel.value !== currentTheme) sel.value = currentTheme;
  const tzInput = document.getElementById("tz-input");
  if (tzInput && document.activeElement !== tzInput) tzInput.value = currentTz;
  const state = document.getElementById("theme-state");
  if (state) {
    if (currentTheme === "scheduled") {
      const hour = hourInZone(currentTz);
      const day = hour >= 7 && hour < 19;
      state.textContent = t(
        "theme_state_scheduled",
        {
          tz: currentTz,
          hour: String(hour).padStart(2, "0") + ":00",
          period: t(day ? "period_day" : "period_night"),
        },
      );
    } else {
      state.textContent = t("theme_state_current", {
        mode: t(dark ? "sheet_ink" : "sheet_paper"),
      });
    }
  }
  window.dispatchEvent(new CustomEvent("mm:theme"));
}

function initTheme() {
  const savedTheme = store.get("mm.theme");
  currentTheme = (savedTheme === "light" || savedTheme === "dark" || savedTheme === "scheduled" || savedTheme === "system") ? savedTheme : "system";
  let resolved = "UTC";
  try {
    resolved = Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC";
  } catch (err) {
    resolved = "UTC";
  }
  const savedTz = store.get("mm.tz");
  if (savedTz) {
    try {
      new Intl.DateTimeFormat("en-US", { timeZone: savedTz }).format(new Date());
      resolved = savedTz;
    } catch (err) {
      /* ignore invalid stored zone */
    }
  }
  currentTz = resolved;
  applyTheme();
  const sel = document.getElementById("theme-select");
  if (sel) {
    sel.value = currentTheme;
    sel.addEventListener("change", () => {
      currentTheme = sel.value;
      store.set("mm.theme", currentTheme);
      applyTheme();
    });
  }
  const tzInput = document.getElementById("tz-input");
  if (tzInput) {
    tzInput.value = currentTz;
    const commit = () => {
      const next = (tzInput.value || "").trim();
      if (!next) return;
      try {
        new Intl.DateTimeFormat("en-US", { timeZone: next }).format(new Date());
      } catch (err) {
        tzInput.setAttribute("aria-invalid", "true");
        return;
      }
      tzInput.removeAttribute("aria-invalid");
      currentTz = next;
      store.set("mm.tz", currentTz);
      applyTheme();
    };
    tzInput.addEventListener("change", commit);
    tzInput.addEventListener("keydown", (e) => {
      if (e.key === "Enter") {
        e.preventDefault();
        commit();
      }
    });
  }
  const media = window.matchMedia("(prefers-color-scheme: dark)");
  if (media && media.addEventListener) media.addEventListener("change", applyTheme);
  window.setInterval(applyTheme, 30000);
  window.addEventListener("mm:lang", applyTheme);
}

/* ---------- selection, drag guards and disclosure behaviour ---------- */

function initGuards() {
  document.addEventListener("keydown", (e) => {
    if (!(e.ctrlKey || e.metaKey) || e.altKey) return;
    if (e.key !== "a" && e.key !== "A") return;
    const target = e.target;
    const tag = target && target.tagName ? target.tagName.toLowerCase() : "";
    if (tag === "input" || tag === "textarea" || (target && target.isContentEditable)) return;
    const sel = window.getSelection();
    const anchor = sel && sel.anchorNode;
    const node = anchor ? (anchor.nodeType === 1 ? anchor : anchor.parentElement) : null;
    const pre = node && node.closest ? node.closest("pre") : null;
    e.preventDefault();
    if (!sel) return;
    if (pre) {
      const range = document.createRange();
      range.selectNodeContents(pre);
      sel.removeAllRanges();
      sel.addRange(range);
    } else {
      sel.removeAllRanges();
    }
  });
  window.addEventListener("dragstart", (e) => {
    const target = e.target;
    if (target && target.closest && target.closest("input, textarea")) return;
    e.preventDefault();
  });
  document.addEventListener("click", (e) => {
    const box = document.querySelector(".toolbox");
    if (box && box.open && !box.contains(e.target)) box.open = false;
  });
  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape") {
      const box = document.querySelector(".toolbox");
      if (box && box.open) box.open = false;
    }
  });
}

function initScrollMark() {
  const root = document.documentElement;
  const mark = () => root.classList.toggle("at-top", window.scrollY === 0);
  window.addEventListener("scroll", mark, { passive: true });
  mark();
}

/* ---------- copy buttons ---------- */

async function copyText(text) {
  try {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      await navigator.clipboard.writeText(text);
      return true;
    }
  } catch (err) {
    /* fall back below */
  }
  try {
    const area = document.createElement("textarea");
    area.value = text;
    area.setAttribute("readonly", "");
    area.style.position = "fixed";
    area.style.left = "-9999px";
    document.body.appendChild(area);
    area.select();
    const ok = document.execCommand("copy");
    area.remove();
    return ok;
  } catch (err) {
    return false;
  }
}

function initCopy() {
  document.addEventListener("click", (e) => {
    const btn = e.target && e.target.closest ? e.target.closest("[data-copy]") : null;
    if (!btn) return;
    let text = "";
    const selector = btn.getAttribute("data-copy");
    if (selector && selector !== "auto" && selector !== "self") {
      const node = document.querySelector(selector);
      if (node) text = node.textContent || "";
    } else {
      const host = btn.closest(".xerox, .install");
      const node = host ? host.querySelector("pre code, pre, code") : null;
      if (node) text = node.textContent || "";
    }
    if (!text) return;
    copyText(text).then(() => {
      const original = btn.textContent;
      btn.textContent = t("copied");
      window.setTimeout(() => { btn.textContent = original; }, 1200);
    });
  });
}

function initReveal() {
  reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  const nodes = document.querySelectorAll(".reveal");
  if (reduceMotion || !("IntersectionObserver" in window)) {
    nodes.forEach((el) => el.classList.add("in"));
    return;
  }
  const io = new IntersectionObserver((entries) => {
    entries.forEach((entry) => {
      if (entry.isIntersecting) {
        entry.target.classList.add("in");
        io.unobserve(entry.target);
      }
    });
  }, { threshold: 0.05 });
  nodes.forEach((el) => io.observe(el));
}

/* ---------- compiled engine loader ---------- */

let enginePromise = null;

export function loadEngine() {
  if (!enginePromise) {
    enginePromise = import(new URL("../engine/moonmind.js", import.meta.url).href)
      .then((mod) => {
        if (!mod || typeof mod.mind_step !== "function") return null;
        return mod;
      })
      .catch((err) => {
        console.warn("moonmind engine unavailable:", err && err.message ? err.message : err);
        return null;
      });
  }
  return enginePromise;
}

export function engineErrorMarkup() {
  return (
    '<div class="engine-error" role="status">' +
    '<b data-i18n="engine_missing_title">' + t("engine_missing_title") + "</b>" +
    '<p data-i18n="engine_missing_body">' + t("engine_missing_body") + "</p>" +
    "<code>moon build --target js --release src/examples/browser</code>" +
    "</div>"
  );
}

export function initShared() {
  currentLang = detectLang();
  applyLang();
  const btn = document.getElementById("lang-toggle");
  if (btn) {
    btn.addEventListener("click", () => setLang(getLang() === "zh" ? "en" : "zh"));
  }
  initTheme();
  initGuards();
  initScrollMark();
  initCopy();
  initReveal();
  window.addEventListener("mm:lang", applyLang);
}
