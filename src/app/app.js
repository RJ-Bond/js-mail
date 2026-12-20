// Свой код — в своей области: скрипт MAX объявляет глобальные e, d, f
(() => {
"use strict";
const W = window.WebApp || null;
const $ = (s) => document.querySelector(s);
const e = (s) => String(s == null ? "" : s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
// Ошибка скрипта — на экран, а не вечная «Загрузка…»
window.addEventListener("error", (ev) => { unsplash(); const m = $("#main"); if (m && /Загрузка/.test(m.textContent)) m.innerHTML = '<div class="card center">Ошибка в панели: ' + e(ev.message) + '<div class="btns" style="justify-content:center"><button onclick="location.reload()">Повторить</button></div></div>'; });
function unsplash() { const s = $("#splash"); if (!s) return; s.classList.add("out"); setTimeout(() => s.remove(), 400); }
const wide = () => !!(window.matchMedia && window.matchMedia("(min-width: 900px)").matches);
// Внутри MAX хранилище браузера может быть запрещено — тогда просто не запоминаем
const store = (kind) => { try { const s = window[kind]; s.getItem("x"); return s; } catch (x) { return null; } };
const SS = store("sessionStorage"), LS = store("localStorage");
const sget = (st, k) => { try { return (st && st.getItem(k)) || ""; } catch (x) { return ""; } };
const sset = (st, k, v) => { try { if (st) { if (v) st.setItem(k, v); else st.removeItem(k); } } catch (x) { /* запрещено */ } };
const API = "/js-mail-app/api";
let SID = sget(SS, "jsm_sid"), ME = null, TAB = "", PLAT = "";
const hp = new URLSearchParams(location.hash.slice(1));
let TOKEN = hp.get("t") || "";
// В обычном браузере — сохранённый вход с сайта (30 дней)
const INMAX = () => !!(W && W.initData);
if (!SID && !TOKEN && !INMAX()) SID = sget(LS, "jsm_wsid");
if (location.hash) try { history.replaceState(null, "", location.pathname); } catch (x) { /* внутри MAX */ }

// Просмотр «как пользователь»: администратор видит экраны пользователя, но ничего не меняет
let PREVIEW = null;
const PV_RO = ["myquotareq", "mypass", "myapp", "myfwd", "myvac", "mywatch", "mysig", "profile", "mymail", "mymails", "mymailact", "myclean", "myappdel", "mynotme", "myask", "mychat", "myonb", "mywprefs", "myqr", "regdo", "reglink", "reglinkchk", "mysend", "myatt", "myfolder", "mylogoutall", "mywelcome", "mycontacts", "mysched", "myschedx", "myimport", "myprofset", "myname", "myrec"];
const myBox = () => (PREVIEW ? PREVIEW.a : ME.box);
// Готовые ответы: общий стартовый запрос, предзагрузка, последние данные с прошлого раза
const PRE = new Map();
const preKey = (a, x) => a + " " + JSON.stringify(x || {});
const preHas = (k) => !!(PRE.get(k) && !PRE.get(k).old && Date.now() < PRE.get(k).t);
function prePut(a, x, p, ttl) { const k = preKey(a, x); PRE.set(k, { t: Date.now() + (ttl || 30000), p }); p.catch(() => { if (PRE.get(k) && PRE.get(k).p === p) PRE.delete(k); }); }
// Несколько читающих запросов одним; старый сервер без «multi» — каждый отдельно, как обычно
function preMulti(list, quiet) {
  const ds = list.map((x) => { let ok, no; const p = new Promise((a, b) => { ok = a; no = b; }); if (!quiet) prePut(x[0], x[1], p); else p.catch(() => {}); return { ok, no, p }; });
  call0("multi", { list: list.map((x) => ({ action: x[0], args: x[1] || {} })) }).then((r) => {
    ds.forEach((d, i) => { const o = (r.res || [])[i]; if (o && !o.error) d.ok(o); else d.no(new Error((o && o.error) || "нет ответа")); });
  }).catch((x) => ds.forEach((d) => d.no(x)));
  return ds.map((d) => d.p.then((o) => { BC.put(list[ds.indexOf(d)][0], list[ds.indexOf(d)][1], o); return o; }));
}
// Последние «Мой ящик», папки и первая страница писем: показываем сразу, свежие — следом.
// Запомненный вход и MAX — до 2 суток на устройстве, иначе только до закрытия вкладки
const BC = {
  st: () => (INMAX() || sget(LS, "jsm_wsid") ? LS : SS),
  who: () => { try { return SID.startsWith("w.") ? "s:" + SID.slice(0, 24) : W && W.initDataUnsafe && W.initDataUnsafe.user ? "u:" + W.initDataUnsafe.user.id : ""; } catch (x) { return ""; } },
  keep: ["me", "my", "my_more", "myfolders", "mymails", "dash"],
  get() { try { const o = JSON.parse(sget(BC.st(), "jsm_boot") || "null"); return o && o.w && o.w === BC.who() && Date.now() - o.at < 172800000 ? o : null; } catch (x) { return null; } },
  put(a, x, r) {
    if (PREVIEW || !BC.keep.includes(a) || (x && x.pos) || (a === "mymails" && x && x.q)) return;
    const w = BC.who(); if (!w) return;
    let o = BC.get() || { w, d: {} };
    o.w = w; o.at = Date.now(); o.d[preKey(a, x)] = r;
    if (a === "mymails") Object.keys(o.d).filter((k) => k.startsWith("mymails ") && k !== preKey(a, x)).forEach((k) => delete o.d[k]);
    try { const t = JSON.stringify(o); if (t.length < 400000) sset(BC.st(), "jsm_boot", t); } catch (y) { /* место кончилось */ }
  },
  clear() { sset(LS, "jsm_boot", ""); sset(SS, "jsm_boot", ""); },
};
async function call(action, args) {
  if (!PREVIEW) {
    const k = preKey(action, args), h = PRE.get(k);
    if (h) { PRE.delete(k); if (Date.now() < h.t) return h.p.catch(() => call(action, args)); }
  }
  if (PREVIEW && PV_RO.includes(action)) throw new Error(["mymail", "mymails", "mymailact"].includes(action) ? "Это просмотр: письма пользователя не открываются — это его переписка" : "Это просмотр — здесь кнопки только показывают, как всё устроено у пользователя");
  const bs = busyOn(action, args || {});
  try { const r = await call0(action, args); BC.put(action, args, r); return r; } finally { busyOff(bs); }
}
async function call0(action, args) {
  const q = { action, args: args || {} };
  if (SID) q.sid = SID; else if (W && W.initData) q.initData = W.initData; else if (TOKEN) { q.token = TOKEN; TOKEN = ""; }
  let r, o;
  const ac = typeof AbortController === "function" ? new AbortController() : null;
  const tm = setTimeout(() => { if (ac) ac.abort(); }, 70000);
  try { r = await fetch(API, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(q), signal: ac ? ac.signal : undefined }); o = await r.json(); }
  catch (x) { throw new Error(x && x.name === "AbortError" ? "Сервер не ответил за минуту. На сервере: sudo js-mail web status" : "Нет связи с сервером"); }
  finally { clearTimeout(tm); }
  if (r.status === 401) {
    BC.clear();
    if (SID && SID.startsWith("w.")) sset(LS, "jsm_wsid", "");
    if (SID) { SID = ""; sset(SS, "jsm_sid", ""); if (W && W.initData) return call(action, args); }
    throw new Error("auth");
  }
  if (o.sid) { SID = o.sid; sset(SS, "jsm_sid", SID); if (SID.startsWith("w.")) sset(LS, "jsm_wsid", SID); }
  if (o.error) throw new Error(o.error);
  return o;
}
// Возможности MAX (вне MAX — тихо ничего не делают)
const hap = (kind, v) => { try { const H = W && W.HapticFeedback; if (!H) return; const r = kind === "n" ? H.notificationOccurred(v) : kind === "s" ? H.selectionChanged() : H.impactOccurred(v || "light"); if (r && r.catch) r.catch(() => {}); } catch (x) { /* нет вибро */ } };
const BACK = [];
let FIRST = "";
function syncBack() {
  try { if (!W || !W.BackButton) return; if (BACK.length || (TAB && TAB !== FIRST)) W.BackButton.show(); else W.BackButton.hide(); } catch (x) { /* старый MAX */ }
}
let LASTY = 0;
window.addEventListener("scroll", () => {
  const y = window.scrollY, h = $("#hd"), lt = $("#lt");
  if (h) h.classList.toggle("sc", y > 44);
  if (lt) { const k = Math.min(Math.max(y, 0), 64) / 64; lt.style.transform = "scale(" + (1 - k * 0.2).toFixed(3) + ")"; lt.style.opacity = (1 - k * 0.9).toFixed(2); }
  if (y > LASTY + 8 && y > 140) document.body.classList.add("tdn");
  else if (y < LASTY - 8 || y < 60) document.body.classList.remove("tdn");
  if (Math.abs(y - LASTY) > 8) LASTY = y;
}, { passive: true });
function onBack() { if (BACK.length) BACK[BACK.length - 1](); else if (TAB !== FIRST) go(FIRST); }
try { if (W && W.BackButton) W.BackButton.onClick(onBack); } catch (x) { /* старый MAX */ }
document.addEventListener("keydown", (ev) => { if (ev.key === "Escape" && BACK.length) BACK[BACK.length - 1](); });
// Нажатие любой кнопки — лёгкий отклик; внешние ссылки — во внешнем браузере
document.addEventListener("click", (ev) => {
  const b = ev.target.closest("button"); if (b && !b.disabled) hap("i", "light");
  const a = ev.target.closest('a[target="_blank"]');
  if (a && W && W.openLink) { ev.preventDefault(); try { W.openLink(a.href); } catch (x) { location.href = a.href; } }
}, true);
function toast(t, bad, undo) {
  hap("n", bad ? "error" : "success");
  document.querySelectorAll(".toast").forEach((x) => x.remove());
  const d = document.createElement("div"); d.className = "toast" + (bad ? " bad" : "") + (undo ? " hasu" : "");
  d.innerHTML = '<span class="tic2">' + ic(bad ? "x" : "check") + "</span><span></span>" + (undo ? '<button class="tu">Отменить</button>' : "");
  d.children[1].textContent = t;
  document.body.appendChild(d);
  const out = () => { d.classList.add("out"); setTimeout(() => d.remove(), 250); };
  const tm = setTimeout(out, undo ? 5000 : 2600);
  if (undo) d.querySelector(".tu").onclick = async () => {
    clearTimeout(tm); out();
    try { await undo(); hap("s"); toast("Отменено"); } catch (x) { fail(x); }
  };
}
const fail = (x) => toast(x && x.message ? x.message : String(x), true);
function sheet(html) {
  const m = document.createElement("div"); m.className = "modal";
  m.innerHTML = '<div class="sheet">' + html + '<div class="btns"><button class="sec" data-close>Закрыть</button></div></div>';
  const close = () => { m.remove(); const i = BACK.indexOf(close); if (i >= 0) BACK.splice(i, 1); syncBack(); };
  m.close = close;
  m.addEventListener("click", (ev) => { if (ev.target === m || ev.target.hasAttribute("data-close")) close(); });
  document.body.appendChild(m); BACK.push(close); syncBack();
  sheetSwipe(m, close);
  return m;
}
// Подтверждение в стиле приложения вместо системного confirm(): Promise<boolean>.
// Заголовок — первая фраза до «?», остальное — пояснение; кнопка называется глаголом из вопроса.
const ASKV = { "Удалить": 1, "Запретить": 1, "Отклонить": 1, "Отвязать": 1, "Очистить": 1, "Выйти": 1, "Убрать": 1, "Перенести": 1, "Отменить": 1, "Выключить": 1,
  "Задать": 0, "Сменить": 0, "Разослать": 0, "Заменить": 0, "Открыть": 0, "Разрешить": 0, "Отправить": 0, "Запланировать": 0, "Обновить": 0, "Перезагрузить": 1, "Откатить": 1, "Сделать": 0 };
function ask(msg, o) {
  o = o || {};
  const t = String(msg || "");
  const q = t.indexOf("?");
  const head = q >= 0 && q < 160 ? t.slice(0, q + 1) : t, rest = q >= 0 && q < 160 ? t.slice(q + 1).trim() : "";
  const verb = (head.match(/^[А-ЯЁ][а-яё]+/) || [""])[0];
  const danger = o.danger !== undefined ? o.danger : ASKV[verb] === 1;
  const ok = o.ok || (verb === "Задать" && /пароль/i.test(head) ? "Сменить пароль" : verb in ASKV ? verb : "Да");
  const ico = danger ? (verb === "Выйти" ? "logout" : /Удалить|Очистить|Убрать/.test(verb) ? "trash" : "ban") : /пароль/i.test(head) ? "key" : "check";
  return new Promise((res) => {
    const m = document.createElement("div"); m.className = "modal askm";
    m.innerHTML = '<div class="sheet ask' + (danger ? " dng" : "") + '" role="alertdialog" aria-modal="true"><span class="aski">' + ic(ico) + "</span><h3>" + e(head) + "</h3>" +
      (rest ? '<p class="muted">' + e(rest).replace(/\n/g, "<br>") + "</p>" : "") +
      '<div class="btns"><button class="sec" data-a="0">Отмена</button><button data-a="1"' + (danger ? ' class="dng"' : "") + ">" + e(ok) + "</button></div></div>";
    let done = false;
    const fin = (v) => { if (done) return; done = true; document.removeEventListener("keydown", kd, true); m.classList.add("out"); setTimeout(() => m.remove(), 160);
      const i = BACK.indexOf(cl); if (i >= 0) BACK.splice(i, 1); syncBack(); if (v) hap("i", "light"); res(v); };
    const cl = () => fin(false);
    const kd = (ev) => { if (ev.key === "Escape") { ev.preventDefault(); fin(false); } else if (ev.key === "Enter") { ev.preventDefault(); fin(true); } };
    m.addEventListener("click", (ev) => { if (ev.target === m) fin(false); const b = ev.target.closest("[data-a]"); if (b) fin(b.dataset.a === "1"); });
    document.addEventListener("keydown", kd, true);
    document.body.appendChild(m); BACK.push(cl); syncBack();
    setTimeout(() => { const b = m.querySelector('[data-a="1"]'); if (b) b.focus(); }, 30);
  });
}
// Ввод строки в стиле приложения вместо системного prompt(): Promise<string|null>
function askText(title, hint, val, ok) {
  return new Promise((res) => {
    const m = document.createElement("div"); m.className = "modal askm";
    m.innerHTML = '<div class="sheet ask" role="dialog" aria-modal="true"><span class="aski">' + ic("link") + "</span><h3>" + e(title) + "</h3>" + (hint ? '<p class="muted">' + e(hint) + "</p>" : "") +
      '<input class="askin" type="text" autocomplete="off" autocapitalize="off" spellcheck="false" value="' + e(val || "") + '">' +
      '<div class="btns"><button class="sec" data-a="0">Отмена</button><button data-a="1">' + e(ok || "Готово") + "</button></div></div>";
    const inp = m.querySelector("input");
    let done = false;
    const fin = (v) => { if (done) return; done = true; m.classList.add("out"); setTimeout(() => m.remove(), 160);
      const i = BACK.indexOf(cl); if (i >= 0) BACK.splice(i, 1); syncBack(); res(v); };
    const cl = () => fin(null);
    m.addEventListener("click", (ev) => { if (ev.target === m) fin(null); const b = ev.target.closest("[data-a]"); if (b) fin(b.dataset.a === "1" ? inp.value : null); });
    inp.addEventListener("keydown", (ev) => { if (ev.key === "Enter") { ev.preventDefault(); fin(inp.value); } else if (ev.key === "Escape") { ev.preventDefault(); fin(null); } });
    document.body.appendChild(m); BACK.push(cl); syncBack();
    setTimeout(() => { inp.focus(); inp.setSelectionRange(inp.value.length, inp.value.length); }, 30);
  });
}
// Шторка уезжает вниз за пальцем: тянуть можно за верх или когда содержимое прокручено к началу
function sheetSwipe(m, close) {
  const sh = m.querySelector(".sheet");
  if (!sh || !("ontouchstart" in window) || wide()) return;
  let y0 = 0, dy = 0, t0 = 0, on = false;
  sh.addEventListener("touchstart", (ev) => {
    const t = ev.target;
    if (ev.touches.length !== 1 || (t.closest && t.closest("input,textarea,select,.seg,.nwem"))) return;
    const top = ev.touches[0].clientY - sh.getBoundingClientRect().top < 56;
    if (sh.scrollTop > 0 && !top) return;
    y0 = ev.touches[0].clientY; dy = 0; t0 = Date.now(); on = true;
  }, { passive: true });
  sh.addEventListener("touchmove", (ev) => {
    if (!on) return;
    dy = ev.touches[0].clientY - y0;
    if (dy <= 0) { sh.style.transform = ""; return; }
    if (ev.cancelable) ev.preventDefault();
    sh.style.transition = "none"; sh.style.transform = "translateY(" + dy + "px)";
    m.style.background = "rgba(8,10,20," + Math.max(0, 0.42 - dy / 900).toFixed(3) + ")";
  }, { passive: false });
  sh.addEventListener("touchend", () => {
    if (!on) return; on = false;
    const fast = dy > 40 && dy / Math.max(1, Date.now() - t0) > 0.6;
    sh.style.transition = "transform .25s cubic-bezier(.2,.8,.2,1)";
    if (dy > 110 || fast) { sh.style.transform = "translateY(110%)"; m.style.transition = "opacity .25s"; m.style.opacity = "0"; hap("i", "light"); setTimeout(close, 230); }
    else { sh.style.transform = ""; m.style.background = ""; }
  });
}
// Экранная клавиатура: шторка поднимается над ней, поле ввода — в зоне видимости
if (window.visualViewport) {
  const vv = window.visualViewport;
  const kb = () => {
    const h = Math.max(0, window.innerHeight - vv.height - vv.offsetTop);
    document.documentElement.style.setProperty("--kb", (h > 80 ? h : 0) + "px");
    const a = document.activeElement;
    if (h > 80 && a && /INPUT|TEXTAREA|SELECT/.test(a.tagName) && a.closest(".sheet,.page")) setTimeout(() => a.scrollIntoView({ block: "center", behavior: "smooth" }), 60);
  };
  vv.addEventListener("resize", kb);
}
async function copyText(t, ok) {
  try { await navigator.clipboard.writeText(t); toast(ok || "Скопировано"); } catch (x) { toast("Выделите и скопируйте вручную", true); }
}
function share(text, link) {
  try { if (W && W.shareMaxContent) { W.shareMaxContent({ text: text, link: link }); return; } } catch (x) { /* ниже — запасные пути */ }
  try { if (W && W.shareContent) { W.shareContent({ text: text, link: link }); return; } } catch (x) { /* ниже */ }
  if (navigator.share) { navigator.share(link ? { text: text, url: link } : { text: text }).catch(() => {}); return; }
  copyText(link || text, link ? "Ссылка скопирована" : "Скопировано");
}
function secretSheet(title, login, pass, note) {
  const m = sheet("<h3>" + e(title) + "</h3>" + (login ? '<div class="muted">Логин</div><div class="secret">' + e(login) + "</div>" : "") +
    '<div class="muted">Пароль</div><div class="secret" id="sp">' + e(pass) + '</div><div class="btns"><button id="cp">Скопировать пароль</button></div>' +
    '<p class="muted">' + e(note || "Он показывается один раз. Сохраните его в надёжном месте.") + "</p>");
  m.querySelector("#cp").onclick = () => copyText(pass);
}
function openLink(u) { try { if (W && W.openLink) { W.openLink(u); return; } } catch (x) { /* вне MAX */ } location.href = u; }
const fmtB = (b) => { b = Number(b) || 0; const u = ["Б", "КБ", "МБ", "ГБ", "ТБ"]; let i = 0; while (b >= 1024 && i < 4) { b /= 1024; i++; } return (i ? String(+b.toFixed(b < 10 ? 1 : 0)) : b) + " " + u[i]; };
const pct = (u, q) => (q > 0 ? Math.min(100, Math.round((u * 100) / q)) : 0);
const barCls = (p) => (p >= 95 ? "bad" : p >= 80 ? "warn" : "");
// Новости. Разметка как в боте: **жирный**, __курсив__, ~~зачёркнутый~~, `код`, [текст](https://…), «- » — пункт списка
function nmd(t) {
  return e(t).replace(/\[([^\]\n]+)\]\((https:\/\/[^)\s"]+)\)/g, '<a href="$2" target="_blank" rel="noopener">$1</a>')
    .replace(/(^|[\s(])(https:\/\/[^\s<]+[^\s<.,;:!?)])/g, '$1<a href="$2" target="_blank" rel="noopener">$2</a>')
    .replace(/\*\*([^*\n]+)\*\*/g, "<b>$1</b>").replace(/__([^_\n]+)__/g, "<i>$1</i>").replace(/~~([^~\n]+)~~/g, "<s>$1</s>").replace(/`([^`\n]+)`/g, "<code>$1</code>")
    .replace(/^[-*] /gm, "• ");
}
// Ссылки в новостях — через MAX, чтобы открывались и внутри мини-приложения
document.addEventListener("click", (ev) => { const a = ev.target.closest && ev.target.closest(".nwb a, .mxm a"); if (a) { ev.preventDefault(); openLink(a.href); } });
function newsItem(n, full) {
  return '<div class="nwi"><b>' + e(n.t) + '</b><div class="muted">' + fmtD(n.ts) + (n.ed ? " · изменено" : "") + "</div><div class=\"nwb" + (full ? "" : " clamp") + '">' + nmd(n.b) + "</div></div>";
}
async function newsPage() {
  const m = page('<div class="card"><h2>' + ic("news") + ' Новости</h2><div id="nwl"><div class="sk" style="height:80px"></div></div></div>', "Новости");
  try {
    const r = await call("news"), l = r.news || [];
    if (l.length) sset(LS, "jm_news_seen", l[0].id);
    m.querySelector("#nwl").innerHTML = l.length ? l.map((n) => newsItem(n, true)).join("") : empty("news", "Новостей пока нет", "Здесь появятся объявления администратора.");
  } catch (x) { fail(x); }
}
// Редактор новости: панель разметки, эмодзи, шаблоны, черновик, предпросмотр «в приложении» и «в MAX»
const NWEM = ["📣", "🎉", "✅", "⚠️", "🛠", "🔒", "📮", "📱", "💡", "🗓", "⏰", "🚀", "❤️", "🙏", "👋", "🔥"];
const NWTPL = [
  ["🛠 Плановые работы", "Плановые работы", "**Когда:** 20 декабря, 23:00–23:30 (мск)\n\nПочта может быть недоступна до 30 минут. Письма не потеряются — они придут, как только всё заработает.\n\nСпасибо за терпение 🙏"],
  ["🎉 Обновление", "Новое в почте", "Мы обновили почту. Что нового:\n\n- **…** — …\n- **…** — …\n\nЗагляните в мини-приложение — всё уже там."],
  ["⚠️ Важно", "Важно: осторожно, мошенники", "Мы **никогда** не просим пароль от почты в письмах и сообщениях.\n\nЕсли пришло такое письмо — не отвечайте и нажмите «Это спам». Сомневаетесь — напишите администратору."],
];
function newsEdit(r, n0, done) {
  const DK = "jsm_nwdraft", dr = n0 ? null : (() => { try { return JSON.parse(sget(LS, DK) || "null"); } catch (x) { return null; } })();
  const host = ((ME && ME.host) || "").replace(/\./g, "․"), wd = wide();
  const tb = [["b", "Жирный (Ctrl+B)", "<b>Ж</b>"], ["i", "Курсив (Ctrl+I)", "<i>К</i>"], ["s", "Зачёркнутый", "<s>З</s>"], ["c", "Код", "<code>{}</code>"], ["a", "Ссылка (Ctrl+K)", ic("link")], ["l", "Список", ic("list")], ["e", "Эмодзи", "🙂"]];
  const m = sheet("<h3>" + ic("news") + " " + (n0 ? "Изменить новость" : "Новость") + "</h3>" +
    (n0 ? "" : '<div class="nwtp">' + NWTPL.map((x, i) => '<button class="sec" data-tp="' + i + '">' + e(x[0]) + "</button>").join("") + "</div>") +
    '<div class="nwg"><div class="nwedc">' +
    '<div class="nwf"><input id="nwt" maxlength="120" placeholder="Заголовок" autocomplete="off"><small id="nwtc"></small></div>' +
    '<div class="nwbar">' + tb.map((x) => '<button type="button" data-md="' + x[0] + '" title="' + x[1] + '" aria-label="' + x[1] + '">' + x[2] + "</button>").join("") + '<span class="seg nwmode" id="nwmd"><button class="on" data-pm="0">Текст</button><button data-pm="1">' + ic("eye") + "Как увидят</button></span></div>" +
    '<div class="nwem" id="nwem" hidden>' + NWEM.map((x) => "<button type=\"button\" data-em=\"" + x + "\">" + x + "</button>").join("") + "</div>" +
    '<div class="nwf"><textarea id="nwb" rows="9" maxlength="3000" placeholder="Текст новости. Выделите слово и нажмите Ж, чтобы сделать его жирным."></textarea><small id="nwbc"></small></div>' +
    '<div class="muted nwhint">**жирный** · __курсив__ · ~~зачёркнутый~~ · [текст](https://…) · «- » — пункт списка</div></div>' +
    '<div class="nwpv" id="nwpv"' + (wd ? "" : " hidden") + '><div class="nwpl">' + ic("phone") + 'В приложении</div><div class="card nwc0" id="nwpa"></div>' +
    '<div class="nwpl">' + MXI("", "") + 'В MAX</div><div class="mxb"><div class="mxm" id="nwpm"></div><div class="mxk">📮 Мой ящик</div></div></div></div>' +
    tgl("nws", (n0 ? "Разослать ещё раз в MAX" : "Разослать в MAX"), r.bot ? r.users + " " + plural(r.users, "пользователь", "пользователя", "пользователей") + (n0 ? " · изменения увидят и без рассылки" : "") : "бот не подключён", !n0 && r.bot, "send") +
    '<div id="nwsl">' + tgl("nwq", "Без звука", "придёт тихо, не разбудит", false, "bell") + "</div>" +
    '<div class="btns nwbtn"><button id="nwo">' + ic(n0 ? "ok" : "send") + (n0 ? "Сохранить" : "Опубликовать") + "</button>" + (r.bot ? '<button class="sec" id="nwme">' + MXI("", "") + "Прислать себе</button>" : "") + '<button class="sec nwx" data-close>Отмена</button></div>');
  m.querySelector(".sheet").classList.add("nwed");
  const T = m.querySelector("#nwt"), B = m.querySelector("#nwb"), S = m.querySelector('[data-tg="nws"]'), Q = m.querySelector('[data-tg="nwq"]');
  if (!r.bot) S.disabled = true;
  T.value = n0 ? n0.t : dr ? dr.t || "" : ""; B.value = n0 ? n0.b : dr ? dr.b || "" : "";
  const grow = () => { B.style.height = "auto"; B.style.height = Math.min(wd ? 420 : 320, Math.max(160, B.scrollHeight + 2)) + "px"; };
  const draw = () => {
    const t = T.value.trim() || "Заголовок", b = B.value.trim() || "Текст новости";
    m.querySelector("#nwpa").innerHTML = newsItem({ t: t, b: b, ts: n0 ? n0.ts : Date.now() / 1000 }, true);
    m.querySelector("#nwpm").innerHTML = "📣 <b>" + e(t) + "</b><br><span class=\"mxr\">━━━ <i>" + e(host) + "</i> ━━━</span><br>" + nmd(b).replace(/\n/g, "<br>") + "<br><br><i>Все новости — в мини-приложении, «Мой ящик».</i>";
    m.querySelector("#nwtc").textContent = T.value.length + "/120"; m.querySelector("#nwbc").textContent = B.value.length + "/3000";
    m.querySelector("#nwbc").classList.toggle("warn", B.value.length > 2700);
    m.querySelector("#nwsl").hidden = !S.checked;
    if (!n0) sset(LS, DK, T.value || B.value ? JSON.stringify({ t: T.value, b: B.value }) : "");
  };
  // Обернуть выделение разметкой; без выделения — вставить заготовку и выделить слово внутри
  const wrap = (l, r2, ph) => {
    const a = B.selectionStart, z = B.selectionEnd, sel = B.value.slice(a, z) || ph;
    B.setRangeText(l + sel + r2, a, z, "end");
    B.setSelectionRange(a + l.length, a + l.length + sel.length); B.focus(); draw(); grow();
  };
  const md = (k) => {
    if (k === "b") wrap("**", "**", "жирный");
    else if (k === "i") wrap("__", "__", "курсив");
    else if (k === "s") wrap("~~", "~~", "текст");
    else if (k === "c") wrap("`", "`", "код");
    else if (k === "a") {
      // Выделение запоминаем: окно ввода забирает фокус у текста
      const s0 = B.selectionStart, e0 = B.selectionEnd;
      askText("Ссылка", "Куда ведёт ссылка — адрес, начинающийся с https://", "https://", "Вставить").then((u) => {
        if (!u) return;
        if (!/^https:\/\/\S+$/.test(u.trim())) return toast("Нужна ссылка, начинающаяся с https://", true);
        B.focus(); B.setSelectionRange(s0, e0);
        wrap("[", "](" + u.trim() + ")", "текст ссылки");
      });
    } else if (k === "l") {
      const a = B.value.lastIndexOf("\n", B.selectionStart - 1) + 1, z0 = B.value.indexOf("\n", B.selectionEnd), z = z0 < 0 ? B.value.length : z0;
      const blk = B.value.slice(a, z).split("\n").map((x) => (/^[-*] /.test(x) ? x.slice(2) : "- " + x)).join("\n");
      B.setRangeText(blk, a, z, "end"); B.focus(); draw(); grow();
    } else if (k === "e") m.querySelector("#nwem").hidden = !m.querySelector("#nwem").hidden;
  };
  m.querySelectorAll("[data-md]").forEach((b) => (b.onmousedown = (ev) => ev.preventDefault(), b.onclick = () => md(b.dataset.md)));
  m.querySelectorAll("[data-em]").forEach((b) => (b.onmousedown = (ev) => ev.preventDefault(), b.onclick = () => { B.setRangeText(b.dataset.em, B.selectionStart, B.selectionEnd, "end"); B.focus(); draw(); }));
  m.querySelectorAll("[data-tp]").forEach((b) => (b.onclick = async () => {
    const x = NWTPL[+b.dataset.tp];
    if ((T.value.trim() || B.value.trim()) && !(await ask("Заменить написанное шаблоном?"))) return;
    T.value = x[1]; B.value = x[2]; hap("s"); draw(); grow(); B.focus();
  }));
  m.querySelectorAll("[data-pm]").forEach((b) => (b.onclick = () => {
    const pv = b.dataset.pm === "1";
    m.querySelectorAll("[data-pm]").forEach((x) => x.classList.toggle("on", x === b));
    m.querySelector("#nwpv").hidden = !pv && !wd; m.querySelector(".nwedc").classList.toggle("pvon", pv);
  }));
  B.onkeydown = (ev) => {
    if (!(ev.ctrlKey || ev.metaKey)) return;
    const k = { b: "b", i: "i", k: "a" }[ev.key.toLowerCase()] || { KeyB: "b", KeyI: "i", KeyK: "a" }[ev.code];
    if (k) { ev.preventDefault(); md(k); }
  };
  T.oninput = draw; B.oninput = () => { draw(); grow(); }; S.onchange = draw;
  draw(); setTimeout(grow, 30);
  if (dr && (dr.t || dr.b)) toast("Восстановлен черновик");
  const vals = () => { const t = T.value.trim(), b = B.value.trim(); if (!t || !b) { toast("Нужны заголовок и текст", true); return null; } return { t: t, b: b }; };
  if (m.querySelector("#nwme")) m.querySelector("#nwme").onclick = async (ev) => {
    const v = vals(); if (!v) return;
    const bt = ev.currentTarget; bt.disabled = true;
    try { await call("adm_news", { op: "test", t: v.t, b: v.b }); toast("Отправил вам в MAX — посмотрите, как выглядит"); } catch (x) { fail(x); }
    bt.disabled = false;
  };
  m.querySelector("#nwo").onclick = async () => {
    const v = vals(); if (!v) return;
    const send = S.checked;
    if (send && !(await ask((n0 ? "Разослать новость ещё раз: " : "Разослать новость: ") + r.users + " " + plural(r.users, "пользователь получит", "пользователя получат", "пользователей получат") + " сообщение в MAX. Продолжить?"))) return;
    const bt = m.querySelector("#nwo"); bt.disabled = true;
    try {
      await call("adm_news", Object.assign({ op: n0 ? "edit" : "add", t: v.t, b: v.b, send: send, silent: Q.checked }, n0 ? { id: n0.id } : {}));
      if (!n0) sset(LS, DK, "");
      m.close(); hap("n", "success"); toast(n0 ? "Новость изменена" : send ? "Опубликовано — рассылка пошла" : "Новость опубликована"); done();
    } catch (x) { fail(x); bt.disabled = false; }
  };
}
async function newsAdmin(box, again) {
  let r;
  try { r = await call("adm_news", { op: "list" }); } catch (x) { box.innerHTML = ""; return; }
  const st = (n) => !n.sent ? "не рассылалась" : n.sent.done ? "доставлено " + n.sent.ok + " из " + n.sent.tot + (n.sent.bad ? ", не дошло " + n.sent.bad : "") : "рассылается… " + (n.sent.ok + n.sent.bad) + " из " + n.sent.tot;
  box.innerHTML = '<div class="card"><h2>' + ic("news") + " Новости</h2>" +
    (r.news.length ? r.news.slice(0, 5).map((n) => '<div class="li" style="cursor:default"><div class="t"><div class="a">' + e(n.t) + '</div><div class="muted">' + fmtD(n.ts) + " · " + st(n) + '</div></div><button class="sec ib" data-nwe="' + e(n.id) + '" aria-label="Изменить" title="Изменить">' + ic("pen") + '</button><button class="sec ib" data-nwd="' + e(n.id) + '" aria-label="Удалить" title="Удалить">' + ic("trash") + "</button></div>").join("")
      : '<div class="muted">Новость увидят все пользователи на «Мой ящик» в мини-приложении и на сайте, а бот пришлёт её в MAX.</div>') +
    '<div class="btns"><button id="nwa">' + ic("pen") + "Написать новость</button></div></div>";
  box.querySelector("#nwa").onclick = () => newsEdit(r, null, () => newsAdmin(box, 0));
  box.querySelectorAll("[data-nwe]").forEach((b) => (b.onclick = () => newsEdit(r, r.news.find((n) => n.id === b.dataset.nwe), () => newsAdmin(box, 0))));
  box.querySelectorAll("[data-nwd]").forEach((b) => (b.onclick = async () => {
    if (!(await ask("Удалить новость? Сообщения в MAX останутся у людей."))) return;
    try { await call("adm_news", { op: "del", id: b.dataset.nwd }); toast("Удалено"); newsAdmin(box, 0); } catch (x) { fail(x); }
  }));
  if ((again || 0) < 40 && r.news.some((n) => n.sent && !n.sent.done)) setTimeout(() => { if (box.isConnected) newsAdmin(box, (again || 0) + 1); }, 4000);
}
// Последний вход: [время, откуда] или null
function seenBest(s) {
  if (!s) return null;
  const c = [];
  if (s.mail && s.mail.ts) c.push([s.mail.ts, VIA[s.mail.via] || s.mail.via || "почта"]);
  if (s.app) c.push([s.app, VIA.app]);
  if (s.web) c.push([s.web, VIA.web]);
  c.sort((a, b) => b[0] - a[0]);
  return c[0] || null;
}
function seenHtml(s, own) {
  const r = [];
  if (s && s.mail && s.mail.ts) r.push(["mail", "Почтовая программа", ago(s.mail.ts) + " · " + (VIA[s.mail.via] || s.mail.via || "") + (s.mail.ip ? " · IP " + s.mail.ip : "")]);
  if (s && s.app) r.push(["phone", "Мини-приложение MAX", ago(s.app)]);
  if (s && s.web) r.push(["globe", "Сайт почты", ago(s.web)]);
  if (!r.length) return '<div class="muted">' + (own ? "Входов пока не было." : "Пользователь ещё ни разу не входил в ящик.") + "</div>";
  return r.map((x) => '<div class="li" style="cursor:default"><span class="tic">' + ic(x[0]) + '</span><div class="t"><div class="a">' + x[1] + '</div><div class="muted">' + e(x[2]) + "</div></div></div>").join("");
}
// Официальный значок MAX: подсказка при наведении, «MAX» при нажатии
const MXI = (n, cls) => '<span class="mxi' + (cls ? " " + cls : "") + '" title="' + (n ? "MAX · " + e(n) : "MAX") + '" role="img" aria-label="MAX"' + (n ? ' data-mxn="' + e(n) + '"' : "") + "></span>";
document.addEventListener("click", (ev) => {
  const x = ev.target && ev.target.closest ? ev.target.closest(".mxi") : null;
  if (!x || x.closest("button")) return;
  ev.preventDefault(); ev.stopPropagation();
  toast(x.dataset.mxn ? "MAX · " + x.dataset.mxn : "MAX");
}, true);
const ago = (ts) => { if (!ts) return "никогда"; const s = Date.now() / 1000 - ts; if (s < 3600) return Math.max(1, Math.round(s / 60)) + " мин назад"; if (s < 86400) return Math.round(s / 3600) + " ч назад"; return Math.round(s / 86400) + " дн. назад"; };
function usage(u, q) {
  if (!(q > 0)) return '<div class="muted">' + fmtB(u) + " · без ограничения</div>";
  const p = pct(u, q);
  return '<div class="muted">' + fmtB(u) + " из " + fmtB(q) + " (" + p + '%)</div><div class="bar"><i class="' + barCls(p) + '" style="width:' + p + '%"></i></div>';
}

let RANGE = Number(sget(LS, "jsm_range")) === 7 ? 7 : 30, MAILDAYS = [];
const RANGE_SET = !!sget(LS, "jsm_range");
function niceMax(v) {
  if (v <= 4) return 4;
  const p = Math.pow(10, Math.floor(Math.log10(v)));
  for (const k of [1, 2, 2.5, 5, 10]) if (k * p >= v) return k * p;
  return 10 * p;
}
const fmtN = (n) => (n >= 1000 ? (n / 1000).toFixed(n >= 10000 ? 0 : 1) + "k" : String(n));
function mailChart(all) {
  if (!all || !all.length) return '<div class="muted">Статистика появится через сутки.</div>';
  const days = all.slice(-RANGE); MAILDAYS = days;
  const L = 28, W0 = 320, H = 120, n = days.length, bw = (W0 - L) / n;
  const mx = niceMax(Math.max(1, ...days.map((d) => d.in + d.out + d.spam)));
  let s = '<svg class="scr" viewBox="0 0 ' + W0 + " " + (H + 16) + '" role="img" aria-label="Письма по дням">';
  for (const f of [0, 0.5, 1]) {
    const y = (H - f * (H - 6)).toFixed(1);
    s += '<line x1="' + L + '" x2="' + W0 + '" y1="' + y + '" y2="' + y + '" stroke="var(--line)" stroke-width="1"' + (f ? ' stroke-dasharray="3 3"' : "") + "/>";
    s += '<text x="' + (L - 5) + '" y="' + (Number(y) + 3) + '" font-size="9" text-anchor="end" fill="var(--mute)">' + fmtN(Math.round(mx * f)) + "</text>";
  }
  const every = n <= 10 ? 1 : 7;
  const ed = n > 10;
  // Выходные — светлой подложкой: видно недельный ритм
  const nw = new Date(), wd = (dd) => { const m = /^(\d{2})\.(\d{2})/.exec(dd || ""); if (!m) return -1; let y = nw.getFullYear(); if (Number(m[2]) > nw.getMonth() + 2) y--; return new Date(y, Number(m[2]) - 1, Number(m[1])).getDay(); };
  days.forEach((d, i) => { const w = wd(d.d); if (w === 0 || w === 6) s += '<rect x="' + (L + i * bw).toFixed(1) + '" y="0" width="' + bw.toFixed(1) + '" height="' + H + '" fill="var(--tint)" opacity=".55"/>'; });
  days.forEach((d, i) => {
    let y = H;
    const x = L + i * bw;
    if (!d.in && !d.out && !d.spam) s += '<rect x="' + (x + bw / 2 - 1.5).toFixed(1) + '" y="' + (H - 2) + '" width="3" height="2" rx="1" fill="var(--line)"/>';
    for (const [k, c] of [["in", "var(--in)"], ["out", "var(--out)"], ["spam", "var(--spam)"]]) {
      const h = (d[k] / mx) * (H - 6);
      if (h > 0 && h < 2) { y -= 2; s += '<rect x="' + (x + 1).toFixed(1) + '" y="' + y.toFixed(1) + '" width="' + Math.max(1, bw - 2).toFixed(1) + '" height="2" rx="1" fill="' + c + '"/>'; continue; }
      if (h > 0) { y -= h; s += '<rect x="' + (x + 1).toFixed(1) + '" y="' + y.toFixed(1) + '" width="' + Math.max(1, bw - 2).toFixed(1) + '" height="' + h.toFixed(1) + '" rx="1.5" fill="' + c + '"/>'; }
    }
    // Последняя подпись прижата к правому краю, первая — к левому: иначе дата обрезается
    if ((n - 1 - i) % every === 0) s += '<text x="' + (ed && i === n - 1 ? x + bw : ed && i === 0 ? x : x + bw / 2).toFixed(1) + '" y="' + (H + 13) + '" font-size="9" text-anchor="' + (ed && i === n - 1 ? "end" : ed && i === 0 ? "start" : "middle") + '" fill="var(--mute)">' + e(d.d) + "</text>";
  });
  days.forEach((d, i) => { s += '<rect class="hit" data-i="' + i + '" x="' + (L + i * bw).toFixed(1) + '" y="0" width="' + bw.toFixed(1) + '" height="' + H + '"><title>' + e(d.d) + ": принято " + d.in + ", отправлено " + d.out + ", спам " + d.spam + "</title></rect>"; });
  const t = days.reduce((a, d) => ({ in: a.in + d.in, out: a.out + d.out, spam: a.spam + d.spam }), { in: 0, out: 0, spam: 0 });
  return s + '</svg><div class="ctt" id="ctt"></div><div class="legend"><span style="--c:var(--in)">принято</span><span style="--c:var(--out)">отправлено</span><span style="--c:var(--spam)">спам</span><span style="--c:var(--tint)">выходные</span></div>' +
    '<div class="cd" id="cd">За ' + RANGE + " дн.: принято <b>" + t.in + "</b> · отправлено <b>" + t.out + "</b> · спам <b>" + t.spam + "</b> <span>· проведите по графику</span></div>";
}
function bindChart(box, all) {
  if (!RANGE_SET && all && all.length) { const t = all.slice(-30).reduce((a, d) => a + d.in + d.out + d.spam, 0); RANGE = t < 60 ? 7 : 30; }
  const draw = () => {
    box.querySelector("#mc").innerHTML = mailChart(all);
    box.querySelectorAll(".mini [data-r]").forEach((b) => b.classList.toggle("on", Number(b.dataset.r) === RANGE));
    const show = (i) => {
      box.querySelectorAll("#mc .hit").forEach((x) => x.classList.toggle("on", Number(x.dataset.i) === i));
      const d = MAILDAYS[i];
      box.querySelector("#cd").innerHTML = "<b>" + e(d.d) + "</b>: принято <b>" + d.in + "</b> · отправлено <b>" + d.out + "</b> · спам <b>" + d.spam + "</b>";
      const t = box.querySelector("#ctt");
      if (t) {
        t.innerHTML = "<b>" + e(d.d) + '</b><span><i style="background:var(--in)"></i>' + d.in + '</span><span><i style="background:var(--out)"></i>' + d.out + '</span><span><i style="background:var(--spam)"></i>' + d.spam + "</span>";
        t.style.left = Math.max(16, Math.min(84, ((28 + (i + 0.5) * bw) / 320) * 100)) + "%"; t.classList.add("on");
      }
    };
    const bw = (320 - 28) / MAILDAYS.length;
    const sv = box.querySelector("#mc svg");
    if (sv) sv.addEventListener("pointerleave", () => { const t = box.querySelector("#ctt"); if (t) t.classList.remove("on"); box.querySelectorAll("#mc .hit").forEach((x) => x.classList.remove("on")); sv._i = -1; });
    scrub(box.querySelector("#mc svg"), (x) => Math.floor((x - 28) / bw), MAILDAYS.length, show);
  };
  box.querySelectorAll(".mini [data-r]").forEach((b) => (b.onclick = () => { RANGE = Number(b.dataset.r); sset(LS, "jsm_range", String(RANGE)); draw(); }));
  draw();
}
let DISKXY = [], DISKPTS = [];
function diskChart(pts, total, days) {
  if (!pts || pts.length < 2) return "";
  const L = 0, W0 = 320, H = 60, t0 = pts[0][0], tl = pts[pts.length - 1][0] || t0 + 1;
  const vals = pts.map((p) => p[1]), lo = Math.min(...vals), hi = Math.max(...vals);
  const mx = Math.max(total || 0, hi) || 1;
  // Прогноз: до заполнения диска, но не дальше половины ширины графика
  const fd = days && total ? Math.min(days, Math.max(7, (tl - t0) / 86400)) : 0;
  const t1 = tl + fd * 86400, cur = vals[vals.length - 1];
  const xy = pts.map((p) => [L + ((p[0] - t0) / Math.max(1, t1 - t0)) * (W0 - L), H - (p[1] / mx) * (H - 6)]);
  const fv = fd ? cur + ((total - cur) / days) * fd : 0;
  const fy = H - (fv / mx) * (H - 6);
  const line = xy.map((p, i) => (i ? "L" : "M") + p[0].toFixed(1) + " " + p[1].toFixed(1)).join(" ");
  const dt = (ts) => { const d = new Date(ts * 1000); return String(d.getDate()).padStart(2, "0") + "." + String(d.getMonth() + 1).padStart(2, "0"); };
  const last = xy[xy.length - 1];
  DISKXY = xy; DISKPTS = pts;
  return '<svg class="scr" viewBox="0 0 ' + W0 + " " + (H + 14) + '" role="img" aria-label="Занято на диске">' +
    '<line id="dcur" x1="0" x2="0" y1="6" y2="' + H + '" stroke="var(--acc)" stroke-width="1" stroke-dasharray="2 2" opacity="0"/>' +
    '<line x1="0" x2="' + W0 + '" y1="6" y2="6" stroke="var(--line)" stroke-dasharray="3 3"/>' +
    '<text x="2" y="17" font-size="9" fill="var(--mute)">' + (total ? "диск " + e(fmtB(total)) : e(fmtB(mx))) + "</text>" +
    '<path d="' + line + " L" + last[0].toFixed(1) + " " + H + " L" + L + " " + H + ' Z" fill="var(--acc)" opacity=".12"/><path d="' + line + '" fill="none" stroke="var(--acc)" stroke-width="2"/>' +
    (fd ? '<path d="M' + last[0].toFixed(1) + " " + last[1].toFixed(1) + " L" + W0 + " " + fy.toFixed(1) + '" fill="none" stroke="' + (days < 30 ? "var(--bad)" : "var(--warn)") + '" stroke-width="2" stroke-dasharray="4 3"/>' +
      (fd >= days ? '<circle cx="' + (W0 - 3) + '" cy="' + fy.toFixed(1) + '" r="3" fill="var(--bad)"/>' : "") : "") +
    '<circle cx="' + last[0].toFixed(1) + '" cy="' + last[1].toFixed(1) + '" r="3" fill="var(--acc)"/>' +
    '<text x="2" y="' + (H + 12) + '" font-size="9" fill="var(--mute)">' + dt(t0) + "</text>" +
    '<text x="' + W0 + '" y="' + (H + 12) + '" font-size="9" text-anchor="end" fill="var(--mute)">' + dt(t1) + "</text></svg>" +
    '<div class="cd">Сейчас <b>' + e(fmtB(vals[vals.length - 1])) + "</b> · за период от " + e(fmtB(lo)) + " до " + e(fmtB(hi)) + "</div>";
}

// Что занимает диск: полоса и подписи
function diskParts(d) {
  const p = d.dparts, tot = d.disk.total;
  if (!p || !tot) return '<div class="muted" style="margin-top:8px">Что занимает место — посчитается в фоне, загляните через пару минут.</div>';
  const used = d.disk.used, other = Math.max(0, used - p.mail - p.cloud - p.docker - p.logs);
  const it = [["Почта", p.mail, "var(--in)"], ["Облако", p.cloud, "var(--acc2)"], ["Docker", p.docker, "var(--acc)"], ["Логи", p.logs, "var(--spam)"], ["Система", other, "var(--mute)"]].filter((x) => x[1] > 0);
  // Кольцо: доли почты, облака, Docker, логов и системы; в центре — сколько свободно
  const R = 38, C = 2 * Math.PI * R;
  let off = 0;
  const segs = it.map((x) => { const l = Math.max(0.6, (x[1] / tot) * C); const sg = '<circle class="dps" cx="50" cy="50" r="' + R + '" fill="none" stroke="' + x[2] + '" stroke-width="12" stroke-dasharray="' + Math.max(0, l - 1.2).toFixed(1) + " " + C.toFixed(1) + '" stroke-dashoffset="' + (-off).toFixed(1) + '" transform="rotate(-90 50 50)"><title>' + x[0] + ": " + e(fmtB(x[1])) + "</title></circle>"; off += l; return sg; }).join("");
  return '<div class="dpr"><div class="dprc"><svg viewBox="0 0 100 100"><circle cx="50" cy="50" r="' + R + '" fill="none" stroke="var(--line)" stroke-width="12"/>' + segs + '</svg><div class="dprt"><b>' + e(fmtB(Math.max(0, tot - used))) + "</b><span>свободно</span></div></div>" +
    '<div class="dprl">' + it.map((x) => '<div style="--c:' + x[2] + '"><i></i><span>' + x[0] + "</span><b>" + e(fmtB(x[1])) + "</b><em>" + Math.round((x[1] / tot) * 100) + "%</em></div>").join("") +
    '<div style="--c:var(--line)"><i></i><span>Свободно</span><b>' + e(fmtB(Math.max(0, tot - used))) + "</b><em>" + Math.round(((tot - used) / tot) * 100) + "%</em></div></div></div>";
}
// Прогноз места под графиком диска
function diskFc(d) {
  const p = d.diskh || [];
  let rate = 0;
  if (p.length >= 2) { const a = p[Math.max(0, p.length - 15)], b = p[p.length - 1]; if (b[0] > a[0]) rate = (b[1] - a[1]) / ((b[0] - a[0]) / 86400); }
  if (!d.disk.days) return '<div class="row"><span class="k">Прогноз</span><span class="v" style="color:var(--ok)">' + (rate > 0 ? "растёт медленно — места хватит надолго" : "рост не заметен") + "</span></div>";
  const end = new Date(Date.now() + d.disk.days * 86400000), col = d.disk.days < 30 ? "bad" : d.disk.days < 90 ? "warn" : "ok";
  return '<div class="row"><span class="k">Закончится</span><span class="v" style="color:var(--' + col + ')">через ~' + d.disk.days + " дн. (" + String(end.getDate()).padStart(2, "0") + "." + String(end.getMonth() + 1).padStart(2, "0") + "." + end.getFullYear() + ")</span></div>" +
    (rate > 0 ? '<div class="row"><span class="k">Растёт</span><span class="v">~' + e(fmtB(rate)) + " в день</span></div>" : "");
}
// Карточки «Обзора»: скрыть и поменять порядок
const DKN = { st: "Состояние", tiles: "Показатели", todo: "Что сделать сегодня", upd: "Обновления", rq: "Заявки", sec: "Безопасность", dl: "Сроки", ev: "Последние события", sys: "Сервер", check: "Проверка", mail: "Почта по дням", svc: "Службы", ctl: "Управление сервером", disk: "Место на диске", wm: "Веб-почта" };
const DKD = Object.keys(DKN);
function dashOrder() { const o = ((PREF.dash && PREF.dash.o) || []).filter((k) => DKN[k]); return o.concat(DKD.filter((k) => !o.includes(k))); }
function applyDash(M) {
  const hid = new Set((PREF.dash && PREF.dash.h) || []);
  for (const k of dashOrder()) M.querySelectorAll(':scope > [data-dk="' + k + '"]').forEach((el) => (hid.has(k) ? el.remove() : M.appendChild(el)));
  const b = document.createElement("div");
  b.className = "btns"; b.style.justifyContent = "center";
  b.innerHTML = '<button class="sec" id="dcfg">' + ic("sliders") + "Настроить обзор</button>";
  M.appendChild(b);
  b.querySelector("#dcfg").onclick = dashCfg;
}
// Широкий экран: карточка, оставшаяся в ряду одна, растягивается на всю ширину — без пустой половины
function dashLone(M) {
  if (!wide()) return;
  const cs = [...M.children].filter((x) => x.dataset.dk && !["st", "tiles", "todo", "upd", "rq", "svc"].includes(x.dataset.dk));
  cs.forEach((x) => x.classList.remove("lone"));
  for (const x of cs) { const t = x.offsetTop; if (!cs.some((y) => y !== x && Math.abs(y.offsetTop - t) < 4)) x.classList.add("lone"); }
}
window.addEventListener("resize", () => { clearTimeout(dashLone.t); dashLone.t = setTimeout(() => { if (TAB === "dash" && $("#main")) dashLone($("#main")); }, 200); });
function dashCfg() {
  let o = dashOrder();
  const hid = new Set((PREF.dash && PREF.dash.h) || []);
  const m = sheet("<h3>" + ic("sliders") + ' Настроить обзор</h3><p class="muted">Выключите ненужные карточки и расставьте остальные стрелками.</p><div id="dco"></div><div class="btns"><button id="dcs">' + ic("ok") + 'Готово</button><button class="sec" id="dcr">Как было</button></div>');
  const draw = () => {
    m.querySelector("#dco").innerHTML = o.map((k, i) => '<div class="dco' + (hid.has(k) ? " off" : "") + '"><label><input type="checkbox" data-dh="' + k + '"' + (hid.has(k) ? "" : " checked") + "><span>" + e(DKN[k]) + "</span></label>" +
      '<button class="sec" data-du="' + i + '"' + (i ? "" : " disabled") + ' aria-label="Выше">▲</button><button class="sec" data-dd="' + i + '"' + (i < o.length - 1 ? "" : " disabled") + ' aria-label="Ниже">▼</button></div>').join("");
    m.querySelectorAll("[data-dh]").forEach((c) => (c.onchange = () => { if (c.checked) hid.delete(c.dataset.dh); else hid.add(c.dataset.dh); draw(); }));
    m.querySelectorAll("[data-du]").forEach((b) => (b.onclick = () => { const i = +b.dataset.du; [o[i - 1], o[i]] = [o[i], o[i - 1]]; hap("s"); draw(); }));
    m.querySelectorAll("[data-dd]").forEach((b) => (b.onclick = () => { const i = +b.dataset.dd; [o[i + 1], o[i]] = [o[i], o[i + 1]]; hap("s"); draw(); }));
  };
  draw();
  m.querySelector("#dcs").onclick = () => { PREF.dash = { o: o, h: [...hid] }; savePrefs(); m.close(); vDash().catch(fail); };
  m.querySelector("#dcr").onclick = () => { delete PREF.dash; savePrefs(); m.close(); vDash().catch(fail); };
}

// ---------- Общие элементы
const SK = {
  card: (n) => '<div class="card"><div class="sk" style="width:35%"></div>' + '<div class="sk"></div>'.repeat(n || 2) + "</div>",
  tiles: () => '<div class="tiles">' + '<div class="card"><div class="sk" style="width:60%"></div><div class="sk" style="height:24px;width:45%"></div><div class="sk"></div></div>'.repeat(4) + "</div>",
  list: (n) => '<div class="card">' + '<div class="li" style="cursor:default"><span class="av sk" style="margin:0"></span><div class="t"><div class="sk" style="width:70%"></div><div class="sk" style="width:40%"></div></div></div>'.repeat(n || 5) + "</div>",
  hero: () => '<div class="hero"><div class="sk" style="width:120px;height:120px;border-radius:50%;margin:0 auto;opacity:.4"></div></div>',
  mrows: (n) => '<div class="sk" style="width:32%;height:14px;margin-top:2px"></div>' + '<div class="ml" style="animation:none"><span class="avw"><span class="av sk" style="margin:0;border-radius:50%"></span></span><div class="t"><div class="sk" style="width:50%;margin-top:4px"></div><div class="sk" style="width:85%"></div></div></div>'.repeat(n || 6),
  chips: (n) => '<span class="sk" style="display:inline-block;width:110px;height:36px;border-radius:99px;margin:0"></span>'.repeat(n || 4),
  mcard: () => '<div class="mcard"><div class="mci"><div class="mcf"><div class="mctop"><span class="sk" style="width:90px;opacity:.35;margin:0"></span></div><div class="mcrow"><div class="sk" style="width:104px;height:104px;border-radius:50%;opacity:.3;margin:0;flex:none"></div><div style="flex:1"><div class="sk" style="width:75%;height:18px;opacity:.35"></div><div class="sk" style="width:60%;opacity:.3"></div></div></div><div></div></div></div></div>',
  agrid: () => '<div class="agrid card3">' + '<button disabled style="opacity:1"><b><span class="sk" style="display:block;width:24px;height:24px;margin:0"></span></b><span class="sk" style="display:block;width:60%;margin:8px auto 0"></span></button>'.repeat(6) + "</div>",
  rows: (n) => '<div class="card">' + '<div class="li" style="cursor:default"><span class="tic sk" style="margin:0"></span><div class="t"><div class="sk" style="width:40%"></div><div class="sk" style="width:65%"></div></div></div>'.repeat(n || 4) + "</div>",
  steps: () => '<div class="card">' + '<div class="step"><span class="sk" style="width:28px;height:28px;border-radius:50%;margin:0;flex:none"></span><div class="sc" style="flex:1"><div class="sk" style="width:45%"></div><div class="sk" style="width:80%"></div></div></div>'.repeat(3) + "</div>",
};
const SKEL = {
  dash: () => SK.card(1) + SK.tiles() + SK.card(4) + '<div class="card"><div class="sk" style="width:35%"></div><div class="sk" style="height:110px"></div></div>',
  events: () => SK.list(7), boxes: () => SK.list(6), people: () => SK.card(3) + SK.list(3),
  my: () => SK.mcard() + '<div class="tiles">' + '<div class="card tile"><div class="sk" style="width:40%;height:24px;margin:0 auto"></div><div class="sk" style="width:60%;margin:8px auto 0"></div></div>'.repeat(2) + "</div>" + '<div class="ract">' + '<button disabled style="opacity:1"><b class="sk" style="margin:0 auto"></b><span class="sk" style="width:60%;height:10px;margin:8px auto 0;display:block"></span></button>'.repeat(4) + "</div>" + SK.rows(4),
  setup: () => '<div class="seg">' + SK.chips(5) + "</div>" + SK.steps() + SK.card(2),
  prof: () => SK.card(1) + SK.rows(5) + SK.card(4),
};
// Цветной кружок с инициалами
function avatar(name, addr, ph) {
  if (ph && /^av\/[a-f0-9]{32}\.(jpg|png|webp)$/.test(ph)) return '<span class="av avp"><img src="' + ph + '" alt="" loading="lazy"></span>';
  const src = (name || addr || "?").trim();
  const w = src.includes("@") ? src.split("@")[0].split(/[._-]+/) : src.split(/\s+/);
  const ini = ((w[0] || "?")[0] + ((w[1] || "")[0] || "")).toUpperCase();
  let h = 0; for (const c of addr || src) h = (h * 31 + c.charCodeAt(0)) % 360;
  return '<span class="av" style="background:hsl(' + h + ',55%,52%)">' + e(ini) + "</span>";
}
// Кольцо заполнения: доля 0..1, подписи в центре
function ring(frac, t1, t2, col) {
  const c = 2 * Math.PI * 15, f = Math.max(0.02, Math.min(1, frac || 0));
  return '<svg viewBox="0 0 36 36"><circle cx="18" cy="18" r="15" fill="none" stroke="rgba(255,255,255,.25)" stroke-width="3.4"/>' +
    '<circle class="rg" cx="18" cy="18" r="15" fill="none" stroke="' + (col || "#fff") + '" stroke-width="3.4" stroke-linecap="round" stroke-dasharray="0 ' + c.toFixed(1) + '" data-da="' + (c * f).toFixed(1) + " " + c.toFixed(1) + '" transform="rotate(-90 18 18)"/>' +
    '<text x="18" y="18" text-anchor="middle" font-size="6.2" font-weight="800" fill="#fff">' + e(t1) + "</text>" +
    '<text x="18" y="23.5" text-anchor="middle" font-size="3.4" fill="#fff" opacity=".85">' + e(t2) + "</text></svg>";
}
// Цвет нагрузки: зелёный — норма, жёлтый — много, красный — на пределе
const cpuCol = (p) => (p >= 90 ? "var(--bad)" : p >= 70 ? "var(--warn)" : "var(--ok)");
// График процессора и памяти за сутки (точка раз в 10 минут): заливка, оси, подсказка под пальцем или мышью
function sysChart(hs) {
  const W = 320, H = 100, t0 = hs[0][0], t1 = hs[hs.length - 1][0] || t0 + 1;
  const X = (i) => (((hs[i][0] - t0) / Math.max(1, t1 - t0)) * W).toFixed(1), Y = (v) => (H - 2 - (Math.min(100, v) / 100) * (H - 6)).toFixed(1);
  const pts = (k) => hs.map((x, i) => X(i) + "," + Y(x[k])).join(" ");
  const area = (k, g) => '<polygon fill="url(#' + g + ')" points="0,' + H + " " + pts(k) + " " + W + "," + H + '"/>';
  const line = (k, c) => '<polyline fill="none" stroke="' + c + '" stroke-width="2" stroke-linejoin="round" stroke-linecap="round" vector-effect="non-scaling-stroke" points="' + pts(k) + '"/>';
  const hh = (t) => hhmm(new Date(t * 1000));
  const gr = (id, c) => '<linearGradient id="' + id + '" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="' + c + '" stop-opacity=".32"/><stop offset="1" stop-color="' + c + '" stop-opacity="0"/></linearGradient>';
  return '<div class="sysw"><div class="sysy"><span>100%</span><span>50%</span><span>0</span></div><div class="sysp" data-h="' + e(JSON.stringify(hs.map((x) => [x[0], Math.round(x[1]), Math.round(x[2])]))) + '">' +
    '<svg class="sysch" viewBox="0 0 ' + W + " " + H + '" preserveAspectRatio="none"><defs>' + gr("sgc", "#6366f1") + gr("sgm", "#a855f7") + "</defs>" +
    [0, 50, 100].map((p) => '<line x1="0" x2="' + W + '" y1="' + Y(p) + '" y2="' + Y(p) + '" stroke="var(--line)" stroke-dasharray="3 4" vector-effect="non-scaling-stroke"/>').join("") +
    area(2, "sgm") + area(1, "sgc") + line(2, "var(--acc2)") + line(1, "var(--acc)") + "</svg>" +
    '<i class="syx"></i><i class="syd c"></i><i class="syd m"></i><div class="syt"></div></div></div>' +
    '<div class="sysl"><span><i style="background:var(--acc)"></i>процессор</span><span><i style="background:var(--acc2)"></i>память</span><span class="muted">' + hh(t0) + " → " + hh(t1) + "</span></div>";
}
function bindSys(root) {
  const p = root.querySelector(".sysp"); if (!p) return;
  const hs = JSON.parse(p.dataset.h), t0 = hs[0][0], t1 = hs[hs.length - 1][0] || t0 + 1;
  const x = p.querySelector(".syx"), dc = p.querySelector(".syd.c"), dm = p.querySelector(".syd.m"), t = p.querySelector(".syt");
  const yp = (v) => ((98 - (Math.min(100, v) / 100) * 94) / 100) * 100;
  const mv = (ev) => {
    const r = p.getBoundingClientRect(), f = Math.max(0, Math.min(1, (ev.clientX - r.left) / r.width)), tt = t0 + f * (t1 - t0);
    let i = 0; for (let k = 1; k < hs.length; k++) if (Math.abs(hs[k][0] - tt) < Math.abs(hs[i][0] - tt)) i = k;
    const xp = ((hs[i][0] - t0) / Math.max(1, t1 - t0)) * 100;
    x.style.left = dc.style.left = dm.style.left = xp + "%"; dc.style.top = yp(hs[i][1]) + "%"; dm.style.top = yp(hs[i][2]) + "%";
    t.innerHTML = "<b>" + hhmm(new Date(hs[i][0] * 1000)) + '</b><span><i style="background:var(--acc)"></i>' + hs[i][1] + '%</span><span><i style="background:var(--acc2)"></i>' + hs[i][2] + "%</span>";
    t.style.left = Math.max(14, Math.min(86, xp)) + "%";
    p.classList.add("on");
  };
  p.onpointermove = p.onpointerdown = mv;
  p.onpointerleave = () => p.classList.remove("on");
}
// Полукольцо-индикатор: доля, подпись, мелкая строка
function gauge(pc, l, sub, c) {
  const r = 26, C = 2 * Math.PI * r, A = C * 0.75, v = (A * Math.max(0, Math.min(100, pc))) / 100;
  return '<div class="gau" style="--c:' + c + '"><svg viewBox="0 0 64 64"><circle cx="32" cy="32" r="' + r + '" fill="none" stroke="var(--line)" stroke-width="6" stroke-linecap="round" stroke-dasharray="' + A.toFixed(1) + " " + C.toFixed(1) + '" transform="rotate(135 32 32)"/>' +
    '<circle class="rg" cx="32" cy="32" r="' + r + '" fill="none" stroke="' + c + '" stroke-width="6" stroke-linecap="round" stroke-dasharray="0 ' + C.toFixed(1) + '" data-da="' + v.toFixed(1) + " " + C.toFixed(1) + '" transform="rotate(135 32 32)"/></svg>' +
    "<b>" + Math.round(pc) + "<small>%</small></b><span>" + l + "</span><em>" + sub + "</em></div>";
}
// Кольца плавно наполняются после показа
function ringGo(root) {
  const rs = (root || document).querySelectorAll(".rg[data-da]");
  requestAnimationFrame(() => requestAnimationFrame(() => rs.forEach((r) => { r.setAttribute("stroke-dasharray", r.dataset.da); r.removeAttribute("data-da"); })));
}
// Линия тренда для плитки; rel — от наименьшего до наибольшего (видно даже малый рост)
// lab — подписи точек: на компьютере при наведении видно значение за день
function spark(vals, color, rel, lab, unit) {
  if (!vals || vals.length < 2) return "";
  const mn = rel ? Math.min(...vals) : 0, mx = Math.max(mn + 1, ...vals), W0 = 100, H = 26;
  const pts = vals.map((v, i) => ((i / (vals.length - 1)) * W0).toFixed(1) + "," + (H - 2 - ((v - mn) / (mx - mn)) * (H - 6)).toFixed(1)).join(" ");
  const area = '<polygon fill="' + color + '" opacity=".1" points="0,' + H + " " + pts + " " + W0 + "," + H + '"/>';
  const sv = lab ? '<div class="spk" data-sv="' + vals.join(",") + '" data-sl="' + e(lab.join("|")) + '" data-su="' + e(unit || "") + '" data-mn="' + mn + '" data-mx="' + mx + '" style="--c:' + color + '">' : "";
  return sv + '<svg viewBox="0 0 ' + W0 + " " + H + '" preserveAspectRatio="none">' + area + '<polyline fill="none" stroke="' + color + '" stroke-width="2" stroke-linejoin="round" vector-effect="non-scaling-stroke" points="' + pts + '"/></svg>' + (lab ? '<i class="spd"></i><span class="spt"></span></div>' : "");
}
// Подсказка над линией тренда: ближайшая точка под мышью
function bindSpark(root) {
  root.querySelectorAll(".spk").forEach((k) => {
    const v = k.dataset.sv.split(",").map(Number), l = k.dataset.sl.split("|"), u = k.dataset.su, d = k.querySelector(".spd"), t = k.querySelector(".spt");
    const mn = Number(k.dataset.mn), mx = Number(k.dataset.mx);
    k.onmousemove = (ev) => {
      const r = k.getBoundingClientRect(), i = Math.max(0, Math.min(v.length - 1, Math.round(((ev.clientX - r.left) / r.width) * (v.length - 1))));
      const x = (i / (v.length - 1)) * 100, y = ((24 - ((v[i] - mn) / (mx - mn)) * 20) / 26) * 100;
      d.style.left = t.style.left = x + "%"; d.style.top = y + "%";
      t.textContent = (l[i] ? l[i] + ": " : "") + v[i] + u;
      k.classList.add("on");
    };
    k.onmouseleave = () => k.classList.remove("on");
  });
}
const hhmm = (d) => String(d.getHours()).padStart(2, "0") + ":" + String(d.getMinutes()).padStart(2, "0");
// ---------- Значки в одном стиле (линейные)
const IC = {
  laptop: '<rect x="4" y="4.5" width="16" height="11" rx="2"/><path d="M2 19.5h20"/>',
  moon: '<path d="M20 14.5A8.5 8.5 0 0 1 9.5 4a8.5 8.5 0 1 0 10.5 10.5z"/>',
  auto: '<circle cx="12" cy="12" r="9"/><path d="M12 3v18" /><path d="M12 3a9 9 0 0 0 0 18z" fill="currentColor" stroke="none"/>',
  in: '<path d="M12 3v10m-4-4 4 4 4-4"/><path d="M3 14h4l2 3h6l2-3h4v5a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>',
  send: '<path d="M22 2 11 13"/><path d="M22 2 15 22l-4-9-9-4z"/>',
  spam: '<path d="M8 2h8l6 6v8l-6 6H8l-6-6V8z"/><path d="M12 8v4M12 16h.01"/>',
  disk: '<rect x="2" y="13" width="20" height="8" rx="2"/><path d="M5 13 7.5 4h9L19 13M6 17h.01M10 17h.01"/>',
  clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
  news: '<path d="M3 11v2a1 1 0 0 0 1 1h2l6 4V6L6 10H4a1 1 0 0 0-1 1z"/><path d="M16 9a3 3 0 0 1 0 6M19 6a7 7 0 0 1 0 12"/>',
  lock: '<rect x="4" y="11" width="16" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>',
  key: '<circle cx="7.5" cy="15.5" r="4.5"/><path d="m10.7 12.3 9.3-9.3M17 6l3 3M15 8l2 2"/>',
  tag: '<path d="M3 12V4a1 1 0 0 1 1-1h8l9 9-9 9z"/><circle cx="7.5" cy="7.5" r="1.5"/>',
  fwd: '<path d="m15 4 5 5-5 5"/><path d="M20 9H9a5 5 0 0 0-5 5v6"/>',
  sun: '<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/>',
  gauge: '<path d="m12 14 4-4"/><path d="M3.5 18a10 10 0 1 1 17 0"/>',
  list: '<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>',
  copy: '<rect x="8" y="8" width="13" height="13" rx="2"/><path d="M16 8V5a2 2 0 0 0-2-2H5a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h3"/>',
  ban: '<circle cx="12" cy="12" r="9"/><path d="m5.6 5.6 12.8 12.8"/>',
  mail: '<rect x="2.5" y="4.5" width="19" height="15" rx="3"/><path d="m3.5 7 8.5 6.2L20.5 7"/>',
  help: '<circle cx="12" cy="12" r="9"/><path d="M9.5 9.2a2.6 2.6 0 0 1 5 .9c0 1.7-2.5 2.2-2.5 3.6"/><path d="M12 17h.01"/>',
  bell: '<path d="M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9"/><path d="M10.3 21a1.9 1.9 0 0 0 3.4 0"/>',
  phone: '<rect x="6" y="2.5" width="12" height="19" rx="3"/><path d="M11 18.5h2"/>',
  globe: '<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3a14 14 0 0 1 0 18M12 3a14 14 0 0 0 0 18"/>',
  server: '<rect x="3" y="3" width="18" height="7" rx="2"/><rect x="3" y="14" width="18" height="7" rx="2"/><path d="M7 6.5h.01M7 17.5h.01"/>',
  cloud: '<path d="M7 18a5 5 0 1 1 1-9.9A6 6 0 0 1 19.5 10 4 4 0 0 1 18 18z"/><path d="M12 12v6m-3-3 3-3 3 3"/>',
  cloudoff: '<path d="m3 3 18 18"/><path d="M8.6 6.4A6 6 0 0 1 19.5 10a4 4 0 0 1 1.4 7.2M16 18H7a5 5 0 0 1-1.7-9.7"/>',
  cpu: '<rect x="5" y="5" width="14" height="14" rx="2"/><rect x="9" y="9" width="6" height="6"/><path d="M9 2v3M15 2v3M9 19v3M15 19v3M2 9h3M2 15h3M19 9h3M19 15h3"/>',
  sliders: '<path d="M4 6h10M18 6h2M4 12h4M12 12h8M4 18h12"/><circle cx="16" cy="6" r="2"/><circle cx="10" cy="12" r="2"/><circle cx="18" cy="18" r="2"/>',
  check: '<circle cx="12" cy="12" r="9"/><path d="m8 12 3 3 5-6"/>',
  userp: '<circle cx="9" cy="8" r="4"/><path d="M2 21v-1a5 5 0 0 1 5-5h4a5 5 0 0 1 5 5v1M19 8v6M16 11h6"/>',
  user: '<circle cx="12" cy="8" r="4"/><path d="M4 21v-1a6 6 0 0 1 6-6h4a6 6 0 0 1 6 6v1"/>',
  refresh: '<path d="M21 12a9 9 0 1 1-3-6.7L21 8"/><path d="M21 3v5h-5"/>',
  search: '<circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/>',
  zap: '<path d="M13 2 4 14h7l-1 8 9-12h-7z"/>',
  pkg: '<path d="M21 8 12 3 3 8v8l9 5 9-5z"/><path d="m3 8 9 5 9-5M12 13v8"/>',
  shield: '<path d="M12 3 4 6v6c0 5 3.5 8 8 9 4.5-1 8-4 8-9V6z"/>',
  ticket: '<path d="M3 7a1 1 0 0 1 1-1h16a1 1 0 0 1 1 1v3a2 2 0 0 0 0 4v3a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1v-3a2 2 0 0 0 0-4z"/><path d="M14 6v12" stroke-dasharray="2 2"/>',
  chev: '<path d="m9 6 6 6-6 6"/>',
  x: '<path d="M6 6l12 12M18 6 6 18"/>',
  ok: '<path d="m5 12 5 5 9-10"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  share: '<path d="M12 3v13M7 8l5-5 5 5"/><path d="M5 14v5a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-5"/>',
  trash: '<path d="M3 6h18M8 6V4h8v2M6 6l1 14h10l1-14"/>',
  link: '<path d="M10 13a5 5 0 0 0 7.5.5l3-3a5 5 0 0 0-7-7l-1.7 1.7"/><path d="M14 11a5 5 0 0 0-7.5-.5l-3 3a5 5 0 0 0 7 7l1.7-1.7"/>',
  qr: '<rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><path d="M14 14h3v3h-3zM20 14h1M14 20h1M17 17h4v4h-4"/>',
  eye: '<path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/>',
  more: '<circle cx="5" cy="12" r="1"/><circle cx="12" cy="12" r="1"/><circle cx="19" cy="12" r="1"/>',
  pen: '<path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z"/>',
  up: '<path d="M12 19V5M5 12l7-7 7 7"/>',
  down: '<path d="M12 5v14M5 12l7 7 7-7"/>',
  reply: '<path d="M9 17 4 12l5-5"/><path d="M20 18v-2a4 4 0 0 0-4-4H4"/>',
  rall: '<path d="M7 17 2 12l5-5"/><path d="M12 17 7 12l5-5"/><path d="M22 18v-2a4 4 0 0 0-4-4H7"/>',
  folder: '<path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>',
  clip: '<path d="m21 11-8.5 8.5a5 5 0 0 1-7-7L14 4a3.5 3.5 0 0 1 5 5l-8.5 8.5a2 2 0 0 1-3-3L15 7"/>',
  logout: '<path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/><path d="m16 17 5-5-5-5"/><path d="M21 12H9"/>',
  gift: '<rect x="3" y="8" width="18" height="4" rx="1"/><path d="M12 8v13M19 12v7a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2v-7"/><path d="M7.5 8a2.5 2.5 0 0 1 0-5C11 3 12 8 12 8s1-5 4.5-5a2.5 2.5 0 0 1 0 5"/>',
};
const ic = (n, c) => '<svg class="ico' + (c ? " " + c : "") + '" viewBox="0 0 24 24" aria-hidden="true">' + (IC[n] || IC.more) + "</svg>";
// Значки событий и разделов проверки приходят с сервера эмодзи — показываем линейные
const EVI = { "✉️": "mail", "👤": "user", "💾": "cloud", "📦": "pkg", "🔄": "refresh", "🔍": "search", "🔐": "lock", "🙋": "userp", "🛡": "shield", "🩺": "check", "⚡": "zap" };
const SECI = { dns: "globe", ssl: "lock", mail: "send", svc: "server", backup: "cloud", res: "cpu", boxes: "in", other: "sliders" };
const plural = (n, a, b, c) => { const m10 = n % 10, m100 = n % 100; return m10 === 1 && m100 !== 11 ? a : m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14) ? b : c; };
// Пустой экран с картинкой и действием
// Рисунки для пустых экранов: свои сцены вместо значка в кольцах
const ILG = '<defs><linearGradient id="ilg" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="var(--acc)"/><stop offset="1" stop-color="var(--acc2)"/></linearGradient></defs>';
const ILSP = '<path class="ils" d="M128 22l2 6 6 2-6 2-2 6-2-6-6-2 6-2z"/><path class="ils s2" d="M30 30l1.5 4 4 1.5-4 1.5-1.5 4-1.5-4-4-1.5 4-1.5z"/><circle class="ils s3" cx="136" cy="74" r="2.5"/>';
const ILL = {
  mail: '<rect x="46" y="40" width="68" height="46" rx="8" fill="var(--card)" stroke="url(#ilg)" stroke-width="3"/><path d="M49 44l31 23 31-23" fill="none" stroke="url(#ilg)" stroke-width="3" stroke-linejoin="round"/><path class="ilf" d="M98 16l26-9-9 26-6-11z" fill="url(#ilg)"/><path d="M92 33c-6 4-12 5-18 3" fill="none" stroke="var(--acc2)" stroke-width="2" stroke-dasharray="3 4" stroke-linecap="round"/>',
  lock: '<path class="ilf" d="M80 18l28 11v20c0 19-12 31-28 37-16-6-28-18-28-37V29z" fill="url(#ilg)"/><path d="M68 52l8 8 17-18" fill="none" stroke="#fff" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/>',
  phone: '<rect class="ilf" x="62" y="16" width="36" height="70" rx="9" fill="var(--card)" stroke="url(#ilg)" stroke-width="3"/><rect x="68" y="25" width="24" height="44" rx="4" fill="url(#ilg)" opacity=".85"/><circle cx="80" cy="77" r="3" fill="var(--acc)"/><path d="M106 38a14 14 0 0 1 0 22M114 31a24 24 0 0 1 0 36" fill="none" stroke="var(--acc2)" stroke-width="3" stroke-linecap="round"/>',
  user: '<circle cx="64" cy="40" r="12" fill="var(--tint)" stroke="var(--acc)" stroke-width="2.5"/><path d="M42 82c0-14 10-22 22-22s22 8 22 22" fill="var(--tint)" stroke="var(--acc)" stroke-width="2.5"/><g class="ilf"><circle cx="94" cy="36" r="14" fill="url(#ilg)"/><path d="M68 84c0-16 12-26 26-26s26 10 26 26z" fill="url(#ilg)"/></g>',
  news: '<g class="ilf"><path d="M50 46h12l32-18v52L62 62H50a6 6 0 0 1-6-6V52a6 6 0 0 1 6-6z" fill="url(#ilg)"/><path d="M58 63l5 18h9l-4-18" fill="var(--acc)"/></g><path d="M104 44a12 12 0 0 1 0 16M112 36a22 22 0 0 1 0 32" fill="none" stroke="var(--acc2)" stroke-width="3" stroke-linecap="round"/>',
  chart: '<rect x="44" y="20" width="72" height="64" rx="10" fill="var(--card)" stroke="var(--line)" stroke-width="2"/><g class="ilf"><rect x="56" y="54" width="10" height="20" rx="3" fill="var(--acc)" opacity=".5"/><rect x="72" y="42" width="10" height="32" rx="3" fill="url(#ilg)"/><rect x="88" y="32" width="10" height="42" rx="3" fill="var(--acc2)"/></g>',
};
const ILK = { in: "mail", mail: "mail", lock: "lock", check: "lock", phone: "phone", user: "user", userp: "user", ticket: "user", news: "news", gauge: "chart", clock: "chart", globe: "chart" };
const illo = (k) => '<svg class="ill" viewBox="0 0 160 100" aria-hidden="true">' + ILG + '<ellipse cx="80" cy="54" rx="58" ry="40" fill="var(--tint)"/><ellipse class="ilsh" cx="80" cy="94" rx="34" ry="4" fill="var(--line)"/>' + ILL[k] + ILSP + "</svg>";
// Картинка из img/ (assets/app на сервере); пока её нет или не загрузилась — запасной рисунок
const pic = (k, alt) => '<span class="pic"><img src="img/' + k + '.webp" alt="" loading="lazy" onerror="this.parentNode.classList.add(\'none\')">' + (alt || "") + "</span>";
const empty = (icn, title, text, btn, pk) => '<div class="empty">' + (pk ? pic(pk, ILK[icn] ? illo(ILK[icn]) : '<div class="eic">' + ic(icn) + "</div>") : ILK[icn] ? illo(ILK[icn]) : '<div class="eic">' + ic(icn) + "</div>") + "<b>" + e(title) + '</b><div class="muted">' + text + "</div>" + (btn ? '<div class="btns">' + btn + "</div>" : "") + "</div>";
// Ошибка загрузки с понятным объяснением
const errBox = (msg, auth) => '<div class="card errb">' + (auth ? '<div class="eic bad">' + ic("lock") + "</div>" : pic("offline", '<div class="eic bad">' + ic("cloudoff") + "</div>")) + "<b>" + (auth ? "Сессия закончилась" : "Не получилось загрузить") + '</b><div class="muted">' + e(msg) + '</div><div class="btns"><button id="rt">' + ic("refresh") + "Повторить</button></div></div>";
// Переключатель: подпись, пояснение (готовый HTML), значок
const tgl = (id, title, sub, on, icn) => '<label class="tg"><span class="tl">' + (icn ? '<span class="tic">' + ic(icn) + "</span>" : "") + '<span class="tt">' + title + (sub ? "<small>" + sub + "</small>" : "") + '</span></span><input type="checkbox" data-tg="' + id + '"' + (on ? " checked" : "") + "><i></i></label>";
function onTg(root, map) {
  root.querySelectorAll("[data-ed]").forEach((a) => a.addEventListener("click", (ev) => { ev.preventDefault(); ev.stopPropagation(); Promise.resolve(map["ed_" + a.dataset.ed]()).catch(fail); }));
  root.querySelectorAll("[data-tg]").forEach((inp) => (inp.onchange = async () => {
    const on = inp.checked; inp.disabled = true; hap("s");
    let keep = false;
    try { keep = (await map[inp.dataset.tg](on)) !== false; } catch (x) { fail(x); }
    if (!keep) inp.checked = !on;
    inp.disabled = false;
  }));
}
// Числа «досчитываются», если человек не просил меньше движения
// Числа в плитках: первый раз — от нуля, при обновлении — плавно от прежнего значения с короткой вспышкой ▲/▼
const PREVN = {};
function countUp(root) {
  const still = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  root.querySelectorAll("[data-n]").forEach((el, i) => {
    const to = Number(el.dataset.n), suf = el.dataset.s || "", key = (TAB || "") + ":" + i, from = PREVN[key];
    PREVN[key] = to;
    if (still || !isFinite(to)) return;
    if (from === undefined ? !(to > 1) : from === to) return;
    const a = from === undefined ? 0 : from, t0 = performance.now(), dur = from === undefined ? 750 : 600;
    const step = (t) => { const k = Math.min(1, (t - t0) / dur); el.textContent = Math.round(a + (to - a) * (1 - Math.pow(1 - k, 3))) + suf; if (k < 1) requestAnimationFrame(step); };
    el.textContent = a + suf; requestAnimationFrame(step);
    if (from !== undefined) { el.classList.remove("nup", "ndn"); void el.offsetWidth; el.classList.add(to > from ? "nup" : "ndn"); }
  });
}
// Плавно к карточке и подсветить её
function jump(el) { if (!el) return; el.scrollIntoView({ behavior: "smooth", block: "start" }); el.classList.remove("flash"); void el.offsetWidth; el.classList.add("flash"); hap("s"); }
// Свайп строки влево — быстрые действия
let SWOPEN = null;
function swClose(el) { el.style.transform = ""; delete el.dataset.open; if (SWOPEN === el) SWOPEN = null; }
function bindSwipe(root) {
  root.querySelectorAll(".swc").forEach((el) => {
    let x0 = 0, y0 = 0, dx = 0, mode = "", base = 0;
    const W0 = () => el.previousElementSibling.offsetWidth;
    el.addEventListener("touchstart", (ev) => { x0 = ev.touches[0].clientX; y0 = ev.touches[0].clientY; dx = 0; mode = ""; base = el.dataset.open ? -W0() : 0; el.style.transition = "none"; if (SWOPEN && SWOPEN !== el) swClose(SWOPEN); }, { passive: true });
    el.addEventListener("touchmove", (ev) => {
      const mx = ev.touches[0].clientX - x0, my = ev.touches[0].clientY - y0;
      if (!mode) mode = Math.abs(mx) > 8 && Math.abs(mx) > Math.abs(my) ? "x" : Math.abs(my) > 8 ? "y" : "";
      if (mode !== "x") return;
      dx = mx; el.style.transform = "translateX(" + Math.max(-W0() - 24, Math.min(0, base + dx)) + "px)";
    }, { passive: true });
    el.addEventListener("touchend", () => {
      el.style.transition = "";
      if (mode !== "x") return;
      if (base + dx < -W0() / 2) { el.style.transform = "translateX(" + -W0() + "px)"; el.dataset.open = "1"; SWOPEN = el; hap("s"); } else swClose(el);
    });
  });
}
// Оформление: тема и цвет; храним в браузере или в хранилище MAX на устройстве
const ACC = { violet: ["#6366f1", "#a855f7", "#ec4899"], blue: ["#2563eb", "#06b6d4", "#0ea5e9"], teal: ["#0d9488", "#06b6d4", "#22c55e"], green: ["#059669", "#22c55e", "#84cc16"],
  amber: ["#d97706", "#f59e0b", "#ef4444"], orange: ["#f97316", "#ef4444", "#f59e0b"], red: ["#e11d48", "#f97316", "#be123c"], pink: ["#ec4899", "#8b5cf6", "#f43f5e"],
  indigo: ["#4338ca", "#6366f1", "#0ea5e9"], graphite: ["#334155", "#64748b", "#0f172a"] };
const ACCN = { violet: "фиолетовый", blue: "синий", teal: "бирюзовый", green: "зелёный", amber: "янтарный", orange: "оранжевый", red: "красный", pink: "розовый", indigo: "индиго", graphite: "графит" };
let PREF = { theme: "", acc: "violet", fs: "", dense: "", onb: 0 };
const rgba = (h, o) => "rgba(" + parseInt(h.slice(1, 3), 16) + "," + parseInt(h.slice(3, 5), 16) + "," + parseInt(h.slice(5, 7), 16) + "," + o + ")";
function applyPrefs() {
  const r = document.documentElement;
  const hr = new Date().getHours(), th = PREF.theme === "time" ? (hr >= 20 || hr < 7 ? "dark" : "light") : PREF.theme;
  if (th) r.dataset.theme = th; else delete r.dataset.theme;
  r.classList.toggle("dense", !!PREF.dense);
  document.body.style.zoom = { l: "1.12", xl: "1.25" }[PREF.fs] || "";
  for (const k of ["--acc", "--acc2", "--acc3", "--tint", "--glow"]) r.style.removeProperty(k);
  const a = ACC[PREF.acc] && ACC[PREF.acc].slice();
  const dk = th === "dark" || (!th && window.matchMedia && matchMedia("(prefers-color-scheme: dark)").matches);
  if (a && PREF.acc === "graphite" && dk) a[0] = "#94a3b8";
  if (a && PREF.acc !== "violet") { r.style.setProperty("--acc", a[0]); r.style.setProperty("--acc2", a[1]); r.style.setProperty("--acc3", a[2]); r.style.setProperty("--tint", rgba(a[0], 0.12)); r.style.setProperty("--glow", rgba(a[0], 0.45)); }
}
setInterval(() => { if (PREF.theme === "time") applyPrefs(); }, 600000);
async function loadPrefs() {
  let v = sget(LS, "jsm_pref");
  if (!v && W && W.DeviceStorage && INMAX()) {
    try { const r = await Promise.race([Promise.resolve(W.DeviceStorage.getItem("jsm_pref")).catch(() => null), new Promise((ok) => setTimeout(ok, 800))]); v = r && typeof r === "object" ? r.value : r; } catch (x) { /* хранилища нет */ }
  }
  try { if (v) PREF = Object.assign(PREF, JSON.parse(v)); } catch (x) { /* испорчено — по умолчанию */ }
  applyPrefs();
}
function savePrefs() {
  const v = JSON.stringify(PREF);
  sset(LS, "jsm_pref", v);
  try { if (W && W.DeviceStorage) Promise.resolve(W.DeviceStorage.setItem("jsm_pref", v)).catch(() => {}); } catch (x) { /* хранилища нет */ }
  applyPrefs();
}
// Отдельный экран поверх вкладки (выезжает справа, «Назад» — системной кнопкой MAX или вверху)
const RMO = () => !!(window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches);
function page(html, title, quiet) {
  if (wide()) document.querySelectorAll(".page").forEach((p) => p.close && p.close(true));
  const m = document.createElement("div");
  m.className = "page" + (quiet ? "" : " pin");
  m.innerHTML = '<div class="pghd"><button class="pgb" data-close>' + ic("chev", "back") + "Назад</button><b>" + e(title || "") + '</b></div><div class="pgc">' + html + "</div>";
  const close = (now) => {
    if (m.dataset.closing) return;
    m.dataset.closing = "1";
    const i = BACK.indexOf(close); if (i >= 0) BACK.splice(i, 1); syncBack();
    const fast = now === true || wide() || RMO();
    // Уходящая страница больше не «.page»: проверки ниже и в onclose её не видят
    const st = m.scrollTop; m.className = fast ? "" : "pgout"; m.scrollTop = st;
    if (fast) m.remove(); else setTimeout(() => m.remove(), 230);
    const rest = [...document.querySelectorAll(".page")];
    document.body.classList.toggle("noscroll", rest.length > 0);
    document.body.classList.toggle("split", wide() && rest.some((p) => !p.classList.contains("full")));
    if (m.onclose) m.onclose();
    if (!rest.length && TAB) markTab(TAB);
  };
  m.close = close;
  m.addEventListener("click", (ev) => { if (ev.target.closest("[data-close]")) close(); });
  document.body.appendChild(m); document.body.classList.add("noscroll"); document.body.classList.toggle("split", wide()); BACK.push(close); syncBack();
  return m;
}
// Страница-заглушка со скелетом, пока грузятся данные; gone() — её уже закрыли
function skPage(html, title) {
  const m = page(html, title);
  m.gone = () => !m.isConnected || !!m.dataset.closing;
  return m;
}
// Палец или мышь по графику: idxAt(x в единицах viewBox) → номер точки
function scrub(svg, idxAt, n, on) {
  if (!svg || !n) return;
  const vb = svg.viewBox.baseVal;
  const pick = (ev) => {
    const r = svg.getBoundingClientRect(); if (!r.width) return;
    const i = Math.max(0, Math.min(n - 1, idxAt(((ev.clientX - r.left) / r.width) * vb.width)));
    if (i !== svg._i) { svg._i = i; hap("s"); on(i); }
  };
  svg.addEventListener("pointerdown", (ev) => { svg._dn = true; pick(ev); });
  svg.addEventListener("pointermove", (ev) => { if (svg._dn || ev.pointerType === "mouse") pick(ev); });
  const up = () => { svg._dn = false; };
  svg.addEventListener("pointerup", up); svg.addEventListener("pointercancel", up); svg.addEventListener("pointerleave", up);
}
// Неделя по ящику: принято и отправлено рядом
function weekChart(days) {
  const W0 = 320, H = 100, n = days.length, bw = W0 / n, w = (bw - 12) / 2;
  const mx = niceMax(Math.max(1, ...days.map((x) => Math.max(x.in, x.out))));
  let h = '<svg class="scr" viewBox="0 0 ' + W0 + " " + (H + 16) + '" role="img" aria-label="Письма за неделю">';
  days.forEach((d, i) => {
    const x = i * bw, hi = (d.in / mx) * (H - 6), ho = (d.out / mx) * (H - 6);
    h += '<rect class="hl" data-i="' + i + '" x="' + x.toFixed(1) + '" y="0" width="' + bw.toFixed(1) + '" height="' + H + '" rx="8"/>' +
      '<rect x="' + (x + 5).toFixed(1) + '" y="' + (H - Math.max(hi, 1.5)).toFixed(1) + '" width="' + w.toFixed(1) + '" height="' + Math.max(hi, 1.5).toFixed(1) + '" rx="2.5" fill="var(--in)"/>' +
      '<rect x="' + (x + 7 + w).toFixed(1) + '" y="' + (H - Math.max(ho, 1.5)).toFixed(1) + '" width="' + w.toFixed(1) + '" height="' + Math.max(ho, 1.5).toFixed(1) + '" rx="2.5" fill="var(--out)"/>' +
      '<text x="' + (x + bw / 2).toFixed(1) + '" y="' + (H + 13) + '" font-size="9" text-anchor="middle" fill="var(--mute)">' + e(d.d) + "</text>";
  });
  return h + "</svg>";
}
const VIA = { app: "мини-приложение MAX", web: "сайт почты", imaps: "почта на устройстве (IMAP)", imap: "почта на устройстве (IMAP)", pop3s: "почта на устройстве (POP3)", submissions: "отправка писем", submission: "отправка писем", http: "веб-почта и облако", https: "веб-почта и облако", sieve: "фильтры и автоответ" };
const innerIp = (ip) => /^(10\.|172\.(1[6-9]|2\d|3[01])\.|192\.168\.|127\.|::1|fd)/.test(ip || "");
const isoTs = (t) => (Date.parse(t) || 0) / 1000;
// Подробности ящика: full — для администратора (неделя, входы, устройства), extra — кнопки под письмами
function moreHtml(d, full, extra) {
  let h = "";
  if (full) {
    const tin = d.days.reduce((a, x) => a + x.in, 0), tout = d.days.reduce((a, x) => a + x.out, 0);
    h += '<div class="card"><h2>Письма за неделю</h2>' + weekChart(d.days) + '<div class="legend"><span style="--c:var(--in)">принято</span><span style="--c:var(--out)">отправлено</span></div>' +
      '<div class="cd" data-wk>За 7 дней: принято <b>' + tin + "</b> · отправлено <b>" + tout + "</b> <span>· проведите по графику</span></div></div>";
  }
  h += '<div class="card"><h2>Последние письма</h2>' + (d.recent.length ? d.recent.map((x) => '<div class="ml' + (x.seen ? "" : " new") + '"><span class="md"></span><div class="t"><div class="mf"><span>' + e(x.from || "без отправителя") + '</span><span class="muted">' + ago(isoTs(x.ts)) + '</span></div><div class="ms">' + e(x.subj || "(без темы)") + "</div></div></div>").join("") : empty("in", "Писем пока нет", "Во «Входящих» пусто — новые письма появятся здесь.")) + (extra || "") + "</div>";
  if (full) {
    h += '<div class="card"><h2>Входы за 3 дня</h2>' + (d.logins.length ? d.logins.map((x) => '<div class="li" style="cursor:default"><span class="tic">' + ic(/sub/.test(x.via) ? "send" : /http/.test(x.via) ? "globe" : /sieve/.test(x.via) ? "sliders" : "mail") + '</span><div class="t"><div class="a">' + e(VIA[x.via] || x.via) + '</div><div class="muted">' + (innerIp(x.ip) ? "внутренний адрес " : "IP ") + e(x.ip) + " · " + ago(isoTs(x.ts)) + (x.n > 1 ? " · ×" + x.n : "") + "</div></div></div>").join("") : empty("lock", "Входов не было", "За 3 дня в ящик никто не входил.")) + "</div>";
    h += '<div class="card"><h2>Устройства</h2>' + (d.apps.length ? d.apps.map((x) => '<div class="li" style="cursor:default"><span class="tic">' + ic("phone") + '</span><div class="t"><div class="a">' + e(x.desc || "без названия") + '</div><div class="muted">пароль приложения' + (x.ts ? " · с " + fmtD(isoTs(x.ts)) : "") + "</div></div></div>").join("") : empty("phone", "Отдельных паролей нет", "Все устройства входят основным паролем. Свой пароль у телефона пригодится, если он потеряется.")) + "</div>";
  }
  return h;
}
function bindMore(el, d) {
  const svg = el.querySelector("svg.scr"), cd = el.querySelector("[data-wk]");
  if (!svg || !cd) return;
  const bw = 320 / d.days.length;
  scrub(svg, (x) => Math.floor(x / bw), d.days.length, (i) => {
    svg.querySelectorAll(".hl").forEach((r) => r.classList.toggle("on", Number(r.dataset.i) === i));
    const x = d.days[i]; cd.innerHTML = "<b>" + e(x.d) + "</b>: принято <b>" + x.in + "</b> · отправлено <b>" + x.out + "</b>";
  });
}
// Знакомство для нового пользователя: три экрана
function onboard(save) {
  // Знакомство — только при первом входе: отметка на сервере (хранилище в MAX бывает недоступно)
  if (save) { PREF.onb = 1; savePrefs(); ME.onb = true; call0("myonb").catch(() => null); }
  // [значок, два маленьких рядом, заголовок, текст, кнопка-действие, что она делает]
  const S = [["mail", "in", "disk", "Это ваш почтовый ящик", "Сколько места занято, сколько писем не прочитано, кто написал последним — всё на первом экране.", "", null],
    ["phone", "lock", "laptop", "Подключите телефон", "Во вкладке «Настройка» — по шагам для iPhone, Android и компьютера. Для телефона лучше отдельный пароль: если он потеряется, отключите только его.", "Открыть настройку", () => go("setup")],
    ["bell", "mail", "zap", "Новые письма — в MAX", "Бот пришлёт уведомление о каждом письме: от кого, тема и начало текста.", "Включить уведомления",
      async () => { const b = (await call("my")).box; if (!b.watch) await call("mywatch"); toast("Новые письма будут приходить в MAX"); if (TAB === "my") vMy(); }],
    ["pen", "reply", "clip", "Пишите письма прямо здесь", "Новое письмо, ответ, пересылка, вложения и папки — не выходя из MAX.", "Написать письмо", () => compose()]];
  if (ME && ME.web) S.splice(2, 1);
  let k = 0;
  const m = document.createElement("div"); m.className = "onb";
  const done = () => { m.remove(); if (save) { PREF.onb = 1; savePrefs(); } };
  const draw = () => {
    const x = S[k];
    m.innerHTML = '<button class="onsk" id="osk">Пропустить</button><div class="onc"><div class="onill"><div class="eic big">' + ic(x[0]) + '</div><i class="b1">' + ic(x[1]) + '</i><i class="b2">' + ic(x[2]) + "</i></div><h2>" + x[3] + '</h2><p class="muted">' + x[4] + '</p><div class="dots">' +
      S.map((_, i) => "<i" + (i === k ? ' class="on"' : "") + "></i>").join("") + '</div><button class="wide" id="onx">' + (k < S.length - 1 ? "Далее" : "Готово") + "</button>" +
      (x[5] && !PREVIEW ? '<button class="act2" id="ona">' + x[5] + "</button>" : "") + "</div>";
    m.querySelector("#osk").onclick = done;
    m.querySelector("#onx").onclick = () => { hap("s"); if (k < S.length - 1) { k++; draw(); } else done(); };
    const a = m.querySelector("#ona");
    if (a) a.onclick = () => { hap("s"); done(); Promise.resolve().then(x[6]).catch(fail); };
  };
  draw(); document.body.appendChild(m);
}
// QR-код ссылки-приглашения
async function qrSheet(link) {
  let r;
  try { r = await call("adm_qr", { text: link }); } catch (x) { return fail(x); }
  const svg = String(r.svg || ""), i = svg.indexOf("<svg");
  const m = sheet("<h3>" + ic("qr") + " QR-код приглашения</h3><p class=\"muted\">Пользователь наводит камеру телефона — откроется бот MAX, и ящик создастся сразу. Можно распечатать или показать с экрана.</p>" +
    '<div class="qr">' + (i >= 0 ? svg.slice(i) : "") + '</div><div class="link" style="text-align:center">' + e(link) + '</div><div class="btns"><button id="c1">' + ic("copy") + 'Копировать ссылку</button><button class="sec" id="s1">' + ic("share") + "Поделиться</button></div>");
  m.querySelector("#c1").onclick = () => copyText(link, "Ссылка скопирована");
  m.querySelector("#s1").onclick = () => share("Почтовый ящик на " + ME.host + ": откройте ссылку в MAX, бот создаст ящик.", link);
}
const dur = (sec) => { sec = Math.max(0, Math.floor(sec)); const d = Math.floor(sec / 86400), hh = Math.floor((sec % 86400) / 3600), mm = Math.floor((sec % 3600) / 60); return d ? d + " дн." + (hh ? " " + hh + " ч" : "") : hh ? hh + " ч " + mm + " мин" : mm + " мин"; };
// Полоска хода для действий, которые идут дольше секунды
const QUIET = ["adm_users", "myqr", "reglinkchk", "regmeta", "regcheck", "regsug", "me", "dash", "adm_health", "adm_events", "boxes", "adm_users", "my", "box", "adm_jobst", "my_more", "box_more", "myfolders", "mymails"];
const BUSYTXT = { adm_regok: "Создаю ящик…", adm_pass: "Меняю пароль…", mypass: "Меняю пароль…", myapp: "Создаю пароль для телефона…", adm_invadd: "Создаю приглашение…", adm_send: "Сохраняю…", profile: "Готовлю профиль…", adm_boxadd: "Создаю ящик…", mysig: "Сохраняю подпись…", adm_regmode: "Сохраняю…", mymail: "Открываю письмо…", mymailact: "Секунду…", regdo: "Создаю ящик…", reglink: "Проверяю…", myclean: "Удаляю письма…", myappdel: "Отключаю устройство…", mynotme: "Меняю пароль…", myask: "Отправляю…", myqr: "Готовлю QR-код…", mywprefs: "Сохраняю…", myschedx: "Секунду…" };
const JOBTXT = { health: "Запускаю проверку…", testsend: "Проверяю Яндекс и Mail.ru…", testru: "Проверяю Яндекс и Mail.ru…", backup: "Запускаю бэкап…", synccerts: "Передаю сертификаты…", sslrenew: "Продлеваю сертификат…", update: "Запускаю обновление…", selfupdate: "Запускаю обновление JS Mail…" };
let BUSYN = 0;
function busyOn(action, args) {
  if (QUIET.includes(action)) return null;
  const txt = action === "adm_job" ? JOBTXT[args.job] : action === "adm_mb" ? ({ copy: "Запускаю копирование…", app_add: "Создаю пароль…", log: "Читаю журнал…", sig: "Сохраняю подпись…", folders: "" }[args.op] || "Секунду…") : BUSYTXT[action];
  const st = { shown: false };
  st.tm = setTimeout(() => {
    st.shown = true; BUSYN++;
    let b = $("#busy"); if (!b) { b = document.createElement("div"); b.id = "busy"; document.body.appendChild(b); }
    b.innerHTML = "<span>" + e(txt || "Секунду…") + "</span><i></i>"; b.classList.add("on");
  }, 600);
  return st;
}
function busyOff(st) { if (!st) return; clearTimeout(st.tm); if (st.shown && --BUSYN <= 0) { BUSYN = 0; const b = $("#busy"); if (b) b.classList.remove("on"); } }
// «Потяните вниз, чтобы обновить»
(function () {
  // В MAX (Android) система забирает жест у страницы и шлёт touchcancel — поэтому тянем сами:
  // touchmove не пассивный и гасит прокрутку, пока тянем вниз от самого верха; отмена = отпускание
  let y0 = null, dy = 0, busy = false, pg = null, buzz = false;
  const ind = document.createElement("div"); ind.id = "ptr";
  ind.innerHTML = '<span class="pi">' + ic("refresh") + '</span><span class="pt">Потяните, чтобы обновить</span>'; document.body.appendChild(ind);
  const pi = ind.querySelector(".pi"), pt = ind.querySelector(".pt");
  const top = () => { const a = document.querySelectorAll(".page"); return a.length ? a[a.length - 1] : null; };
  const scTop = () => (pg ? pg.scrollTop : Math.max(window.scrollY, document.documentElement.scrollTop, document.body.scrollTop));
  const hide = () => { ind.classList.remove("on", "spin", "ready"); ind.style.transform = ""; };
  document.addEventListener("touchstart", (ev) => {
    if (busy || ev.touches.length > 1) { y0 = null; return; }
    pg = BACK.length ? top() : null;
    const ok = pg ? !!pg.refresh && !document.querySelector(".modal") : !BACK.length && TAB && !document.querySelector(".modal");
    y0 = ok && scTop() <= 0 ? ev.touches[0].clientY : null; dy = 0; buzz = false;
  }, { passive: true });
  document.addEventListener("touchmove", (ev) => {
    if (y0 === null) return;
    dy = ev.touches[0].clientY - y0;
    if (dy <= 0 || scTop() > 0) { if (dy < -10) y0 = null; hide(); return; }
    if (ev.cancelable) ev.preventDefault();
    const k = Math.min(dy, 140) * 0.6;
    ind.classList.add("on"); ind.classList.toggle("ready", dy > 80);
    ind.style.transform = "translate(-50%," + (k - 64) + "px)";
    pi.style.transform = "rotate(" + Math.round(dy * 2.4) + "deg)";
    pt.textContent = dy > 80 ? "Отпустите — обновлю" : "Потяните, чтобы обновить";
    if (dy > 80 && !buzz) { buzz = true; hap("s"); }
  }, { passive: false });
  const end = () => {
    if (y0 === null) return;
    const go2 = dy > 80; y0 = null;
    if (!go2) return hide();
    busy = true; hap("i", "medium");
    ind.classList.add("spin"); ind.style.transform = "translate(-50%,14px)"; pi.style.transform = ""; pt.textContent = "Обновляю…";
    Promise.resolve().then(() => (pg ? pg.refresh() : go(TAB))).catch(() => {}).finally(() => setTimeout(() => { busy = false; hide(); }, 350));
  };
  document.addEventListener("touchend", end);
  document.addEventListener("touchcancel", end);
  // «Обновлено в …» внизу экрана — по нажатию тоже обновляет
  document.addEventListener("click", (ev) => { const u = ev.target.closest(".upd"); if (u && TAB && !busy) { hap("s"); u.classList.add("spin"); go(TAB); } });
})();
// Смахнуть влево-вправо — соседняя вкладка
(function () {
  let x0 = null, y0 = 0, t0 = 0;
  const skip = (el) => !!el.closest(".seg,.swc,svg,input,textarea,select,.chips,.accs,.modal,.page,.tabs,.mcard,.tiles,[data-noswipe]");
  document.addEventListener("touchstart", (ev) => {
    const t = ev.touches[0];
    x0 = BACK.length || !TAB || ev.touches.length > 1 || wide() || t.clientX < 24 || t.clientX > window.innerWidth - 24 || skip(ev.target) ? null : t.clientX;
    y0 = t.clientY; t0 = Date.now();
  }, { passive: true });
  document.addEventListener("touchend", (ev) => {
    if (x0 === null) return;
    const t = ev.changedTouches[0], dx = t.clientX - x0, dy = t.clientY - y0; x0 = null;
    if (Date.now() - t0 > 700 || Math.abs(dx) < 70 || Math.abs(dy) > Math.abs(dx) * 0.6) return;
    const order = [...document.querySelectorAll(".tabs button")].map((b) => b.dataset.t).filter((x) => VIEWS[x] && VIEWS[x][2]), i = order.indexOf(TAB) + (dx < 0 ? 1 : -1);
    if (i >= 0 && i < order.length) { hap("s"); go(order[i]); }
  }, { passive: true });
})();
// Нижняя шторка с кнопкой назад к предыдущей
function subSheet(html, back) {
  const m = sheet(html);
  if (back) { const b = document.createElement("button"); b.className = "sec"; b.textContent = "← Назад"; b.onclick = () => { m.close(); back(); }; m.querySelector(".sheet > .btns:last-child").prepend(b); }
  return m;
}

// ---------- Задания на сервере: запуск и ход
const JOBN = { update: "Обновление контейнеров", selfupdate: "Обновление JS Mail", backup: "Бэкап", health: "Проверка сервера", testsend: "Тест доставки", testru: "Яндекс и Mail.ru", sslrenew: "Продление SSL", synccerts: "Сертификаты", rollback: "Откат контейнеров", install: "Применение настроек", ncapps: "Приложения Nextcloud", wmrc: "Переход на Roundcube", wmnc: "Переход на Nextcloud" };
const JOBASK = { backup: "Сделать бэкап сейчас? Почта остановится примерно на минуту.",
  update: "Обновить контейнеры? Сначала делается бэкап, при сбое — автооткат. Почта и сайты будут недоступны несколько минут.",
  selfupdate: "Обновить JS Mail до новой версии? Панель перезапустится." };
async function runJob(job) {
  if (JOBASK[job] && !(await ask(JOBASK[job]))) return;
  const r = await call("adm_job", { job: job });
  toast(r.message || "Запущено");
  if (r.track) { if (TAB === "dash") vDash(); else go("dash"); }
}
let JOBT = null;
function jobHtml(j) {
  if (!j) return "";
  const el = Math.max(0, (j.end || j.now || 0) - j.t0), name = JOBN[j.act] || "Задание";
  const sec = (x) => (x < 60 ? x + " с" : Math.floor(x / 60) + " мин " + (x % 60) + " с");
  if (j.state === "queued" || j.state === "run") {
    const p = j.total ? Math.min(100, Math.round(((j.n - 0.5) * 100) / j.total)) : 0;
    return '<div class="jp"><div class="jt"><span>' + e(name) + '</span><span class="muted">' + sec(el) + "</span></div>" +
      '<div class="muted">' + (j.state === "queued" ? "Запускаю…" : j.total ? "Шаг " + j.n + " из " + j.total + (j.step ? ": " + e(j.step) : "") : e(j.step || "Выполняется…")) + "</div>" +
      '<div class="bar' + (j.total ? "" : " ind") + '"><i style="width:' + Math.max(4, p) + '%"></i></div>' + (j.offline ? '<div class="muted" style="margin-top:6px">Связь с сервером прервалась — службы перезапускаются, жду…</div>' : "") + "</div>";
  }
  if (j.state === "fail") return '<div class="jp fail"><div class="jt"><span>' + ic("x") + " " + e(name) + ' — ошибка</span></div><div class="muted">' + e(j.msg || "Подробности — в сообщении бота в MAX.") + "</div></div>";
  return '<div class="jp ok"><div class="jt"><span>' + ic("ok") + " " + e(name) + ' — готово</span><span class="muted">за ' + sec(el) + "</span></div>" +
    (j.act === "selfupdate" ? '<div class="btns"><button data-reload>' + ic("refresh") + "Перезапустить панель</button></div>" : "") + "</div>";
}
const jobLive = (j) => !!j && (j.state === "queued" || j.state === "run");
// Следим за заданием, пока открыт «Обзор»: ход — в карточке, итог — всплывашкой
function trackJob() {
  if (JOBT) return;
  let miss = 0, last = null;
  const t0 = Date.now();
  const tick = async () => {
    const box = $("#jobbox");
    if (TAB !== "dash" || !box || Date.now() - t0 > 3600e3) { JOBT = null; return; }
    let j;
    try { j = (await call("adm_jobst")).job; miss = 0; } catch (x) { miss++; j = last ? Object.assign({}, last, { offline: true }) : null; }
    const box2 = $("#jobbox");
    if (j && box2) { if (!j.offline) last = j; box2.innerHTML = jobHtml(j); bindJob(box2); }
    if (j && !jobLive(j)) {
      JOBT = null;
      if (j.state === "fail") toast((JOBN[j.act] || "Задание") + ": ошибка", true); else toast((JOBN[j.act] || "Задание") + " — готово");
      if (["update", "wmrc", "wmnc"].includes(j.act)) setTimeout(() => { if (TAB === "dash") vDash(); }, 1500);
      return;
    }
    JOBT = setTimeout(tick, miss ? 6000 : 3000);
  };
  JOBT = setTimeout(tick, 1500);
}
function bindJob(root) { root.querySelectorAll("[data-reload]").forEach((b) => (b.onclick = () => location.reload())); }

// Быстрые действия: кнопка «+»
function quick() {
  const it = [["userp", "Новый ящик", "адрес, имя и квота — пароль сразу", newBox], ["ticket", "Приглашение", "ссылка или QR-код для пользователей", newInvite],
    ["check", "Проверить сервер", "итог придёт в MAX", () => runJob("health")], ["send", "Тест доставки", "примут ли Яндекс и Mail.ru", () => runJob("testsend")],
    ["cloud", "Бэкап сейчас", "почта остановится примерно на минуту", () => runJob("backup")]];
  const m = sheet('<h3>Быстрые действия</h3><div class="qa">' + it.map((x, i) => '<button data-q="' + i + '"><span class="tic">' + ic(x[0]) + "</span><span>" + x[1] + "<small>" + x[2] + "</small></span></button>").join("") + "</div>");
  m.querySelectorAll("[data-q]").forEach((b) => (b.onclick = () => { m.close(); Promise.resolve().then(it[Number(b.dataset.q)][3]).catch(fail); }));
}
// Шапка на компьютере
let BOXQ = "", BFLT = "";
function boxFilter() {
  const q = BOXQ.trim().toLowerCase();
  let n = 0;
  document.querySelectorAll('#main[data-v=boxes] .swr, #main[data-v=boxes] .btab tbody tr').forEach((r) => {
    r.hidden = (!!q && !r.textContent.toLowerCase().includes(q)) || (!!BFLT && !(r.dataset.f || "").split(" ").includes(BFLT));
    if (!r.hidden) n++;
  });
  const z = $("#bnone"); if (z) z.hidden = n > 0;
}
// Признаки ящика для быстрых фильтров: почти полный, не заходил, не отправляет
const boxFlags = (b) => [b.q > 0 && pct(b.used, b.q) >= 80 ? "full" : "", seenBest(b.seen) ? "" : "nolog", b.send ? "" : "nosend"].filter(Boolean).join(" ");
// Сортировка таблицы ящиков: a — адрес, u — место, s — последний вход
let BSORT = { k: "a", d: 1 };
function boxTable(list) {
  const key = (b) => BSORT.k === "u" ? (b.q > 0 ? b.used / b.q : 0) * 1e12 + b.used : BSORT.k === "s" ? ((seenBest(b.seen) || [0])[0] || 0) : b.a.toLowerCase();
  const l = list.slice().sort((x, y) => { const a = key(x), b = key(y); return (a < b ? -1 : a > b ? 1 : 0) * BSORT.d; });
  const th = (k, t) => '<th data-s="' + k + '">' + t + (BSORT.k === k ? ic(BSORT.d > 0 ? "up" : "down") : "") + "</th>";
  return '<table class="btab"><thead><tr><th class="cb"><input type="checkbox" id="ball" aria-label="Выбрать все"></th>' + th("a", "Ящик") + th("u", "Место") + th("s", "Последний вход") + "<th>Ограничения</th></tr></thead><tbody>" +
    l.map((b) => {
      const p = pct(b.used, b.q), sb = seenBest(b.seen);
      return '<tr data-a="' + e(b.a) + '" data-f="' + boxFlags(b) + '"><td class="cb"><input type="checkbox" data-c="' + e(b.a) + '" aria-label="Выбрать ' + e(b.a) + '"></td>' +
        '<td><div class="bt1">' + avatar(b.name, b.a, b.ph) + '<div style="min-width:0"><b>' + e(b.a) + "</b>" + (b.name || b.user ? '<div class="muted">' + (b.user ? MXI(b.user) + " " : "") + e(b.name || "") + "</div>" : "") + "</div></div></td>" +
        "<td>" + (b.q > 0 ? '<div class="bar"><i class="' + barCls(p) + '" style="width:' + p + '%"></i></div><div class="muted">' + fmtB(b.used) + " из " + fmtB(b.q) + " · " + p + "%</div>" : '<div class="bar inf"></div><div class="muted">' + fmtB(b.used) + " · без ограничения</div>") + "</td>" +
        "<td>" + (sb ? ago(sb[0]) : '<span style="color:var(--warn)">не заходил</span>') + "</td>" +
        // Статус — только когда что-то не так: зелёная плашка у каждой строки лишь шумит
        "<td>" + (b.send ? "" : '<span class="pill bad">не отправляет</span>') + "</td></tr>";
    }).join("") + "</tbody></table>";
}
function bindBoxTable(M, d) {
  const sel = () => [...M.querySelectorAll("[data-c]:checked")].map((x) => x.dataset.c);
  const bulk = M.querySelector("#bulk");
  const upd = () => {
    const n = sel().length;
    bulk.hidden = !n; M.querySelector("#bseln").textContent = "Выбрано: " + n;
    M.querySelectorAll("tbody tr").forEach((r) => r.classList.toggle("chk", !!r.querySelector("[data-c]:checked")));
    const all = M.querySelector("#ball"), vis = [...M.querySelectorAll("tbody tr:not([hidden]) [data-c]")];
    all.checked = vis.length > 0 && vis.every((x) => x.checked); all.indeterminate = n > 0 && !all.checked;
  };
  M.querySelectorAll("[data-c]").forEach((c) => { c.onclick = (ev) => ev.stopPropagation(); c.onchange = upd; });
  M.querySelectorAll("td.cb").forEach((td) => (td.onclick = (ev) => { ev.stopPropagation(); if (ev.target.tagName !== "INPUT") { const c = td.querySelector("input"); c.checked = !c.checked; upd(); } }));
  M.querySelector("#ball").onchange = (ev) => { M.querySelectorAll("tbody tr:not([hidden]) [data-c]").forEach((x) => (x.checked = ev.target.checked)); upd(); };
  M.querySelectorAll("th[data-s]").forEach((h) => (h.onclick = () => { const k = h.dataset.s; BSORT = { k: k, d: BSORT.k === k ? -BSORT.d : k === "a" ? 1 : -1 }; hap("s"); vBoxes(d); }));
  M.querySelector("#bclr").onclick = () => { M.querySelectorAll("[data-c]").forEach((x) => (x.checked = false)); upd(); };
  const each = async (list, fn, okText) => {
    let ok = 0, bad = 0;
    for (const a of list) { try { await fn(a); ok++; } catch (x) { bad++; } }
    toast(okText + ": " + ok + (bad ? " · не вышло: " + bad : ""), bad > 0 && !ok);
    vBoxes();
  };
  M.querySelector("#bq").onclick = () => {
    const list = sel(); if (!list.length) return;
    const s = sheet("<h3>" + ic("gauge") + " Размер ящиков</h3><div class=\"muted\">Для " + list.length + " " + plural(list.length, "ящика", "ящиков", "ящиков") + ": " + list.slice(0, 4).map(e).join(", ") + (list.length > 4 ? " и др." : "") + '</div><div id="bqp" style="margin-top:10px"></div><div class="btns"><button id="bqs">' + ic("check") + "Применить</button></div>");
    const qp = qPicker(s.querySelector("#bqp"), null, null);
    s.querySelector("#bqs").onclick = () => { const q = qp.val(); if (!Number.isInteger(q)) return toast("Выберите размер", true); s.close(); each(list, (a) => mbcall(a, "quota", { gb: q }), "Размер изменён"); };
  };
  M.querySelector("#bsend").onclick = async () => {
    const list = sel(); if (!list.length) return;
    if (!(await ask("Запретить отправку писем для " + list.length + " " + plural(list.length, "ящика", "ящиков", "ящиков") + "? Принимать почту они продолжат."))) return;
    each(list, (a) => call("adm_send", { addr: a, on: false }), "Отправка запрещена");
  };
  M.querySelector("#bsendon").onclick = () => { const list = sel(); if (list.length) each(list, (a) => call("adm_send", { addr: a, on: true }), "Отправка разрешена"); };
}
function hdrX() {
  const x = $("#hx"); if (!x) return;
  const adm = admMode();
  x.innerHTML = (adm ? '<label class="hs">' + ic("search") + '<input id="hsq" type="search" placeholder="Найти ящик…" autocomplete="off"></label>' +
    '<button class="hb" id="hck" title="Проверить сервер — итог придёт в MAX">' + ic("check") + "<span>Проверить</span></button>" +
    '<button class="hb hbl" id="hbell" title="Проблем нет">' + ic("bell") + '<i id="hbn" hidden></i></button>' : "") +
    '<button class="hb" id="hrf" title="Обновить">' + ic("refresh") + "</button>" +
    (adm ? '<button class="hb pri" id="hnew" title="Новый ящик, приглашение, проверка, тест доставки, бэкап">' + ic("plus") + "<span>Создать</span></button>"
      : ME && ME.box && !PREVIEW ? '<button class="hb" id="hml" title="Все письма">' + ic("in") + '<span>Почта</span></button><button class="hb pri" id="hcw" title="Новое письмо">' + ic("pen") + "<span>Написать</span></button>" : "");
  $("#hrf").onclick = () => { if (TAB) go(TAB); };
  if (!adm) {
    if ($("#hml")) $("#hml").onclick = () => mailsPage();
    if ($("#hcw")) $("#hcw").onclick = () => compose();
    return;
  }
  const q = $("#hsq");
  q.value = BOXQ;
  q.oninput = async () => { BOXQ = q.value; if (TAB !== "boxes") { await go("boxes"); q.focus(); } boxFilter(); };
  q.onkeydown = (ev) => { if (ev.key === "Escape") { q.value = ""; BOXQ = ""; boxFilter(); q.blur(); } };
  $("#hck").onclick = () => runJob("health").catch(fail);
  $("#hnew").onclick = quick;
  $("#hbell").onclick = async () => { if (TAB !== "dash") await go("dash"); const h = $("#hcard"); if (h) jump(h); };
}
// Точка у логотипа: зелёная пульсирует — всё хорошо, красная — есть проблемы, жёлтая — проверка не шла
function pulse(kind) {
  const k = kind === "bad" ? "bad" : kind === "ok" ? "ok" : "warn";
  for (const host of [$("#tabs .sbh"), $("#hd")]) {
    if (!host) continue;
    let d = host.querySelector(".lpd");
    if (!d) { d = document.createElement("i"); d.className = "lpd"; host.appendChild(d); }
    d.className = "lpd " + k; d.title = k === "ok" ? "Сервер в порядке" : k === "bad" ? "Есть проблемы — смотрите «Проверку»" : "Проверка ещё не выполнялась";
  }
}
function hbell(n, kind) {
  if (admMode()) pulse(n ? "bad" : kind);
  const b = $("#hbell"), i = $("#hbn"); if (!b || !i) return;
  i.hidden = !n; i.textContent = n > 9 ? "9+" : String(n || "");
  b.classList.toggle("bad", !!n);
  b.title = n ? n + " " + plural(n, "проблема", "проблемы", "проблем") + " — открыть «Проверку»" : kind === "ok" ? "Проблем нет" : "Проверка ещё не выполнялась";
}
// Длинный список в карточке: первые n строк и кнопка «Ещё N»
function moreRows(card, n) {
  if (!card) return;
  const rows = [...card.querySelectorAll(":scope > .li")];
  if (rows.length <= n + 1) return;
  rows.slice(n).forEach((r) => (r.hidden = true));
  const b = document.createElement("button");
  b.className = "sec morer"; b.innerHTML = ic("down") + "Ещё " + (rows.length - n);
  b.onclick = () => { rows.forEach((r) => (r.hidden = false)); b.remove(); };
  card.appendChild(b);
}
// Ленты кнопок, которые не влезают по ширине: край тает, пока есть что прокрутить
function segFade(el) { el.classList.toggle("ovf", el.scrollWidth > el.clientWidth + 4); el.classList.toggle("end", el.scrollLeft + el.clientWidth >= el.scrollWidth - 4); }
let segRaf = 0;
const segAll = () => { segRaf = 0; document.querySelectorAll(".seg:not(.fit), .tabsx").forEach(segFade); };
new MutationObserver(() => { if (!segRaf) segRaf = requestAnimationFrame(segAll); }).observe(document.body, { childList: true, subtree: true });
document.addEventListener("scroll", (ev) => { const t = ev.target; if (t && t.classList && (t.classList.contains("seg") || t.classList.contains("tabsx"))) segFade(t); }, true);
window.addEventListener("resize", () => { if (!segRaf) segRaf = requestAnimationFrame(segAll); });
// Тихое обновление «Обзора» и «Событий» на компьютере раз в минуту, если ничего не открыто
setInterval(async () => {
  if (!wide() || !ME || document.hidden || !["dash", "events"].includes(TAB)) return;
  if (document.querySelector(".modal, .page") || (document.activeElement && /INPUT|TEXTAREA|SELECT/.test(document.activeElement.tagName))) return;
  const t = TAB, y = window.scrollY, n = go.n;
  try { await VIEWS[t][2](); if (go.n !== n) { if (go.ok === go.n) go(TAB); } else window.scrollTo(0, y); } catch (x) { /* в следующий раз */ }
}, 60000);
function fab(on) {
  let b = $("#fab");
  if (!b) { b = document.createElement("button"); b.id = "fab"; b.className = "fab"; b.setAttribute("aria-label", "Быстрые действия"); b.title = "Новый ящик, приглашение, проверка, тест доставки, бэкап"; b.innerHTML = ic("plus") + "<span>Создать</span>"; b.onclick = quick; document.body.appendChild(b); }
  b.hidden = !on;
}
// Текст бота (HTML MAX) → безопасный HTML: только b, i, u, s, code, pre и ссылки https
function botHtml(t) {
  const d = new DOMParser().parseFromString("<div>" + String(t || "") + "</div>", "text/html").body.firstChild, out = document.createElement("div");
  const walk = (src, dst) => src.childNodes.forEach((n) => {
    if (n.nodeType === 3) { dst.appendChild(document.createTextNode(n.textContent)); return; }
    if (n.nodeType !== 1) return;
    const tg = n.tagName.toLowerCase();
    let x = null;
    if (["b", "strong", "i", "em", "u", "s", "code", "pre"].includes(tg)) x = document.createElement(tg);
    else if (tg === "a" && /^https:\/\//.test(n.getAttribute("href") || "")) { x = document.createElement("a"); x.href = n.getAttribute("href"); }
    if (x) { walk(n, x); dst.appendChild(x); } else walk(n, dst);
  });
  if (d) walk(d, out);
  return out.innerHTML;
}
// Экран бота в мини-приложении: текст и кнопки как в MAX
function botPage(p, title) {
  const m = page('<div id="bpg">' + SK.card(4) + "</div>", title || "Управление");
  const box = m.querySelector("#bpg");
  let cur = p;
  const render = (r) => {
    const sc = r.scr;
    if (!sc) { box.innerHTML = '<div class="card">' + empty("check", r.note || "Готово", "Итог операции придёт в бот MAX.") + "</div>"; return; }
    const lines = String(sc.text || "").split("\n").filter((l) => !/━━━/.test(l));
    const crumb = /^<i>.*›<\/i>$/.test(lines[0] || "") ? lines.shift() : "";
    const head = lines.shift() || "";
    const rows = ((sc.attachments || [])[0] || { payload: { buttons: [] } }).payload.buttons || [];
    box.innerHTML = '<div class="card bscr">' + (crumb ? '<div class="muted" style="font-size:12px;margin-bottom:2px">' + botHtml(crumb) + "</div>" : "") + '<div class="bsh">' + botHtml(head) + '</div><div class="bst">' + botHtml(lines.join("\n").replace(/^\n+/, "")) + "</div></div>" +
      (rows.length ? '<div class="bkb">' + rows.map((row) => '<div class="bkr">' + row.filter((b) => b.type !== "open_app").map((b) =>
        '<button class="' + (/^(⬅️|↩️|🏠|✖|🔄)/.test(b.text) ? "sec" : "") + '" data-bt="' + e(b.type) + '" data-bp="' + e(b.payload || b.url || "") + '">' + e(b.text) + "</button>").join("") + "</div>").join("") + "</div>" : "");
    box.querySelectorAll("[data-bp]").forEach((b) => (b.onclick = () => press(b.dataset.bt, b.dataset.bp)));
  };
  const ask = (w) => {
    box.innerHTML = '<div class="card bscr"><div class="bsh">' + ic("pen") + ' <b>Жду ответ</b></div><div class="bst">' + e(w.prompt) + '</div><textarea id="bwt" rows="3" placeholder="Ваш ответ"></textarea><div class="btns"><button id="bws">' + ic("send") + 'Отправить</button><button class="sec" id="bwc">Отмена</button></div></div>';
    const tx = box.querySelector("#bwt"); setTimeout(() => tx.focus(), 200);
    box.querySelector("#bwc").onclick = () => run(cur);
    box.querySelector("#bws").onclick = async () => {
      const b = box.querySelector("#bws"); b.disabled = true;
      try { const r = await call("adm_botwait", { kind: w.kind, arg: w.arg, text: tx.value }); if (r.note) toast(r.note); render(r); } catch (x) { fail(x); b.disabled = false; }
    };
  };
  const press = (t, v) => {
    hap("s");
    if (t === "link") return openLink(v);
    if (/^u\//.test(v)) { m.close(); return go(ME.box ? "my" : "setup"); }
    run(v);
  };
  const run = async (v) => {
    try {
      const r = await call("adm_bot", { p: v });
      if (r.wait) return ask(r.wait);
      if (r.note) toast(r.note);
      if (r.scr) cur = v;
      if (r.scr || !box.querySelector(".bscr")) render(r);
      m.querySelector(".pgc").scrollTop = 0;
    } catch (x) { fail(x); }
  };
  m.refresh = () => run(cur);
  run(p);
  return m;
}
// Добавить почтовый домен
function domainAdd() {
  const m = sheet("<h3>" + ic("globe") + ' Новый почтовый домен</h3><p class="muted">Например, example.org. Сервер подключит домен к почте и пришлёт в бот MAX DNS-записи, которые нужно добавить у регистратора домена.</p><input id="dna" autocapitalize="off" autocomplete="off" spellcheck="false" placeholder="example.org"><div class="btns"><button class="big" id="dns">' + ic("plus") + "Добавить домен</button></div>");
  const i = m.querySelector("#dna"); setTimeout(() => i.focus(), 250);
  m.querySelector("#dns").onclick = async () => {
    const v = i.value.trim().toLowerCase().replace(/^@/, "");
    if (!/^[a-z0-9.-]+\.[a-z]{2,}$/.test(v)) return toast("Это не похоже на домен", true);
    const b = m.querySelector("#dns"); b.disabled = true;
    try { await call("adm_botwait", { kind: "domadd", arg: "", text: v }); m.close(); hap("n", "success"); toast("Добавляю " + v + " — DNS-записи придут в бот"); } catch (x) { fail(x); b.disabled = false; }
  };
}
// Выпадающие списки — в стиле приложения: кнопка и шторка с вариантами вместо системного окна.
// Один вариант — просто текст. Значение остаётся в скрытом <select>, код работает с ним как раньше.
function upSel(sel) {
  if (sel.dataset.up) return;
  sel.dataset.up = "1";
  const b = document.createElement("button");
  b.type = "button"; b.className = "fsel";
  const one = () => sel.options.length < 2;
  const lab = () => { const o = sel.options[sel.selectedIndex]; b.disabled = one(); b.classList.toggle("one", one()); b.innerHTML = "<span>" + e(o ? o.text : "—") + "</span>" + (one() ? "" : ic("chev", "dn")); };
  sel.hidden = true; sel.after(b); lab();
  sel.addEventListener("change", lab);
  b.onclick = () => {
    const m = sheet("<h3>" + e(sel.dataset.t || "Выберите") + '</h3><div class="fopts">' + [...sel.options].map((o, i) =>
      '<button type="button" class="' + (i === sel.selectedIndex ? "on" : "") + '" data-i="' + i + '"><span>' + e(o.text) + "</span>" + (i === sel.selectedIndex ? ic("check") : "") + "</button>").join("") + "</div>");
    m.querySelectorAll("[data-i]").forEach((x) => (x.onclick = () => { sel.selectedIndex = Number(x.dataset.i); sel.dispatchEvent(new Event("change", { bubbles: true })); hap("s"); m.close(); }));
  };
}
new MutationObserver(() => document.querySelectorAll("select:not([data-up])").forEach(upSel)).observe(document.documentElement, { childList: true, subtree: true });
// Выбор размера ящика: кнопки 1…100 ГБ, «без ограничения», «другое»; up — только больше этого
const QSTEPS = [1, 2, 5, 10, 20, 50, 100];
function qPicker(el, cur, used, up) {
  let v = cur;
  const steps = QSTEPS.filter((g) => !up || g > up).concat([0]), custom = !steps.includes(cur) && cur != null && !up;
  el.innerHTML = '<div class="chips qchips">' + steps.map((g) => '<button type="button" class="chip' + (!custom && g === cur ? " on" : "") + '" data-g="' + g + '">' + (g ? g + " ГБ" : "∞ Без ограничения") + "</button>").join("") +
    (up ? "" : '<button type="button" class="chip' + (custom ? " on" : "") + '" data-g="x">' + ic("pen") + "Другое</button>") + "</div>" +
    '<input type="number" class="qx" min="1" max="10000" inputmode="numeric" placeholder="Сколько ГБ"' + (custom ? ' value="' + cur + '"' : " hidden") + '><div class="qpv"></div>';
  const x = el.querySelector(".qx"), pv = el.querySelector(".qpv");
  const show = () => {
    if (used == null || !(v >= 0)) { pv.innerHTML = ""; return; }
    if (v === 0) { pv.innerHTML = '<div class="muted" style="margin-top:8px">Без ограничения — ящик может занять всё свободное место на сервере.</div>'; return; }
    const qb = v * 1073741824;
    pv.innerHTML = usage(used, qb) + (used > qb ? '<div class="qwarn">' + ic("x") + "Меньше, чем уже занято (" + fmtB(used) + "), — новые письма перестанут приходить, пока не освободится место.</div>" : "");
  };
  el.querySelectorAll("[data-g]").forEach((b) => (b.onclick = () => {
    el.querySelectorAll("[data-g]").forEach((c) => c.classList.toggle("on", c === b)); hap("s");
    if (b.dataset.g === "x") { x.hidden = false; x.focus(); x.oninput(); } else { x.hidden = true; v = Number(b.dataset.g); }
    show();
  }));
  x.oninput = () => { v = Math.floor(Number(x.value)); if (!(v >= 1 && v <= 10000)) v = NaN; show(); };
  if (up && !steps.includes(v)) v = NaN;
  show();
  return { val: () => v };
}
const qLabel = (g) => (g > 0 ? g + " ГБ" : "без ограничения");
// Одобрить заявку: новый ящик — с выбором размера
async function regApprove(b, after) {
  const id = b.dataset.ok;
  if (b.dataset.k !== "new") { b.disabled = true; try { const r = await call("adm_regok", { id: id }); toast(r.message || "Готово"); after(); } catch (x) { fail(x); b.disabled = false; } return; }
  let dq = 0;
  try { dq = (await call("adm_users")).reg.quota || 0; } catch (x) { /* размер по умолчанию — без ограничения */ }
  const m = sheet("<h3>" + ic("userp") + ' Создать ящик</h3><p class="muted">' + e(b.dataset.n || "") + " · <b>" + e(b.dataset.a || "") + '</b><br>Пароль бот пришлёт человеку сам.</p><div class="lbl">Размер ящика</div><div id="aqp"></div><div class="btns"><button class="big" id="aqs">' + ic("ok") + "Создать ящик</button></div>");
  const qp = qPicker(m.querySelector("#aqp"), dq, null);
  m.querySelector("#aqs").onclick = async () => {
    const q = qp.val(); if (!Number.isInteger(q)) return toast("Укажите размер в ГБ", true);
    const s2 = m.querySelector("#aqs"); s2.disabled = true;
    try { const r = await call("adm_regok", { id: id, q: q }); m.close(); hap("n", "success"); toast(r.message || "Готово"); after(); } catch (x) { fail(x); s2.disabled = false; }
  };
}
// Пользователь: попросить больше места
function quotaReq(d) {
  const cur = Math.round(d.q / 1073741824);
  const m = sheet("<h3>" + ic("disk") + ' Больше места</h3><p class="muted">Сейчас: ' + qLabel(cur) + ", занято " + fmtB(d.used) + '. Сколько нужно? Администратор получит запрос, а ответ придёт в бот.</p><div id="rqp"></div><div class="btns"><button class="big" id="rqs">' + ic("send") + "Отправить запрос</button></div>");
  const qp = qPicker(m.querySelector("#rqp"), null, d.used, cur || 0);
  m.querySelector("#rqs").onclick = async () => {
    const q = qp.val(); if (!Number.isInteger(q)) return toast("Выберите размер", true);
    const b = m.querySelector("#rqs"); b.disabled = true;
    try { await call("myquotareq", { gb: q }); m.close(); hap("n", "success"); toast("Запрос отправлен — ответ придёт в бот"); } catch (x) { fail(x); b.disabled = false; }
  };
}
// Новый ящик прямо из панели
async function newBox() {
  const d = await call("boxes");
  if (!d.domains.length) return toast("Сначала подключите почтовый домен", true);
  const m = sheet("<h3>" + ic("userp") + " Новый ящик</h3>" +
    '<div class="lbl">Адрес</div><div class="addr"><input id="nl" placeholder="ivan" autocapitalize="off" autocomplete="off" spellcheck="false"><span>@</span><select id="nd" data-t="Домен">' + d.domains.map((x) => "<option>" + e(x) + "</option>").join("") + "</select></div>" +
    '<div class="lbl">Имя владельца</div><input id="nn" placeholder="Иван Петров" autocomplete="off">' +
    '<div class="lbl">Размер ящика</div><div id="nqp"></div>' +
    '<div class="muted" style="margin-top:8px">Пароль сгенерируется сам и покажется один раз. Размер можно изменить потом.</div>' +
    '<div class="btns"><button id="nc">' + ic("plus") + "Создать ящик</button></div>");
  const nl = m.querySelector("#nl"), nqp = qPicker(m.querySelector("#nqp"), d.quota || 0, null);
  nl.addEventListener("input", () => {
    const v = nl.value; if (!v.includes("@")) return;
    const k = v.indexOf("@"), dd = v.slice(k + 1).toLowerCase(); nl.value = v.slice(0, k);
    const o = [...m.querySelectorAll("#nd option")].find((x) => x.value === dd); if (o) { m.querySelector("#nd").value = o.value; m.querySelector("#nd").dispatchEvent(new Event("change")); }
  });
  m.querySelector("#nc").onclick = async () => {
    const l = nl.value.trim().toLowerCase(), q = nqp.val();
    if (!/^[a-z0-9]([a-z0-9._-]*[a-z0-9])?$/.test(l)) return toast("Имя ящика: латиница, цифры, точка, дефис", true);
    if (!(q >= 0 && q <= 10000) || Math.floor(q) !== q) return toast("Квота — целое число ГБ", true);
    const b = m.querySelector("#nc"); b.disabled = true;
    try { const r = await call("adm_boxadd", { local: l, domain: m.querySelector("#nd").value, name: m.querySelector("#nn").value.trim(), q: q }); m.close(); boxCreated(r); }
    catch (x) { fail(x); b.disabled = false; }
  };
}
function boxCreated(r) {
  const txt = "Ваша почта на " + ME.host + "\nЛогин: " + r.addr + "\nПароль: " + r.password + "\nСервер: " + ME.host + " (IMAP 993 и SMTP 465, SSL)";
  const m = sheet("<h3>" + ic("ok") + " Ящик создан</h3>" + '<div class="muted">Логин</div><div class="secret">' + e(r.addr) + '</div><div class="muted">Пароль — показывается один раз</div><div class="secret">' + e(r.password) + "</div>" +
    '<div class="btns"><button id="c1">' + ic("copy") + 'Пароль</button><button class="sec" id="c2">' + ic("copy") + 'Всё вместе</button><button class="sec" id="s1">' + ic("share") + 'Поделиться</button><button class="sec" id="o1">' + ic("in") + "Открыть ящик</button></div>" +
    '<p class="muted">Передайте данные владельцу лично. Пароль потом можно сменить на странице ящика.</p>');
  m.querySelector("#c1").onclick = () => copyText(r.password, "Пароль скопирован");
  m.querySelector("#c2").onclick = () => copyText(txt);
  m.querySelector("#s1").onclick = () => share(txt);
  m.querySelector("#o1").onclick = () => { m.close(); boxSheet(r.addr); };
  if (TAB === "boxes") vBoxes();
}
// Приглашение: из «+» и из вкладки «Люди»
async function newInvite() {
  const d = await call("boxes");
  if (!d.domains.length) return toast("Сначала подключите почтовый домен", true);
  const m = sheet("<h3>" + ic("ticket") + ' Приглашение</h3><p class="muted">По ссылке пользователь откроет бота в MAX, и ящик создастся сразу, без вашего подтверждения.</p>' +
    '<div class="form"><div><label>Домен</label><select id="idom" data-t="Домен">' + d.domains.map((x) => "<option>" + e(x) + "</option>").join("") + "</select></div>" +
    '<div><label>Человек</label><input id="in" type="number" min="1" max="500" value="10"></div><div><label>Дней</label><input id="idy" type="number" min="1" max="90" value="7"></div></div>' +
    '<div class="btns"><button id="ia">' + ic("ticket") + "Создать</button></div>");
  m.querySelector("#ia").onclick = async () => {
    const b = m.querySelector("#ia"); b.disabled = true;
    try { const r = await call("adm_invadd", { domain: m.querySelector("#idom").value, n: Number(m.querySelector("#in").value), days: Number(m.querySelector("#idy").value) }); m.close(); invCreated(r); if (TAB === "people") vPeople(); }
    catch (x) { fail(x); b.disabled = false; }
  };
}
function invCreated(r) {
  const m = sheet("<h3>" + ic("ticket") + " Приглашение создано</h3>" + (r.link ? '<p class="muted">Отправьте ссылку пользователям: в MAX она откроет бота, и ящик создастся сразу.</p><div class="secret">' + e(r.link) + '</div><div class="btns"><button id="c1">' + ic("copy") + 'Копировать</button><button class="sec" id="s1">' + ic("share") + 'Поделиться</button><button class="sec" id="q1">' + ic("qr") + "QR-код</button></div>" : "<p>Код приглашения: <code>" + e(r.code) + "</code> — его можно прислать боту сообщением.</p>") +
    (r.web ? '<div class="lbl">Ссылка для сайта — без MAX</div><div class="secret">' + e(r.web) + '</div><div class="btns"><button class="sec" id="c2">' + ic("copy") + 'Копировать</button><button class="sec" id="q2">' + ic("qr") + "QR-код</button></div>" : ""));
  if (r.web) { m.querySelector("#c2").onclick = () => copyText(r.web, "Ссылка скопирована"); m.querySelector("#q2").onclick = () => { m.close(); qrSheet(r.web); }; }
  if (r.link) { m.querySelector("#q1").onclick = () => { m.close(); qrSheet(r.link); }; m.querySelector("#c1").onclick = () => copyText(r.link, "Ссылка скопирована"); m.querySelector("#s1").onclick = () => share("Почтовый ящик на " + ME.host + ": откройте ссылку в MAX, бот создаст ящик.", r.link); }
}
// Подпись к письмам
const sigRow = (sig) => '<div class="tg lnk" data-sig><span class="tl"><span class="tic">' + ic("pen") + '</span><span class="tt">Подпись<small>' + (sig ? "«" + e(sig.split("\n").filter(Boolean).slice(0, 2).join(" · ").slice(0, 48)) + "»" : "не задана") + "</small></span></span>" + ic("chev", "chev") + "</div>";
function sigSheet(cur, name, addr, save) {
  const tpl = "С уважением,\n" + (name || "Имя Фамилия") + "\n" + addr;
  const m = sheet("<h3>" + ic("pen") + " Подпись</h3>" + '<textarea id="sg" rows="5" placeholder="' + e(tpl) + '">' + e(cur || "") + "</textarea>" +
    '<div class="btns"><button id="sv">Сохранить</button>' + (cur ? "" : '<button class="sec" id="st">Шаблон</button>') + '<button class="sec" id="sc">' + ic("copy") + "Скопировать</button>" + (cur ? '<button class="sec" id="sd">' + ic("trash") + "Убрать</button>" : "") + "</div>" +
    '<p class="muted">Подпись хранится на почтовом сервере. В Thunderbird, Outlook и почте на телефоне подпись задаётся в самой программе — скопируйте её туда: Thunderbird — «Параметры учётной записи» → «Текст подписи»; iPhone — «Настройки» → «Почта» → «Подпись»; Android — настройки учётной записи → «Подпись».</p>');
  const ta = m.querySelector("#sg");
  const save2 = async (t) => { try { await save(t); toast(t ? "Подпись сохранена" : "Подпись убрана"); m.close(); } catch (x) { fail(x); } };
  m.querySelector("#sv").onclick = () => save2(ta.value.replace(/\s+$/, ""));
  m.querySelector("#sc").onclick = () => { const t = ta.value.trim(); if (!t) return toast("Подпись пустая", true); copyText(t, "Подпись скопирована"); };
  if (m.querySelector("#st")) m.querySelector("#st").onclick = () => { ta.value = tpl; ta.focus(); };
  if (m.querySelector("#sd")) m.querySelector("#sd").onclick = () => save2("");
}

// ---------- Обзор (администратор)
let DASHD = null;
document.addEventListener("click", (ev) => { if (ev.target.closest("#wmsw") && DASHD && DASHD.wm) wmSwitch(DASHD); });
function greet() { const hr = new Date().getHours(), first = (ME.name || "").split(" ")[0]; return (hr < 5 ? "Доброй ночи" : hr < 12 ? "Доброе утро" : hr < 18 ? "Добрый день" : "Добрый вечер") + (first ? ", " + first : ""); }
async function vDash() {
  const [d, hl, evs] = await Promise.all([call("dash"), call("adm_health").catch(() => null), call("adm_events").catch(() => null)]);
  const rq = d.people && d.people.requests ? await call("adm_users").catch(() => null) : null;
  const SVCI = { NPM: ["globe", "сайты и сертификаты"], "Почта": ["mail", "приём и отправка писем"], Nextcloud: ["cloud", "облако и веб-почта"], Roundcube: ["mail", "веб-почта в браузере"], Fail2ban: ["shield", "защита от подбора паролей"], "Бот MAX": ["bell", "уведомления и панель"] };
  const now = Date.now() / 1000;
  // Службы — мини-карточки: что это, сколько работает и полоска «неделя» (доля часов в работе по дням)
  const WD = ["вс", "пн", "вт", "ср", "чт", "пт", "сб"];
  const svc = d.services.map((x) => { const m = SVCI[x.n] || ["server", ""];
    const wk = x.wk || [], wkn = wk.filter((v) => v !== null), up = wkn.length ? Math.round((wkn.reduce((a, v) => a + v, 0) / wkn.length) * 1000) / 10 : null;
    const strip = '<div class="svw">' + Array.from({ length: 7 }, (_, i) => { const v = wk[i] === undefined ? null : wk[i], dd = new Date(Date.now() - (6 - i) * 86400000);
      return '<i class="' + (v === null ? "" : v >= 0.99 ? "ok" : v >= 0.9 ? "warn" : "bad") + '" title="' + WD[dd.getDay()] + " " + dd.getDate() + ": " + (v === null ? "нет данных" : Math.round(v * 100) + "% времени в работе") + '"></i>'; }).join("") + "</div>";
    return '<div class="svc2' + (x.ok ? "" : " bad") + '"><div class="svh"><span class="tic" style="--c:var(--' + (x.ok ? "acc" : "bad") + ')">' + ic(m[0]) + '</span><div class="t"><b>' + e(x.n) + "</b><small>" + e(m[1]) + '</small></div><span class="dot' + (x.ok ? "" : " bad") + '"></span></div>' +
      '<div class="svs">' + (x.ok ? (x.since ? "работает " + dur(now - x.since).replace(/ \d+ мин$/, "") : "работает") : "<b>остановлена</b>") + (x.rs ? ' · <span style="color:var(--warn)">' + x.rs + " " + plural(x.rs, "перезапуск", "перезапуска", "перезапусков") + "</span>" : "") + "</div>" +
      strip + '<div class="svf"><span>неделя</span><span>' + (up === null ? "копится" : up + "%") + "</span></div></div>"; }).join("");
  const JOBL = { synccerts: ic("lock") + "Передать сертификаты", testsend: ic("send") + "Тест доставки", backup: ic("cloud") + "Бэкап сейчас", selfupdate: ic("up") + "Обновить JS Mail", update: ic("up") + "Обновить" };
  const dp = pct(d.disk.used, d.disk.total), mp = pct(d.mem.used, d.mem.total);
  const days = d.mail.days || [], last7 = days.slice(-7), today = days[days.length - 1] || { in: 0, out: 0, spam: 0 };
  let h = "", st;
  if (d.health.stale) st = ["warn", "↻", "После перезагрузки ещё не проверялось", "проверка запустится сама через пару минут"];
  else if (d.health.n === null) st = ["none", "?", "Проверка ещё не выполнялась", "нажмите «Проверить»"];
  else if (d.health.n === 0 && d.sys && d.sys.cont && d.sys.cont.run < d.sys.cont.all) st = ["warn", "!", "Проверка в порядке, но не всё запущено", "работает " + d.sys.cont.run + " из " + d.sys.cont.all + " контейнеров · проверка " + ago(d.health.ts)];
  else if (d.health.n === 0) st = ["ok", "✓", "Всё в порядке", "проверка " + ago(d.health.ts)];
  else st = ["bad", "!", d.health.n + " " + plural(d.health.n, "проблема", "проблемы", "проблем"), (d.health.cats || "") + " · " + ago(d.health.ts)];
  const mails = today.in + today.out;
  h += '<div class="greet"><span>Сервер работает ' + e(d.uptime) + " · сегодня " + mails + " " + plural(mails, "письмо", "письма", "писем") + '</span><button class="stp st-' + st[0] + '" id="stp" title="' + e(st[3]) + '"><i>' + st[1] + "</i>" + e(st[2]) + "<small>" + e(st[3]) + "</small></button></div>";
  h += '<div class="card st-' + st[0] + '" id="stcard" data-dk="st" style="cursor:pointer"><div class="status"><span class="ic">' + st[1] + "</span><div><b>" + e(st[2]) + '</b><div class="muted">' + e(st[3]) + "</div></div></div></div>";
  // Что сделать сегодня: самое важное из проверки, бэкапов, диска и обновлений
  const tH = [], todo = [];
  if (hl && hl.sections) for (const sc of hl.sections) for (const it of sc.items) tH.push({ i: SECI[sc.id] || "more", t: it.text, f: it.fix, sec: sc.id, job: it.job, box: it.box });
  if (!d.backup.conf) todo.push({ i: "cloud", t: "Бэкапы не настроены", f: "Если с сервером что-то случится, почту не вернуть. Настройте их в меню сервера: sudo js-mail → «Бэкапы»." });
  else if (d.backup.last && now - d.backup.last > 3 * 86400) todo.push({ i: "cloud", t: "Бэкап не делался " + Math.floor((now - d.backup.last) / 86400) + " дн.", f: "Сделайте его сейчас — почта остановится примерно на минуту.", job: "backup" });
  if (d.disk.days && d.disk.days < 30) todo.push({ i: "disk", t: "Место на диске закончится через ~" + d.disk.days + " дн.", f: "Удалите лишние письма и старые бэкапы или увеличьте диск." });
  if (d.newv) todo.push({ i: "refresh", t: "Вышла JS Mail " + d.newv, f: "У вас " + d.version + ". Можно обновить отсюда — итог придёт и в MAX.", job: "selfupdate" });
  // Проблемы проверки и прочие дела — через одно, чтобы в первые три попало разное
  // Заявки без подробностей (список не загрузился) — первой строкой дел, а не отдельной карточкой
  const rqShort = !(rq && rq.requests && rq.requests.length) && d.people && d.people.requests;
  if (rqShort) tH.unshift({ i: "userp", t: "Ждут решения: " + d.people.requests, f: "Заявки на ящики — создайте или отклоните во вкладке «Люди».", gp: 1 });
  const tO = todo.splice(0);
  while (tH.length || tO.length) { if (tH.length) todo.push(tH.shift()); if (tO.length) todo.push(tO.shift()); }
  if (todo.length)
    h += '<div class="card todo" data-dk="todo"><h2>' + ic("check") + " Что сделать сегодня</h2>" + todo.slice(0, 3).map((x, k) => '<div class="td"><span class="tic" style="--c:var(--' + (k ? "warn" : "bad") + ')">' + ic(x.i) + '</span><div class="t"><b>' + e(x.t) + '</b><div class="muted">' + e(x.f) + '</div><div class="act">' +
      (x.gp ? '<button id="gp">' + ic("userp") + "Открыть</button>" : "") + (x.job ? '<button data-job="' + e(x.job) + '">' + (JOBL[x.job] || "Запустить") + "</button>" : "") + (x.box ? '<button data-box="' + e(x.box) + '">' + ic("in") + "Открыть ящик</button>" : "") + (x.sec ? '<button class="sec" data-show="' + e(x.sec) + '">Подробнее</button>' : "") + "</div></div></div>").join("") +
      (todo.length > 3 ? '<div class="muted" style="margin-top:4px">И ещё ' + (todo.length - 3) + " — в разделе «Проверка».</div>" : "") + "</div>";
  // Обновления контейнеров и ход последнего задания
  const upd = d.upd || [], j = d.job, jshow = !!j && (jobLive(j) || (j.end && j.now - j.end < 900 && ["update", "selfupdate", "backup", "rollback", "wmrc", "wmnc"].includes(j.act)));
  if (upd.length || jshow) {
    h += '<div class="card" id="updcard" data-dk="upd">' + (upd.length ? "<h2>" + ic("up") + " Доступны обновления</h2>" : "");
    for (const u of upd) {
      const nm = u.n.replace(" (почта)", "");
      const what = u.cur && u.new && u.cur !== u.new ? e(u.cur) + " → <b>" + e(u.new) + "</b>" : u.cur ? e(u.cur) + ": новая сборка" + (u.bd ? " от " + e(u.bd) : "") : "новая версия" + (u.bd ? " от " + e(u.bd) : "");
      h += '<div class="up"><span class="tic">' + ic(/Nextcloud/.test(u.n) ? "cloud" : /Nginx/.test(u.n) ? "globe" : "mail") + '</span><div class="t"><b>' + e(nm) + '</b><div class="muted">' + what + (u.ncv ? " · сейчас Nextcloud " + e(u.ncv) : "") + "</div></div></div>";
    }
    if (upd.length) h += '<div class="btns"><button data-job="update"' + (jobLive(j) ? " disabled" : "") + ">" + ic("up") + (upd.length > 1 ? "Обновить всё" : "Обновить") + '</button></div><div class="muted" style="margin-top:8px">' + (d.backup.conf ? "Сначала делается бэкап, при" : "Бэкапы не настроены — обновление пройдёт без страховочной копии. При") + " сбое — автооткат. Почта и сайты недоступны несколько минут.</div>";
    h += '<div id="jobbox">' + (jshow ? jobHtml(j) : "") + "</div></div>";
  }
  // Заявки — сразу с кнопками
  if (rq && rq.requests && rq.requests.length) {
    h += '<div class="card" id="rqcard" data-dk="rq"><div class="chead"><h2>' + ic("userp") + " Ждут решения: " + rq.requests.length + "</h2></div>";
    for (const r of rq.requests.slice(0, 3))
      h += '<div class="rq">' + avatar(r.name, r.addr) + '<div class="t"><b>' + e(r.name || "без имени") + '</b><div class="muted">' + (r.kind === "link" ? "привязать свой: " : "новый ящик: ") + e(r.addr) + " · " + ago(r.ts) + "</div>" +
        '<div class="act"><button data-ok="' + e(r.id) + '" data-k="' + e(r.kind) + '" data-n="' + e(r.name || "") + '" data-a="' + e(r.addr) + '">' + ic("ok") + (r.kind === "link" ? "Привязать" : "Создать") + '</button><button class="sec" data-no="' + e(r.id) + '">' + ic("x") + "Отклонить</button></div></div></div>";
    if (rq.requests.length > 3) h += '<div class="btns"><button class="sec" id="gp">Ещё ' + (rq.requests.length - 3) + " — во вкладке «Люди»</button></div>";
    h += "</div>";
  } else if (rqShort && !todo.length) h += '<div class="card" data-dk="rq"><div class="switch" style="border:0;padding:0"><span>' + ic("userp") + " <b>Ждут решения: " + d.people.requests + '</b></span><button id="gp">Открыть</button></div></div>';
  // Плитки: нажатие ведёт к подробностям
  const tile = (o) => '<div class="card tile" data-to="' + o.to + '"><div class="th"><span class="tl"><span class="tic" style="--c:' + o.c + '">' + ic(o.i) + '</span><span class="l">' + o.l + "</span></span>" + ic("chev", "chev") + "</div>" +
    '<div class="nr"><div class="n"' + (typeof o.n === "number" ? ' data-n="' + o.n + '"' + (o.s ? ' data-s="' + o.s + '"' : "") : "") + (o.col ? ' style="color:' + o.col + '"' : "") + ">" + o.n + (o.s || "") + "</div>" + (o.dl || "") + "</div>" + (o.x || "") + "</div>";
  // Изменение к вчерашнему дню: ▲/▼ и цвет — хорошо это или плохо
  const yest = days[days.length - 2], dlt = (k, badUp) => {
    if (!yest) return "";
    const df = today[k] - yest[k];
    if (!df) return '<span class="dlt" title="Столько же, сколько вчера">= вчера</span>';
    return '<span class="dlt ' + ((df > 0) === !badUp ? "g" : "b") + '" title="Вчера: ' + yest[k] + '">' + (df > 0 ? "▲ " : "▼ ") + Math.abs(df) + "</span>";
  };
  const dlab = last7.map((x) => x.d || ""), hlab = (hs) => hs.map((x) => hhmm(new Date(x[0] * 1000)));
  h += '<div class="tiles kpis" data-dk="tiles">' +
    tile({ to: "mailcard", i: "in", c: "var(--in)", l: "Принято сегодня", n: today.in, dl: dlt("in"), x: spark(last7.map((x) => x.in), "var(--in)", false, dlab) }) +
    tile({ to: "mailcard", i: "send", c: "var(--out)", l: "Отправлено", n: today.out, dl: dlt("out"), x: spark(last7.map((x) => x.out), "var(--out)", false, dlab) }) +
    tile({ to: "mailcard", i: "spam", c: "var(--spam)", l: "Спам", n: today.spam, dl: dlt("spam", true), x: spark(last7.map((x) => x.spam), "var(--spam)", false, dlab) }) +
    tile({ to: "diskcard", i: "disk", c: "var(--acc)", l: "Диск", n: dp, s: "%", x: spark((d.diskh || []).slice(-14).map((x) => Math.round((x[1] / Math.max(1, d.disk.total)) * 100)), "var(--acc)", true, (d.diskh || []).slice(-14).map((x) => fmtD(x[0])), "%") + '<div class="bar"><i class="' + barCls(dp) + '" style="width:' + dp + '%"></i></div><div class="muted" style="margin-top:4px">' + (d.disk.days ? "хватит на ~" + d.disk.days + " дн." : fmtB(d.disk.used) + " из " + fmtB(d.disk.total)) + "</div>" }) +
    tile({ to: "sec:mail", i: "clock", c: d.queue ? "var(--warn)" : "var(--ok)", l: "Очередь", n: d.queue, col: "var(--" + (d.queue ? "warn" : "ok") + ")", x: '<div class="bar"><i class="' + (d.queue ? "warn" : "ok") + '" style="width:' + (d.queue ? Math.min(100, 10 + d.queue * 3) : 100) + '%"></i></div><div class="muted" style="margin-top:4px">' + (d.queue ? "ждут отправки" : "все письма ушли") + "</div>" }) +
    tile({ to: "sec:ssl", i: "lock", c: "var(--acc2)", l: "SSL", n: d.ssl === null ? "—" : d.ssl, x: d.ssl === null ? '<div class="muted">нет данных</div>' : '<div class="bar"><i class="' + (d.ssl < 7 ? "bad" : d.ssl < 20 ? "warn" : "") + '" style="width:' + Math.max(3, Math.min(100, Math.round((d.ssl / 90) * 100))) + '%"></i></div><div class="muted" style="margin-top:4px">дней до продления · ' + fmtD(now + d.ssl * 86400) + "</div>" }) +
    (d.sys ? tile({ to: "syscard", i: "cpu", c: cpuCol(d.sys.cpu), l: "Процессор", n: d.sys.cpu, s: "%", x: spark(d.sys.hist.slice(-36).map((x) => x[1]), cpuCol(d.sys.cpu), false, hlab(d.sys.hist.slice(-36)), "%") + '<div class="bar"><i class="' + barCls(d.sys.cpu) + '" style="width:' + d.sys.cpu + '%"></i></div><div class="muted" style="margin-top:4px">нагрузка ' + d.sys.load[0].toFixed(2) + " · ядер " + d.sys.cores + "</div>" }) +
      tile({ to: "syscard", i: "gauge", c: cpuCol(mp), l: "Память", n: mp, s: "%", x: spark(d.sys.hist.slice(-36).map((x) => x[2]), cpuCol(mp), false, hlab(d.sys.hist.slice(-36)), "%") + '<div class="bar"><i class="' + barCls(mp) + '" style="width:' + mp + '%"></i></div><div class="muted" style="margin-top:4px">' + fmtB(d.mem.used) + " из " + fmtB(d.mem.total) + "</div>" }) : "") + "</div>";
  // Безопасность за сутки
  const sc = d.sec;
  if (sc) {
    const sn = (n, l, c) => '<div class="ksn"><b' + (c ? ' style="color:var(--' + c + ')"' : "") + ">" + n + "</b><span>" + l + "</span></div>";
    h += '<div class="card' + (sc.fail > 50 ? " lb-bad" : sc.newl.length ? " lb-warn" : "") + '" id="seccard" data-dk="sec"><h2>' + ic("shield") + ' Безопасность <span class="muted" style="font-weight:400">· сутки</span></h2><div class="ksns">' +
      sn(sc.ban, "заблокировано IP", sc.ban ? "warn" : "") + sn(sc.fail, "неудачных входов", sc.fail > 50 ? "bad" : sc.fail ? "warn" : "") + sn(sc.logins, "входов · " + sc.ips + " IP", "") + "</div>" +
      (sc.newl.length ? '<div class="muted" style="margin:8px 0 2px">Входы с нового места:</div>' + sc.newl.slice(0, 3).map((x) => '<div class="li" style="cursor:default"><span class="tic" style="--c:var(--warn)">' + ic("lock") + '</span><div class="t"><div class="a">' + e(x.a) + '</div><div class="muted">IP ' + e(x.ip) + (x.org ? " · " + e(x.org) : "") + " · " + ago(x.ts) + "</div></div></div>").join("")
        : '<div class="muted" style="margin-top:8px">Входов с новых мест не было' + (sc.blocked ? " · сейчас в блоке " + sc.blocked + " IP" : "") + ".</div>") +
      '<div class="btns"><button class="sec" data-bot="e/unban">' + ic("shield") + 'Блокировки</button><button class="sec" data-bot="e/logins">' + ic("lock") + "Входы за сутки</button></div></div>";
  }
  // Сроки: SSL, бэкап, обновления — зелёный, жёлтый, красный
  const DLC = [];
  const dlr = (c, i, k, v) => (DLC.push(c), "") + '<div class="dlr"><span class="dot" style="background:var(--' + c + ')"></span>' + ic(i) + '<span class="k">' + k + '</span><span class="v" style="color:var(--' + (c === "ok" ? "ink" : c) + ')">' + v + "</span></div>";
  const ldays = (t) => (t ? (now - t) / 86400 : 1e9);
  let dlh = dlr(d.ssl === null ? "mute" : d.ssl < 7 ? "bad" : d.ssl < 20 ? "warn" : "ok", "lock", "SSL-сертификат", d.ssl === null ? "нет данных" : "ещё " + d.ssl + " дн.") +
    dlr(!d.backup.conf ? "bad" : ldays(d.backup.last) < 1.5 ? "ok" : ldays(d.backup.last) < 3 ? "warn" : "bad", "cloud", "Последний бэкап", d.backup.conf ? (d.backup.last ? ago(d.backup.last) : "ещё не было") : "не настроен") +
    dlr((d.upd || []).length ? "warn" : !d.lupd || !d.lupd.cont ? "mute" : ldays(d.lupd.cont) < 45 ? "ok" : ldays(d.lupd.cont) < 120 ? "warn" : "bad", "up", "Обновление контейнеров",
      (d.lupd && d.lupd.cont ? ago(d.lupd.cont) : "не обновлялись отсюда") + ((d.upd || []).length ? " · есть новые" : "")) +
    dlr(d.newv ? "warn" : "ok", "server", "JS Mail " + e(d.version), d.newv ? "есть " + e(d.newv) : d.lupd && d.lupd.self ? "последняя · " + ago(d.lupd.self) : "последняя");
  h += '<div class="card' + (DLC.includes("bad") ? " lb-bad" : DLC.includes("warn") ? " lb-warn" : "") + '" id="dlcard" data-dk="dl"><h2>' + ic("clock") + " Сроки</h2>" + dlh + "</div>";
  // Последние события
  if (evs && evs.events) {
    const ev = evs.events.slice(0, 5);
    h += '<div class="card" id="evcard" data-dk="ev"><div class="chead"><h2>' + ic("list") + ' Последние события</h2><a href="#" id="evall">Все →</a></div>' +
      (ev.length ? ev.map((x) => '<div class="li" style="cursor:default"><span class="tic" style="--c:var(--' + (x.kind === "bad" ? "bad" : x.kind === "warn" ? "warn" : "acc") + ')">' + ic(EVI[x.icon] || "more") + '</span><div class="t"><div class="a">' + e(x.title) + '</div><div class="muted">' + (x.sub ? e(x.sub) + " · " : "") + ago(x.ts) + "</div></div></div>").join("")
        : '<div class="muted">За три дня событий не было.</div>') + "</div>";
  }
  // Проверка по разделам
  const hn = hl && hl.sections ? hl.sections.reduce((a, x) => a + x.items.length, 0) : (d.health.n || 0);
  const hcOn = (hl && hl.sections) || (d.health.problems && d.health.problems.length);
  if (hcOn) h += '<div class="card' + (hn ? " lb-bad" : "") + '" id="hcard" data-dk="check"><h2>Проверка</h2>';
  if (hl && hl.sections) {
    for (const sc of hl.sections) {
      const n = sc.items.length, nob = !n && sc.id === "backup" && !d.backup.conf;
      // Бэкапы выключены — это не ошибка проверки, но и не «✓»: то же, что в «Что сделать сегодня»
      h += '<div class="hsec"><div class="sech" data-sec="' + sc.id + '"><span class="tl"><span class="tic" style="--c:var(--' + (n ? "bad" : nob ? "warn" : "acc") + ')">' + ic(SECI[sc.id] || "more") + "</span>" + e(sc.name) + '</span><span class="cnt ' + (n ? "bad" : nob ? "warn" : "ok") + '">' + (n ? n + " ▾" : nob ? "не настроены" : "✓") + "</span></div>";
      if (n) {
        h += '<div class="secb" data-secb="' + sc.id + '"' + (hl.sections.filter((x) => x.items.length)[0] === sc ? "" : " hidden") + ">";
        for (const it of sc.items) {
          h += '<div class="pi"><div class="pt">• ' + e(it.text) + '</div><div class="pf">' + e(it.fix) + "</div>";
          for (const r of it.rec || []) h += '<div class="rec"><div class="rn">' + e(r.name) + " · " + e(r.type) + '</div><div class="rv">' + e(r.val) + '</div><div class="act"><button class="sec" data-cp="' + e(r.val) + '">' + ic("copy") + 'Значение</button><button class="sec" data-cp="' + e(r.name) + '">Имя</button></div></div>';
          if (it.job) h += '<div class="act"><button data-job="' + e(it.job) + '">' + (JOBL[it.job] || "Запустить") + "</button></div>";
          if (it.box) h += '<div class="act"><button data-box="' + e(it.box) + '">' + ic("in") + "Открыть ящик</button></div>";
          if (it.url) h += '<div class="act"><a class="btn sec" href="' + e(it.url) + '" target="_blank" rel="noopener">' + ic("globe") + "Заявка на удаление</a></div>";
          h += "</div>";
        }
        h += "</div>";
      }
      h += "</div>";
    }
  } else if (d.health.problems && d.health.problems.length) h += d.health.problems.map((p) => '<div class="prob">• ' + e(p) + "</div>").join("");
  if (hcOn) h += '<div class="btns"><button data-job="health">' + ic("refresh") + "Проверить снова</button></div></div>";
  const svBad = d.services.some((x) => !x.ok);
  DASHD = d;
  h += '<div class="card' + (svBad ? " lb-bad" : "") + '" data-dk="svc"><h2>Службы</h2><div class="svc2s">' + svc + "</div></div>";
  if (d.wm && d.wm.url) {
    const wmOk = !!(d.services.find((x) => x.n === d.wm.label) || {}).ok;
    h += '<div class="card wmc' + (wmOk ? "" : " lb-warn") + '" data-dk="wm"><div class="chead"><h2>Веб-почта</h2><span class="pill ' + (wmOk ? "ok" : "warn") + '">' + (wmOk ? "работает" : "не запущена") + "</span></div>" +
      '<div class="li"><span class="tic">' + ic(d.wm.rc ? "mail" : "cloud") + '</span><div class="t"><div class="a">' + e(d.wm.label) + '</div><div class="muted">' + e(d.wm.url.replace("https://", "")) + " · " + (d.wm.rc ? "только почта, лёгкая" : "облако: файлы, календари и почта") + "</div></div></div>" +
      '<div class="btns"><a class="btn" href="' + e(d.wm.url) + '" target="_blank" rel="noopener">' + ic("share") + 'Открыть</a><button class="sec" id="wmsw">' + ic("refresh") + "Сменить</button></div></div>";
  }
  h += '<div class="card" id="mailcard" data-dk="mail"><div class="chead"><h2>Почта по дням</h2><div class="mini"><button data-r="7">7 дней</button><button data-r="30">30 дней</button></div></div><div id="mc"></div><div class="row"><span class="k">В этом месяце</span><span class="v mvals"><span>принято ' + d.mail.month.in + "</span><span>отправлено " + d.mail.month.out + "</span><span>спам " + d.mail.month.spam + "</span></span></div>" +
    '<div class="row"><span class="k">Блокировок атак</span><span class="v">' + d.mail.month.ban + "</span></div></div>";
  h += '<div class="card' + (d.disk.days && d.disk.days < 30 ? " lb-bad" : d.disk.days && d.disk.days < 90 ? " lb-warn" : "") + '" id="diskcard" data-dk="disk"><h2>Место на диске</h2>' + diskChart(d.diskh, d.disk.total, d.disk.days) + diskParts(d) + diskFc(d) + (!d.diskh || d.diskh.length < 2 ? '<div class="muted dkn">' + ic("clock") + "График роста появится через пару дней.</div>" : "") + "</div>";
  // Разделы бота — с короткой подсказкой, что внутри
  h += '<div class="card" data-dk="ctl"><h2>Управление сервером</h2><div class="agrid">' + [["sec:mail", "mail", "Почта", "очередь, лимиты, релей"], ["sec:guard", "shield", "Защита", "блокировки, спам-листы"], ["sec:net", "globe", "Сеть и DNS", "записи, порты, MTA-STS"], ["sec:backup", "cloud", "Бэкапы", "S3, расписание"],
    ["updates", "up", "Обновления", "контейнеры и JS Mail"], ["sec:server", "server", "Сервер", "диск, перезагрузка"], ["ssl", "lock", "SSL", "сертификаты"], ["sec:notify", "bell", "Оповещения", "что присылать в MAX"], ["people", "userp", "Доступ", "администраторы бота"], ["status", "gauge", "Состояние", "службы и нагрузка"]]
    .map((x) => '<button data-bot="e/' + x[0] + '"><b>' + ic(x[1]) + '</b><span class="agt">' + x[2] + "<small>" + x[3] + "</small></span></button>").join("") + "</div></div>";
  const sy = d.sys;
  // Сервер: кольца загрузки, график за сутки, нагрузка по минутам, строки со значками и подсказка, если тесно
  const swp = sy && sy.swap.total ? pct(sy.swap.used, sy.swap.total) : null;
  const srow = (i, c, k, v) => '<div class="sysr"><span class="tic" style="--c:' + c + '">' + ic(i) + '</span><span class="k">' + k + '</span><span class="v">' + v + "</span></div>";
  const hint = sy && sy.load[0] > sy.cores ? "Процессор перегружен: задач больше, чем ядер. Посмотрите «Состояние» — что занимает сервер."
    : mp >= 85 && swp !== null && swp >= 40 ? "Памяти мало — сервер уходит в подкачку, и почта работает медленнее. Поможет добавить ОЗУ."
    : dp >= 90 ? "Диск почти заполнен — освободите место, иначе письма перестанут приходить." : "";
  h += '<div class="card' + (hint ? " lb-warn" : "") + '" id="syscard" data-dk="sys"><div class="chead"><h2>' + ic("server") + " Сервер</h2>" + (sy ? '<span class="pill ' + (sy.cont.run < sy.cont.all ? "warn" : "ok") + '">' + (sy.cont.run < sy.cont.all ? "не всё запущено" : "всё работает") + "</span>" : "") + "</div>" +
    '<div class="gaus">' + (sy ? gauge(sy.cpu, "Процессор", sy.cores + " " + plural(sy.cores, "ядро", "ядра", "ядер"), cpuCol(sy.cpu)) : "") +
    gauge(mp, "Память", fmtB(d.mem.used) + " из " + fmtB(d.mem.total), cpuCol(mp)) +
    (swp !== null ? gauge(swp, "Подкачка", fmtB(sy.swap.used) + " из " + fmtB(sy.swap.total), swp >= 50 ? "var(--warn)" : "var(--ok)") : "") +
    gauge(dp, "Диск", fmtB(d.disk.used) + " из " + fmtB(d.disk.total), dp >= 90 ? "var(--bad)" : dp >= 80 ? "var(--warn)" : "var(--acc)") + "</div>" +
    (hint ? '<div class="syh">' + ic("zap") + "<span>" + hint + "</span></div>" : "") +
    (sy && sy.hist.length > 2 ? sysChart(sy.hist) : "") +
    (sy ? '<div class="sysr"><span class="tic" style="--c:' + cpuCol(Math.round((sy.load[0] * 100) / Math.max(1, sy.cores))) + '">' + ic("gauge") + '</span><span class="k">Нагрузка<small class="ldh"> за 1 · 5 · 15 мин</small></span><span class="ldb" title="Средняя нагрузка за 1, 5 и 15 минут; ' + sy.cores + " " + plural(sy.cores, "ядро", "ядра", "ядер") + ' — это 100%">' +
      sy.load.map((x, i) => { const q = Math.min(100, Math.round((x * 100) / Math.max(1, sy.cores))); return '<span class="ldc"><i style="background:' + cpuCol(q) + '"></i><small>' + ["1", "5", "15"][i] + " мин</small><b>" + x.toFixed(2) + "</b></span>"; }).join("") +
      "</span></div>" : "") +
    (sy && sy.temp !== null ? srow("sun", sy.temp >= 80 ? "var(--bad)" : sy.temp >= 65 ? "var(--warn)" : "var(--ok)", "Температура", sy.temp + " °C") : "") +
    (sy ? srow("pkg", sy.cont.run < sy.cont.all ? "var(--warn)" : "var(--ok)", "Контейнеры", '<span class="cdots">' + Array.from({ length: Math.min(sy.cont.all, 24) }, (_, i) => '<i class="' + (i < sy.cont.run ? "" : "off") + '"></i>').join("") + "</span>" + sy.cont.run + " из " + sy.cont.all) : "") +
    srow("cloud", d.backup.conf ? "var(--ok)" : "var(--bad)", "Бэкап", d.backup.conf ? ago(d.backup.last) : '<span class="pill bad">не настроен</span>') +
    srow("clock", "var(--acc)", "Работает", e(d.uptime)) +
    srow("up", d.newv ? "var(--warn)" : "var(--acc)", "JS Mail", e(d.version) + (d.newv ? ' <span class="pill warn">есть ' + e(d.newv) + "</span>" : ' <span class="pill ok">последняя</span>')) + "</div>";
  $("#main").innerHTML = h;
  if (TAB === "dash") $("#lt").textContent = greet();
  const M = $("#main");
  applyDash(M);
  dashLone(M);
  bindSpark(M);
  bindSys(M);
  ringGo(M);
  hbell(hn, st[0]);
  setBadge(rq && rq.requests ? rq.requests.length : d.people ? d.people.requests : 0);
  if (d.people) setCnt("people", d.people.users);
  if (!("boxes" in CNT)) { CNT.boxes = 0; call("boxes").then((r) => setCnt("boxes", r.boxes.length)).catch(() => null); }
  if ($("#gp")) $("#gp").onclick = () => go("people");
  bindChart($("#mailcard"), d.mail.days);
  const openSec = (id) => { const b = M.querySelector('[data-secb="' + id + '"]'); if (b) b.hidden = false; return M.querySelector('[data-sec="' + id + '"]'); };
  M.querySelectorAll("[data-bot]").forEach((b) => (b.onclick = () => botPage(b.dataset.bot, b.textContent.trim())));
  M.querySelectorAll("[data-to]").forEach((t) => (t.onclick = () => { const to = t.dataset.to; if (to.startsWith("sec:")) { const x = openSec(to.slice(4)); jump(x ? x.closest(".card") : $("#hcard")); } else jump($("#" + to)); }));
  M.querySelectorAll("[data-show]").forEach((b) => (b.onclick = () => { const x = openSec(b.dataset.show); jump(x || $("#hcard")); }));
  // Карточка состояния ведёт к проблеме: первый раздел проверки с замечаниями
  const stGo = () => {
    if (st[0] === "none" || st[0] === "warn") { runJob("health").catch(fail); return; }
    const sb = hl && hl.sections ? hl.sections.find((x) => x.items.length) : null;
    const x = sb ? openSec(sb.id) : null;
    if ($("#hcard")) jump(x || $("#hcard")); else dashCfg();
  };
  for (const id of ["#stcard", "#stp"]) if ($(id)) $(id).onclick = stGo;
  if ($("#evall")) $("#evall").onclick = (ev) => { ev.preventDefault(); go("events"); };
  const ds = $("#diskcard svg.scr");
  if (ds && DISKXY.length) {
    const dt = (ts) => { const x = new Date(ts * 1000); return String(x.getDate()).padStart(2, "0") + "." + String(x.getMonth() + 1).padStart(2, "0"); };
    scrub(ds, (x) => { let b = 0; DISKXY.forEach((q, i) => { if (Math.abs(q[0] - x) < Math.abs(DISKXY[b][0] - x)) b = i; }); return b; }, DISKXY.length, (i) => {
      const q = DISKXY[i], c = ds.querySelector("#dcur"), dot = ds.querySelector("circle");
      c.setAttribute("x1", q[0]); c.setAttribute("x2", q[0]); c.setAttribute("opacity", "1");
      if (dot) { dot.setAttribute("cx", q[0]); dot.setAttribute("cy", q[1]); }
      $("#diskcard .cd").innerHTML = "<b>" + dt(DISKPTS[i][0]) + "</b>: занято <b>" + e(fmtB(DISKPTS[i][1])) + "</b>";
    });
  }
  M.querySelectorAll("[data-sec]").forEach((x) => (x.onclick = () => { const b = M.querySelector('[data-secb="' + x.dataset.sec + '"]'); if (b) { b.hidden = !b.hidden; hap("s"); } }));
  M.querySelectorAll("[data-cp]").forEach((b) => (b.onclick = () => copyText(b.dataset.cp)));
  M.querySelectorAll("[data-box]").forEach((b) => (b.onclick = () => boxSheet(b.dataset.box)));
  M.querySelectorAll("[data-ok]").forEach((b) => (b.onclick = () => regApprove(b, vDash)));
  M.querySelectorAll("[data-no]").forEach((b) => (b.onclick = async () => { if (!(await ask("Отклонить заявку? Человеку придёт сообщение."))) return; b.disabled = true; try { await call("adm_regno", { id: b.dataset.no }); toast("Заявка отклонена"); vDash(); } catch (x) { fail(x); b.disabled = false; } }));
  M.querySelectorAll("[data-job]").forEach((b) => (b.onclick = async () => {
    b.disabled = true;
    try { await runJob(b.dataset.job); } catch (x) { fail(x); }
    b.disabled = false;
  }));
  bindJob(M);
  if (jobLive(j)) trackJob();
  countUp(M);
}

// ---------- События (администратор)
let EVF = "all";
// Как сменить веб-почту: только из консоли сервера (с бэкапом и вопросами)
// Смена веб-почты прямо отсюда: задание на сервере (бэкап, остановка старой, запуск новой), ход — в «Обзоре», итог — в MAX
function wmSwitch(d) {
  const rc = !d.wm.rc, to = rc ? "Roundcube" : "Nextcloud", job = rc ? "wmrc" : "wmnc", cmd = "sudo js-mail webmail " + to.toLowerCase();
  const dom = (rc ? "webmail." : "cloud.") + (d.wm.md || (ME.host || "").replace(/^mail\./, ""));
  const li = (i, t) => '<div class="wmi"><span class="tic">' + ic(i) + "</span><span>" + t + "</span></div>";
  const s = sheet("<h3>" + ic("refresh") + " Перейти на " + to + "</h3>" +
    '<p class="muted">Сейчас — <b>' + e(d.wm.label) + "</b>. " + (rc ? "Roundcube — только веб-почта, около 100 МБ памяти." : "Nextcloud — облако: файлы, календари, контакты и почта; нужно от 4 ГБ памяти.") + "</p>" +
    '<div class="wml">' +
    (rc ? li("cloud", "Nextcloud остановится — файлы и календари станут недоступны, но его данные сохранятся: можно вернуться") : li("mail", "Roundcube остановится")) +
    li("globe", "Адрес: <b>" + e(dom) + "</b> — у регистратора нужна A-запись на этот сервер") +
    li("cloud", "Сначала — бэкап, если он настроен") + li("mail", "Почта не останавливается, ящики и письма не меняются") +
    (rc ? "" : li("sliders", "Новый Nextcloud потом настраивается в мастере AIO — адрес пришлёт бот")) +
    li("clock", "Займёт несколько минут; ход — на «Обзоре», итог придёт в MAX") + "</div>" +
    '<div class="btns"><button id="wmgo">' + ic(rc ? "mail" : "cloud") + "Перейти на " + to + "</button></div>" +
    '<details class="wmcl"><summary>Или в консоли сервера</summary><div class="secret">' + e(cmd) + '</div><div class="btns"><button class="sec" id="wmc">' + ic("copy") + "Скопировать команду</button></div></details>");
  s.querySelector("#wmc").onclick = () => copyText(cmd, "Команда скопирована");
  s.querySelector("#wmgo").onclick = async (ev) => {
    const b = ev.currentTarget; b.disabled = true;
    try { await runJob(job); s.close(); } catch (x) { fail(x); b.disabled = false; }
  };
}
async function vEvents() {
  const d = await call("adm_events");
  const flt = { all: () => true, bad: (x) => x.kind === "bad" || x.kind === "warn", login: (x) => x.icon === "🔐", upd: (x) => ["📦", "🔄", "💾"].includes(x.icon) };
  if (!flt[EVF]) EVF = "all";
  let h = '<div class="seg evf">' + [["all", "Все"], ["bad", "Проблемы"], ["login", "Входы"], ["upd", "Обновления и бэкапы"]].map(([k, t]) => { const n = d.events.filter(flt[k]).length; return '<button class="' + (k === EVF ? "on" : "") + '" data-f="' + k + '">' + t + (n ? ' <span class="cnt">' + n + "</span>" : "") + "</button>"; }).join("") + "</div>";
  const list = d.events.filter(flt[EVF]);
  if (!list.length) h += '<div class="card">' + (EVF === "bad" ? empty("check", "Проблем не было", "За три дня на сервере всё шло гладко.", "", "all-ok") : EVF === "login" ? empty("lock", "Входов не было", "За три дня в ящики никто не входил из новых мест.") : empty("clock", "Тихо", "За три дня ничего не произошло.")) + "</div>";
  const dayName = (ts) => { const a = new Date(ts * 1000), n = new Date(); const t0 = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime() / 1000;
    return ts >= t0 ? "Сегодня" : ts >= t0 - 86400 ? "Вчера" : String(a.getDate()).padStart(2, "0") + "." + String(a.getMonth() + 1).padStart(2, "0"); };
  let cur = "";
  for (const x of list) {
    const dn = dayName(x.ts);
    if (dn !== cur) { if (cur) h += "</div>"; h += '<div class="day">' + dn + '</div><div class="card evt">'; cur = dn; }
    h += '<div class="ev k-' + e(x.kind || "info") + '"' + (x.go ? ' data-go="' + e(x.go) + '" style="cursor:pointer"' : "") + '><span class="i ' + e(x.kind) + '">' + ic(EVI[x.icon] || "more") + '</span><div class="t"><div>' + e(x.title) + '</div><div class="muted">' + (x.sub ? e(x.sub) : "") + '</div></div><time>' + hhmm(new Date(x.ts * 1000)) + "</time>" + (x.go ? ic("chev", "chev") : "") + "</div>";
  }
  if (cur) h += "</div>";
  $("#main").innerHTML = h;
  $("#main").querySelectorAll("[data-f]").forEach((b) => (b.onclick = () => { EVF = b.dataset.f; hap("s"); vEvents(); }));
  $("#main").querySelectorAll("[data-go]").forEach((x) => (x.onclick = () => go(x.dataset.go)));
}

// ---------- Ящики (администратор)
async function vBoxes(d0) {
  const d = d0 && d0.boxes ? d0 : await call("boxes");
  setCnt("boxes", d.boxes.length);
  const touch = "ontouchstart" in window, tab = wide() && d.boxes.length > 0;
  let h = '<div class="card"><div class="chead"><h2>Ящики: ' + d.boxes.length + "</h2>" + (touch && d.boxes.length && !tab ? '<span class="muted">← смахните строку</span>' : "") +
    (tab ? '<div class="bulk" id="bulk" hidden><b id="bseln"></b><button class="sec" id="bq">' + ic("gauge") + 'Размер</button><button class="sec" id="bsend">' + ic("ban") + 'Запретить отправку</button><button class="sec" id="bsendon">' + ic("send") + 'Разрешить</button><button class="sec" id="bclr">' + ic("x") + "</button></div>" : "") +
    "</div>";
  if (d.boxes.length > 1) {
    const fc = (f) => d.boxes.filter((b) => boxFlags(b).split(" ").includes(f)).length;
    h += '<div class="seg bfc" id="bfc">' + [["", "Все", d.boxes.length], ["full", "Почти полные", fc("full")], ["nolog", "Не заходили", fc("nolog")], ["nosend", "Не отправляют", fc("nosend")]]
      .filter((x) => !x[0] || x[2] || BFLT === x[0]).map((x) => '<button data-bf="' + x[0] + '" class="' + (BFLT === x[0] ? "on" : "") + '">' + x[1] + ' <span class="cnt">' + x[2] + "</span></button>").join("") + "</div>";
  }
  h += '<div class="list">';
  if (!d.boxes.length) h += empty("in", "Ящиков пока нет", "Создайте первый — пароль покажется сразу. Или откройте регистрацию во вкладке «Люди».", '<button id="nb0">' + ic("plus") + "Создать ящик</button>");
  if (tab) h += boxTable(d.boxes);
  for (const b of tab ? [] : d.boxes) {
    const p = pct(b.used, b.q);
    h += '<div class="swr" data-f="' + boxFlags(b) + '"><div class="swa"><button class="sa1" data-sp="' + e(b.a) + '">' + ic("key") + "Пароль</button>" +
      '<button class="' + (b.send ? "sa2" : "sa3") + '" data-ss="' + e(b.a) + '" data-on="' + (b.send ? 1 : 0) + '">' + ic(b.send ? "ban" : "send") + (b.send ? "Запрет" : "Разрешить") + "</button></div>" +
      '<div class="li swc" data-a="' + e(b.a) + '">' + avatar(b.name, b.a, b.ph) + '<div class="t"><div class="a">' + e(b.a) + (b.send ? "" : ' <span class="pill bad">не отправляет</span>') + (b.user ? " " + MXI(b.user) : "") + "</div>" +
      (b.q > 0 ? '<div class="bar"><i class="' + barCls(p) + '" style="width:' + p + '%"></i></div>' : '<div class="bar inf" title="Размер не ограничен"></div>') +
      '<div class="muted">' + (b.used ? fmtB(b.used) : "пусто") + (b.q > 0 ? " · " + fmtB(b.q) : " · без ограничения") + (b.name ? " · " + e(b.name) : "") + " · " + (seenBest(b.seen) ? "вход " + ago(seenBest(b.seen)[0]) : '<span style="color:var(--warn)">не заходил</span>') + "</div></div>" + ic("chev", "chev") + "</div></div>";
  }
  h += '<div id="bnone" hidden>' + empty("search", "Ничего не найдено", "Попробуйте другое слово или выберите «Все».", "", "empty-search") + "</div>";
  h += "</div></div>";
  h += '<div class="card"><div class="chead"><h2>Почтовые домены: ' + d.domains.length + '</h2></div><div class="list">' +
    d.domains.map((x) => '<div class="li" data-dom="' + e(x) + '"><span class="tic">' + ic("globe") + '</span><div class="t"><div class="a">' + e(x) + '</div><div class="muted">' + ((n) => n + " " + plural(n, "ящик", "ящика", "ящиков"))(d.boxes.filter((b) => b.a.endsWith("@" + x)).length) + "</div></div>" + ic("chev", "chev") + "</div>").join("") +
    '</div><div class="btns"><button class="sec" id="dadd">' + ic("plus") + 'Добавить домен</button><button class="sec" data-bot2="e/domains">' + ic("list") + "Все домены</button><button class=\"sec\" data-bot2=\"job:dns\">" + ic("globe") + "DNS-записи</button></div></div>";
  $("#main").innerHTML = h;
  if (BOXQ || BFLT) boxFilter();
  const M = $("#main");
  M.querySelectorAll("[data-bf]").forEach((b) => (b.onclick = () => { BFLT = b.dataset.bf; hap("s"); M.querySelectorAll("[data-bf]").forEach((x) => x.classList.toggle("on", x === b)); boxFilter(); }));
  for (const id of ["#nb0", "#nb1"]) if ($(id)) $(id).onclick = () => newBox().catch(fail);
  $("#dadd").onclick = () => domainAdd();
  M.querySelectorAll("[data-bot2]").forEach((b) => (b.onclick = () => botPage(b.dataset.bot2, b.textContent.trim())));
  M.querySelectorAll("[data-dom]").forEach((x) => (x.onclick = () => botPage("e/domains", "Домены")));
  const cur = document.querySelector(".page[data-box]");
  if (cur) M.querySelectorAll("[data-a]").forEach((x) => x.classList.toggle("sel", x.dataset.a === cur.dataset.box));
  M.querySelectorAll("[data-a]").forEach((x) => (x.onclick = () => { if (x.dataset.open) return swClose(x); boxSheet(x.dataset.a); }));
  if (tab) bindBoxTable(M, d);
  M.querySelectorAll("[data-sp]").forEach((x) => (x.onclick = async () => {
    passSheet(x.dataset.sp, false);
  }));
  M.querySelectorAll("[data-ss]").forEach((x) => (x.onclick = async () => {
    const a = x.dataset.ss, on = x.dataset.on === "1";
    if (on && !(await ask("Запретить отправку писем с " + a + "?"))) return;
    try { await call("adm_send", { addr: a, on: !on }); toast(on ? "Отправка запрещена" : "Отправка разрешена"); vBoxes(); } catch (y) { fail(y); }
  }));
  bindSwipe(M);
}
const mbcall = (a, op, extra) => call("adm_mb", Object.assign({ addr: a, op: op }, extra || {}));
async function boxSheet(a, quiet) {
  const sk = quiet ? null : skPage(SK.card(3) + SK.rows(4), "Ящик");
  let b;
  try { b = (await call("box", { addr: a })).box; } catch (x) { if (sk) sk.close(true); return fail(x); }
  if (sk) { if (sk.gone()) return; sk.close(true); quiet = true; }
  const p = pct(b.used, b.q);
  const m = page('<div class="card"><div style="display:flex;gap:12px;align-items:center">' + avatar(b.name, b.a) + '<div style="min-width:0"><h3 style="margin:0;word-break:break-all">' + e(b.a) + '</h3><div class="muted">' + e(b.name || "") + (b.user ? " " + MXI(b.user) : "") + "</div></div></div>" +
    (b.q > 0 ? '<div class="bar"><i class="' + barCls(p) + '" style="width:' + p + '%"></i></div>' : "") +
    '<div class="muted" style="margin-top:4px">' + fmtB(b.used) + (b.q > 0 ? " из " + fmtB(b.q) + " (" + p + "%)" : " · без ограничения") + (b.unread !== null && b.unread !== undefined ? " · " + b.unread + " непрочитанных" : "") + "</div>" +
    '<div class="seen"><h2 style="font-size:15px;margin:12px 0 2px">' + ic("clock") + " Последний вход" + (seenBest(b.seen) ? ' <span class="muted" style="font-weight:400">· ' + ago(seenBest(b.seen)[0]) + "</span>" : "") + "</h2>" + seenHtml(b.seen) + "</div>" +
    '<div class="agrid">' +
    '<button data-x="pass"><b>' + ic("lock") + '</b>Пароль</button><button data-x="apps"><b>' + ic("key") + "</b>Приложения · " + b.napp + '</button><button data-x="alias"><b>' + ic("tag") + "</b>Псевдонимы</button>" +
    '<button data-x="quota"><b>' + ic("gauge") + '</b>Квота</button><button data-x="log"><b>' + ic("list") + '</b>Журнал</button><button data-x="copy"><b>' + ic("copy") + "</b>Копировать</button></div>" +
    '<div class="tgs">' + tgl("fwd", "Пересылка", b.fw ? e(b.fw) + ' · <a href="#" data-ed="fwd">изменить</a>' : "выключена", !!b.fw, "fwd") +
    tgl("vac", "Автоответ", b.vac ? 'включён · <a href="#" data-ed="vac">изменить</a>' : "выключен", !!b.vac, "sun") +
    tgl("send", "Отправка писем", b.send ? "разрешена" : "запрещена — ящик только принимает", !!b.send, "send") + sigRow(b.sig) + "</div>" +
    '<div class="row"><span class="k">Псевдонимы</span><span class="v">' + e(b.aliases || "нет") + "</span></div>" +
    '<div class="btns"><button class="sec" id="pvo">' + ic("eye") + "Открыть как пользователь</button>" +
    // Администратор, вошедший через MAX, может назвать ящик своим: тогда при входе откроется почта
    (!ME.web && ME.box !== a && !b.user ? '<button class="sec" id="lme">' + ic("userp") + (ME.box ? "Сделать моим ящиком" : "Это мой ящик") + "</button>" : "") + "</div></div>" +
    '<div id="bmore">' + SK.card(3) + SK.card(2) + "</div>", "Ящик", quiet);
  call("box_more", { addr: a }).then((d) => { const el = m.querySelector("#bmore"); if (el) { el.innerHTML = moreHtml(d, true); bindMore(el, d); } },
    (x) => { const el = m.querySelector("#bmore"); if (el) el.innerHTML = '<div class="card muted">Подробности не загрузились: ' + e(x.message) + "</div>"; });
  m.querySelector("#pvo").onclick = () => { m.close(); previewStart(a, b.user || b.name); };
  const lme = m.querySelector("#lme");
  if (lme) lme.onclick = async () => {
    if (!(await ask(a + " — ваш ящик?\n\nОн привяжется к вашему MAX: при входе будет открываться почта, а панель сервера — кнопкой «Админка». Новые письма можно получать в MAX."))) return;
    lme.disabled = true;
    try { await call("adm_linkme", { addr: a }); ME = await call("me"); m.close(); hap("n", "success"); toast("Ящик привязан — открываю почту"); setMode(""); }
    catch (y) { fail(y); lme.disabled = false; }
  };
  const again = () => { m.close(); boxSheet(a, true); };
  m.refresh = again;
  m.dataset.box = a;
  const mark = (on) => document.querySelectorAll("#main [data-a]").forEach((x) => x.classList.toggle("sel", on && x.dataset.a === a));
  mark(true); m.onclose = () => { if (!document.querySelector(".page[data-box]")) mark(false); };
  m.querySelector("[data-sig]").onclick = () => sigSheet(b.sig, b.name, a, async (t) => { await mbcall(a, "sig", { text: t }); again(); });
  const act = {
    pass: async () => { passSheet(a, false); },
    send: async () => { if (b.send && !(await ask("Запретить отправку писем с " + a + "?"))) return; await call("adm_send", { addr: a, on: !b.send }); toast(b.send ? "Отправка запрещена" : "Отправка разрешена"); again(); if (TAB === "boxes") vBoxes(); },
    apps: async () => {
      const r = await mbcall(a, "apps");
      const s2 = subSheet("<h3>" + ic("key") + " Пароли приложений</h3><p class=\"muted\">Отдельный пароль для телефона или программы. Удалите — и с ним больше не войти, основной пароль не меняется.</p>" +
        (r.apps.length ? r.apps.map((x) => '<div class="row"><span>' + e(x.desc || "без названия") + '</span><button class="sec" data-del="' + x.n + '" aria-label="Удалить">' + ic("trash") + "</button></div>").join("") : '<div class="empty" style="padding:10px 0 4px"><div class="muted">Пока пусто — добавьте ниже.</div></div>') +
        '<input id="ad" placeholder="Для чего: Телефон Ивана" style="margin-top:10px"><div class="btns"><button id="aa"' + (r.apps.length >= 5 ? " disabled" : "") + ">" + ic("plus") + "Создать</button></div>", again);
      s2.querySelectorAll("[data-del]").forEach((x) => (x.onclick = async () => { if (!(await ask("Удалить пароль?"))) return; try { await mbcall(a, "app_del", { n: Number(x.dataset.del) }); toast("Удалён"); s2.close(); act.apps(); } catch (y) { fail(y); } }));
      s2.querySelector("#aa").onclick = async () => { try { const q = await mbcall(a, "app_add", { desc: s2.querySelector("#ad").value.trim() }); s2.close(); secretSheet("Пароль приложения", a, q.password, "Вставьте его в программу вместо основного пароля."); } catch (y) { fail(y); } };
    },
    alias: async () => {
     
      const list = (b.aliases || "").split(", ").filter(Boolean);
      const s2 = subSheet("<h3>" + ic("tag") + " Псевдонимы</h3><p class=\"muted\">Письма на эти адреса приходят в " + e(a) + ".</p>" +
        (list.length ? list.map((x) => '<div class="row"><span class="mono">' + e(x) + '</span><button class="sec" data-del="' + e(x) + '" aria-label="Удалить">' + ic("x") + "</button></div>").join("") : '<div class="empty" style="padding:10px 0 4px"><div class="muted">Пока пусто — добавьте ниже.</div></div>') +
        '<input id="al" placeholder="info или info@' + e(a.split("@")[1]) + '" style="margin-top:10px"><div class="btns"><button id="aa">' + ic("plus") + 'Добавить</button></div>', again);
      s2.querySelectorAll("[data-del]").forEach((x) => (x.onclick = async () => { try { const r = await mbcall(a, "alias_del", { alias: x.dataset.del }); toast(r.message || "Удалён"); s2.close(); again(); } catch (y) { fail(y); } }));
      s2.querySelector("#aa").onclick = async () => { const v = s2.querySelector("#al").value.trim(); if (!v) return toast("Укажите псевдоним", true); try { const r = await mbcall(a, "alias_add", { alias: v }); toast(r.message || "Добавлен"); s2.close(); again(); } catch (y) { fail(y); } };
    },
    fwd: async () => {
     
      const s2 = subSheet("<h3>" + ic("fwd") + " Пересылка</h3><input id=\"ft\" placeholder=\"адрес@пример.ру, через запятую\" value=\"" + e(b.fw) + '"><div class="muted" style="margin-top:6px">Копия письма остаётся в ящике.</div><div class="btns"><button id="fs">Сохранить</button>' + (b.fw ? '<button class="sec" id="fo">Выключить</button>' : "") + "</div>", again);
      s2.querySelector("#fs").onclick = async () => { const v = s2.querySelector("#ft").value.trim(); if (!v) return toast("Укажите адрес", true); try { await mbcall(a, "fwd", { to: v }); toast("Пересылка включена"); s2.close(); again(); } catch (y) { fail(y); } };
      if (s2.querySelector("#fo")) s2.querySelector("#fo").onclick = async () => { try { await mbcall(a, "fwd", { to: "off" }); toast("Пересылка выключена"); s2.close(); again(); } catch (y) { fail(y); } };
    },
    vac: async () => {
      const v = await mbcall(a, "vac_get");
      const s2 = subSheet("<h3>" + ic("sun") + " Автоответ</h3><textarea id=\"vt\" placeholder=\"Я в отпуске до 10 января…\">" + e(v.text) + '</textarea><div class="btns"><button id="vs">' + (v.on ? "Сохранить" : "Включить") + "</button>" + (v.on ? '<button class="sec" id="vo">Выключить</button>' : "") + "</div>", again);
      s2.querySelector("#vs").onclick = async () => { const t = s2.querySelector("#vt").value.trim(); if (!t) return toast("Напишите текст", true); try { await mbcall(a, "vac", { on: true, text: t }); toast("Автоответ включён"); s2.close(); again(); } catch (y) { fail(y); } };
      if (s2.querySelector("#vo")) s2.querySelector("#vo").onclick = async () => { try { await mbcall(a, "vac", { on: false }); toast("Автоответ выключен"); s2.close(); again(); } catch (y) { fail(y); } };
    },
    quota: async () => {
     
      const s2 = subSheet("<h3>" + ic("gauge") + " Размер ящика</h3><p class=\"muted\">Сейчас: " + (b.q > 0 ? fmtB(b.q) : "без ограничения") + ", занято " + fmtB(b.used) + '. Владельцу придёт сообщение в MAX.</p><div id="qgp"></div><div class="btns"><button id="qs">Сохранить</button></div>', again);
      const qp = qPicker(s2.querySelector("#qgp"), b.q > 0 ? Math.round(b.q / 1073741824) : 0, b.used);
      s2.querySelector("#qs").onclick = async () => { const q = qp.val(); if (!Number.isInteger(q)) return toast("Укажите размер в ГБ", true); try { const r = await mbcall(a, "quota", { gb: q }); toast(r.message || "Сохранено"); s2.close(); again(); if (TAB === "boxes") vBoxes(); } catch (y) { fail(y); } };
    },
    log: async () => {
      const r = await mbcall(a, "log");
      subSheet("<h3>" + ic("list") + " Журнал за 3 дня</h3><pre class=\"log\">" + e(r.text || "Писем не было.") + "</pre>", again);
    },
    copy: async () => {
      const all = (await call("boxes")).boxes.map((x) => x.a).filter((x) => x !== a);
      const s2 = subSheet("<h3>" + ic("copy") + " Скопировать письма</h3><p class=\"muted\">Все папки " + e(a) + ' (кроме «Корзины» и «Спама»). Повторный запуск докопирует новое без дублей.</p><label class="muted">Куда</label><select id="ct" data-t="Куда скопировать">' + all.map((x) => "<option>" + e(x) + "</option>").join("") +
        '</select><div class="seg" style="margin:10px 0 0"><button class="on" data-m="0">Копировать в папку «Из ' + e(a) + '»</button><button data-m="1">Перенести (удалить здесь)</button></div><div class="btns"><button id="cs">Начать</button></div>', again);
      let mv = false;
      s2.querySelectorAll("[data-m]").forEach((x) => (x.onclick = () => { mv = x.dataset.m === "1"; s2.querySelectorAll("[data-m]").forEach((y) => y.classList.toggle("on", y === x)); }));
      s2.querySelector("#cs").onclick = async () => { if (mv && !(await ask("Перенести письма? Из " + a + " они удалятся."))) return; try { const r = await mbcall(a, "copy", { to: s2.querySelector("#ct").value, move: mv }); toast(r.message); s2.close(); } catch (y) { fail(y); } };
    },
  };
  m.querySelectorAll("[data-x]").forEach((x) => (x.onclick = async () => { x.disabled = true; try { await act[x.dataset.x](); } catch (y) { fail(y); } x.disabled = false; }));
  onTg(m, {
    fwd: async (on) => { if (on) { await act.fwd(); return false; } await mbcall(a, "fwd", { to: "off" }); toast("Пересылка выключена"); m.close(); again(); },
    vac: async (on) => { if (on) { await act.vac(); return false; } await mbcall(a, "vac", { on: false }); toast("Автоответ выключен"); m.close(); again(); },
    send: async (on) => { if (!on && !(await ask("Запретить отправку писем с " + a + "?"))) return false; await call("adm_send", { addr: a, on: on }); toast(on ? "Отправка разрешена" : "Отправка запрещена"); if (TAB === "boxes") vBoxes(); },
    ed_fwd: () => act.fwd(), ed_vac: () => act.vac(),
  });
}

// ---------- Люди: заявки, приглашения, пользователи MAX (администратор)
const fmtD = (ts) => { const d = new Date(ts * 1000); return String(d.getDate()).padStart(2, "0") + "." + String(d.getMonth() + 1).padStart(2, "0") + "." + d.getFullYear(); };
async function vPeople() {
  const d = await call("adm_users");
  setBadge(d.requests.length);
  const touch = "ontouchstart" in window;
  const RM = { open: ["Открытая", "Любой, кто найдёт бота в MAX, сразу получает ящик — один на человека, не больше " + d.reg.dmax + " в сутки" + (d.reg.mode === "open" ? " (сегодня: " + d.reg.today + ")" : "") + ". Привязка уже существующего ящика — всё равно по вашему подтверждению."],
    req: ["По заявкам", "Человек просит ящик в боте, вы создаёте или отклоняете — здесь и на «Обзоре»."], off: ["Закрыта", "Ящики через бота — только по приглашениям."] };
  const mode = d.reg.mode || (d.reg.on ? "req" : "off");
  let h = '<div id="pnews"></div><div class="card"><h2>Регистрация через бота</h2><div class="seg" style="margin-bottom:8px">' + ["open", "req", "off"].map((k) => '<button class="' + (k === mode ? "on" : "") + '" data-rm="' + k + '">' + RM[k][0] + "</button>").join("") + "</div>" +
    '<div class="muted"' + (mode === "open" ? ' style="color:var(--warn)"' : "") + ">" + e(RM[mode][1]) + "</div>" +
    '<div class="row tap" id="rwrow"><span class="k">Регистрация на сайте' + (d.reg.url ? '<div class="muted" style="font-size:12px">' + e(d.reg.url) + "</div>" : "") + '</span><span class="v"><span class="swv' + (d.reg.web ? " on" : "") + '" role="switch" aria-checked="' + !!d.reg.web + '"><i></i></span></span></div>' +
    '<div class="row"><span class="k">Домены</span><span class="v">' + e(d.reg.domains.join(", ")) + "</span></div>" +
    '<div class="row tap" id="rqrow"><span class="k">Размер нового ящика</span><span class="v">' + qLabel(d.reg.quota) + " " + ic("chev", "chev") + "</span></div></div>";
  h += '<div class="card"><h2>Заявки' + (d.requests.length ? ": " + d.requests.length : "") + '</h2><div class="list">';
  if (!d.requests.length) h += empty("userp", "Заявок нет", "Когда кто-то попросит ящик в боте, заявка появится здесь и на «Обзоре».");
  for (const r of d.requests)
    h += '<div class="rq">' + avatar(r.name, r.addr) + '<div class="t"><b>' + e(r.name || "без имени") + '</b><div class="muted">' + (r.kind === "link" ? "привязать свой: " : "новый ящик: ") + e(r.addr) + " · " + ago(r.ts) + "</div>" +
      '<div class="act"><button data-ok="' + e(r.id) + '" data-k="' + e(r.kind) + '" data-n="' + e(r.name || "") + '" data-a="' + e(r.addr) + '">' + ic("ok") + (r.kind === "link" ? "Привязать" : "Создать") + '</button><button class="sec" data-no="' + e(r.id) + '">' + ic("x") + "Отклонить</button></div></div></div>";
  h += "</div></div>";
  h += '<div class="card"><h2>Приглашения</h2><div class="list">';
  if (!d.invites.length) h += empty("ticket", "Приглашений нет", "По приглашению ящик создаётся сразу, без вашего подтверждения. Создайте первое ниже.");
  for (const i of d.invites)
    h += '<div class="item" style="cursor:default"><div class="t"><span>@' + e(i.domain) + '</span><span class="muted">осталось ' + i.left + " · до " + fmtD(i.exp) + "</span></div>" +
      (i.link ? '<div class="link">' + e(i.link) + "</div>" : '<div class="muted">Код: <code>' + e(i.code) + "</code></div>") +
      '<div class="act iact">' + (i.link ? '<button data-cp="' + e(i.link) + '">' + ic("copy") + 'Копировать</button><button class="sec ib" data-sh="' + e(i.link) + '" title="Поделиться" aria-label="Поделиться">' + ic("share") + "</button>" : "") +
      (i.link ? '<button class="sec ib" data-qr="' + e(i.link) + '" title="QR-код" aria-label="QR-код">' + ic("qr") + "</button>" : "") + '<button class="sec ib dz" data-del="' + e(i.code) + '" title="Удалить" aria-label="Удалить">' + ic("trash") + "</button></div></div>";
  h += '</div><div class="form" id="invform"><div><label>Домен</label><select id="idom" data-t="Домен">' + d.domains.map((x) => "<option>" + e(x) + "</option>").join("") + "</select></div>" +
    '<div><label>Человек</label><input id="in" type="number" min="1" max="500" value="10"></div><div><label>Дней</label><input id="idy" type="number" min="1" max="90" value="7"></div></div>' +
    '<div class="btns"><button id="ia">' + ic("ticket") + "Создать приглашение</button></div></div>";
  h += '<div class="card"><div class="chead"><h2>Пользователи MAX' + (d.users.length ? ": " + d.users.length : "") + "</h2>" + (touch && d.users.length ? '<span class="muted">← смахните строку</span>' : "") + '</div><div class="list">';
  if (!d.users.length) h += empty("user", "Пока никого", "Люди появятся здесь, когда получат ящик через бота.");
  for (const u of d.users)
    h += '<div class="swr"><div class="swa"><button class="sa2" data-ul="' + e(u.uid) + '" data-un="' + e(u.name || u.addr) + '">' + ic("x") + "Отвязать</button></div>" +
      '<div class="li swc" data-uu="' + e(u.uid) + '" data-un="' + e(u.name || u.addr) + '" data-ua="' + e(u.addr) + '">' + avatar(u.name, u.addr, u.ph) + '<div class="t"><div class="a">' + e(u.name || "без имени") + " " + MXI(u.name) + (u.watch ? ' <span class="pill">уведомления</span>' : "") + '</div><div class="muted">' + e(u.addr) + " · с " + fmtD(u.ts) + (u.bday ? ' · <span class="nw">🎂 ' + e(fmtBday(u.bday).replace(/ \d{4}$/, "")) + "</span>" : "") + (u.sex ? ' · <span class="nw">' + SEXN[u.sex] + "</span>" : "") + "</div></div>" + ic("chev", "chev") + "</div></div>";
  h += "</div></div>";
  $("#main").innerHTML = h;
  newsAdmin($("#pnews"));
  const M = $("#main"), busy = async (b, fn) => { b.disabled = true; try { await fn(); } catch (x) { fail(x); b.disabled = false; } };
  const unlink = async (uid, name) => { if ((await ask("Отвязать " + name + " от MAX? Сам ящик останется."))) call("adm_unlink", { uid: uid }).then(() => { toast("Отвязано"); vPeople(); }, fail); };
  M.querySelectorAll("[data-rm]").forEach((b) => (b.onclick = async () => {
    const k = b.dataset.rm; if (k === mode) return;
    if (k === "open" && !(await ask("Открыть регистрацию для всех? Любой, кто найдёт бота в MAX, сможет сразу создать себе ящик."))) return;
    try { await call("adm_regmode", { mode: k }); hap("s"); toast(k === "open" ? "Открытая регистрация включена" : k === "req" ? "Регистрация по заявкам" : "Регистрация закрыта"); vPeople(); } catch (x) { fail(x); }
  }));
  M.querySelectorAll("[data-ok]").forEach((b) => (b.onclick = () => regApprove(b, vPeople)));
  if ($("#rwrow")) $("#rwrow").onclick = async () => {
    if (d.reg.web && !(await ask("Выключить регистрацию на сайте? Вход на сайт по паролю останется."))) return;
    if (!d.reg.web && !(await ask("Разрешить регистрацию на сайте? При открытой регистрации любой сможет создать ящик без MAX — не больше 3 с одного IP в сутки."))) return;
    try { const r = await call("adm_regweb"); hap("s"); toast(r.web ? "Регистрация на сайте включена" : "Регистрация на сайте выключена"); vPeople(); } catch (x) { fail(x); }
  };
  M.querySelector("#rqrow").onclick = () => {
    const m = sheet("<h3>" + ic("gauge") + ' Размер новых ящиков</h3><p class="muted">Такой размер получат ящики, созданные через бота: по заявке, приглашению или открытой регистрации. При одобрении заявки можно выбрать другой.</p><div id="rqq"></div><div class="btns"><button id="rqsv">Сохранить</button></div>');
    const qp = qPicker(m.querySelector("#rqq"), d.reg.quota || 0, null);
    m.querySelector("#rqsv").onclick = async () => { const q = qp.val(); if (!Number.isInteger(q)) return toast("Укажите размер в ГБ", true); try { const r = await call("adm_regquota", { gb: q }); m.close(); toast(r.message); vPeople(); } catch (x) { fail(x); } };
  };
  M.querySelectorAll("[data-no]").forEach((b) => (b.onclick = async () => { if ((await ask("Отклонить заявку? Человеку придёт сообщение."))) busy(b, async () => { await call("adm_regno", { id: b.dataset.no }); toast("Заявка отклонена"); vPeople(); }); }));
  M.querySelectorAll("[data-cp]").forEach((b) => (b.onclick = () => copyText(b.dataset.cp, "Ссылка скопирована")));
  M.querySelectorAll("[data-sh]").forEach((b) => (b.onclick = () => share("Почтовый ящик на " + ME.host + ": откройте ссылку в MAX, бот создаст ящик.", b.dataset.sh)));
  M.querySelectorAll("[data-del]").forEach((b) => (b.onclick = async () => { if ((await ask("Удалить приглашение? Ссылка перестанет работать."))) busy(b, async () => { await call("adm_invdel", { code: b.dataset.del }); toast("Приглашение удалено"); vPeople(); }); }));
  M.querySelectorAll("[data-ul]").forEach((b) => (b.onclick = () => unlink(b.dataset.ul, b.dataset.un)));
  M.querySelectorAll("[data-qr]").forEach((b) => (b.onclick = () => qrSheet(b.dataset.qr)));
  M.querySelectorAll("[data-uu]").forEach((x) => (x.onclick = () => {
    if (x.dataset.open) return swClose(x);
    const m = sheet('<div style="display:flex;gap:12px;align-items:center">' + avatar(x.dataset.un, x.dataset.ua) + '<div style="min-width:0"><h3 style="margin:0">' + e(x.dataset.un) + '</h3><div class="muted">' + e(x.dataset.ua) + '</div></div></div><p class="muted">Ящик привязан к MAX: человек управляет им через бота. Отвязка не удаляет ящик.</p><div class="btns"><button class="danger" id="uu">' + ic("x") + "Отвязать от MAX</button></div>");
    m.querySelector("#uu").onclick = () => { m.close(); unlink(x.dataset.uu, x.dataset.un); };
  }));
  $("#ia").onclick = () => busy($("#ia"), async () => {
    const r = await call("adm_invadd", { domain: $("#idom").value, n: Number($("#in").value), days: Number($("#idy").value) });
    invCreated(r);
    vPeople();
  });
  bindSwipe(M);
}
let UNREAD = 0;
function setUnread(n) { UNREAD = Math.max(0, Number(n) || 0); setBadge(UNREAD, document.querySelector('.tabs button[data-t="mail"]') ? "mail" : "my"); }
function setBadge(n, t) {
  const b = document.querySelector('.tabs button[data-t="' + (t || "people") + '"]') || (t ? null : document.querySelector('.tabs button[data-t="adm"]')) || (t === "my" ? document.querySelector('.tabs button[data-t="mine"]') : null); if (!b) return;
  let i = b.querySelector(".badge");
  if (!n) { if (i) i.remove(); return; }
  if (!i) { i = document.createElement("i"); i.className = "badge"; b.appendChild(i); }
  if (i.textContent !== String(n > 99 ? "99+" : n)) { i.textContent = n > 99 ? "99+" : n; i.classList.remove("bump"); void i.offsetWidth; i.classList.add("bump"); }
}

// ---------- Мой ящик
function myFwd(d) {
  const s2 = sheet("<h3>" + ic("fwd") + " Пересылка</h3><input id=\"ft\" placeholder=\"адрес@пример.ру, через запятую\" value=\"" + e(d.fw) + '"><div class="muted" style="margin-top:6px">Копия письма остаётся в ящике.</div><div class="btns"><button id="fs">Сохранить</button></div>');
  s2.querySelector("#fs").onclick = async () => { const t = s2.querySelector("#ft").value.trim(); if (!t) return toast("Укажите адрес", true); try { await call("myfwd", { to: t }); toast("Пересылка включена"); s2.close(); vMy(); } catch (x) { fail(x); } };
}
function myVac(d) {
  const s2 = sheet("<h3>" + ic("sun") + " Автоответ</h3><textarea id=\"vt\" placeholder=\"Я в отпуске до 10 января…\">" + e(d.vac.text) + '</textarea><div class="btns"><button id="vs">' + (d.vac.on ? "Сохранить" : "Включить") + "</button></div>");
  s2.querySelector("#vs").onclick = async () => { const t = s2.querySelector("#vt").value.trim(); if (!t) return toast("Напишите текст автоответа", true); try { await call("myvac", { on: true, text: t }); toast("Автоответ включён"); s2.close(); vMy(); } catch (x) { fail(x); } };
}
// Письма, папки, устройства — общие помощники экрана «Мой ящик»
const FNAME = { inbox: "Входящие", sent: "Отправленные", drafts: "Черновики", trash: "Корзина", junk: "Спам", archive: "Архив" };
// Папки без роли, но с привычным английским именем (их создают Thunderbird, Outlook, iPhone) — по-русски
const FALIAS = { archive: "archive", archives: "archive", "sent items": "sent", "sent messages": "sent", "deleted items": "trash", "deleted messages": "trash", "junk e-mail": "junk", "junk email": "junk" };
const frole = (x) => x.role || FALIAS[String(x.name || "").trim().toLowerCase()] || "";
const fnm = (x) => FNAME[frole(x)] || x.name;
const FICON = { inbox: "in", sent: "send", drafts: "pen", trash: "trash", junk: "spam", archive: "pkg" };
const fmtDT = (iso) => { const t = isoTs(iso); if (!t) return ""; const d = new Date(t * 1000), n = new Date(); const t0 = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime() / 1000;
  return (t >= t0 ? "сегодня" : t >= t0 - 86400 ? "вчера" : String(d.getDate()).padStart(2, "0") + "." + String(d.getMonth() + 1).padStart(2, "0") + (d.getFullYear() !== n.getFullYear() ? "." + d.getFullYear() : "")) + " " + hhmm(d); };
// HTML письма → обычный текст: разбор в «неживом» документе, ничего не загружается и не выполняется
// Файл по ссылке сервера: в MAX — внешним браузером, на сайте — скачиваем, не уходя со страницы
async function saveFile(url, name) {
  if (INMAX()) return openLink(url);
  const r = await fetch(url, { credentials: "same-origin" });
  if (!r.ok) throw new Error(r.status === 410 ? "Ссылка устарела — нажмите ещё раз" : "Файл не скачался");
  const b = await r.blob(), u = URL.createObjectURL(b), a = document.createElement("a");
  a.href = u; a.download = name || "файл"; document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(u), 60000);
}
// Письмо как его сверстали: HTML в изолированной рамке (без скриптов, форм и встроенных окон).
// Картинки показываются сразу (mailClean умеет и скрывать их — параметр imgs).
function mailClean(html, imgs, cids) {
  const doc = new DOMParser().parseFromString(String(html || ""), "text/html");
  doc.querySelectorAll("script,iframe,frame,frameset,object,embed,applet,form,base,meta,link,noscript,template,svg script").forEach((x) => x.remove());
  let hid = 0;
  const strip = (v) => v.replace(/url\(\s*(['"]?)\s*(https?:)?\/\/[^)]*\)/gi, () => { hid++; return "none"; });
  doc.querySelectorAll("*").forEach((el) => {
    for (const at of [...el.attributes]) {
      const n = at.name.toLowerCase(), v = at.value;
      if (n.startsWith("on") || n === "formaction" || n === "srcdoc") { el.removeAttribute(at.name); continue; }
      if ((n === "href" || n === "src" || n === "action" || n === "background" || n === "poster" || n === "xlink:href") && /^\s*(javascript|vbscript|data:text)/i.test(v)) { el.removeAttribute(at.name); continue; }
      if (!imgs && n === "style" && /url\(/i.test(v)) el.setAttribute("style", strip(v));
      if (!imgs && n === "background" && /^\s*(https?:)?\/\//i.test(v)) { el.removeAttribute(at.name); hid++; }
    }
    if (el.tagName === "IMG" || el.tagName === "SOURCE") {
      const src = el.getAttribute("src") || "";
      el.removeAttribute("srcset");
      // Картинка внутри письма: сервер отдал её временной ссылкой (cids), иначе убираем
      if (/^cid:/i.test(src)) {
        let k = src.slice(4).trim().replace(/^<|>$/g, "");
        try { k = decodeURIComponent(k); } catch (x) { /* как есть */ }
        const u = cids && (cids[k] || cids[k.toLowerCase()]);
        if (u && /^https:\/\//.test(u)) el.setAttribute("src", u); else el.remove();
        return;
      }
      if (!imgs && /^\s*(https?:)?\/\//i.test(src)) { el.removeAttribute("src"); el.setAttribute("data-hid", "1"); hid++; }
    }
    if (el.tagName === "A") { el.setAttribute("target", "_blank"); el.setAttribute("rel", "noopener noreferrer"); }
  });
  if (!imgs) doc.querySelectorAll("style").forEach((st) => { st.textContent = strip(st.textContent); });
  const css = "<style>html,body{margin:0;padding:0;background:#fff;color:#111;font:15px/1.5 -apple-system,Segoe UI,Roboto,Arial,sans-serif;word-wrap:break-word;overflow-wrap:anywhere}" +
    "body{padding:4px 2px}img{max-width:100%!important;height:auto!important}table{max-width:100%!important}img[data-hid]{display:inline-block;min-width:24px;min-height:12px;background:#eef0f6;border-radius:4px}" +
    "pre{white-space:pre-wrap}a{color:#4f46e5}</style>";
  return { html: "<!DOCTYPE html><html><head><meta charset=\"utf-8\">" + css + (doc.head ? doc.head.innerHTML : "") + "</head><body>" + (doc.body ? doc.body.innerHTML : "") + "</body></html>", hid: hid };
}
function mailFrame(box, html, cids) {
  const draw = (imgs) => {
    const c = mailClean(html, imgs, cids);
    box.innerHTML = '<iframe class="mfr" sandbox="allow-same-origin allow-popups allow-popups-to-escape-sandbox" referrerpolicy="no-referrer" title="Письмо"></iframe>';
    const f = box.querySelector("iframe");
    const fit = () => { try { const d = f.contentDocument; if (d && d.documentElement) f.style.height = Math.max(60, d.documentElement.scrollHeight) + "px"; } catch (x) { /* недоступно */ } };
    f.addEventListener("load", () => {
      fit();
      try {
        const d = f.contentDocument;
        d.querySelectorAll("img").forEach((i) => i.addEventListener("load", fit));
        if (window.ResizeObserver) new ResizeObserver(fit).observe(d.body);
        // Ссылки — как везде в приложении: в MAX внешним браузером, mailto — новым письмом
        d.addEventListener("click", (ev) => {
          const a = ev.target.closest && ev.target.closest("a[href]"); if (!a) return;
          ev.preventDefault();
          const h = a.getAttribute("href") || "";
          if (/^mailto:/i.test(h)) { const to = decodeURIComponent(h.slice(7).split("?")[0] || ""); if (to) compose({ to: to }); return; }
          if (/^https?:\/\//i.test(h)) openLink(h);
        });
      } catch (x) { /* рамка недоступна */ }
    });
    f.srcdoc = c.html;
  };
  draw(true);
}
function html2text(h) {
  try {
    const doc = new DOMParser().parseFromString(String(h || "").replace(/<(br|\/p|\/div|\/tr|\/h[1-6]|\/li|\/blockquote)\b[^>]*>/gi, "$&\n").replace(/<\/t[dh]>/gi, "$& "), "text/html");
    doc.querySelectorAll("script,style,head,title").forEach((x) => x.remove());
    return (doc.body ? doc.body.textContent : "").replace(/[ \t ]+\n/g, "\n").replace(/\n{3,}/g, "\n\n").trim();
  } catch (x) { return ""; }
}
const linkify = (t) => e(t).replace(/https?:\/\/[^\s<]+[^\s<.,;:!?)»"'\]]/g, (u) => '<a href="' + u + '" target="_blank" rel="noopener">' + u + "</a>");
// Одно письмо отдельным экраном; hk — что сделать со строкой списка: seen, unread, gone
const NOPV = "Это просмотр: письма пользователя не открываются — это его переписка";
const MACT = {
  junk: [["notspam", "in", "Не спам", "sec"], ["del", "trash", "Удалить навсегда", "danger"]],
  trash: [["restore", "in", "Восстановить", "sec"], ["del", "trash", "Удалить навсегда", "danger"]],
  sent: [["del", "trash", "Удалить", "sec"]], drafts: [["del", "trash", "Удалить", "sec"]],
  "": [["unread", "mail", "Непрочитанным", "sec"], ["spam", "spam", "Это спам", "sec"], ["del", "trash", "Удалить", "sec"]],
};
// «Имя <адрес>» → аватар, имя крупно, адрес мельче
function mWho(f, dsn) {
  const mm = /^(.*?)\s*<([^>]+)>$/.exec(f || ""), nm = mm ? mm[1] : f || "", ad = mm ? mm[2] : "";
  return '<div class="mwho">' + (dsn ? '<span class="av avd">!</span>' : avatar(nm || ad, ad || nm)) + '<div style="min-width:0"><b>' + e(nm || ad || "без отправителя") + "</b>" + (ad && nm ? '<div class="muted">' + e(ad) + "</div>" : "") + "</div></div>";
}
// Пустая правая колонка почты (широкий экран)
const mEmpty = () => '<div class="m3e">' + empty("mail", "Выберите письмо", "Нажмите на письмо в списке — оно откроется здесь.") + "</div>";
async function mailPage(id, hk) {
  if (PREVIEW) return toast(NOPV, true);
  hk = hk || {};
  const into = hk.into && hk.into.isConnected ? hk.into : null;
  const sk = into ? null : skPage(SK.card(2) + SK.card(6), "Письмо");
  if (into) { into.innerHTML = SK.card(2) + SK.card(6); into.dataset.mid = id; }
  let m;
  try { m = await call("mymail", { id: id }); } catch (x) { if (sk) sk.close(true); else if (into) into.innerHTML = mEmpty(); return fail(x); }
  if (sk && sk.gone()) return;
  if (into && into.dataset.mid !== id) return;
  if (hk.seen) hk.seen();
  const body = m.text && /\S/.test(m.text) ? m.text : html2text(m.html);
  const ds = m.dsn;
  const acts = (MACT[m.role] || MACT[""]).slice();
  if (!["junk", "trash", "drafts"].includes(m.role)) acts.splice(acts.length - 1, 0, ["move", "folder", "В папку", "sec"]);
  const self = (myBox() || "").toLowerCase();
  const others = (m.toe || []).concat(m.cce || []).filter((a) => a && a.toLowerCase() !== self && a.toLowerCase() !== (m.fe || "").toLowerCase());
  const canRe = !["drafts", "junk", "sent"].includes(m.role) && !!(m.rt || m.fe);
  const rbar = '<div class="rbar">' + (canRe ? '<button data-rp="re">' + ic("reply") + "Ответить</button>" + (others.length ? '<button data-rp="all">' + ic("rall") + "Ответить всем</button>" : "") : "") +
    (m.role !== "drafts" ? '<button data-rp="fwd">' + ic("share") + "Переслать</button>" : "") + "</div>";
  const pg_html = (ds ? '<div class="card ' + (ds.temp ? "st-warn" : "st-bad") + '"><div class="status"><span class="ic">' + (ds.temp ? "…" : "!") + "</span><div><b>" + (ds.temp ? "Письмо пока не доставлено" : "Ваше письмо не доставлено") + '</b><div class="muted">' + e(ds.why) + "</div></div></div>" +
      (ds.rcpt && ds.rcpt.length ? '<div class="dsnr"><span class="k">Кому</span> ' + ds.rcpt.map(e).join(", ") + "</div>" : "") +
      (ds.line ? '<div class="dsnl">Ответ сервера: ' + e(ds.line) + "</div>" : "") + "</div>" : "") +
    '<div class="card"><h3 class="msubj">' + e(m.subj || "(без темы)") + "</h3>" +
    '<div class="mhd">' + mWho(m.from, ds) + (m.to ? '<div><span class="k">Кому</span> ' + e(m.to) + "</div>" : "") + (m.cc ? '<div><span class="k">Копия</span> ' + e(m.cc) + "</div>" : "") +
    '<div class="muted">' + e(fmtDT(m.ts)) + "</div></div>" +
    (m.html && /\S/.test(m.html) ? '<div class="mhtml" id="mhtml"></div>' : '<div class="mbody">' + (body ? linkify(body) : '<span class="muted">Текста нет — только вложения.</span>') + "</div>") +
    (m.trunc ? '<div class="muted" style="margin-top:10px">Письмо длинное — здесь его начало. Целиком — в почтовой программе.</div>' : "") +
    '<div class="btns mact">' + acts.map((a) => '<button class="' + a[3] + '" data-op="' + a[0] + '">' + ic(a[1]) + a[2] + "</button>").join("") + "</div></div>" +
    (m.att && m.att.length ? '<div class="card"><h2>' + ic("clip") + " Вложения: " + m.att.length + "</h2>" + m.att.map((a, i) => '<div class="li att" data-att="' + i + '"><span class="tic">' + ic(/image/.test(a.type) ? "eye" : "clip") + '</span><div class="t"><div class="a">' + e(a.name) + '</div><div class="muted">' + fmtB(a.size) + (a.size > 26214400 ? " · больше 25 МБ — только в почтовой программе" : " · нажмите, чтобы открыть") + "</div></div>" + ic("chev", "chev") + "</div>").join("") + "</div>" : "") +
    rbar;
  let pg;
  if (into) {
    into.innerHTML = '<div class="pgc" style="padding:0">' + pg_html + "</div>"; into.scrollTop = 0;
    into.close = () => { into.innerHTML = mEmpty(); delete into.dataset.mid; if (hk.closed) hk.closed(); };
    pg = into;
  } else {
    sk.close(true);
    pg = page(pg_html, "Письмо", true);
  }
  const body0 = body || "";
  const qhead = fmtDT(m.ts) + ", " + (m.from || "");
  pg.querySelectorAll("[data-rp]").forEach((b) => (b.onclick = () => {
    const k = b.dataset.rp, sj = m.subj || "";
    if (k === "fwd") return compose({ subj: (/^(fwd?|пересл)[:.]/i.test(sj) ? "" : "Fwd: ") + sj, fwd: id, natt: (m.att || []).length,
      text: "\n\n---------- Пересланное письмо ----------\nОт: " + (m.from || "") + "\nДата: " + fmtDT(m.ts) + "\nТема: " + sj + (m.to ? "\nКому: " + m.to : "") + "\n\n" + body0 });
    compose({ to: m.rt || m.fe, cc: k === "all" ? others.join(", ") : "", re: id, subj: (/^(re|ответ)[:.]/i.test(sj) ? "" : "Re: ") + sj,
      text: "\n\n" + qhead + " пишет:\n" + body0.split("\n").slice(0, 300).map((l) => "> " + l).join("\n") });
  }));
  const hb = pg.querySelector("#mhtml");
  if (hb) mailFrame(hb, m.html, m.cids || {});
  pg.querySelectorAll("[data-att]").forEach((r) => (r.onclick = async () => {
    const a = m.att[Number(r.dataset.att)];
    if (a && a.size > 26214400) return toast("Файл больше 25 МБ — откройте его в почтовой программе", true);
    r.classList.add("busy");
    try { const x = await call("myatt", { id: id, n: Number(r.dataset.att) }); await saveFile(x.url, a ? a.name : ""); } catch (y) { fail(y); } finally { r.classList.remove("busy"); }
  }));
  pg.querySelectorAll("[data-op]").forEach((b) => (b.onclick = async () => {
    const op = b.dataset.op;
    if (op === "move") return moveSheet(id, () => { if (hk.gone) hk.gone(); pg.close(); });
    if (op === "del" && (m.role === "trash" || m.role === "junk") && !(await ask("Удалить письмо насовсем? Вернуть его не получится."))) return;
    b.disabled = true;
    try {
      const r = await call("mymailact", { id: id, op: op });
      hap("s"); toast(r.message, false, r.gone ? mailUndo(id, op, m.role, hk) : null);
      if (r.gone) { if (hk.gone) hk.gone(); } else if (op === "unread" && hk.unread) hk.unread();
      pg.close();
    } catch (x) { fail(x); b.disabled = false; }
  }));
}
// Начало письма без служебного: ссылки-разметки [текст](адрес) → текст, голые адреса и
// «Если письмо не отображается…» убираются — остаётся то, что читается
function pvClean(t) {
  // Превью обрезано сервером: ссылка «[текст](адр…» без конца — тоже оставляем только текст
  return String(t || "").replace(/\[([^\]]*)\]\((?:https?:|mailto:)[^)]*\)/gi, "$1").replace(/\[([^\]\n]*)\]\([^)]*$/, "$1").replace(/\[([^\]\n]*)$/, "$1").replace(/<?\bhttps?:\/\/\S+>?/gi, " ")
    .replace(/^\s*(если|if)\s[^.!?]{0,60}(не\s*отобража|не\s*видн|display|view)[^.!?]*[.!?]?/gi, " ").replace(/[\u200b-\u200f\u034f\u00ad]+/g, "")
    .replace(/\s{2,}/g, " ").trim();
}
// Строка письма; to — показывать получателя (для «Отправленных» и «Черновиков»)
// Фото коллег из MAX (ME.phs: адрес → картинка) — для писем со своего сервера
const mailAv = (x, to) => '<span class="avw">' + (x.dsn ? '<span class="av avd">!</span>' : avatar(to ? x.to : x.from, to ? x.te || x.to : x.fe || x.from, ((ME && ME.phs) || {})[to ? x.te : x.fe])) + '<span class="md"></span></span>';
const mailRow = (x, to) => '<div class="ml' + (x.seen ? "" : " new") + '" data-mid="' + e(x.id || "") + '">' + mailAv(x, to) + '<div class="t"><div class="mf"><span>' + (to ? "Кому: " + e(x.to || "—") + (x.more ? " и др." : "") : e(x.from || "без отправителя")) + '</span><span class="muted">' + ago(isoTs(x.ts)) + "</span></div>" +
  '<div class="ms">' + (x.dsn ? '<span class="dsn">не доставлено</span>' : "") + (x.att ? '<span title="Есть вложения">' + ic("clip", "att") + "</span>" : "") + e(x.subj || "(без темы)") + "</div>" + (pvClean(x.prev) ? '<div class="mp">' + e(pvClean(x.prev)) + "</div>" : "") + "</div></div>";
// Письма по дням: «Сегодня», «Вчера», «На этой неделе», дальше — месяцы
const MON = ["Январь", "Февраль", "Март", "Апрель", "Май", "Июнь", "Июль", "Август", "Сентябрь", "Октябрь", "Ноябрь", "Декабрь"];
function dayGrp(iso) {
  const t = isoTs(iso); if (!t) return "Раньше";
  const d = new Date(t * 1000), n = new Date(), t0 = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime() / 1000;
  if (t >= t0) return "Сегодня";
  if (t >= t0 - 86400) return "Вчера";
  if (t >= t0 - 6 * 86400) return "На этой неделе";
  if (d.getFullYear() === n.getFullYear() && d.getMonth() === n.getMonth()) return "В этом месяце";
  return MON[d.getMonth()] + (d.getFullYear() !== n.getFullYear() ? " " + d.getFullYear() : "");
}
function mailRows(list, to, st) {
  st = st || { g: "" };
  return list.map((x) => { const g = dayGrp(x.ts); const hd = g !== st.g ? '<div class="mgrp">' + g + "</div>" : ""; st.g = g; return hd + mailRow(x, to); }).join("");
}
// Строка уходит плавно; пустой заголовок дня — вместе с ней
function rowOut(r, done) {
  r.style.height = r.offsetHeight + "px"; r.classList.add("out");
  setTimeout(() => {
    const p = r.previousElementSibling, n = r.nextElementSibling; r.remove();
    if (p && p.classList.contains("mgrp") && (!n || !n.classList.contains("ml"))) p.remove();
    if (done) done();
  }, 320);
}
// «Отменить» для удаления и спама: письмо возвращается в папку, где было
function mailUndo(id, op, role, hk) {
  if (!["del", "spam"].includes(op) || role === "trash" || role === "junk") return null;
  return async () => {
    if (hk && hk.fid) await call("mymailact", { id: id, op: "move", to: hk.fid });
    else await call("mymailact", { id: id, op: op === "spam" ? "notspam" : "restore" });
    if (hk && hk.reload) hk.reload();
  };
}
// Действие над строкой письма (меню, свайп): строка уходит сразу, при ошибке список перечитывается
async function mailAct(r, op, role, hk) {
  if (op === "del" && (role === "trash" || role === "junk") && !(await ask("Удалить письмо насовсем? Вернуть его не получится."))) return;
  const id = r.dataset.mid, gone = op === "del" || op === "spam";
  if (gone) hk.gone();
  try {
    const res = await call("mymailact", { id: id, op: op });
    hap("s"); toast(res.message, false, res.gone ? mailUndo(id, op, role, hk) : null);
    if (!res.gone) { if (op === "unread") hk.unread(); else if (op === "read") hk.seen(); }
  } catch (x) { fail(x); if (gone && hk.reload) hk.reload(); }
}
// Свайп по письму: влево — удалить, вправо — прочитано/непрочитано
function mailSwipe(r, role, hk) {
  const canRead = !["trash", "junk", "sent", "drafts"].includes(role);
  const del = role === "trash" || role === "junk" ? "Удалить навсегда" : "Удалить";
  let x0 = 0, y0 = 0, dx = 0, mode = "";
  r.addEventListener("touchstart", (ev) => { x0 = ev.touches[0].clientX; y0 = ev.touches[0].clientY; dx = 0; mode = ""; }, { passive: true });
  r.addEventListener("touchmove", (ev) => {
    const mx = ev.touches[0].clientX - x0, my = ev.touches[0].clientY - y0;
    if (!mode) mode = Math.abs(mx) > 10 && Math.abs(mx) > Math.abs(my) * 1.2 ? "x" : Math.abs(my) > 10 ? "y" : "";
    if (mode !== "x") return;
    dx = mx > 0 && !canRead ? 0 : Math.max(-160, Math.min(160, mx));
    const l = dx < 0, far = Math.abs(dx) > 90;
    r.classList.add("swing"); r.classList.toggle("l", l); r.classList.toggle("r", !l);
    r.style.setProperty("--dx", dx + "px");
    r.style.setProperty("--sbg", far ? (l ? "var(--bad)" : "var(--acc)") : "rgba(127,127,127,.25)");
    r.style.setProperty("--slbl", JSON.stringify(l ? del : r.classList.contains("new") ? "Прочитано" : "Непрочитано"));
    if (far !== !!r.dataset.far) { r.dataset.far = far ? "1" : ""; if (far) hap("s"); }
  }, { passive: true });
  r.addEventListener("touchend", () => {
    if (mode !== "x") return;
    const d = dx;
    r.classList.remove("swing", "l", "r"); r.style.removeProperty("--dx"); r.dataset.far = "";
    r.dataset.sw = "1"; setTimeout(() => delete r.dataset.sw, 80);
    if (d < -90) mailAct(r, "del", role, hk);
    else if (d > 90 && canRead) mailAct(r, r.classList.contains("new") ? "read" : "unread", role, hk);
  });
}
// o: {fid — папка, reload — перечитать список, into — правая колонка (широкий экран)}
function bindMails(root, onGone, role, o) {
  o = o || {};
  const inbox = role === "inbox";
  root.querySelectorAll("[data-mid]").forEach((r) => {
    if (!r.dataset.mid) return;
    const hk = {
      seen: () => { if (r.classList.contains("new")) { r.classList.remove("new"); if (inbox && !PREVIEW) setUnread(UNREAD - 1); } },
      unread: () => { if (!r.classList.contains("new")) { r.classList.add("new"); if (inbox && !PREVIEW) setUnread(UNREAD + 1); } },
      gone: () => { if (o.into && o.into.dataset.mid === r.dataset.mid && o.into.close) o.into.close(); rowOut(r, onGone); },
      fid: o.fid || "", reload: o.reload || null, into: o.into || null,
      closed: () => r.classList.remove("sel"),
    };
    // Долгое нажатие (или правая кнопка мыши) — меню действий
    let tm = 0, sx = 0, sy = 0, lp = false;
    const menu = () => { lp = true; hap("i", "medium"); r.classList.add("lp"); setTimeout(() => r.classList.remove("lp"), 260); mailMenu(r, role || "", hk); };
    r.addEventListener("pointerdown", (ev) => { lp = false; sx = ev.clientX; sy = ev.clientY; clearTimeout(tm); tm = setTimeout(menu, 480); });
    r.addEventListener("pointermove", (ev) => { if (Math.abs(ev.clientX - sx) > 8 || Math.abs(ev.clientY - sy) > 8) clearTimeout(tm); });
    for (const t of ["pointerup", "pointercancel", "pointerleave"]) r.addEventListener(t, () => clearTimeout(tm));
    r.addEventListener("contextmenu", (ev) => { ev.preventDefault(); clearTimeout(tm); if (!lp) menu(); });
    if ("ontouchstart" in window && !PREVIEW) mailSwipe(r, role || "", hk);
    r.onclick = () => {
      if (lp) { lp = false; return; }
      if (r.dataset.sw) return;
      if (o.into) { root.querySelectorAll(".ml.sel").forEach((x) => x.classList.remove("sel")); r.classList.add("sel"); }
      mailPage(r.dataset.mid, hk);
    };
  });
}
function mailMenu(r, role, hk) {
  if (PREVIEW) return toast(NOPV, true);
  const isNew = r.classList.contains("new");
  const sj = r.querySelector(".ms"), fr = r.querySelector(".mf span");
  const it = [["open", "eye", "Открыть"]]
    .concat(role === "junk" || role === "trash" ? [] : [[isNew ? "read" : "unread", "mail", isNew ? "Прочитанным" : "Непрочитанным"]])
    .concat(["junk", "trash", "drafts"].includes(role) ? [] : [["move", "folder", "В папку…"]])
    .concat((MACT[role] || MACT[""]).filter((a) => a[0] !== "unread").map((a) => [a[0], a[1], a[2]]));
  const m = sheet('<div class="mmh"><b>' + e(fr ? fr.textContent : "") + '</b><div class="muted">' + e(sj ? sj.textContent : "") + '</div></div><div class="mmenu">' +
    it.map((x) => '<button class="' + (x[0] === "del" ? "dng" : "") + '" data-mo="' + x[0] + '">' + ic(x[1]) + x[2] + "</button>").join("") + "</div>");
  m.querySelectorAll("[data-mo]").forEach((b) => (b.onclick = async () => {
    const op = b.dataset.mo; m.close();
    if (op === "open") return mailPage(r.dataset.mid, hk);
    if (op === "move") return moveSheet(r.dataset.mid, () => hk.gone());
    return mailAct(r, op, role, hk);
  }));
}
// Новое письмо, ответ (re — id исходного) или пересылка (fwd — id; вложения перешлёт сервер)
function compose(o) {
  if (PREVIEW) return toast(NOPV, true);
  if (!myBox()) return toast("Сначала нужен почтовый ящик", true);
  o = o || {};
  const plain = !o.re && !o.fwd && !o.to;
  const DK = "jm_draft_" + myBox();
  let dr = null;
  if (plain) try { dr = JSON.parse(localStorage.getItem(DK) || "null"); } catch (x) { dr = null; }
  const pg = page('<div class="card cmp"><label class="cf"><span>Кому</span><input id="cto" inputmode="email" autocapitalize="off" autocomplete="email" spellcheck="false" placeholder="адрес@почта.ру, …"></label>' +
    '<label class="cf" id="ccw" hidden><span>Копия</span><input id="ccc" inputmode="email" autocapitalize="off" spellcheck="false" placeholder="ещё адреса через запятую"></label>' +
    '<button class="ccb" id="ccb">+ Копия</button>' +
    '<label class="cf"><span>Тема</span><input id="csj" maxlength="250" placeholder="О чём письмо"></label>' +
    '<textarea id="ctx" placeholder="Текст письма"></textarea>' +
    (o.natt ? '<div class="cmf">' + ic("clip") + "Вложения исходного письма (" + o.natt + ") уйдут вместе с ним</div>" : "") +
    '<div class="cmf" id="csig">' + ic("mail") + "От: " + e(myBox()) + "</div>" +
    '<div class="btns snd"><button class="big" id="csend">' + ic("send") + 'Отправить</button><button class="sec lat" id="clat" aria-label="Отправить позже" title="Отправить позже">' + ic("clock") + "</button></div></div>", o.re ? "Ответ" : o.fwd ? "Пересылка" : "Новое письмо");
  const T = pg.querySelector("#cto"), C = pg.querySelector("#ccc"), J = pg.querySelector("#csj"), X = pg.querySelector("#ctx"), B = pg.querySelector("#csend");
  const src = dr || o;
  T.value = src.to || ""; C.value = src.cc || ""; J.value = src.subj || ""; X.value = src.text || "";
  const showCc = () => { pg.querySelector("#ccw").hidden = false; pg.querySelector("#ccb").hidden = true; };
  if (C.value) showCc();
  pg.querySelector("#ccb").onclick = () => { showCc(); C.focus(); };
  const grow = () => { X.style.height = "auto"; X.style.height = Math.max(220, X.scrollHeight + 4) + "px"; };
  let tm = 0;
  const save = () => { if (!plain) return; clearTimeout(tm); tm = setTimeout(() => { try { localStorage.setItem(DK, JSON.stringify({ to: T.value, cc: C.value, subj: J.value, text: X.value })); } catch (x) { /* нет места */ } }, 400); };
  X.addEventListener("input", () => { grow(); save(); });
  for (const i of [T, C, J]) i.addEventListener("input", save);
  setTimeout(() => { grow(); if (!T.value) T.focus(); else { X.focus(); try { X.setSelectionRange(0, 0); } catch (x) { /* старый браузер */ } X.scrollTop = 0; } }, 320);
  if (dr && (dr.to || dr.text)) toast("Черновик восстановлен");
  // Подсказки адресов и подпись — с сервера, не задерживая открытие
  let CT = [], SIG = "";
  const sigLine = () => {
    const el = pg.querySelector("#csig"); if (!el) return;
    const t = SIG.split("\n").filter(Boolean).slice(0, 2).join(" · ");
    el.innerHTML = ic("mail") + "<span>От: " + e(myBox()) + " · " + (t ? "подпись «" + e(t.length > 34 ? t.slice(0, 34) + "…" : t) + '» · <a href="#" id="csge">изменить</a>' : 'без подписи · <a href="#" id="csge">добавить</a>') + "</span>";
    el.querySelector("#csge").onclick = (ev) => { ev.preventDefault(); sigSheet(SIG, ME.name, myBox(), async (v) => { await call("mysig", { text: v }); SIG = v; sigLine(); }); };
  };
  call("mycontacts").then((r) => { CT = r.list || []; SIG = r.sig || ""; sigLine(); }).catch(() => null);
  acBind(T, () => CT); acBind(C, () => CT);
  const send = async (at) => {
    if (!T.value.trim() && !C.value.trim()) { toast("Укажите, кому отправить", true); return T.focus(); }
    if (!J.value.trim() && !(await ask(at ? "Запланировать письмо без темы?" : "Отправить письмо без темы?"))) return;
    B.disabled = true; L.disabled = true;
    try {
      const r = await call("mysend", Object.assign({ to: T.value, cc: C.value, subj: J.value, text: X.value, re: o.re || "", fwd: o.fwd || "" }, at ? { at: at } : {}));
      if (plain) try { localStorage.removeItem(DK); } catch (x) { /* нет хранилища */ }
      clearTimeout(tm); pg.close(); hap("n", "success");
      toast(r.sched ? "Письмо уйдёт " + whenTxt(r.at * 1000) + " · список — в «Почте»" : r.message || "Письмо отправлено");
      if (TAB === "my") vMy();
    } catch (x) { fail(x); B.disabled = false; L.disabled = false; }
  };
  const L = pg.querySelector("#clat");
  B.onclick = () => send(0);
  L.onclick = () => laterSheet((ts) => send(Math.floor(ts / 1000)));
}
// Подсказки адресов под полем «Кому»: последний адрес после запятой ищется по имени и адресу
function acBind(inp, list) {
  const dd = document.createElement("div"); dd.className = "acl"; dd.hidden = true;
  (inp.closest("label") || inp).after(dd);
  let M = [];
  const tok = () => { const v = inp.value, i = v.lastIndexOf(","); return { pre: i >= 0 ? v.slice(0, i + 1) + " " : "", q: v.slice(i + 1).trim().toLowerCase() }; };
  const pick = (c) => { const t = tok(); inp.value = t.pre + (c.n ? c.n.replace(/[<>",;]/g, "") + " <" + c.e + ">" : c.e) + ", "; dd.hidden = true; inp.dispatchEvent(new Event("input")); inp.focus(); };
  const show = () => {
    const L = list() || [], t = tok(), have = inp.value.toLowerCase();
    if (!t.q) { dd.hidden = true; return; }
    M = L.filter((c) => (c.e.indexOf(t.q) >= 0 || (c.n || "").toLowerCase().indexOf(t.q) >= 0) && have.indexOf(c.e + ">,") < 0 && have.indexOf(c.e + ",") < 0).slice(0, 5);
    if (!M.length || (M.length === 1 && M[0].e === t.q)) { dd.hidden = true; return; }
    dd.innerHTML = M.map((c, i) => '<button type="button" data-i="' + i + '"><b>' + e(c.n || c.e) + "</b>" + (c.n ? "<small>" + e(c.e) + "</small>" : "") + "</button>").join("");
    dd.hidden = false;
    dd.querySelectorAll("button").forEach((b) => b.addEventListener("pointerdown", (ev) => { ev.preventDefault(); pick(M[+b.dataset.i]); }));
  };
  inp.addEventListener("input", show);
  inp.addEventListener("keydown", (ev) => { if ((ev.key === "Enter" || ev.key === "Tab") && !dd.hidden && M.length) { ev.preventDefault(); pick(M[0]); } else if (ev.key === "Escape") dd.hidden = true; });
  inp.addEventListener("blur", () => setTimeout(() => (dd.hidden = true), 150));
}
// «сегодня в 18:00», «завтра в 9:00», «пн, 22.12 в 9:00»
function whenTxt(ms) {
  const d = new Date(ms), n = new Date(), hm = d.getHours() + ":" + String(d.getMinutes()).padStart(2, "0");
  const day = (x) => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime();
  const dd = Math.round((day(d) - day(n)) / 864e5);
  if (dd === 0) return "сегодня в " + hm;
  if (dd === 1) return "завтра в " + hm;
  if (dd === 2) return "послезавтра в " + hm;
  return ["вс", "пн", "вт", "ср", "чт", "пт", "сб"][d.getDay()] + ", " + String(d.getDate()).padStart(2, "0") + "." + String(d.getMonth() + 1).padStart(2, "0") + " в " + hm;
}
// Выбор времени отправки: готовые варианты и своё время
function laterSheet(cb) {
  const now = new Date(), at = (dd, h) => { const d = new Date(now.getFullYear(), now.getMonth(), now.getDate() + dd, h, 0, 0); return d.getTime(); };
  const opts = [];
  if (now.getHours() < 17) opts.push(["Сегодня вечером", at(0, 18)]);
  opts.push(["Завтра утром", at(1, 9)], ["Завтра днём", at(1, 14)]);
  const toMon = (8 - now.getDay()) % 7 || 7;
  if (toMon > 1) opts.push(["В понедельник", at(toMon, 9)]);
  const iso = (t) => { const d = new Date(t - new Date(t).getTimezoneOffset() * 6e4); return d.toISOString().slice(0, 16); };
  const m = sheet("<h3>" + ic("clock") + ' Отправить позже</h3><div class="whn">' + opts.slice(0, 4).map((x, i) => '<button class="sec" data-w="' + i + '"><b>' + x[0] + "</b><small>" + whenTxt(x[1]) + "</small></button>").join("") + "</div>" +
    '<div class="lbl">Своё время</div><input type="datetime-local" id="wdt" min="' + iso(Date.now() + 120000) + '" max="' + iso(Date.now() + 30 * 864e5) + '" value="' + iso(at(1, 9)) + '">' +
    '<div class="btns"><button id="wok">' + ic("clock") + 'Запланировать</button></div><p class="muted">Письмо полежит в «Черновиках» и уйдёт само, даже если телефон выключен. Отменить можно в «Почте» → «Запланированные».</p>');
  m.querySelectorAll("[data-w]").forEach((b) => (b.onclick = () => { m.close(); cb(opts[+b.dataset.w][1]); }));
  m.querySelector("#wok").onclick = () => {
    const v = m.querySelector("#wdt").value, t = v ? new Date(v).getTime() : 0;
    if (!t || t < Date.now() + 60000) return toast("Выберите время позже, чем сейчас", true);
    if (t > Date.now() + 30 * 864e5) return toast("Не дальше чем через месяц", true);
    m.close(); cb(t);
  };
}
// Запланированные письма: отправить сейчас или отменить
async function schedSheet(after) {
  let r;
  try { r = await call("mysched"); } catch (x) { return fail(x); }
  const L = r.list || [];
  const m = sheet("<h3>" + ic("clock") + ' Запланированные</h3><div class="list">' + (L.length ? L.map((x) => '<div class="li sli" style="cursor:default"><span class="tic">' + ic("clock") + '</span><div class="t"><div class="a">' + e(x.subj || "без темы") + '</div><div class="muted">' + e(x.to) + " · " + whenTxt(x.at * 1000) + "</div>" +
    '<div class="btns" style="margin-top:6px"><button class="sec" data-sn="' + e(x.id) + '">' + ic("send") + 'Отправить сейчас</button><button class="sec" data-sx="' + e(x.id) + '">' + ic("x") + "Отменить</button></div></div></div>").join("") : empty("clock", "Ничего не запланировано", "Нажмите " + ic("clock") + " рядом с «Отправить», чтобы письмо ушло позже.")) + "</div>");
  const act = async (id, op, b) => {
    b.disabled = true;
    try { const x = await call("myschedx", { id: id, op: op }); toast(x.message); m.close(); if (after) after(); } catch (y) { fail(y); b.disabled = false; }
  };
  m.querySelectorAll("[data-sn]").forEach((b) => (b.onclick = () => act(b.dataset.sn, "now", b)));
  m.querySelectorAll("[data-sx]").forEach((b) => (b.onclick = async () => { if ((await ask("Отменить отправку? Письмо останется в «Черновиках»."))) act(b.dataset.sx, "cancel", b); }));
}
// Название папки: новая или переименование
function folderName(title, val, cb) {
  const s = sheet("<h3>" + ic("folder") + " " + e(title) + '</h3><input id="fnm" maxlength="60" placeholder="Например: Работа, Счета, Семья"><div class="btns"><button id="fns">' + ic("check") + "Сохранить</button></div>");
  const i = s.querySelector("#fnm"), b = s.querySelector("#fns");
  i.value = val || "";
  setTimeout(() => i.focus(), 300);
  i.onkeydown = (ev) => { if (ev.key === "Enter") b.click(); };
  b.onclick = async () => {
    const v = i.value.trim(); if (!v) return toast("Введите название", true);
    b.disabled = true;
    try { await cb(v); s.close(); } catch (x) { fail(x); b.disabled = false; }
  };
}
// «В папку…»: выбрать, куда перенести письмо
async function moveSheet(id, done) {
  let fl;
  try { fl = (await call("myfolders")).folders.filter((x) => !["drafts", "sent", "junk", "trash"].includes(x.role)); } catch (x) { return fail(x); }
  const m = sheet("<h3>" + ic("folder") + ' В папку</h3><div class="list">' + fl.map((x) => '<div class="li" data-to="' + e(x.id) + '" data-tn="' + e(fnm(x)) + '"><span class="tic">' + ic(FICON[frole(x)] || "folder") + '</span><div class="t"><div class="a">' + e(fnm(x)) + '</div><div class="muted">' + x.total + " " + plural(x.total, "письмо", "письма", "писем") + "</div></div>" + ic("chev", "chev") + "</div>").join("") +
    '</div><div class="btns"><button class="sec" id="mvn">' + ic("plus") + "Новая папка</button></div>");
  const mv = async (to, nm) => {
    try { await call("mymailact", { id: id, op: "move", to: to }); m.close(); hap("s"); toast("Перенесено в «" + nm + "»"); if (done) done(); } catch (x) { fail(x); }
  };
  m.querySelectorAll("[data-to]").forEach((r) => (r.onclick = () => mv(r.dataset.to, r.dataset.tn)));
  m.querySelector("#mvn").onclick = () => folderName("Новая папка", "", async (v) => {
    await call("myfolder", { op: "add", name: v });
    const f = (await call("myfolders")).folders.find((x) => !x.role && x.name.toLowerCase() === v.toLowerCase());
    if (f) await mv(f.id, f.name); else m.close();
  });
}
// Почта по папкам, по 25 писем; fid — с какой папки начать (по умолчанию «Входящие»)
async function mailsPage(fid) {
  if (PREVIEW) return toast(NOPV, true);
  const W3 = wide();
  markTab("mail");
  const m = W3
    ? page('<div class="m3"><div class="m3f"><button class="big" id="mnew">' + ic("pen") + 'Написать</button><div class="msrch">' + ic("search") + '<input id="msq" type="search" placeholder="Поиск: тема, текст, адрес" maxlength="100" enterkeyhint="search"></div><div class="seg" id="fseg">' + SK.chips(4) + '</div></div><div class="card m3l" id="mlist">' + SK.mrows(8) + '</div><div class="m3r" id="mread">' + mEmpty() + "</div></div>", "Почта")
    : page('<div class="seg" id="fseg">' + SK.chips(4) + '</div><div class="btns" style="margin:0 0 12px"><button class="big" id="mnew">' + ic("pen") + 'Написать письмо</button></div><div class="msrch">' + ic("search") + '<input id="msq" type="search" placeholder="Поиск: тема, текст, адрес" maxlength="100" enterkeyhint="search"></div><div class="card" id="mlist">' + SK.mrows(6) + "</div>", "Почта");
  if (W3) { m.classList.add("full"); document.body.classList.remove("split"); }
  m.querySelector("#mnew").onclick = () => compose();
  const schedBtn = () => call("mysched").then((r) => {
    const n = (r.list || []).length, old = m.querySelector("#msch"); if (old) old.remove();
    if (!n) return;
    const b = document.createElement("button"); b.className = "sec schb"; b.id = "msch";
    b.innerHTML = ic("clock") + "Запланированные" + '<span class="pill info">' + n + "</span>";
    b.onclick = () => schedSheet(schedBtn);
    (W3 ? m.querySelector(".m3f") : m.querySelector("#mlist")).insertAdjacentElement(W3 ? "beforeend" : "beforebegin", b);
  }).catch(() => null);
  schedBtn();
  const box = m.querySelector("#mlist"), seg = m.querySelector("#fseg"), rd = m.querySelector("#mread");
  let FL = [], cur = fid || "", pos = 0, total = 0, gen = 0, st = { g: "" }, Q = "", qt = 0;
  try { FL = (await call("myfolders")).folders.filter((x) => !x.sub || x.total); } catch (x) { FL = []; }
  if (!cur) cur = (FL.find((x) => x.role === "inbox") || {}).id || "";
  const fo = () => FL.find((x) => x.id === cur) || { role: "inbox", name: "Inbox" };
  const head = () => {
    const f = fo(), h2 = box.querySelector("h2");
    h2.innerHTML = e(fnm(f)) + ": " + total + (f.role === "trash" || f.role === "junk" ? ' <span class="muted" style="font-weight:400;font-size:12.5px">· удаляются насовсем</span>' : "") +
      (f.role ? "" : '<button class="fopt" aria-label="Папка">' + ic("more") + "</button>");
    const fb = h2.querySelector(".fopt");
    if (fb) fb.onclick = () => {
      const s = sheet('<div class="mmh"><b>' + ic("folder") + " " + e(f.name) + '</b><div class="muted">' + total + " " + plural(total, "письмо", "письма", "писем") + '</div></div><div class="mmenu"><button data-fo="ren">' + ic("pen") + 'Переименовать</button><button class="dng" data-fo="del">' + ic("trash") + "Удалить папку</button></div>");
      s.querySelector("[data-fo=ren]").onclick = () => { s.close(); folderName("Переименовать папку", f.name, async (v) => { const r = await call("myfolder", { op: "ren", id: f.id, name: v }); toast(r.message); m.refresh(); }); };
      s.querySelector("[data-fo=del]").onclick = async () => {
        if (!(await ask("Удалить папку «" + f.name + "»?" + (total ? " " + total + " " + plural(total, "письмо перейдёт", "письма перейдут", "писем перейдут") + " в «Корзину»." : "")))) return;
        s.close();
        try { const r = await call("myfolder", { op: "del", id: f.id }); toast(r.message); cur = (FL.find((x) => x.role === "inbox") || {}).id || ""; m.refresh(); } catch (x) { fail(x); }
      };
    };
  };
  const more = async () => {
    const g = gen, f = fo();
    const r = await call("mymails", Q ? { pos: pos, box: cur, q: Q } : { pos: pos, box: cur });
    if (g !== gen) return;
    total = r.total;
    if (!pos) { box.innerHTML = "<h2></h2>"; head(); if (Q) box.querySelector("h2").innerHTML = "Найдено в «" + e(fnm(f)) + "»: " + total; }
    const old = box.querySelector("#mm"); if (old) old.remove();
    if (!r.list.length && !pos && Q) box.insertAdjacentHTML("beforeend", empty("search", "Ничего не найдено", "Попробуйте другое слово или другую папку.", "", "empty-search"));
    else if (!r.list.length && !pos) box.insertAdjacentHTML("beforeend", empty(FICON[frole(f)] || "in", frole(f) === "trash" ? "Корзина пуста" : "Писем нет", "В папке «" + (fnm(f)) + "» пусто.", "", ["trash", "junk"].includes(frole(f)) ? "empty-trash" : "empty-inbox"));
    if (!pos) st = { g: "" };
    box.insertAdjacentHTML("beforeend", mailRows(r.list, f.role === "sent" || f.role === "drafts", st));
    pos += r.list.length;
    if (pos < total) { box.insertAdjacentHTML("beforeend", '<div class="btns" id="mm"><button class="sec">Показать ещё</button></div>'); box.querySelector("#mm button").onclick = () => more().catch(fail); }
    bindMails(box, () => { total--; pos--; head(); }, f.role, { fid: cur, reload: () => open(cur), into: rd });
  };
  const open = (id) => {
    if (rd && id !== cur) rd.innerHTML = mEmpty();
    cur = id; pos = 0; gen++;
    seg.querySelectorAll("[data-f]").forEach((b) => b.classList.toggle("on", b.dataset.f === cur));
    box.innerHTML = SK.mrows(6);
    more().catch((x) => { box.innerHTML = errBox(x.message); });
  };
  const chips = () => {
    seg.innerHTML = FL.map((x) => '<button data-f="' + e(x.id) + '" class="' + (x.id === cur ? "on" : "") + (x.role === "trash" || x.role === "junk" ? " mut" : "") + '">' + ic(FICON[frole(x)] || "folder") + e(fnm(x)) + (x.unread && x.role !== "trash" ? ' <span class="cnt">' + x.unread + "</span>" : "") + "</button>").join("") +
      '<button data-nf="1" class="mut">' + ic("plus") + "Папка</button>";
    seg.querySelector("[data-nf]").onclick = () => folderName("Новая папка", "", async (v) => { const r = await call("myfolder", { op: "add", name: v }); toast(r.message); m.refresh(); });
    seg.querySelectorAll("[data-f]").forEach((b) => (b.onclick = () => { if (b.dataset.f !== cur) { hap("s"); open(b.dataset.f); } }));
    const on = seg.querySelector(".on"); if (on && on.scrollIntoView) on.scrollIntoView({ inline: "center", block: "nearest" });
    const fend = () => seg.classList.toggle("end", seg.scrollLeft + seg.clientWidth >= seg.scrollWidth - 4);
    seg.onscroll = fend; fend();
    const ib = FL.find((x) => x.role === "inbox"); if (ib) setUnread(ib.unread);
  };
  if (FL.length) chips(); else seg.style.display = "none";
  // Поиск по текущей папке: через полсекунды после ввода
  const qi = m.querySelector("#msq");
  qi.oninput = () => { clearTimeout(qt); qt = setTimeout(() => { const v = qi.value.trim(); if (v === Q) return; Q = v; open(cur, true); }, 450); };
  qi.onkeydown = (ev) => { if (ev.key === "Escape" && qi.value) { ev.stopPropagation(); qi.value = ""; qi.oninput(); } };
  m.refresh = async () => {
    try { FL = (await call("myfolders")).folders.filter((x) => !x.sub || x.total); if (FL.length) { seg.style.display = ""; chips(); } } catch (x) { /* список останется прежним */ }
    open(cur);
  };
  open(cur);
}
// Устройства: отдельный пароль на каждое
function addDevice(after) {
  const m = sheet("<h3>" + ic("phone") + ' Новое устройство</h3><p class="muted">Отдельный пароль для телефона или программы. Если устройство потеряется — удалите его пароль, основной менять не придётся.</p>' +
    '<input id="dv" placeholder="Например: iPhone, рабочий ноутбук" maxlength="60"><div class="btns"><button id="dva">' + ic("plus") + "Создать пароль</button></div>");
  m.querySelector("#dva").onclick = async () => {
    const b = m.querySelector("#dva"); b.disabled = true;
    try { const r = await call("myapp", { desc: m.querySelector("#dv").value.trim() }); m.close(); secretSheet("Пароль для устройства", myBox(), r.password, "Вставьте его в почтовую программу вместо основного пароля. Показывается один раз."); if (after) after(); }
    catch (x) { fail(x); b.disabled = false; }
  };
}
function askAdmin() {
  const m = sheet("<h3>" + ic("bell") + ' Написать администратору</h3><div class="chat" id="qch"></div><p class="muted">Опишите, что случилось: не приходит почта, не входит на телефоне, нужен ещё ящик… ' + (ME.web ? "Ответ появится здесь и придёт письмом на ваш ящик." : "Ответ придёт в MAX и появится здесь.") + '</p><textarea id="qt" rows="5" maxlength="1500" placeholder="Например: с утра не отправляются письма с телефона"></textarea><div class="btns"><button id="qs">' + ic("send") + "Отправить</button></div>");
  m.querySelector("#qs").onclick = async () => {
    const t = m.querySelector("#qt").value.trim(); if (!t) return toast("Напишите, что случилось", true);
    const b = m.querySelector("#qs"); b.disabled = true;
    try { await call("myask", { text: t }); m.close(); toast(ME.web ? "Отправлено — ответ появится здесь и придёт письмом" : "Отправлено — ответ придёт в MAX и появится здесь"); } catch (x) { fail(x); b.disabled = false; }
  };
  if (PREVIEW) return;
  call("mychat").then((r) => {
    const ms = (r && r.msgs) || [], c = m.querySelector("#qch");
    if (!ms.length || !c) return;
    c.innerHTML = ms.map((x) => '<div class="' + (x.f === "a" ? "ba" : "bu") + '"><div class="bt">' + e(x.t) + '</div><div class="bm">' + (x.f === "a" ? "Администратор · " : "") + ago(x.ts) + "</div></div>").join("");
    c.scrollTop = c.scrollHeight;
    const t = $("#mh small"); if (t) t.textContent = "задать вопрос";
    const n = $("#myans"); if (n) n.remove();
  }).catch(() => null);
}
// QR-код в шторке: kind — profile | android | vcard
async function qrShow(kind, title, text, extra) {
  let r;
  try { r = await call("myqr", { kind: kind }); } catch (x) { return fail(x); }
  const svg = String(r.svg || ""), i = svg.indexOf("<svg");
  const m = sheet("<h3>" + ic("qr") + " " + e(title) + '</h3><p class="muted">' + text + '</p><div class="qr">' + (i >= 0 ? svg.slice(i) : "") + "</div>" + (extra || ""));
  return { m: m, r: r };
}
// Перенос почты из старого ящика: строка состояния и шторка
function impLine(s) {
  if (!s || s.st === "none") return "";
  if (s.st === "run") return "идёт перенос" + (s.t ? ": " + s.n + " из " + s.t : "…");
  if (s.st === "ok") return "перенесено " + s.moved + " " + plural(s.moved, "письмо", "письма", "писем") + " из " + e(s.from) + " · " + ago(s.ts);
  return "не получилось · " + ago(s.ts) + " — нажмите, чтобы повторить";
}
const IMPP = [["yandex", "Яндекс", "https://id.yandex.ru/security/app-passwords", "Яндекс ID → «Безопасность» → «Пароли приложений» → «Почта». И в Почте: «Все настройки» → «Почтовые программы» → включите «С сервера imap.yandex.ru»."],
  ["mailru", "Mail.ru", "https://account.mail.ru/user/2-step-auth/passwords/", "«Настройки» → «Безопасность» → «Пароли для внешних приложений» → «Добавить», доступ — «IMAP/SMTP»."],
  ["gmail", "Gmail", "https://myaccount.google.com/apppasswords", "Нужна двухэтапная проверка. Затем «Аккаунт Google» → «Пароли приложений» → создайте пароль. «Вся почта» не переносится — она дублирует папки."],
  ["other", "Другой", "", "Подойдёт любая почта с доступом по IMAP (порт 993, SSL). Адрес сервера есть в справке вашей почты — обычно imap.домен."]];
async function impSheet(after) {
  let st = null;
  try { st = (await call("myimport")).imp; } catch (x) { st = null; }
  let tm = 0;
  const m = sheet('<div class="imp" id="impb"></div>');
  const body = m.querySelector("#impb");
  const prog = (s) => {
    const p = s.t ? Math.min(100, Math.round(s.n * 100 / s.t)) : 0;
    body.innerHTML = "<h3>" + ic("down") + " Переношу почту</h3><p class=\"muted\">Из " + e(s.from) + " → " + e(myBox()) + '</p><div class="pbar"><i style="width:' + (s.t ? p : 8) + '%"></i></div><div class="muted">' + (s.t ? s.n + " из " + s.t + " · " + p + "%" : "Готовлюсь… считаю письма") + "</div>" +
      '<p class="muted">Можно закрыть — перенос идёт на сервере. Когда закончится, бот напишет в MAX.</p>';
  };
  const poll = async () => {
    if (!document.body.contains(body)) return;
    try { st = (await call("myimport")).imp; } catch (x) { return; }
    if (st.st === "run") { prog(st); tm = setTimeout(poll, 4000); } else { form(); if (after) after(); }
  };
  const form = () => {
    let pv = "yandex";
    const res = st && st.st !== "none" && st.st !== "run" ? '<div class="card ' + (st.st === "ok" ? "st-ok" : "st-bad") + '" style="margin:0 0 10px"><div class="status"><span class="ic">' + ic(st.st === "ok" ? "check" : "x") + "</span><div><b>" + (st.st === "ok" ? "Перенесено: " + st.moved + " " + plural(st.moved, "письмо", "письма", "писем") : "Последний перенос не удался") + '</b><div class="muted">' + (st.st === "ok" ? "из " + e(st.from) + " · " + ago(st.ts) + (st.skipped ? " · уже были: " + st.skipped : "") + ". Повторный перенос докачает только новые." : e(st.why || "Ошибок: " + st.errs)) + "</div></div></div></div>" : "";
    body.innerHTML = "<h3>" + ic("down") + " Перенести почту</h3>" + res +
      '<div class="prov seg">' + IMPP.map((x) => '<button data-pv="' + x[0] + '">' + x[1] + "</button>").join("") + "</div>" +
      '<label class="lbl" for="isrv" id="isrvl" hidden>IMAP-сервер</label><input id="isrv" hidden placeholder="imap.firma.ru" autocapitalize="off" spellcheck="false">' +
      '<label class="lbl" for="ilog">Адрес старого ящика</label><input id="ilog" inputmode="email" autocapitalize="off" spellcheck="false" placeholder="ivan@yandex.ru"' + (st && st.from ? ' value="' + e(st.from) + '"' : "") + ">" +
      '<label class="lbl" for="ipw">Пароль приложения</label><input id="ipw" type="password" autocomplete="off" placeholder="не обычный пароль">' +
      '<div class="hint" id="ihint"></div>' +
      tgl("iall", "Перенести «Корзину» и «Спам»", "обычно не нужно", false, "trash") +
      '<div class="btns"><button id="igo">' + ic("down") + "Начать перенос</button></div>" +
      '<p class="muted">Письма копируются в те же папки, в старом ящике ничего не удаляется. Повтор не создаёт дублей. Пароль не сохраняется.</p>';
    const setPv = (k) => {
      pv = k; const x = IMPP.find((y) => y[0] === k);
      body.querySelectorAll("[data-pv]").forEach((b) => b.classList.toggle("on", b.dataset.pv === k));
      body.querySelector("#isrv").hidden = body.querySelector("#isrvl").hidden = k !== "other";
      body.querySelector("#ihint").innerHTML = "<b>Пароль приложения:</b> " + e(x[3]) + (x[2] ? ' <a href="' + x[2] + '" target="_blank" rel="noopener">Открыть →</a>' : "");
    };
    body.querySelectorAll("[data-pv]").forEach((b) => (b.onclick = () => { hap("s"); setPv(b.dataset.pv); }));
    const lg = body.querySelector("#ilog");
    const guess = () => { const d = (lg.value.split("@")[1] || "").toLowerCase(); const k = /^(yandex\.|ya\.ru)/.test(d) ? "yandex" : /^(mail|inbox|list|bk)\.ru$/.test(d) ? "mailru" : /^(gmail|googlemail)\.com$/.test(d) ? "gmail" : ""; if (k && k !== pv) setPv(k); };
    lg.addEventListener("change", guess);
    setPv(pv); guess();
    body.querySelector("#igo").onclick = async (ev) => {
      const b = ev.currentTarget;
      if (!lg.value.trim()) { toast("Введите адрес старого ящика", true); return lg.focus(); }
      if (!body.querySelector("#ipw").value) { toast("Введите пароль приложения", true); return body.querySelector("#ipw").focus(); }
      b.disabled = true;
      try {
        const r = await call("myimport", { op: "start", host: pv, server: body.querySelector("#isrv").value, login: lg.value.trim(), pass: body.querySelector("#ipw").value, all: body.querySelector("[data-tg=iall]").checked });
        st = r.imp; hap("n", "success"); toast("Перенос начался");
        if (st.st === "run") { prog(st); tm = setTimeout(poll, 4000); } else form();
      } catch (x) { fail(x); b.disabled = false; }
    };
  };
  if (st && st.st === "run") { prog(st); tm = setTimeout(poll, 4000); } else form();
  const cl = m.close; m.close = () => { clearTimeout(tm); cl(); };
}
// Настройки уведомлений о новых письмах
function wpSheet(wp, after) {
  wp = wp || { quiet: "", prev: true, from: "" };
  const Q = [["", "Нет"], ["22-7", "22–7"], ["23-8", "23–8"], ["0-9", "0–9"]];
  let q = Q.some((x) => x[0] === wp.quiet) ? wp.quiet : "";
  const m = sheet("<h3>" + ic("bell") + " Уведомления о письмах</h3>" +
    '<div class="lbl">Тихие часы — уведомления приходят без звука</div><div class="seg">' + Q.map((x) => '<button class="' + (x[0] === q ? "on" : "") + '" data-q="' + x[0] + '">' + x[1] + "</button>").join("") + "</div>" +
    tgl("pv", "Показывать начало письма", "иначе — только от кого и тема", wp.prev !== false, "eye") +
    '<div class="lbl">Только от этих отправителей</div><textarea id="wf" rows="3" placeholder="boss@firma.ru, @bank.ru, nalog.ru">' + e(wp.from || "") + "</textarea>" +
    '<div class="muted" style="margin-top:6px">Адреса или домены через запятую. Пусто — обо всех письмах во «Входящих». Спам не присылается.</div><div class="btns"><button id="ws">Сохранить</button></div>');
  m.querySelectorAll("[data-q]").forEach((b) => (b.onclick = () => { q = b.dataset.q; hap("s"); m.querySelectorAll("[data-q]").forEach((x) => x.classList.toggle("on", x === b)); }));
  m.querySelector("#ws").onclick = async () => {
    try { await call("mywprefs", { quiet: q, prev: m.querySelector("[data-tg=pv]").checked, from: m.querySelector("#wf").value }); m.close(); toast("Сохранено"); if (after) after(); } catch (x) { fail(x); }
  };
}
// Проверка ящика: что стоит поправить
function myCheck(d, x, f, p) {
  const it = [];
  const pq = d.q > 0 ? Math.round((d.used * 100) / d.q) : 0;
  const sec = secItems(d, x, p).filter((i) => !i[0]);
  if (sec.length) it.push(["warn", "shield", sec.length === 1 ? sec[0][2] : "Безопасность: есть что проверить — " + sec.length, sec.length === 1 ? sec[0][3] : sec.map((i) => i[2]).join(" · "), "prof", "Открыть профиль"]);
  if (!d.napp) it.push(["info", "phone", "Нет отдельного пароля для телефона", "Если телефон потеряется, его можно будет отключить, не меняя основной пароль.", "dev", "Создать"]);
  if (f && f.trash && f.junk && f.trash.size + f.junk.size > 50 * 1048576) it.push(["info", "trash", "В корзине и спаме " + fmtB(f.trash.size + f.junk.size), "Их можно очистить и освободить место.", "space", "Посмотреть"]);
  if (d.vac && d.vac.on) it.push(["info", "sun", "Включён автоответ", "Не забудьте выключить, когда вернётесь.", "vac", "Выключить"]);
  if (!d.watch && !ME.web) it.push(["info", "bell", "Уведомления о письмах выключены", "Бот может сообщать о каждом новом письме.", "watch", "Включить"]);
  if (p && !p.bday && !p.asked) it.push(["info", "gift", "Расскажите о себе", "Дата рождения — и бот поздравит вас в этот день.", "prof", "Заполнить"]);
  if (!it.length && pq >= 90) return "";
  if (!it.length) return '<div class="card allok">' + pic("all-ok", '<span class="ic">✓</span>') + '<div><b>С ящиком всё в порядке</b><div class="muted">место есть, пересылок наружу нет, входы обычные</div></div></div>';
  const col = { bad: "bad", warn: "warn", info: "acc" };
  return '<div class="card"><h2>' + ic("check") + " Проверка ящика</h2>" + it.map((x) => '<div class="td"><span class="tic" style="--c:var(--' + col[x[0]] + ')">' + ic(x[1]) + '</span><div class="t"><b>' + e(x[2]) + '</b><div class="muted">' + e(x[3]) + '</div><div class="act"><button class="' + (x[0] === "info" ? "sec" : "") + '" data-fix="' + x[4] + '">' + e(x[5]) + "</button></div></div></div>").join("") + "</div>";
}
function spaceHtml(d, f) {
  if (!f || !f.folders) return "";
  const cnt = (n) => n + " " + plural(n, "письмо", "письма", "писем");
  return '<div class="card" id="myspace"><h2>' + ic("disk") + " Место в ящике</h2>" + usage(d.used, d.q) +
    (d.q > 0 ? '<div class="btns" style="margin:4px 0 8px"><button class="sec" data-fix="more">' + ic("plus") + "Попросить больше места</button></div>" : "") +
    f.folders.filter((x) => x.total || (x.role && x.role !== "archive")).map((x) => {
      const cl = x.role === "trash" ? f.trash : x.role === "junk" ? f.junk : null;
      return '<div class="li" data-fid="' + e(x.id || "") + '"><span class="tic"' + (cl ? ' style="--c:var(--mute)"' : "") + ">" + ic(FICON[frole(x)] || "list") + '</span><div class="t"><div class="a">' + e(fnm(x)) + '</div><div class="muted">' + cnt(x.total) + (x.unread ? " · новых " + x.unread : "") + (cl && cl.size ? " · " + fmtB(cl.size) : "") + "</div></div>" +
        (cl && cl.n ? '<button class="sec" data-clean="' + x.role + '" data-n="' + cl.n + '">' + ic("trash") + "Очистить</button>" : "") + "</div>";
    }).join("") + "</div>";
}
async function vMy() {
  let d;
  if (PREVIEW) {
    const b = (await call("box", { addr: PREVIEW.a })).box;
    const v = b.vac ? await mbcall(PREVIEW.a, "vac_get").catch(() => null) : null;
    d = Object.assign({}, b, { vac: { on: !!b.vac, text: v && v.text ? v.text : "" } });
  }
  else { d = (await call("my")).box; if (d.unread !== null && d.unread !== undefined) setUnread(d.unread); }
  const first = ((PREVIEW ? PREVIEW.name : ME.name) || "").split(" ")[0];
  const p = d.q > 0 ? d.used / d.q : 0;
  const rcol = d.q > 0 ? (p >= 0.9 ? "#fda4af" : p >= 0.7 ? "#fde68a" : "#86efac") : "#fff";
  // Две колонки на широком экране: слева ящик и действия, справа новости, письма и проверка (на телефоне — подряд)
  let h = '<div class="myl"><div class="mcard" id="mcard"><div class="mci"><div class="mcf">' +
    '<div class="mctop"><span class="mclogo">' + ic("mail") + "</span><span>" + e(ME.host) + '</span><span class="mcflip">' + ic("qr") + "визитка</span></div>" +
    '<div class="mcrow">' + (d.q > 0 ? ring(p, fmtB(d.used), "из " + fmtB(d.q), rcol) : ring(1, "∞", "занято " + fmtB(d.used), "rgba(255,255,255,.6)")) +
    '<div class="mct"><div class="h">' + (first ? "Здравствуйте, " + e(first) + "!" : "Мой ящик") + '</div><div class="a">' + e(d.a) + "</div>" +
    '<span class="mcq"><i style="background:' + rcol + '"></i>' + (d.q > 0 ? "свободно " + fmtB(Math.max(0, d.q - d.used)) : "место не ограничено") + "</span></div></div></div>" +
    '<div class="mcb"><div class="mcqr" id="mcqr"><div class="sk" style="width:116px;height:116px;margin:0 auto"></div></div><div class="mcba">' + e(d.a) + "</div>" +
    '<div class="mcbb"><button class="sec" id="mcs">' + ic("share") + 'Поделиться</button><button class="sec" id="mcc">' + ic("copy") + "Скопировать</button></div></div></div></div>";
  if (p >= 0.9) h += '<div class="card st-bad"><div class="status"><span class="ic">!</span><div><b>Ящик почти полон — ' + Math.round(p * 100) + '%</b><div class="muted">Скоро новые письма перестанут приходить.</div></div></div><div class="btns"><button data-fix="space">' + ic("trash") + "Освободить место</button>" + (d.q > 0 ? '<button class="sec" data-fix="more">' + ic("plus") + "Попросить больше места</button>" : "") + "</div></div>";
  if (d.unread !== null && d.unread !== undefined)
    h += '<div class="tiles"><div class="card tile" id="tun" style="text-align:center">' + (d.unread > 0 ? '<div class="n" style="color:var(--acc)" data-n="' + d.unread + '">' + d.unread + '</div><div class="l">' + plural(d.unread, "непрочитанное", "непрочитанных", "непрочитанных") + "</div>" : '<div class="n tok">' + ic("check") + '</div><div class="l">всё прочитано</div>') + "</div>" +
      (d.last ? '<div class="card tile" id="tlast" style="text-align:center"><div class="n tln">' + (d.lfrom ? e(d.lfrom) : ago(d.last).replace(" назад", "")) + '</div><div class="l">' + (d.lfrom ? "письмо " + ago(d.last) : "последнее письмо") + "</div></div></div>"
        : '<div class="card tile emp" style="text-align:center;cursor:default"><div class="n">' + ic("gift") + '</div><div class="l">писем пока нет</div><button class="sec wel" id="mwel">Прислать приветствие</button></div></div>');
  if (d.ask && d.ask.n) h += '<div class="card st-ok" id="myans" style="cursor:pointer"><div class="status"><span class="ic">' + ic("bell") + '</span><div><b>Ответ администратора</b><div class="muted">' + e(String(d.ask.t || "").slice(0, 140)) + '</div></div></div></div>';
  let hr = "";
  if (d.news) hr += '<div class="card nwc" id="mynews"><h2><span>' + ic("news") + " Новости" + (sget(LS, "jm_news_seen") !== d.news.id ? ' <span class="pill">новое</span>' : "") + '</span><a href="#" id="nwall">Все →</a></h2>' + newsItem(d.news, false) + "</div>";
  hr += '<div id="myfeed"></div>';
  // Четыре круглых действия; профиль и настройка — в своих вкладках
  const AG0 = [["mw", "pen", "Написать", ""], ["ml", "in", "Почта", "#3b82f6", d.unread], ["ma", "phone", "Устройство", "#0ea5e9"], ["mh", "help", "Помощь", "#f43f5e", d.ask && d.ask.n ? "!" : 0]];
  // На компьютере «Написать» и «Почта» уже в шапке — вместо них «Профиль» и «Визитка»
  const AG = wide() && $("#hcw") ? [AG0[2], ["mpr", "user", "Профиль", "#8b5cf6"], ["mqr", "qr", "Визитка", "#10b981"], AG0[3]] : AG0;
  h += '<div class="ract">' + AG.map((x) => '<button id="' + x[0] + '"' + (x[3] ? ' style="--c:' + x[3] + '"' : ' class="pri"') + "><b>" + ic(x[1]) + (x[4] ? "<i>" + (x[4] > 99 ? "99+" : x[4]) + "</i>" : "") + "</b><span>" + x[2] + "</span></button>").join("") + '</div><div id="mycheck"></div></div>';
  h += '<div class="myr">' + hr + '<div id="myrest"></div></div>';

  $("#main").innerHTML = h;
  const M = $("#main");
  ringGo(M);
  const mc = $("#mcard");
  let qrOk = false;
  const flip = async () => {
    mc.classList.toggle("fl"); hap("i", "light");
    if (!mc.classList.contains("fl") || qrOk) return;
    qrOk = true;
    if (PREVIEW) { $("#mcqr").innerHTML = '<div class="muted" style="padding:30px 10px">В просмотре визитка не показывается</div>'; return; }
    try { const r = await call("myqr", { kind: "vcard" }); const sv = String(r.svg || ""), i = sv.indexOf("<svg"); $("#mcqr").innerHTML = i >= 0 ? sv.slice(i) : ""; }
    catch (y) { qrOk = false; $("#mcqr").innerHTML = '<div class="muted">' + e(y.message) + "</div>"; }
  };
  mc.onclick = (ev) => { if (!ev.target.closest("button")) flip(); };
  $("#mcs").onclick = () => share(((PREVIEW ? PREVIEW.name : ME.name) ? (PREVIEW ? PREVIEW.name : ME.name) + ", " : "") + "мой адрес: " + d.a);
  $("#mcc").onclick = () => copyText(d.a, "Адрес скопирован");
  const pMore = (PREVIEW ? call("box_more", { addr: PREVIEW.a }) : call("my_more")).catch(() => null);
  const pFold = (PREVIEW ? mbcall(PREVIEW.a, "folders") : call("myfolders")).catch(() => null);
  const [x, f] = await Promise.all([pMore, pFold]);
  if (!$("#myfeed") || M !== $("#main")) return;
  preMails(f);
  $("#mycheck").innerHTML = myCheck(d, x, f, PREVIEW ? null : ME.prof);
  // Свежие письма сразу под карточкой
  if (x && x.recent.length) {
    const rn = x.recent.slice(0, 3), nn = rn.filter((y) => !y.seen).length;
    $("#myfeed").innerHTML = '<div class="card feed"><h2><span>Свежие письма' + (nn ? ' <span class="pill">новых ' + nn + "</span>" : "") + '</span><a href="#" id="ml2">Все →</a></h2>' + mailRows(rn, false) + "</div>";
    bindMails($("#myfeed"), () => vMy(), "inbox", { reload: () => vMy() });
  }
  let rest = spaceHtml(d, f);
  $("#myrest").innerHTML = rest;
  // Кнопки
  const fix = {
    more: () => (PREVIEW ? call("myquotareq").catch(fail) : quotaReq(d)), space: () => jump($("#myspace")), prof: () => go("prof"), dev: () => addDevice(vMy), watch: async () => { await call("mywatch"); toast("Новые письма будут приходить в MAX"); vMy(); },
    vac: async () => { await call("myvac", { on: false }); toast("Автоответ выключен"); vMy(); },
  };
  M.querySelectorAll("[data-fix]").forEach((b) => (b.onclick = () => Promise.resolve().then(fix[b.dataset.fix]).catch(fail)));
  M.querySelectorAll("[data-fid]").forEach((r) => (r.onclick = () => mailsPage(r.dataset.fid)));
  M.querySelectorAll("[data-clean]").forEach((b) => (b.onclick = async (ev) => {
    ev.stopPropagation();
    const nm = FNAME[b.dataset.clean], n = Number(b.dataset.n);
    if (!(await ask("Очистить «" + nm + "»? " + n + " " + plural(n, "письмо удалится", "письма удалятся", "писем удалятся") + " насовсем."))) return;
    b.disabled = true;
    try { const r = await call("myclean", { role: b.dataset.clean }); toast("Удалено: " + r.n); vMy(); } catch (y) { fail(y); b.disabled = false; }
  }));
  for (const id of ["#ml", "#ml2", "#tun", "#tlast"]) if ($(id)) $(id).onclick = (ev) => { if (ev && ev.preventDefault) ev.preventDefault(); mailsPage(); };
  if ($("#mw")) $("#mw").onclick = () => compose();
  if ($("#mwel")) $("#mwel").onclick = async (ev) => {
    const b = ev.currentTarget; b.disabled = true;
    try { await call("mywelcome"); hap("n", "success"); toast("Письмо пришло — загляните во «Входящие»"); vMy(); } catch (y) { fail(y); b.disabled = false; }
  };
  for (const id of ["#ma", "#ma2"]) if ($(id)) $(id).onclick = () => { if (PREVIEW) return call("myapp").catch(fail); addDevice(vMy); };
  $("#mh").onclick = () => (PREVIEW ? call("myask").catch(fail) : askAdmin());
  if ($("#mpr")) $("#mpr").onclick = () => go("prof");
  if ($("#mqr")) $("#mqr").onclick = () => { const c = $("#mcard"); if (c) { c.click(); c.scrollIntoView({ block: "nearest", behavior: "smooth" }); } };
  if ($("#myans")) $("#myans").onclick = () => askAdmin();
  if ($("#mynews")) $("#mynews").onclick = (ev) => { ev.preventDefault(); newsPage(); };
  countUp(M);
}

// ---------- Профиль: имя, о себе, безопасность, почта, уведомления, статистика, оформление
const SEXN = { m: "мужской", f: "женский" };
const MONG = ["января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа", "сентября", "октября", "ноября", "декабря"];
const MONS = ["янв", "фев", "мар", "апр", "май", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"];
const TZS = [["Europe/Kaliningrad", "Калининград, МСК−1"], ["Europe/Moscow", "Москва, МСК"], ["Europe/Samara", "Самара, МСК+1"], ["Asia/Yekaterinburg", "Екатеринбург, МСК+2"],
  ["Asia/Omsk", "Омск, МСК+3"], ["Asia/Novosibirsk", "Новосибирск, МСК+4"], ["Asia/Krasnoyarsk", "Красноярск, МСК+4"], ["Asia/Irkutsk", "Иркутск, МСК+5"],
  ["Asia/Yakutsk", "Якутск, МСК+6"], ["Asia/Vladivostok", "Владивосток, МСК+7"], ["Asia/Magadan", "Магадан, МСК+8"], ["Asia/Kamchatka", "Камчатка, МСК+9"]];
const devTz = () => { try { return Intl.DateTimeFormat().resolvedOptions().timeZone || ""; } catch (x) { return ""; } };
const tzName = (z) => { const f = TZS.find((x) => x[0] === z); return f ? f[1] : z ? z.replace(/_/g, " ") : "как у сервера"; };
const fmtBday = (s) => { const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(s || ""); return m ? Number(m[3]) + " " + MONG[Number(m[2]) - 1] + " " + m[1] : ""; };
const fmtDay = (ts) => { const d = new Date(ts * 1000); return d.getDate() + " " + MONG[d.getMonth()] + " " + d.getFullYear(); };
const sexSeg = (cur, id) => '<div class="seg" id="' + id + '">' + [["", "Не указывать"], ["m", "Мужской"], ["f", "Женский"]].map(([k, t]) => '<button type="button" data-sx="' + k + '" class="' + (k === (cur || "") ? "on" : "") + '">' + t + "</button>").join("") + "</div>";
const segPick = (root, sel, attr, on) => root.querySelectorAll(sel + " [" + attr + "]").forEach((b) => (b.onclick = () => { hap("s"); root.querySelectorAll(sel + " [" + attr + "]").forEach((x) => x.classList.toggle("on", x === b)); if (on) on(b); }));
const segVal = (root, sel, key) => { const b = root.querySelector(sel + " .on"); return b ? b.dataset[key] || "" : ""; };
// Дата рождения: от 5 до 120 лет
const bdayIn = (id, v) => { const y = new Date().getFullYear(); return '<input type="date" id="' + id + '" value="' + e(v || "") + '" min="' + (y - 120) + '-01-01" max="' + (y - 5) + '-12-31">'; };

// Проверки безопасности ящика: [в порядке?, значок, что, пояснение, исправить, кнопка]
function secItems(d, x, p) {
  const now = Date.now() / 1000, it = [];
  const age = d.pts ? now - d.pts : p && p.since ? now - p.since : 0;
  it.push(age > 180 * 86400 ? [false, "key", d.pts ? "Пароль не меняли " + Math.floor(age / (30 * 86400)) + " мес." : "Пароль давно не меняли", "Время от времени пароль лучше менять.", "pass", "Сменить"]
    : [true, "key", "Пароль меняли недавно"]);
  if (p) it.push(p.recok ? [true, "mail", "Запасной адрес: " + p.rec] : [false, "mail", "Нет запасного адреса", "Без него забытый пароль восстановит только администратор.", "rec", "Указать"]);
  const ext = (d.fw || "").split(/[,\s]+/).filter((a) => a.includes("@") && !(d.doms || []).includes(a.split("@")[1].toLowerCase()));
  it.push(ext.length ? [false, "fwd", "Письма пересылаются наружу: " + ext.join(", "), "Если вы не включали пересылку сами — выключите её и смените пароль.", "fwd", "Проверить"] : [true, "fwd", "Пересылки наружу нет"]);
  if (x && x.logins) {
    const ips = new Set(x.logins.filter((l) => !innerIp(l.ip)).map((l) => l.ip));
    it.push(ips.size >= 4 ? [false, "lock", "Входы с " + ips.size + " разных адресов за 3 дня", "Посмотрите, все ли они ваши.", "log", "Посмотреть"] : [true, "lock", "Входы за 3 дня обычные"]);
  }
  if (x && x.apps) {
    const old = x.apps.filter((a) => a.ts && now - isoTs(a.ts) > 365 * 86400).length;
    it.push(old ? [false, "phone", "Паролям устройств больше года: " + old, "Если устройства уже нет — удалите его пароль.", "dev", "Посмотреть"] : [true, "phone", "Старых паролей устройств нет"]);
  }
  return it;
}
function secHtml(it) {
  const n = it.filter((i) => i[0]).length, all = n === it.length, pc = Math.round((n * 100) / it.length);
  return '<div class="card sprog" id="pfsec"><div class="sph"><div class="spn' + (all ? "" : " warn") + '">' + n + "<span>/" + it.length + "</span></div><div><b>" + (all ? "Безопасность в порядке" : "Есть что проверить: " + (it.length - n)) +
    '</b><div class="muted">' + (all ? "Пароль, входы и пересылка — всё как надо" : "Исправить можно прямо здесь") + '</div></div></div><div class="spbar"><i style="width:0" data-w="' + pc + '%"></i></div>' +
    it.map((i) => '<div class="spi' + (i[0] ? " ok" : "") + '"><span class="spc">' + ic(i[0] ? "check" : i[1]) + '</span><span class="t">' + e(i[2]) + (i[0] ? "" : '<small class="muted">' + e(i[3]) + "</small>") + "</span>" +
      (i[0] ? "" : '<button class="sec" data-fix="' + i[4] + '">' + i[5] + "</button>") + "</div>").join("") +
    // Действия — строками с пояснением: понятно, что произойдёт, до нажатия
    '<div class="list spa">' + [["mp", "key", "Новый пароль", "старый перестанет работать в почтовых программах", ""], ["lo", "logout", "Выйти везде", "новый пароль, пароли всех устройств удаляются", "dng"], ["nm", "x", "Это не я", "кто-то вошёл без вас: новый пароль сразу и сигнал администратору", "dng"]]
      .map((a) => '<button class="li ' + a[4] + '" id="' + a[0] + '"><span class="tic">' + ic(a[1]) + '</span><div class="t"><div class="a">' + a[2] + '</div><div class="muted">' + a[3] + "</div></div>" + ic("chev", "chev") + "</button>").join("") + "</div></div>";
}
// Почта по месяцам: столбики «пришло» и «ушло»
function statsHtml(st, d) {
  const ms = (st && st.months) || [], has = ms.filter((m) => m.in !== null);
  if (!has.length) return '<div class="card"><h2>' + ic("gauge") + " Статистика</h2>" + empty("gauge", "Статистики пока нет", "Она собирается с момента установки сервера — загляните через пару дней.") + "</div>";
  const mx = Math.max(1, ...has.map((m) => Math.max(m.in || 0, m.out || 0)));
  const cur = ms[ms.length - 1];
  const fi = ms.findIndex((m) => (m.in || 0) + (m.out || 0) > 0), msv = fi < 0 ? ms.slice(-3) : ms.slice(Math.min(fi, Math.max(0, ms.length - 3)));
  const bars = msv.map((m) => { const k = Number(m.m.slice(5)) - 1; return '<div class="stc" title="' + e(MONS[k] + ": пришло " + (m.in || 0) + ", ушло " + (m.out || 0) + ", спам " + (m.spam || 0)) + '"><div class="stb"><i class="si" style="height:' + (m.in ? Math.max(4, Math.round((m.in * 100) / mx)) : 0) + '%"></i><i class="so" style="height:' + (m.out ? Math.max(4, Math.round((m.out * 100) / mx)) : 0) + '%"></i></div><span>' + MONS[k] + "</span></div>"; }).join("");
  const grow = cur.size !== null ? d.used - cur.size : null;
  return '<div class="card" id="pfst"><h2>' + ic("gauge") + ' Статистика</h2><div class="stg">' + bars + '</div><div class="stl"><span><i class="si"></i>пришло</span><span><i class="so"></i>ушло</span></div>' +
    '<div class="tiles st3"><div class="tile"><div class="n">' + (cur.in || 0) + '</div><div class="l">пришло в этом месяце</div></div><div class="tile"><div class="n">' + (cur.out || 0) + '</div><div class="l">отправлено</div></div><div class="tile"><div class="n">' + (cur.spam || 0) + '</div><div class="l">в спам</div></div></div>' +
    '<div class="muted" style="margin-top:8px">Ящик занимает ' + fmtB(d.used) + (grow !== null ? " · за месяц " + (grow >= 0 ? "+" : "−") + fmtB(Math.abs(grow)) : "") + ".</div></div>";
}
// Оформление: тема, цвет, список писем, размер текста
function looksHtml() {
  return '<div class="card" id="pflook"><h2>' + ic("sun") + ' Оформление</h2><div class="seg fit">' + [["", "Авто"], ["light", "Светлая"], ["dark", "Тёмная"], ["time", "По времени"]].map(([k, t]) => '<button class="' + (PREF.theme === k ? "on" : "") + '" data-th="' + k + '">' + t + "</button>").join("") + "</div>" +
    '<div class="accs">' + Object.keys(ACC).map((k) => '<button class="' + (PREF.acc === k ? "on" : "") + '" data-ac="' + k + '" aria-label="Цвет: ' + ACCN[k] + '" title="' + ACCN[k] + '" style="background:linear-gradient(135deg,' + ACC[k][0] + "," + ACC[k][1] + " 60%," + ACC[k][2] + ')"></button>').join("") + "</div>" +
    '<div class="lbl">Список писем</div><div class="seg fit">' + [["", "Обычный"], ["1", "Компактный"]].map(([k, t]) => '<button class="' + ((PREF.dense || "") === k ? "on" : "") + '" data-dn="' + k + '">' + t + "</button>").join("") + "</div>" +
    '<div class="lbl">Размер текста</div><div class="seg fit">' + [["", "Обычный"], ["l", "Крупный"], ["xl", "Очень крупный"]].map(([k, t]) => '<button class="' + ((PREF.fs || "") === k ? "on" : "") + '" data-fs="' + k + '">' + t + "</button>").join("") + "</div>" +
    '<div class="muted" style="margin-top:10px">MAX не сообщает свою тему, поэтому «Авто» — как в настройках телефона. «По времени» — тёмная с 20:00 до 7:00. Оформление запоминается на этом устройстве.</div></div>';
}
function looksBind(M, again) {
  const set = (k, v) => { PREF[k] = v; savePrefs(); hap("s"); again(); };
  M.querySelectorAll("[data-th]").forEach((b) => (b.onclick = () => set("theme", b.dataset.th)));
  M.querySelectorAll("[data-ac]").forEach((b) => (b.onclick = () => set("acc", b.dataset.ac)));
  M.querySelectorAll("[data-fs]").forEach((b) => (b.onclick = () => set("fs", b.dataset.fs)));
  M.querySelectorAll("[data-dn]").forEach((b) => (b.onclick = () => set("dense", b.dataset.dn)));
}
const pfRow = (k, icn, t, v, warn) => '<div class="li" data-pe="' + k + '"><span class="tic"' + (warn ? ' style="--c:var(--warn)"' : "") + ">" + ic(icn) + '</span><div class="t"><div class="a">' + t + '</div><div class="muted">' + v + "</div></div>" + ic("chev", "chev") + "</div>";

async function vProf() {
  const pa = PREVIEW ? { addr: PREVIEW.a } : {};
  const [p, d, x, st] = await Promise.all([
    call("myprof", pa).then((r) => r.prof),
    PREVIEW ? call("box", { addr: PREVIEW.a }).then((r) => r.box) : call("my").then((r) => r.box),
    (PREVIEW ? call("box_more", { addr: PREVIEW.a }) : call("my_more")).catch(() => null),
    call("mystats", pa).catch(() => null),
  ]);
  if (!PREVIEW) ME.prof = p;
  const name = p.dn || (PREVIEW ? PREVIEW.name : ME.name) || "";
  const wp = d.wp || { quiet: "", prev: true, from: "" };
  let h = '<div class="card pfh"><div class="pfav">' + avatar(name, d.a, p.photo) + '</div><div class="pft"><b>' + e(name || "Без имени") + '</b><div class="muted">' + e(d.a) + "</div>" +
    '<div class="pfs">' + (p.since ? ic("clock") + "С нами с " + fmtDay(p.since) : "") + "</div></div>" +
    '<button class="sec ib" data-pe="name" aria-label="Изменить имя">' + ic("pen") + "</button>" +
    // Пилюли под именем: день рождения, часовой пояс, запасной адрес — нажатие открывает настройку
    '<div class="pfp">' + (p.bday ? '<button data-pe="bday">🎂 ' + e(fmtBday(p.bday).replace(/ \d{4}.*$/, "")) + "</button>" : "") +
    (p.tz ? '<button data-pe="tz">' + ic("clock") + e(tzName(p.tz).replace(/ \(.*$/, "")) + "</button>" : "") +
    '<button data-pe="rec" class="' + (p.recok ? "ok" : "no") + '">' + ic(p.recok ? "check" : "mail") + (p.recok ? "запасной адрес" : "нет запасного адреса") + "</button></div></div>";
  if (!p.bday && !p.asked && !PREVIEW)
    h += '<div class="card pfask"><h2>' + ic("gift") + ' Расскажите о себе</h2><div class="muted">Укажите дату рождения — бот поздравит вас. Её видите вы и администратор. Можно не заполнять.</div>' +
      '<div class="lbl">Дата рождения</div>' + bdayIn("pab", "") + '<div class="lbl">Пол</div>' + sexSeg(p.sex, "pas") +
      '<div class="btns"><button id="pasv">' + ic("check") + 'Сохранить</button><button class="sec" id="panot">Не сейчас</button></div></div>';
  h += '<div class="card"><h2>' + ic("user") + ' О себе</h2><div class="list">' +
    pfRow("name", "user", "Имя", e(name || "не указано") + " · так видят ваши письма") +
    pfRow("bday", "gift", "Дата рождения", p.bday ? fmtBday(p.bday) : "не указана") +
    pfRow("bday", "userp", "Пол", SEXN[p.sex] || "не указан") +
    pfRow("tz", "clock", "Часовой пояс", e(tzName(p.tz)) + " · для уведомлений и поздравлений") +
    pfRow("rec", "mail", "Запасной адрес", p.rec ? e(p.rec) + (p.recok ? " · подтверждён" : " · не подтверждён") : "не указан — нужен, если забудете пароль", !p.recok) + "</div></div>";
  h += secHtml(secItems(d, x, p));
  if (x) {
    h += '<div class="card" id="mydev"><h2>' + ic("phone") + " Мои устройства</h2>" + (x.apps.length ? x.apps.map((a) => '<div class="li" style="cursor:default"><span class="tic">' + ic("phone") + '</span><div class="t"><div class="a">' + e(a.desc || "без названия") + '</div><div class="muted">свой пароль' + (a.ts ? " · с " + fmtD(isoTs(a.ts)) : "") + "</div></div>" +
      (a.id ? '<button class="sec" data-ad="' + e(a.id) + '" data-an="' + e(a.desc || "без названия") + '" aria-label="Удалить">' + ic("trash") + "</button>" : "") + "</div>").join("") : empty("phone", "Отдельных паролей нет", "Все устройства входят основным паролем. Свой пароль у телефона пригодится, если он потеряется.")) +
      '<div class="btns"><button class="sec" id="ma2"' + (x.apps.length >= 5 ? " disabled" : "") + ">" + ic("plus") + "Добавить устройство</button></div>" + (x.apps.length >= 5 ? '<div class="muted">Не больше 5 — удалите ненужные.</div>' : "") + "</div>";
    h += '<div class="card" id="mylog"><h2>' + ic("lock") + " Входы за 3 дня</h2>" + (d.seen && d.seen.mail && d.seen.mail.ts ? '<div class="muted" style="margin:-4px 0 6px">Последний вход из почтовой программы: ' + ago(d.seen.mail.ts) + " · " + e(VIA[d.seen.mail.via] || d.seen.mail.via || "") + "</div>" : "") + (x.logins.length ? x.logins.map((l) => '<div class="li" style="cursor:default"><span class="tic">' + ic(/sub/.test(l.via) ? "send" : /http/.test(l.via) ? "globe" : /sieve/.test(l.via) ? "sliders" : "mail") + '</span><div class="t"><div class="a">' + e(VIA[l.via] || l.via) + '</div><div class="muted">' + (innerIp(l.ip) ? "внутренний адрес " : "IP ") + e(l.ip) + " · " + ago(isoTs(l.ts)) + (l.n > 1 ? " · ×" + l.n : "") + "</div></div></div>").join("") : empty("lock", "Входов не было", "За 3 дня в ящик никто не входил.")) + "</div>";
  }
  const vt = d.vac.text ? (d.vac.text.length > 40 ? d.vac.text.slice(0, 40) + "…" : d.vac.text) : "";
  h += '<div class="card"><h2>' + ic("mail") + " Почта</h2>" +
    tgl("fwd", "Пересылка", d.fw ? e(d.fw) + ' · <a href="#" data-ed="fwd">изменить</a>' : "копии писем на другой адрес", !!d.fw, "fwd") +
    tgl("vac", "Автоответ", d.vac.on ? (vt ? "«" + e(vt) + "» · " : "включён · ") + '<a href="#" data-ed="vac">изменить</a>' : "ответ всем, кто пишет, пока вас нет", d.vac.on, "sun") + sigRow(d.sig) +
    '<div class="tg lnk" id="myimp"><span class="tl"><span class="tic">' + ic("down") + '</span><span class="tt">Перенести почту из старого ящика<small id="myimps">Яндекс, Mail.ru, Gmail и другие</small></span></span>' + ic("chev", "chev") + "</div></div>";
  const qt = wp.quiet ? "тихо " + wp.quiet.replace("-", "–") : "без тихих часов";
  h += '<div class="card" id="pfntf"><h2>' + ic("bell") + " Уведомления</h2>" + (ME.web && !PREVIEW
    ? '<div class="muted">Уведомления о новых письмах приходят в бот MAX. Вы вошли на сайте паролем ящика — откройте бота в MAX, там они включаются одной кнопкой.</div><div class="btns" id="pfbot" hidden><a class="btn sec" target="_blank" rel="noopener">' + MXI("", "") + " Открыть бота в MAX</a></div>"
    : tgl("watch", "Новые письма в MAX", d.watch ? "бот пришлёт уведомление" + (wp.from ? " · только от выбранных" : "") : "уведомления выключены", d.watch, "bell") +
      tgl("sd", "Сводка спама", "раз в день в 9:00, если что-то попало в «Спам»", wp.sd !== false, "spam") +
      '<div class="tg lnk" data-ed="wp"><span class="tl"><span class="tic">' + ic("clock") + '</span><span class="tt">Тихие часы и отправители<small>' + qt + (wp.prev === false ? " · без начала письма" : "") + "</small></span></span>" + ic("chev", "chev") + "</div>" +
      '<div class="muted" style="margin-top:8px">Время — по вашему поясу: ' + e(tzName(p.tz)) + ' · <a href="#" data-pe="tz">изменить</a>. По нему же тихие часы, сводка спама, отложенные письма и поздравление с днём рождения.</div>') + "</div>";
  h += statsHtml(st, d);
  if (!PREVIEW) h += looksHtml();
  const M = $("#main");
  M.innerHTML = h;
  requestAnimationFrame(() => requestAnimationFrame(() => { const b = M.querySelector(".spbar i"); if (b) b.style.width = b.dataset.w; }));
  // Вход паролем на сайте: ссылка на бота, где включаются уведомления
  if ($("#pfbot")) pre("winfo").then((r) => { const b = $("#pfbot"); if (b && r.bot) { b.querySelector("a").href = r.bot; b.hidden = false; } }).catch(() => null);
  moreRows($("#mylog"), 3);
  const again = () => (TAB === "prof" ? vProf() : null);
  // Правка «о себе»
  const edit = {
    name: () => (PREVIEW ? call("myname").catch(fail) : nameSheet(name, again)),
    bday: () => (PREVIEW ? call("myprofset").catch(fail) : aboutSheet(p, again)),
    tz: () => (PREVIEW ? call("myprofset").catch(fail) : tzSheet(p, again)),
    rec: () => (PREVIEW ? call("myrec").catch(fail) : recSheet(p, again)),
  };
  M.querySelectorAll("[data-pe]").forEach((r) => (r.onclick = (ev) => { ev.preventDefault(); edit[r.dataset.pe](); }));
  if ($("#pasv")) {
    segPick(M, "#pas", "data-sx");
    $("#pasv").onclick = async () => {
      const b = $("#pab").value, s = segVal(M, "#pas", "sx");
      if (!b && !s) return toast("Укажите дату рождения или нажмите «Не сейчас»", true);
      try { await call("myprofset", { bday: b, sex: s, asked: true }); hap("n", "success"); toast(b ? "Спасибо! В этот день бот вас поздравит" : "Сохранено"); again(); } catch (y) { fail(y); }
    };
    $("#panot").onclick = async () => { try { await call("myprofset", { asked: true }); again(); } catch (y) { fail(y); } };
  }
  // Безопасность
  const fix = {
    pass: () => $("#mp").click(), rec: () => edit.rec(), fwd: () => myFwd(d), log: () => jump($("#mylog")), dev: () => jump($("#mydev")),
  };
  M.querySelectorAll("[data-fix]").forEach((b) => (b.onclick = () => Promise.resolve().then(fix[b.dataset.fix]).catch(fail)));
  $("#mp").onclick = async () => { if (PREVIEW) return call("mypass").catch(fail); passSheet(d.a, true, again); };
  $("#lo").onclick = async () => {
    if (PREVIEW) return call("mylogoutall").catch(fail);
    if (!(await ask("Выйти на всех устройствах? Пароль сменится, а все пароли устройств удалятся — на телефонах и в программах нужно будет войти заново."))) return;
    try { const r = await call("mylogoutall"); secretSheet("Новый пароль", d.a, r.password, "Все устройства отключены" + (r.apps ? " (удалено паролей: " + r.apps + ")" : "") + ". Войдите заново с этим паролем там, где нужна почта."); again(); } catch (y) { fail(y); }
  };
  $("#nm").onclick = async () => {
    if (PREVIEW) return call("mynotme").catch(fail);
    const ip = x && x.logins ? (x.logins.find((l) => !innerIp(l.ip)) || {}).ip || "" : "";
    if (!(await ask("Сменить пароль и сообщить администратору? Почтовые программы на ваших устройствах попросят новый пароль."))) return;
    try { const r = await call("mynotme", { ip: ip }); secretSheet("Новый пароль", d.a, r.password, "Администратор предупреждён. Если в «Моих устройствах» есть незнакомые — удалите их."); again(); } catch (y) { fail(y); }
  };
  M.querySelectorAll("[data-ad]").forEach((b) => (b.onclick = async () => {
    if (!(await ask("Удалить пароль «" + b.dataset.an + "»? Это устройство больше не войдёт в почту, остальные продолжат работать."))) return;
    try { await call("myappdel", { id: b.dataset.ad }); toast("Устройство отключено"); again(); } catch (y) { fail(y); }
  }));
  if ($("#ma2")) $("#ma2").onclick = () => (PREVIEW ? call("myapp").catch(fail) : addDevice(again));
  // Почта и уведомления
  M.querySelector("[data-sig]").onclick = () => sigSheet(d.sig, name, d.a, async (t) => { await call("mysig", { text: t }); again(); });
  onTg(M, {
    fwd: async (on) => { if (on) { myFwd(d); return false; } await call("myfwd", { to: "off" }); toast("Пересылка выключена"); again(); },
    vac: async (on) => { if (on) { myVac(d); return false; } await call("myvac", { on: false }); toast("Автоответ выключен"); again(); },
    watch: async (on) => { await call("mywatch"); toast(on ? "Новые письма будут приходить в MAX" : "Уведомления выключены"); again(); },
    sd: async (on) => { await call("mywprefs", Object.assign({}, wp, { sd: on })); toast(on ? "Сводка спама включена" : "Сводка спама выключена"); d.wp = Object.assign({}, wp, { sd: on }); },
    ed_fwd: () => myFwd(d), ed_vac: () => myVac(d), ed_wp: () => (PREVIEW ? call("mywprefs").catch(fail) : wpSheet(d.wp, again)),
  });
  $("#myimp").onclick = () => (PREVIEW ? call("myimport").catch(fail) : impSheet(again));
  if (!PREVIEW) call("myimport").then((r) => { const t = impLine(r.imp); if (t && $("#myimps")) $("#myimps").innerHTML = t; }).catch(() => null);
  if (!PREVIEW) looksBind(M, again);
}
function nameSheet(cur, after) {
  const m = sheet("<h3>" + ic("user") + ' Имя</h3><p class="muted">Так вас видят получатели писем: «От кого». Меняется и в почтовых программах, которые берут имя с сервера.</p>' +
    '<input id="pnm" maxlength="60" autocomplete="name" value="' + e(cur || "") + '" placeholder="Имя и фамилия"><div class="btns"><button id="pns">Сохранить</button></div>');
  const I = m.querySelector("#pnm");
  I.onkeydown = (ev) => { if (ev.key === "Enter") m.querySelector("#pns").click(); };
  m.querySelector("#pns").onclick = async () => {
    if (!I.value.trim()) return toast("Введите имя", true);
    try { const r = await call("myname", { name: I.value }); ME.name = r.name; $("#sub").textContent = ME.host + " · " + r.name; m.close(); toast("Имя сохранено"); after(); } catch (y) { fail(y); }
  };
  setTimeout(() => I.focus(), 300);
}
function aboutSheet(p, after) {
  const m = sheet("<h3>" + ic("gift") + ' О себе</h3><p class="muted">Видите вы и администратор. В день рождения бот пришлёт поздравление.</p>' +
    '<div class="lbl">Дата рождения</div>' + bdayIn("pbd", p.bday) + '<div class="lbl">Пол</div>' + sexSeg(p.sex, "psx") +
    '<div class="btns"><button id="pbs">Сохранить</button>' + (p.bday ? '<button class="sec" id="pbc">Убрать дату</button>' : "") + "</div>");
  segPick(m, "#psx", "data-sx");
  const save = async (b) => { try { await call("myprofset", { bday: b, sex: segVal(m, "#psx", "sx"), asked: true }); m.close(); toast("Сохранено"); after(); } catch (y) { fail(y); } };
  m.querySelector("#pbs").onclick = () => save(m.querySelector("#pbd").value);
  if (m.querySelector("#pbc")) m.querySelector("#pbc").onclick = () => save("");
}
function tzSheet(p, after) {
  const dz = devTz(), list = TZS.slice();
  if (dz && !list.some((x) => x[0] === dz)) list.unshift([dz, dz.replace(/_/g, " ")]);
  if (p.tz && !list.some((x) => x[0] === p.tz)) list.unshift([p.tz, p.tz.replace(/_/g, " ")]);
  const m = sheet("<h3>" + ic("clock") + ' Часовой пояс</h3><p class="muted">По нему бот считает тихие часы, присылает сводку спама и поздравление в 9 утра.</p>' +
    (dz ? '<button class="sec wide" id="tzd">' + ic("zap") + "Как на этом устройстве: " + e(tzName(dz)) + "</button>" : "") +
    '<div class="list" style="margin-top:8px">' + list.map((x) => '<div class="li" data-tz="' + e(x[0]) + '"><div class="t"><div class="a">' + e(x[1]) + "</div></div>" + (x[0] === p.tz ? ic("check", "chev") : "") + "</div>").join("") + "</div>");
  const save = async (z) => { try { await call("myprofset", { tz: z }); m.close(); toast("Часовой пояс: " + tzName(z)); after(); } catch (y) { fail(y); } };
  m.querySelectorAll("[data-tz]").forEach((r) => (r.onclick = () => save(r.dataset.tz)));
  if (m.querySelector("#tzd")) m.querySelector("#tzd").onclick = () => save(dz);
}
function recSheet(p, after) {
  const m = sheet("<h3>" + ic("mail") + ' Запасной адрес</h3><p class="muted">Если забудете пароль, на сайте почты нажмите «Забыли пароль?» — сюда придёт код для нового. Укажите адрес на другом сервисе: Яндекс, Mail.ru, Gmail.</p>' +
    (p.recok ? '<div class="cp"><div style="min-width:0"><div class="k">Сейчас</div><div class="v mono">' + e(p.rec) + "</div></div>" + ic("check") + "</div>" : "") +
    '<div class="lbl">' + (p.recok ? "Заменить на" : "Адрес") + '</div><input id="rca" type="email" autocapitalize="off" spellcheck="false" placeholder="ivan@yandex.ru">' +
    '<div id="rcc" hidden><div class="lbl">Код из письма</div><input id="rcn" inputmode="numeric" autocomplete="one-time-code" maxlength="6" placeholder="6 цифр"><div class="rst" id="rcs"></div></div>' +
    '<div class="btns"><button id="rcg">' + ic("send") + 'Прислать код</button><button id="rcv" hidden>' + ic("check") + "Подтвердить</button>" + (p.rec ? '<button class="sec" id="rcd">' + ic("trash") + "Убрать</button>" : "") + "</div>");
  const A = m.querySelector("#rca"), C = m.querySelector("#rcn");
  m.querySelector("#rcg").onclick = async (ev) => {
    const b = ev.currentTarget; b.disabled = true;
    try {
      const r = await call("myrec", { op: "set", email: A.value });
      m.querySelector("#rcc").hidden = false; m.querySelector("#rcv").hidden = false; b.textContent = "Прислать ещё раз";
      m.querySelector("#rcs").className = "rst ok"; m.querySelector("#rcs").textContent = "Письмо с кодом ушло на " + r.sent + " — проверьте и папку «Спам»";
      C.focus();
    } catch (y) { fail(y); }
    b.disabled = false;
  };
  C.oninput = () => { C.value = C.value.replace(/\D/g, ""); if (C.value.length === 6) m.querySelector("#rcv").click(); };
  m.querySelector("#rcv").onclick = async () => {
    try { await call("myrec", { op: "verify", code: C.value }); hap("n", "success"); m.close(); toast("Запасной адрес подтверждён"); after(); }
    catch (y) { m.querySelector("#rcs").className = "rst bad"; m.querySelector("#rcs").textContent = y.message; C.select(); }
  };
  if (m.querySelector("#rcd")) m.querySelector("#rcd").onclick = async () => {
    if (!(await ask("Убрать запасной адрес? Восстановить пароль сможет только администратор."))) return;
    try { await call("myrec", { op: "del" }); m.close(); toast("Запасной адрес убран"); after(); } catch (y) { fail(y); }
  };
  setTimeout(() => A.focus(), 300);
}
// Сайт: «Забыли пароль?» — код на запасной адрес
function forgotSheet(inf) {
  const m = sheet("<h3>" + ic("key") + ' Забыли пароль?</h3><p class="muted">Если у ящика указан запасной адрес, пришлём на него код — с ним зададите новый пароль.</p>' +
    '<div class="lbl">Ваш ящик</div><input id="fga" type="email" autocapitalize="off" spellcheck="false" autocomplete="username" placeholder="ivan@' + e(inf.domains[0] || inf.host.replace(/^mail\./, "")) + '">' +
    '<div id="fgc" hidden><div class="lbl">Код из письма</div><input id="fgn" inputmode="numeric" autocomplete="one-time-code" maxlength="6" placeholder="6 цифр"></div><div class="rst" id="fgs"></div>' +
    '<div class="btns"><button id="fgg">' + ic("send") + 'Прислать код</button><button id="fgv" hidden>' + ic("check") + "Задать новый пароль</button></div>" +
    '<div class="muted" style="margin-top:10px">Запасного адреса нет? ' + (inf.max ? "Войдите через MAX — там пароль не нужен, а новый задаётся в «Профиле». Или напишите администратору." : "Напишите администратору сервера.") + "</div>");
  const A = m.querySelector("#fga"), C = m.querySelector("#fgn"), S = m.querySelector("#fgs");
  m.querySelector("#fgg").onclick = async (ev) => {
    const b = ev.currentTarget;
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(A.value.trim())) return toast("Введите адрес ящика целиком", true);
    b.disabled = true;
    try {
      await pre("wforgot", { addr: A.value.trim() });
      m.querySelector("#fgc").hidden = false; m.querySelector("#fgv").hidden = false; b.textContent = "Прислать ещё раз";
      S.className = "rst ok"; S.textContent = "Если у ящика есть подтверждённый запасной адрес, код уже в пути. Письмо идёт до пары минут — загляните и в «Спам».";
      C.focus();
    } catch (y) { S.className = "rst bad"; S.textContent = y.message; }
    setTimeout(() => (b.disabled = false), 20000);
  };
  C.oninput = () => { C.value = C.value.replace(/\D/g, ""); };
  m.querySelector("#fgv").onclick = async () => {
    try {
      const r = await pre("wreset", { addr: A.value.trim(), code: C.value });
      m.close(); hap("n", "success");
      secretSheet("Новый пароль", A.value.trim(), r.password, "Старый пароль больше не работает — обновите его в почтовых программах. Вы уже вошли на сайт.");
      loggedIn();
    } catch (y) { S.className = "rst bad"; S.textContent = y.message; C.select(); }
  };
  setTimeout(() => A.focus(), 300);
}

// ---------- Настройка почты
const PL = [["android", "Android"], ["iphone", "iPhone"], ["windows", "Windows"], ["mac", "Mac"], ["web", "Браузер"]];
// Почтовые программы для каждой платформы: [ключ, название, пояснение]
const CLI = {
  android: [["tb", "Thunderbird", "бесплатно, без рекламы"], ["gmail", "Gmail", "уже есть на телефоне"], ["fair", "FairEmail", "простая и приватная"]],
  iphone: [["mail", "Почта", "встроенная"], ["gmail", "Gmail", "из App Store"], ["outlook", "Outlook", "из App Store"]],
  windows: [["tb", "Thunderbird", "бесплатно"], ["outlook", "Outlook", "из Microsoft 365"], ["em", "eM Client", "есть бесплатный"]],
  mac: [["mail", "Почта", "встроенная"], ["tb", "Thunderbird", "бесплатно"], ["outlook", "Outlook", "из App Store"]],
  web: [["app", "Здесь", "в этом приложении"], ["nc", "Облако", "веб-почта Nextcloud"]],
};
function howto(p) {
  const host = e(ME.host), login = e(myBox() || "ваш полный адрес"), tb = "https://www.thunderbird.net/ru/";
  const A = (u, t) => '<a href="' + u + '" target="_blank" rel="noopener">' + t + "</a>";
  const prof = myBox() ? '<button id="pf" class="wide">' + ic("phone") + "Установить профиль</button>" : "";
  const man = "Если попросит серверы: входящий (IMAP) — <code>" + host + "</code>, порт 993, SSL; исходящий (SMTP) — <code>" + host + "</code>, порт 465, SSL. Логин — <code>" + login + "</code>.";
  const rc = ME.wm === "rc", list = (CLI[p] || []).filter((x) => x[0] !== "nc" || ME.nc).map((x) => (x[0] === "nc" && rc ? ["nc", "Веб-почта", "Roundcube в браузере"] : x));
  let c = (PREF.cl && PREF.cl[p]) || "";
  if (!list.some((x) => x[0] === c)) c = (list[0] || [""])[0];
  const S = {
    "android-tb": [["Установите Thunderbird", "Из " + A("https://play.google.com/store/apps/details?id=net.thunderbird.android", "Google Play") + ", а без него — из " + A("https://f-droid.org/packages/net.thunderbird.android/", "F-Droid") + "."],
      ["«Добавить учётную запись»", "Введите адрес и пароль — серверы подставятся сами."], ["Готово", "Письма появятся через минуту. " + man]],
    "android-gmail": [["Откройте Gmail", "Нажмите на фото профиля → «Добавить аккаунт» → «Другой»."], ["Адрес и тип", "Введите <code>" + login + "</code> → «Вручную» → «Личный (IMAP)» → пароль."], ["Серверы", man]],
    "android-fair": [["Установите FairEmail", A("https://play.google.com/store/apps/details?id=eu.faircode.email", "Google Play") + " или " + A("https://f-droid.org/packages/eu.faircode.email/", "F-Droid") + "."],
      ["Мастер настройки", "«Другой провайдер» → имя, адрес и пароль → «Проверить» — серверы найдутся сами."], ["Готово", "«Перейти к входящим». " + man]],
    "iphone-mail": myBox()
      ? [["Установите профиль", "Нажмите кнопку и откройте ссылку в Safari → «Разрешить». Ссылка одноразовая, действует 15 минут." + prof],
        ["Подтвердите в «Настройках»", "«Профиль загружен» → «Установить». Отдельный пароль приложения уже внутри."],
        ["Или вручную", "«Настройки» → «Приложения» → «Почта» → «Учётные записи» → «Новая учётная запись» → «Другое». Сервер — <code>" + host + "</code>, логин — <code>" + login + "</code>."]]
      : [["Откройте «Настройки»", "«Приложения» → «Почта» → «Учётные записи» → «Новая учётная запись» → «Другое»."], ["Укажите сервер", "Входящей и исходящей почты — <code>" + host + "</code>, логин — <code>" + login + "</code>."]],
    "iphone-gmail": [["Установите Gmail", A("https://apps.apple.com/app/id422689480", "Из App Store") + "."], ["Добавьте аккаунт", "Фото профиля → «Добавить аккаунт» → «Другой (IMAP)» → адрес и пароль."], ["Серверы", man]],
    "iphone-outlook": [["Установите Outlook", A("https://apps.apple.com/app/id951937596", "Из App Store") + "."], ["Добавьте аккаунт", "«Добавить аккаунт» → адрес → «Настроить вручную» → «IMAP»."], ["Серверы", man]],
    "windows-tb": [["Скачайте Thunderbird", A(tb, "С сайта Mozilla") + ", бесплатно."], ["Имя, адрес и пароль", "→ «Продолжить» — серверы найдутся сами."], ["Готово", man]],
    "windows-outlook": [["Откройте Outlook", "«Файл» → «Добавить учётную запись»."], ["Адрес", "Введите адрес → «Дополнительно» → «Настроить учётную запись вручную» → «IMAP»."], ["Серверы", man]],
    "windows-em": [["Скачайте eM Client", A("https://www.emclient.com/", "С сайта разработчика") + " — бесплатен для двух ящиков."],
      ["Добавьте ящик", "«Меню» → «Учётные записи» → «Добавить» → «Почта» → адрес → «Далее» — серверы найдутся сами."], ["Пароль", "Введите пароль ящика → «Готово». " + man]],
    "mac-mail": [["Откройте «Почту»", "«Добавить учётную запись» → «Другая учётная запись «Почты»»."], ["Имя, адрес, пароль", "Если спросит серверы — <code>" + host + "</code>."]]
      .concat(myBox() ? [["Или профилем", "Настроит всё сам, с отдельным паролем." + prof]] : []).concat([["Или Thunderbird", A(tb, "Скачать с сайта Mozilla") + "."]]),
    "mac-tb": [["Скачайте Thunderbird", A(tb, "С сайта Mozilla") + ", бесплатно."], ["Имя, адрес, пароль", "→ «Продолжить» — серверы найдутся сами."], ["Готово", man]],
    "mac-outlook": [["Откройте Outlook", "«Outlook» → «Настройки» → «Учётные записи» → «+» → «Новая учётная запись»."], ["Адрес и тип", "Введите адрес → выберите «IMAP/POP»."], ["Серверы", man]],
    "web-app": [["Пишите прямо здесь", "«Мой ящик» → «Написать» — новое письмо; «Почта» — папки, ответы, пересылка и вложения."],
      ["С компьютера", "Откройте " + A(location.origin + location.pathname, e(location.host + location.pathname)) + " в браузере и войдите адресом и паролем ящика — или через MAX."]],
    "web-nc": ME.nc && rc ? [["Откройте веб-почту", A(e(ME.nc), e(ME.nc.replace("https://", ""))) + "."], ["Войдите", "Логин — <code>" + login + "</code>, пароль — пароль ящика."], ["Фильтры и автоответ", "«Настройки» → «Фильтры» и «Автоответ»."]] : ME.nc ? [["Откройте облако", A(e(ME.nc), e(ME.nc.replace("https://", ""))) + "."], ["Войдите", "Логин — <code>" + login + "</code>, пароль — пароль ящика."], ["Почта", "Приложение «Почта» в верхнем меню."]] : null,
  }[p + "-" + c];
  if (!S) return '<div class="card">' + empty("globe", "Нет инструкции", "Выберите другую платформу.") + "</div>";
  const cur = list.find((x) => x[0] === c) || ["", ""];
  return '<div class="card"><h2>Почтовая программа</h2>' +
    (list.length > 1 ? '<div class="clis">' + list.map((x) => '<button data-cl="' + x[0] + '" class="' + (x[0] === c ? "on" : "") + '"><b>' + x[1] + "</b><span>" + x[2] + "</span></button>").join("") + "</div>" : "") +
    '<figure class="shot"><img src="img/' + p + "-" + (c === "nc" && rc ? "rc" : c) + '.webp" alt="' + e(cur[1]) + '" loading="lazy" onerror="this.parentNode.classList.add(\'none\')"><div class="ph">' + ic(p === "android" || p === "iphone" ? "phone" : p === "web" ? "globe" : "laptop") + "<b>" + e(cur[1]) + "</b><span>" + e(cur[2]) + "</span></div></figure>" +
    '<div class="steps">' + S.map((x, i) => '<div class="step"><span class="sn">' + (i + 1) + '</span><div class="sc"><b>' + x[0] + '</b><div class="muted">' + x[1] + "</div></div></div>").join("") + "</div></div>";
}
// Насколько почта настроена: по входам с устройств и настройкам ящика
async function setupProg() {
  if (!$("#sprog")) return;
  let d, x;
  try {
    [d, x] = await Promise.all([PREVIEW ? call("box", { addr: PREVIEW.a }).then((r) => r.box) : call("my").then((r) => r.box),
      (PREVIEW ? call("box_more", { addr: PREVIEW.a }) : call("my_more")).catch(() => null)]);
  } catch (y) { if ($("#sprog")) $("#sprog").remove(); return; }
  const el = $("#sprog"); if (!el) return;
  const lg = (x && x.logins) || [], has = (re) => lg.some((l) => re.test(l.via || ""));
  const it = [["phone", "Почта на телефоне или компьютере", has(/imap|jmap|pop/) || !!(x && x.apps.length), "dev", "Как?"],
    ["send", "Отправка писем из программы", has(/sub|smtp/), "dev", "Как?"]]
    .concat(ME.nc ? [["globe", ME.wm === "rc" ? "Веб-почта в браузере" : "Веб-почта в облаке", has(/http/), "web", "Как?"]] : [])
    .concat([["key", "Свой пароль для телефона", !!d.napp, "app", "Создать"], ["bell", "Новые письма в MAX", !!d.watch, "watch", "Включить"], ["pen", "Подпись к письмам", !!(d.sig && d.sig.trim()), "sig", "Добавить"]]);
  // Первые шаги — основное (почта работает), последние три — удобства по желанию
  const nm = it.length - 3, mainOk = it.slice(0, nm).every((i) => i[2]), left = it.filter((i) => !i[2]).length;
  const n = it.length - left, all = !left, pc = Math.round((n * 100) / it.length);
  el.innerHTML = '<div class="card sprog"><div class="sph"><div class="spn">' + n + "<span>/" + it.length + "</span></div><div><b>" + (all ? "Всё настроено" : mainOk ? "Основное готово" : "Почта настроена на " + pc + "%") +
    '</b><div class="muted">' + (all ? "Пользуйтесь на всех устройствах" : mainOk ? "Ещё " + left + " " + plural(left, "удобство", "удобства", "удобств") + " по желанию" : "Осталось " + left + " " + plural(left, "шаг", "шага", "шагов")) + '</div></div></div><div class="spbar"><i style="width:0" data-w="' + pc + '%"></i></div>' +
    it.map((i, k) => (k === nm ? '<div class="sph2">по желанию</div>' : "") + '<div class="spi' + (i[2] ? " ok" : "") + '"><span class="spc">' + ic(i[2] ? "check" : i[0]) + '</span><span class="t">' + i[1] + "</span>" + (i[2] ? '<span class="muted">готово</span>' : '<button class="sec" data-sp="' + i[3] + '">' + i[4] + "</button>") + "</div>").join("") + "</div>";
  requestAnimationFrame(() => requestAnimationFrame(() => { const b = el.querySelector(".spbar i"); if (b) b.style.width = b.dataset.w; }));
  const act = {
    dev: () => jump(document.querySelector(".steps")), web: () => { PLAT = "web"; vSetup(); },
    app: () => (PREVIEW ? call("myapp").catch(fail) : addDevice(vSetup)),
    watch: async () => { try { await call("mywatch"); toast("Новые письма будут приходить в MAX"); vSetup(); } catch (y) { fail(y); } },
    sig: () => (PREVIEW ? call("mysig").catch(fail) : sigSheet(d.sig, ME.name, d.a, async (t) => { await call("mysig", { text: t }); vSetup(); })),
  };
  el.querySelectorAll("[data-sp]").forEach((b) => (b.onclick = () => act[b.dataset.sp]()));
}
function vSetup() {
  PLAT = PLAT || (/iPhone|iPad/.test(navigator.userAgent) ? "iphone" : /Android/.test(navigator.userAgent) ? "android" : /Mac/.test(navigator.userAgent) ? "mac" : "windows");
  const PLI = { android: "phone", iphone: "phone", windows: "laptop", mac: "laptop", web: "globe" };
  let h = (myBox() ? '<div id="sprog"></div>' : PREVIEW ? "" : '<div class="card nobox"><div class="status"><span class="ic">' + ic("userp") + '</span><div><b>Подставить ваши данные</b><div class="muted">Ящик к вашему MAX не привязан, поэтому ниже вместо логина — «ваш полный адрес». Привяжите свой ящик (адрес и пароль) — и здесь, и в боте будут ваши данные, появится «Мой ящик».</div></div></div><div class="btns"><button id="slink">' + ic("userp") + "Привязать свой ящик</button></div></div>") + '<div class="seg">' + PL.map(([k, t]) => '<button class="' + (k === PLAT ? "on" : "") + '" data-p="' + k + '">' + ic(PLI[k]) + t + "</button>").join("") + "</div>";
  h += howto(PLAT);
  const cp = (k, v, c) => '<div class="cp"' + (c ? ' data-c="' + e(v) + '"' : "") + '><div style="min-width:0"><div class="k">' + k + '</div><div class="v mono">' + e(v) + "</div></div>" + (c ? ic("copy") : "") + "</div>";
  if (myBox()) {
    const phone = /iPhone|iPad|Android/.test(navigator.userAgent);
    h += '<div class="card"><h2>' + ic("qr") + " Телефон по QR-коду</h2>" +
      '<div class="muted">' + (phone ? "Откройте эту вкладку на компьютере и наведите камеру телефона на QR-код — не придётся ничего вводить." : "Наведите камеру телефона на QR-код — не придётся ничего вводить.") + "</div>" +
      '<div class="btns"><button id="qi">' + ic("phone") + 'Для iPhone</button><button class="sec" id="qa">' + ic("phone") + "Для Android</button></div></div>";
  }
  h += '<div class="card"><h2>Данные для программы</h2>' + cp("Сервер — входящая и исходящая почта", ME.host, true) + cp("Логин", myBox() || "ваш полный адрес", !!myBox()) +
    '<div class="ports"><div><b>IMAP</b><span>993 · SSL/TLS</span></div><div><b>SMTP</b><span>465 · SSL/TLS</span></div><div><b>или SMTP</b><span>587 · STARTTLS</span></div></div></div>';
  if (!ME.box && !PREVIEW) h += looksHtml();
  if (!INMAX() && !PREVIEW)
    h += '<div class="card"><div class="status"><span class="ic">' + (ME.web ? ic("globe") : MXI()) + '</span><div><b>Вы вошли на сайте</b><div class="muted">' + e(ME.box || ME.name || "") + (ME.web ? " · по паролю ящика" : " · через MAX") + '</div></div></div><div class="btns"><button class="sec" id="wout">' + ic("logout") + "Выйти</button></div></div>";
  if (ME.role === "admin" && !PREVIEW)
    h += '<div class="card"><h2>Как видят пользователи</h2><div class="muted">Откройте панель так, как её видит пользователь ящика: «Мой ящик» и «Настройка». Это только просмотр — кнопки ничего не меняют.</div><div class="btns"><button id="pvs">' + ic("eye") + 'Смотреть как пользователь</button><button class="sec" id="pvr">' + ic("userp") + "Регистрация нового</button></div></div>";
  $("#main").innerHTML = h;
  const M = $("#main");
  M.querySelectorAll("[data-p]").forEach((b) => (b.onclick = () => { PLAT = b.dataset.p; hap("s"); vSetup(); }));
  M.querySelectorAll("[data-cl]").forEach((b) => (b.onclick = () => { PREF.cl = Object.assign({}, PREF.cl || {}, { [PLAT]: b.dataset.cl }); savePrefs(); hap("s"); vSetup(); }));
  M.querySelectorAll("[data-c]").forEach((b) => (b.onclick = () => copyText(b.dataset.c)));
  looksBind(M, vSetup);
  if ($("#pf")) $("#pf").onclick = async () => { try { const r = await call("profile"); openLink(r.url); } catch (x) { fail(x); } };
  if ($("#pvs")) $("#pvs").onclick = pickPreview;
  if ($("#pvr")) $("#pvr").onclick = previewReg;
  if ($("#wout")) $("#wout").onclick = webLogout;
  if ($("#qi")) $("#qi").onclick = () => qrShow("profile", "iPhone: профиль почты", "Наведите камеру iPhone → откроется Safari → «Разрешить» → в «Настройках» «Профиль загружен» → «Установить». Внутри — отдельный пароль приложения. Код одноразовый, действует 15 минут.");
  setupProg();
  if ($("#slink")) $("#slink").onclick = () => regLink();
  if ($("#qa")) $("#qa").onclick = () => qrShow("android", "Android: данные для входа", "Наведите камеру — появятся сервер и логин. В Thunderbird или «Почте»: «Добавить учётную запись» → адрес и пароль. Пароль в код не входит.");
}

const ICO = {
  dash: '<rect x="3" y="3" width="7" height="9" rx="2"/><rect x="14" y="3" width="7" height="5" rx="2"/><rect x="14" y="12" width="7" height="9" rx="2"/><rect x="3" y="16" width="7" height="5" rx="2"/>',
  events: '<path d="M3 12h4l3-8 4 16 3-8h4"/>',
  boxes: '<path d="M22 12h-6l-2 3h-4l-2-3H2"/><path d="M5.5 5.1 2 12v6a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-6l-3.5-6.9A2 2 0 0 0 16.7 4H7.3a2 2 0 0 0-1.8 1.1z"/>',
  people: '<circle cx="9" cy="8" r="4"/><path d="M2 21v-1a5 5 0 0 1 5-5h4a5 5 0 0 1 5 5v1"/><path d="M16 3.5a4 4 0 0 1 0 8"/><path d="M22 21v-1a5 5 0 0 0-3.5-4.8"/>',
  my: '<rect x="2.5" y="4.5" width="19" height="15" rx="3"/><path d="m3.5 7 8.5 6.2L20.5 7"/>',
  setup: '<rect x="6" y="2.5" width="12" height="19" rx="3"/><path d="M11 18.5h2"/>',
  prof: '<circle cx="12" cy="8" r="4"/><path d="M4 21v-1a6 6 0 0 1 6-6h4a6 6 0 0 1 6 6v1"/>',
  adm: '<path d="M12 3 4 6v6c0 5 3.5 8 8 9 4.5-1 8-4 8-9V6z"/><path d="m9 12 2 2 4-4"/>',
  mine: '<rect x="2.5" y="4.5" width="19" height="15" rx="3"/><path d="m3.5 7 8.5 6.2L20.5 7"/>',
  mail: '<path d="M22 12h-6l-2 3h-4l-2-3H2"/><path d="M5.5 5.1 2 12v6a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-6l-3.5-6.9A2 2 0 0 0 16.7 4H7.3a2 2 0 0 0-1.8 1.1z"/>',
};
const VIEWS = { dash: ["📊", "Обзор", vDash], events: ["🕓", "События", vEvents], boxes: ["📮", "Ящики", vBoxes], people: ["🙋", "Люди", vPeople], my: ["👤", "Мой ящик", vMy], prof: ["🙂", "Профиль", vProf], setup: ["📲", "Настройка", vSetup], adm: ["🛡", "Админка", null], mine: ["📮", "Моя почта", null], mail: ["📥", "Почта", null] };
function posInd(quiet) {
  const nav = $("#tabs"), b = nav.querySelector("button.on"), i = nav.querySelector(".tabind");
  if (!b || !i) return;
  if (quiet) i.style.transition = "none";
  i.style.width = b.offsetWidth + "px"; i.style.height = b.offsetHeight + "px"; i.style.transform = "translate(" + b.offsetLeft + "px," + b.offsetTop + "px)";
  if (quiet) { void i.offsetWidth; i.style.transition = ""; }
}
window.addEventListener("resize", () => { posInd(true); document.body.classList.toggle("split", wide() && !!document.querySelector(".page")); });
// Подсветка пункта меню; «Почта» — страница поверх вкладки, после неё подсветка возвращается
function markTab(t, quiet) {
  document.querySelectorAll(".tabs button").forEach((b) => b.classList.toggle("on", b.dataset.t === t));
  posInd(quiet);
}
async function go(t) {
  const order = [...document.querySelectorAll(".tabs button")].map((b) => b.dataset.t);
  const dir = order.indexOf(t) >= order.indexOf(TAB) ? "sr" : "sl";
  const first = !TAB;
  TAB = t;
  // Номер перехода: ответ старой вкладки, пришедший позже, не должен затереть новую
  const n = go.n = (go.n || 0) + 1;
  document.body.classList.remove("tdn");
  while (BACK.length) BACK[BACK.length - 1]();
  syncBack();
  markTab(t, first);
  $("#lt").textContent = $("#ht").textContent = VIEWS[t][1];
  const mn = $("#main"); mn.dataset.v = t; mn.classList.remove("anim", "sr", "sl"); void mn.offsetWidth; mn.classList.add("anim", dir);
  clearTimeout(go.at); go.at = setTimeout(() => mn.classList.remove("anim"), 900);
  mn.innerHTML = (SKEL[t] || SKEL.setup)();
  window.scrollTo(0, 0);
  try {
    await VIEWS[t][2]();
    if (go.n !== n) { if (go.ok === go.n) go(TAB); return; }
    go.ok = n;
    if (TAB === t) { mn.classList.remove("anim"); void mn.offsetWidth; mn.classList.add("anim"); clearTimeout(go.at); go.at = setTimeout(() => mn.classList.remove("anim", "sr", "sl"), 900); }
    if (TAB === t && t !== "setup" && "ontouchstart" in window && !wide()) $("#main").insertAdjacentHTML("beforeend", '<div class="upd"><span class="ui">' + ic("refresh") + '</span><div><b>Обновлено в ' + hhmm(new Date()) + "</b><span>" + (("ontouchstart" in window) ? "Потяните экран вниз или нажмите здесь" : "Нажмите, чтобы обновить") + "</span></div></div>");
  } catch (x) { if (go.n !== n) return; go.ok = n; $("#main").innerHTML = x.message === "auth" ? errBox("Откройте панель из бота в MAX ещё раз — кнопка «📊 Панель».", true) : errBox(x.message); if ($("#rt")) $("#rt").onclick = () => go(t); }
}
async function start() {
  if (W && W.ready) try { const r = W.ready(); if (r && r.catch) r.catch(() => {}); } catch (x) { /* вне MAX */ }
  // Жест «вниз» — обновить панель, а не свернуть её
  try { if (W && W.disableVerticalSwipes) { const r = W.disableVerticalSwipes(); if (r && r.catch) r.catch(() => {}); } } catch (x) { /* старый MAX или обычный браузер */ }
  const prefsP = loadPrefs();
  // MAX может передать данные входа не сразу после загрузки
  // В обычном браузере MAX ничего не пришлёт — форма входа сразу; ждём только в MAX (фрейм, мост
  // приложения или параметры WebApp в адресе)
  let inMaxHost = false;
  try { inMaxHost = window.self !== window.top || !!window.WebViewHandler || /WebApp/i.test(location.hash + sget(SS, "WebAppPlatform")); } catch (x) { inMaxHost = true; }
  for (let i = 0; inMaxHost && W && !W.initData && !SID && !TOKEN && i < 20; i++) await new Promise((ok) => setTimeout(ok, 100));
  if (!SID && !TOKEN && !INMAX()) { unsplash(); await prefsP; return vLogin(); }
  const slow = setTimeout(() => { unsplash(); $("#main").innerHTML = '<div class="center">Сервер отвечает дольше обычного…</div>'; }, 8000);
  // Что нужно первому экрану — одним запросом; с прошлого раза — показываем сразу, свежее следом
  const bc = BC.get(), bme = bc && bc.d[preKey("me")];
  const bl = (t) => (t === "dash" ? [["me"], ["dash"]] : t && t !== "my" ? [["me"]] : [["me"], ["my"], ["my_more"], ["myfolders"]]);
  if (bme && !START) {
    clearTimeout(slow); unsplash();
    ME = bme;
    const list = bl(bc.tab), fr = preMulti(list, true);
    Object.keys(bc.d).forEach((k) => { if (!k.startsWith("me ")) PRE.set(k, { t: Date.now() + 15000, p: Promise.resolve(bc.d[k]), old: 1 }); });
    await boot(prefsP);
    return revalidate(list, fr, bc);
  }
  try { ME = await preMulti(bl(bc && bc.tab))[0].catch(() => call("me")); PRE.delete(preKey("me")); }
  catch (x) {
    if (x.message === "auth" && !INMAX()) { unsplash(); return vLogin(); }
    $("#sub").textContent = "";
    $("#main").innerHTML = x.message === "auth" ? errBox(W && !W.initData ? "MAX не передал данные входа. Обновите приложение MAX или откройте панель кнопкой «📊 Панель» в боте." : "Откройте панель из бота в MAX: кнопка «📊 Панель».", true) : errBox(x.message);
    $("#rt").onclick = () => location.reload();
    return;
  } finally { clearTimeout(slow); unsplash(); }
  await boot(prefsP);
}
// Свежие данные после показа сохранённых: тихо перерисовать экран, если человек ещё ничего не открыл
async function revalidate(list, fr, bc) {
  const n0 = go.n, rs = await Promise.allSettled(fr);
  if (rs[0].status !== "fulfilled") {
    try { ME = await call("me"); } catch (x) { if (x.message === "auth") { BC.clear(); location.reload(); } return; }
  } else ME = rs[0].value;
  if (ME.prof && ME.prof.dn) ME.name = ME.prof.dn;
  const old = bc.d[preKey("me")] || {};
  if (ME.role !== old.role || ME.box !== old.box || ME.web !== old.web) { location.reload(); return; }
  $("#sub").textContent = ME.host + (ME.name ? " · " + ME.name : "");
  setBadge(ME.requests || 0); setUnread(ME.unread || 0); hdrX();
  const same = list.every((x, i) => i === 0 || (rs[i].status === "fulfilled" && JSON.stringify(rs[i].value) === JSON.stringify(bc.d[preKey(x[0], x[1])])));
  if (same || go.n !== n0 || document.querySelector(".modal, .page") || (document.activeElement && /INPUT|TEXTAREA|SELECT/.test(document.activeElement.tagName))) return;
  list.forEach((x, i) => { if (i && rs[i].status === "fulfilled") PRE.set(preKey(x[0], x[1]), { t: Date.now() + 15000, p: Promise.resolve(rs[i].value) }); });
  const y = window.scrollY;
  await go(TAB);
  window.scrollTo(0, y);
}
// Письма «Входящих» заранее, пока человек смотрит «Мой ящик»: список откроется сразу
function preMails(f) {
  if (PREVIEW || !ME || !ME.box || !f || !f.folders) return;
  const ib = (f.folders.find((x) => x.role === "inbox") || {}).id, a = { pos: 0, box: ib };
  if (!ib || preHas(preKey("mymails", a))) return;
  setTimeout(() => {
    if (preHas(preKey("mymails", a)) || document.hidden) return;
    prePut("myfolders", null, Promise.resolve(f), 60000);
    prePut("mymails", a, call0("mymails", a).then((r) => { BC.put("mymails", a, r); return r; }), 60000);
  }, 1200);
}
// ---------- Сайт без MAX: вход паролем ящика, через MAX, регистрация
async function pre(action, args) {
  let r, o;
  try { r = await fetch(API, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ pre: action, args: args || {} }) }); o = await r.json(); }
  catch (x) { throw new Error("Нет связи с сервером"); }
  if (o.error) { const er = new Error(o.error); er.wait = o.wait; er.left = o.left; throw er; }
  // «Не запоминать»: сессия только до закрытия вкладки
  if (o.wsid) { SID = o.wsid; sset(SS, "jsm_sid", SID); sset(LS, "jsm_wsid", args && args.rem === false ? "" : SID); }
  return o;
}
async function loggedIn(then) {
  try { ME = await call("me"); } catch (x) { return fail(x); }
  $("#tabs").hidden = false;
  hap("n", "success");
  await boot(loadPrefs());
  if (then && ME.box && VIEWS[then]) go(then);
}
async function webLogout() {
  if (!(await ask("Выйти из почты на этом устройстве?"))) return;
  sset(LS, "jsm_wsid", ""); sset(SS, "jsm_sid", ""); SID = ""; BC.clear();
  location.reload();
}
// Новый пароль ящика: свой (со шкалой надёжности) или «Придумать» — случайный
function passSheet(a, mine, after) {
  const m = sheet("<h3>" + ic("key") + " Новый пароль</h3><p class=\"muted\">" + e(a) + " · старый пароль перестанет работать" + (mine ? " во всех программах" : "") + ".</p>" +
    pwField("npw", "новый пароль, от 10 символов", "new-password") + capsHtml +
    '<div class="pwm" id="npm"><i></i><i></i><i></i><i></i><span></span></div>' +
    '<div class="btns"><button id="npok">' + ic("ok") + 'Сменить пароль</button><button class="sec" id="npg">' + ic("zap") + "Придумать</button></div>" +
    '<p class="muted" style="font-size:12.5px;margin-top:8px">Пустое поле — пароль придумает сервер.</p>');
  pwBind(m);
  const P = m.querySelector("#npw"), pm = m.querySelector("#npm"), login = a.split("@")[0];
  const upd = () => { const sc = pwScore(P.value, login); pm.dataset.s = P.value ? sc.s : ""; pm.querySelector("span").textContent = P.value ? "Надёжность: " + sc.t : ""; };
  P.addEventListener("input", upd);
  m.querySelector("#npg").onclick = () => { P.value = pwGen(); P.type = "text"; upd(); P.focus(); hap("s"); };
  setTimeout(() => P.focus(), 60);
  const go = async () => {
    const v = P.value;
    if (v && pwScore(v, login).s < 1) { toast("Пароль: " + pwScore(v, login).t, true); P.focus(); return; }
    const b = m.querySelector("#npok"); b.disabled = true;
    try {
      const r = await call(mine ? "mypass" : "adm_pass", Object.assign(mine ? {} : { addr: a }, v ? { pass: v } : {}));
      m.close(); hap("n", "success");
      if (v) toast("Пароль изменён"); else secretSheet("Новый пароль" + (mine ? "" : " ящика"), a, r.password, "Старый пароль больше не работает" + (mine ? " — обновите его в программах." : "."));
      if (after) after();
    } catch (y) { fail(y); b.disabled = false; }
  };
  m.querySelector("#npok").onclick = go;
  P.addEventListener("keydown", (ev) => { if (ev.key === "Enter") { ev.preventDefault(); go(); } });
}
// ---------- Вход и регистрация на сайте
// Ссылка-приглашение ?inv=КОД: регистрация сразу открыта в домене приглашения
const INV = (() => { try { const v = new URLSearchParams(location.search).get("inv") || ""; return /^j[0-9a-f]{10}$/.test(v) ? v : ""; } catch (x) { return ""; } })();
// Пароль: сила, генератор, показать/скрыть, Caps Lock
const PWBAD = /^(?:(?:123|qwe|asd|zxc|password|passw|pass|parol|пароль|admin|letmein|iloveyou|qwerty|йцукен)|(.)\1+$)/i;
function pwScore(p, login) {
  if (!p) return { s: 0, t: "" };
  if (p.length < 10) return { s: 0, t: "короче 10 символов" };
  if (login && p.toLowerCase().includes(login.toLowerCase())) return { s: 0, t: "не должен содержать имя ящика" };
  if (PWBAD.test(p) || new Set(p).size < 5) return { s: 1, t: "слишком простой — легко угадать" };
  const cl = [/[a-zа-яё]/, /[A-ZА-ЯЁ]/, /\d/, /[^\wа-яё]/i].filter((r) => r.test(p)).length;
  const s = Math.min(4, 1 + (p.length >= 14 ? 1 : 0) + (cl >= 3 ? 1 : 0) + (p.length >= 18 || cl === 4 ? 1 : 0));
  return { s: s, t: ["", "слабый", "средний", "хороший", "отличный"][s] };
}
function pwGen() {
  const A = "abcdefghjkmnpqrstuvwxyzABCDEFGHJKMNPQRSTUVWXYZ23456789", b = new Uint32Array(16);
  crypto.getRandomValues(b);
  const c = [...b].map((x) => A[x % A.length]);
  c[3] = String(2 + (b[3] % 8)); c[9] = "ABCDEFGHJKMNPQRSTUVWXYZ"[b[9] % 23];
  return [0, 4, 8, 12].map((i) => c.slice(i, i + 4).join("")).join("-");
}
const pwField = (id, ph, ac) => '<div class="pwf"><input id="' + id + '" type="password" autocomplete="' + ac + '" placeholder="' + ph + '" autocapitalize="off" spellcheck="false"><button type="button" class="pwe" data-pw="' + id + '" aria-label="Показать пароль" title="Показать пароль">' + ic("eye") + "</button></div>";
function pwBind(root) {
  root.querySelectorAll("[data-pw]").forEach((b) => (b.onclick = () => {
    const i = root.querySelector("#" + b.dataset.pw), sh = i.type === "password";
    i.type = sh ? "text" : "password"; b.classList.toggle("on", sh); b.title = sh ? "Скрыть пароль" : "Показать пароль"; i.focus();
  }));
  const caps = root.querySelector(".caps");
  if (caps) root.querySelectorAll(".pwf input").forEach((i) => {
    const f = (ev) => { if (ev.getModifierState) caps.hidden = !ev.getModifierState("CapsLock"); };
    i.addEventListener("keydown", f); i.addEventListener("keyup", f); i.addEventListener("blur", () => (caps.hidden = true));
  });
}
const capsHtml = '<div class="caps" hidden>' + ic("up") + "Включён Caps Lock — пароль вводится заглавными</div>";
// Подсказка домена: «ivan» → ivan@домен, Tab или Enter дописывает
function addrSug(inp, doms, next) {
  const box = document.createElement("div"); box.className = "acl"; box.hidden = true; inp.insertAdjacentElement("afterend", box);
  const list = () => { const v = inp.value.trim().toLowerCase(); if (!v) return []; const [u, d] = v.split("@"); if (!u) return []; return doms.filter((x) => d === undefined || (x.startsWith(d) && x !== d)).map((x) => u + "@" + x); };
  const pick = (a) => { inp.value = a; box.hidden = true; hap("s"); if (next) next.focus(); };
  const draw = () => { const l = list(); box.hidden = !l.length; box.innerHTML = l.map((a) => '<button type="button" data-a="' + e(a) + '">' + e(a) + "<small>нажмите Tab, чтобы дописать</small></button>").join(""); box.querySelectorAll("[data-a]").forEach((b) => (b.onmousedown = (ev) => { ev.preventDefault(); pick(b.dataset.a); })); };
  inp.addEventListener("input", draw);
  inp.addEventListener("keydown", (ev) => { const l = list(); if (l.length && !box.hidden && (ev.key === "Tab" || ev.key === "Enter")) { ev.preventDefault(); pick(l[0]); } if (ev.key === "Escape") box.hidden = true; });
  inp.addEventListener("blur", () => setTimeout(() => (box.hidden = true), 120));
}
// Переключатель темы прямо на экране входа
const thSw = () => '<div class="thsw" id="thsw">' + [["", "auto", "Как в системе"], ["light", "sun", "Светлая"], ["dark", "moon", "Тёмная"]].map((x) => '<button type="button" data-th="' + x[0] + '" class="' + ((PREF.theme || "") === x[0] ? "on" : "") + '" title="' + x[2] + '" aria-label="' + x[2] + '">' + ic(x[1]) + "</button>").join("") + "</div>";
function thBind() { document.querySelectorAll("#thsw [data-th]").forEach((b) => (b.onclick = () => { PREF.theme = b.dataset.th; savePrefs(); hap("s"); document.querySelectorAll("#thsw [data-th]").forEach((x) => x.classList.toggle("on", x === b)); })); }
// Витрина слева на компьютере: что получает человек, и быстрый вход по QR
function authShow(inf, dom0, qr) {
  const F = [["mail", "Ящик @" + dom0, "с вашим именем — для работы и переписки"], ["phone", "Письма в MAX", "уведомления о новых письмах и мини-приложение"], ["shield", "Защита", "фильтр спама и блокировка подбора паролей"], ["laptop", "На любом устройстве", "телефон, компьютер, почтовые программы"]];
  return '<aside class="authx"><div class="axbg"><i></i><i></i><i></i></div><div class="axin"><div class="axb">' + ic("mail") + "<span>" + e(inf.host) + "</span></div>" +
    "<h2>Почта, которая<br>работает на вас</h2>" + '<div class="axf">' + F.map((x) => '<div><span class="tic">' + ic(x[0]) + "</span><div><b>" + e(x[1]) + "</b><small>" + x[2] + "</small></div></div>").join("") + "</div>" +
    (qr ? '<div class="axq" id="axq"><div class="axqc" id="axqc"><div class="sk" style="width:132px;height:132px;margin:0"></div></div><div><b>' + MXI("", "") + " Вход по QR-коду</b><small>Наведите камеру телефона, подтвердите вход в боте MAX — сайт откроется сам.</small><div class=\"rst wait\" id=\"axqs\">Готовлю код…</div></div></div>" : "") +
    "</div></aside>";
}
async function qrInline() {
  const box = $("#axqc"), st = $("#axqs"); if (!box) return;
  let s;
  try { s = await pre("wlstart"); } catch (x) { st.className = "rst bad"; st.textContent = x.message; return; }
  const sv = String(s.svg || ""), i = sv.indexOf("<svg");
  box.innerHTML = i >= 0 ? sv.slice(i) : ""; st.className = "rst wait"; st.textContent = "Ждём подтверждения в MAX…";
  const t0 = Date.now();
  while (box.isConnected && Date.now() - t0 < 590e3) {
    await new Promise((ok) => setTimeout(ok, 2500));
    if (!box.isConnected || document.hidden) continue;
    try { const r = await pre("wlpoll", { code: s.code, key: s.key }); if (r.wsid) { toast("Вход выполнен"); return loggedIn(); } }
    catch (x) { st.className = "rst bad"; st.textContent = x.message; break; }
  }
  if (!box.isConnected) return;
  box.innerHTML = '<button class="sec" id="axqr">' + ic("refresh") + "Новый код</button>"; st.className = "rst"; st.textContent = "Код устарел";
  $("#axqr").onclick = () => { box.innerHTML = '<div class="sk" style="width:132px;height:132px;margin:0"></div>'; qrInline(); };
}
// Пауза после неудачных входов: обратный отсчёт, форма недоступна
function lockRun(until) {
  const box = $("#lglk"), B = $("#lgo"); if (!box) return;
  const tick = () => {
    const l = Math.max(0, Math.round(until - Date.now() / 1000));
    if (!box.isConnected) return;
    if (!l) { box.hidden = true; if (B) B.disabled = false; sset(SS, "jsm_lock", ""); return; }
    box.hidden = false; if (B) B.disabled = true;
    box.innerHTML = ic("clock") + "<span>Слишком много неудачных попыток. Попробовать снова можно через <b>" + Math.floor(l / 60) + ":" + String(l % 60).padStart(2, "0") + '</b>. <a href="#" data-fg>Забыли пароль?</a></span>';
    box.querySelector("[data-fg]").onclick = (ev) => { ev.preventDefault(); $("#lgfg").click(); };
    setTimeout(tick, 1000);
  };
  sset(SS, "jsm_lock", String(until)); tick();
}
async function vLogin(tab) {
  tab = tab || (INV ? "reg" : "in");
  $("#tabs").hidden = true; fab(false);
  $("#ttl").textContent = "Почта";
  const M = $("#main");
  M.innerHTML = SK.card(3);
  let inf;
  try { inf = await pre("winfo", INV ? { inv: INV } : {}); } catch (x) { M.innerHTML = errBox(x.message); if ($("#rt")) $("#rt").onclick = () => vLogin(tab); return; }
  $("#sub").textContent = inf.host;
  const iv = inf.inv, dom0 = (iv && iv.dom) || inf.domains[0] || inf.host.replace(/^mail\./, "");
  const canReg = !!iv || (inf.mode === "open" && inf.web), logo = ($("#hd .logo") || {}).src || "";
  const qr = wide() && inf.max && tab === "in";
  let c = "";
  if (tab === "in") {
    c = (logo ? '<img class="authl" alt="" src="' + logo + '">' : "") + "<h1>Почта " + e(dom0) + '</h1><div class="ah">' + (inf.domains.length > 1 ? "Ящики " + inf.domains.map((d) => "@" + e(d)).join(", ") : "Войдите в свой почтовый ящик") + "</div>" +
      (inf.max && !qr ? '<button class="big maxb" id="lgm">' + MXI("", "mxw") + "Войти через MAX</button>" : "") +
      (inf.max && !qr ? '<div class="orl"><span>или паролем ящика</span></div>' : "") +
      '<div class="card" id="lgc"><form id="lgf" autocomplete="on"><div class="lbl" style="margin-top:0">Адрес почты</div><input id="lga" type="email" autocomplete="username" autocapitalize="off" spellcheck="false" placeholder="ivan@' + e(dom0) + '">' +
      '<div class="lbl">Пароль</div>' + pwField("lgp", "пароль от ящика", "current-password") + capsHtml +
      '<label class="rmb"><input type="checkbox" id="lgr" checked><span>Запомнить меня на этом устройстве<small>Снимите на чужом компьютере — выход при закрытии браузера</small></span></label>' +
      '<div class="lglk" id="lglk" hidden></div><div class="lgleft" id="lgleft" hidden></div>' +
      '<div class="btns"><button class="big" id="lgo" type="submit">' + ic("ok") + "Войти</button></div></form></div>" +
      (qr ? '<button class="big sec" id="lgm">' + MXI("", "") + "Войти через MAX на этом компьютере</button>" : "") +
      '<div class="afoot">' + (canReg ? '<span><a href="#" id="lgreg">Создать ящик</a></span>' : inf.mode === "req" && inf.max ? "<span>Нет ящика? Заявка — через MAX</span>" : "") + '<span><a href="#" id="lgfg">Забыли пароль?</a></span></div>';
  } else if (canReg) {
    c = '<div class="rgw">' + (iv ? '<div class="invb">' + ic("ticket") + "<div><b>Вас пригласили в почту @" + e(iv.dom) + "</b><small>Ящик создастся сразу, без ожидания · мест: " + iv.left + " · до " + fmtD(iv.exp).slice(0, 5) + "</small></div></div>"
      : INV ? '<div class="invb bad">' + ic("x") + "<div><b>Приглашение не действует</b><small>Срок вышел или места закончились — попросите у администратора новую ссылку.</small></div></div>" : "") +
      "<h1>Новый ящик</h1>" +
      '<div class="rsteps rsw"><button data-st="1" class="on"><span>1</span>Адрес</button><i></i><button data-st="2" disabled><span>2</span>Пароль</button><i></i><button data-st="3" disabled><span>3</span>О себе</button></div>' +
      '<div class="card rgf"><section data-sp="1">' +
      (!iv && inf.domains.length > 1 ? '<div class="lbl" style="margin-top:0">Домен</div><div class="seg" id="rd">' + inf.domains.map((d, i) => '<button data-d="' + e(d) + '" class="' + (i ? "" : "on") + '">@' + e(d) + "</button>").join("") + "</div>" : "") +
      '<div class="lbl"' + (!iv && inf.domains.length > 1 ? "" : ' style="margin-top:0"') + '>Придумайте адрес</div><label class="rgin"><input id="rl" autocomplete="off" autocapitalize="off" autocorrect="off" spellcheck="false" maxlength="40" placeholder="ivan.petrov"><span class="rdom">@' + e(dom0) + "</span></label>" +
      '<div class="rst" id="rst"></div><div class="chips" id="rsg"></div>' +
      '<div class="muted rgh">Латиница, цифры, точка и дефис. Адрес потом не поменять — выберите тот, что не стыдно дать коллегам.</div>' +
      '<div class="btns"><button class="big" id="rn1" disabled>Далее' + ic("chev") + "</button></div></section>" +
      '<section data-sp="2" hidden><div class="lbl" style="margin-top:0">Пароль — от 10 символов</div>' + pwField("rp1", "придумайте пароль", "new-password") +
      '<div class="pwm" id="pwm"><i></i><i></i><i></i><i></i><span></span></div>' +
      '<button type="button" class="sec pwg" id="pwg">' + ic("zap") + "Придумать за меня</button>" +
      '<div class="lbl">Ещё раз</div>' + pwField("rp2", "повторите пароль", "new-password") + capsHtml + '<div class="rst" id="rpst"></div>' +
      '<div class="btns"><button class="sec" data-back="1">Назад</button><button class="big" id="rn2" disabled>Далее' + ic("chev") + "</button></div></section>" +
      '<section data-sp="3" hidden><div class="lbl" style="margin-top:0">Имя — так подписывать письма</div><input id="rn" maxlength="60" autocomplete="name" placeholder="Иван Петров">' +
      '<div class="rgpv" id="rpv"></div>' + regAbout().replace("<details ", "<details open ") +
      '<input id="hpx" tabindex="-1" autocomplete="off" aria-hidden="true" style="position:absolute;left:-9999px;width:1px;height:1px;opacity:0">' +
      (inf.quota ? '<div class="rgnote">' + ic("disk") + "<span>Размер ящика — " + inf.quota + " ГБ</span></div>" : "") +
      '<div class="btns"><button class="sec" data-back="2">Назад</button><button class="big" id="rgo" disabled>' + ic("check") + "Создать ящик</button></div></section></div>" +
      '<div class="afoot"><span>Уже есть ящик? <a href="#" id="lgin">Войти</a></span></div></div>';
  } else {
    c = "<h1>Почта " + e(dom0) + "</h1>" + '<div class="card">' + (inf.mode === "req" ? empty("clock", "Ящики выдаются по заявкам", inf.max ? "Заявку принимает бот MAX: войдите через MAX — откроется форма, а ответ администратора придёт в бот." : "Обратитесь к администратору сервера.")
      : empty("lock", "Ящики выдаются по приглашению", "Попросите у администратора ссылку-приглашение.")) + "</div>" + (inf.mode === "req" && inf.max ? '<button class="big maxb" id="lgm">' + MXI("", "mxw") + "Войти через MAX</button>" : "") +
      '<div class="afoot"><span><a href="#" id="lgin">Войти</a></span></div>';
  }
  M.innerHTML = '<div class="auth"><div class="authg">' + (wide() ? authShow(inf, dom0, qr) : "") + '<div class="authc">' + thSw() + c + "</div></div></div>";
  thBind();
  if (qr) qrInline();
  if ($("#lgm")) $("#lgm").onclick = maxLogin;
  if ($("#lgreg")) $("#lgreg").onclick = (ev) => { ev.preventDefault(); hap("s"); vLogin("reg"); };
  if ($("#lgin")) $("#lgin").onclick = (ev) => { ev.preventDefault(); hap("s"); vLogin("in"); };
  if ($("#lgfg")) $("#lgfg").onclick = (ev) => { ev.preventDefault(); forgotSheet(inf); };
  const F = $("#lgf");
  if (F) {
    const A = $("#lga"), P = $("#lgp"), B = $("#lgo");
    pwBind(F); addrSug(A, inf.domains.length ? inf.domains : [dom0], P);
    const lk = Number(sget(SS, "jsm_lock")) || 0;
    if (lk > Date.now() / 1000) lockRun(lk); else setTimeout(() => A.focus(), 200);
    F.onsubmit = async (ev) => {
      ev.preventDefault();
      if (!A.value.trim() || !P.value) return toast("Введите адрес и пароль", true);
      B.disabled = true;
      try { await pre("wlogin", { addr: A.value.trim(), pass: P.value, rem: $("#lgr").checked }); P.value = ""; loggedIn(); }
      catch (x) {
        B.disabled = false;
        if (x.wait) { lockRun(Date.now() / 1000 + x.wait); return; }
        fail(x); P.select(); F.classList.remove("shake"); void F.offsetWidth; F.classList.add("shake");
        const lf = $("#lgleft");
        if (x.left !== undefined && x.left <= 3) { lf.hidden = false; lf.innerHTML = ic("lock") + "<span>Осталось попыток: <b>" + x.left + '</b>. Не помните пароль? <a href="#">Восстановить</a></span>'; lf.querySelector("a").onclick = (ev2) => { ev2.preventDefault(); forgotSheet(inf); }; }
      }
    };
    return;
  }
  const L = $("#rl");
  if (!L) return;
  regWizard(M, inf, dom0, iv);
}
// Регистрация по шагам: адрес (с проверкой и свободными вариантами) → пароль (сила, генератор) → о себе → готово
function regWizard(M, inf, dom0, iv) {
  const t0 = Date.now();
  let dom = dom0, ok = false, tm = 0, seq = 0, step = 1;
  const L = $("#rl"), N = $("#rn"), P1 = $("#rp1"), P2 = $("#rp2"), st = $("#rst"), sg = $("#rsg"), pst = $("#rpst"), pm = $("#pwm");
  const show = (n) => {
    step = n; hap("s");
    M.querySelectorAll("[data-sp]").forEach((x) => { const on = Number(x.dataset.sp) === n; x.hidden = !on; if (on) { x.classList.remove("in"); void x.offsetWidth; x.classList.add("in"); } });
    M.querySelectorAll("[data-st]").forEach((b) => { const k = Number(b.dataset.st); b.classList.toggle("on", k <= n); b.classList.toggle("cur", k === n); b.disabled = k > n; });
    setTimeout(() => (n === 1 ? L : n === 2 ? P1 : N).focus(), 80);
  };
  M.querySelectorAll("[data-st]").forEach((b) => (b.onclick = () => { const k = Number(b.dataset.st); if (k < step) show(k); }));
  M.querySelectorAll("[data-back]").forEach((b) => (b.onclick = () => show(Number(b.dataset.back))));
  const sugs = (list) => {
    sg.innerHTML = list && list.length ? '<span class="muted">Свободны:</span>' + list.map((x) => '<button class="chip" data-s="' + e(x) + '">' + e(x) + "</button>").join("") : "";
    sg.querySelectorAll("[data-s]").forEach((b) => (b.onclick = () => { L.value = b.dataset.s; hap("s"); chk(); }));
  };
  const chk = () => {
    ok = false; $("#rn1").disabled = true; sugs([]);
    const v = L.value; if (!v) { st.className = "rst"; st.textContent = ""; return; }
    st.className = "rst wait"; st.textContent = "Проверяю…";
    clearTimeout(tm); const my = ++seq;
    tm = setTimeout(async () => {
      try {
        const c = await pre("wregcheck", { login: v, dom: dom, inv: INV });
        if (my !== seq) return;
        ok = c.ok; $("#rn1").disabled = !ok;
        st.className = "rst " + (ok ? "ok" : "bad"); st.innerHTML = ic(ok ? "check" : "x") + "<span></span>"; st.lastChild.textContent = ok ? c.addr + " свободен" : c.msg;
        if (!ok) sugs(c.sug); else hap("s");
      } catch (x) { if (my === seq) { st.className = "rst bad"; st.textContent = x.message; } }
    }, 450);
  };
  L.addEventListener("input", () => { const c = L.value.toLowerCase().replace(/\s+/g, "").replace(/@.*$/, ""); if (c !== L.value) L.value = c; chk(); });
  L.addEventListener("keydown", (ev) => { if (ev.key === "Enter" && ok) show(2); });
  if ($("#rd")) $("#rd").querySelectorAll("[data-d]").forEach((b) => (b.onclick = () => {
    dom = b.dataset.d; $(".rdom").textContent = "@" + dom; hap("s");
    $("#rd").querySelectorAll("[data-d]").forEach((x) => x.classList.toggle("on", x === b)); chk();
  }));
  $("#rn1").onclick = () => { if (ok) show(2); };
  // Шаг 2: пароль
  const pOk = () => pwScore(P1.value, L.value).s >= 1 && P1.value === P2.value;
  const pupd = () => {
    const sc = pwScore(P1.value, L.value);
    pm.dataset.s = P1.value ? sc.s : ""; pm.querySelector("span").textContent = P1.value ? "Надёжность: " + sc.t : "";
    pst.className = "rst" + (P2.value ? (pOk() ? " ok" : " bad") : "");
    pst.textContent = !P2.value ? "" : sc.s < 1 ? "Пароль " + sc.t : P1.value !== P2.value ? "Пароли не совпадают" : "Пароли совпадают";
    $("#rn2").disabled = !pOk();
  };
  P1.oninput = P2.oninput = pupd;
  P2.addEventListener("keydown", (ev) => { if (ev.key === "Enter" && pOk()) show(3); });
  $("#pwg").onclick = () => {
    const g = pwGen(); P1.value = P2.value = g; P1.type = P2.type = "text";
    M.querySelectorAll('[data-pw="rp1"],[data-pw="rp2"]').forEach((b) => b.classList.add("on"));
    pupd(); copyText(g, "Пароль придуман и скопирован — сохраните его");
  };
  $("#rn2").onclick = () => { if (pOk()) show(3); };
  pwBind(M);
  // Шаг 3: о себе
  const pv = () => { const a = (L.value || "имя") + "@" + dom, nm = N.value.trim() || a; $("#rpv").innerHTML = '<span class="muted">Так увидят ваши письма:</span><div class="rgfrom">' + avatar(nm, a) + '<div style="min-width:0"><b>' + e(nm) + '</b><div class="muted">' + e(a) + "</div></div></div>"; $("#rgo").disabled = !N.value.trim(); };
  N.addEventListener("input", pv); pv();
  regAboutBind(M);
  $("#rgo").onclick = async () => {
    const go2 = $("#rgo"); go2.disabled = true;
    try {
      const r = await pre("wreg", Object.assign({ login: L.value, dom: dom, name: N.value.trim(), pass: P1.value, hp: $("#hpx").value, t: Date.now() - t0, inv: INV }, regAboutVal(M)));
      P1.value = P2.value = "";
      regWebDone(r.addr);
    } catch (x) { fail(x); go2.disabled = false; if (/адрес|имя ящика|занят/i.test(x.message)) show(1); }
  };
  show(1);
}
// Ящик создан на сайте: праздник, адрес крупно и что делать дальше
function regWebDone(addr) {
  const M = $("#main");
  M.innerHTML = '<div class="auth"><div class="authc rgdone"><div class="card rgok"><div class="cft">' + Array.from({ length: 34 }, (_, i) => '<i style="left:' + ((i * 37) % 100) + "%;animation-delay:" + ((i % 9) * 0.08).toFixed(2) + "s;background:hsl(" + ((i * 47) % 360) + ',80%,60%)"></i>').join("") + "</div>" +
    '<div class="eic big">' + ic("check") + "</div><h2>Ящик готов!</h2>" +
    '<button class="rgad" id="rgad" title="Скопировать">' + e(addr) + ic("copy") + "</button>" +
    '<div class="muted" style="margin:10px 4px 0">Логин — этот адрес, пароль — тот, что вы придумали. Вы уже вошли.</div>' +
    '<div class="rgnx"><button id="rgm"><span class="tic">' + ic("in") + '</span><b>Открыть почту</b><small>письма, папки, отправка</small></button>' +
    '<button id="rgs2"><span class="tic" style="--c:#0ea5e9">' + ic("phone") + '</span><b>Настроить телефон</b><small>QR-код для почтовой программы</small></button>' +
    '<button id="rgp"><span class="tic" style="--c:#f59e0b">' + ic("user") + '</span><b>Заполнить профиль</b><small>фото, запасной адрес</small></button></div></div></div></div>';
  hap("n", "success");
  $("#rgad").onclick = () => copyText(addr, "Адрес скопирован");
  $("#rgm").onclick = () => loggedIn();
  $("#rgs2").onclick = () => loggedIn("setup");
  $("#rgp").onclick = () => loggedIn("prof");
}
// «Войти через MAX»: QR-код и ссылка на бота; сайт ждёт, пока вход подтвердят в боте
async function maxLogin() {
  let s;
  try { s = await pre("wlstart"); } catch (x) { return fail(x); }
  const sv = String(s.svg || ""), i = sv.indexOf("<svg");
  const m = sheet("<h3>" + MXI() + ' Вход через MAX</h3><p class="muted">На телефоне нажмите «Открыть MAX», на компьютере — наведите камеру телефона на код. В боте нажмите «✅ Да, войти» — и сайт откроется сам.</p>' +
    (i >= 0 ? '<div class="qr">' + sv.slice(i) + "</div>" : "") + '<div class="btns"><button id="wlo">' + ic("share") + 'Открыть MAX</button></div><div class="rst wait" id="wls" style="justify-content:center">Ждём подтверждения в MAX…</div>');
  m.querySelector("#wlo").onclick = () => { try { window.open(s.link, "_blank", "noopener"); } catch (x) { location.href = s.link; } };
  const st = m.querySelector("#wls"), t0 = Date.now();
  while (m.isConnected && Date.now() - t0 < 600e3) {
    await new Promise((ok) => setTimeout(ok, 2000));
    if (!m.isConnected) return;
    try {
      const r = await pre("wlpoll", { code: s.code, key: s.key });
      if (r.wsid) { m.close(); toast("Вход выполнен"); return loggedIn(); }
    } catch (x) { st.className = "rst bad"; st.textContent = x.message; return; }
  }
  if (m.isConnected) { st.className = "rst bad"; st.textContent = "Время вышло — закройте и начните заново"; }
}
// Параметр запуска из ссылки max.ru/бот?startapp=…: m_ID — открыть письмо
const START = (() => { try { return (W && W.initDataUnsafe && W.initDataUnsafe.start_param) || new URLSearchParams(location.search).get("WebAppStartParam") || ""; } catch (x) { return ""; } })();
async function boot(prefsP) {
  $("#ttl").textContent = admMode() ? "Панель сервера" : ME.role === "none" ? "Почта" : "JS Mail";
  if (ME.prof && ME.prof.dn) ME.name = ME.prof.dn;
  $("#sub").textContent = ME.host + (ME.name ? " · " + ME.name : "");
  // Часовой пояс — с устройства, если человек его ещё не выбирал
  if (ME.prof && !ME.prof.tz && devTz()) call("myprofset", { tz: devTz() }).then((r) => { ME.prof = r.prof; }).catch(() => null);
  hdrX();
  if (ME.role === "none") { $("#tabs").hidden = true; return vReg(); }
  const tabs = ownTabs();
  setTabs(tabs);
  setBadge(ME.requests || 0);
  setUnread(ME.unread || 0);
  fab(admMode());
  const om = /^m_([A-Za-z0-9_-]{1,64})$/.exec(START);
  if (om && ME.box) { await go("my"); mailPage(om[1]); return; }
  if (START === "f_junk" && ME.box) {
    await go("my");
    const fj = await call("myfolders").then((r) => (r.folders.find((x) => x.role === "junk") || {}).id || "").catch(() => "");
    mailsPage(fj); return;
  }
  go(tabs[0]);
  try { const o = BC.get(); if (o && o.tab !== tabs[0]) { o.tab = tabs[0]; sset(BC.st(), "jsm_boot", JSON.stringify(o)); } } catch (x) { /* не важно */ }
  if (ME.role === "user" && prefsP) { await prefsP; if (!PREF.onb && !ME.onb) onboard(true); }
}

// ---------- Регистрация: свой ящик прямо в мини-приложении
async function vReg() {
  const M = $("#main");
  M.innerHTML = SK.card(4);
  let r;
  const isPv = !!(PREVIEW && PREVIEW.reg), PA = isPv ? { pv: true } : {};
  try { r = await call("regmeta", PA); } catch (x) { M.innerHTML = errBox(x.message); if ($("#rt")) $("#rt").onclick = vReg; return; }
  if (isPv) {
    const real = r.mode;
    PREVIEW.mode = PREVIEW.mode || real;
    if (PREVIEW.mode === "pend") { r.pend = "ivan.petrov@" + (r.domains[0] || "example.ru"); r.pkind = "new"; } else r.mode = PREVIEW.mode;
    r.realMode = real;
  }
  const first = (ME.name || "").split(" ")[0];
  let dom = r.domains[0] || "";
  const open = r.mode === "open";
  let h = isPv ? '<div class="card"><div class="lbl" style="margin-top:0">Показать экран, когда регистрация…</div><div class="seg" id="pvm">' +
    [["open", "открыта"], ["req", "по заявкам"], ["off", "закрыта"], ["pend", "заявка ждёт"]].map(([k, t]) => '<button data-pm="' + k + '" class="' + (k === PREVIEW.mode ? "on" : "") + '">' + t + (k === r.realMode ? " •" : "") + "</button>").join("") +
    '</div><div class="muted" style="margin-top:8px">• — так сейчас настроено. Это просмотр: проверка адреса работает, а создать ящик или отправить заявку отсюда нельзя.</div></div>' : "";
  h += '<div class="hero rghero"><div class="rgic">' + ic("mail") + '</div><div class="a">' + (first ? "Здравствуйте, " + e(first) + "!" : "Добро пожаловать!") + '</div><div class="h">Почта ' + r.domains.map((d) => "@" + e(d)).join(", ") + " — ящик за минуту</div></div>";
  if (r.pend) {
    h += '<div class="card st-warn"><div class="status"><span class="ic">…</span><div><b>' + (r.pkind === "link" ? "Запрос на привязку отправлен" : "Заявка отправлена") + '</b><div class="muted">' + e(r.pend) + "</div></div></div>" +
      '<div class="muted" style="margin-top:10px">Администратор уже получил её. Как только одобрит — логин и пароль придут в бот MAX, а здесь откроется ваш ящик.</div><div class="btns"><button class="sec" id="rr">' + ic("refresh") + "Проверить</button></div></div>";
  } else if (r.mode === "off") {
    h += '<div class="card">' + empty("lock", "Ящики выдаются по приглашению", "Попросите у администратора ссылку-приглашение: по ней ящик создастся сразу, без ожидания.") + "</div>";
  } else {
    h += '<div class="card rgf"><div class="rsteps"><span class="on">1</span><i></i><span>2</span><i></i><span>3</span></div><h2>Новый почтовый ящик</h2>' +
      (r.domains.length > 1 ? '<div class="lbl">Домен</div><div class="seg" id="rd">' + r.domains.map((d, i) => '<button data-d="' + e(d) + '" class="' + (i ? "" : "on") + '">@' + e(d) + "</button>").join("") + "</div>" : "") +
      '<div class="lbl">Адрес</div><label class="rgin"><input id="rl" autocomplete="off" autocapitalize="off" autocorrect="off" spellcheck="false" maxlength="40" placeholder="ivan.petrov"><span class="rdom">@' + e(dom) + "</span></label>" +
      '<div class="rst" id="rst"></div><div class="chips" id="rsg"></div>' +
      '<div class="lbl">Как подписывать письма</div><input id="rn" maxlength="60" value="' + e(r.name || "") + '" placeholder="Имя и фамилия">' +
      '<div class="rgpv" id="rpv"></div>' + regAbout() +
      '<div class="rgnote">' + (open ? ic("zap") + "<span>Ящик создастся сразу — логин и пароль покажу здесь и пришлю в бот</span>" : ic("clock") + "<span>Заявку подтвердит администратор — ответ придёт в бот MAX</span>") + "</div>" +
      (r.quota ? '<div class="rgnote">' + ic("disk") + "<span>Размер ящика — " + r.quota + " ГБ</span></div>" : "") +
      '<div class="btns"><button class="big" id="rgo" disabled>' + (open ? ic("check") + "Создать ящик" : ic("send") + "Отправить заявку") + "</button></div></div>";
  }
  if (!r.pend) h += '<div class="card"><div class="li" id="rlk">' + '<span class="tic">' + ic("userp") + '</span><div class="t"><div class="a">У меня уже есть ящик</div><div class="muted">привязать его к MAX — подтвердит администратор</div></div>' + ic("chev", "chev") + "</div></div>";
  M.innerHTML = h;
  if (isPv) M.querySelectorAll("[data-pm]").forEach((b) => (b.onclick = () => { PREVIEW.mode = b.dataset.pm; hap("s"); vReg(); }));
  if ($("#rr")) $("#rr").onclick = async () => { if (isPv) return vReg(); ME = await call("me"); if (ME.role !== "none") boot(); else vReg(); };
  if ($("#rlk")) $("#rlk").onclick = regLink;
  const L = $("#rl");
  if (!L) return;
  const N = $("#rn"), st = $("#rst"), go2 = $("#rgo"), sg = $("#rsg");
  let ok = false, tm = 0, seq = 0;
  const pv = () => { const a = (L.value || "имя") + "@" + dom, nm = N.value.trim() || a; $("#rpv").innerHTML = '<span class="muted">Так увидят ваши письма:</span><div class="rgfrom">' + avatar(nm, a) + '<div style="min-width:0"><b>' + e(nm) + '</b><div class="muted">' + e(a) + "</div></div></div>"; };
  const steps = (n) => document.querySelectorAll(".rsteps span").forEach((x, i) => x.classList.toggle("on", i < n));
  const chk = () => {
    const v = L.value; ok = false; go2.disabled = true; pv();
    if (!v) { st.className = "rst"; st.textContent = ""; steps(1); return; }
    st.className = "rst wait"; st.textContent = "Проверяю…";
    clearTimeout(tm);
    const my = ++seq;
    tm = setTimeout(async () => {
      try {
        const c = await call("regcheck", Object.assign({ login: v, dom: dom }, PA));
        if (my !== seq) return;
        ok = c.ok; go2.disabled = !ok;
        st.className = "rst " + (ok ? "ok" : "bad"); st.innerHTML = ic(ok ? "check" : "x") + "<span></span>"; st.lastChild.textContent = ok ? c.addr + " свободен" : c.msg;
        steps(ok ? 2 : 1); if (ok) hap("s");
      } catch (x) { if (my === seq) { st.className = "rst bad"; st.textContent = x.message; } }
    }, 450);
  };
  const sugs = (list) => {
    sg.innerHTML = list.length ? '<span class="muted">Свободны:</span>' + list.map((x) => '<button class="chip" data-s="' + e(x) + '">' + e(x) + "</button>").join("") : "";
    sg.querySelectorAll("[data-s]").forEach((b) => (b.onclick = () => { L.value = b.dataset.s; hap("s"); chk(); }));
  };
  sugs(r.sug || []);
  L.addEventListener("input", () => { const c = L.value.toLowerCase().replace(/\s+/g, "").replace(/@.*$/, ""); if (c !== L.value) L.value = c; chk(); });
  N.addEventListener("input", pv);
  if ($("#rd")) $("#rd").querySelectorAll("[data-d]").forEach((b) => (b.onclick = async () => {
    dom = b.dataset.d; $(".rdom").textContent = "@" + dom; hap("s");
    $("#rd").querySelectorAll("[data-d]").forEach((x) => x.classList.toggle("on", x === b));
    chk();
    try { sugs((await call("regsug", Object.assign({ dom: dom }, PA))).sug); } catch (x) { sugs([]); }
  }));
  pv();
  regAboutBind(M);
  go2.onclick = async () => {
    if (!ok) return;
    go2.disabled = true;
    try {
      const res = await call("regdo", Object.assign({ login: L.value, dom: dom, name: N.value.trim() }, regAboutVal(M)));
      steps(3);
      if (res.st === "new") regDone(res, !!r.nc); else { toast("Заявка отправлена"); vReg(); }
    } catch (x) { fail(x); go2.disabled = false; chk(); }
  };
}
// «О себе» в форме регистрации: дата рождения и пол, необязательно
const regAbout = () => '<details class="rgab"><summary>' + ic("gift") + 'О себе — необязательно</summary><div class="muted">Дата рождения — бот поздравит вас в этот день. Видите вы и администратор.</div>' +
  '<div class="lbl">Дата рождения</div>' + bdayIn("rgb", "") + '<div class="lbl">Пол</div>' + sexSeg("", "rgs") + "</details>";
const regAboutBind = (M) => segPick(M, "#rgs", "data-sx");
const regAboutVal = (M) => { const b = M.querySelector("#rgb"); return b ? { bday: b.value, sex: segVal(M, "#rgs", "sx") } : {}; };
// Ящик создан: праздник, пароль один раз, дальше — настройка
function regDone(res, nc) {
  const M = $("#main");
  M.innerHTML = '<div class="card rgok"><div class="cft">' + Array.from({ length: 26 }, (_, i) => '<i style="left:' + ((i * 37) % 100) + "%;animation-delay:" + ((i % 7) * 0.09).toFixed(2) + "s;background:hsl(" + ((i * 47) % 360) + ',80%,60%)"></i>').join("") + "</div>" +
    '<div class="eic big">' + ic("check") + '</div><h2>Ящик готов!</h2><div class="big">' + e(res.addr) + "</div>" +
    '<div class="cp" data-c="' + e(res.addr) + '"><div style="min-width:0"><div class="k">Логин</div><div class="v mono">' + e(res.addr) + "</div></div>" + ic("copy") + "</div>" +
    '<div class="cp" data-c="' + e(res.password) + '"><div style="min-width:0"><div class="k">Пароль — показывается один раз</div><div class="v mono">' + e(res.password) + "</div></div>" + ic("copy") + "</div>" +
    '<div class="muted" style="margin:10px 2px 0">Логин и пароль также отправлены вам в бот MAX. Сохраните пароль в надёжном месте.' + (nc ? " С ним же входите в веб-почту." : "") + "</div>" +
    '<div class="btns"><button class="big" id="rgn">' + ic("chev") + "Перейти в ящик</button></div></div>";
  hap("n", "success");
  M.querySelectorAll("[data-c]").forEach((x) => (x.onclick = () => copyText(x.dataset.c, "Скопировано")));
  $("#rgn").onclick = async () => { try { ME = await call("me"); } catch (x) { return fail(x); } boot(); if (ME.box) setTimeout(() => go("setup"), 50); };
}
function regLink() {
  const m = sheet("<h3>" + ic("userp") + ' Привязать свой ящик</h3><p class="muted">Ящик на этом сервере, который у вас уже есть. Введите его пароль — так видно, что ящик ваш. Один ящик привязывается только к одному человеку.</p>' +
    '<div class="lbl">Адрес</div><input id="lka" type="email" autocapitalize="off" autocomplete="username" placeholder="ivan@' + e(ME.host.replace(/^mail\./, "")) + '"><div class="rst" id="lkst"></div>' +
    '<div class="lbl">Пароль от ящика</div><input id="lkp" type="password" autocomplete="current-password" placeholder="пароль"><div class="btns"><button class="big" id="lks" disabled>' + ic("ok") + "Привязать</button></div>" +
    '<div class="muted" style="margin-top:12px;text-align:center"><a href="#" id="lkr">Не помню пароль — попросить администратора</a></div>');
  const A = m.querySelector("#lka"), P = m.querySelector("#lkp"), B = m.querySelector("#lks"), st = m.querySelector("#lkst");
  let ok = false, seq = 0, tm = 0;
  const upd = () => { B.disabled = !(ok && P.value); };
  const chk = async () => {
    const v = A.value.trim().toLowerCase(), my = ++seq;
    ok = false; upd();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(v)) { st.className = "rst"; st.textContent = ""; return; }
    st.className = "rst wait"; st.textContent = "Проверяю…";
    try {
      const r = await call("reglinkchk", { addr: v });
      if (my !== seq) return;
      ok = r.ok; st.className = "rst " + (r.ok ? "ok" : "bad"); st.innerHTML = r.ok ? ic("check") + "Ящик найден — введите его пароль" : ic("x") + e(r.msg); upd();
    } catch (x) { if (my === seq) { st.className = "rst bad"; st.textContent = x.message; } }
  };
  A.oninput = () => { clearTimeout(tm); tm = setTimeout(chk, 450); };
  P.oninput = upd;
  P.onkeydown = (ev) => { if (ev.key === "Enter" && !B.disabled) B.click(); };
  B.onclick = async () => {
    B.disabled = true;
    try {
      const r = await call("reglink", { addr: A.value.trim(), pass: P.value });
      P.value = ""; m.close(); hap("n", "success"); toast("Ящик " + r.addr + " привязан");
      ME = await call("me"); boot(); if (ME.box) setTimeout(() => go("my"), 50);
    } catch (x) { P.value = ""; fail(x); upd(); P.focus(); }
  };
  m.querySelector("#lkr").onclick = async (ev) => {
    ev.preventDefault();
    if (!ok) return toast("Сначала введите адрес ящика", true);
    try { await call("reglink", { addr: A.value.trim() }); m.close(); toast("Запрос отправлен — ответ придёт в бот"); vReg(); } catch (x) { fail(x); }
  };
  setTimeout(() => A.focus(), 300);
}
// Администратор со своим ящиком видит почту как все, а панель сервера — по кнопке «Админка»
let MODE = sget(SS, "jsm_mode");
const admMode = () => ME && ME.role === "admin" && !PREVIEW && (!ME.box || MODE === "adm");
function ownTabs() {
  if (admMode()) return ["dash", "events", "boxes", "people", ME.box ? "mine" : "setup"];
  const tabs = ME.box ? ["my", "mail", "prof", "setup"] : ["setup"];
  if (ME.role === "admin") tabs.push("adm");
  return tabs;
}
function setMode(m) {
  MODE = m; sset(SS, "jsm_mode", m); hap("s");
  $("#ttl").textContent = admMode() ? "Панель сервера" : "JS Mail";
  const tabs = ownTabs();
  setTabs(tabs); hdrX(); fab(admMode());
  setBadge(ME.requests || 0); setUnread(UNREAD || ME.unread || 0);
  go(tabs[0]);
}
// Боковое меню на компьютере: логотип, разделы со счётчиками, кто вошёл и версия внизу
let SBC = sget(LS, "jsm_sbc") === "1";
document.body.classList.toggle("sbc", SBC);
function setTabs(tabs) {
  const nav = $("#tabs"), logo = ($("#hd .logo") || {}).src || "";
  const adm = admMode(), nm = (PREVIEW ? PREVIEW.name || PREVIEW.a : ME.name) || ME.box || "Администратор";
  nav.innerHTML = '<div class="sbh">' + (logo ? '<img alt="" src="' + logo + '">' : "") + '<div><b>JS Mail</b><span>' + e(ME.host || "") + "</span></div></div>" +
    '<div class="sbl">' + (adm ? "Сервер" : "Моя почта") + "</div>" +
    '<i class="tabind"></i>' + tabs.map((t) => '<button data-t="' + t + '"' + (["adm", "mine"].includes(t) ? ' class="sbx"' : "") + ' title="' + e(VIEWS[t][1]) + '"><b><svg viewBox="0 0 24 24" aria-hidden="true">' + ICO[t] + '</svg></b><span class="tn">' + VIEWS[t][1] + '</span><em class="tc" hidden></em></button>').join("") +
    '<div class="sbf"><div class="sbu">' + avatar(nm, PREVIEW ? PREVIEW.a : ME.box || "", PREVIEW ? "" : (ME.prof && ME.prof.photo) || ME.mph || "") + '<div><b>' + e(nm) + "</b><span>" + (ME.role === "admin" ? "Админ · " : "") + "v" + e(ME.version || "") + '</span></div></div><button class="sbt" id="sbt" title="Свернуть меню">' + ic("chev") + "<span>Свернуть</span></button></div>";
  nav.hidden = false;
  nav.querySelectorAll("button[data-t]").forEach((b) => (b.onclick = () => { const t = b.dataset.t; if (t === "adm") return setMode("adm"); if (t === "mine") return setMode(""); if (t === "mail") return mailsPage(); if (t !== TAB || document.querySelector(".page")) go(t); }));
  $("#sbt").onclick = () => { SBC = !SBC; sset(LS, "jsm_sbc", SBC ? "1" : ""); document.body.classList.toggle("sbc", SBC); setTimeout(() => posInd(true), 260); };
  for (const k in CNT) setCnt(k, CNT[k]);
  FIRST = tabs[0];
}
// Серые счётчики в боковом меню: ящиков, людей
const CNT = {};
function setCnt(t, n) {
  CNT[t] = n;
  const c = document.querySelector('.tabs button[data-t="' + t + '"] .tc'); if (!c) return;
  c.hidden = !n; c.textContent = n > 999 ? "999+" : String(n || "");
}
function previewStart(addr, name) {
  PREVIEW = { a: addr, name: name || "" };
  const pv = $("#pvb");
  pv.innerHTML = ic("eye") + "<span>Как видит <b>" + e(addr) + '</b></span><button id="pvx">Выйти</button>';
  pv.hidden = false;
  $("#pvx").onclick = previewStop;
  $("#ttl").textContent = "JS Mail";
  $("#sub").textContent = ME.host + (name ? " · " + name : "");
  setTabs(["my", "prof", "setup"]);
  fab(false);
  hap("n", "success");
  go("my");
  onboard(false);
}
// Экран регистрации глазами человека, у которого ещё нет ящика
function previewReg() {
  PREVIEW = { a: "", name: "", reg: true };
  const pv = $("#pvb");
  pv.innerHTML = ic("eye") + '<span>Как видит <b>новый пользователь</b></span><button id="pvx">Выйти</button>';
  pv.hidden = false;
  $("#pvx").onclick = previewStop;
  $("#ttl").textContent = "JS Mail";
  $("#sub").textContent = ME.host;
  $("#tabs").hidden = true;
  fab(false);
  hap("n", "success");
  scrollTo(0, 0);
  vReg();
}
function previewStop() {
  PREVIEW = null;
  $("#pvb").hidden = true;
  $("#tabs").hidden = false;
  $("#ttl").textContent = admMode() ? "Панель сервера" : "JS Mail";
  $("#sub").textContent = ME.host + (ME.name ? " · " + ME.name : "");
  hdrX();
  setTabs(ownTabs());
  setBadge(ME.requests || 0);
  fab(admMode());
  go(FIRST);
}
async function pickPreview() {
  let list;
  try { list = (await call("boxes")).boxes; } catch (x) { return fail(x); }
  if (!list.length) return toast("Ящиков пока нет", true);
  const m = sheet("<h3>" + ic("eye") + " Чьими глазами посмотреть?</h3><div class=\"list\">" + list.map((b) => '<div class="li" data-pa="' + e(b.a) + '" data-pn="' + e(b.user || b.name || "") + '">' + avatar(b.name, b.a) + '<div class="t"><div class="a">' + e(b.a) + '</div><div class="muted">' + e(b.user || b.name || "") + "</div></div>" + ic("chev", "chev") + "</div>").join("") + "</div>");
  m.querySelectorAll("[data-pa]").forEach((x) => (x.onclick = () => { m.close(); previewStart(x.dataset.pa, x.dataset.pn); }));
}
start();
})();
// Подсказки при наведении в стиле приложения вместо серых системных (только мышь)
(() => {
  if (!window.matchMedia || !matchMedia("(hover:hover) and (pointer:fine)").matches) return;
  let tip = null, cur = null, tmr = 0;
  const hide = () => { clearTimeout(tmr); cur = null; if (tip) tip.classList.remove("on"); };
  const show = (el) => {
    const t = el.dataset.tip;
    if (!t || !el.isConnected) return;
    if (!tip) { tip = document.createElement("div"); tip.className = "tipx"; tip.setAttribute("role", "tooltip"); document.body.appendChild(tip); }
    tip.textContent = t;
    tip.className = "tipx";
    const r = el.getBoundingClientRect(), side = !!el.closest("#tabs");
    tip.style.left = "0px"; tip.style.top = "0px";
    const w = tip.offsetWidth, h = tip.offsetHeight, vw = innerWidth, vh = innerHeight;
    let x, y, cls;
    if (side) { x = r.right + 10; y = r.top + r.height / 2 - h / 2; cls = "r"; }
    else { x = r.left + r.width / 2 - w / 2; y = r.bottom + 8; cls = "b"; if (y + h > vh - 6) { y = r.top - h - 8; cls = "t"; } }
    x = Math.max(6, Math.min(vw - w - 6, x)); y = Math.max(6, y);
    tip.style.left = x + "px"; tip.style.top = y + "px";
    tip.style.setProperty("--ax", Math.max(10, Math.min(w - 10, r.left + r.width / 2 - x)) + "px");
    tip.classList.add(cls, "on");
  };
  document.addEventListener("mouseover", (ev) => {
    const el = ev.target.closest && ev.target.closest("[title],[data-tip]");
    if (el === cur) return;
    hide();
    if (!el || el.closest("svg") && !el.matches("svg")) return;
    // Свежий title (его могли поменять в коде) — в data-tip, системная подсказка не появляется
    if (el.hasAttribute("title")) { const t = el.getAttribute("title"); el.removeAttribute("title"); if (t) el.dataset.tip = t; }
    // Вкладка в развёрнутой колонке и так подписана — подсказка не нужна
    if (el.closest("#tabs") && !document.body.classList.contains("sbc") && el.querySelector(".tn")) return;
    cur = el;
    tmr = setTimeout(() => show(el), 350);
  });
  document.addEventListener("mousedown", hide, true);
  window.addEventListener("scroll", hide, { passive: true, capture: true });
})();
