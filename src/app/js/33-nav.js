// ---------- Меню и переходы между вкладками, обновление данных
const VIEWS = { dash: ["📊", "Обзор", vDash], events: ["🕓", "События", vEvents], logins: ["🔐", "Входы", vLogins], boxes: ["📮", "Ящики", vBoxes], people: ["🙋", "Пользователи", vPeople], my: ["👤", "Мой ящик", vMy], prof: ["🙂", "Профиль", vProf], setup: ["📲", "Подключение", vSetup], adm: ["🛡", "Админка", null], mine: ["📮", "Моя почта", null], mail: ["📥", "Почта", null] };
for (const c of CFG) VIEWS[c[0]] = ["⚙", c[2], () => vCfg(c[0])];
VIEWS.c_more = ["⚙", "Настройки", vCfgMore];
VIEWS.r_stats = ["📈", "Статистика", vStats]; VIEWS.r_trace = ["🔎", "Где письмо?", vTrace]; VIEWS.r_audit = ["📜", "Журнал действий", vAudit];
VIEWS.dboxes = ["📮", "Ящики домена", vDboxes]; ICO.dboxes = ICO.boxes;
function posInd(quiet) {
  const nav = $("#tabs"), b = [...nav.querySelectorAll("button.on")].find((x) => x.offsetParent), i = nav.querySelector(".tabind");
  if (!b || !i) return;
  if (quiet) i.style.transition = "none";
  i.style.width = b.offsetWidth + "px"; i.style.height = b.offsetHeight + "px"; i.style.transform = "translate(" + b.offsetLeft + "px," + b.offsetTop + "px)";
  if (quiet) { void i.offsetWidth; i.style.transition = ""; }
}
window.addEventListener("resize", () => { sbFolders(); sbApply(); if (TAB) markTab(markTab.t || TAB, true); else posInd(true); document.body.classList.toggle("split", roomy() && !!document.querySelector(".page:not(.cwin)")); });
// Подсветка пункта меню; «Почта» — страница поверх вкладки, после неё подсветка возвращается
function markTab(t, quiet) {
  markTab.t = t;
  // В «Профиле» шапка показывает ящик входа: профиль — его, а не выбранного в «Моём ящике»
  if (!!hdrAcc.p !== (t === "prof")) { hdrAcc.p = t === "prof"; hdrAcc(); }
  const bs = [...document.querySelectorAll(".tabs button[data-t]")];
  bs.forEach((b) => b.classList.toggle("on", b.dataset.t === t));
  // Раздел настроек на телефоне подсвечивает вкладку «Ещё», на компьютере — свой пункт
  if (/^(c_|r_|events$|logins$)/.test(t)) { const m = bs.find((b) => b.dataset.t === "c_more"); if (m) m.classList.toggle("on", t === "c_more" || !bs.some((b) => b.dataset.t === t && b.offsetParent)); }
  posInd(quiet);
}
async function go(t) {
  const order = [...document.querySelectorAll(".tabs button[data-t]")].map((b) => b.dataset.t);
  const dir = order.indexOf(t) >= order.indexOf(TAB) ? "sr" : "sl";
  const first = !TAB;
  TAB = t;
  SHBOX = "";
  // Кольца и полосы «набегают» только при первом открытии раздела
  $("#main").classList.toggle("calm", !!go.seen[t]); clearTimeout(go.ct); go.ct = setTimeout(() => { if (TAB === t) { go.seen[t] = 1; $("#main").classList.add("calm"); } }, 3500);
  // Номер перехода: ответ старой вкладки, пришедший позже, не должен затереть новую
  const n = go.n = (go.n || 0) + 1;
  document.body.classList.remove("tdn", "fbon");
  while (BACK.length) BACK[BACK.length - 1]();
  syncBack();
  markTab(t, first);
  $("#lt").textContent = $("#ht").textContent = VIEWS[t][1];
  admHead(t);
  const mn = $("#main"); mn.dataset.v = t; mn.classList.remove("anim", "soft", "sr", "sl"); void mn.offsetWidth; if (!go.still) mn.classList.add("anim", dir);
  clearTimeout(go.at); go.at = setTimeout(() => mn.classList.remove("anim"), 900);
  const swap = () => { mn.innerHTML = (SKEL[t] || (/^c_/.test(t) ? SKEL.cfg : /^r_/.test(t) ? SKEL.rep : SKEL.setup))(); };
  let vt = null;
  if (!first && wide() && document.startViewTransition && !RMO()) { try { vt = document.startViewTransition(swap); vt.ready.catch(() => {}); vt.finished.catch(() => {}); } catch (x) { swap(); } } else swap();
  // Данные рисуются после смены: иначе запоздавший скелет затёр бы готовую вкладку
  if (vt) { await vt.updateCallbackDone.catch(() => swap()); if (go.n !== n) return; }
  window.scrollTo(0, 0);
  try {
    await VIEWS[t][2]();
    if (go.n !== n) { if (go.ok === go.n) go(TAB); return; }
    go.ok = n;
    if (TAB === t && !go.still) { mn.classList.remove("anim"); void mn.offsetWidth; mn.classList.add("anim", "soft"); clearTimeout(go.at); go.at = setTimeout(() => mn.classList.remove("anim", "soft", "sr", "sl"), 900); }
    if (TAB === t && t !== "setup" && "ontouchstart" in window && !wide()) $("#main").insertAdjacentHTML("beforeend", '<div class="upd" role="button" tabindex="0" aria-label="Обновить"><span class="ui">' + ic("refresh") + '</span><div><b>Обновлено в ' + hhmm(new Date()) + "</b></div></div>");
  } catch (x) { if (go.n !== n) return; go.ok = n; $("#main").innerHTML = x.message === "auth" ? errBox("Откройте панель из бота в MAX ещё раз — кнопка «📊 Панель».", true) : errBox(x.message); if ($("#rt")) $("#rt").onclick = () => go(t); }
}
go.seen = {};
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
  if (LC && !INMAX()) { unsplash(); await prefsP; return vLc(); }
  if (!SID && !TOKEN && !INMAX()) { unsplash(); await prefsP; return vLogin(); }
  const slow = setTimeout(() => { unsplash(); $("#main").innerHTML = '<div class="center">Сервер отвечает дольше обычного…</div>'; }, 8000);
  // Что нужно первому экрану — одним запросом; с прошлого раза — показываем сразу, свежее следом
  const bc = BC.get(), bme = bc && bc.d[preKey("me")];
  // «Мой ящик» — для ящика, выбранного на этом устройстве (иначе ответы не подойдут и всё запросится заново) и с лентой ящиков
  const ax0 = (() => { try { const b = bme && bme.box, v = b ? String(sget(LS, "jsm_myacc:" + String(b).toLowerCase()) || "") : "", i = v.indexOf("\n"), a = i > 0 ? v.slice(0, i) : ""; return a && a !== "-" ? { acc: a } : undefined; } catch (x) { return undefined; } })();
  const bl = (t) => (t === "dash" ? [["me"], ["dash"], ["adm_health"], ["adm_events"]] : t && t !== "my" ? [["me"]] : [["me"], ["my", ax0], ["my_more", ax0], ["myfolders", ax0], ["myboxes"]]);
  if (bme && !START) {
    clearTimeout(slow); unsplash();
    ME = bme;
    const list = bl(bc.tab), fr = preMulti(list, true);
    Object.keys(bc.d).forEach((k) => { if (!k.startsWith("me ")) PRE.set(k, { t: Date.now() + 15000, p: Promise.resolve(bc.d[k]), old: 1 }); });
    // Сохранённая страница встаёт на место сразу, без «въезда» карточек
    go.still = true; $("#main").classList.add("still");
    try { await boot(prefsP); } finally { go.still = false; $("#main").classList.remove("still"); }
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
  setWint(ME.wint);
  if (mustPass()) return;
  if (ME.prof && ME.prof.dn) ME.name = ME.prof.dn;
  const old = bc.d[preKey("me")] || {};
  if (ME.role !== old.role || ME.box !== old.box || ME.web !== old.web) { location.reload(); return; }
  $("#sub").textContent = domsTxt(ME.mdoms) || ME.host || "";
  setBadge(ME.requests || 0); setMeUnread(ME.unread || 0); hdrX();
  const same = list.every((x, i) => i === 0 || (rs[i].status === "fulfilled" && JSON.stringify(rs[i].value) === JSON.stringify(bc.d[preKey(x[0], x[1])])));
  if (same || go.n !== n0 || document.querySelector(".modal, .page") || (document.activeElement && /INPUT|TEXTAREA|SELECT/.test(document.activeElement.tagName))) return;
  list.forEach((x, i) => { if (i && rs[i].status === "fulfilled") PRE.set(preKey(x[0], x[1]), { t: Date.now() + 15000, p: Promise.resolve(rs[i].value) }); });
  MYB.p = null;
  // «Обзор» обновляется на месте, без заглушки
  if (TAB === "dash") return vDash().catch(fail);
  const y = window.scrollY;
  // «Мой ящик» — тоже на месте: все ответы уже здесь, замена проходит между кадрами
  if (TAB === "my" && rs.every((x) => x.status === "fulfilled")) {
    const mn = $("#main"), lc = $("#mylc"); mn.classList.add("still"); vMy.lc = lc && lc.firstChild ? lc : null;
    try { await vMy(); } catch (x) { fail(x); } finally { vMy.lc = null; mn.classList.remove("still"); }
    window.scrollTo(0, y); return;
  }
  await go(TAB);
  window.scrollTo(0, y);
}
// Письма «Входящих» заранее, пока человек смотрит «Мой ящик»: список откроется сразу
function preMails(f) {
  if (PREVIEW || !ME || !ME.box || !f || !f.folders) return;
  const ib = (f.folders.find((x) => x.role === "inbox") || {}).id, acc = SHBOX, ax = acc ? { acc } : {}, a = Object.assign({}, ax, { pos: 0, box: ib });
  if (!ib || preHas(preKey("mymails", a))) return;
  setTimeout(() => {
    // Ящик успели переключить — эти письма уже не для него
    if (preHas(preKey("mymails", a)) || document.hidden || SHBOX !== acc) return;
    prePut("myfolders", ax, Promise.resolve(f), 60000);
    prePut("mymails", a, call0("mymails", a).then((r) => { BC.put("mymails", a, r); return r; }), 60000);
  }, 1200);
}
// Ленты, которые листаются вбок (вкладки, фильтры, ящики, действия): затухание у того края, где есть ещё что листать
const HSF = ".seg,.selo,.ptabs,.myaccs,.accb,.rgsteps,.cmp .edt";
function hsfUpd(el) {
  const l = el.scrollLeft > 2, r = el.scrollLeft + el.clientWidth < el.scrollWidth - 2;
  el.classList.toggle("hsl", l); el.classList.toggle("hsr", r);
}
// Выбранная кнопка видна целиком, вместе с отступом под затухание
function hsfOn(el, smooth) {
  const on = el.querySelector(":scope > .on"); if (!on || el.scrollWidth <= el.clientWidth + 2) return;
  const a = on.getBoundingClientRect(), b = el.getBoundingClientRect(), r = a.right - b.right + 44, l = a.left - b.left - 44, d = r > 0 ? r : l < 0 ? l : 0;
  if (d) el.scrollBy({ left: d, behavior: smooth && !RMO() ? "smooth" : "instant" });
}
document.addEventListener("click", (ev) => { const el = ev.target.closest && ev.target.closest(HSF); if (el) requestAnimationFrame(() => { if (el.isConnected) hsfOn(el, true); }); });
function hsfScan() {
  document.querySelectorAll(HSF).forEach((el) => {
    if (!el.dataset.hsf) { el.dataset.hsf = "1"; el.addEventListener("scroll", () => hsfUpd(el), { passive: true });
      // Выбранная кнопка — сразу на виду, а не за краем
      hsfOn(el); }
    hsfUpd(el);
  });
}
(() => {
  let t = 0;
  const q = () => { if (!t) t = requestAnimationFrame(() => { t = 0; hsfScan(); }); };
  try { new MutationObserver(q).observe(document.body, { childList: true, subtree: true, attributes: true, attributeFilter: ["hidden", "open"] }); } catch (x) { /* старый браузер — без затухания */ }
  window.addEventListener("resize", q);
})();
