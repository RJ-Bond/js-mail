// ---------- Мой ящик
// Пересылку и автоответ настраивают и из «Профиля»: после сохранения перерисовываем открытый экран, а не всегда главную
const mbRedraw = () => (TAB === "prof" ? vProf() : vMy());
function myFwd(d) {
  const s2 = sheet("<h3>" + ic("fwd") + " Пересылка</h3><input id=\"ft\" placeholder=\"адрес@пример.ру, через запятую\" value=\"" + e(d.fw) + '"><div class="muted" style="margin-top:6px">Копия письма остаётся в ящике.</div><div class="btns"><button id="fs">Сохранить</button></div>');
  s2.querySelector("#fs").onclick = async () => { const t = s2.querySelector("#ft").value.trim(); if (!t) return toast("Укажите адрес", true); try { await call("myfwd", { to: t }); toast("Пересылка включена"); s2.close(); mbRedraw(); } catch (x) { fail(x); } };
}
function myVac(d) {
  const s2 = sheet("<h3>" + ic("sun") + " Автоответ</h3><textarea id=\"vt\" placeholder=\"Я в отпуске до 10 января…\">" + e(d.vac.text) + '</textarea><div class="btns"><button id="vs">' + (d.vac.on ? "Сохранить" : "Включить") + "</button></div>");
  s2.querySelector("#vs").onclick = async () => { const t = s2.querySelector("#vt").value.trim(); if (!t) return toast("Напишите текст автоответа", true); try { await call("myvac", { on: true, text: t }); toast("Автоответ включён"); s2.close(); mbRedraw(); } catch (x) { fail(x); } };
}
// Письма, папки, устройства — общие помощники экрана «Мой ящик»
const FNAME = { snoozed: "Отложено", flagged: "Отмеченные", inbox: "Входящие", sent: "Отправленные", drafts: "Черновики", trash: "Корзина", junk: "Спам", archive: "Архив" };
// Папки без роли, но с привычным английским именем (их создают Thunderbird, Outlook, iPhone) — по-русски
const FALIAS = { "отложено": "snoozed", archive: "archive", archives: "archive", "sent items": "sent", "sent messages": "sent", "deleted items": "trash", "deleted messages": "trash", "junk e-mail": "junk", "junk email": "junk" };
const frole = (x) => x.role || FALIAS[String(x.name || "").trim().toLowerCase()] || "";
const fnm = (x) => FNAME[frole(x)] || x.name;
const FICON = { snoozed: "clock", flagged: "star", inbox: "in", sent: "send", drafts: "pen", trash: "trash", junk: "spam", archive: "pkg" };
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
// Вложение смотрим прямо в приложении: картинки — везде, PDF — на компьютере (в телефоне его откроет система)
const canView = (a) => !!a && a.size <= 26214400 && (/^image\/(png|jpeg|gif|webp)$/i.test(a.type || "") || (/^application\/pdf$/i.test(a.type || "") && wide() && !INMAX()));
function attView(url, a) {
  const img = /^image\//i.test(a.type || "");
  const pg = page('<div class="attv' + (img ? "" : " pdf") + '">' + (img ? '<img alt="" src="' + e(url) + '">' : '<iframe title="' + e(a.name) + '" src="' + e(url) + '"></iframe>') + '</div><div class="btns"><button class="sec" id="avd">' + ic("down") + "Скачать · " + fmtB(a.size) + "</button></div>", a.name || "Вложение");
  pg.querySelector("#avd").onclick = () => saveFile(url, a.name).catch(fail);
}
// Письмо как его сверстали: HTML в изолированной рамке (без скриптов, форм и встроенных окон).
// Картинки из интернета скрываются (imgs = false), пока их не разрешат: так отправитель не узнает о прочтении.
function mailClean(html, imgs, cids, dark) {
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
      if (!imgs && /^\s*(https?:)?\/\//i.test(src) && !ownUrl(src)) { el.removeAttribute("src"); el.setAttribute("data-hid", "1"); hid++; }
    }
    if (el.tagName === "A") { el.setAttribute("target", "_blank"); el.setAttribute("rel", "noopener noreferrer"); }
  });
  // Тёмную тему письма включаем сами (ниже): своя тёмная версия письма вместе с ней дала бы светлое на светлом
  doc.querySelectorAll("style").forEach((st) => { st.textContent = st.textContent.replace(/prefers-color-scheme\s*:\s*dark/gi, "max-width:0px").replace(/color-scheme\s*:[^;}]*/gi, "color-scheme:light"); });
  if (!imgs) doc.querySelectorAll("style").forEach((st) => { st.textContent = strip(st.textContent); });
  const css = "<style>html,body{margin:0;padding:0;background:#fff;color:#111;font:15px/1.5 -apple-system,Segoe UI,Roboto,Arial,sans-serif;word-wrap:break-word;overflow-wrap:anywhere}" +
    "body{padding:4px 2px}img{max-width:100%!important;height:auto!important}table{max-width:100%!important}img[data-hid]{display:inline-block;min-width:24px;min-height:12px;background:#eef0f6;border-radius:4px}" +
    "pre{white-space:pre-wrap}a{color:#4f46e5}</style>" +
    // Тёмная тема: письмо «негативом», картинки — как есть
    (dark ? "<style>html{background:#ececf1!important;filter:invert(1) hue-rotate(180deg)}img,video,picture,svg,[background],[style*=\"background-image\"]{filter:invert(1) hue-rotate(180deg)}</style>" : "");
  return { html: "<!DOCTYPE html><html><head><meta charset=\"utf-8\">" + css + (doc.head ? doc.head.innerHTML : "") + "</head><body>" + (doc.body ? doc.body.innerHTML : "") + "</body></html>", hid: hid };
}
// Картинки из интернета: по умолчанию сразу; «Скрывать до нажатия» в «Профиле» (PREF.mimg = "0") —
// тогда сразу только от доверенных отправителей (PREF.imok) и со своего сервера
const imgOk = (fe) => PREF.mimg !== "0" || (!!fe && (PREF.imok || []).includes(String(fe).toLowerCase()));
const ownUrl = (u) => { try { const h = new URL(u, location.href).hostname; return (!!(ME && ME.host) && h === ME.host) || h === location.hostname; } catch (x) { return false; } };
// Письмо шире экрана (рассылки часто свёрстаны жёстко под 600 пикселей): сначала сужаем то, что не помещается, — текст остаётся
// обычного размера; не помогло — уменьшаем письмо целиком, как другие почтовые программы. Прокручивать вбок не нужно
function mailNarrow(d) {
  const root = d.documentElement, W = root.clientWidth; if (!W || !d.body) return;
  if (d.fitW !== W) { d.fitW = W; d.body.style.zoom = ""; }
  const over = () => root.scrollWidth > W + 1;
  if (!over()) return;
  if (!d.body.style.zoom) {
    const wide = [...d.body.querySelectorAll("*")].map((x) => [x, x.getBoundingClientRect()]).filter((x) => x[1].width > W + 1 || (x[0].tagName === "IMG" && x[1].right > W + 1));
    for (const [x, r] of wide) {
      const img = x.tagName === "IMG", set = (k, v) => x.style.setProperty(k, v, "important");
      set("min-width", "0"); set("box-sizing", "border-box");
      // Проценты внутри таблицы картинку не сужают — только точная ширина: экран без полей по бокам
      set("max-width", img ? Math.round(Math.max(W * 0.6, W - 2 * Math.max(0, r.left))) + "px" : "100%");
      if (!img && (x.style.width || x.getAttribute("width"))) set("width", x.tagName === "TD" || x.tagName === "TH" ? "auto" : "100%");
    }
  }
  if (over()) d.body.style.zoom = String(Math.max(0.3, Math.floor((Number(d.body.style.zoom) || 1) * W / root.scrollWidth * 1000) / 1000));
}
function mailFrame(box, html, cids, fe) {
  let imgs = imgOk(fe);
  const draw = () => {
    const c = mailClean(html, imgs, cids, isDark() && PREF.mlight !== "1" && box.dataset.light !== "1");
    box.innerHTML = (c.hid && !imgs ? '<div class="mimg">' + ic("img") + '<span>Картинки из интернета скрыты — так отправитель не узнает, что вы открыли письмо</span><span class="mimb"><button class="sec" data-im="1">Показать</button>' +
        (fe ? '<button class="sec" data-im="2" title="' + e(fe) + '">Всегда от отправителя</button>' : "") + "</span></div>" : "") +
      '<iframe class="mfr" sandbox="allow-same-origin allow-popups allow-popups-to-escape-sandbox" referrerpolicy="no-referrer" title="Письмо"></iframe>';
    box.querySelectorAll("[data-im]").forEach((b) => (b.onclick = () => {
      if (b.dataset.im === "2") { const a = String(fe).toLowerCase(); PREF.imok = [a].concat((PREF.imok || []).filter((x) => x !== a)).slice(0, 300); savePrefs(); toast("Картинки от " + a + " будут показываться сразу"); }
      imgs = true; hap("s"); draw();
    }));
    const f = box.querySelector("iframe");
    // Высота рамки — по содержимому: письмо читается целиком, без второй полосы прокрутки внутри
    const fit = () => { try { const d = f.contentDocument; if (d && d.documentElement) { if (d.URL === "about:srcdoc") mailNarrow(d); f.style.height = Math.max(60, d.documentElement.scrollHeight, d.body ? d.body.getBoundingClientRect().height + 8 : 0) + "px"; } } catch (x) { /* недоступно */ } };
    // Настройка — как только готов текст письма, не дожидаясь картинок: «load» рамки ждёт их все,
    // и у рассылки с медленным сервером картинок письмо долго оставалось в маленькой рамке с прокруткой
    let doc0 = null;
    const setup = () => {
      let d = null; try { d = f.contentDocument; } catch (x) { return; }
      if (!d || d === doc0 || d.URL !== "about:srcdoc" || d.readyState === "loading" || !d.body) return;
      doc0 = d;
      fit();
      try {
        d.documentElement.style.overflowY = "hidden";
        // Картинка не загрузилась — её место тоже меняет высоту письма
        d.querySelectorAll("img").forEach((i) => { i.addEventListener("load", fit); i.addEventListener("error", fit); });
        [150, 600, 1500].forEach((t) => setTimeout(fit, t));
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
    };
    f.addEventListener("load", () => { setup(); fit(); });
    f.srcdoc = c.html;
    // Опрос, пока документ письма не разобран (обычно 1–2 шага); после — только «load» (перезагрузка рамки при переносе)
    let n = 0; const tk = setInterval(() => { setup(); if (doc0 || ++n > 60 || !f.isConnected) clearInterval(tk); }, 50);
  };
  box.redraw = draw;
  draw();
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
  snoozed: [["restore", "in", "Вернуть сейчас", "sec"], ["del", "trash", "Удалить", "sec"]],
  sent: [["del", "trash", "Удалить", "sec"]], drafts: [["edit", "pen", "Продолжить", ""], ["del", "trash", "Удалить", "sec"]],
  "": [["unread", "mail", "Непрочитанным", "sec"], ["spam", "spam", "Это спам", "sec"], ["del", "trash", "Удалить", "sec"]],
};
// «Имя <адрес>» → аватар, имя крупно, адрес мельче
function mWho(f, dsn, ok) {
  const mm = /^(.*?)\s*<([^>]+)>$/.exec(f || ""), nm = mm ? mm[1] : f || "", ad = mm ? mm[2] : "";
  return '<div class="mwho">' + (dsn ? '<span class="av avd">!</span>' : avatar(nm || ad, ad || nm)) + '<div style="min-width:0"><b>' + e(nm || ad || "без отправителя") + "</b>" + (ad && nm ? '<div class="muted">' + e(ad) + "</div>" : "") + (ok ? '<button type="button" class="mver" id="mver">' + ic("shield") + "Адрес подлинный</button>" : "") + "</div></div>";
}
// Подпись домена проверил наш сервер (верхний Authentication-Results — его), и ничего подозрительного нет
function mGenuine(m) {
  const a = m.auth || {}, h = String((ME && ME.host) || "").toLowerCase();
  return !m.dsn && a.dmarc === "pass" && !!h && a.srv === h && !["junk", "sent", "drafts"].includes(m.role) && !fakeWarn(m).length;
}
// Пустая правая колонка почты (широкий экран)
const mEmpty = () => '<div class="m3e">' + empty("mail", "Выберите письмо", "Нажмите на письмо в списке — оно откроется здесь.") + "</div>";
// «Имя <адрес>, адрес2» → [{n, e}]
function mPeople(s) {
  const out = [], re = /(?:"?([^",<]*?)"?\s*<([^>]+)>|([^\s,<>"]+@[^\s,<>"]+))/g;
  let x;
  while ((x = re.exec(String(s || "")))) out.push({ n: (x[1] || "").trim(), e: (x[2] || x[3] || "").trim() });
  return out;
}
const fmtFull = (iso) => { const t = isoTs(iso); return t ? new Date(t * 1000).toLocaleString(LANG === "en" ? "en-GB" : "ru-RU", { weekday: "short", day: "numeric", month: "long", year: "numeric", hour: "2-digit", minute: "2-digit" }) : ""; };
// Упомянули вложение, а файлов нет: «во вложении», «прикрепляю», «attached»… Цитата и пересланное не считаются
const attMiss = (t) => /(вложени[еийя]|прикрепл[яеиё]|прилага[юеё]|см\.?\s+файл|\battach(ed|ment)|\benclosed)/i.test(String(t || "").split(/\n-{5,} Пересланное письмо|\n[^\n]* пишет:\n|\n-- \n/)[0].split("\n").filter((l) => !/^>/.test(l)).join("\n"));
// Вложение: цвет по типу файла
const extOf = (n) => ((/\.([a-z0-9]{1,5})$/i.exec(n || "") || [])[1] || "").toLowerCase();
const extK = (n) => { const x = extOf(n); return x === "pdf" ? "pdf" : /^(docx?|odt|rtf|txt)$/.test(x) ? "doc" : /^(xlsx?|csv|ods)$/.test(x) ? "xls" : /^(pptx?|odp|key)$/.test(x) ? "ppt" : /^(zip|rar|7z|gz|tar)$/.test(x) ? "zip" : ""; };
// Правая колонка почты без письма: сводка (mailsPage кладёт свою в into.home)
// Телефон: шапка письма ушла вверх — тема и отправитель остаются строкой рядом с «Назад»
function mBarSubj(pg, m) {
  const cv = pg.querySelector(".mcov"), t = pg.querySelector(".pghd b"); if (!cv || !t || !window.IntersectionObserver) return;
  const p = mPeople(m.from)[0], o = new IntersectionObserver((l) => {
    const on = !l[0].isIntersecting && l[0].boundingClientRect.top < 0;
    if (on === t.classList.contains("mbs")) return;
    t.classList.toggle("mbs", on);
    t.innerHTML = on ? e(m.subj || "(без темы)") + "<small>" + e((p && (p.n || p.e)) || m.fe || "") + "</small>" : "Письмо";
  }, { root: pg, rootMargin: "-56px 0px 0px 0px" });
  o.observe(cv);
}
const paneHome = (into) => { if (into.home) into.home(); else into.innerHTML = mEmpty(); };
async function mailPage(id, hk) {
  if (PREVIEW) return toast(NOPV, true);
  hk = hk || {};
  const into = hk.into && hk.into.isConnected ? hk.into : null;
  const sk = into ? null : skPage(SK.letter(), "Письмо");
  if (into) { into.innerHTML = SK.letter(); into.dataset.mid = id; cwPlace(); }
  let m;
  try { m = await call("mymail", { id: id }); } catch (x) { if (sk) sk.close(true); else if (into) paneHome(into); return fail(x); }
  if (sk && sk.gone()) return;
  if (into && into.dataset.mid !== id) return;
  BC.seen(id);
  if (hk.seen) hk.seen();
  const body = m.text && /\S/.test(m.text) ? m.text : html2text(m.html);
  const ds = m.dsn;
  const acts = (MACT[m.role] || MACT[""]).slice();
  if (!["junk", "trash", "drafts"].includes(m.role)) acts.splice(acts.length - 1, 0, ["move", "folder", "В папку", "sec"]);
  if (["inbox", "", "archive"].includes(m.role) && !hk.snz) acts.splice(1, 0, ["snooze", "clock", "Напомнить", "sec"]);
  const self = (myBox() || "").toLowerCase();
  const others = (m.toe || []).concat(m.cce || []).filter((a) => a && a.toLowerCase() !== self && a.toLowerCase() !== (m.fe || "").toLowerCase());
  const canRe = !["drafts", "junk", "sent"].includes(m.role) && !!(m.rt || m.fe);
  // Компьютер и правая колонка: действия значками над письмом; телефон — панель внизу экрана
  const TB = !!into || wide();
  const RP = [].concat(canRe ? [["re", "reply", "Ответить"]] : [], canRe && others.length ? [["all", "rall", "Ответить всем"]] : [], m.role !== "drafts" ? [["fwd", "share", "Переслать"]] : []);
  const sib = (d) => (hk.sib ? hk.sib(d) : null);
  const tbtn = (k, v, icn, t, cls, dis) => '<button class="tbi' + (cls ? " " + cls : "") + '" data-' + k + '="' + v + '" title="' + t + '" aria-label="' + t + '"' + (dis ? " disabled" : "") + ">" + icn + "</button>";
  const star = '<button class="mstar' + (m.fl ? " on" : "") + '" id="mstar" title="' + (m.fl ? "Снять отметку" : "Отметить как важное") + '" aria-pressed="' + !!m.fl + '">' + ic("star") + "</button>";
  const moreB = '<button class="mstar" id="mmore" title="Ещё" aria-label="Ещё">' + ic("more") + "</button>";
  // Над письмом — главное; «Напомнить», «Непрочитанным», «Спам» — в «Ещё»
  const TBA = ["edit", "notspam", "restore", "move", "del"];
  const tool = TB ? '<div class="mtool">' + (into && into.dataset.back ? tbtn("bk", "1", ic("chev", "back"), "К списку писем") + '<i class="tsep"></i>' : "") +
      RP.map((r) => tbtn("rp", r[0], ic(r[1]), r[2])).join("") + (RP.length ? '<i class="tsep"></i>' : "") +
      acts.filter((a) => TBA.includes(a[0])).map((a) => (a[0] === "edit" ? '<button class="mted" data-op="edit">' + ic("pen") + a[2] + "</button>" : tbtn("op", a[0], ic(a[1]), a[2], a[0] === "del" ? "dz" : ""))).join("") +
      '<span class="tsp"></span>' + (hk.sib ? tbtn("nv", "-1", ic("chev", "back"), "Предыдущее письмо", "", !sib(-1)) + tbtn("nv", "1", ic("chev"), "Следующее письмо", "", !sib(1)) : "") + star + moreB + "</div>" : "";
  // Шапка: отправитель и дата в одну строку, «Кому: мне» — раскрывается во всех получателей
  const ppl = mPeople(m.to).concat(mPeople(m.cc)), pnm = (p) => (p.e.toLowerCase() === self ? "мне" : p.n || p.e);
  const shortTo = ppl.slice(0, 2).map(pnm).join(", ") + (ppl.length > 2 ? " и ещё " + (ppl.length - 2) : "");
  const hdr = '<div class="mhd"><div class="mhr">' + mWho(m.from, ds, mGenuine(m)) + '<span class="mdt" title="' + e(fmtFull(m.ts)) + '">' + e(fmtDT(m.ts)) + "</span></div>" +
    (ppl.length ? '<button class="mto" id="mto" aria-expanded="false"><span class="k">Кому:</span> <span class="mtn">' + e(shortTo) + "</span>" + ic("chev", "dn") + "</button>" +
      '<div class="mtoa" id="mtoa" hidden>' + (m.to ? '<div><span class="k">Кому</span> ' + e(m.to) + "</div>" : "") + (m.cc ? '<div><span class="k">Копия</span> ' + e(m.cc) + "</div>" : "") +
      '<div><span class="k">Дата</span> ' + e(fmtFull(m.ts)) + "</div></div>" : "") + "</div>";
  // Вложения — карточками под текстом, над ним — одна строка, ведущая к ним: у картинок миниатюры, у документов — цветной значок типа
  const A = m.att || [], isIm = (a) => /^image\/(png|jpeg|gif|webp)$/i.test(a.type || "");
  // Документы — строками в ряд, крупно — только картинки
  const attC = (big) => { const h = A.map((a, i) => (isIm(a) !== big ? "" : '<button class="mac' + (big ? " im" : "") + '" data-att="' + i + '" title="' + e(a.name) + " · " + fmtB(a.size) + '">' +
      '<span class="mth' + (isIm(a) ? "" : " k" + (extK(a.name) || "x")) + '"' + (isIm(a) && a.size <= 5242880 ? ' data-th="' + i + '"' : "") + ">" + (isIm(a) ? ic("img") : "<b>" + e((extOf(a.name) || "файл").slice(0, 4).toUpperCase()) + "</b>") + "</span>" +
      '<span class="mat"><b>' + e(a.name) + "</b><small>" + fmtB(a.size) + "</small></span></button>")).join(""); return h ? '<div class="matg' + (big ? " big" : "") + '">' + h + "</div>" : ""; };
  // Над вложениями — сколько их и «Скачать все»: не нужно искать кнопку под фотографиями
  const attH = A.length ? '<div class="matt" id="matt">' + (A.length > 1 ? '<div class="math"><b>' + A.length + " " + plural(A.length, "вложение", "вложения", "вложений") + '</b><small class="muted">' + fmtB(A.reduce((s, a) => s + (a.size || 0), 0)) + "</small>" + (INMAX() ? "" : '<button class="lnkb" id="mall">' + ic("down") + "Скачать все</button>") + "</div>" : "") +
    attC(false) + attC(true) + "</div>" : "";
  const attS = A.length ? '<button class="mats" id="mats">' + ic("clip") + "<span>" + (A.length > 1 ? A.length + " " + plural(A.length, "файл", "файла", "файлов") : e(A[0].name)) + " · " + fmtB(A.reduce((s, a) => s + (a.size || 0), 0)) + "</span>" + ic("chev", "dn") + "</button>" : "";
  // Возможная подделка — красная полоса над письмом
  const fw = fakeWarn(m);
  const fakeH = fw.length ? '<div class="mfake" role="alert"><span class="mfi">' + ic("shield") + '</span><div><b>Осторожно: возможно, письмо поддельное</b><ul>' + fw.map((x) => "<li>" + e(x) + "</li>").join("") + '</ul><div class="muted">Не переходите по ссылкам, не открывайте вложения и не вводите пароль. Сомневаетесь — свяжитесь с отправителем другим способом.</div></div></div>' : "";
  // Недоставленное письмо: понятная причина, кому, и «отправить снова»
  const dsnH = ds ? '<div class="card mdsn ' + (ds.temp ? "st-warn" : "st-bad") + '"><div class="mdsh"><span class="mdsi">' + ic(ds.temp ? "clock" : "ban") + "</span><div><b>" + (ds.temp ? "Письмо пока не доставлено" : "Ваше письмо не доставлено") + '</b><div class="muted">' + e(ds.why) + "</div></div></div>" +
      (ds.rcpt && ds.rcpt.length ? '<div class="mdsr"><span class="k">Кому</span>' + ds.rcpt.map((a) => '<span class="mdsc">' + e(a) + "</span>").join("") + "</div>" : "") +
      (ds.subj ? '<div class="mdsr"><span class="k">Тема</span><span>' + e(ds.subj) + "</span></div>" : "") +
      (!ds.temp && ds.rcpt && ds.rcpt.length ? '<div class="btns"><button id="mdfix">' + ic("pen") + (["user", "domain"].includes(ds.kind) ? "Исправить адрес и отправить снова" : "Отправить снова") + "</button></div>" : ds.temp ? '<div class="muted mdsn2">Делать ничего не нужно — сервер сам попробует ещё раз.</div>' : "") +
      (ds.line ? '<details class="mdsd"><summary>Ответ сервера получателя</summary><div class="dsnl">' + e(ds.line) + "</div></details>" : "") + "</div>" : "";
  // Быстрый ответ внизу письма
  const rn = (() => { const p = mPeople(m.from)[0]; return m.rt && m.rt.toLowerCase() !== (m.fe || "").toLowerCase() ? m.rt : p ? p.n || p.e : m.fe || ""; })();
  const qrIdle = '<button class="mqb" id="mqb">' + ic("reply") + "<span>Ответить: " + e(rn) + "…</span></button>";
  // Телефон: главные действия — внизу, остальные — в «Ещё»
  const ALL = RP.map((r) => ["rp", r[0], r[1], r[2]]).concat(acts.map((a) => ["op", a[0], a[1], a[2]]));
  const PRI = ["re", "edit", "notspam", "restore", "fwd", "move", "del"];
  const bb = TB ? [] : ALL.filter((x) => PRI.includes(x[1])).sort((a, b) => PRI.indexOf(a[1]) - PRI.indexOf(b[1])).slice(0, 4);
  const rest = TB ? acts.filter((a) => !TBA.includes(a[0])).map((a) => ["op", a[0], a[1], a[2]]) : ALL.filter((x) => !bb.includes(x));
  const bbar = TB ? "" : '<div class="mbb">' + bb.map((x) => '<button data-' + x[0] + '="' + x[1] + '"' + (x[1] === "del" ? ' class="dz"' : "") + ">" + ic(x[2]) + "<span>" + e(x[3] === "Удалить навсегда" ? "Насовсем" : x[3]) + "</span></button>").join("") +
    '<button data-mm="1">' + ic("more") + "<span>Ещё</span></button></div>";
  const pg_html = dsnH +
    '<div class="card mrc">' + tool + '<div class="mcov" style="--av:' + avTone(m.fe || m.from || "") + '">' + (TB ? '<h3 class="msubj">' + e(m.subj || "(без темы)") + "</h3>" : '<div class="msh"><h3 class="msubj">' + e(m.subj || "(без темы)") + "</h3>" + star + moreB + "</div>") + hdr + "</div>" + fakeH +
    (m.unsub ? '<div class="unsub">' + ic("mail") + '<span>Это рассылка · <a href="#" id="msubs">все рассылки</a></span><button class="sec" id="munsub">Отписаться</button></div>' : "") +
    attS +
    (m.html && /\S/.test(m.html) ? '<div class="mhtml" id="mhtml"></div>' : '<div class="mbody">' + (body ? linkify(body) : '<span class="muted">Текста нет — только вложения.</span>') + "</div>") +
    (m.trunc ? '<div class="muted" style="margin-top:10px">Письмо длинное — здесь его начало. Целиком — в почтовой программе.</div>' : "") +
    attH +
    (canRe ? '<div class="mqr" id="mqr">' + qrIdle + "</div>" : "") + "</div>" +
    (m.thr && m.thr.length ? '<div class="card"><h2>' + ic("list") + " В переписке ещё " + m.thr.length + "</h2>" + m.thr.slice().reverse().map((t) => '<div class="li thr' + (t.seen ? "" : " new") + '" data-thr="' + e(t.id) + '"><span class="tic">' + ic("mail") + '</span><div class="t"><div class="a">' + e(t.from || "без отправителя") + ' <span class="muted">· ' + ago(isoTs(t.ts)) + '</span></div><div class="muted">' + e(pvClean(t.prev) || "…") + "</div></div>" + ic("chev", "chev") + "</div>").join("") + "</div>" : "") +
    bbar;
  let pg;
  if (into) {
    into.innerHTML = '<div class="pgc" style="padding:0">' + pg_html + "</div>"; into.scrollTop = 0;
    into.close = () => { paneHome(into); delete into.dataset.mid; if (into.onshut) into.onshut(); if (hk.closed) hk.closed(); };
    pg = into;
    if (into.onopen) into.onopen(id);
  } else {
    sk.close(true);
    pg = page(pg_html, "Письмо", true);
    if (!TB) { pg.classList.add("mrd"); mBarSubj(pg, m); }
  }
  const body0 = body || "";
  const qhead = fmtDT(m.ts) + ", " + (m.from || "");
  const quote = "\n\n" + qhead + " пишет:\n" + body0.split("\n").slice(0, 300).map((l) => "> " + l).join("\n");
  const qto = m.rt || m.fe, qsj = (/^(re|ответ)[:.]/i.test(m.subj || "") ? "" : "Re: ") + (m.subj || "");
  const acc = SHBOX || "";
  // Кому пришло письмо — ответ уйдёт от того же адреса, если это псевдоним ящика
  const rcv = (m.toe || []).concat(m.cce || []).map((x) => String(x).toLowerCase());
  const doRp = (k) => {
    const sj = m.subj || "";
    if (k === "fwd") return compose({ subj: (/^(fwd?|пересл)[:.]/i.test(sj) ? "" : "Fwd: ") + sj, fwd: id, natt: A.length, acc: acc, rcv: rcv,
      text: "\n\n---------- Пересланное письмо ----------\nОт: " + (m.from || "") + "\nДата: " + fmtDT(m.ts) + "\nТема: " + sj + (m.to ? "\nКому: " + m.to : "") + "\n\n" + body0 });
    compose({ to: qto, cc: k === "all" ? others.join(", ") : "", re: id, subj: qsj, acc: acc, rcv: rcv, text: quote });
  };
  pg.querySelectorAll("[data-rp]").forEach((b) => (b.onclick = () => doRp(b.dataset.rp)));
  const hb = pg.querySelector("#mhtml");
  if (hb) mailFrame(hb, m.html, m.cids || {}, m.fe || "");
  // Соседние письма списка: стрелки в шапке, J/K, на телефоне — свайп по письму
  const go = (d) => {
    const r = sib(d);
    if (!r) return toast(d > 0 ? "Это последнее письмо в списке" : "Это первое письмо в списке");
    hap("s");
    if (!into) pg.close(true);
    r.click();
    if (into && r.scrollIntoView) r.scrollIntoView({ block: "nearest" });
  };
  pg.mnav = go;
  pg.querySelectorAll("[data-nv]").forEach((b) => (b.onclick = () => go(Number(b.dataset.nv))));
  const bk = pg.querySelector("[data-bk]");
  if (bk) bk.onclick = () => into.close();
  if (!TB && hk.sib && "ontouchstart" in window) {
    const c = pg.querySelector(".pgc");
    let x0 = 0, y0 = 0, dx = 0, md = "";
    c.addEventListener("touchstart", (ev) => { x0 = ev.touches[0].clientX; y0 = ev.touches[0].clientY; dx = 0; md = ev.target.closest && ev.target.closest(".matt,.mbb,.mqr,pre") ? "n" : ""; }, { passive: true });
    c.addEventListener("touchmove", (ev) => {
      const mx = ev.touches[0].clientX - x0, my = ev.touches[0].clientY - y0;
      if (!md) md = Math.abs(mx) > 14 && Math.abs(mx) > Math.abs(my) * 1.6 ? "x" : Math.abs(my) > 12 ? "y" : "";
      if (md !== "x") return;
      dx = mx; c.style.transition = "none"; c.style.transform = "translateX(" + Math.round(dx * 0.35) + "px)"; c.style.opacity = String(1 - Math.min(0.35, Math.abs(dx) / 700));
    }, { passive: true });
    c.addEventListener("touchend", () => {
      c.style.transition = ""; c.style.transform = ""; c.style.opacity = "";
      if (md === "x" && Math.abs(dx) > 90) go(dx < 0 ? 1 : -1);
    });
  }
  // Важное: звезда у темы
  const sb = pg.querySelector("#mstar");
  sb.onclick = async () => {
    const on = !sb.classList.contains("on");
    sb.classList.toggle("on", on); sb.setAttribute("aria-pressed", on); hap("s"); if (on) starFx(sb);
    try { await call("mymailact", { id: id, op: on ? "flag" : "unflag" }); m.fl = on; if (hk.flag) hk.flag(on); } catch (x) { sb.classList.toggle("on", !on); fail(x); }
  };
  if (pg.querySelector("#mver")) pg.querySelector("#mver").onclick = () => toast("Письмо действительно отправил " + ((m.fe || "").split("@")[1] || "этот домен") + ": подпись домена проверена");
  // Все получатели
  const mt = pg.querySelector("#mto");
  if (mt) mt.onclick = () => { const a = pg.querySelector("#mtoa"), o = a.hidden; a.hidden = !o; mt.setAttribute("aria-expanded", o); mt.classList.toggle("on", o); hap("s"); };
  // Отписка: ссылка из письма открывается в браузере, mailto — готовое письмо отправителю рассылки
  const ub = pg.querySelector("#munsub");
  if (ub) ub.onclick = () => unsubGo(m.unsub);
  const sl = pg.querySelector("#msubs");
  if (sl) sl.onclick = (ev) => { ev.preventDefault(); subsPage(); };
  // Действия с письмом
  const doOp = async (op, b) => {
    if (op === "move") return moveSheet(id, () => { if (hk.gone) hk.gone(); pg.close(); });
    if (op === "snooze") return snoozeAsk([id], () => { if (hk.gone) hk.gone(); pg.close(); });
    if (op === "edit") { if (!into) pg.close(); return compose({ to: (m.toe || []).join(", "), cc: (m.cce || []).join(", "), subj: m.subj || "", text: body0, html: m.html || "", did: id, fwd: A.length ? id : "", natt: A.length, acc: acc }); }
    if (op === "del" && (m.role === "trash" || m.role === "junk") && !(await dangerAsk({ title: "Удалить письмо навсегда?", text: "Вернуть его не получится.", list: [{ from: m.from || m.fe, subj: m.subj, ts: m.ts }], info: m.size ? "Освободится " + fmtB(m.size) : "" }))) return;
    if (b) b.disabled = true;
    try {
      const r = await call("mymailact", { id: id, op: op });
      hap("s"); toast(r.message, false, r.gone ? mailUndo(id, op, m.role, hk) : null);
      if (r.gone) { if (hk.gone) hk.gone(); } else if (op === "unread" && hk.unread) hk.unread();
      pg.close();
    } catch (x) { fail(x); if (b) b.disabled = false; }
  };
  pg.querySelectorAll("[data-op]").forEach((b) => (b.onclick = () => doOp(b.dataset.op, b)));
  // «Ещё»: на телефоне — действия, не уместившиеся внизу; адресная книга, блокировка, правило, светлое письмо
  const moreMenu = () => {
    const fe = (m.fe || "").toLowerCase(), nm = (/^(.*?)\s*</.exec(m.from || "") || [])[1] || "";
    const hb2 = pg.querySelector("#mhtml");
    const it = rest.map((x) => [x[0] + ":" + x[1], x[2], x[3]])
      .concat(fe ? [["book", "user", "В адресную книгу"]] : [])
      .concat(fe && !["sent", "drafts"].includes(m.role) ? [["rule", "sliders", "Правило для этого отправителя"], ["block", "ban", "Заблокировать отправителя"]] : [])
      .concat(hb2 && isDark() && PREF.mlight !== "1" ? [["light", "sun", hb2.dataset.light === "1" ? "Тёмное письмо" : "Светлое письмо"]] : []);
    const s = sheet('<div class="mmh"><b>' + e(m.subj || "(без темы)") + '</b><div class="muted">' + e(m.from || "") + '</div></div><div class="mmenu">' + it.map((x) => '<button data-mx="' + x[0] + '"' + (x[0] === "op:del" ? ' class="dng"' : "") + ">" + ic(x[1]) + e(x[2]) + "</button>").join("") + "</div>");
    s.querySelectorAll("[data-mx]").forEach((b) => (b.onclick = () => {
      const op = b.dataset.mx; s.close();
      if (op.startsWith("rp:")) return doRp(op.slice(3));
      if (op.startsWith("op:")) return doOp(op.slice(3), null);
      if (op === "book") return bookSheet({ e: fe, n: nm });
      if (op === "rule") return rulesSheet(null, { kind: "from", v: fe });
      if (op === "block") return blockSender(fe, async () => { if (m.role !== "junk") { try { await call("mymailact", { id: id, op: "spam" }); if (hk.gone) hk.gone(); pg.close(); } catch (x) { fail(x); } } });
      if (op === "light") { hb2.dataset.light = hb2.dataset.light === "1" ? "" : "1"; hb2.redraw(); }
    }));
  };
  pg.querySelector("#mmore").onclick = moreMenu;
  pg.querySelectorAll("[data-mm]").forEach((b) => (b.onclick = moreMenu));
  // Другие письма переписки
  pg.querySelectorAll("[data-thr]").forEach((r) => (r.onclick = () => mailPage(r.dataset.thr, into ? hk : {})));
  // Вложения: миниатюры картинок (ссылки живут 15 минут — потом берём новые)
  const TH = {};
  const attUrl = async (i) => { const t = TH[i]; if (t && Date.now() - t.t < 600000) return t.u; const x = await call("myatt", { id: id, n: i }); TH[i] = { u: x.url, t: Date.now() }; return x.url; };
  [...pg.querySelectorAll("[data-th]")].slice(0, 8).forEach((s) => {
    const i = Number(s.dataset.th);
    call0("myatt", { id: id, n: i }).then((x) => {
      TH[i] = { u: x.url, t: Date.now() };
      if (!s.isConnected) return;
      const im = new Image(); im.alt = ""; im.decoding = "async";
      im.onload = () => { s.innerHTML = ""; s.appendChild(im); s.classList.add("ok"); };
      im.src = x.url;
    }).catch(() => null);
  });
  pg.querySelectorAll("[data-att]").forEach((r) => (r.onclick = async () => {
    const a = A[Number(r.dataset.att)];
    if (a && a.size > MAXATT) return toast("Файл больше 25 МБ — откройте его в почтовой программе", true);
    r.classList.add("busy");
    try { const u = await attUrl(Number(r.dataset.att)); if (canView(a)) attView(u, a); else await saveFile(u, a ? a.name : ""); } catch (y) { fail(y); } finally { r.classList.remove("busy"); }
  }));
  const ms = pg.querySelector("#mats");
  // Вложения и так видны на экране — строка над письмом не нужна
  if (ms) { const r = pg.querySelector("#matt").getBoundingClientRect(), vb = (into || document.documentElement).getBoundingClientRect(); ms.hidden = !m.html && r.height > 0 && r.top + 60 < Math.min(into ? vb.bottom : innerHeight - 70, innerHeight); }
  if (ms) ms.onclick = () => { pg.querySelector("#matt").scrollIntoView({ behavior: RMO() ? "auto" : "smooth", block: "center" }); hap("s"); };
  const ma = pg.querySelector("#mall");
  if (ma) ma.onclick = async () => {
    ma.disabled = true; let n = 0;
    for (let i = 0; i < A.length; i++) {
      if (A[i].size > MAXATT) continue;
      try { await saveFile(await attUrl(i), A[i].name); n++; } catch (y) { fail(y); }
    }
    ma.disabled = false;
    if (n) toast("Скачано файлов: " + n);
  };
  // Недоставленное: исходное письмо ищем в «Отправленных» по теме и открываем заново — адрес можно поправить
  const df = pg.querySelector("#mdfix");
  if (df) df.onclick = async () => {
    df.disabled = true;
    let o = null, oid = "";
    try {
      if (ds.subj) {
        const sf = ((await call("myfolders")).folders || []).find((x) => frole(x) === "sent");
        if (sf) {
          const L = (await call("mymails", { pos: 0, box: sf.id, q: ds.subj })).list || [];
          const x = L.find((y) => y.subj === ds.subj) || L[0];
          if (x) { o = await call("mymail", { id: x.id }); oid = x.id; }
        }
      }
    } catch (x) { o = null; }
    df.disabled = false;
    const t = o ? ((o.text && /\S/.test(o.text) ? o.text : html2text(o.html || "")) || "").split(/\n-- \n/)[0] : "";
    compose({ to: (ds.rcpt || []).join(", "), subj: o ? o.subj || "" : ds.subj || "", text: t, fwd: o && (o.att || []).length ? oid : "", natt: o ? (o.att || []).length : 0, acc: acc });
    toast(o ? "Проверьте адрес и нажмите «Отправить»" : "Исходное письмо не нашлось — допишите текст");
  };
  // Быстрый ответ: строка внизу письма раскрывается в небольшой редактор
  const qw = pg.querySelector("#mqr");
  const qidle = () => { if (!qw) return; qw.classList.remove("on"); qw.innerHTML = qrIdle; qw.querySelector("#mqb").onclick = () => qopen(""); };
  const qopen = (txt) => {
    qw.classList.add("on");
    qw.innerHTML = '<div class="mqh">' + ic("reply") + "<span>Ответ: <b>" + e(rn) + '</b></span><button class="lnk" data-qx="full" title="Оформление, копия и файлы">Развернуть</button></div>' +
      '<div class="ced mqt" contenteditable="true" role="textbox" aria-multiline="true" aria-label="Ваш ответ" data-ph="Ваш ответ…"></div>' +
      '<div class="btns"><button id="mqs" title="Ctrl+Enter">' + ic("send") + 'Отправить</button><button class="sec" data-qx="x">Отмена</button></div>';
    const t = qw.querySelector(".mqt");
    t.innerHTML = txt ? txt2html(txt) : "";
    const emp = () => t.classList.toggle("emp", !t.textContent.trim());
    emp(); t.addEventListener("input", emp);
    t.addEventListener("keydown", (ev) => {
      if (ev.key === "Enter" && (ev.ctrlKey || ev.metaKey)) { ev.preventDefault(); qw.querySelector("#mqs").click(); }
      else if (ev.key === "Escape" && !t.textContent.trim()) { ev.stopPropagation(); qidle(); }
    });
    setTimeout(() => { t.focus(); if (t.scrollIntoView) t.scrollIntoView({ block: "nearest", behavior: RMO() ? "auto" : "smooth" }); }, 30);
    qw.querySelector('[data-qx="x"]').onclick = qidle;
    qw.querySelector('[data-qx="full"]').onclick = () => { const v = edToText(t.innerHTML); qidle(); compose({ to: qto, re: id, subj: qsj, acc: acc, rcv: rcv, text: (v ? v : "") + quote }); };
    qw.querySelector("#mqs").onclick = () => qsend(edToText(t.innerHTML).trim());
  };
  const qsend = async (txt) => {
    if (!txt) return toast("Напишите ответ", true);
    if (attMiss(txt) && !(await ask("Отправить без вложения? В ответе говорится о файле, но он не прикреплён. Прикрепить можно в полном редакторе — «Развернуть»."))) return;
    const a = Object.assign({ to: qto, cc: "", subj: qsj, text: txt + quote, html: "", re: id, fwd: "", did: "", up: [] }, acc ? { acc: acc } : {});
    const back = () => { if (qw && qw.isConnected) qopen(txt); else compose({ to: qto, re: id, subj: qsj, acc: acc, rcv: rcv, text: txt + quote }); };
    qidle();
    let done = false;
    const send = async () => {
      if (done) return; done = true; PEND.delete(send);
      try { await call("mysend", a); hap("n", "success"); toast("Ответ отправлен"); } catch (x) { fail(x); back(); }
    };
    send.args = a; send.cancel = () => { done = true; PEND.delete(send); };
    PEND.add(send);
    const tm = setTimeout(send, 5300);
    hap("s");
    toast("Ответ уходит…", false, async () => { if (done) throw new Error("Ответ уже отправлен"); done = true; PEND.delete(send); clearTimeout(tm); back(); });
  };
  qidle();
}
// Начало письма без служебного: ссылки-разметки [текст](адрес) → текст, голые адреса и
// «Если письмо не отображается…» убираются — остаётся то, что читается
function pvClean(t) {
  // Превью обрезано сервером: ссылка «[текст](адр…» без конца — тоже оставляем только текст
  return String(t || "").replace(/\[([^\]]*)\]\((?:https?:|mailto:)[^)]*\)/gi, "$1").replace(/\[([^\]\n]*)\]\([^)]*$/, "$1").replace(/\[([^\]\n]*)$/, "$1").replace(/<?\bhttps?:\/\/\S+>?/gi, " ")
    .replace(/^\s*(если|if)\s[^.!?]{0,60}(не\s*отобража|не\s*видн|display|view)[^.!?]*[.!?]?/gi, " ").replace(/[\u200b-\u200f\u034f\u00ad]+/g, "")
    // Невидимые знаки-распорки, линейки из звёздочек и чёрточек, пустые скобки — мусор из писем-рассылок
    .replace(/[\u115f\u1160\u17b4\u17b5\u180e\u2060-\u2064\u2800\u3164\uffa0]+/g, " ").replace(/([*_=~#•·—–-])(?:\s*\1){3,}/g, " ").replace(/\(\s*\)|\[\s*\]|<\s*>/g, " ")
    .replace(/\s{2,}/g, " ").trim();
}
// Строка письма; to — показывать получателя (для «Отправленных» и «Черновиков»)
// Фото коллег из MAX (ME.phs: адрес → картинка) — для писем со своего сервера
// Признаки подделки: проверка отправителя не прошла (DMARC), письмо «от вашего домена» с чужого сервера,
// адрес в имени не совпадает с настоящим, домен похож на ваш, имя банка или службы — с чужого домена
const FAKEB = [[/сбер|sber/, /(^|\.)sber(bank)?\.(ru|com)$/, "Сбер"], [/госуслуг|gosuslug/, /(^|\.)gosuslugi\.ru$/, "Госуслуги"], [/тинькофф|tinkoff|т-банк|t-bank/, /(^|\.)(tinkoff|tbank)\.ru$/, "Т-Банк"],
  [/\bвтб\b|\bvtb\b/, /(^|\.)vtb\.(ru|com)$/, "ВТБ"], [/альфа.?банк|alfa.?bank/, /(^|\.)alfabank\.(ru|com)$/, "Альфа-Банк"], [/почта росси/, /(^|\.)pochta\.ru$/, "Почта России"],
  [/налогов|\bфнс\b/, /(^|\.)nalog\.(gov\.)?ru$/, "ФНС"], [/яндекс|yandex/, /(^|\.)(yandex\.[a-z]+|ya\.ru)$/, "Яндекс"], [/озон|\bozon\b/, /(^|\.)ozon\.(ru|com)$/, "Ozon"],
  [/wildberries|вайлдберриз/, /(^|\.)(wildberries|wb)\.ru$/, "Wildberries"], [/\bapple\b|icloud/, /(^|\.)(apple|icloud)\.com$/, "Apple"], [/paypal/, /(^|\.)paypal\.com$/, "PayPal"],
  [/microsoft|outlook/, /(^|\.)(microsoft|outlook|live|office)\.com$/, "Microsoft"], [/\bgoogle\b|gmail/, /(^|\.)(google|gmail|youtube)\.com$/, "Google"]];
const dNorm = (d) => d.replace(/rn/g, "m").replace(/0/g, "o").replace(/[1l|]/g, "i").replace(/vv/g, "w");
function dNear(a, b) {
  if (a === b || a.length < 5) return false;
  if (dNorm(a) === dNorm(b)) return true;
  if (Math.abs(a.length - b.length) > 2) return false;
  const p = Array.from({ length: b.length + 1 }, (_, j) => j);
  for (let i = 1; i <= a.length; i++) { let q = p[0]; p[0] = i; for (let j = 1; j <= b.length; j++) { const t = p[j]; p[j] = Math.min(p[j] + 1, p[j - 1] + 1, q + (a[i - 1] === b[j - 1] ? 0 : 1)); q = t; } }
  return p[b.length] <= 2;
}
function fakeWarn(m) {
  const fe = String(m.fe || "").toLowerCase(), fd = fe.split("@")[1] || "", a = m.auth || {}, W = [];
  if (!fd || ["sent", "drafts"].includes(m.role)) return W;
  const own = (ME && ME.mdoms) || [], isOwn = own.some((d) => fd === d || fd.endsWith("." + d));
  const nm = String(m.from || "").replace(/\s*<[^>]*>\s*$/, "").toLowerCase();
  if (a.dmarc === "fail") W.push("Отправитель не подтверждён: домен " + fd + " не разрешает отправлять письма с сервера, откуда оно пришло (DMARC)");
  else if (isOwn && /^(fail|softfail)$/.test(a.spf || "") && a.dkim !== "pass") W.push("Письмо «от вашего домена» " + fd + " пришло с чужого сервера");
  const ne = (nm.match(/[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}/) || [])[0];
  if (ne && ne !== fe) W.push("В имени отправителя написано " + ne + ", а на самом деле письмо с адреса " + fe);
  if (!isOwn) { const lk = own.find((d) => dNear(fd, d)); if (lk) W.push("Домен " + fd + " похож на ваш " + lk + ", но это другой домен"); }
  const b = FAKEB.find((x) => x[0].test(nm) && !x[1].test(fd));
  if (b) W.push("В имени — «" + b[2] + "», но письмо не с его адреса (" + fd + ")");
  return W;
}
const mailAv = (x, to) => '<span class="avw">' + (x.dsn ? '<span class="av avd">!</span>' : avatar(to ? x.to : x.from, to ? x.te || x.to : x.fe || x.from, ((ME && ME.phs) || {})[to ? x.te : x.fe])) + '<span class="md"></span></span>';
// o.fn — имя папки по id (поиск во всех папках, «Отмеченные»): у строки появляется значок папки
// Время письма — везде одинаково: сегодня — часы, вчера — «вчера», раньше — дата; точное — в подсказке
const MOS = ["янв", "фев", "мар", "апр", "мая", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"];
function mtime(iso) {
  const t = isoTs(iso); if (!t) return "";
  const d = new Date(t * 1000), n = new Date(), t0 = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime() / 1000;
  return t >= t0 ? hhmm(d) : t >= t0 - 86400 ? "вчера" : d.getFullYear() === n.getFullYear() ? d.getDate() + " " + MOS[d.getMonth()] : fmtD(t);
}
const mailRow = (x, to, o) => '<div class="ml' + (x.seen ? "" : " new") + '" data-mid="' + e(x.id || "") + '" data-fe="' + e(x.fe || "") + '" data-ts="' + isoTs(x.ts) + '">' + mailAv(x, to) + '<div class="t"><div class="mf"><span>' + (to ? "Кому: " + e(x.to || "—") + (x.more ? " и др." : "") : e(x.from || "без отправителя")) + '</span>' + (x.snz ? '<span class="snz" title="Вернётся во «Входящие»">' + ic("clock") + whenTxt(x.snz * 1000) + "</span>" : '<span class="muted mtm" title="' + e(fmtFull(x.ts)) + '">' + mtime(x.ts) + "</span>") + "</div>" +
  '<div class="ms">' + (x.dsn ? '<span class="dsn">не доставлено</span>' : "") + (x.fl ? '<span class="mfl" title="Важное">' + ic("star") + "</span>" : "") + (x.att ? '<span title="Есть вложения">' + ic("clip", "att") + "</span>" : "") + e(x.subj || "(без темы)") + (x.tn > 1 ? ' <span class="tnb" title="Писем в переписке">' + x.tn + "</span>" : "") +
  (x.sz >= 2097152 && !(o && o.at) ? ' <span class="msz" title="Большое вложение">' + fmtB(x.sz) + "</span>" : "") + (o && o.fn && x.mb && o.fn(x.mb) ? ' <span class="mfc">' + e(o.fn(x.mb)) + "</span>" : "") + "</div>" + (pvClean(x.prev) ? '<div class="mp">' + e(pvClean(x.prev)) + "</div>" : "") + (o && o.at && x.att && x.id ? '<div class="mlat">' + chipsH(ATTC[x.id]) + "</div>" : "") + "</div></div>";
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
function mailRows(list, to, st, o) {
  st = st || { g: "" };
  return list.map((x) => { const g = dayGrp(x.ts); const hd = g !== st.g ? '<div class="mgrp">' + g + "</div>" : ""; st.g = g; return hd + mailRow(x, to, o); }).join("");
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
// Строка письма → {from, subj, ts} для окна удаления
function rowInfo(r) {
  const fr = r.querySelector(".mf>span:first-child"), sj = r.querySelector(".ms");
  return { from: fr ? fr.textContent.trim() : "", subj: sj ? sj.textContent.trim() : "", ts: "" };
}
// Действие над строкой письма (меню, свайп): строка уходит сразу, при ошибке список перечитывается
async function mailAct(r, op, role, hk) {
  if (op === "del" && (role === "trash" || role === "junk") && !(await dangerAsk({ title: "Удалить письмо навсегда?", text: "Вернуть его не получится.", list: [rowInfo(r)] }))) return;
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
    if (!r.dataset.mid || r.dataset.bd) return;
    r.dataset.bd = "1";
    const hk = {
      flag: (on) => { const ms = r.querySelector(".ms"), f = ms && ms.querySelector(".mfl"); if (on && ms && !f) ms.insertAdjacentHTML("afterbegin", '<span class="mfl" title="Важное">' + ic("star") + "</span>"); if (!on && f) f.remove(); },
      seen: () => { if (r.classList.contains("new")) { r.classList.remove("new"); if (inbox && !PREVIEW) setUnread(UNREAD - 1); } },
      unread: () => { if (!r.classList.contains("new")) { r.classList.add("new"); if (inbox && !PREVIEW) setUnread(UNREAD + 1); } },
      gone: () => { if (o.into && o.into.dataset.mid === r.dataset.mid && o.into.close) o.into.close(); rowOut(r, onGone); },
      fid: o.fid || "", reload: o.reload || null, into: o.into || null,
      closed: () => r.classList.remove("sel"),
      pick: o.sel ? () => o.sel.toggle(r) : null,
      // Соседнее письмо в списке: d = 1 — ниже, -1 — выше
      sib: (d) => { let x = r; do { x = d > 0 ? x.nextElementSibling : x.previousElementSibling; } while (x && !(x.classList.contains("ml") && x.dataset.mid)); return x && x.isConnected ? x : null; },
    };
    // Перетащить на папку (компьютер): выбранные письма или это одно
    if (o.drag) {
      r.draggable = true;
      r.addEventListener("dragstart", (ev) => {
        clearTimeout(tm);
        const ids = o.sel && o.sel.has(r.dataset.mid) ? o.sel.ids() : [r.dataset.mid];
        ev.dataTransfer.setData("text/x-jsm-mails", JSON.stringify(ids)); ev.dataTransfer.effectAllowed = "move";
        const g = document.createElement("div"); g.className = "dragc"; g.textContent = ids.length > 1 ? ids.length + " " + plural(ids.length, "письмо", "письма", "писем") : (r.querySelector(".ms") || r).textContent.slice(0, 60);
        document.body.appendChild(g); try { ev.dataTransfer.setDragImage(g, 12, 12); } catch (x) { /* старый браузер */ } setTimeout(() => g.remove(), 0);
        r.classList.add("drg");
      });
      r.addEventListener("dragend", () => r.classList.remove("drg"));
    }
    // Долгое нажатие (или правая кнопка мыши) — меню действий
    let tm = 0, sx = 0, sy = 0, lp = false;
    const menu = () => { lp = true; hap("i", "medium"); r.classList.add("lp"); setTimeout(() => r.classList.remove("lp"), 260); mailMenu(r, role || "", hk); };
    // Телефон: долгое нажатие выбирает письмо (панель действий сверху), меню — у мыши правой кнопкой
    const hold = (ev) => { if (ev && ev.pointerType !== "mouse" && o.sel && !PREVIEW) { lp = true; hap("i", "medium"); o.sel.toggle(r); return; } menu(); };
    let pt = "";
    r.addEventListener("pointerdown", (ev) => { lp = false; pt = ev.pointerType; sx = ev.clientX; sy = ev.clientY; clearTimeout(tm); tm = setTimeout(() => hold(ev), 480); });
    r.addEventListener("pointermove", (ev) => { if (Math.abs(ev.clientX - sx) > 8 || Math.abs(ev.clientY - sy) > 8) clearTimeout(tm); });
    for (const t of ["pointerup", "pointercancel", "pointerleave"]) r.addEventListener(t, () => clearTimeout(tm));
    r.addEventListener("contextmenu", (ev) => { ev.preventDefault(); clearTimeout(tm); if (!lp) hold({ pointerType: pt || "mouse" }); });
    if ("ontouchstart" in window && !PREVIEW) mailSwipe(r, role || "", hk);
    r.onclick = (ev) => {
      if (lp) { lp = false; return; }
      if (r.dataset.sw) return;
      // Выбор: нажатие на аватар, Ctrl/⌘ или Shift — или уже что-то выбрано
      if (o.sel && !PREVIEW && (o.sel.active() || ev.ctrlKey || ev.metaKey || ev.shiftKey || (ev.target.closest && ev.target.closest(".avw")))) { o.sel.toggle(r, ev); return; }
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
    .concat(hk.pick ? [["pick", "sel", "Выбрать"]] : [])
    .concat(["", "inbox", "archive"].includes(role) ? [["snooze", "clock", "Напомнить позже"]] : [])
    .concat((MACT[role] || MACT[""]).filter((a) => a[0] !== "unread" && a[0] !== "edit").map((a) => [a[0], a[1], a[2]]))
    .concat(r.dataset.fe && !["sent", "drafts"].includes(role) ? [["block", "ban", "Заблокировать отправителя"]] : []);
  const m = sheet('<div class="mmh"><b>' + e(fr ? fr.textContent : "") + '</b><div class="muted">' + e(sj ? sj.textContent : "") + '</div></div><div class="mmenu">' +
    it.map((x) => '<button class="' + (x[0] === "del" ? "dng" : "") + '" data-mo="' + x[0] + '">' + ic(x[1]) + x[2] + "</button>").join("") + "</div>");
  m.querySelectorAll("[data-mo]").forEach((b) => (b.onclick = async () => {
    const op = b.dataset.mo; m.close();
    if (op === "open") return mailPage(r.dataset.mid, hk);
    if (op === "pick") return hk.pick();
    if (op === "snooze") return snoozeAsk([r.dataset.mid], () => hk.gone());
    if (op === "block") return blockSender(r.dataset.fe, () => { if (role !== "junk") mailAct(r, "spam", role, hk); });
    if (op === "move") return moveSheet(r.dataset.mid, () => hk.gone());
    if (op === "flag" || op === "unflag") { try { await call("mymailact", { id: r.dataset.mid, op: op }); hk.flag(op === "flag"); hap("s"); } catch (x) { fail(x); } return; }
    return mailAct(r, op, role, hk);
  }));
}
// Текст письма в редакторе: только безопасная разметка (жирный, курсив, списки, цитаты, ссылки)
const ED_OK = new Set(["B", "STRONG", "I", "EM", "U", "S", "STRIKE", "BR", "P", "DIV", "SPAN", "UL", "OL", "LI", "A", "BLOCKQUOTE", "H1", "H2", "H3", "PRE", "CODE"]);
function edClean(html) {
  const d = new DOMParser().parseFromString(String(html || ""), "text/html");
  d.querySelectorAll("script,style,head,title,meta,link,iframe,frame,object,embed,form,input,button,textarea,select,img,svg,video,audio,template,noscript").forEach((x) => x.remove());
  const walk = (n) => [...n.children].forEach((c) => {
    walk(c);
    if (!ED_OK.has(c.tagName)) { c.replaceWith(...c.childNodes); return; }
    for (const at of [...c.attributes]) if (!(c.tagName === "A" && at.name === "href" && /^(https?:|mailto:)/i.test(at.value.trim()))) c.removeAttribute(at.name);
  });
  walk(d.body);
  return d.body.innerHTML;
}
// Тот же текст без разметки — для почтовых программ, которые HTML не показывают
function edToText(html) {
  const d = new DOMParser().parseFromString(String(html || ""), "text/html");
  d.querySelectorAll("li").forEach((li) => { const ol = li.parentElement && li.parentElement.tagName === "OL"; li.insertBefore(d.createTextNode(ol ? [...li.parentElement.children].indexOf(li) + 1 + ". " : "• "), li.firstChild); });
  d.querySelectorAll("a[href]").forEach((a) => { const h = a.getAttribute("href"); if (h && a.textContent.trim() !== h.replace(/^mailto:/i, "")) a.appendChild(d.createTextNode(" (" + h + ")")); });
  [...d.querySelectorAll("blockquote")].reverse().forEach((q) => { const p = d.createElement("div"); p.textContent = html2text(q.innerHTML).split("\n").map((l) => "> " + l).join("\n"); q.replaceWith(p); });
  return html2text(d.body.innerHTML);
}
// Обычный текст → разметка редактора; строки с «>» — цитатой
function txt2html(t) {
  const out = []; let q = [];
  const flush = () => { if (q.length) { out.push("<blockquote>" + txt2html(q.join("\n")) + "</blockquote>"); q = []; } };
  String(t || "").split("\n").forEach((l) => { if (/^>/.test(l)) q.push(l.replace(/^> ?/, "")); else { flush(); out.push("<div>" + (l ? e(l) : "<br>") + "</div>"); } });
  flush();
  return out.join("");
}
// Вложение с устройства: файл сразу уходит на сервер, письмо потом ссылается на него
function upFile(f, it, redraw) {
  const x = new XMLHttpRequest(); it.xhr = x;
  x.open("POST", API.replace(/api$/, "up"));
  x.setRequestHeader("X-Sid", SID || "");
  x.setRequestHeader("X-Name", encodeURIComponent(it.name));
  x.setRequestHeader("Content-Type", f.type || "application/octet-stream");
  x.upload.onprogress = (ev) => { if (ev.lengthComputable) { it.p = Math.round((ev.loaded * 100) / ev.total); redraw(it); } };
  x.onload = () => {
    let r = {}; try { r = JSON.parse(x.responseText); } catch (y) { r = {}; }
    if (x.status === 200 && r.f) { it.f = r.f; it.st = "ok"; } else { it.st = "err"; it.err = x.status === 401 ? "вход устарел — обновите страницу" : r.error || "не загрузился"; }
    redraw();
  };
  x.onerror = () => { it.st = "err"; it.err = "нет связи"; redraw(); };
  x.send(f);
}
const MAXATT = 26214400;
// Письма, которые ещё можно отменить: уйдут даже при закрытии страницы
const PEND = new Set();
window.addEventListener("pagehide", () => PEND.forEach((g) => { if (beacon("mysend", g.args)) g.cancel(); }));
// Новое письмо, ответ (re — id исходного) или пересылка (fwd — id; вложения перешлёт сервер); did — черновик из папки
function compose(o) {
  if (PREVIEW) return toast(NOPV, true);
  if (!myBox()) return toast("Сначала нужен почтовый ящик", true);
  o = o || {};
  // Черновик на устройстве: свой у нового письма, у ответа и пересылки каждого письма, у черновика из папки
  const ck = o.did ? ":d" + o.did : o.re ? ":r" + o.re : o.fwd ? ":f" + o.fwd : o.to ? null : "";
  const plain = ck !== null;
  const DK = "jm_draft_" + myBox() + (ck || "");
  let dr = null, did = o.did || "", sent = false, srvAt = "", FROM = o.acc !== undefined ? o.acc || "" : MYACC;
  if (plain && !o.did && !o.keep) try { dr = JSON.parse(localStorage.getItem(DK) || "null"); } catch (x) { dr = null; }
  if (dr && dr.did) did = dr.did;
  const tb = (c, icn, t) => '<button type="button" data-cmd="' + c + '" title="' + t + '" aria-label="' + t + '">' + icn + "</button>";
  // Сверху — от кого, кому и тема, посередине прокручивается текст, внизу всегда видны оформление и «Отправить»
  const pg = page('<div class="card cmp"><div class="cmb"><div class="cf cfrom" id="csig"><span>От</span><b>' + e(FROM || myBox()) + "</b></div>" +
    '<div class="cf"><span>Кому</span><input id="cto" data-lb="Кому" placeholder="имя или адрес"><button type="button" class="ccb" id="ccb">+ Копия</button></div>' +
    '<div class="cf" id="ccw" hidden><span>Копия</span><input id="ccc" data-lb="Копия" placeholder="имя или адрес"></div>' +
    '<label class="cf"><span>Тема</span><input id="csj" maxlength="250" placeholder="О чём письмо"></label>' +
    '<div id="ctx" class="ced" contenteditable="true" role="textbox" aria-multiline="true" aria-label="Текст письма" data-ph="Текст письма"></div>' +
    '<div class="csgb" id="csgb" hidden></div>' +
    '<div class="cfl" id="cfl"></div><input type="file" id="cfi" multiple hidden>' +
    (o.natt ? '<div class="cmf">' + ic("clip") + (o.did ? "Вложения черновика" : "Вложения исходного письма") + " (" + o.natt + ") уйдут вместе с ним</div>" : "") +
    '</div><div class="cmt"><div class="edt" id="cbar">' + tb("bold", "<b>Ж</b>", "Жирный") + tb("italic", "<i>К</i>", "Курсив") + tb("underline", "<u>Ч</u>", "Подчёркнутый") +
      tb("insertUnorderedList", ic("ul"), "Список") + tb("insertOrderedList", ic("ol"), "Нумерованный список") + tb("quote", ic("quote"), "Цитата") + tb("link", ic("link"), "Ссылка") +
      tb("removeFormat", ic("x"), "Убрать оформление") + '<span class="sp"></span>' + tb("attach", ic("clip"), "Прикрепить файлы") + "</div>" +
    '<div class="btns snd"><button class="big" id="csend">' + ic("send") + 'Отправить</button><button class="sec lat" id="clat" aria-label="Отправить позже" title="Отправить позже">' + ic("clock") + "</button></div></div></div>",
    o.did ? "Черновик" : o.re ? "Ответ" : o.fwd ? "Пересылка" : "Новое письмо", false, true);
  pg.classList.add("cpg"); cwInit(pg);
  const T = pg.querySelector("#cto"), C = pg.querySelector("#ccc"), J = pg.querySelector("#csj"), X = pg.querySelector("#ctx"), B = pg.querySelector("#csend");
  const src = dr || o;
  T.value = src.to || ""; C.value = src.cc || ""; J.value = src.subj || "";
  let CT = [];
  const TC = chipField(T, () => CT), CC = chipField(C, () => CT);
  X.innerHTML = src.html && /\S/.test(src.html) ? edClean(src.html) : txt2html(src.text || "");
  const rich = () => /<(b|strong|i|em|u|s|ul|ol|blockquote|a|h[1-3])\b/i.test(X.innerHTML);
  const edHtml = () => edClean(X.innerHTML), edText = () => edToText(X.innerHTML);
  const emp = () => X.classList.toggle("emp", !X.textContent.trim() && !X.querySelector("li,blockquote"));
  emp();
  const showCc = () => { pg.querySelector("#ccw").hidden = false; pg.querySelector("#ccb").hidden = true; };
  if (C.value) showCc();
  pg.querySelector("#ccb").onclick = () => { showCc(); C.focus(); };
  // Вложения: кнопка, перетаскивание файлов на письмо, вставка картинки из буфера
  const FILES = (o.files || []).map((x) => Object.assign({}, x));
  const fl = pg.querySelector("#cfl");
  const fdraw = (one) => {
    if (one && one.el) { const b = one.el.querySelector("i"), sm = one.el.querySelector("small"); if (b) b.style.width = (one.p || 0) + "%"; if (sm) sm.textContent = "загрузка " + (one.p || 0) + "%"; return; }
    fl.innerHTML = FILES.map((x, i) => '<div class="cfile' + (x.st === "err" ? " bad" : "") + '" data-fi="' + i + '">' + (x.th ? '<img alt="" src="' + x.th + '">' : '<span class="tic">' + ic("clip") + "</span>") +
      '<span class="t"><b>' + e(x.name) + "</b><small>" + (x.st === "up" ? "загрузка " + (x.p || 0) + "%" : x.st === "err" ? e(x.err || "не загрузился") : fmtB(x.size)) + "</small></span>" +
      '<button type="button" class="ib" data-fx="' + i + '" aria-label="Убрать" title="Убрать">' + ic("x") + "</button>" + (x.st === "up" ? '<i style="width:' + (x.p || 0) + '%"></i>' : "") + "</div>").join("");
    fl.querySelectorAll(".cfile").forEach((el) => { FILES[+el.dataset.fi].el = el; });
    fl.querySelectorAll("[data-fx]").forEach((b) => (b.onclick = () => { const x = FILES.splice(+b.dataset.fx, 1)[0]; if (x && x.xhr && x.st === "up") x.xhr.abort(); hap("s"); fdraw(); }));
  };
  const addFiles = (list) => {
    for (const f of list) {
      if (FILES.length >= 10) { toast("Не больше 10 файлов в одном письме", true); break; }
      const tot = FILES.reduce((a, x) => a + (x.size || 0), 0) + f.size;
      if (!f.size) { toast("Файл «" + (f.name || "") + "» пустой", true); continue; }
      if (tot > MAXATT) { toast("Вложения больше 25 МБ — отправьте часть отдельным письмом", true); continue; }
      const it = { name: f.name || "картинка.png", size: f.size, type: f.type, st: "up", p: 0 };
      if (/^image\//.test(f.type) && window.URL) it.th = URL.createObjectURL(f);
      FILES.push(it); upFile(f, it, fdraw);
    }
    fdraw(); hap("s");
  };
  fdraw();
  const fi = pg.querySelector("#cfi");
  fi.onchange = () => { addFiles([...fi.files]); fi.value = ""; };
  const card = pg.querySelector(".cmp");
  card.addEventListener("dragover", (ev) => { if ([...ev.dataTransfer.types].includes("Files")) { ev.preventDefault(); card.classList.add("drop"); } });
  card.addEventListener("dragleave", (ev) => { if (!card.contains(ev.relatedTarget)) card.classList.remove("drop"); });
  card.addEventListener("drop", (ev) => { card.classList.remove("drop"); if (ev.dataTransfer.files && ev.dataTransfer.files.length) { ev.preventDefault(); addFiles([...ev.dataTransfer.files]); } });
  X.addEventListener("paste", (ev) => {
    const cd = ev.clipboardData; if (!cd) return;
    const fs = [...(cd.files || [])];
    if (fs.length) { ev.preventDefault(); addFiles(fs); return; }
    const h = cd.getData("text/html");
    if (h) { ev.preventDefault(); document.execCommand("insertHTML", false, edClean(h)); }
  });
  // Панель оформления
  const bar = pg.querySelector("#cbar");
  const upd = () => bar.querySelectorAll("[data-cmd]").forEach((b) => { const c = b.dataset.cmd; let on = false; try { on = ["bold", "italic", "underline", "insertUnorderedList", "insertOrderedList"].includes(c) && document.queryCommandState(c); } catch (x) { on = false; } b.classList.toggle("on", on); });
  bar.querySelectorAll("[data-cmd]").forEach((b) => {
    b.onmousedown = (ev) => ev.preventDefault();
    b.onclick = async () => {
      const c = b.dataset.cmd;
      if (c === "attach") return fi.click();
      X.focus();
      if (c === "quote") {
        let inQ = false; try { inQ = /blockquote/i.test(document.queryCommandValue("formatBlock")); } catch (x) { inQ = false; }
        document.execCommand("formatBlock", false, inQ ? "div" : "blockquote");
      } else if (c === "link") {
        const sel = window.getSelection(), rng = sel && sel.rangeCount ? sel.getRangeAt(0).cloneRange() : null;
        const u = await askText("Ссылка", "Адрес страницы", "https://", "Вставить");
        if (!u || u === "https://") return;
        X.focus(); if (rng) { sel.removeAllRanges(); sel.addRange(rng); }
        const href = /^(https?:|mailto:)/i.test(u) ? u : "https://" + u;
        if (rng && !rng.collapsed) document.execCommand("createLink", false, href);
        else document.execCommand("insertHTML", false, '<a href="' + e(href) + '">' + e(href) + "</a>");
      } else document.execCommand(c, false, null);
      hap("s"); emp(); save(); upd();
    };
  });
  X.addEventListener("keyup", upd); X.addEventListener("mouseup", upd);
  let tm = 0;
  const okFiles = () => FILES.filter((x) => x.st === "ok");
  const cur = () => JSON.stringify({ to: T.value, cc: C.value, subj: J.value, html: X.innerHTML, f: okFiles().map((x) => x.f) });
  const save = () => { if (!plain) return; clearTimeout(tm); tm = setTimeout(() => { try { localStorage.setItem(DK, JSON.stringify({ to: T.value, cc: C.value, subj: J.value, html: X.innerHTML, did: did })); } catch (x) { /* нет места */ } }, 400); };
  X.addEventListener("input", () => { emp(); save(); });
  for (const i of [T, C, J]) i.addEventListener("input", save);
  setTimeout(() => {
    if (!T.value) return T.focus();
    X.focus();
    try { const r = document.createRange(); r.setStart(X, 0); r.collapse(true); const s = window.getSelection(); s.removeAllRanges(); s.addRange(r); } catch (x) { /* старый браузер */ }
    X.scrollTop = 0;
  }, 320);
  if (dr && (dr.to || dr.text || dr.html)) toast("Черновик восстановлен");
  const init = cur(); srvAt = o.did ? init : "";
  const draftArgs = () => Object.assign({ to: T.value, cc: C.value, subj: J.value, text: edText(), html: rich() ? edHtml() : "", did: did, fwd: o.fwd || "", up: okFiles().map((x) => ({ f: x.f })) }, FROM ? { acc: FROM } : FA ? { fa: FA } : {});
  // Закрыли, не отправив: черновик — в папку «Черновики» (с вложениями), чтобы продолжить с любого устройства
  pg.onclose = () => {
    if (sent) return;
    const v = cur(), has = /\S/.test(J.value + X.textContent) || okFiles().length;
    if (!has || v === srvAt || v === init) return;
    call0("mydraft", draftArgs()).then((r) => {
      did = r.id; srvAt = v;
      if (plain) try { localStorage.setItem(DK, JSON.stringify({ to: T.value, cc: C.value, subj: J.value, html: X.innerHTML, did: did })); } catch (x) { /* нет места */ }
      toast("Сохранено в «Черновики»");
    }).catch(() => toast("Черновик сохранён только на этом устройстве"));
  };
  // Подсказки адресов и подпись — с сервера, не задерживая открытие
  let SIG = "", SHL = [], AL = [], FA = o.fa || "", FAU = false;
  // От кого: свой ящик или общий (sales@, info@). Ответ, пересылка и черновик — только из ящика исходного письма
  const lock = !!(o.re || o.fwd || o.did);
  const sigEdit = (ev) => { if (ev) ev.preventDefault(); sigSheet(SIG, ME.name, myBox(), async (v) => { await call("mysig", { text: v }); SIG = v; sigLine(); }); };
  const sigLine = () => {
    const el = pg.querySelector("#csig"), sg = pg.querySelector("#csgb"); if (!el) return;
    // Варианты: свой адрес, его псевдонимы (тот же ящик) и общие ящики (только для нового письма)
    const al = FROM ? [] : AL, opts = [{ v: "", t: myBox() }].concat(al.map((x) => ({ v: "al:" + x, t: x + " · псевдоним" })), lock ? [] : SHL.map((x) => ({ v: x.a, t: x.a + (x.name ? " · " + x.name : "") })));
    const cur = FROM || (FA ? "al:" + FA : "");
    el.innerHTML = "<span>От</span>" + (opts.length > 1 ? '<select id="cfr" aria-label="От кого">' + opts.map((x) => '<option value="' + e(x.v) + '"' + (x.v === cur ? " selected" : "") + ">" + e(x.t) + "</option>").join("") + "</select>" : "<b>" + e(FROM || FA || myBox()) + "</b>");
    // Подпись — бледным блоком под текстом: так видно, как письмо уйдёт
    sg.hidden = !!FROM; sg.classList.toggle("none", !SIG);
    sg.innerHTML = !FROM && SIG ? '<span class="csgl">--</span><div>' + e(SIG).replace(/\n/g, "<br>") + '</div><button type="button" class="lnk" id="csge2">изменить</button>' : !FROM ? '<button type="button" class="lnk" id="csge">+ подпись</button>' : "";
    const fr = el.querySelector("#cfr"); if (fr) fr.onchange = () => { const v = fr.value; FAU = true; if (v.startsWith("al:")) { FROM = ""; FA = v.slice(3); } else { FROM = v; FA = ""; } hap("s"); sigLine(); };
    for (const k of ["#csge", "#csge2"]) { const b = pg.querySelector(k); if (b) b.onclick = sigEdit; }
  };
  call("mycontacts").then((r) => { CT = r.list || []; SIG = r.sig || ""; sigLine(); TC.draw(); CC.draw(); }).catch(() => null);
  if (!(lock && FROM)) call0("myshared").then((r) => {
    SHL = lock ? [] : r.list || []; AL = (r.al || []).map((x) => String(x).toLowerCase());
    if (!FA && !FAU && o.rcv) FA = AL.find((x) => o.rcv.includes(x)) || "";
    if (FA && !AL.includes(FA)) FA = "";
    if (SHL.length || AL.length) sigLine();
  }).catch(() => null);
  // Отменили отправку или она не удалась — письмо открывается снова, со всем написанным
  const reopen = () => compose(Object.assign({}, o, { keep: true, acc: FROM, fa: FA, to: T.value, cc: C.value, subj: J.value, html: X.innerHTML, text: "", did: did, files: okFiles().map((x) => ({ name: x.name, size: x.size, type: x.type, st: "ok", f: x.f, th: x.th })) }));
  const send = async (at) => {
    TC.commit(); CC.commit();
    const bad = TC.bad() || CC.bad();
    if (bad) { toast("Проверьте адрес: " + bad.e, true); hap("n", "error"); return (TC.bad() ? T : C).focus(); }
    if (!T.value.trim() && !C.value.trim()) { toast("Укажите, кому отправить", true); return T.focus(); }
    if (FILES.some((x) => x.st === "up")) return toast("Подождите, вложения ещё загружаются", true);
    if (FILES.some((x) => x.st === "err")) return toast("Уберите вложения, которые не загрузились", true);
    if (!J.value.trim() && !(await ask(at ? "Запланировать письмо без темы?" : "Отправить письмо без темы?"))) return;
    if (!FILES.length && !o.natt && attMiss(edText()) && !(await ask("Отправить без вложения? В письме говорится о файле, но он не прикреплён."))) return;
    const a = Object.assign({ to: T.value, cc: C.value, subj: J.value, text: edText(), html: rich() ? edHtml() : "", re: o.re || "", fwd: o.fwd || "", did: did, up: okFiles().map((x) => ({ f: x.f })) }, at ? { at: at } : {}, FROM ? { acc: FROM } : FA ? { fa: FA } : {});
    if (at) {
      B.disabled = true; L.disabled = true;
      try {
        const r = await call("mysend", a);
        sent = true;
        if (plain) try { localStorage.removeItem(DK); } catch (x) { /* нет хранилища */ }
        clearTimeout(tm); pg.close(); hap("n", "success");
        toast("Письмо уйдёт " + whenTxt(r.at * 1000) + " · список — в «Почте»");
      } catch (x) { fail(x); B.disabled = false; L.disabled = false; }
      return;
    }
    // «Отменить» ещё 5 секунд: письмо уходит после того, как подсказка исчезнет
    sent = true; clearTimeout(tm); pg.close();
    let done = false;
    const go = async () => {
      if (done) return; done = true; PEND.delete(go);
      try {
        const r = await call("mysend", a);
        if (plain) try { localStorage.removeItem(DK); } catch (x) { /* нет хранилища */ }
        sendFx(); hap("n", "success"); toast(r.message || "Письмо отправлено");
        if (TAB === "my") vMy();
      } catch (x) { fail(x); reopen(); }
    };
    go.args = a; go.cancel = () => { done = true; PEND.delete(go); };
    PEND.add(go);
    const t = setTimeout(go, 5300);
    hap("s");
    toast("Письмо уходит…", false, async () => { if (done) throw new Error("Письмо уже отправлено"); done = true; PEND.delete(go); clearTimeout(t); reopen(); });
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
const RACT = { block: "в «Спам» (заблокирован)", move: "в папку", read: "отметить прочитанным", flag: "отметить важным", trash: "в корзину", other: "своё действие" };
async function rulesSheet(after, pre) {
  let R, F;
  try { [R, F] = await Promise.all([call("myrules"), call("myfolders")]); } catch (x) { return fail(x); }
  const fl = F.folders.filter((x) => !["drafts", "sent", "trash", "junk"].includes(x.role));
  const fn = (id) => { const f = F.folders.find((x) => x.id === id); return f ? fnm(f) : "папку"; };
  const list = () => (R.rules.length ? R.rules.map((r) => '<div class="li" style="cursor:default"><span class="tic">' + ic(r.kind === "subj" ? "tag" : "user") + '</span><div class="t"><div class="a">' + (r.kind === "subj" ? "Тема" : "Отправитель") + " содержит «" + e(r.v) + '»</div><div class="muted">→ ' + (r.act === "move" ? "в «" + e(fn(r.to)) + "»" : RACT[r.act] || "") + '</div></div><button class="sec ib dz" data-rd="' + e(r.id) + '" title="Удалить" aria-label="Удалить">' + ic("trash") + "</button></div>").join("")
    : '<div class="esm">' + empty("sliders", "Правил пока нет", "Например: письма от «shop.ru» — в папку «Магазины», с темой «Отчёт» — отметить важным.", "", "empty-rules") + "</div>");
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
  if (pre) { if (pre.act) A.value = pre.act; if (pre.to) T.value = pre.to; if (pre.kind) m.querySelector('#rk [data-k="' + pre.kind + '"]').click(); if (pre.v) m.querySelector("#rv").value = pre.v; A.onchange(); setTimeout(() => m.querySelector("#rv").focus(), 300); }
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
function acBind(inp, list, o) {
  o = o || {};
  const dd = document.createElement("div"); dd.className = "acl"; dd.hidden = true;
  (o.after || inp.closest("label") || inp).after(dd);
  let M = [];
  const tok = () => { const v = inp.value, i = v.lastIndexOf(","); return { pre: i >= 0 ? v.slice(0, i + 1) + " " : "", q: v.slice(i + 1).trim().toLowerCase() }; };
  const pick = (c) => { if (o.pick) { dd.hidden = true; o.pick(c); return inp.focus(); } const t = tok(); inp.value = t.pre + (c.n ? c.n.replace(/[<>",;]/g, "") + " <" + c.e + ">" : c.e) + ", "; dd.hidden = true; inp.dispatchEvent(new Event("input")); inp.focus(); };
  const show = () => {
    const L = list() || [], t = tok(), have = inp.value.toLowerCase();
    if (!t.q) { dd.hidden = true; return; }
    M = L.filter((c) => (c.e.indexOf(t.q) >= 0 || (c.n || "").toLowerCase().indexOf(t.q) >= 0) && !(o.has && o.has(c.e)) && have.indexOf(c.e + ">,") < 0 && have.indexOf(c.e + ",") < 0).slice(0, 5);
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
// Выбор времени: «Отправить позже» (kind пусто) или «Напомнить позже» (kind = "snz")
function laterSheet(cb, kind) {
  const snz = kind === "snz", maxD = snz ? 90 : 30;
  const now = new Date(), at = (dd, h) => { const d = new Date(now.getFullYear(), now.getMonth(), now.getDate() + dd, h, 0, 0); return d.getTime(); };
  const opts = [];
  if (now.getHours() < 17) opts.push(["Сегодня вечером", at(0, 18)]);
  opts.push(["Завтра утром", at(1, 9)]);
  if (!snz) opts.push(["Завтра днём", at(1, 14)]);
  const toSat = (6 - now.getDay() + 7) % 7;
  if (snz && toSat > 1) opts.push(["В выходные", at(toSat, 10)]);
  const toMon = (8 - now.getDay()) % 7 || 7;
  if (toMon > 1) opts.push(["В понедельник", at(toMon, 9)]);
  if (snz) opts.push(["Через неделю", at(7, 9)]);
  const iso = (t) => { const d = new Date(t - new Date(t).getTimezoneOffset() * 6e4); return d.toISOString().slice(0, 16); };
  const m = sheet("<h3>" + ic("clock") + (snz ? " Напомнить позже" : " Отправить позже") + '</h3><div class="whn">' + opts.slice(0, 4).map((x, i) => '<button class="sec" data-w="' + i + '"><b>' + x[0] + "</b><small>" + whenTxt(x[1]) + "</small></button>").join("") + "</div>" +
    '<div class="lbl">Своё время</div><input type="datetime-local" id="wdt" min="' + iso(Date.now() + 120000) + '" max="' + iso(Date.now() + maxD * 864e5) + '" value="' + iso(at(1, 9)) + '">' +
    '<div class="btns"><button id="wok">' + ic("clock") + (snz ? "Напомнить" : "Запланировать") + '</button></div><p class="muted">' +
    (snz ? "Письмо спрячется в папку «Отложено» и в срок вернётся во «Входящие» непрочитанным; если ящик привязан к MAX — бот напомнит."
      : "Письмо полежит в «Черновиках» и уйдёт само, даже если телефон выключен. Отменить можно в «Почте» → «Запланированные».") + "</p>");
  m.querySelectorAll("[data-w]").forEach((b) => (b.onclick = () => { m.close(); cb(opts[+b.dataset.w][1]); }));
  m.querySelector("#wok").onclick = () => {
    const v = m.querySelector("#wdt").value, t = v ? new Date(v).getTime() : 0;
    if (!t || t < Date.now() + 60000) return toast("Выберите время позже, чем сейчас", true);
    if (t > Date.now() + maxD * 864e5) return toast(snz ? "Не дальше чем через три месяца" : "Не дальше чем через месяц", true);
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
async function moveSheet(id, done, pickTo) {
  let fl, fp = {};
  try { const r = await call("myfolders"); fp = r.fp || {}; fl = folderTree(r.folders, fp).filter((x) => !["drafts", "sent", "junk", "trash"].includes(x.role)); } catch (x) { return fail(x); }
  const m = sheet("<h3>" + ic("folder") + ' В папку</h3><div class="list">' + fl.map((x) => '<div class="li' + (x.depth ? " fd" + Math.min(x.depth, 3) : "") + '" data-to="' + e(x.id) + '" data-tn="' + e(fnm(x)) + '"><span class="tic"' + (fColor(x, fp) ? ' style="--c:' + fColor(x, fp) + '"' : "") + ">" + ic(fIcon(x, fp)) + '</span><div class="t"><div class="a">' + e(fnm(x)) + '</div><div class="muted">' + x.total + " " + plural(x.total, "письмо", "письма", "писем") + "</div></div>" + ic("chev", "chev") + "</div>").join("") +
    '</div><div class="btns"><button class="sec" id="mvn">' + ic("plus") + "Новая папка</button></div>");
  const mv = async (to, nm) => {
    if (pickTo) { m.close(); return pickTo(to, nm); }
    try { await call("mymailact", { id: id, op: "move", to: to }); m.close(); hap("s"); toast("Перенесено в «" + nm + "»"); if (done) done(); } catch (x) { fail(x); }
  };
  m.querySelectorAll("[data-to]").forEach((r) => (r.onclick = () => mv(r.dataset.to, r.dataset.tn)));
  m.querySelector("#mvn").onclick = () => folderName("Новая папка", "", async (v) => {
    await call("myfolder", { op: "add", name: v });
    const f = (await call("myfolders")).folders.find((x) => !x.role && x.name.toLowerCase() === v.toLowerCase());
    if (f) await mv(f.id, f.name); else m.close();
  });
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
    tgl("pp", "Только письма от людей", "без рассылок, магазинов и автоматических писем", !!wp.ppl, "user") +
    tgl("pv", "Показывать начало письма", "иначе — только от кого и тема", wp.prev !== false, "eye") +
    '<div class="lbl">Только от этих отправителей</div><textarea id="wf" rows="3" placeholder="boss@firma.ru, @bank.ru, nalog.ru">' + e(wp.from || "") + "</textarea>" +
    '<div class="muted" style="margin-top:6px">Адреса или домены через запятую. Пусто — обо всех письмах во «Входящих». Спам не присылается.</div><div class="btns"><button id="ws">Сохранить</button></div>');
  m.querySelectorAll("[data-q]").forEach((b) => (b.onclick = () => { q = b.dataset.q; hap("s"); m.querySelectorAll("[data-q]").forEach((x) => x.classList.toggle("on", x === b)); }));
  m.querySelector("#ws").onclick = async () => {
    try { await call("mywprefs", { quiet: q, prev: m.querySelector("[data-tg=pv]").checked, ppl: m.querySelector("[data-tg=pp]").checked, from: m.querySelector("#wf").value }); m.close(); toast("Сохранено"); if (after) after(); } catch (x) { fail(x); }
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
  // Заполненность профиля — как полоса в «Профиле»; скрыта там — не напоминаем и здесь
  if (p && !PREVIEW && !(Number(sget(LS, "jsm_pfban") || 0) > Date.now())) {
    const dn = pfDone(p, p.dn || ME.name);
    if (dn.n < dn.it.length) it.push(["info", "gift", "Заполните профиль — " + dn.n + " из " + dn.it.length, "Не хватает: " + dn.it.filter((x) => !x[2]).map((x) => x[1].toLowerCase()).join(", ") + ".", "prof", "Заполнить"]);
  }
  if (!it.length && pq >= 90) return "";
  if (!it.length) return '<div class="card allok">' + pic("all-ok", '<span class="ic">✓</span>') + '<div><b>С ящиком всё в порядке</b><div class="muted">место есть, пересылок наружу нет, входы обычные</div></div></div>';
  const col = { bad: "bad", warn: "warn", info: "acc" };
  // На телефоне — одной строкой «Проверка ящика · 2 совета», подробности по нажатию
  return '<div class="card mck' + (wide() && innerWidth < 1200 ? " open" : "") + '"><h2 class="mckh">' + ic("check") + ' Проверка ящика<span class="mckn">' + it.length + " " + plural(it.length, "совет", "совета", "советов") + "</span>" + ic("chev", "chev") + "</h2>" + it.map((x) => '<div class="td"><span class="tic" style="--c:var(--' + col[x[0]] + ')">' + ic(x[1]) + '</span><div class="t"><b>' + e(x[2]) + '</b><div class="muted">' + e(x[3]) + '</div><div class="act"><button class="' + (x[0] === "info" ? "sec" : "") + '" data-fix="' + x[4] + '">' + e(x[5]) + "</button></div></div></div>").join("") + "</div>";
}
// Полоса «Место» по папкам и очистка корзины и спама — для карточки и для окна по нажатию на «занято»
function spaceBind(root, d, f, ax, done) {
  if (PREVIEW || !root.querySelector("#spbar")) return;
  call("myspace", ax).then((sp) => {
    const el = root.querySelector("#spbar"); if (!el) return;
    el.innerHTML = spaceBar(sp, d, f);
    el.querySelectorAll("[data-fid]").forEach((r) => (r.onclick = () => { if (done) done(); mailsPage(r.dataset.fid); }));
    const cl = el.querySelector("#spcl");
    if (cl) cl.onclick = async () => {
      const n = ((f.trash && f.trash.n) || 0) + ((f.junk && f.junk.n) || 0);
      if (!(await dangerAsk({ title: "Очистить «Корзину» и «Спам»?", text: n + " " + plural(n, "письмо удалится", "письма удалятся", "писем удалятся") + " навсегда. Вернуть их не получится.", hold: n > 50 }))) return;
      cl.disabled = true;
      try { let k = 0; for (const r of ["trash", "junk"]) if (f[r] && f[r].n) k += (await call("myclean", Object.assign({ role: r }, ax))).n || 0; if (done) done(); doneFx("«Корзина» и «Спам» пусты", "Удалено писем: " + k); vMy(); } catch (y) { fail(y); cl.disabled = false; }
    };
  }).catch(() => { const el = root.querySelector("#spbar"); if (el) el.innerHTML = ""; });
}
function spaceSheet(d, f, ax) {
  if (!f || !f.folders) return;
  const m = sheet("<h3>" + ic("disk") + " Место в ящике</h3>" + (d.q > 0 ? usage(d.used, d.q) : '<p class="muted">Занято ' + fmtB(d.used) + ", ограничения нет.</p>") + '<div id="spbar"><div class="sk" style="height:12px;border-radius:6px;margin:10px 0"></div></div>' +
    (d.q > 0 && !ax ? '<div class="btns"><button class="sec" id="spmore">' + ic("plus") + "Попросить больше места</button></div>" : ""));
  if (m.querySelector("#spmore")) m.querySelector("#spmore").onclick = () => { m.close(); quotaReq(d); };
  spaceBind(m, d, f, ax, () => m.close());
}
// Плановые работы на сервере: плашка заранее (за трое суток) и пока они идут
function mtBar() {
  const x = ME && ME.mt, n = Date.now() / 1000;
  if (!x || PREVIEW || (x.b && x.b <= n)) return "";
  const on = x.on || x.a <= n, d1 = new Date(x.a * 1000), d2 = new Date((x.b || x.a) * 1000), sd = d1.toDateString() === d2.toDateString();
  const when = x.b ? whenTxt(+d1) + " — " + (sd ? hhmm(d2) : whenTxt(+d2)) : "";
  return '<div class="card mtbar' + (on ? " on" : "") + '">' + ic("sliders") + "<div><b>" + (on ? "Идут работы на сервере" : "Плановые работы") + "</b>" + (when ? '<span class="mtw">' + e(when) + "</span>" : "") + '<div class="muted">' + e(x.t || "") + "</div></div></div>";
}
// Последние письма других своих ящиков: видно, не переключаясь; один ящик — три письма, несколько — по два
function othBoxes(host, L) {
  if (!host) return;
  const O = L.filter((x) => x.a !== MYACC);
  if (!O.length) { host.innerHTML = ""; return; }
  host.innerHTML = '<div class="card feed obx"><h2><span>' + (O.length > 1 ? "Другие ящики" : "Другой ящик") + "</span></h2>" + O.map((x) => {
    const M = (x.lms || (x.lm ? [x.lm] : [])).slice(0, wide() && innerWidth >= 1200 ? 1 : O.length > 1 ? 2 : 3);
    return '<div class="obr" style="' + toneCss(accTone(L, x.a)) + '"><button class="oba" data-acc="' + e(x.a) + '" title="Открыть этот ящик"><i></i><span>' + e(accAddr(x)) + "</span>" + (x.un ? '<b class="cnt" title="Непрочитанные">' + (x.un > 99 ? "99+" : x.un) + "</b>" : "") + ic("chev") + "</button>" +
      (M.length ? M.map((l) => '<button class="obl' + (l.seen ? "" : " new") + '" data-om="' + e(l.id) + '" data-oa="' + e(x.a) + '">' + avatar(l.from || "?", l.fe || l.from || "") + '<span class="obt"><span class="ob1"><b>' + e(l.from || "без отправителя") + '</b><small class="muted">' + mtime(l.ts) + '</small></span><span class="ob2">' + e(l.subj || "(без темы)") + "</span></span></button>").join("") : '<div class="obl"><span class="muted">писем пока нет</span></div>') + "</div>";
  }).join("") + "</div>";
  host.querySelectorAll("[data-acc]").forEach((b) => (b.onclick = () => accPick(b.dataset.acc)));
  // Письмо другого ящика: переключаемся на него и открываем
  host.querySelectorAll("[data-om]").forEach((b) => (b.onclick = async () => {
    hap("s"); accSet(b.dataset.oa); hdrAcc();
    try { await vMy(); const r = document.querySelector('#myfeed [data-mid="' + CSS.escape(b.dataset.om) + '"]'); if (r) r.click(); else mailPage(b.dataset.om); } catch (x) { fail(x); }
  }));
}
function spaceHtml(d, f) {
  if (!f || !f.folders) return "";
  const cnt = (n) => n + " " + plural(n, "письмо", "письма", "писем");
  // Без лимита — одна строка «Место в ящике · 347 КБ», доли по папкам — по нажатию
  const one = !(d.q > 0) && !PREVIEW;
  return '<div class="card' + (one ? " spc1" : "") + '" id="myspace"><h2' + (one ? ' role="button" tabindex="0" aria-expanded="false"' : "") + ">" + ic("disk") + " Место в ящике" + (one ? '<span class="spsum">' + fmtB(d.used) + " · без ограничения</span>" + ic("chev", "chev") : "") + "</h2>" + (one ? "" : usage(d.used, d.q)) + (PREVIEW ? "" : '<div id="spbar"><div class="sk" style="height:12px;border-radius:6px;margin:10px 0"></div></div>') +
    (d.q > 0 ? '<div class="btns" style="margin:4px 0 8px"><button class="sec" data-fix="more">' + ic("plus") + "Попросить больше места</button></div>" : "") +
    // Папки списком — только в просмотре; у самого пользователя их показывает полоса по папкам
    f.folders.filter((x) => PREVIEW && (x.total || (x.role && x.role !== "archive"))).map((x) => {
      const cl = x.role === "trash" ? f.trash : x.role === "junk" ? f.junk : null;
      return '<div class="li" data-fid="' + e(x.id || "") + '"><span class="tic"' + (cl ? ' style="--c:var(--mute)"' : "") + ">" + ic(FICON[frole(x)] || "list") + '</span><div class="t"><div class="a">' + e(fnm(x)) + '</div><div class="muted">' + cnt(x.total) + (x.unread ? " · новых " + x.unread : "") + (cl && cl.size ? " · " + fmtB(cl.size) : "") + "</div></div>" +
        (cl && cl.n ? '<button class="sec" data-clean="' + x.role + '" data-n="' + cl.n + '">' + ic("trash") + "Очистить</button>" : "") + "</div>";
    }).join("") + "</div>";
}
async function vMy() {
  let d;
  // Выбранный привязанный ящик: сводка, письма и место — его; «Профиль» и проверка входа — общие для человека
  await accReady();
  const acc = PREVIEW ? "" : MYACC, ax = acc ? { acc } : undefined;
  SHBOX = acc;
  if (PREVIEW) {
    const b = (await call("box", { addr: PREVIEW.a })).box;
    const v = b.vac ? await mbcall(PREVIEW.a, "vac_get").catch(() => null) : null;
    d = Object.assign({}, b, { vac: { on: !!b.vac, text: v && v.text ? v.text : "" } });
  }
  else {
    // Запомненный ящик отвязали — открываем ящик входа
    try { d = (await call("my", ax)).box; } catch (x) { if (acc && /доступа/.test(x.message)) { accSet(""); return vMy(); } throw x; }
    // Счётчик у «Почты» — выбранного ящика: «Почта» открывает именно его
    if (d.unread !== null && d.unread !== undefined) setUnread(d.unread);
  }
  const first = ((PREVIEW ? PREVIEW.name : ME.name) || "").split(" ")[0];
  const p = d.q > 0 ? d.used / d.q : 0;
  const rcol = d.q > 0 ? (p >= 0.9 ? "#fda4af" : p >= 0.7 ? "#fde68a" : "#86efac") : "#fff";
  const bd = !PREVIEW && festBday(ME.prof), sky = skyNow(), fl = PREVIEW ? "" : festLine(bd);
  // Две колонки на широком экране: слева ящик и действия, справа новости, письма и проверка (на телефоне — подряд)
  // Широкий экран: приветствие во всю ширину, под ним письма (крупно) и узкая колонка с остальным
  const TWO = wide() && window.innerWidth >= 1200;
  let h = (PREVIEW ? "" : '<div id="myaccs"></div><div id="mylc"></div>') + (TWO ? "" : '<div class="myl">') + mtBar() + '<div class="mcard' + (acc ? " lnk" : "") + (!PREVIEW && sget(LS, "jsm_multi") === "1" ? " multi" : "") + '" id="mcard"><div class="mci"><div class="mcf' + (sky ? " wsky s-" + sky : "") + (festNY() ? " wgrl" : "") + '">' + skyHtml(sky, bd) +
    // Без кольца: приветствие и три цифры — непрочитанные, письма за сегодня, место (с полоской, если есть лимит)
    '<div class="mct">' + (festNY() ? xtree() : "") + '<div class="mcdt">' + e(todayStr()) + (acc ? "" : '<span class="mcflip" title="Ваш адрес QR-кодом">' + ic("qr") + "визитка</span>") + '</div><div class="h">' + e(bd ? "С днём рождения" + (first ? ", " + first : "") + "!" : hello(first)) + '</div>' + (fl ? '<div class="mcfl"' + (bd ? "" : ' id="nycd" data-f="' + festNY() + '"') + ">" + e(fl) + "</div>" : "") + '<div class="a">' + e(d.a) + "</div></div>" +
    // Первая цифра — новые письма от людей (рассылки не считаются): общее число новых уже у ленты ящиков и «Свежих писем»
    '<div class="mcst"><button class="mcs1" id="mcun"><b id="mcpp">–</b><small id="mcppl">' + (wide() ? "новых от людей" : "новых · люди") + '</small></button><button class="mcs1" id="mctdb" title="Показать сегодняшние письма"><b id="mctd">–</b><small>' + (wide() ? "писем сегодня" : "за сегодня") + '</small></button>' +
    '<button class="mcs1" id="mcsp" title="Место по папкам: что сколько занимает"><b>' + fmtB(d.used) + "</b><small>" + (d.q > 0 ? "из " + fmtB(d.q) + '</small><i class="mcbar"><i style="width:' + Math.max(3, Math.round(p * 100)) + "%;background:" + rcol + '"></i></i>' : "занято</small>") + "</button>" +
    '<button class="mcgo" id="mcgo">' + ic("mail") + "Открыть почту" + ic("chev") + "</button></div></div>" +
    '<div class="mcb"><div class="mcqr" id="mcqr"><div class="sk" style="width:116px;height:116px;margin:0 auto"></div></div><div class="mcba">' + e(d.a) + "</div>" +
    '<div class="mcbb"><button class="sec" id="mcs">' + ic("share") + 'Поделиться</button><button class="sec" id="mcc">' + ic("copy") + "Скопировать</button></div></div></div></div>" + (TWO ? '<div class="myl">' : "");
  if (p >= 0.9) h += '<div class="card st-bad"><div class="status"><span class="ic">!</span><div><b>Ящик почти полон — ' + Math.round(p * 100) + '%</b><div class="muted">Скоро новые письма перестанут приходить.</div></div></div><div class="btns"><button data-fix="space">' + ic("trash") + "Освободить место</button>" + (d.q > 0 && !acc ? '<button class="sec" data-fix="more">' + ic("plus") + "Попросить больше места</button>" : "") + "</div></div>";
  if (d.unread !== null && d.unread !== undefined && !d.last)
    // Одна карточка: последнее письмо; сколько новых — на вкладке «Почта» и у ленты ящиков (раньше — две плитки, одна почти пустая)
    h += '<div class="tiles tun1">' +
      (d.last ? '<div class="card tile tlast" id="tlast"><div class="tunb" id="tun">' + (d.unread > 0 ? ic("mail") + " Последнее письмо" : ic("check") + " всё прочитано") + '</div><div class="tlh"><span id="tlav">' + avatar(d.lfrom || "?", "") + '</span><div class="t"><b>' + e(d.lfrom || "Последнее письмо") + "</b><small>" + ago(d.last) + '</small></div></div><div class="tls" id="tlsj">&nbsp;</div><span class="tlo">Открыть' + ic("chev") + "</span></div></div>"
        : '<div class="card tile emp" style="text-align:center;cursor:default"><div class="n">' + ic("gift") + '</div><div class="l">писем пока нет</div>' + (acc ? "" : '<button class="sec wel" id="mwel">Прислать приветствие</button>') + "</div></div>");
  if (d.ask && d.ask.n) h += '<div class="card st-ok" id="myans" style="cursor:pointer"><div class="status"><span class="ic">' + ic("bell") + '</span><div><b>Ответ администратора</b><div class="muted">' + e(String(d.ask.t || "").slice(0, 140)) + '</div></div></div></div>';
  let hr = "", nwH = "";
  // «Ждут ответа», события недели и последние вложения; пустых карточек нет
  const USE = '<div id="myuse" class="muse"><div id="mywaitb"></div>' + (TWO ? "" : '<div id="mysoon"></div><div id="myatts"></div>') + "</div>", SOON = TWO ? '<div id="mysoon"></div>' : "";
  // Новость — одной строкой: заголовок и «→»; крестик прячет её до следующей новости
  const nwN = nwHome(d.news, d.newsun);
  if (nwN && d.news.pin) h = '<div id="mypin">' + nwN + "</div>" + h; else nwH = nwN;
  hr += (TWO ? "" : nwH) + '<div id="myfeed"><div class="card">' + SK.mrows(3) + "</div></div>" + (TWO || !acc ? USE : "");
  // Телефон: свежие письма — сразу под приветствием, а не под кнопками и подсказками
  if (!wide()) { const fh = '<div id="myfeed"><div class="card">' + SK.mrows(3) + "</div></div>"; hr = hr.replace(fh, ""); h += fh; }
  // Четыре круглых действия одного оттенка (цветная — только «Написать»); профиль и настройка — в своих вкладках
  const AG0 = [["mw", "pen", "Написать", ""], ["ml", "mail", "Почта", "#3b82f6"], ["ma", "phone", "Устройство", "#0ea5e9"], ["mh", "help", "Помощь", "#f43f5e", d.ask && d.ask.n ? "!" : 0]];
  // На компьютере «Написать» и «Почта» уже в шапке, «Профиль» — в меню, визитка — на карточке: здесь контакты и правила
  // Привязанный ящик: устройство, профиль, визитка и помощь — у основного; здесь письма и возврат к основному
  const AG = acc ? [AG0[1], AG0[0], ["mbk", "userp", "Основной ящик", "#8b5cf6"]]
    : wide() && $("#hcw") ? [AG0[2], ["mbo", "userp", "Контакты", "#8b5cf6"], ["mru", "list", "Правила", "#10b981"], AG0[3]] : AG0;
  if (!(acc && wide() && $("#hcw"))) h += '<div class="ract">' + AG.map((x) => '<button id="' + x[0] + '"' + (x[3] ? ' style="--c:var(--acc)"' : ' class="pri"') + "><b>" + ic(x[1]) + (x[4] ? "<i>" + (x[4] > 99 ? "99+" : x[4]) + "</i>" : "") + "</b><span>" + x[2] + "</span></button>").join("") + "</div>";
  h += SOON + (TWO ? nwH : "") + (PREVIEW ? "" : '<div id="myoth"></div>') + (!TWO && acc ? USE : "") + '<div id="mycheck">' + SK.card(2) + "</div>" + (TWO ? '<div id="myrest">' + SK.card(3) + "</div>" : "") + "</div>";
  h += '<div class="myr">' + hr + (TWO ? "" : '<div id="myrest">' + SK.card(3) + "</div>") + "</div>";

  $("#main").innerHTML = h;
  const M = $("#main");
  // Тихое обновление: карточка «Это вы?» остаётся той же
  if (vMy.lc) { $("#mylc").replaceWith(vMy.lc); vMy.lc = null; }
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
  mc.onclick = (ev) => { if (!acc && !ev.target.closest("button")) flip(); };
  $("#mcs").onclick = () => share(((PREVIEW ? PREVIEW.name : ME.name) ? (PREVIEW ? PREVIEW.name : ME.name) + ", " : "") + "мой адрес: " + d.a);
  $("#mcc").onclick = () => copyText(d.a, "Адрес скопирован");
  const pMore = (PREVIEW ? call("box_more", { addr: PREVIEW.a }) : call("my_more", ax)).catch(() => null);
  const pFold = (PREVIEW ? mbcall(PREVIEW.a, "folders") : call("myfolders", ax)).catch(() => null);
  // Лента ящиков и цвет карточки по домену
  if (!PREVIEW) myBoxes().then((r) => {
    if (M !== $("#main") || !$("#myaccs")) return;
    // Новое устройство: открываем основной ящик
    if (accLoad.pending) { accLoad.pending = false; if (r.main && r.main !== acc && r.list.some((x) => x.a === r.main)) { MYACC = r.main; hdrAcc(); return vMy().catch(() => null); } }
    const bk = $("#mbk");
    if (bk && acc) {
      const to = acc === r.main ? "" : r.main, nm = bk.querySelector("span");
      if (nm) nm.textContent = acc === r.main ? "Ящик входа" : "Основной ящик";
      bk.onclick = () => accPick(to);
      if (acc !== r.main && !$("#mmain")) bk.insertAdjacentHTML("afterend", '<button id="mmain" style="--c:#f59e0b"><b>' + ic("star") + "</b><span>Сделать основным</span></button>");
      if ($("#mmain")) $("#mmain").onclick = () => accMain(acc);
    }
    // Адрес уже на ленте ящиков — на карточке его не повторяем
    sset(LS, "jsm_multi", r.list.length > 1 ? "1" : ""); $("#mcard").classList.toggle("multi", r.list.length > 1);
    othBoxes($("#myoth"), r.list);
    const f0 = $("#mcard .mcf"); if (f0) f0.style.cssText = r.list.length > 1 ? toneCss(accTone(r.list, acc)) : "";
    accStrip($("#myaccs"), r.list);
  }).catch(() => null);
  const [x, f] = await Promise.all([pMore, pFold]);
  if (!$("#myfeed") || M !== $("#main")) return;
  preMails(f);
  $("#mycheck").innerHTML = acc ? "" : myCheck(d, x, f, PREVIEW ? null : ME.prof);
  const ckc = $("#mycheck .mck");
  if (ckc) ckc.querySelector(".mckh").onclick = () => { ckc.classList.toggle("open"); hap("s"); };
  if (!PREVIEW && !acc) { lcCards($("#mylc")); linkSug($("#mycheck")); }
  // Новые от людей; старый сервер без этого числа — все новые
  if ($("#mcpp")) { if (x && x.ppl !== null && x.ppl !== undefined) { if (x.ppl) $("#mcpp").textContent = x.ppl; else $("#mcpp").innerHTML = ic("check"); $("#mcppl").textContent = x.ppl ? plural(x.ppl, "новое", "новых", "новых") + (wide() ? " от людей" : " · люди") : d.unread > 0 ? "люди: прочитано" : "всё прочитано"; $("#mcun").title = x.ppl ? "Непрочитанные письма от людей" : "Письма от людей прочитаны"; } else { $("#mcpp").textContent = d.unread || 0; $("#mcppl").textContent = plural(d.unread || 0, "новое", "новых", "новых"); } }
  // «Писем сегодня» — из счёта по дням (последний день — сегодня)
  if ($("#mctd")) { const dd = x && x.days && x.days.length ? x.days[x.days.length - 1] : null; $("#mctd").textContent = dd ? dd.in : "–"; }
  // Последнее письмо: тема и аватар — из свежих; нажатие открывает само письмо
  const r0 = x && x.recent && x.recent[0];
  if (r0 && $("#tlast")) {
    $("#tlsj").textContent = r0.subj || "(без темы)";
    $("#tlav").innerHTML = avatar(r0.from || r0.fe || "?", r0.fe || "");
    $("#tlast .tlh b").textContent = r0.from || r0.fe || "без отправителя";
    $("#tlast .tlh small").textContent = ago(isoTs(r0.ts));
    $("#tlast").dataset.mid = r0.id;
  }
  // Свежие письма сразу под карточкой; «Ждут ответа» — под ними. Обновляются сами раз в 30 секунд
  const feed = (xx, old) => {
    const fd = $("#myfeed"); if (!fd) return;
    // Письма людей — первыми (широкий экран — до 8, прочитанные тоже), рассылки — одной строкой (раскрывается)
    const all = xx && xx.recent ? xx.recent.slice(0, wide() ? 25 : 12) : [];
    const ppl = all.filter((y) => !y.bulk).slice(0, wide() ? 8 : 4), blk = all.filter((y) => y.bulk).slice(0, 10), grp = blk.length >= 2;
    const rn = all.filter((y) => ppl.includes(y) || blk.includes(y));
    const sig = JSON.stringify(rn.map((y) => [y.id, y.seen])) + JSON.stringify([((xx && xx.wait) || []).map((y) => y.id), (xx && xx.cal) || 0, ((xx && xx.atts) || []).map((y) => y.id + y.n)]);
    if (old && fd.dataset.sig === sig) return;
    const was = new Set([...fd.querySelectorAll("[data-mid]")].map((r) => r.dataset.mid));
    fd.dataset.sig = sig;
    const nn = rn.filter((y) => !y.seen).length;
    const un = !acc && UNREAD > 0 ? UNREAD : d.unread || nn;
    const bn = blk.filter((y) => !y.seen).length, open0 = !!fd.querySelector(".fbg.open") || !ppl.length;
    const who = [...new Set(blk.map((y) => y.from || y.fe))].slice(0, 3).join(", ") + (new Set(blk.map((y) => y.from || y.fe)).size > 3 ? "…" : "");
    fd.innerHTML = rn.length ? '<div class="card feed"><h2><span>Свежие письма</span>' +
      (un && !PREVIEW ? '<button class="lnk mlrd" id="mlrd" title="Отметить прочитанными все письма во «Входящих»">' + ic("check") + "Прочитать все</button>" : "") + '<a href="#" id="ml2">Все →</a></h2>' +
      (grp ? mailRows(ppl, false, null) + '<div class="fbg' + (open0 ? " open" : "") + '"><button class="fbh" aria-expanded="' + open0 + '"><span class="fbi">' + ic("tag") + '</span><span class="t"><b>Рассылки' + (bn ? ": " + bn + " " + plural(bn, "новая", "новые", "новых") : ": " + blk.length) + "</b><small>" + e(who) + "</small></span>" + ic("chev", "chev") + '</button><div class="fbl">' + mailRows(blk, false, null) + "</div></div>"
        : mailRows(rn, false, null)) + "</div>" : "";
    const fb = fd.querySelector(".fbh");
    if (fb) fb.onclick = () => { const g = fb.parentNode, o = g.classList.toggle("open"); fb.setAttribute("aria-expanded", String(o)); hap("s"); };
    const rd = fd.querySelector("#mlrd");
    if (rd) rd.onclick = async (ev) => {
      ev.preventDefault();
      const ib = f && f.folders && (f.folders.find((y) => y.role === "inbox") || {}).id;
      if (!ib) return mailsPage();
      rd.disabled = true;
      try { const r = await call("myfolder", { op: "read", id: ib }); hap("s"); toast(r.message || "Всё прочитано"); setUnread(0); MYB.p = null; vMy().catch(() => null); } catch (y) { fail(y); rd.disabled = false; }
    };
    // Уже показанные письма не «въезжают» заново — анимация только у новых
    const still = M.classList.contains("still");
    fd.querySelectorAll("[data-mid]").forEach((r) => { if (still || (old && was.has(r.dataset.mid))) r.style.animation = "none"; else if (old) r.classList.add("fresh"); });
    $("#mywaitb").innerHTML = waitHtml(xx && xx.wait);
    // На широком экране вложения видны в самих письмах — отдельной карточки нет
    const at = $("#myatts");
    $("#mysoon").innerHTML = soonHtml(xx && xx.cal); if (at) at.innerHTML = attsHtml(xx && xx.atts);
    if (still || old) $("#mywaitb").querySelectorAll(".ml").forEach((r) => (r.style.animation = "none"));
    if (at) at.querySelectorAll("[data-am]").forEach((b) => (b.onclick = () => { hap("s"); mailPage(b.dataset.am); }));
    for (const b of [fd, $("#mywaitb")]) { bindMails(b, () => null, acc ? "" : "inbox", { reload: () => vMy() }); rowActs(b, f, () => vMy()); }
    if ($("#ml2")) $("#ml2").onclick = (ev) => { ev.preventDefault(); mailsPage(); };
  };
  feed(x, false);
  myLive((xx) => feed(xx, true));
  // «Место» карточкой — только когда оно кончается; иначе — по нажатию на «занято»
  const rest = PREVIEW || p >= 0.7 ? spaceHtml(d, f) : "";
  $("#myrest").innerHTML = rest;
  const sp1 = $("#myspace.spc1");
  if (sp1) { const h2 = sp1.querySelector("h2"), tg = () => { const o = sp1.classList.toggle("open"); h2.setAttribute("aria-expanded", String(o)); hap("s"); }; h2.onclick = tg; h2.onkeydown = (ev) => { if (ev.key === "Enter" || ev.key === " ") { ev.preventDefault(); tg(); } }; }
  spaceBind(M, d, f, ax);
  // Кнопки
  const fix = {
    more: () => (PREVIEW ? call("myquotareq").catch(fail) : quotaReq(d)), space: () => ($("#myspace") ? jump($("#myspace")) : spaceSheet(d, f, ax)), prof: () => go("prof"), dev: () => addDevice(vMy), watch: async () => { await call("mywatch"); toast("Новые письма будут приходить в MAX"); vMy(); },
    vac: async () => { await call("myvac", { on: false }); toast("Автоответ выключен"); vMy(); },
  };
  M.querySelectorAll("[data-fix]").forEach((b) => (b.onclick = () => Promise.resolve().then(fix[b.dataset.fix]).catch(fail)));
  M.querySelectorAll("[data-fid]").forEach((r) => (r.onclick = () => mailsPage(r.dataset.fid)));
  M.querySelectorAll("[data-clean]").forEach((b) => (b.onclick = async (ev) => {
    ev.stopPropagation();
    const nm = FNAME[b.dataset.clean], n = Number(b.dataset.n);
    if (!(await dangerAsk({ title: "Очистить «" + nm + "»?", text: n + " " + plural(n, "письмо удалится", "письма удалятся", "писем удалятся") + " навсегда. Вернуть их не получится.", hold: n > 50 }))) return;
    b.disabled = true;
    try { const r = await call("myclean", Object.assign({ role: b.dataset.clean }, ax)); doneFx("«" + nm + "» — пусто", "Удалено писем: " + r.n); vMy(); } catch (y) { fail(y); b.disabled = false; }
  }));
  for (const id of ["#ml", "#tun"]) if ($(id)) $(id).onclick = (ev) => { if (ev && ev.preventDefault) ev.preventDefault(); if (ev && ev.stopPropagation) ev.stopPropagation(); mailsPage(); };
  if ($("#mw")) $("#mw").onclick = () => compose();
  if ($("#mwel")) $("#mwel").onclick = async (ev) => {
    const b = ev.currentTarget; b.disabled = true;
    try { await call("mywelcome"); hap("n", "success"); toast("Письмо пришло — загляните во «Входящие»"); vMy(); } catch (y) { fail(y); b.disabled = false; }
  };
  for (const id of ["#ma", "#ma2"]) if ($(id)) $(id).onclick = () => { if (PREVIEW) return call("myapp").catch(fail); addDevice(vMy); };
  if ($("#tlast")) $("#tlast").onclick = () => {
    const id = $("#tlast").dataset.mid, r = id && document.querySelector('#myfeed [data-mid="' + CSS.escape(id) + '"]');
    if (r) r.click(); else mailsPage();
  };
  if ($("#mbk")) $("#mbk").onclick = () => accPick(acc === MYMAIN ? "" : MYMAIN);
  if ($("#mh")) $("#mh").onclick = () => (PREVIEW ? call("myask").catch(fail) : askAdmin());
  if ($("#mpr")) $("#mpr").onclick = () => go("prof");
  if ($("#mbo")) $("#mbo").onclick = () => bookSheet();
  if ($("#mru")) $("#mru").onclick = () => rulesSheet();
  if ($("#mqr")) $("#mqr").onclick = () => { const c = $("#mcard"); if (c) { c.click(); c.scrollIntoView({ block: "nearest", behavior: "smooth" }); } };
  if ($("#myans")) $("#myans").onclick = () => askAdmin();
  if ($("#mynews")) {
    $("#mynews").onclick = (ev) => { ev.preventDefault(); if (ev.target.closest("#nwx")) { sset(LS, "jm_news_hide", String(d.news.id)); const c = $("#mynews"); c.classList.add("out"); setTimeout(() => c.remove(), 220); return; } newsPage(d.news.id); };
    $("#mynews").onkeydown = (ev) => { if (ev.key === "Enter" && ev.target === ev.currentTarget) newsPage(d.news.id); };
  }
  if ($("#mcgo")) $("#mcgo").onclick = (ev) => { ev.stopPropagation(); mailsPage(); };
  if ($("#mcun")) $("#mcun").onclick = (ev) => { ev.stopPropagation(); mailsPage("", undefined, { u: true }); };
  if ($("#mctdb")) $("#mctdb").onclick = (ev) => { ev.stopPropagation(); mailsPage("", undefined, { td: true }); };
  if ($("#mcsp")) $("#mcsp").onclick = (ev) => { ev.stopPropagation(); spaceSheet(d, f, ax); };
  countUp(M);
}
