// ---------- Готовые темы, фон, время суток на карточке и праздничное оформление
// Тема целиком: фон, карточки, рамки и свой цвет кнопок; l — светлая, d — тёмная
const SKIN = {
  ocean: { n: "Океан", acc: "blue", l: ["#e8f3fa", "#ffffff", "rgba(8,60,90,.1)", "#4d6577"], d: ["#0a1720", "#10222e", "rgba(140,200,230,.1)", "#8fa9ba"] },
  forest: { n: "Лес", acc: "green", l: ["#ebf4ec", "#ffffff", "rgba(16,64,36,.1)", "#51675a"], d: ["#0c1610", "#142219", "rgba(150,220,175,.1)", "#93ab9c"] },
  sunset: { n: "Закат", acc: "orange", l: ["#fdf0e8", "#fffdfb", "rgba(110,45,20,.1)", "#775d52"], d: ["#1a1013", "#27191d", "rgba(255,190,170,.1)", "#b8a0a0"] },
  graphite: { n: "Графит", acc: "graphite", l: ["#e9ebee", "#ffffff", "rgba(20,24,32,.11)", "#566070"], d: ["#131416", "#1d1f22", "rgba(255,255,255,.09)", "#9ea4ac"] },
  ny: { n: "Новый год", acc: "xmas", l: ["#f1f5ef", "#ffffff", "rgba(20,70,45,.12)", "#54665b"], d: ["#0b1712", "#14241c", "rgba(180,230,200,.11)", "#98ada1"] },
  oled: { n: "Чёрная", d: ["#000000", "#0b0b0e", "rgba(255,255,255,.13)", "#9a9ca6"] },
};
// Цвет надписей и кнопок: [светлая тема, надпись в тёмной, кнопка в тёмной] — белый текст на кнопке и сама надпись читаются
const ACCX = { blue: ["#2563eb", "#60a5fa", "#2563eb"], teal: ["#0f766e", "#2dd4bf", "#0f766e"], green: ["#047857", "#34d399", "#047857"], amber: ["#b45309", "#fbbf24", "#b45309"],
  orange: ["#c2410c", "#fb923c", "#c2410c"], red: ["#be123c", "#fb7185", "#be123c"], pink: ["#be185d", "#f472b6", "#be185d"], indigo: ["#4338ca", "#a5b4fc", "#4338ca"], graphite: ["#334155", "#94a3b8", "#475569"], xmas: ["#b91c36", "#fb8a8a", "#b91c36"] };
const BGN = { "": "Спокойный", blobs: "Цветные пятна", hills: "Горы", stars: "Ночное небо", env: "Конверты", winter: "Зимний лес", own: "Своё фото" };
// Новогодние тема, цвет и фон видны только в зимнем режиме; кончился — у человека его прежнее оформление
const effSkin = () => (PREF.skin === "ny" && !festNY() ? PREF.skin0 || "" : PREF.skin || "");
// Свой цвет человек не выбирал — цвет бренда; acc1 — отметка, что фиолетовый выбран нарочно
const effAcc = () => { const a = PREF.acc === "xmas" && !festNY() ? PREF.acc0 || "violet" : PREF.acc; return a === "violet" && !PREF.acc1 && ACC[BRAND.acc] ? BRAND.acc : a; };
const effBg = () => (PREF.bg === "winter" && !festNY() ? PREF.bg0 || "" : PREF.bg === "own" ? (bgPhoto() ? "own" : "") : BGN[PREF.bg] ? PREF.bg || "" : "");
function applySkin(dk) {
  const r = document.documentElement, s = SKIN[effSkin()], v = s && (dk ? s.d : s.l || null);
  r.dataset.tone = dk ? "dark" : "light";
  for (const k of ["--bg", "--card", "--line", "--mute", "--glass"]) r.style.removeProperty(k);
  if (v) {
    r.dataset.skin = effSkin();
    r.style.setProperty("--bg", v[0]); r.style.setProperty("--card", v[1]); r.style.setProperty("--line", v[2]); r.style.setProperty("--mute", v[3]); r.style.setProperty("--glass", rgba(v[0], 0.8));
  } else delete r.dataset.skin;
  applyBg();
}
// Горы: три гряды, дальняя светлее
const HILLS = '<svg viewBox="0 0 1200 300" preserveAspectRatio="none" aria-hidden="true"><path opacity=".35" d="M0 170L130 90l110 70L400 40l170 130 120-70 170 80 140-110 200 120v110H0z"/><path opacity=".5" d="M0 220l170-90 150 80 190-110 160 110 180-80 150 70 200-90v190H0z"/><path opacity=".8" d="M0 260c160-60 280-50 420-10s260 20 400-20 260-20 380 20v50H0z"/></svg>';
// Зимний лес: сугробы, ёлки в снегу, домики со светом в окнах
const fir = (x, y, s) => '<g transform="translate(' + x + " " + y + ") scale(" + s + ')"><path class="w-t" d="M0-74l17 25h-9l15 22H12l16 23h-56l16-23h-11l15-22h-9z"/><path class="w-s" d="M0-74l9 13q-5 4-9 0-4 4-9 0zM-14-32q7 7 14 1 7 6 14-1l4 6q-9 5-18 0-9 5-18 0z"/><path class="w-t" d="M-3-4h6v7h-6z"/></g>';
const hut = (x, y, s) => '<g transform="translate(' + x + " " + y + ") scale(" + s + ')"><path class="w-h" d="M-28-30h56V0h-56z"/><path class="w-s" d="M-36-28L0-58l36 30-6 4L0-48l-30 24z"/><path class="w-h" d="M14-60h8v14h-8z"/><path class="w-w" d="M-19-22h13v12h-13zM6-22h13v12H6z"/></g>';
const wforest = () => '<i class="sts"></i><svg viewBox="0 0 1400 320" preserveAspectRatio="xMidYMax slice" aria-hidden="true"><path class="w-1" d="M0 190q180-70 380-20t420-30 600 40v140H0z"/>' + [60, 150, 210, 330, 470, 560, 690, 810, 900, 1040, 1130, 1270, 1350].map((x, i) => fir(x, 205 + (i * 13) % 22, 0.8 + ((i * 7) % 5) / 9)).join("") + '<path class="w-2" d="M0 240q240-50 520-6t480-14 400 10v90H0z"/>' + hut(270, 252, 1) + hut(640, 262, 1.15) + hut(1190, 250, 0.95) + [110, 390, 760, 850, 1010, 1310].map((x, i) => fir(x, 268 + (i * 11) % 20, 1.1 + ((i * 3) % 4) / 8)).join("") + '<path class="w-3" d="M0 286q320-34 700-6t700-8v48H0z"/></svg>';
// Слой фона под карточками; нажатий не ловит
function applyBg() {
  if (!document.body) return;
  const k = effBg(), r = document.documentElement;
  r.classList.toggle("winter", !!festNY());
  if (k) r.dataset.bg = k; else delete r.dataset.bg;
  let el = $("#bgd");
  if (!k) { if (el) el.remove(); } else {
    if (!el) { el = document.createElement("div"); el.id = "bgd"; el.setAttribute("aria-hidden", "true"); document.body.prepend(el); }
    if (el.dataset.k !== k) {
      el.dataset.k = k; el.className = "bgd b-" + k;
      el.innerHTML = k === "blobs" ? "<i></i><i></i><i></i>" : k === "hills" ? HILLS : k === "stars" ? "<i></i><b></b>" : k === "winter" ? wforest() : "";
    }
    if (k === "own") bgOwn(el);
  }
  // Снег — под Новый год
  let sn = $("#snow");
  if (festNY()) {
    if (!sn) {
      sn = document.createElement("div"); sn.id = "snow"; sn.setAttribute("aria-hidden", "true");
      sn.innerHTML = Array.from({ length: wide() ? 36 : 20 }, (_, i) => { const q = (a, m) => (i * a) % m; const f = i % 3 === 0; return '<i class="' + (f ? "fl" : "") + '" style="left:' + q(37, 100) + "%;width:" + (f ? 13 + q(7, 9) : 4 + q(7, 6)) + "px;--t:" + q(61, 100) + "vh;--d:" + (14 + q(5, 13)) + "s;--w:-" + q(11, 27) + "s;--x:" + (q(23, 60) - 30) + 'px"></i>'; }).join("");
      document.body.prepend(sn);
    }
  } else if (sn) sn.remove();
}
// Зимний режим для всех задаёт администратор (файл winter на сервере): "" — сам, с 20 декабря по 10 января; on — пока не выключат; off — нет.
// Последнее известное значение хранится на устройстве — чтобы снег не мигал при загрузке
let WINT = sget(LS, "jsm_wint") || "";
function setWint(v) { if (v === undefined) return; v = v === "on" || v === "off" ? v : ""; if (v === WINT) return; WINT = v; sset(LS, "jsm_wint", v); applyPrefs(); }
// "" — нет, pre/new — под Новый год и после него (с поздравлением), win — просто зима. PREF.fest «0» — человек выключил у себя
function festNY() {
  if (PREF.fest === "0" || WINT === "off") return "";
  const d = new Date(), m = d.getMonth(), n = d.getDate();
  return m === 11 && n >= 20 ? "pre" : m === 0 && n <= 10 ? "new" : WINT === "on" ? "win" : "";
}
// Переключатель администратора: «Вид» и «Настроить обзор»
const wintSeg = () => '<div class="lbl">Зимний режим для всех</div><div class="seg fit">' + [["", "Сам, под Новый год"], ["on", "Включён"], ["off", "Выключен"]].map((x) => '<button type="button" class="' + (WINT === x[0] ? "on" : "") + '" data-wint="' + x[0] + '">' + x[1] + "</button>").join("") + '</div><div class="muted wnth">Снег и гирлянда у всех пользователей. «Сам» — с 20 декабря по 10 января, «Включён» — пока не выключите.</div>';
const wintBind = (m, after) => m.querySelectorAll("[data-wint]").forEach((b) => (b.onclick = async () => {
  const v = b.dataset.wint;
  try { await call("adm_winter", { mode: v || "auto" }); } catch (x) { return fail(x); }
  setWint(v); if (ME) ME.wint = v; hap("s");
  toast(v === "on" ? "Зимний режим включён для всех" : v === "off" ? "Зимний режим выключен для всех" : "Зимний режим включится сам под Новый год");
  m.querySelectorAll("[data-wint]").forEach((x) => x.classList.toggle("on", x === b));
  if (after) after();
}));
// День рождения из профиля («ГГГГ-ММ-ДД» или «--ММ-ДД»); 29 февраля в обычный год — 28-го, как и поздравление бота
function festBday(p) {
  if (PREF.fest === "0" || !p || !p.bday) return false;
  const d = new Date(), y = d.getFullYear(), leap = new Date(y, 1, 29).getMonth() === 1;
  let md = String(p.bday).slice(-5); if (md === "02-29" && !leap) md = "02-28";
  return md === String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0");
}
// Карточка «Добрый день»: рассвет, голубое небо, закат, звёзды
// Зимой светает позже и темнеет раньше
const skyNow = () => { const h = new Date().getHours(); if (PREF.sky === "0") return ""; if (festNY()) return h >= 7 && h < 11 ? "dawn" : h >= 11 && h < 16 ? "day" : h >= 16 && h < 20 ? "eve" : "night"; return h >= 5 && h < 12 ? "dawn" : h >= 12 && h < 17 ? "day" : h >= 17 && h < 22 ? "eve" : "night"; };
const CLOUD = '<svg class="cld" viewBox="0 0 64 28"><path d="M14 28a11 11 0 0 1 1-22 15 15 0 0 1 27-1 12 12 0 0 1 8 23z"/></svg>';
// Ёлка на карточке приветствия наряжается сама: с 20 по 31 декабря — по игрушке в день, звезда загорается в новогоднюю ночь.
// Игрушки: [x, y, рисунок вокруг нуля]; порядок — как их вешают
const TOY = [
  [45, 74, '<circle r="5" fill="#ef4444"/><path d="M-4.800-1.500h9.600v3h-9.600z" fill="#fff"/>'],
  [28, 68, '<path d="M-1.500 6V-2a3 3 0 0 1 6 0" fill="none" stroke="#fff" stroke-width="3" stroke-linecap="round"/><path d="M-1.500 6V-2a3 3 0 0 1 6 0" fill="none" stroke="#ef4444" stroke-width="3" stroke-dasharray="2 2.400"/>'],
  [62, 91, '<path d="M-5 4q2-2 2-6a3 3 0 0 1 6 0q0 4 2 6z" fill="#fbbf24"/><circle cy="5" r="1.500" fill="#b45309"/>'],
  [45, 47, '<circle r="4.500" fill="#60a5fa"/><path d="M0-4.500v9M-4.500 0h9" stroke="#dbeafe" stroke-width="1"/>'],
  [24, 90, '<path d="M-5-3H5V5H-5z" fill="#a855f7"/><path d="M-5-3H5M0-3v8" stroke="#fde047" stroke-width="1.800"/><path d="M0-3l-3-2.500M0-3l3-2.500" stroke="#fde047" stroke-width="1.500"/>'],
  [60, 68, '<circle cy="2.500" r="3.800" fill="#fff"/><circle cy="-2.800" r="2.800" fill="#fff"/><path d="M0-2.500l3 .800-3 .400z" fill="#f97316"/><path d="M-2.500 0h5" stroke="#ef4444" stroke-width="1.400"/>'],
  [43, 95, '<path d="M0 5C-7 0-5-5-2-4.500Q0-4 0-2 0-4 2-4.500C5-5 7 0 0 5z" fill="#fb7185"/>'],
  [36, 56, '<path d="M0-5v10M-4.300-2.500l8.600 5M4.300-2.500l-8.600 5" stroke="#e0f2fe" stroke-width="1.700" stroke-linecap="round"/>'],
  [73, 92, '<circle r="4.500" fill="#22d3ee"/><circle cx="-1.500" cy="-1.500" r="1.300" fill="#fff"/>'],
  [54, 57, '<path d="M-3-4h5v5l2-1.500 1 2L2 5h-5z" fill="#f43f5e"/><path d="M-3.500-5h6v2.400h-6z" fill="#fff"/>'],
  [34, 81, '<circle r="4.500" fill="#f97316"/><path d="M-4 2Q0 5 4 2M-4-2Q0 1 4-2" fill="none" stroke="#ffedd5" stroke-width="1.100"/>'],
  [53, 82, '<path d="M2.500-4.500a5 5 0 1 0 0 9 5.500 5.500 0 0 1 0-9z" fill="#fde047"/>'],
];
// Сколько игрушек уже висит; после праздника и просто зимой — все
const toyN = () => (festNY() === "pre" ? Math.min(TOY.length, new Date().getDate() - 19) : TOY.length);
const treeKey = () => festNY() + toyN();
const xtree = () => {
  const n = toyN(), pre = festNY() === "pre";
  return '<svg class="xtr' + (pre ? "" : " lit") + '" data-k="' + treeKey() + '" viewBox="0 0 90 120" aria-hidden="true"><path d="M39 94h12v16H39z" fill="#6b4423"/><path d="M45 14l19 27H55l17 24H61l20 29H9l20-29H18l17-24h-9z" fill="#1a7a4b"/><path d="M45 14l19 27H55l17 24H61l20 29H45z" fill="#13613a"/>' +
    '<path d="M27 42q18 11 35-3M20 66q25 13 50-3M14 90q31 11 62-2" fill="none" stroke="#fde68a" stroke-width="1.300" opacity=".7"/>' + [[33, 44], [57, 42], [24, 67], [36, 70], [66, 65], [19, 91], [52, 94], [71, 89]].map((p, i) => '<circle class="xl' + (i % 2) + '" cx="' + p[0] + '" cy="' + p[1] + '" r="1.500" fill="#fef3c7"/>').join("") +
    '<path class="xst" d="M45 2l3.400 7.400 8 .900-6 5.400 1.700 7.900-7.100-4-7.100 4 1.700-7.900-6-5.400 8-.900z"/>' +
    '<path class="xsd" d="M-16 120q4-13 24-14 16-7 37-4 22-4 36 4 20 1 25 14z"/><path class="xsn" d="M-16 120q4-10 24-11 16-6 37-3 22-4 36 3 20 1 25 11z"/>' +
    TOY.slice(0, n).map((t, i) => '<g transform="translate(' + t[0] + " " + t[1] + ')"><g class="toy' + (pre && i === n - 1 ? " new" : "") + '">' + t[2] + "</g></g>").join("") + "</svg>";
};
// Морозный узор: ветки из угла, на каждой — иголки, к концу короче
const FROST = (() => {
  let d = ""; const f = (v) => v.toFixed(1);
  const br = (x, y, a, l, k) => {
    const X = x + Math.cos(a) * l, Y = y + Math.sin(a) * l; d += "M" + f(x) + " " + f(y) + "L" + f(X) + " " + f(Y);
    if (k) for (let i = 2; i < 9; i++) { const t = i / 9, L = l * 0.34 * (1.05 - t); for (const s of [-1, 1]) br(x + (X - x) * t, y + (Y - y) * t, a + s * 0.95, L, k - 1); }
  };
  [[0.06, 118], [0.42, 92], [0.785, 112], [1.15, 84], [1.51, 104]].forEach((x) => br(0, 0, x[0], x[1], x[0] === 0.785 ? 2 : 1));
  return '<svg viewBox="0 0 130 130"><path d="' + d + '"/></svg>';
})();
const frost = (...c) => (festNY() ? c.map((x) => '<i class="fro f-' + x + '" aria-hidden="true">' + FROST + "</i>").join("") : "");
// Зимние холмы под небом карточки: снег и ёлки; ночью — северное сияние
const WHILL = () => '<svg class="whl" viewBox="0 0 400 90" preserveAspectRatio="xMidYMax slice"><path class="h1" d="M0 52Q60 22 130 44T260 36t140 12v42H0z"/>' + [[24, 60, 0.42], [58, 56, 0.34], [150, 58, 0.4], [196, 54, 0.3], [246, 54, 0.44], [338, 58, 0.36], [378, 62, 0.46]].map((x) => fir(...x)).join("") + '<path class="h2" d="M0 70q90-20 190-6t210-8v34H0z"/></svg><svg class="whs" viewBox="0 0 400 42" preserveAspectRatio="none"><path class="a" d="M0 22q40-14 90-6t110-2 90-4 110 6v26H0z"/><path class="b" d="M0 30q60-12 130-5t130-3 140-1v21H0z"/></svg>';
const AUR = '<i class="aur"></i><i class="aur"></i><i class="aur"></i>';
function skyHtml(k, bd) {
  const w = !!festNY();
  return (k ? '<span class="sky sk-' + k + (w ? " wsk" : "") + '" aria-hidden="true">' + (k === "night" ? '<i class="sts"></i>' + (w ? AUR : "") : "") + '<i class="orb"></i>' + (k === "day" || k === "dawn" ? CLOUD + CLOUD : "") +
    (w ? WHILL() : k === "day" ? "" : '<svg class="hl1" viewBox="0 0 400 60" preserveAspectRatio="none"><path opacity=".5" d="M0 38L60 14l50 24 70-32 80 34 60-22 80 26v18H0z"/><path d="M0 50c70-22 130-16 200-4s130 4 200-10v24H0z"/></svg>') + "</span>" : "") + frost("tr", "br") +
    (bd ? '<span class="cftb" aria-hidden="true">' + Array.from({ length: 18 }, (_, i) => '<i style="left:' + ((i * 53) % 100) + "%;top:" + ((i * 29) % 90) + "%;--r:" + ((i * 47) % 180) + "deg;--w:-" + ((i * 7) % 5) + "s;background:" + ["#fde047", "#f9a8d4", "#86efac", "#93c5fd", "#fdba74"][i % 5] + '"></i>').join("") + "</span>" : "") +
    (festNY() ? '<i class="grl" aria-hidden="true"></i>' : "");
}
// Поздравление под приветствием
const festLine = (bd) => (bd ? "Поздравляем! Пусть сегодня приходят только хорошие письма" : festNY() === "pre" ? nyLeft() : festNY() === "new" ? "С Новым годом!" : "");
// Отсчёт: до 31 декабря — днями, в последний день — часами, минутами, под конец и секундами
function nyLeft() {
  const n = new Date(), ny = new Date(n.getFullYear() + 1, 0, 1);
  if (n.getDate() < 31) { const d = Math.round((ny - new Date(n.getFullYear(), 11, n.getDate())) / 86400000); return "До Нового года " + d + " " + plural(d, "день", "дня", "дней"); }
  const s = Math.max(0, Math.ceil((ny - n) / 1000)), h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60);
  return "До Нового года " + (h ? h + " ч " + m + " мин" : m ? m + " мин " + (s % 60) + " с" : s + " с");
}
// Салют на весь экран: шесть секунд, нажатий не ловит; анимация выключена — не запускается
function salute() {
  if (RMO() || document.hidden || $("#fwk")) return;
  const c = document.createElement("canvas"), x = c.getContext("2d"); if (!x) return;
  c.id = "fwk"; c.setAttribute("aria-hidden", "true"); c.width = innerWidth; c.height = innerHeight; document.body.appendChild(c);
  const P = [], C = ["#f43f5e", "#facc15", "#22c55e", "#3b82f6", "#a855f7", "#f97316"], t0 = performance.now(); let nx = 0, lt = t0;
  const step = (t) => {
    const T = t - t0, dt = Math.min(0.05, (t - lt) / 1000); lt = t;
    if (T >= nx && T < 4600) { nx = T + 330; const X = c.width * (0.15 + Math.random() * 0.7), Y = c.height * (0.14 + Math.random() * 0.36), k = C[Math.floor(Math.random() * C.length)]; for (let i = 0; i < 46; i++) { const a = (i / 46) * Math.PI * 2, v = 90 + Math.random() * 190; P.push({ x: X, y: Y, a: Math.cos(a) * v, b: Math.sin(a) * v, l: 1.5, k }); } }
    x.clearRect(0, 0, c.width, c.height);
    for (let i = P.length - 1; i >= 0; i--) { const p = P[i]; p.l -= dt; if (p.l <= 0) { P.splice(i, 1); continue; } p.x += p.a * dt; p.y += p.b * dt; p.b += 90 * dt; p.a *= 0.985; x.globalAlpha = Math.min(1, p.l); x.fillStyle = p.k; x.beginPath(); x.arc(p.x, p.y, 2.6, 0, 7); x.fill(); }
    if (T < 6400) requestAnimationFrame(step); else c.remove();
  };
  requestAnimationFrame(step);
}
// Раз в секунду: отсчёт на карточке; наступил год (или его первое открытие 1 января) — салют, один раз
let NYP = "", SALN = false;
setInterval(() => {
  const f = festNY(), el = $("#nycd"), tr = document.querySelector(".xtr");
  // Новый день — новая игрушка, наступил год — звезда: ёлка меняется и на открытой странице
  if (f && tr && tr.dataset.k !== treeKey()) tr.outerHTML = xtree();
  if (f === "pre" && el && el.dataset.f === "pre") { const t = nyLeft(); if (el.dataset.t !== t) { el.dataset.t = t; el.textContent = t; } }
  if (f === "new" && ME && ME.role !== "none") {
    if (el && el.dataset.f === "pre") { el.dataset.f = "new"; el.textContent = "С Новым годом!"; }
    const y = String(new Date().getFullYear());
    if (!document.hidden && (NYP === "pre" || SALN || new Date().getDate() === 1) && sget(LS, "jsm_fwk") !== y) { SALN = false; sset(LS, "jsm_fwk", y); salute(); }
  }
  if (NYP === "pre" && f === "new" && document.hidden) SALN = true;
  if (NYP !== f && NYP) applyPrefs();
  NYP = f;
}, 1000);
// Система сменила тему — цвета темы пересчитываем
if (window.matchMedia) { const q = matchMedia("(prefers-color-scheme: dark)"); if (q.addEventListener) q.addEventListener("change", () => applyPrefs()); }
// Настройки в «Виде»
function skinHtml() {
  const dk = isDark(), sw = (s) => { const v = s ? (dk ? s.d : s.l || s.d) : dk ? ["#0f1117", "#171a23"] : ["#f4f5fa", "#ffffff"], a = ACC[(s && s.acc) || "violet"]; return '<i class="skp" style="background:' + v[0] + '"><u style="background:' + v[1] + '"></u><u style="background:' + v[1] + '"></u><s style="background:linear-gradient(90deg,' + a[0] + "," + a[1] + ')"></s></i>'; };
  return '<div class="lbl">Готовая тема</div><div class="skins">' + [["", "Обычная", null]].concat(Object.keys(SKIN).filter((k) => k !== "ny" || festNY()).map((k) => [k, SKIN[k].n, SKIN[k]])).map((x) => '<button type="button" class="' + (effSkin() === x[0] ? "on" : "") + '" data-skn="' + x[0] + '" aria-pressed="' + (effSkin() === x[0]) + '">' + sw(x[2]) + "<span>" + x[1] + "</span></button>").join("") + "</div>";
}
const segPref = (l, k, cur, L) => '<div class="lbl">' + l + '</div><div class="seg fit">' + L.map((x) => '<button type="button" class="' + (cur === x[0] ? "on" : "") + '" data-lkp="' + k + '" data-v="' + x[0] + '">' + x[1] + "</button>").join("") + "</div>";
const bgHtml = () => '<div class="lbl">Фон</div><div class="skins bgs">' + Object.keys(BGN).filter((k) => k !== "own" && (k !== "winter" || festNY())).map((k) => '<button type="button" class="' + (effBg() === k ? "on" : "") + '" data-lkp="bg" data-v="' + k + '" aria-pressed="' + (effBg() === k) + '"><i class="skp bgp b-' + (k || "calm") + '">' + (k === "blobs" ? "<em></em><em></em><em></em>" : k === "hills" ? HILLS : k === "winter" ? wforest() : "") + "</i><span>" + BGN[k] + "</span></button>").join("") + bgOwnTile() + "</div>" + bgOwnOpts();
function skinBind(M, set) {
  bgOwnBind(M, set);
  M.querySelectorAll("[data-skn]").forEach((b) => (b.onclick = () => {
    const k = b.dataset.skn, s = SKIN[k];
    if (k === "ny" && PREF.skin !== "ny") { PREF.skin0 = PREF.skin || ""; PREF.acc0 = PREF.acc; }
    if (PREF.skin === "ny" && k !== "ny") { if (PREF.acc === "xmas") PREF.acc = PREF.acc0 || "violet"; PREF.skin = PREF.skin0 || ""; }
    const was = SKIN[PREF.skin];
    // Тема приносит свой цвет; с «Обычной» он возвращается, если его не меняли
    if (s && s.acc) PREF.acc = s.acc; else if (!s && was && PREF.acc === was.acc) PREF.acc = "violet";
    if (k === "oled") PREF.theme = "dark";
    set("skin", k);
  }));
  M.querySelectorAll("[data-lkp]").forEach((b) => (b.onclick = () => { if (b.dataset.v === "winter" && PREF.bg !== "winter") PREF.bg0 = PREF.bg || ""; set(b.dataset.lkp, b.dataset.v); }));
}
