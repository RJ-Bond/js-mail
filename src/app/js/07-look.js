// ---------- Готовые темы, фон, время суток на карточке и праздничное оформление
// Тема целиком: фон, карточки, рамки и свой цвет кнопок; l — светлая, d — тёмная
const SKIN = {
  ocean: { n: "Океан", acc: "blue", l: ["#e8f3fa", "#ffffff", "rgba(8,60,90,.1)", "#4d6577"], d: ["#0a1720", "#10222e", "rgba(140,200,230,.1)", "#8fa9ba"] },
  forest: { n: "Лес", acc: "green", l: ["#ebf4ec", "#ffffff", "rgba(16,64,36,.1)", "#51675a"], d: ["#0c1610", "#142219", "rgba(150,220,175,.1)", "#93ab9c"] },
  sunset: { n: "Закат", acc: "orange", l: ["#fdf0e8", "#fffdfb", "rgba(110,45,20,.1)", "#775d52"], d: ["#1a1013", "#27191d", "rgba(255,190,170,.1)", "#b8a0a0"] },
  graphite: { n: "Графит", acc: "graphite", l: ["#e9ebee", "#ffffff", "rgba(20,24,32,.11)", "#566070"], d: ["#131416", "#1d1f22", "rgba(255,255,255,.09)", "#9ea4ac"] },
  oled: { n: "Чёрная", d: ["#000000", "#0b0b0e", "rgba(255,255,255,.13)", "#9a9ca6"] },
};
// Цвет надписей и кнопок: [светлая тема, надпись в тёмной, кнопка в тёмной] — белый текст на кнопке и сама надпись читаются
const ACCX = { blue: ["#2563eb", "#60a5fa", "#2563eb"], teal: ["#0f766e", "#2dd4bf", "#0f766e"], green: ["#047857", "#34d399", "#047857"], amber: ["#b45309", "#fbbf24", "#b45309"],
  orange: ["#c2410c", "#fb923c", "#c2410c"], red: ["#be123c", "#fb7185", "#be123c"], pink: ["#be185d", "#f472b6", "#be185d"], indigo: ["#4338ca", "#a5b4fc", "#4338ca"], graphite: ["#334155", "#94a3b8", "#475569"] };
const BGN = { "": "Спокойный", blobs: "Цветные пятна", hills: "Горы", stars: "Ночное небо", env: "Конверты" };
function applySkin(dk) {
  const r = document.documentElement, s = SKIN[PREF.skin], v = s && (dk ? s.d : s.l || null);
  r.dataset.tone = dk ? "dark" : "light";
  for (const k of ["--bg", "--card", "--line", "--mute", "--glass"]) r.style.removeProperty(k);
  if (v) {
    r.dataset.skin = PREF.skin;
    r.style.setProperty("--bg", v[0]); r.style.setProperty("--card", v[1]); r.style.setProperty("--line", v[2]); r.style.setProperty("--mute", v[3]); r.style.setProperty("--glass", rgba(v[0], 0.8));
  } else delete r.dataset.skin;
  applyBg();
}
// Горы: три гряды, дальняя светлее
const HILLS = '<svg viewBox="0 0 1200 300" preserveAspectRatio="none" aria-hidden="true"><path opacity=".35" d="M0 170L130 90l110 70L400 40l170 130 120-70 170 80 140-110 200 120v110H0z"/><path opacity=".5" d="M0 220l170-90 150 80 190-110 160 110 180-80 150 70 200-90v190H0z"/><path opacity=".8" d="M0 260c160-60 280-50 420-10s260 20 400-20 260-20 380 20v50H0z"/></svg>';
// Слой фона под карточками; нажатий не ловит
function applyBg() {
  if (!document.body) return;
  const k = BGN[PREF.bg] && PREF.bg ? PREF.bg : "", r = document.documentElement;
  if (k) r.dataset.bg = k; else delete r.dataset.bg;
  let el = $("#bgd");
  if (!k) { if (el) el.remove(); } else {
    if (!el) { el = document.createElement("div"); el.id = "bgd"; el.setAttribute("aria-hidden", "true"); document.body.prepend(el); }
    if (el.dataset.k !== k) {
      el.dataset.k = k; el.className = "bgd b-" + k;
      el.innerHTML = k === "blobs" ? "<i></i><i></i><i></i>" : k === "hills" ? HILLS : k === "stars" ? "<i></i><b></b>" : "";
    }
  }
  // Снег — под Новый год
  let sn = $("#snow");
  if (festNY()) {
    if (!sn) {
      sn = document.createElement("div"); sn.id = "snow"; sn.setAttribute("aria-hidden", "true");
      sn.innerHTML = Array.from({ length: wide() ? 36 : 20 }, (_, i) => { const q = (a, m) => (i * a) % m; return '<i style="left:' + q(37, 100) + "%;width:" + (4 + q(7, 5)) + "px;--t:" + q(61, 100) + "vh;--d:" + (14 + q(5, 13)) + "s;--w:-" + q(11, 27) + "s;--x:" + (q(23, 60) - 30) + 'px"></i>'; }).join("");
      document.body.prepend(sn);
    }
  } else if (sn) sn.remove();
}
// Зимний режим для всех задаёт администратор (файл winter на сервере): "" — сам, с 20 декабря по 10 января; on — пока не выключат; off — нет.
// Последнее известное значение хранится на устройстве — чтобы снег не мигал при загрузке
let WINT = sget(LS, "jsm_wint") || "";
function setWint(v) { if (v === undefined) return; v = v === "on" || v === "off" ? v : ""; if (v === WINT) return; WINT = v; sset(LS, "jsm_wint", v); applyBg(); }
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
const skyNow = () => { const h = new Date().getHours(); return PREF.sky === "0" ? "" : h >= 5 && h < 12 ? "dawn" : h >= 12 && h < 17 ? "day" : h >= 17 && h < 22 ? "eve" : "night"; };
const CLOUD = '<svg class="cld" viewBox="0 0 64 28"><path d="M14 28a11 11 0 0 1 1-22 15 15 0 0 1 27-1 12 12 0 0 1 8 23z"/></svg>';
function skyHtml(k, bd) {
  return (k ? '<span class="sky sk-' + k + '" aria-hidden="true">' + (k === "night" ? '<i class="sts"></i>' : "") + '<i class="orb"></i>' + (k === "day" || k === "dawn" ? CLOUD + CLOUD : "") +
    (k === "day" ? "" : '<svg class="hl1" viewBox="0 0 400 60" preserveAspectRatio="none"><path opacity=".5" d="M0 38L60 14l50 24 70-32 80 34 60-22 80 26v18H0z"/><path d="M0 50c70-22 130-16 200-4s130 4 200-10v24H0z"/></svg>') + "</span>" : "") +
    (bd ? '<span class="cftb" aria-hidden="true">' + Array.from({ length: 18 }, (_, i) => '<i style="left:' + ((i * 53) % 100) + "%;top:" + ((i * 29) % 90) + "%;--r:" + ((i * 47) % 180) + "deg;--w:-" + ((i * 7) % 5) + "s;background:" + ["#fde047", "#f9a8d4", "#86efac", "#93c5fd", "#fdba74"][i % 5] + '"></i>').join("") + "</span>" : "") +
    (festNY() ? '<i class="grl" aria-hidden="true"></i>' : "");
}
// Поздравление под приветствием
const festLine = (bd) => (bd ? "Поздравляем! Пусть сегодня приходят только хорошие письма" : { pre: "С наступающим Новым годом!", new: "С Новым годом!" }[festNY()] || "");
// Система сменила тему — цвета темы пересчитываем
if (window.matchMedia) { const q = matchMedia("(prefers-color-scheme: dark)"); if (q.addEventListener) q.addEventListener("change", () => applyPrefs()); }
// Настройки в «Виде»
function skinHtml() {
  const dk = isDark(), sw = (s) => { const v = s ? (dk ? s.d : s.l || s.d) : dk ? ["#0f1117", "#171a23"] : ["#f4f5fa", "#ffffff"], a = ACC[(s && s.acc) || "violet"]; return '<i class="skp" style="background:' + v[0] + '"><u style="background:' + v[1] + '"></u><u style="background:' + v[1] + '"></u><s style="background:linear-gradient(90deg,' + a[0] + "," + a[1] + ')"></s></i>'; };
  return '<div class="lbl">Готовая тема</div><div class="skins">' + [["", "Обычная", null]].concat(Object.keys(SKIN).map((k) => [k, SKIN[k].n, SKIN[k]])).map((x) => '<button type="button" class="' + ((PREF.skin || "") === x[0] ? "on" : "") + '" data-skn="' + x[0] + '" aria-pressed="' + ((PREF.skin || "") === x[0]) + '">' + sw(x[2]) + "<span>" + x[1] + "</span></button>").join("") + "</div>";
}
const segPref = (l, k, cur, L) => '<div class="lbl">' + l + '</div><div class="seg fit">' + L.map((x) => '<button type="button" class="' + (cur === x[0] ? "on" : "") + '" data-lkp="' + k + '" data-v="' + x[0] + '">' + x[1] + "</button>").join("") + "</div>";
const bgHtml = () => '<div class="lbl">Фон</div><div class="skins bgs">' + Object.keys(BGN).map((k) => '<button type="button" class="' + ((PREF.bg || "") === k ? "on" : "") + '" data-lkp="bg" data-v="' + k + '" aria-pressed="' + ((PREF.bg || "") === k) + '"><i class="skp bgp b-' + (k || "calm") + '">' + (k === "blobs" ? "<em></em><em></em><em></em>" : k === "hills" ? HILLS : "") + "</i><span>" + BGN[k] + "</span></button>").join("") + "</div>";
function skinBind(M, set) {
  M.querySelectorAll("[data-skn]").forEach((b) => (b.onclick = () => {
    const k = b.dataset.skn, s = SKIN[k], was = SKIN[PREF.skin];
    // Тема приносит свой цвет; с «Обычной» он возвращается, если его не меняли
    if (s && s.acc) PREF.acc = s.acc; else if (!s && was && PREF.acc === was.acc) PREF.acc = "violet";
    if (k === "oled") PREF.theme = "dark";
    set("skin", k);
  }));
  M.querySelectorAll("[data-lkp]").forEach((b) => (b.onclick = () => set(b.dataset.lkp, b.dataset.v)));
}
