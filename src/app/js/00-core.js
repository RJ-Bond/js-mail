// Свой код — в своей области: скрипт MAX объявляет глобальные e, d, f
window.JSMRUN(() => {
"use strict";
const W = window.WebApp || null;
const $ = (s) => document.querySelector(s);
const e = (s) => String(s == null ? "" : s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
// Ошибка скрипта — на экран, а не вечная «Загрузка…»
// Без встроенных обработчиков (CSP без 'unsafe-inline'): кнопка «Повторить» и картинки, которых нет
document.addEventListener("click", (ev) => { if (ev.target.closest && ev.target.closest("[data-reload]")) location.reload(); });
document.addEventListener("error", (ev) => { const t = ev.target; if (t && t.tagName === "IMG" && t.hasAttribute("data-hide")) t.parentNode.classList.add("none"); }, true);
window.addEventListener("error", (ev) => { unsplash(); const m = $("#main"); if (m && /Загрузка/.test(m.textContent)) m.innerHTML = '<div class="card center">Ошибка в панели: ' + e(ev.message) + '<div class="btns" style="justify-content:center"><button data-reload>Повторить</button></div></div>'; });
function unsplash() { const s = $("#splash"); if (!s) return; s.classList.add("out"); setTimeout(() => s.remove(), 400); }
const wide = () => !!(window.matchMedia && window.matchMedia("(min-width: 900px)").matches);
// Хватает ли места показать страницу справа рядом с разделом; если нет — она ложится поверх
const roomy = () => !!(window.matchMedia && window.matchMedia("(min-width: 1600px)").matches);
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
// Вход с сайта (не MAX): старый токен «w.…» или метка cookie «c.…»
function WSID() { return !!SID && (SID.startsWith("w.") || SID.startsWith("c.")); }
if (location.hash) try { history.replaceState(null, "", location.pathname); } catch (x) { /* внутри MAX */ }

// Просмотр «как пользователь»: администратор видит экраны пользователя, но ничего не меняет
let PREVIEW = null;
const PV_RO = ["myquotareq", "mypass", "myapp", "myfwd", "myvac", "mywatch", "mysig", "profile", "mymail", "mymails", "mymailact", "myclean", "myappdel", "mynotme", "myask", "mychat", "myonb", "mywprefs", "myqr", "regdo", "reglink", "reglinkchk", "mysend", "myatt", "myfolder", "mylogoutall", "mywebkill", "mywebout", "mywelcome", "mycontacts", "mysched", "myschedx", "myimport", "myprofset", "myphoto", "myname", "myrec", "mydraft", "myrules", "myrule", "mybulk", "mysnooze", "myfpref", "mybook", "mysubs", "myspace", "mypush", "mybig"];
const myBox = () => (PREVIEW ? PREVIEW.a : ME.box);
// Готовые ответы: общий стартовый запрос, предзагрузка, последние данные с прошлого раза
const PRE = new Map();
const preKey = (a, x) => a + " " + JSON.stringify(x || {});
const preHas = (k) => !!(PRE.get(k) && !PRE.get(k).old && Date.now() < PRE.get(k).t);
function prePut(a, x, p, ttl) { const k = preKey(a, x); PRE.set(k, { t: Date.now() + (ttl || 30000), p }); p.catch(() => { if (PRE.get(k) && PRE.get(k).p === p) PRE.delete(k); }); }
// Правки писем (удалили, прочитали, перенесли, пометили): готовые ответы про ящик — главная, папки, лента ящиков — устарели.
// Без этого «Мой ящик» ещё полминуты показывал удалённые письма и прежние счётчики из предзагрузки и сохранённого с прошлого раза
const MAIL_MUT = ["mymailact", "mybulk", "myfolder", "mysend", "mydraft", "myclean"];
const MAIL_VIEWS = ["my", "my_more", "myfolders", "myboxes", "mymails", "latt"];
function mailDirty() {
  mailDirty.n = (mailDirty.n || 0) + 1;
  document.dispatchEvent(new Event("jsm:mail"));
  try {
    [...PRE.keys()].forEach((k) => { if (MAIL_VIEWS.some((a) => k.startsWith(a + " "))) PRE.delete(k); });
    const o = BC.get();
    if (o && o.d) {
      Object.keys(o.d).forEach((k) => { if (MAIL_VIEWS.some((a) => k.startsWith(a + " "))) delete o.d[k]; });
      sset(BC.st(), "jsm_boot", JSON.stringify(o));
    }
    if (typeof MYB !== "undefined") MYB.p = null;
  } catch (x) { /* не важно: в худшем случае старое покажется ещё на секунды */ }
}
// Несколько читающих запросов одним; старый сервер без «multi» — каждый отдельно, как обычно
function preMulti(list, quiet) {
  const ds = list.map((x) => { let ok, no; const p = new Promise((a, b) => { ok = a; no = b; }); if (!quiet) prePut(x[0], x[1], p); else p.catch(() => {}); return { ok, no, p }; });
  const had = list.map((x) => BC.of(x[0], x[1]));
  call0("multi", { list: list.map((x, i) => Object.assign({ action: x[0], args: x[1] || {} }, BC.keep.includes(x[0]) ? { _h: (had[i] && had[i]._h) || "" } : {})) }).then((r) => {
    ds.forEach((d, i) => { let o = (r.res || [])[i]; if (o && o._s) o = had[i]; if (o && !o.error) d.ok(o); else d.no(new Error((o && o.error) || "нет ответа")); });
  }).catch((x) => ds.forEach((d) => d.no(x)));
  return ds.map((d) => d.p.then((o) => { BC.put(list[ds.indexOf(d)][0], list[ds.indexOf(d)][1], o); return o; }));
}
// Последние «Мой ящик», папки и первая страница писем: показываем сразу, свежие — следом.
// Запомненный вход и MAX — до 2 суток на устройстве, иначе только до закрытия вкладки
const BC = {
  st: () => (INMAX() || sget(LS, "jsm_wsid") ? LS : SS),
  who: () => { try { return WSID() ? "s:" + SID.slice(0, 24) : W && W.initDataUnsafe && W.initDataUnsafe.user ? "u:" + W.initDataUnsafe.user.id : ""; } catch (x) { return ""; } },
  keep: ["me", "my", "my_more", "myfolders", "mymails", "dash", "adm_health", "adm_events", "myboxes", "myshared", "accnt", "schn", "latt"],
  // Сохранённый ответ (или null)
  of(a, x) { const o = PREVIEW ? null : BC.get(); return (o && o.d[preKey(a, x)]) || null; },
  // Письмо открыли — в сохранённых списках оно больше не новое
  seen(id) {
    const o = BC.get(); let ch = false; if (!o) return;
    Object.keys(o.d).filter((k) => k.startsWith("mymails ")).forEach((k) => (o.d[k].list || []).forEach((x) => { if (x.id === id && !x.seen) { x.seen = true; ch = true; delete o.d[k]._h; } }));
    if (ch) sset(BC.st(), "jsm_boot", JSON.stringify(o));
  },
  get() { try { const o = JSON.parse(sget(BC.st(), "jsm_boot") || "null"); return o && o.w && o.w === BC.who() && Date.now() - o.at < 172800000 ? o : null; } catch (x) { return null; } },
  put(a, x, r) {
    if (PREVIEW || !BC.keep.includes(a) || (x && x.pos) || (a === "mymails" && x && (x.q || x.f))) return;
    const w = BC.who(); if (!w) return;
    let o = BC.get() || { w, d: {} };
    o.w = w; o.at = Date.now(); delete o.d[preKey(a, x)]; o.d[preKey(a, x)] = r;
    // Первые страницы писем — четырёх последних папок; не помещаются — только последней
    const ml = Object.keys(o.d).filter((k) => k.startsWith("mymails "));
    ml.slice(0, -4).forEach((k) => delete o.d[k]);
    try { let t = JSON.stringify(o); if (t.length >= 400000) { ml.slice(0, -1).forEach((k) => delete o.d[k]); t = JSON.stringify(o); } if (t.length < 400000) sset(BC.st(), "jsm_boot", t); } catch (y) { /* место кончилось */ }
  },
  clear() { sset(LS, "jsm_boot", ""); sset(SS, "jsm_boot", ""); OFF.clear(); },
};
// Чтение без сети: последние ответы «Моего ящика», папок, первых страниц писем и 80 открытых писем —
// в IndexedDB этого устройства. Только при запомненном входе и в MAX (как BC); выход стирает всё.
// Нет связи с сервером — показываем сохранённое с пометкой, когда оно получено.
const OFF = {
  acts: ["me", "my", "my_more", "myfolders", "mymails", "mymail"],
  db: null,
  open() {
    if (OFF.db) return OFF.db;
    OFF.db = new Promise((ok, no) => {
      if (!window.indexedDB) return no(new Error("нет IndexedDB"));
      const r = indexedDB.open("jsm-off", 1);
      r.onupgradeneeded = () => r.result.createObjectStore("kv");
      r.onsuccess = () => ok(r.result); r.onerror = () => no(r.error);
    });
    OFF.db.catch(() => { OFF.db = null; });
    return OFF.db;
  },
  ok: (a, x) => !PREVIEW && OFF.acts.includes(a) && !(x && (x.q || x.f || x.pos)) && BC.st() === LS && !!BC.who(),
  key: (a, x) => BC.who() + " " + preKey(a, x),
  async put(a, x, r) {
    if (!OFF.ok(a, x) || !r || r.off) return;
    try {
      const db = await OFF.open(), st = db.transaction("kv", "readwrite").objectStore("kv");
      st.put({ r, at: Date.now(), a }, OFF.key(a, x));
      OFF.n = (OFF.n || 0) + 1;
      if (a === "mymail" && OFF.n % 10 === 0) OFF.trim(db);
    } catch (y) { /* место кончилось или приватный режим */ }
  },
  async get(a, x) {
    if (!OFF.ok(a, x)) return null;
    try {
      const db = await OFF.open();
      return await new Promise((ok) => { const q = db.transaction("kv").objectStore("kv").get(OFF.key(a, x)); q.onsuccess = () => ok(q.result || null); q.onerror = () => ok(null); });
    } catch (y) { return null; }
  },
  // Писем — не больше 80, самые старые уходят
  trim(db) {
    const L = [], st = db.transaction("kv", "readwrite").objectStore("kv");
    st.openCursor().onsuccess = (ev) => {
      const c = ev.target.result;
      if (c) { if (c.value.a === "mymail") L.push([c.value.at, c.key]); c.continue(); return; }
      L.sort((p, q) => q[0] - p[0]).slice(80).forEach((z) => st.delete(z[1]));
    };
  },
  clear() { OFF.db = null; try { indexedDB.deleteDatabase("jsm-off"); } catch (y) { /* нет IndexedDB */ } },
  // Полоса «Нет сети» вверху: когда сохранено; связь вернулась — пропадает
  note(at) {
    let b = document.getElementById("offb");
    if (!b) { b = document.createElement("div"); b.id = "offb"; b.className = "offb"; b.setAttribute("role", "status"); document.body.appendChild(b); }
    const d = new Date(at);
    b.textContent = "Нет связи с сервером — показано сохранённое на этом устройстве" + (isNaN(d) ? "" : " (" + String(d.getHours()).padStart(2, "0") + ":" + String(d.getMinutes()).padStart(2, "0") + ", " + d.getDate() + "." + String(d.getMonth() + 1).padStart(2, "0") + ")");
    b.hidden = false;
  },
};
window.addEventListener("online", () => { const b = document.getElementById("offb"); if (b) b.hidden = true; });
async function call(action, args) {
  // Открыт другой ящик: он — часть запроса и ключа кэша, чтобы письма ящиков не смешались
  if (SHBOX && SHBA.includes(action) && !(args || {}).acc) args = Object.assign({ acc: SHBOX }, args || {});
  if (!PREVIEW) {
    const k = preKey(action, args), h = PRE.get(k);
    if (h) { PRE.delete(k); if (Date.now() < h.t) return h.p.catch(() => call(action, args)); }
  }
  if (PREVIEW && PV_RO.includes(action)) throw new Error(["mymail", "mymails", "mymailact"].includes(action) ? "Это просмотр: письма пользователя не открываются — это его переписка" : "Это просмотр — здесь кнопки только показывают, как всё устроено у пользователя");
  const bs = busyOn(action, args || {});
  try { const r = await call0(action, args); if (MAIL_MUT.includes(action)) mailDirty(); BC.put(action, args, r); OFF.put(action, args, r); const b = document.getElementById("offb"); if (b && !b.hidden) b.hidden = true; return r; }
  catch (x) {
    // Опасное действие: сервер просит код из приложения — спрашиваем и повторяем запрос с ним
    if (x && x.code2) {
      busyOff(bs); const c = await askCode(x.bad);
      if (c === null) throw new Error("Отменено: действие не подтверждено");
      return call(action, Object.assign({}, args, { code2: c }));
    }
    // Без сети — сохранённое на устройстве
    if (x && x.message === "Нет связи с сервером") { const o = await OFF.get(action, args); if (o) { OFF.note(o.at); return Object.assign({}, o.r, { off: o.at }); } }
    throw x;
  } finally { busyOff(bs); }
}
// Запрос, который уйдёт даже при закрытии страницы (письмо, ещё не отправленное из-за «Отменить»)
function beacon(action, args) {
  const q = { action, args: args || {} };
  if (SID) q.sid = SID; else if (W && W.initData) q.initData = W.initData;
  try { return !!(navigator.sendBeacon && navigator.sendBeacon(API, new Blob([JSON.stringify(q)], { type: "application/json" }))); } catch (x) { return false; }
}
// Открытый в «Почте» общий ящик (info@, sales@): действия с письмами идут в него
let SHBOX = "";
const SHBA = ["mymails", "mymatts", "mymail", "mymailact", "mybulk", "myfolders", "myfolder", "myatt"];
async function call0(action, args) {
  const q = { action, args: SHBOX && SHBA.includes(action) && !(args || {}).acc ? Object.assign({ acc: SHBOX }, args || {}) : args || {} };
  // Прошлый ответ ещё на устройстве — шлём его отпечаток: не изменился — сервер так и скажет, не передавая всё заново
  const had = PREVIEW ? null : action === "mymail" ? await Promise.race([OFF.get(action, args).then((x) => x && x.r), new Promise((k) => setTimeout(k, 80))]) : BC.keep.includes(action) ? BC.of(action, args) : null;
  if (!PREVIEW && (action === "mymail" || BC.keep.includes(action))) q._h = (had && had._h) || "";
  if (SID) q.sid = SID; else if (W && W.initData) q.initData = W.initData; else if (TOKEN) { q.token = TOKEN; TOKEN = ""; }
  let r, o;
  const ac = typeof AbortController === "function" ? new AbortController() : null;
  const tm = setTimeout(() => { if (ac) ac.abort(); }, 70000);
  try { r = await fetch(API, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(q), signal: ac ? ac.signal : undefined }); o = await r.json(); }
  catch (x) { throw new Error(x && x.name === "AbortError" ? "Сервер не ответил за минуту. На сервере: sudo js-mail web status" : "Нет связи с сервером"); }
  finally { clearTimeout(tm); }
  if (r.status === 401) {
    BC.clear();
    if (WSID()) sset(LS, "jsm_wsid", "");
    if (SID) { SID = ""; sset(SS, "jsm_sid", ""); if (W && W.initData) return call(action, args); }
    throw new Error("auth");
  }
  // Вход сайта: сервер держит его в cookie (HttpOnly), здесь — только метка «c.…»; «Не запоминать» — метка лишь в сессии
  if (o.sid && o.sid !== SID) { const rem = !!sget(LS, "jsm_wsid"); SID = o.sid; sset(SS, "jsm_sid", SID); if (WSID() && rem) sset(LS, "jsm_wsid", SID); }
  if (o.error) throw Object.assign(new Error(o.error), { code2: o.code2, bad: o.bad });
  if (o._s && had) return had;
  return o;
}
