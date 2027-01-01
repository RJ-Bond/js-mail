// ---------- Приложение на телефоне и компьютере (PWA) и уведомления в браузере — только вне MAX
let PWA = null;
// Почта открыта с корня своего адреса (https://mail.…/) — помощник отвечает и за него
function swScope() { return location.pathname === "/" ? { scope: "/" } : undefined; }
const PWA_ON = () => { try { return matchMedia("(display-mode: standalone)").matches || navigator.standalone === true; } catch (x) { return false; } };
const IOS = /iPhone|iPad|iPod/i.test(navigator.userAgent || "");
if (!INMAX() && "serviceWorker" in navigator && location.protocol === "https:") {
  window.addEventListener("load", () => navigator.serviceWorker.register("sw.js", swScope()).catch(() => null));
  // Страница открылась из памяти устройства, а на сервере уже новая версия: обновляемся сами, если человек ещё ничего не делает
  const t0 = Date.now(); let nv = false;
  const idle = () => !document.querySelector(".modal, .page") && !(document.activeElement && /INPUT|TEXTAREA|SELECT/.test(document.activeElement.tagName));
  navigator.serviceWorker.addEventListener("message", (ev) => { if (ev.data !== "jsm-new" || nv) return; nv = true; if (Date.now() - t0 < 8000 && idle()) location.reload(); });
  document.addEventListener("visibilitychange", () => { if (nv && document.hidden && idle()) location.reload(); });
  window.addEventListener("beforeinstallprompt", (ev) => { ev.preventDefault(); PWA = ev; const b = $("#pwai"); if (b) { b.hidden = false; $("#pwah").textContent = "Установка — кнопкой ниже."; } });
}
function pwaHtml() {
  if (INMAX() || PREVIEW) return "";
  const how = PWA_ON() ? "Уже установлено — открывайте почту значком на экране." : IOS ? "В Safari нажмите «Поделиться» → «На экран „Домой“»." : PWA ? "Установка — кнопкой ниже." : "Установка — в меню браузера: «Установить приложение» или «Добавить на главный экран».";
  return '<div class="card pwa"><div class="status"><span class="ic"><img src="img/icon-192.png" alt="" data-hide>' + ic("phone") + '</span><div><b>Почта как приложение</b><div class="muted">Значок на экране, отдельное окно без адресной строки, последние письма — даже без связи.</div><div class="muted" id="pwah">' + how + "</div></div></div>" +
    (PWA_ON() ? "" : '<div class="btns" id="pwai"' + (PWA ? "" : " hidden") + '><button id="pwab">' + ic("down") + "Установить приложение</button></div>") + "</div>";
}
function pwaBind() {
  const b = $("#pwab"); if (!b) return;
  b.onclick = async () => { if (!PWA) return toast("Установите через меню браузера", true); PWA.prompt(); const r = await PWA.userChoice.catch(() => null); if (r && r.outcome === "accepted") toast("Почта установлена"); PWA = null; $("#pwai").hidden = true; };
}
// Новые письма — уведомлением браузера, пока сайт открыт (в том числе свёрнутым)
const BN = { on: () => !INMAX() && "Notification" in window && Notification.permission === "granted" && sget(LS, "jsm_bn") === "1", last: -1 };
async function bnSet(on) {
  if (!on) { sset(LS, "jsm_bn", ""); return true; }
  if (!("Notification" in window)) { toast("Этот браузер не умеет уведомления", true); return false; }
  const p = await Notification.requestPermission().catch(() => "denied");
  if (p !== "granted") { toast("Браузер не разрешил уведомления — разрешите их в настройках сайта", true); return false; }
  sset(LS, "jsm_bn", "1"); BN.last = UNREAD; return true;
}
setInterval(async () => {
  if (!BN.on() || !ME || !ME.box || PREVIEW) return;
  let r; try { r = await call0("me"); } catch (x) { return; }
  const n = r.unread || 0;
  if (BN.last >= 0 && n > BN.last) {
    let t = "Новых писем: " + (n - BN.last), b = "";
    try { const f = (await call0("myfolders")).folders.find((x) => x.role === "inbox"); const l = (await call0("mymails", { pos: 0, box: f.id })).list.filter((x) => !x.seen); if (l[0]) { t = l[0].from || t; b = l[0].subj || ""; } } catch (x) { /* без подробностей */ }
    try { const reg = await navigator.serviceWorker.getRegistration(); const o = { body: b, icon: "img/icon-192.png", badge: "img/icon-192.png", tag: "jsm-new" }; if (reg) reg.showNotification(t, o); else new Notification(t, o); } catch (x) { /* не показали */ }
  }
  BN.last = n; if (MYACC || n !== UNREAD) setMeUnread(n);
}, 60000);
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
const segAll = () => { segRaf = 0; document.querySelectorAll(".seg:not(.fit), .tabsx, .pport").forEach(segFade); };
new MutationObserver(() => { if (!segRaf) segRaf = requestAnimationFrame(segAll); }).observe(document.body, { childList: true, subtree: true });
document.addEventListener("scroll", (ev) => { const t = ev.target; if (t && t.classList && (t.classList.contains("seg") || t.classList.contains("tabsx") || t.classList.contains("pport"))) segFade(t); }, true);
// Клавиатура: строки-кнопки получают фокус, Enter и пробел — как нажатие
const KBSEL = ".li[data-pe], .ml[data-mid], .tg.lnk, .ev[data-ei], .tile[data-to], .spl .spi[data-fid], .li.swc, .pfmb";
let kbRaf = 0;
const kbAll = () => { kbRaf = 0; document.querySelectorAll(KBSEL).forEach((el) => { if (!el.hasAttribute("tabindex")) { el.tabIndex = 0; if (!el.getAttribute("role")) el.setAttribute("role", "button"); } }); };
new MutationObserver(() => { if (!kbRaf) kbRaf = requestAnimationFrame(kbAll); }).observe(document.body, { childList: true, subtree: true });
document.addEventListener("keydown", (ev) => {
  const t = ev.target;
  if ((ev.key === "Enter" || ev.key === " ") && t && t.matches && t.matches(KBSEL) && t.getAttribute("role") === "button") { ev.preventDefault(); t.click(); }
});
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
// Экран бота в приложении: o.top() — прокрутить к началу, o.leave() — уйти со страницы, o.home — прятать «🏠 Панель»
// Эмодзи кнопок бота → значки панели
const BTI = { "⬜": "x", "📮": "mail", "✉": "mail", "📩": "mail", "📬": "mail", "📥": "in", "📤": "send", "🙋": "userp", "👤": "user", "👥": "userp", "📲": "phone", "🔄": "refresh", "🔁": "refresh", "📋": "list", "📜": "list", "📄": "list", "✅": "check", "🔐": "lock", "🔒": "lock", "🔓": "lock", "🔑": "key",
  "📏": "gauge", "✍": "pen", "📝": "pen", "🔔": "bell", "🔕": "bell", "📣": "news", "➕": "plus", "🩺": "check", "📊": "chart", "📈": "chart", "🎟": "ticket", "🌐": "globe", "🌍": "globe", "⚡": "zap", "⚠": "zap", "🗑": "trash", "🧹": "trash", "🔗": "link",
  "🔎": "search", "🔍": "search", "🔀": "fwd", "📦": "pkg", "📡": "globe", "💾": "cloud", "☁": "cloud", "💽": "disk", "⚙": "sliders", "🛠": "sliders", "🧰": "sliders", "🖥": "server", "🛡": "shield", "🚫": "ban", "🚀": "up", "🧪": "check", "📅": "clock", "📁": "folder",
  "🤖": "zap", "🛰": "eye", "🪄": "zap", "↩": "reply", "⬅": "reply", "🏠": "home", "✖": "x", "‹": "reply", "↪": "fwd", "👑": "star", "▶": "zap", "⏯": "zap" };
// Текст экрана бота: «• » — пункты, эмодзи в начале строки — значок, пустая строка — отступ
function botBody(lines) {
  while (lines.length && !lines[0].trim()) lines.shift();
  return lines.map((l) => {
    l = l.replace(/\s+·\s+(<code>)/g, " $1");
    if (!l.trim()) return '<div class="bgap"></div>';
    if (/^\s*•\s*/.test(l)) return '<div class="bli">' + botHtml(l.replace(/^\s*•\s*/, "")) + "</div>";
    const m = /^([^\p{L}\p{N}<«"(]+)\s+/u.exec(l), k = m && m[1].trim().replace(/\uFE0F/g, "");
    if (k && BTI[k]) return '<div class="bln"><span class="tic">' + ic(BTI[k]) + "</span><span>" + botHtml(l.slice(m[0].length)) + "</span></div>";
    return '<div' + (l.length > 70 ? ' class="bpl"' : "") + ">" + botHtml(l) + "</div>";
  }).join("");
}
function botView(box, p, o) {
  o = o || {};
  let cur = p;
  const render = (r) => {
    const sc = r.scr;
    if (!sc) { box.innerHTML = '<div class="card">' + empty("check", r.note || "Готово", "Итог операции придёт в бот MAX.") + "</div>"; return; }
    const lines = String(sc.text || "").split("\n").filter((l) => !/━━/.test(l));
    const crumb = /^<i>[^<]*›[^<]*<\/i>$/.test(lines[0] || "") ? lines.shift() : "";
    const head = lines.shift() || "";
    // Первой может идти картинка-шапка — кнопки ищем по виду вложения, а не по месту
    const kbd = (sc.attachments || []).find((x) => x && x.payload && Array.isArray(x.payload.buttons)), rows = kbd ? kbd.payload.buttons : [];
    // Кнопки бота — обычные кнопки панели: значок вместо эмодзи, первая — главная, навигация — тихая
    let first = true;
    const hm = /^([^\p{L}\p{N}<]+)\s*/u.exec(head), hi = hm && BTI[hm[1].trim().replace(/\uFE0F/g, "")];
    const headH = hi ? '<span class="tic">' + ic(hi) + "</span><span>" + botHtml(head.slice(hm[0].length)) + "</span>" : botHtml(head);
    const btn = (b) => {
      const m = /^([^\p{L}\p{N}]+)\s*/u.exec(b.text || ""), em = m ? m[1].trim() : "", t = (b.text || "").slice(m ? m[0].length : 0) || b.text;
      const nav = /^(⬅️|↩️|🏠|‹|↪️)/.test(b.text) || /^✖\s*(Закрыть|Отмена)/.test(b.text), bad = /^(🗑|🚫|🔴)/.test(b.text) || /^✖\s*(?!(Закрыть|Отмена))/.test(b.text), cls = nav ? "sec ghost" : bad ? "sec dng" : first ? "" : "sec";
      if (!nav && !bad && first) first = false;
      return '<button class="' + cls + '" data-bt="' + e(b.type) + '" data-bp="' + e(b.payload || b.url || "") + '">' + (BTI[em.replace(/\uFE0F/g, "")] ? ic(BTI[em.replace(/\uFE0F/g, "")]) : "") + e(t) + "</button>";
    };
    const bl = rows.map((row) => row.filter((b) => b.type !== "open_app" && !(o.home && /^(e\/)?menu$/.test(b.payload || "")))).filter((r) => r.length);
    const isNav = (b) => /^(⬅️|↩️|🏠|‹|↪️)/.test(b.text) || /^✖\s*(Закрыть|Отмена)/.test(b.text);
    const main = bl.flat().filter((b) => !isNav(b)), navb = o.home && cur === p ? [] : bl.flat().filter(isNav);
    // Полоска действий вместо карточки: описание и кнопки, которые уже есть в разделе (o.skip), не повторяются
    if (o.bar && cur === p) {
      const k = main.filter((b) => !(o.skip && o.skip.test(b.payload || "")));
      const desc = (p) => ((o.rows || []).find((x) => x[0].test(p)) || [0, ""])[1];
      const row = (L) => o.rows ? L.map((b) => btn(b).replace(/class="[^"]*"/, 'class="brw"').replace("</button>", (desc(b.payload || "") ? "<small>" + desc(b.payload || "") + "</small>" : "") + ic("chev", "chev") + "</button>")).join("") : L.map((b) => btn(b).replace('class=""', 'class="sec"')).join(""), left = new Set(k);
      const gr = (o.grp || []).map(([t, re]) => { const L = k.filter((b) => left.has(b) && re.test(b.payload || "")); L.forEach((b) => left.delete(b)); return L.length ? '<div class="bbg"><small>' + t + "</small><div>" + row(L) + "</div></div>" : ""; }).join("");
      if (!gr && !k.length) { box.innerHTML = ""; return; }
      const mr = o.top1 ? k.filter((b) => !o.top1.test(b.payload || "")) : [];
      box.innerHTML = '<div class="card bscr ' + (gr ? "bbgs" + (o.rows ? " rws" : "") : "bbar" + (o.top1 ? " top1" : "")) + '">' + (gr || row(o.top1 ? k.filter((b) => !mr.includes(b)) : k)) + (mr.length ? '<button type="button" class="sec" id="bbmr" aria-haspopup="menu">' + ic("more") + "Ещё</button>" : "") + "</div>";
      if (mr.length) box.querySelector("#bbmr").onclick = () => { const s = menuSheet('<div class="mmenu">' + mr.map((b) => btn(b).replace(/class="[^"]*"/, "")).join("") + "</div>"); s.querySelectorAll("[data-bp]").forEach((b) => (b.onclick = () => { s.close(); press(b.dataset.bt, b.dataset.bp, b.textContent); })); };
      box.querySelectorAll("[data-bp]").forEach((b) => (b.onclick = () => press(b.dataset.bt, b.dataset.bp, b.textContent)));
      return;
    }
    box.innerHTML = '<div class="card bscr">' + (crumb && !o.home ? '<div class="muted bcr">' + botHtml(crumb) + "</div>" : "") + '' + (o.home && cur === p && String(o.ttl || "").toLowerCase() === head.replace(/<[^>]+>/g, "").replace(/^[^\p{L}\p{N}]+/u, "").trim().toLowerCase() ? "" : '<div class="bsh">' + headH + "</div>") + '<div class="bsx">' + botBody(lines) + "</div>" +
      (main.length ? '<div class="bkb2">' + main.map(btn).join("") + "</div>" : "") + (navb.length ? '<div class="bkn">' + navb.map(btn).join("") + "</div>" : "") + "</div>";
    box.querySelectorAll("[data-bp]").forEach((b) => (b.onclick = () => press(b.dataset.bt, b.dataset.bp, b.textContent)));
  };
  const ask = (w) => {
    box.innerHTML = '<div class="card bscr"><div class="bsh">' + ic("pen") + ' <b>Жду ответ</b></div><div class="bsx">' + e(w.prompt) + '</div><textarea id="bwt" rows="3" placeholder="Ваш ответ"></textarea><div class="btns"><button id="bws">' + ic("send") + 'Отправить</button><button class="sec" id="bwc">Отмена</button></div></div>';
    const tx = box.querySelector("#bwt"); setTimeout(() => tx.focus(), 200);
    box.querySelector("#bwc").onclick = () => run(cur);
    box.querySelector("#bws").onclick = async () => {
      const b = box.querySelector("#bws"); b.disabled = true;
      try { const r = await call("adm_botwait", { kind: w.kind, arg: w.arg, text: tx.value }); if (r.note) toast(r.note); render(r); } catch (x) { fail(x); b.disabled = false; }
    };
  };
  const press = (t, v, lbl) => {
    hap("s");
    if (t === "link") return openLink(v);
    if (v === "e/logins") return loginsPage();
    if (/^u\//.test(v)) { if (o.leave) o.leave(); return go(ME.box ? "my" : "setup"); }
    const dm = /^(?:e\/)?do:\d+:(mbdel|mbren|rollback|reboot|wmrc|wmnc)(?::(.*))?$/.exec(v);
    if (dm) {
      const arg = dm[2] || "", w = dm[1] === "mbdel" ? arg : dm[1] === "mbren" ? arg.split("/")[0] : TYPEW[dm[1]];
      const ttl = { mbdel: "Удалить ящик навсегда?", mbren: "Сменить адрес ящика?", rollback: "Откатить контейнеры?", reboot: "Перезагрузить сервер?", wmrc: "Перейти на Roundcube?", wmnc: "Перейти на Nextcloud?" }[dm[1]];
      return askTyped(ttl, dm[1] === "mbdel" ? "Письма, папки и пароли удалятся без возможности вернуть." : "", w, String(lbl || "").replace(/^[^\p{L}]+/u, "").trim() || "Подтвердить").then((ty) => { if (ty !== null) run(v, ty); });
    }
    run(v);
  };
  const run = async (v, typed) => {
    try {
      const r = await call("adm_bot", typed ? { p: v, typed: typed } : { p: v });
      if (r.wait) return ask(r.wait);
      if (r.note) toast(r.note);
      // Переключатель автообновления возвращает тот же экран — полоска остаётся полоской
      if (r.scr) cur = o.bar && /^e\/autoupd:/.test(v) ? p : v;
      if (r.scr || !box.querySelector(".bscr")) render(r);
      if (o.top) o.top();
    } catch (x) { fail(x); }
  };
  run(p);
  return { refresh: () => run(cur) };
}
function botPage(p, title) {
  if (p === "e/logins") return loginsPage();
  const m = page('<div id="bpg">' + SK.card(4) + "</div>", title || "Управление");
  const v = botView(m.querySelector("#bpg"), p, { top: () => { m.querySelector(".pgc").scrollTop = 0; }, leave: () => m.close() });
  m.refresh = v.refresh;
  return m;
}
// Добавить почтовый домен
function domainAdd() {
  const m = sheet("<h3>" + ic("globe") + ' Новый почтовый домен</h3><p class="muted">Например, example.org. Сервер подключит домен к почте и сразу покажет DNS-записи для регистратора — с кнопками «Скопировать» и проверкой: видно, какие уже работают.</p><input id="dna" autocapitalize="off" autocomplete="off" spellcheck="false" placeholder="example.org"><div class="btns"><button class="big" id="dns">' + ic("plus") + "Добавить домен</button></div>");
  const i = m.querySelector("#dna"); setTimeout(() => i.focus(), 250);
  m.querySelector("#dns").onclick = async () => {
    const v = i.value.trim().toLowerCase().replace(/^@/, "");
    if (!/^[a-z0-9.-]+\.[a-z]{2,}$/.test(v)) return toast("Это не похоже на домен", true);
    const b = m.querySelector("#dns"); b.disabled = true;
    try { await call("adm_botwait", { kind: "domadd", arg: "", text: v }); m.close(); hap("n", "success"); toast("Добавляю " + v + "…"); domDnsPage(v, { wait: true }); } catch (x) { fail(x); b.disabled = false; }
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
    '<div id="ntpl"></div>' +
    '<div class="muted" style="margin-top:8px">Пароль сгенерируется сам и покажется один раз. Размер можно изменить потом.</div>' +
    (ME.box && ME.role === "admin" ? '<div class="tgs nmine">' + tgl("mine", "Это мой ящик", "привязать к моему профилю — переключаться в «Почте» без пароля", false, "userp") + "</div>" : "") +
    '<div class="btns"><button id="nc">' + ic("plus") + "Создать ящик</button></div>");
  const nl = m.querySelector("#nl"), nd = m.querySelector("#nd");
  let nqp = qPicker(m.querySelector("#nqp"), domQ(d, nd.value).def, null);
  // У каждого домена свой размер новых ящиков
  nd.addEventListener("change", () => { nqp = qPicker(m.querySelector("#nqp"), domQ(d, nd.value).def, null); });
  tplPick(m, (q) => { nqp = qPicker(m.querySelector("#nqp"), q, null); });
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
    const mine = m.querySelector('[data-tg="mine"]');
    const args = { local: l, domain: m.querySelector("#nd").value, name: m.querySelector("#nn").value.trim(), q: q, mine: !!(mine && mine.checked), tpl: m.querySelector("#ntp") ? m.querySelector("#ntp").value : "" };
    try { const r = await call("adm_boxadd", args); m.close(); boxCreated(r); }
    catch (x) {
      // Адрес занят псевдонимом другого ящика — предложить снять его и завести отдельный ящик
      const am = /псевдоним ящика (\S+?):/.exec(x.message || "");
      if (am && (await ask(l + "@" + args.domain + " сейчас — второй адрес ящика " + am[1] + ": письма на него приходят туда. Снять псевдоним и создать отдельный ящик? Новые письма пойдут в новый ящик, старые останутся в " + am[1] + "."))) {
        try { const r = await call("adm_boxadd", Object.assign({ unalias: true }, args)); m.close(); boxCreated(r); return; } catch (y) { fail(y); }
      } else if (!am) fail(x);
      b.disabled = false;
    }
  };
}
function boxCreated(r) {
  const txt = "Ваша почта на " + String(r.addr || "").split("@")[1] + "\nЛогин: " + r.addr + "\nПароль: " + r.password + "\nСервер: " + ME.host + " (IMAP 993 и SMTP 465, SSL)";
  const m = sheet("<h3>" + ic("ok") + " Ящик создан</h3>" + '<div class="muted">Логин</div><div class="secret">' + e(r.addr) + '</div><div class="muted">Пароль — показывается один раз</div><div class="secret">' + e(r.password) + "</div>" +
    '<div class="btns"><button id="c1">' + ic("copy") + 'Пароль</button><button class="sec" id="c2">' + ic("copy") + 'Всё вместе</button><button class="sec" id="s1">' + ic("share") + 'Поделиться</button><button class="sec" id="o1">' + ic("in") + "Открыть ящик</button></div>" +
    (r.lnk ? '<div class="lcd ok">' + ic("check") + "<span>Привязан к вашему профилю — переключайтесь в «Почте»</span></div>"
      : ME.box ? '<div class="btns"><button class="sec" id="lk1">' + ic("userp") + "Привязать к моему профилю</button></div>" : "") +
    '<p class="muted">' + (r.lnk ? "Пароль нужен для почтовых программ на телефоне и компьютере." : "Передайте данные владельцу лично. Пароль потом можно сменить на странице ящика.") + "</p>");
  if (m.querySelector("#lk1")) m.querySelector("#lk1").onclick = async () => {
    try { const z = await call("adm_mb", { addr: r.addr, op: "link" }); hap("n", "success"); toast(z.message); m.querySelector("#lk1").closest(".btns").outerHTML = '<div class="lcd ok">' + ic("check") + "<span>Привязан к вашему профилю</span></div>"; if (TAB === "boxes") vBoxes(); } catch (x) { fail(x); }
  };
  m.querySelector("#c1").onclick = () => copyText(r.password, "Пароль скопирован");
  m.querySelector("#c2").onclick = () => copyText(txt);
  m.querySelector("#s1").onclick = () => share(txt);
  m.querySelector("#o1").onclick = () => { m.close(); boxSheet(r.addr); };
  if (TAB === "boxes") vBoxes();
}
// Приглашение: из «+» и из вкладки «Пользователи»
async function newInvite() {
  const d = await call("boxes");
  if (!d.domains.length) return toast("Сначала подключите почтовый домен", true);
  const m = sheet("<h3>" + ic("ticket") + ' Приглашение</h3><p class="muted">По ссылке пользователь откроет бота в MAX, и ящик создастся сразу, без вашего подтверждения.</p>' +
    invForm(d.domains) +
    '<div class="btns"><button id="ia">' + ic("ticket") + "Создать</button></div>");
  const val = invFormBind(m);
  m.querySelector("#ia").onclick = async () => {
    const b = m.querySelector("#ia"); b.disabled = true;
    try { const r = await call("adm_invadd", val()); m.close(); invCreated(r); if (TAB === "people") vPeople(); }
    catch (x) { fail(x); b.disabled = false; }
  };
}
function invCreated(r) {
  const m = sheet("<h3>" + ic("ticket") + " Приглашение создано</h3>" + (r.link ? '<p class="muted">Отправьте ссылку пользователям: в MAX она откроет бота, и ящик создастся сразу.</p><div class="secret">' + e(r.link) + '</div><div class="btns"><button id="c1">' + ic("copy") + 'Копировать</button><button class="sec" id="s1">' + ic("share") + 'Поделиться</button><button class="sec" id="q1">' + ic("qr") + "QR-код</button></div>" : "<p>Код приглашения: <code>" + e(r.code) + "</code> — его можно прислать боту сообщением.</p>") +
    (r.web ? '<div class="lbl">Ссылка для сайта — без MAX</div><div class="secret">' + e(r.web) + '</div><div class="btns"><button class="sec" id="c2">' + ic("copy") + 'Копировать</button><button class="sec" id="q2">' + ic("qr") + "QR-код</button></div>" : ""));
  if (r.web) { m.querySelector("#c2").onclick = () => copyText(r.web, "Ссылка скопирована"); m.querySelector("#q2").onclick = () => { m.close(); qrSheet(r.web); }; }
  if (r.link) { m.querySelector("#q1").onclick = () => { m.close(); qrSheet(r.link); }; m.querySelector("#c1").onclick = () => copyText(r.link, "Ссылка скопирована"); m.querySelector("#s1").onclick = () => share("Почтовый ящик: откройте ссылку в MAX, бот создаст ящик.", r.link); }
}
// Подпись к письмам
const sigRow = (sig) => '<div class="tg lnk" data-sig><span class="tl"><span class="tic">' + ic("pen") + '</span><span class="tt">Подпись<small>' + (sig ? "«" + e(sig.split("\n").map((l) => l.trim()).filter(Boolean).slice(0, 2).reduce((a, l) => (a ? a + (/[,.:;!?—-]$/.test(a) ? " " : " · ") + l : l), "").slice(0, 48)) + "»" : "не задана") + "</small></span></span>" + ic("chev", "chev") + "</div>";
// Подпись: текст, логотип (PNG, уменьшается на устройстве) и шаблон домена. save(текст, логотип):
// логотип "keep" — не менять, "" — убрать, data:… — новый
function sigSheet(cur, name, addr, save, o) {
  o = o || {};
  const tpl = "С уважением,\n" + (name || "Имя Фамилия") + "\n" + addr;
  let logo = "keep", lsrc = o.logo || "";
  const m = sheet("<h3>" + ic("pen") + " Подпись</h3>" + '<textarea id="sg" rows="5" placeholder="' + e(tpl) + '">' + e(cur || "") + "</textarea>" +
    '<div class="sgl"><div class="sgi" id="sgi"></div><div class="sgb"><label class="btn sec" id="sglb">' + ic("img") + '<span>Логотип</span><input type="file" accept="image/png,image/jpeg,image/webp" hidden id="sgf"></label><button class="sec" id="sglx" hidden>' + ic("x") + "Убрать логотип</button></div></div>" +
    '<div class="btns"><button id="sv">Сохранить</button><button class="sec" id="st">' + ic("list") + 'Шаблон</button><button class="sec" id="sc">' + ic("copy") + "Скопировать</button>" + (cur ? '<button class="sec" id="sd">' + ic("trash") + "Убрать</button>" : "") + "</div>" +
    '<p class="muted">Подпись с логотипом добавляется к письмам из мини-приложения и сайта. В Thunderbird, Outlook и почте на телефоне подпись задаётся в самой программе — скопируйте её туда: Thunderbird — «Параметры учётной записи» → «Текст подписи»; iPhone — «Настройки» → «Почта» → «Подпись»; Android — настройки учётной записи → «Подпись».</p>');
  const ta = m.querySelector("#sg"), li = m.querySelector("#sgi"), lx = m.querySelector("#sglx");
  const showL = () => { li.innerHTML = lsrc ? '<img src="' + e(lsrc) + '" alt="Логотип">' : '<span class="muted">Без логотипа</span>'; lx.hidden = !lsrc; m.querySelector("#sglb span").textContent = lsrc ? "Заменить" : "Логотип"; };
  showL();
  m.querySelector("#sgf").onchange = async (ev) => {
    const f = ev.target.files[0]; if (!f) return;
    try { lsrc = logo = await logoPng(f); showL(); } catch (x) { fail(x); }
  };
  lx.onclick = () => { lsrc = ""; logo = ""; showL(); };
  const save2 = async (t, l) => { try { await save(t, l); toast(t || (l && l !== "keep") ? "Подпись сохранена" : "Подпись убрана"); m.close(); } catch (x) { fail(x); } };
  m.querySelector("#sv").onclick = () => save2(ta.value.replace(/\s+$/, ""), logo);
  m.querySelector("#sc").onclick = () => { const t = ta.value.trim(); if (!t) return toast("Подпись пустая", true); copyText(t, "Подпись скопирована"); };
  // Шаблон домена (если администратор задал), иначе — простой
  m.querySelector("#st").onclick = async () => {
    let t = null;
    try { t = o.tpl ? await o.tpl() : null; } catch (x) { t = null; }
    if (t && t.text) { ta.value = t.text; if (t.logo) { lsrc = logo = t.logo; showL(); } toast("Шаблон домена"); } else ta.value = tpl;
    ta.focus();
  };
  if (m.querySelector("#sd")) m.querySelector("#sd").onclick = () => save2("", "");
}
// Картинка → PNG не больше 480×160 (в письме — до 240×80) и до 60 КБ
function logoPng(f) {
  return new Promise((ok, no) => {
    if (f.size > 8 * 1048576) return no(new Error("Картинка больше 8 МБ"));
    const u = URL.createObjectURL(f), im = new Image();
    im.onerror = () => { URL.revokeObjectURL(u); no(new Error("Не получилось открыть картинку")); };
    im.onload = () => {
      URL.revokeObjectURL(u);
      for (const k of [1, 0.75, 0.5, 0.35]) {
        const sc = Math.min(1, (480 * k) / im.width, (160 * k) / im.height), c = document.createElement("canvas");
        c.width = Math.max(1, Math.round(im.width * sc)); c.height = Math.max(1, Math.round(im.height * sc));
        c.getContext("2d").drawImage(im, 0, 0, c.width, c.height);
        const d = c.toDataURL("image/png");
        if (d.length * 0.75 < 60000) return ok(d);
      }
      no(new Error("Логотип слишком подробный — возьмите картинку попроще"));
    };
    im.src = u;
  });
}
