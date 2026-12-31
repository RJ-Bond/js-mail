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
  if (lt) { const k = Math.min(Math.max(y, 0), 64) / 64; lt.style.transform = "scale(" + (1 - k * 0.2).toFixed(3) + ")"; lt.style.opacity = (1 - k * 0.9).toFixed(2); lt.style.visibility = k === 1 ? "hidden" : ""; }
  if (y > LASTY + 8 && y > 60) document.body.classList.add("tdn");
  else if (y < LASTY - 8 || y < 40) document.body.classList.remove("tdn");
  if (Math.abs(y - LASTY) > 8) LASTY = y;
}, { passive: true });
function onBack() { if (BACK.length) BACK[BACK.length - 1](); else if (TAB !== FIRST) go(FIRST); }
try { if (W && W.BackButton) W.BackButton.onClick(onBack); } catch (x) { /* старый MAX */ }
document.addEventListener("keydown", (ev) => { if (ev.key === "Escape" && BACK.length) BACK[BACK.length - 1](); });
// Нажатие любой кнопки — лёгкий отклик; внешние ссылки — во внешнем браузере
document.addEventListener("click", (ev) => {
  const b = ev.target.closest("button"); if (b && !b.disabled) hap("i", "light");
  const a = ev.target.closest('a[target="_blank"]');
  if (a && INMAX() && W.openLink) { ev.preventDefault(); try { W.openLink(a.href); } catch (x) { location.href = a.href; } }
}, true);
function toast(t, bad, undo, uo) {
  uo = uo || {};
  hap("n", bad ? "error" : "success");
  document.querySelectorAll(".toast").forEach((x) => x.remove());
  const d = document.createElement("div"); d.className = "toast" + (bad ? " bad" : "") + (undo ? " hasu" : "");
  d.innerHTML = '<span class="tic2">' + ic(bad ? "x" : "check") + "</span><span></span>" + (undo ? '<button class="tu">' + e(uo.t || "Отменить") + "</button>" : "");
  d.children[1].textContent = t;
  document.body.appendChild(d);
  const out = () => { d.classList.add("out"); setTimeout(() => d.remove(), 250); };
  const tm = setTimeout(out, undo ? uo.ms || 5000 : 2600);
  if (undo) d.querySelector(".tu").onclick = async () => {
    clearTimeout(tm); out();
    try { const r = await undo(); hap("s"); toast(typeof r === "string" ? r : "Отменено"); } catch (x) { fail(x); }
  };
}
const fail = (x) => toast(x && x.message ? x.message : String(x), true);
function sheet(html) {
  const m = document.createElement("div"); m.className = "modal";
  // Компьютер: крестик в углу, а нижняя «Закрыть» скрыта (на телефоне — наоборот: окно снизу, кнопка под пальцем)
  m.innerHTML = '<div class="sheet"><button type="button" class="shx" data-close aria-label="Закрыть" title="Закрыть">' + ic("x") + "</button>" + html + '<div class="btns shcl"><button class="sec" data-close>Закрыть</button></div></div>';
  const close = () => { m.remove(); const i = BACK.indexOf(close); if (i >= 0) BACK.splice(i, 1); syncBack(); if (m.onclose) m.onclose(); };
  m.close = close;
  m.addEventListener("click", (ev) => { if (ev.target === m || ev.target.closest("[data-close]")) close(); });
  document.body.appendChild(m); BACK.push(close); syncBack();
  sheetSwipe(m, close);
  return m;
}
// Меню действий. Телефон — обычный лист снизу; компьютер — небольшое меню у курсора (правая кнопка) или под кнопкой,
// которой его открыли: без затемнения, со стрелками и клавишами. Клавиши пунктов — в MKEY, ставит их mItem
let LASTP = null;
["pointerdown", "contextmenu", "click"].forEach((t) => document.addEventListener(t, (ev) => {
  const b = t !== "contextmenu" && ev.button !== 2 && ev.target.closest ? ev.target.closest("button, [role=button], .tg, .li") : null;
  LASTP = { x: ev.clientX, y: ev.clientY, el: b };
}, true));
// Пункт меню → [физическая клавиша, подпись]: по коду, поэтому работает и в русской раскладке
const MKEY = { open: ["Enter", "Enter"], read: ["KeyU", "U"], unread: ["KeyU", "U"], move: ["KeyV", "V"], flag: ["KeyS", "S"], unflag: ["KeyS", "S"], pick: ["KeyX", "X"], snooze: ["KeyH", "H"], spam: ["Shift+Digit1", "!"], del: ["Delete", "Del"], re: ["KeyR", "R"], print: ["Ctrl+KeyP", "Ctrl P"] };
const evKey = (ev) => (ev.ctrlKey || ev.metaKey ? "Ctrl+" : "") + (ev.shiftKey ? "Shift+" : "") + (ev.code === "NumpadEnter" ? "Enter" : ev.code);
const mItem = (at, v, icn, t, key, cls) => { const k = MKEY[key]; return "<button data-" + at + '="' + v + '"' + (cls ? ' class="' + cls + '"' : "") + (k ? ' data-k="' + k[0] + '"' : "") + ">" + ic(icn) + "<span>" + t + "</span>" + (k ? "<kbd>" + k[1] + "</kbd>" : "") + "</button>"; };
function menuSheet(html) {
  const at = LASTP, m = sheet(html);
  if (!wide()) return m;
  const s = m.querySelector(".sheet"), was = document.activeElement;
  m.classList.add("pop"); s.setAttribute("role", "menu"); s.tabIndex = -1;
  const place = () => {
    const w = s.offsetWidth, h = s.offsetHeight, W = document.documentElement.clientWidth, H = window.innerHeight, g = 8;
    const r = at && at.el && at.el.isConnected ? at.el.getBoundingClientRect() : null;
    let x, y;
    if (r && r.width) { x = r.left + w > W - g ? r.right - w : r.left; y = r.bottom + 6 + h > H - g && r.top - 6 - h > g ? r.top - 6 - h : r.bottom + 6; }
    else if (at && (at.x || at.y)) { x = at.x + w > W - g ? at.x - w : at.x; y = at.y + h <= H - g ? at.y : at.y - h >= g ? at.y - h : H - h - g; }
    else { x = (W - w) / 2; y = (H - h) / 2; }
    s.style.left = Math.max(g, Math.min(W - w - g, x)) + "px"; s.style.top = Math.max(g, Math.min(H - h - g, y)) + "px";
  };
  place();
  const ro = new ResizeObserver(place); ro.observe(s);
  m.addEventListener("contextmenu", (ev) => { ev.preventDefault(); if (ev.target === m) m.close(); });
  const kd = (ev) => {
    if ([...document.querySelectorAll(".modal")].pop() !== m) return;
    const L = [...s.querySelectorAll(".mmenu button:not(:disabled)")], i = L.indexOf(document.activeElement), k = evKey(ev);
    const go = k === "ArrowDown" ? (i + 1) % L.length : k === "ArrowUp" ? (i <= 0 ? L.length : i) - 1 : k === "Home" ? 0 : k === "End" ? L.length - 1 : -1;
    if (go >= 0 && L[go]) { ev.preventDefault(); L[go].focus(); return; }
    if (k === "Tab" || k === "Shift+Tab") { ev.preventDefault(); m.close(); return; }
    if (i >= 0 && (k === "Enter" || k === "Space")) return;
    const b = L.find((y) => y.dataset.k === k);
    if (b) { ev.preventDefault(); ev.stopPropagation(); b.click(); }
  };
  document.addEventListener("keydown", kd, true);
  m.onclose = () => { document.removeEventListener("keydown", kd, true); ro.disconnect(); if (was && was.isConnected && was !== document.body) was.focus({ preventScroll: true }); if (m.after) m.after(); };
  s.focus({ preventScroll: true });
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
// Удаление красиво и понятно: значок, что именно удалится (несколько писем), сколько места освободится.
// o: {title, text, info, list: [{from, subj, ts}], more, ok, hold, soft, load: Promise<{list, more, info, hold}>} → Promise<boolean>.
// hold — много писем: кнопку надо подержать 1,5 секунды (заполняется цветом), чтобы не удалить случайно
function dangerAsk(o) {
  const rows = (l, more) => (l && l.length ? '<div class="dkl">' + l.map((x) => '<div class="dkr">' + avatar(x.from || "?", "") + '<div class="t"><b>' + e(x.from || "без отправителя") + "</b><small>" + e(x.subj || "(без темы)") + "</small></div>" + (x.ts ? '<span class="muted">' + ago(typeof x.ts === "number" ? x.ts : isoTs(x.ts)) + "</span>" : "") + "</div>").join("") +
    (more > 0 ? '<div class="dkm">…и ещё ' + more + " " + plural(more, "письмо", "письма", "писем") + "</div>" : "") + "</div>" : "");
  return new Promise((res) => {
    const m = document.createElement("div"); m.className = "modal askm";
    m.innerHTML = '<div class="sheet ask dk' + (o.soft ? " soft" : " dng") + '" role="alertdialog" aria-modal="true"><span class="dki">' + ic(o.ico || "trash") + "<i></i><i></i></span><h3>" + e(o.title) + "</h3>" +
      (o.text ? '<p class="muted">' + e(o.text) + "</p>" : "") + '<div class="dkinfo">' + (o.info ? e(o.info) : "") + "</div>" +
      '<div class="dkb">' + (o.load ? '<div class="dkl"><div class="sk" style="height:38px"></div><div class="sk" style="height:38px"></div></div>' : rows(o.list, o.more)) + "</div>" +
      '<div class="btns"><button class="sec" data-a="0">Отмена</button><button data-a="1" class="' + (o.soft ? "" : "dng") + '"><i class="hf"></i><span>' + e(o.ok || "Удалить навсегда") + "</span></button></div>" +
      '<div class="dkh muted" hidden>Писем много — нажмите и удерживайте кнопку, пока она не заполнится</div></div>';
    const B = m.querySelector('[data-a="1"]'), H = m.querySelector(".dkh");
    let done = false, hold = !!o.hold, ht = null;
    const fin = (v) => { if (done) return; done = true; clearTimeout(ht); document.removeEventListener("keydown", kd, true); document.removeEventListener("keyup", ku, true); m.classList.add("out"); setTimeout(() => m.remove(), 160);
      const i = BACK.indexOf(cl); if (i >= 0) BACK.splice(i, 1); syncBack(); if (v) hap("n", "warning"); res(v); };
    const cl = () => fin(false);
    const setHold = (h) => { hold = h; B.classList.toggle("hold", h); H.hidden = !h; B.title = h ? "Нажмите и удерживайте" : ""; };
    const hStart = () => { if (!hold || ht || done) return; B.classList.add("hing"); hap("i", "medium"); ht = setTimeout(() => fin(true), 1500); };
    const hStop = () => { if (!ht) return; clearTimeout(ht); ht = null; B.classList.remove("hing"); };
    const kd = (ev) => {
      if (ev.key === "Escape") { ev.preventDefault(); fin(false); }
      else if (ev.key === "Enter" && document.activeElement === B) { ev.preventDefault(); if (hold) { if (!ev.repeat) hStart(); } else fin(true); }
    };
    const ku = (ev) => { if (ev.key === "Enter") hStop(); };
    B.addEventListener("pointerdown", (ev) => { if (hold) { ev.preventDefault(); hStart(); } });
    ["pointerup", "pointerleave", "pointercancel"].forEach((t) => B.addEventListener(t, hStop));
    B.addEventListener("contextmenu", (ev) => { if (hold) ev.preventDefault(); });
    m.addEventListener("click", (ev) => { if (ev.target === m) return fin(false); const b = ev.target.closest("[data-a]"); if (!b) return; if (b.dataset.a === "0") fin(false); else if (!hold) fin(true); else if (!ht) { H.classList.remove("shk"); void H.offsetWidth; H.classList.add("shk"); } });
    document.addEventListener("keydown", kd, true); document.addEventListener("keyup", ku, true);
    document.body.appendChild(m); BACK.push(cl); syncBack();
    setHold(hold);
    setTimeout(() => B.focus(), 30);
    if (o.load) o.load.then((x) => {
      if (done || !x) return;
      m.querySelector(".dkb").innerHTML = rows(x.list, x.more);
      if (x.info) m.querySelector(".dkinfo").textContent = x.info;
      if (x.hold !== undefined) setHold(!!x.hold);
    }).catch(() => { const b = m.querySelector(".dkb"); if (b) b.innerHTML = ""; });
  });
}
// Итог удаления: галочка рисуется, заголовок и сколько освобождено
function doneFx(t, sub) {
  hap("n", "success");
  document.querySelectorAll(".dfx").forEach((x) => x.remove());
  const d = document.createElement("div"); d.className = "dfx"; d.setAttribute("role", "status");
  d.innerHTML = '<svg viewBox="0 0 52 52" aria-hidden="true"><circle cx="26" cy="26" r="23"/><path d="M15 27l7 7 15-16"/></svg><div><b></b><small></small></div>';
  d.querySelector("b").textContent = t; d.querySelector("small").textContent = sub || "";
  document.body.appendChild(d);
  setTimeout(() => { d.classList.add("out"); setTimeout(() => d.remove(), 300); }, 2600);
}
// Необратимое действие: кнопка включается, только когда вписан адрес или слово. Promise<string|null>
const TYPEW = { rollback: "ОТКАТ", reboot: "ПЕРЕЗАГРУЗКА", wmrc: "ROUNDCUBE", wmnc: "NEXTCLOUD" };
function askTyped(title, text, word, ok) {
  return new Promise((res) => {
    const m = document.createElement("div"); m.className = "modal askm";
    m.innerHTML = '<div class="sheet ask dng" role="alertdialog" aria-modal="true"><span class="aski">' + ic("ban") + "</span><h3>" + e(title) + "</h3>" + (text ? '<p class="muted">' + e(text) + "</p>" : "") +
      '<p class="tyw">Чтобы подтвердить, впишите <b class="tyb">' + [...word].map((ch) => "<i>" + e(ch) + "</i>").join("") + "</b></p>" +
      '<input class="askin tyin" type="text" autocomplete="off" autocapitalize="off" spellcheck="false" placeholder="' + e(word) + '">' +
      '<div class="btns"><button class="sec" data-a="0">Отмена</button><button class="dng" data-a="1" disabled>' + e(ok || "Подтвердить") + "</button></div></div>";
    const inp = m.querySelector("input"), b1 = m.querySelector('[data-a="1"]');
    const good = () => inp.value.trim().toUpperCase() === word.toUpperCase();
    let done = false;
    const fin = (v) => { if (done) return; done = true; m.classList.add("out"); setTimeout(() => m.remove(), 160);
      const i = BACK.indexOf(cl); if (i >= 0) BACK.splice(i, 1); syncBack(); if (v !== null) hap("n", "warning"); res(v); };
    const cl = () => fin(null);
    // Совпавшие буквы закрашиваются в образце; опечатка — поле красное, всё совпало — зелёное
    const L = m.querySelectorAll(".tyb i");
    inp.oninput = () => {
      const v = inp.value.trim().toUpperCase(), w = word.toUpperCase();
      let k = 0; while (k < v.length && k < w.length && v[k] === w[k]) k++;
      L.forEach((x, i) => x.classList.toggle("ok", i < k));
      inp.classList.toggle("bad", v.length > k); inp.classList.toggle("good", good());
      b1.disabled = !good();
    };
    m.addEventListener("click", (ev) => { if (ev.target === m) fin(null); const b = ev.target.closest("[data-a]"); if (b && !b.disabled) fin(b.dataset.a === "1" ? inp.value.trim() : null); });
    inp.addEventListener("keydown", (ev) => { if (ev.key === "Enter" && good()) { ev.preventDefault(); fin(inp.value.trim()); } else if (ev.key === "Escape") { ev.preventDefault(); fin(null); } });
    document.body.appendChild(m); BACK.push(cl); syncBack();
    setTimeout(() => inp.focus(), 30);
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
// В MAX — через мост; в браузере мост тоже есть, но молча ничего не делает: там новая вкладка
function openLink(u) {
  try { if (INMAX() && W.openLink) { W.openLink(u); return; } } catch (x) { /* старый MAX */ }
  let w = null; try { w = window.open(u, "_blank"); if (w) w.opener = null; } catch (x) { /* запрет всплывающих */ }
  if (!w) location.href = u;
}
const fmtB = (b) => { b = Number(b) || 0; const u = ["Б", "КБ", "МБ", "ГБ", "ТБ"]; let i = 0; while (b >= 1024 && i < 4) { b /= 1024; i++; } return (i ? String(+b.toFixed(b < 10 ? 1 : 0)) : b) + " " + u[i]; };
const pct = (u, q) => (q > 0 ? Math.min(100, Math.round((u * 100) / q)) : 0);
const barCls = (p) => (p >= 95 ? "bad" : p >= 80 ? "warn" : "");
