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
const FNAME = { flagged: "Отмеченные", inbox: "Входящие", sent: "Отправленные", drafts: "Черновики", trash: "Корзина", junk: "Спам", archive: "Архив" };
// Папки без роли, но с привычным английским именем (их создают Thunderbird, Outlook, iPhone) — по-русски
const FALIAS = { archive: "archive", archives: "archive", "sent items": "sent", "sent messages": "sent", "deleted items": "trash", "deleted messages": "trash", "junk e-mail": "junk", "junk email": "junk" };
const frole = (x) => x.role || FALIAS[String(x.name || "").trim().toLowerCase()] || "";
const fnm = (x) => FNAME[frole(x)] || x.name;
const FICON = { flagged: "star", inbox: "in", sent: "send", drafts: "pen", trash: "trash", junk: "spam", archive: "pkg" };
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
  sent: [["del", "trash", "Удалить", "sec"]], drafts: [["edit", "pen", "Продолжить", ""], ["del", "trash", "Удалить", "sec"]],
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
    '<div class="card"><div class="msh"><h3 class="msubj">' + e(m.subj || "(без темы)") + '</h3><button class="mstar' + (m.fl ? " on" : "") + '" id="mstar" title="' + (m.fl ? "Снять отметку" : "Отметить как важное") + '" aria-pressed="' + !!m.fl + '">' + ic("star") + "</button></div>" +
    '<div class="mhd">' + mWho(m.from, ds) + (m.to ? '<div><span class="k">Кому</span> ' + e(m.to) + "</div>" : "") + (m.cc ? '<div><span class="k">Копия</span> ' + e(m.cc) + "</div>" : "") +
    '<div class="muted">' + e(fmtDT(m.ts)) + "</div></div>" +
    (m.unsub ? '<div class="unsub">' + ic("mail") + '<span>Это рассылка</span><button class="sec" id="munsub">Отписаться</button></div>' : "") +
    (m.html && /\S/.test(m.html) ? '<div class="mhtml" id="mhtml"></div>' : '<div class="mbody">' + (body ? linkify(body) : '<span class="muted">Текста нет — только вложения.</span>') + "</div>") +
    (m.trunc ? '<div class="muted" style="margin-top:10px">Письмо длинное — здесь его начало. Целиком — в почтовой программе.</div>' : "") +
    '<div class="btns mact">' + acts.map((a) => '<button class="' + a[3] + '" data-op="' + a[0] + '">' + ic(a[1]) + a[2] + "</button>").join("") + "</div></div>" +
    (m.att && m.att.length ? '<div class="card"><h2>' + ic("clip") + " Вложения: " + m.att.length + "</h2>" + m.att.map((a, i) => '<div class="li att" data-att="' + i + '"><span class="tic">' + ic(/image/.test(a.type) ? "eye" : "clip") + '</span><div class="t"><div class="a">' + e(a.name) + '</div><div class="muted">' + fmtB(a.size) + (a.size > 26214400 ? " · больше 25 МБ — только в почтовой программе" : " · нажмите, чтобы открыть") + "</div></div>" + ic("chev", "chev") + "</div>").join("") + "</div>" : "") +
    (m.thr && m.thr.length ? '<div class="card"><h2>' + ic("list") + " В переписке ещё " + m.thr.length + "</h2>" + m.thr.slice().reverse().map((t) => '<div class="li thr' + (t.seen ? "" : " new") + '" data-thr="' + e(t.id) + '"><span class="tic">' + ic("mail") + '</span><div class="t"><div class="a">' + e(t.from || "без отправителя") + ' <span class="muted">· ' + ago(isoTs(t.ts)) + '</span></div><div class="muted">' + e(pvClean(t.prev) || "…") + "</div></div>" + ic("chev", "chev") + "</div>").join("") + "</div>" : "") +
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
  // Важное: звезда у темы
  const sb = pg.querySelector("#mstar");
  sb.onclick = async () => {
    const on = !sb.classList.contains("on");
    sb.classList.toggle("on", on); sb.setAttribute("aria-pressed", on); hap("s");
    try { await call("mymailact", { id: id, op: on ? "flag" : "unflag" }); m.fl = on; if (hk.flag) hk.flag(on); } catch (x) { sb.classList.toggle("on", !on); fail(x); }
  };
  // Отписка: ссылка из письма открывается в браузере, mailto — готовое письмо отправителю рассылки
  const ub = pg.querySelector("#munsub");
  if (ub) ub.onclick = async () => {
    const u = String(m.unsub);
    if (/^https:/i.test(u)) {
      if (!(await ask("Открыть страницу отписки отправителя? Обычно отписка срабатывает сразу или после одной кнопки."))) return;
      if (INMAX()) openLink(u); else window.open(u, "_blank", "noopener");
    } else {
      const mm = /^mailto:([^?]+)(?:\?(.*))?$/i.exec(u); if (!mm) return toast("Ссылка отписки непонятная", true);
      const qs = new URLSearchParams(mm[2] || "");
      compose({ to: decodeURIComponent(mm[1]), subj: qs.get("subject") || "unsubscribe", text: qs.get("body") || "unsubscribe" });
    }
  };
  // Другие письма переписки
  pg.querySelectorAll("[data-thr]").forEach((r) => (r.onclick = () => mailPage(r.dataset.thr, into ? hk : {})));
  pg.querySelectorAll("[data-att]").forEach((r) => (r.onclick = async () => {
    const a = m.att[Number(r.dataset.att)];
    if (a && a.size > 26214400) return toast("Файл больше 25 МБ — откройте его в почтовой программе", true);
    r.classList.add("busy");
    try { const x = await call("myatt", { id: id, n: Number(r.dataset.att) }); await saveFile(x.url, a ? a.name : ""); } catch (y) { fail(y); } finally { r.classList.remove("busy"); }
  }));
  pg.querySelectorAll("[data-op]").forEach((b) => (b.onclick = async () => {
    const op = b.dataset.op;
    if (op === "move") return moveSheet(id, () => { if (hk.gone) hk.gone(); pg.close(); });
    if (op === "edit") { if (!into) pg.close(); return compose({ to: (m.toe || []).join(", "), cc: (m.cce || []).join(", "), subj: m.subj || "", text: body0, did: id }); }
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
  '<div class="ms">' + (x.dsn ? '<span class="dsn">не доставлено</span>' : "") + (x.fl ? '<span class="mfl" title="Важное">' + ic("star") + "</span>" : "") + (x.att ? '<span title="Есть вложения">' + ic("clip", "att") + "</span>" : "") + e(x.subj || "(без темы)") + (x.tn > 1 ? ' <span class="tnb" title="Писем в переписке">' + x.tn + "</span>" : "") + "</div>" + (pvClean(x.prev) ? '<div class="mp">' + e(pvClean(x.prev)) + "</div>" : "") + "</div></div>";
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
      flag: (on) => { const ms = r.querySelector(".ms"), f = ms && ms.querySelector(".mfl"); if (on && ms && !f) ms.insertAdjacentHTML("afterbegin", '<span class="mfl" title="Важное">' + ic("star") + "</span>"); if (!on && f) f.remove(); },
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
    .concat(["junk", "trash", "drafts"].includes(role) ? [] : [r.querySelector(".mfl") ? ["unflag", "star", "Снять отметку"] : ["flag", "star", "Важное"]])
    .concat((MACT[role] || MACT[""]).filter((a) => a[0] !== "unread" && a[0] !== "edit").map((a) => [a[0], a[1], a[2]]));
  const m = sheet('<div class="mmh"><b>' + e(fr ? fr.textContent : "") + '</b><div class="muted">' + e(sj ? sj.textContent : "") + '</div></div><div class="mmenu">' +
    it.map((x) => '<button class="' + (x[0] === "del" ? "dng" : "") + '" data-mo="' + x[0] + '">' + ic(x[1]) + x[2] + "</button>").join("") + "</div>");
  m.querySelectorAll("[data-mo]").forEach((b) => (b.onclick = async () => {
    const op = b.dataset.mo; m.close();
    if (op === "open") return mailPage(r.dataset.mid, hk);
    if (op === "move") return moveSheet(r.dataset.mid, () => hk.gone());
    if (op === "flag" || op === "unflag") { try { await call("mymailact", { id: r.dataset.mid, op: op }); hk.flag(op === "flag"); hap("s"); } catch (x) { fail(x); } return; }
    return mailAct(r, op, role, hk);
  }));
}
// Новое письмо, ответ (re — id исходного) или пересылка (fwd — id; вложения перешлёт сервер)
function compose(o) {
  if (PREVIEW) return toast(NOPV, true);
  if (!myBox()) return toast("Сначала нужен почтовый ящик", true);
  o = o || {};
  // Черновик на устройстве: свой у нового письма, у ответа и пересылки каждого письма, у черновика из папки
  const ck = o.did ? ":d" + o.did : o.re ? ":r" + o.re : o.fwd ? ":f" + o.fwd : o.to ? null : "";
  const plain = ck !== null;
  const DK = "jm_draft_" + myBox() + (ck || "");
  let dr = null, did = o.did || "", sent = false, srvAt = "";
  if (plain && !o.did) try { dr = JSON.parse(localStorage.getItem(DK) || "null"); } catch (x) { dr = null; }
  if (dr && dr.did) did = dr.did;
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
  const cur = () => JSON.stringify({ to: T.value, cc: C.value, subj: J.value, text: X.value });
  const save = () => { if (!plain) return; clearTimeout(tm); tm = setTimeout(() => { try { localStorage.setItem(DK, JSON.stringify({ to: T.value, cc: C.value, subj: J.value, text: X.value, did: did })); } catch (x) { /* нет места */ } }, 400); };
  X.addEventListener("input", () => { grow(); save(); });
  for (const i of [T, C, J]) i.addEventListener("input", save);
  setTimeout(() => { grow(); if (!T.value) T.focus(); else { X.focus(); try { X.setSelectionRange(0, 0); } catch (x) { /* старый браузер */ } X.scrollTop = 0; } }, 320);
  if (dr && (dr.to || dr.text)) toast("Черновик восстановлен");
  const init = cur(); srvAt = o.did ? init : "";
  // Закрыли, не отправив: черновик — в папку «Черновики», чтобы продолжить с любого устройства
  pg.onclose = () => {
    if (sent) return;
    const v = cur(), has = /\S/.test(J.value + X.value);
    if (!has || v === srvAt || v === init) return;
    call0("mydraft", { to: T.value, cc: C.value, subj: J.value, text: X.value, did: did }).then((r) => {
      did = r.id; srvAt = v;
      if (plain) try { localStorage.setItem(DK, JSON.stringify({ to: T.value, cc: C.value, subj: J.value, text: X.value, did: did })); } catch (x) { /* нет места */ }
      toast("Сохранено в «Черновики»");
    }).catch(() => toast("Черновик сохранён только на этом устройстве"));
  };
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
      const r = await call("mysend", Object.assign({ to: T.value, cc: C.value, subj: J.value, text: X.value, re: o.re || "", fwd: o.fwd || "", did: did }, at ? { at: at } : {}));
      sent = true;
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
// Отчёт за месяц — тот же, что 1-го числа приходит в MAX; стрелками — другие месяцы
async function reportSheet(m) {
  let r;
  try { r = await call("adm_report", m ? { m: m } : {}); } catch (x) { return fail(x); }
  const sh = (d) => { const x = new Date(r.m + "-15"); x.setMonth(x.getMonth() + d); return x.getFullYear() + "-" + String(x.getMonth() + 1).padStart(2, "0"); };
  const nx = sh(1);
  const s = sheet('<div class="rph"><button class="sec ib" id="rpp" aria-label="Раньше">' + ic("chev", "back") + "</button><b>" + MON[Number(r.m.slice(5)) - 1] + " " + r.m.slice(0, 4) + '</b><button class="sec ib" id="rpn" aria-label="Позже"' + (nx > r.cur ? " disabled" : "") + ">" + ic("chev") + '</button></div><div class="rpt">' + botHtml(String(r.text || "").split("\n").slice(2).join("\n")) + "</div>");
  s.querySelector("#rpp").onclick = () => { s.close(); reportSheet(sh(-1)); };
  s.querySelector("#rpn").onclick = () => { s.close(); reportSheet(nx); };
}
// Правила для входящих: «если отправитель или тема содержит … — в папку, прочитанным, важным, в корзину»
const RACT = { move: "в папку", read: "отметить прочитанным", flag: "отметить важным", trash: "в корзину", other: "своё действие" };
async function rulesSheet(after) {
  let R, F;
  try { [R, F] = await Promise.all([call("myrules"), call("myfolders")]); } catch (x) { return fail(x); }
  const fl = F.folders.filter((x) => !["drafts", "sent", "trash", "junk"].includes(x.role));
  const fn = (id) => { const f = F.folders.find((x) => x.id === id); return f ? fnm(f) : "папку"; };
  const list = () => (R.rules.length ? R.rules.map((r) => '<div class="li" style="cursor:default"><span class="tic">' + ic(r.kind === "subj" ? "tag" : "user") + '</span><div class="t"><div class="a">' + (r.kind === "subj" ? "Тема" : "Отправитель") + " содержит «" + e(r.v) + '»</div><div class="muted">→ ' + (r.act === "move" ? "в «" + e(fn(r.to)) + "»" : RACT[r.act] || "") + '</div></div><button class="sec ib dz" data-rd="' + e(r.id) + '" title="Удалить" aria-label="Удалить">' + ic("trash") + "</button></div>").join("")
    : '<div class="muted" style="margin:4px 0 8px">Правил пока нет. Например: письма от «shop.ru» — в папку «Магазины», с темой «Отчёт» — отметить важным.</div>');
  const m = sheet("<h3>" + ic("sliders") + ' Правила для входящих</h3><div id="rlist">' + list() + "</div>" +
    '<div class="rform"><div class="lbl">Новое правило</div><div class="seg fit" id="rk"><button class="on" data-k="from">Отправитель</button><button data-k="subj">Тема</button></div>' +
    '<input id="rv" maxlength="120" placeholder="содержит: адрес, домен или слово" autocapitalize="off" spellcheck="false">' +
    '<select id="ra" data-t="Что сделать"><option value="move">Переложить в папку</option><option value="read">Отметить прочитанным</option><option value="flag">Отметить важным</option><option value="trash">Сразу в корзину</option></select>' +
    '<select id="rt" data-t="Папка">' + fl.map((x) => '<option value="' + e(x.id) + '">' + e(fnm(x)) + "</option>").join("") + "</select>" +
    '<div class="btns"><button id="radd">' + ic("plus") + 'Добавить правило</button></div><div class="muted">Правила срабатывают для новых писем и в почтовых программах тоже.</div></div>');
  let K = "from";
  const A = m.querySelector("#ra"), T = m.querySelector("#rt");
  m.querySelectorAll("#rk button").forEach((b) => (b.onclick = () => { K = b.dataset.k; m.querySelectorAll("#rk button").forEach((x) => x.classList.toggle("on", x === b)); m.querySelector("#rv").placeholder = K === "subj" ? "тема содержит слово или фразу" : "содержит: адрес, домен или слово"; }));
  A.onchange = () => { T.hidden = A.value !== "move"; };
  const bindDel = () => m.querySelectorAll("[data-rd]").forEach((b) => (b.onclick = async () => {
    if (!(await ask("Удалить это правило?"))) return;
    try { const r = await call("myrule", { op: "del", id: b.dataset.rd }); toast(r.message); R = await call("myrules"); m.querySelector("#rlist").innerHTML = list(); bindDel(); if (after) after(); } catch (x) { fail(x); }
  }));
  bindDel();
  m.querySelector("#radd").onclick = async () => {
    const v = m.querySelector("#rv").value.trim(), b = m.querySelector("#radd");
    if (!v) return toast("Укажите, что искать", true);
    if (A.value === "move" && !T.value) return toast("Выберите папку", true);
    b.disabled = true;
    try {
      const r = await call("myrule", { op: "add", kind: K, v: v, act: A.value, to: T.value });
      toast(r.message); hap("n", "success"); m.querySelector("#rv").value = "";
      R = await call("myrules"); m.querySelector("#rlist").innerHTML = list(); bindDel(); if (after) after();
    } catch (x) { fail(x); } finally { b.disabled = false; }
  };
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
  const withFl = (l) => { const i = l.findIndex((x) => x.role === "inbox"); if (i >= 0) l.splice(i + 1, 0, { id: "@flagged", name: "Отмеченные", role: "flagged", total: 0, unread: 0 }); return l; };
  try { FL = withFl((await call("myfolders")).folders.filter((x) => !x.sub || x.total)); } catch (x) { FL = []; }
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
    try { FL = withFl((await call("myfolders")).folders.filter((x) => !x.sub || x.total)); if (FL.length) { seg.style.display = ""; chips(); } } catch (x) { /* список останется прежним */ }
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
