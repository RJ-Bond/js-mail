// ---------- Редактор новостей: пишется сразу в готовом виде, рядом — живой просмотр (приложение, телефон, MAX).
// Хранится по-прежнему текстом с простой разметкой (02-news.js): её понимают бот, старые новости и поиск
const NWEM = ["📣", "🎉", "✅", "⚠️", "🛠", "🔒", "📮", "📱", "💡", "🗓", "⏰", "🚀", "❤️", "🙏", "👋", "🔥", "🎄", "🎁", "☀️", "🌙", "📎", "🧹", "🩺", "⭐"];
const NWTPL = [
  ["🛠 Плановые работы", "Плановые работы", "**Когда:** 20 декабря, 23:00–23:30 (мск)\n\nПочта может быть недоступна до 30 минут.\n\n> Письма не потеряются — они придут, как только всё заработает.\n\nСпасибо за терпение 🙏", "work"],
  ["🎉 Обновление", "Новое в почте", "Мы обновили почту.\n\n## Что нового\n- **…** — …\n- **…** — …\n\n[[Открыть почту|mail]]", "upd"],
  ["⚠️ Важно", "Важно: осторожно, мошенники", "Мы **никогда** не просим пароль от почты в письмах и сообщениях.\n\n## Если пришло такое письмо\n- не отвечайте и не открывайте ссылки\n- нажмите «Это спам»\n- сомневаетесь — напишите администратору\n\n[[Написать администратору|help]]", "warn"],
];
// Местное время для поля «когда» и обратно в секунды
const dtLoc = (d) => new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 16);
const dtTxt = (ts) => { const d = new Date(ts * 1000); return d.getDate() + " " + MONG[d.getMonth()] + " в " + hhmm(d); };
// Поздравление с Новым годом: готовый текст и 31 декабря, 12:00 — администратор меняет что угодно и подтверждает
function nyGreet(r, done) {
  const at = new Date(new Date().getFullYear(), 11, 31, 12, 0);
  newsEdit(r, null, done, { t: "С Новым годом!", k: "fest", cv: "🎄", b: "Дорогие коллеги и друзья!\n\nПоздравляем вас с наступающим **Новым годом**! Пусть в нём будет больше хороших новостей, а письма приходят только нужные.\n\nСпасибо, что вы с нами! 🎄", at: at > new Date() ? at : null });
}
// Содержимое редактора → текст с разметкой
function nwMd(root) {
  const BL = /^(P|DIV|H[1-6]|UL|OL|LI|BLOCKQUOTE|HR|FIGURE|PRE|SECTION|ARTICLE|TABLE|TBODY|TR|TD)$/, out = [];
  // Знаки разметки — вокруг слова без крайних пробелов и отдельно на каждой строке
  const mark = (x, m) => x.split("\n").map((l) => { const k = /^(\s*)(.*?)(\s*)$/.exec(l); const v = k[2].split(m).join(""); return v ? k[1] + m + v + m + k[3] : l; }).join("\n");
  const inl = (n) => {
    let s = "";
    n.childNodes.forEach((c) => {
      if (c.nodeType === 3) { s += c.data.replace(/\u00a0/g, " ").replace(/[\u200b\ufeff]/g, "").replace(/\s*\n\s*/g, " "); return; }
      if (c.nodeType !== 1) return;
      const g = c.tagName;
      if (g === "BR") { s += "\n"; return; }
      let x = inl(c);
      if (BL.test(g)) { s += (s && !s.endsWith("\n") ? "\n" : "") + x + "\n"; return; }
      if (!x.trim()) { s += x; return; }
      const cs = c.style || {}, w = cs.fontWeight;
      if (g === "CODE") { s += mark(x, "`"); return; }
      if (g === "A" && /^https:\/\//.test(c.getAttribute("href") || "")) {
        const h = c.getAttribute("href").replace(/\s/g, "%20").replace(/\(/g, "%28").replace(/\)/g, "%29").replace(/"/g, "%22");
        s += x.trim() === h ? x : "[" + x.replace(/[[\]\n]/g, " ").trim() + "](" + h + ")"; return;
      }
      if (/^(S|STRIKE|DEL)$/.test(g) || /line-through/.test(cs.textDecoration || "")) x = mark(x, "~~");
      if (/^(I|EM)$/.test(g) || cs.fontStyle === "italic") x = mark(x, "__");
      if (/^(B|STRONG)$/.test(g) || w === "bold" || +w >= 600) x = mark(x, "**");
      s += x;
    });
    return s;
  };
  // Соседние куски одного оформления — одним: «**а****б**» → «**аб**»
  const txt = (n) => inl(n).replace(/\*\*\*\*|____|~~~~/g, "").replace(/[ \t]+\n/g, "\n").replace(/\n{2,}/g, "\n").trim();
  const one = (n) => txt(n).replace(/\s*\n\s*/g, " ");
  const put = (k, s) => { if (s) out.push({ k: k, s: s }); };
  const walk = (n) => {
    let run = null;
    const flush = () => { if (run) { put("p", txt(run)); run = null; } };
    n.childNodes.forEach((c) => {
      const g = c.nodeType === 1 ? c.tagName : "";
      if (!g || !BL.test(g)) { run = run || document.createElement("p"); run.appendChild(c.cloneNode(true)); return; }
      flush();
      if (c.dataset.img) put("img", "![](" + c.dataset.img + ")");
      else if (c.dataset.g) put("btn", "[[" + c.dataset.t + "|" + c.dataset.g + "]]");
      else if (g === "HR") put("hr", "---");
      else if (/^H\d$/.test(g)) put("h", one(c).replace(/\*\*/g, "") && "## " + one(c).replace(/\*\*/g, ""));
      else if (g === "UL" || g === "OL") c.querySelectorAll("li").forEach((l) => { const y = l.cloneNode(true); y.querySelectorAll("ul,ol").forEach((z) => z.remove()); const v = one(y); if (v) put("li", "- " + v); });
      else if (g === "BLOCKQUOTE") put("q", txt(c).split("\n").filter((l) => l.trim()).map((l) => "> " + l).join("\n"));
      else if ([...c.children].some((y) => BL.test(y.tagName))) walk(c);
      else put("p", txt(c));
    });
    flush();
  };
  walk(root);
  return out.reduce((a, b, i) => a + (i ? (out[i - 1].k === "h" || (b.k === "li" && out[i - 1].k === "li") ? "\n" : "\n\n") : "") + b.s, "");
}
// Сообщение в MAX — как его соберёт сервер (news_html, news_kb)
function nwMax(v, host) {
  const L = v.b.split("\n"), bt = L.map((l) => NWBTN.exec(l)).filter((m) => m && nwBtnOk(m[2])).slice(0, 3);
  const u = nwImg(v.cv) || (nwBlocks(v.b).find((b) => b.k === "img") || {}).u;
  const b = L.filter((l) => !NWIMG.test(l) && !NWBTN.test(l)).map((l) => (/^## /.test(l) ? "<b>" + nmd(l.slice(3).replace(/\*\*/g, "")) + "</b>" : /^-{3,}\s*$/.test(l) ? "———" : /^> ?/.test(l) ? "▎ " + nmd(l.replace(/^> ?/, "")) : nmd(l).replace(/^[-*] /, "• "))).join("\n").replace(/\n{3,}/g, "\n\n").trim();
  return '<div class="mxb" data-noen>' + (u ? '<img class="mxi1" src="' + u + '" alt="">' : "") + '<div class="mxm">' + nwk(v)[3] + " <b>" + e(v.t) + '</b><br><span class="mxr">━━━ <i>' + e(host) + "</i> ━━━</span><br>" + b.replace(/\n/g, "<br>") + "<br><br><i>Все новости — в мини-приложении, «Мой ящик».</i></div>" +
    bt.map((m) => '<div class="mxk">' + e(m[1]) + "</div>").join("") + '<div class="mxk2"><div class="mxk">📣 Открыть</div><div class="mxk">📮 Мой ящик</div></div></div>';
}
// Картинка: уменьшаем до 1600 точек, грузим на сервер → img/nw-….jpg
async function nwUpload(f) {
  if (!/^image\/(jpeg|png|webp|gif|bmp)$/.test(f.type)) throw new Error("Подойдёт картинка: JPEG, PNG или WebP");
  const src = URL.createObjectURL(f);
  try {
    const im = await new Promise((ok, no) => { const i = new Image(); i.onload = () => ok(i); i.onerror = () => no(new Error("Картинка не открылась — выберите другую")); i.src = src; });
    const k = Math.min(1, 1600 / Math.max(im.naturalWidth, im.naturalHeight)), c = document.createElement("canvas"), g = c.getContext("2d");
    c.width = Math.max(1, Math.round(im.naturalWidth * k)); c.height = Math.max(1, Math.round(im.naturalHeight * k));
    g.fillStyle = "#fff"; g.fillRect(0, 0, c.width, c.height); g.drawImage(im, 0, 0, c.width, c.height);
    const bl = await new Promise((ok, no) => c.toBlob((b) => (b ? ok(b) : no(new Error("Картинка не открылась — выберите другую"))), "image/jpeg", 0.86));
    const it = { name: "news.jpg" };
    await new Promise((ok, no) => upFile(bl, it, () => { if (it.st === "ok") ok(); else if (it.st === "err") no(new Error("Картинка: " + it.err)); }));
    return (await call("adm_news", { op: "img", f: it.f })).img;
  } finally { URL.revokeObjectURL(src); }
}
// Кнопка новости: надпись и куда ведёт — раздел приложения или ссылка → {t, g}
function nwBtnAsk() {
  return new Promise((res) => {
    const m = sheet("<h3>" + ic("plus") + ' Кнопка в новости</h3><div class="lbl">Надпись</div><input id="nzbt" maxlength="40" autocomplete="off" value="Открыть почту"><div class="lbl">Куда ведёт</div><div class="nzgo">' +
      Object.keys(NWGO).map((k, i) => '<button type="button" class="chip' + (i ? "" : " on") + '" data-gk="' + k + '">' + e(NWGO[k][0]) + "</button>").join("") + '<button type="button" class="chip" data-gk="">Ссылка на сайт</button></div>' +
      '<input id="nzbu" type="url" inputmode="url" placeholder="https://" autocapitalize="off" spellcheck="false" hidden><div class="btns"><button id="nzbo">' + ic("ok") + "Вставить</button></div>");
    const T = m.querySelector("#nzbt"), U = m.querySelector("#nzbu"), c0 = m.close; let k = "mail", typed = false, r = null;
    m.close = () => { c0(); res(r); };
    new MutationObserver((l, o) => { if (!m.isConnected) { o.disconnect(); res(r); } }).observe(document.body, { childList: true });
    T.oninput = () => { typed = true; };
    m.querySelectorAll("[data-gk]").forEach((b) => (b.onclick = () => {
      k = b.dataset.gk; hap("s"); m.querySelectorAll("[data-gk]").forEach((x) => x.classList.toggle("on", x === b));
      U.hidden = !!k; if (!typed) T.value = k ? "Открыть: " + NWGO[k][0].toLowerCase() : "Подробнее"; if (!k) U.focus();
    }));
    m.querySelector("#nzbo").onclick = () => {
      const t = T.value.replace(/[[\]|]/g, " ").trim(), g = k || U.value.trim();
      if (!t) return toast("Напишите, что будет на кнопке", true);
      if (!nwBtnOk(g) || /[\]|]/.test(g)) return toast("Нужна ссылка, начинающаяся с https://", true);
      r = { t: t, g: g }; m.close();
    };
  });
}
// «Что нового» из истории версий: отмечаем пункты — получается готовая новость
async function nwFromLog() {
  const r = await call("adm_news", { op: "log" }), V = r.vers || [];
  if (!V.length) throw new Error("История версий пока не загрузилась — попробуйте через час");
  const num = (v) => v.split(".").reduce((a, x) => a * 1000 + (+x || 0), 0), last = r.last ? num(r.last) : 0;
  const pre = (v, i) => (last ? num(v.v) > last : i === 0);
  // Длинный пункт — до первой законченной мысли
  const cut = (s) => { s = s.replace(/\*\*/g, "").trim(); if (s.length <= 170) return s; const k = s.slice(0, 170).search(/[.;](?=[^.;]*$)/); return k > 60 ? s.slice(0, k) : s.slice(0, 170).replace(/\s+\S*$/, "") + "…"; };
  return new Promise((res) => {
    const m = sheet("<h3>" + ic("refresh") + ' Что нового — из истории версий</h3><p class="muted">' + (last ? "Отмечено то, что вышло после прошлой такой новости (" + e(r.last) + ")." : "Отмечена последняя версия.") + " Уберите лишнее — текст потом можно править.</p>" +
      '<div class="nzlog">' + V.map((v, i) => '<div class="nzlv' + (pre(v, i) ? " open" : "") + '"><button type="button" class="nzlh" data-lv="' + i + '" aria-expanded="' + pre(v, i) + '"><b>' + e(v.v) + '</b><span class="muted" data-lc="' + i + '"></span>' + ic("chev") + '</button><div class="nzli">' +
        v.items.map((x, j) => '<label><input type="checkbox" data-li="' + i + ":" + j + '"' + (pre(v, i) ? " checked" : "") + "><span>" + e(cut(x)) + "</span></label>").join("") + "</div></div>").join("") + "</div>" +
      '<div class="btns"><button id="nzlo">' + ic("pen") + "Собрать новость</button></div>");
    const cnt = () => { let n = 0; V.forEach((v, i) => { const c = m.querySelectorAll('[data-li^="' + i + ':"]:checked').length; n += c; m.querySelector('[data-lc="' + i + '"]').textContent = c ? "выбрано: " + c : v.items.length + " " + plural(v.items.length, "пункт", "пункта", "пунктов"); }); m.querySelector("#nzlo").disabled = !n; };
    m.querySelectorAll("[data-lv]").forEach((b) => (b.onclick = () => { const o = b.parentNode.classList.toggle("open"); b.setAttribute("aria-expanded", String(o)); hap("s"); }));
    m.querySelectorAll("[data-li]").forEach((c) => (c.onchange = cnt)); cnt();
    m.querySelector("#nzlo").onclick = () => {
      const it = [...m.querySelectorAll("[data-li]:checked")].map((c) => { const [i, j] = c.dataset.li.split(":"); return "- " + cut(V[i].items[j]); });
      m.close(); res({ t: "Что нового в почте", k: "upd", cv: "", ver: r.cur, b: "Мы обновили почту — всё уже работает, делать ничего не нужно.\n\n## Что нового\n" + it.join("\n") + "\n\n[[Открыть почту|mail]]" });
    };
  });
}
// Кто видит новость: адреса человека против выбора {d, u}
const nwAud = (a, l) => !a || l.some((x) => (a.u || []).includes(x) || (a.d || []).includes(x.split("@")[1]));
const nwAudT = (a) => !a ? "всем" : (a.d || []).map((d) => "@" + d).concat((a.u || []).length ? [(a.d || []).length || a.u.length > 1 ? a.u.length + " " + plural(a.u.length, "адрес", "адреса", "адресов") : a.u[0]] : []).join(", ");

function newsEdit(r, n0, done, ps) {
  const DK = "jsm_nwdraft", dr = n0 || ps || (() => { try { return JSON.parse(sget(LS, DK) || "null"); } catch (x) { return null; } })() || {};
  const mdl = (ME && ME.mdoms) || [], wd = wide();
  // Как в линии сообщений бота: почтовые домены (больше двух — «+N»), точки — без ссылок
  const host = (mdl.length ? mdl.slice(0, 2).join(" · ") + (mdl.length > 2 ? " +" + (mdl.length - 2) : "") : (ME && ME.host) || "").replace(/\./g, "․");
  let K = NWK[dr.k || ""] ? dr.k || "" : "", CV = dr.cv || "", VER = dr.ver || "", AUD = dr.aud ? { d: (dr.aud.d || []).slice(), u: (dr.aud.u || []).slice() } : null;
  let AM = !AUD ? "all" : AUD.u.length ? "sel" : "dom", PV = "app";
  const tb = [["b", "Жирный (Ctrl+B)", "<b>Ж</b>"], ["i", "Курсив (Ctrl+I)", "<i>К</i>"], ["s", "Зачёркнутый", "<s>З</s>"], ["a", "Ссылка (Ctrl+K)", ic("link")], 0, ["h", "Заголовок раздела", "<b>H</b>"], ["l", "Список", ic("ul")], ["q", "Плашка «Важно»", ic("quote")], ["r", "Разделитель", "—"], 0, ["p", "Картинка", ic("img")], ["g", "Кнопка", ic("plus") + "<span>Кнопка</span>"], ["e", "Эмодзи", "🙂"]];
  const pin0 = dr.pin && dr.pin > Date.now() / 1000 ? new Date(dr.pin * 1000) : null;
  const m = sheet('<div class="nztop"><button type="button" class="ib nzx" data-close aria-label="Закрыть" title="Закрыть">' + ic("x") + "</button><b>" + (n0 ? "Изменить новость" : "Новая новость") + '</b><span class="seg nzsw"><button type="button" class="on" data-pm="0">Текст</button><button type="button" data-pm="1">' + ic("eye") + 'Вид</button></span><span class="sp"></span>' +
    (r.bot ? '<button type="button" class="sec" id="nwme" title="Придёт только вам в MAX">' + MXI("", "") + "<span>Прислать себе</span></button>" : "") + '<button type="button" id="nwo"></button></div>' +
    '<div class="nzg"><div class="nzL">' +
    (n0 ? "" : '<div class="nztp"><button type="button" class="chip" id="nwlog">' + ic("refresh") + "Из истории версий</button>" + NWTPL.map((x, i) => '<button type="button" class="chip" data-tp="' + i + '">' + e(x[0]) + "</button>").join("") + "</div>") +
    '<div class="nzks" role="radiogroup" aria-label="Вид новости">' + Object.keys(NWK).map((k) => '<button type="button" role="radio" data-nk="' + k + '" class="' + nwCls({ k: k }) + '">' + ic(NWK[k][1]) + NWK[k][0] + "</button>").join("") + "</div>" +
    '<div class="nzed card" id="nzed"><div id="nzcb"></div><div class="nzcf"><button type="button" class="sec" id="nzcp">' + ic("img") + 'Картинка</button><button type="button" class="sec" id="nzce">🙂 Эмодзи</button><button type="button" class="sec" id="nzcx" hidden>' + ic("x") + "Убрать</button></div>" +
    '<div class="nwem" id="nwcm" hidden>' + NWEM.map((x) => '<button type="button" data-ce="' + x + '">' + x + "</button>").join("") + "</div>" +
    '<div class="nzin"><textarea id="nwt" rows="1" maxlength="120" placeholder="Заголовок" aria-label="Заголовок"></textarea>' +
    '<div class="nwbar" role="toolbar" aria-label="Оформление">' + tb.map((x) => (x ? '<button type="button" data-md="' + x[0] + '" title="' + x[1] + '" aria-label="' + x[1] + '">' + x[2] + "</button>" : "<i></i>")).join("") + "</div>" +
    '<div class="nwem" id="nwem" hidden>' + NWEM.map((x) => '<button type="button" data-em="' + x + '">' + x + "</button>").join("") + "</div>" +
    '<div id="nwb" class="nzt" contenteditable="true" role="textbox" aria-multiline="true" aria-label="Текст новости" data-ph="Текст новости. Картинку можно вставить или перетащить сюда."></div><small id="nwbc" class="muted"></small></div></div>' +
    '<div class="card nzst"><h2>' + ic("userp") + 'Кому показать</h2><div class="seg nzau"><button type="button" data-am="all">Всем</button>' + (mdl.length > 1 || AM === "dom" ? '<button type="button" data-am="dom">Домену</button>' : "") + '<button type="button" data-am="sel">Выбранным</button></div><div id="nzaub"></div><div class="muted" id="nzaut"></div></div>' +
    '<div class="card nzst"><h2>' + ic("bell") + "Показ и рассылка</h2>" +
    tgl("nwp", "Закрепить вверху «Моего ящика»", "крупной карточкой до выбранного дня", !!pin0, "star") + '<div id="nzpw" class="nwat"><input type="date" id="nzpd" aria-label="Закрепить до"></div>' +
    tgl("nws", n0 ? "Разослать ещё раз в MAX" : "Разослать в MAX", '<span id="nwsn"></span>', !n0 && r.bot, "send") +
    '<div id="nwsl">' + tgl("nwq", "Без звука", "придёт тихо, не разбудит", false, "clock") + (n0 || !r.bot ? "" : '<div class="lbl">Когда</div><div class="nwat"><input type="datetime-local" id="nwat" aria-label="Когда отправить"><button type="button" class="sec" id="nwatx">Сразу</button></div><div class="muted">Пусто — сразу. Со временем новость появится и уйдёт в MAX в назначенную минуту.</div>') + "</div></div>" +
    '</div><div class="nzR"><div class="seg nzpv">' + [["app", "laptop", "Приложение"], ["tel", "phone", "Телефон"], ["max", "send", "MAX"]].map((x) => '<button type="button" data-pv="' + x[0] + '">' + ic(x[1]) + x[2] + "</button>").join("") + '</div><div id="nwpv" data-nopv></div></div></div><input type="file" id="nzfi" accept="image/*" hidden>');
  m.classList.add("nzm");
  const q = (s) => m.querySelector(s), T = q("#nwt"), B = q("#nwb"), S = q('[data-tg="nws"]'), Q = q('[data-tg="nwq"]'), P = q('[data-tg="nwp"]'), PD = q("#nzpd"), AT = q("#nwat"), FI = q("#nzfi");
  if (!r.bot) S.disabled = true;
  const day = (d) => dtLoc(d).slice(0, 10), plus = (n) => { const d = new Date(); d.setDate(d.getDate() + n); return d; };
  PD.min = day(new Date()); PD.max = day(plus(365)); PD.value = day(pin0 || plus(7));
  T.value = dr.t || "";
  const setB = (b) => { B.innerHTML = nwBody(b, true); };
  setB(dr.b);
  let busy = 0, tmr = null;
  const vals = () => {
    const v = { t: T.value.replace(/\s+/g, " ").trim(), b: nwMd(B), k: K, cv: CV, ver: VER };
    if (P.checked && PD.value) v.pin = Math.floor(new Date(PD.value + "T23:59:00").getTime() / 1000);
    if (AM !== "all") v.aud = AM === "dom" ? { d: AUD ? AUD.d : [], u: [] } : { d: [], u: AUD ? AUD.u : [] };
    return v;
  };
  const mxN = (a) => (r.mx || []).filter((l) => nwAud(a, l)).length || 0;
  const ppl = (n) => n + " " + plural(n, "пользователь", "пользователя", "пользователей");
  const btnT = () => { const b = q("#nwo"), at = AT && AT.value && S.checked; b.innerHTML = ic(at ? "clock" : n0 ? "ok" : "send") + (at ? "Запланировать" : n0 ? "Сохранить" : "Опубликовать"); };
  // Просмотр: та же разметка, что увидят люди
  const prev = () => {
    const v = vals(), n = Object.assign({}, v, { t: v.t || (LANG === "en" ? "Title" : "Заголовок"), b: v.b || (LANG === "en" ? "News text" : "Текст новости"), ts: n0 ? n0.ts : AT && AT.value ? new Date(AT.value).getTime() / 1000 : Date.now() / 1000, rx: (n0 && n0.rx) || {} });
    m.querySelectorAll("[data-pv]").forEach((b) => b.classList.toggle("on", b.dataset.pv === PV));
    const art = newsItem(n, { pv: true });
    q("#nwpv").className = "pv-" + PV;
    q("#nwpv").innerHTML = PV === "max" ? nwMax(n, host) : PV === "tel" ? '<div class="nzph1"><div class="nzps"><span>9:41</span></div><div class="nzpc">' + art + "</div></div>" : art;
  };
  const draw = (now) => {
    const v = vals(), len = v.b.length;
    q("#nzcb").innerHTML = nwCover(v); q("#nzed").className = "nzed card " + nwCls(v);
    q("#nzcx").hidden = !CV;
    m.querySelectorAll("[data-nk]").forEach((b) => { const o = b.dataset.nk === K; b.classList.toggle("on", o); b.setAttribute("aria-checked", String(o)); });
    T.style.height = "auto"; T.style.height = T.scrollHeight + "px";
    B.classList.toggle("emp", !v.b);
    q("#nwbc").textContent = len > 4500 ? len + " из 6000 знаков" + (len > 3000 ? " · в MAX уйдёт начало" : "") : len > 3000 ? "В MAX уйдёт начало, целиком — в приложении" : "";
    q("#nwbc").classList.toggle("warn", len > 6000);
    q("#nwsl").hidden = !S.checked; q("#nzpw").hidden = !P.checked;
    q("#nwsn").textContent = r.bot ? ppl(mxN(v.aud)) + (n0 ? " · изменения увидят и без рассылки" : "") : "бот не подключён";
    btnT();
    if (!n0 && !ps) sset(LS, DK, v.t || v.b ? JSON.stringify(v) : "");
    clearTimeout(tmr); if (now) prev(); else tmr = setTimeout(prev, 160);
  };
  // Кому: домены — кнопками, адреса — поиском по ящикам
  let BX = null;
  const audDraw = () => {
    m.querySelectorAll("[data-am]").forEach((b) => b.classList.toggle("on", b.dataset.am === AM));
    const H = q("#nzaub");
    if (AM === "all") H.innerHTML = "";
    else if (AM === "dom") {
      H.innerHTML = '<div class="nzgo">' + mdl.map((d) => '<button type="button" class="chip' + (AUD.d.includes(d) ? " on" : "") + '" data-ad="' + e(d) + '">@' + e(d) + "</button>").join("") + "</div>";
      H.querySelectorAll("[data-ad]").forEach((b) => (b.onclick = () => { const d = b.dataset.ad; AUD.d = AUD.d.includes(d) ? AUD.d.filter((x) => x !== d) : AUD.d.concat(d); hap("s"); audDraw(); draw(); }));
    } else {
      H.innerHTML = '<div class="nzgo" id="nzsel">' + AUD.u.map((a) => '<button type="button" class="chip on" data-au="' + e(a) + '" title="Убрать">' + e(a) + ic("x") + "</button>").join("") + '</div><input id="nzaq" placeholder="Найти ящик: имя или адрес" autocomplete="off" autocapitalize="off" spellcheck="false"><div class="nzgo" id="nzfnd"></div>';
      const I = H.querySelector("#nzaq"), F = H.querySelector("#nzfnd");
      const find = () => {
        if (!BX) { F.innerHTML = ""; call("boxes").then((d) => { BX = (d.boxes || []).map((x) => ({ a: String(x.a || "").toLowerCase(), n: x.name || "" })).filter((x) => x.a); if (F.isConnected) find(); }).catch(fail); return; }
        const s = I.value.trim().toLowerCase(), l = BX.filter((x) => !AUD.u.includes(x.a) && (!s || x.a.includes(s) || x.n.toLowerCase().includes(s))).slice(0, 12);
        F.innerHTML = l.map((x) => '<button type="button" class="chip" data-aa="' + e(x.a) + '" title="' + e(x.n) + '">' + ic("plus") + e(x.a) + "</button>").join("") || '<span class="muted">Ящик не найден</span>';
        F.querySelectorAll("[data-aa]").forEach((b) => (b.onclick = () => { AUD.u.push(b.dataset.aa); hap("s"); const v = I.value; audDraw(); q("#nzaq").value = v && ""; draw(); }));
      };
      I.oninput = find; find();
      H.querySelectorAll("[data-au]").forEach((b) => (b.onclick = () => { AUD.u = AUD.u.filter((x) => x !== b.dataset.au); hap("s"); audDraw(); draw(); }));
    }
    q("#nzaut").textContent = AM === "all" ? "Новость увидят все пользователи." : (AM === "dom" ? AUD.d : AUD.u).length ? "Остальные новость не увидят — ни в приложении, ни в MAX." : AM === "dom" ? "Выберите домен." : "Выберите хотя бы один ящик.";
  };
  m.querySelectorAll("[data-am]").forEach((b) => (b.onclick = () => { AM = b.dataset.am; AUD = AUD || { d: [], u: [] }; hap("s"); audDraw(); draw(); }));
  // Вставка цельного блока (картинка, кнопка, черта) после строки с курсором; дальше — пустая строка для текста
  const top = () => { const s = window.getSelection(); let n = s && s.rangeCount ? s.anchorNode : null; if (!n || !B.contains(n) || n === B) return null; while (n.parentNode !== B) n = n.parentNode; return n; };
  const caret = (el) => { const g = document.createRange(), s = window.getSelection(); g.selectNodeContents(el); g.collapse(false); s.removeAllRanges(); s.addRange(g); };
  let RNG = null;
  const keep = () => { const s = window.getSelection(); RNG = s.rangeCount && B.contains(s.anchorNode) ? s.getRangeAt(0).cloneRange() : null; };
  const back = () => { const s0 = window.getSelection(); if (document.activeElement === B && s0.rangeCount && B.contains(s0.anchorNode)) return; B.focus(); if (RNG && B.contains(RNG.startContainer)) { const s = window.getSelection(); s.removeAllRanges(); s.addRange(RNG); } else if (B.lastChild) caret(B.lastElementChild && !/FIGURE|HR/.test(B.lastElementChild.tagName) && !B.lastElementChild.dataset.g ? B.lastElementChild : B); };
  const block = (html) => {
    back();
    const t = document.createElement("template"); t.innerHTML = html; const el = t.content.firstElementChild, c = top(), p = document.createElement("p"); p.innerHTML = "<br>";
    if (!c) B.appendChild(el); else if (c.nodeType === 1 && !c.textContent.trim() && !c.dataset.img && !c.dataset.g && c.tagName !== "HR") c.replaceWith(el); else c.after(el);
    if (!el.nextElementSibling || el.nextElementSibling.dataset.img || el.nextElementSibling.dataset.g) el.after(p);
    caret(el.nextElementSibling); draw(); el.scrollIntoView({ block: "nearest" });
    return el;
  };
  const addPic = async (f) => {
    const url = URL.createObjectURL(f), el = block('<figure class="load" contenteditable="false"><img src="' + url + '" alt=""><span>Загружается…</span></figure>');
    busy++;
    try { const u = await nwUpload(f); const t = document.createElement("template"); t.innerHTML = nwBody("![](" + u + ")", true); el.replaceWith(t.content.firstElementChild); hap("s"); } catch (x) { el.remove(); fail(x); }
    busy--; URL.revokeObjectURL(url); if (m.isConnected) draw();
  };
  const setCv = async (f) => {
    q("#nzcb").classList.add("load"); busy++;
    try { CV = await nwUpload(f); hap("s"); } catch (x) { fail(x); }
    busy--; q("#nzcb").classList.remove("load"); if (m.isConnected) draw();
  };
  const inTag = (tag) => { const c = top(); if (!c) return false; const s = window.getSelection().anchorNode; return !!(s.nodeType === 1 ? s : s.parentNode).closest(tag) && B.contains((s.nodeType === 1 ? s : s.parentNode).closest(tag)); };
  try { document.execCommand("defaultParagraphSeparator", false, "p"); document.execCommand("styleWithCSS", false, false); } catch (x) { /* старый браузер */ }
  const cmd = (c, v) => { back(); document.execCommand(c, false, v); keep(); draw(); state(); };
  const md = (k) => {
    if (k === "b") cmd("bold"); else if (k === "i") cmd("italic"); else if (k === "s") cmd("strikeThrough");
    else if (k === "l") cmd("insertUnorderedList");
    else if (k === "h") cmd("formatBlock", inTag("h3") ? "p" : "h3");
    else if (k === "q") { back(); const c = top(), was = c && c.tagName === "BLOCKQUOTE"; if (was) { const p = document.createElement("p"); p.append(...c.childNodes); c.replaceWith(p); caret(p); } else { const b = document.createElement("blockquote"); if (c && c.nodeType === 1 && !c.dataset.img && !c.dataset.g && /^(P|DIV|H3)$/.test(c.tagName)) { b.append(...c.childNodes); c.replaceWith(b); } else if (c) c.after(b); else B.appendChild(b); if (!b.firstChild) b.innerHTML = "<br>"; if (!b.nextElementSibling) { const p = document.createElement("p"); p.innerHTML = "<br>"; b.after(p); } caret(b); } keep(); draw(); state(); }
    else if (k === "r") block("<hr>");
    else if (k === "p") { keep(); FI.dataset.to = "txt"; FI.click(); }
    else if (k === "g") { keep(); nwBtnAsk().then((x) => { if (x) block(nwBody("[[" + x.t + "|" + x.g + "]]", true)); }); }
    else if (k === "e") q("#nwem").hidden = !q("#nwem").hidden;
    else if (k === "a") {
      // Выделение запоминаем: окно ввода забирает фокус у текста
      keep(); const g = RNG, sel = g && !g.collapsed;
      askText("Ссылка", "Куда ведёт ссылка — адрес, начинающийся с https://", "https://", "Вставить").then((u) => {
        if (!u) return;
        if (!/^https:\/\/\S+$/.test(u.trim())) return toast("Нужна ссылка, начинающаяся с https://", true);
        RNG = g; back();
        document.execCommand(sel ? "createLink" : "insertHTML", false, sel ? u.trim() : '<a href="' + e(u.trim()) + '">' + e(u.trim().replace(/^https:\/\//, "")) + "</a>&nbsp;");
        keep(); draw();
      });
    }
  };
  // Подсветка кнопок: где сейчас курсор
  const state = () => {
    if (!m.isConnected) { document.removeEventListener("selectionchange", state); return; }
    const s = window.getSelection(); if (!s.rangeCount || !B.contains(s.anchorNode)) return;
    const on = { b: document.queryCommandState("bold") && !inTag("h3"), i: document.queryCommandState("italic"), s: document.queryCommandState("strikeThrough"), l: inTag("ul"), h: inTag("h3"), q: inTag("blockquote"), a: inTag("a") };
    m.querySelectorAll("[data-md]").forEach((b) => b.classList.toggle("on", !!on[b.dataset.md]));
  };
  document.addEventListener("selectionchange", state);
  m.querySelectorAll("[data-md], [data-em]").forEach((b) => { b.onmousedown = (ev) => ev.preventDefault(); });
  m.querySelectorAll("[data-md]").forEach((b) => (b.onclick = () => md(b.dataset.md)));
  m.querySelectorAll("[data-em]").forEach((b) => (b.onclick = () => { back(); document.execCommand("insertText", false, b.dataset.em); keep(); draw(); }));
  m.querySelectorAll("[data-ce]").forEach((b) => (b.onclick = () => { CV = b.dataset.ce; q("#nwcm").hidden = true; hap("s"); draw(); }));
  m.querySelectorAll("[data-nk]").forEach((b) => (b.onclick = () => { K = b.dataset.nk; hap("s"); draw(); }));
  q("#nzcp").onclick = () => { FI.dataset.to = "cv"; FI.click(); };
  q("#nzce").onclick = () => { q("#nwcm").hidden = !q("#nwcm").hidden; };
  q("#nzcx").onclick = () => { CV = ""; hap("s"); draw(); };
  FI.onchange = () => { const f = FI.files && FI.files[0]; FI.value = ""; if (f) (FI.dataset.to === "cv" ? setCv : addPic)(f); };
  // Шаблон или история версий поверх написанного — только с согласия
  const fill = async (get) => {
    if ((T.value.trim() || nwMd(B)) && !(await ask("Заменить написанное?"))) return;
    try { const x = await get(); if (!x || !m.isConnected) return; T.value = x.t; K = x.k || ""; CV = x.cv || ""; VER = x.ver || ""; setB(x.b); hap("s"); draw(true); } catch (x) { fail(x); }
  };
  m.querySelectorAll("[data-tp]").forEach((b) => (b.onclick = () => { const x = NWTPL[+b.dataset.tp]; fill(() => ({ t: x[1], b: x[2], k: x[3] })); }));
  if (q("#nwlog")) q("#nwlog").onclick = () => fill(nwFromLog);
  m.querySelectorAll("[data-pv]").forEach((b) => (b.onclick = () => { PV = b.dataset.pv; hap("s"); prev(); }));
  m.querySelectorAll("[data-pm]").forEach((b) => (b.onclick = () => { const on = b.dataset.pm === "1"; m.querySelectorAll("[data-pm]").forEach((x) => x.classList.toggle("on", x === b)); m.classList.toggle("pvon", on); if (on) prev(); m.querySelector(".sheet").scrollTop = 0; }));
  B.addEventListener("click", (ev) => { const x = ev.target.closest(".nzdel"); if (x) { ev.preventDefault(); x.parentNode.remove(); hap("s"); draw(); } });
  B.addEventListener("keydown", (ev) => {
    // Enter в пустой строке плашки или после заголовка — обычный абзац
    if (ev.key === "Enter" && !ev.shiftKey && !ev.isComposing) {
      const c = top();
      if (c && c.tagName === "BLOCKQUOTE") {
        ev.preventDefault();
        const s = window.getSelection(), g = s.getRangeAt(0).cloneRange(); g.setStart(c, 0);
        const t = document.createElement("div"); t.appendChild(g.cloneContents());
        if (!c.textContent.trim() || /<br>\s*$/.test(t.innerHTML)) {
          const lb = [...c.querySelectorAll("br")].pop(); if (lb && c.textContent.trim()) lb.remove();
          const p = document.createElement("p"); p.innerHTML = "<br>"; if (c.textContent.trim()) c.after(p); else c.replaceWith(p); caret(p);
        } else document.execCommand("insertLineBreak");
        draw(); return;
      }
    }
    if (!(ev.ctrlKey || ev.metaKey)) return;
    const k = { b: "b", i: "i", k: "a" }[ev.key.toLowerCase()] || { KeyB: "b", KeyI: "i", KeyK: "a" }[ev.code];
    if (k) { ev.preventDefault(); md(k); }
  });
  // Вставка: картинка — картинкой, текст — только с нашей разметкой
  B.addEventListener("paste", (ev) => {
    const cd = ev.clipboardData; if (!cd) return;
    ev.preventDefault();
    const f = [...(cd.files || [])].find((x) => /^image\//.test(x.type)), h = cd.getData("text/html"), t = cd.getData("text/plain");
    if (f && !(t && h)) { keep(); addPic(f); return; }
    const d = document.createElement("div"); if (h) d.innerHTML = edClean(h);
    const x = h ? nwMd(d) : t;
    if (!/\n/.test(x.trim())) document.execCommand("insertHTML", false, nmd(x.trim()) + (/\s$/.test(x) ? " " : "")); else document.execCommand("insertHTML", false, nwBody(x, true));
    draw();
  });
  const E = q("#nzed");
  E.addEventListener("dragover", (ev) => { if ([...ev.dataTransfer.types].includes("Files")) { ev.preventDefault(); E.classList.add("drop"); } });
  E.addEventListener("dragleave", (ev) => { if (!E.contains(ev.relatedTarget)) E.classList.remove("drop"); });
  E.addEventListener("drop", (ev) => {
    E.classList.remove("drop"); const f = ev.dataTransfer.files && ev.dataTransfer.files[0]; if (!f) return;
    ev.preventDefault();
    if (ev.target.closest && ev.target.closest("#nzcb")) return setCv(f);
    const g = document.caretRangeFromPoint && document.caretRangeFromPoint(ev.clientX, ev.clientY); RNG = g && B.contains(g.startContainer) ? g : null; addPic(f);
  });
  B.addEventListener("blur", keep); B.oninput = () => draw();
  T.oninput = () => { if (/\n/.test(T.value)) T.value = T.value.replace(/\n+/g, " "); draw(); };
  T.onkeydown = (ev) => { if (ev.key === "Enter") { ev.preventDefault(); if (!B.firstChild) B.innerHTML = "<p><br></p>"; B.focus(); caret(B.firstElementChild || B); } };
  S.onchange = P.onchange = PD.onchange = () => draw();
  if (AT) {
    AT.min = dtLoc(new Date()); if (ps && ps.at) AT.value = dtLoc(ps.at);
    AT.oninput = () => draw(); q("#nwatx").onclick = () => { AT.value = ""; draw(); };
  }
  audDraw(); draw(true); setTimeout(() => { if (m.isConnected) draw(); }, 60);
  if (!n0 && !ps && (dr.t || dr.b)) toast("Восстановлен черновик");
  const ready = () => {
    if (busy) { toast("Картинка ещё загружается — секунду", true); return null; }
    const v = vals();
    if (!v.t || !v.b) { toast("Нужны заголовок и текст", true); return null; }
    if (v.b.length > 6000) { toast("Текст длиннее 6000 знаков — сократите его", true); return null; }
    if (v.aud && !v.aud.d.length && !v.aud.u.length) { toast("Выберите, кому показать новость", true); q(".nzau").scrollIntoView({ block: "center" }); return null; }
    return v;
  };
  if (q("#nwme")) q("#nwme").onclick = async (ev) => {
    const v = ready(); if (!v) return;
    const bt = ev.currentTarget; bt.disabled = true;
    try { await call("adm_news", Object.assign({ op: "test" }, v)); toast("Отправил вам в MAX — посмотрите, как выглядит"); } catch (x) { fail(x); }
    bt.disabled = false;
  };
  q("#nwo").onclick = async () => {
    const v = ready(); if (!v) return;
    const send = S.checked, n = mxN(v.aud);
    if (send && AT && AT.value) {
      const ts = Math.floor(new Date(AT.value).getTime() / 1000);
      if (!(ts > Date.now() / 1000 + 60)) return toast("Это время уже прошло — выберите позже или нажмите «Сразу»", true);
      if (!(await ask((r.later ? "Уже запланирована новость «" + r.later.t + "» — новая её заменит. " : "") + dtTxt(ts) + " сообщение в MAX получат: " + ppl(n) + ". Запланировать?"))) return;
      try { await call("adm_news", Object.assign({ op: "sched", at: ts, silent: Q.checked }, v)); if (!ps) sset(LS, DK, ""); m.close(); hap("n", "success"); toast("Запланировано: " + dtTxt(ts)); done(); } catch (x) { fail(x); }
      return;
    }
    if (send && !(await ask((n0 ? "Разослать новость ещё раз: " : "Разослать новость: ") + n + " " + plural(n, "пользователь получит", "пользователя получат", "пользователей получат") + " сообщение в MAX. Продолжить?"))) return;
    const bt = q("#nwo"); bt.disabled = true;
    try {
      await call("adm_news", Object.assign({ op: n0 ? "edit" : "add", send: send, silent: Q.checked }, v, n0 ? { id: n0.id } : {}));
      if (!n0) sset(LS, DK, "");
      m.close(); hap("n", "success"); toast(n0 ? "Новость изменена" : send ? "Опубликовано — рассылка пошла" : "Новость опубликована"); done();
    } catch (x) { fail(x); bt.disabled = false; }
  };
  if (wd && !dr.t) setTimeout(() => T.focus(), 80);
}
// Карточка «Новости» у администратора: что опубликовано, кому, сколько открыли и как прошла рассылка
async function newsAdmin(box, again) {
  let r;
  try { r = await call("adm_news", { op: "list" }); } catch (x) { box.innerHTML = ""; return; }
  const now = Date.now() / 1000, rn = (n) => NWRX.filter((x) => (n.rx || {})[x[0]]).map((x) => x[1] + " " + n.rx[x[0]]).join("  ");
  const sent = (n) => !n.sent ? "только в приложении" : n.sent.done ? "в MAX: " + n.sent.ok + " из " + n.sent.tot + (n.sent.bad ? ", не дошло " + n.sent.bad : "") : "рассылается… " + (n.sent.ok + n.sent.bad) + " из " + n.sent.tot;
  const st = (icn, t, tip, cl) => '<span class="' + (cl || "") + '" title="' + e(tip) + '">' + ic(icn) + e(t) + "</span>";
  const row = (n) => {
    const s = n.st || {}, hb = nwBlocks(n.b).some((b) => b.k === "btn");
    return '<div class="nzar ' + nwCls(n) + '"><span class="nzi">' + (nwImg(n.cv) ? '<img src="' + nwImg(n.cv) + '" alt="" loading="lazy">' : e(nwEmo(n))) + '</span><div class="t"><b data-noen>' + e(newsT(n.t)) + '</b><div class="muted">' + nwk(n)[0] + " · " + nwDate(n.ts) + (n.aud ? " · " + e(nwAudT(n.aud)) : "") + (n.pin > now ? " · закреплена до " + nwDate(n.pin) : "") + '</div><div class="nzs">' +
      st("eye", "открыли " + (s.v || 0), "Сколько пользователей открыли новость") + (hb ? st("ok", "нажали кнопку " + (s.c || 0), "Сколько пользователей нажали кнопку в новости") : "") +
      st("send", sent(n), "Рассылка в MAX", n.sent && n.sent.done && n.sent.bad ? "bad" : "") + (rn(n) ? "<span>" + rn(n) + "</span>" : "") + "</div>" + (n.sent && !n.sent.done ? '<div class="nwdl"><i class="ok" style="width:' + Math.round((n.sent.ok / Math.max(1, n.sent.tot)) * 100) + '%"></i></div>' : "") +
      '</div><div class="act"><button class="sec ib" data-nwe="' + e(n.id) + '" aria-label="Изменить" title="Изменить">' + ic("pen") + '</button><button class="sec ib" data-nwd="' + e(n.id) + '" aria-label="Удалить" title="Удалить">' + ic("trash") + "</button></div></div>";
  };
  const all = newsAdmin.all, L = all ? r.news : r.news.slice(0, 6);
  box.innerHTML = '<div class="card"><div class="chead"><h2>' + ic("news") + ' Новости</h2><button id="nwa">' + ic("pen") + "Написать</button></div>" +
    (r.later ? '<div class="nwlt"><span class="tic">' + ic("clock") + '</span><div class="t"><b>' + e(r.later.t) + '</b><div class="muted">Уйдёт ' + e(nwAudT(r.later.aud)) + " " + e(dtTxt(r.later.ts)) + '</div></div><button class="sec" id="nwlx">' + ic("x") + "Отменить</button></div>"
      : festNY() === "pre" && r.bot ? '<div class="nwlt"><span class="tic">' + ic("gift") + '</span><div class="t"><b>Поздравить всех с Новым годом</b><div class="muted">Текст готов — поправьте и выберите время</div></div><button id="nwny">Поздравить</button></div>' : "") +
    (L.length ? L.map(row).join("") + (L.length < r.news.length ? '<div class="btns"><button class="sec" id="nwall">Показать все: ' + r.news.length + "</button></div>" : "")
      : empty("news", "Новостей пока нет", "Новость увидят все пользователи на «Мой ящик» в мини-приложении и на сайте, а бот пришлёт её в MAX.", "", "empty-news")) + "</div>";
  const re = () => newsAdmin(box, 0);
  if (box.querySelector("#nwny")) box.querySelector("#nwny").onclick = () => nyGreet(r, re);
  if (box.querySelector("#nwall")) box.querySelector("#nwall").onclick = () => { newsAdmin.all = true; re(); };
  if (box.querySelector("#nwlx")) box.querySelector("#nwlx").onclick = async () => {
    if (!(await ask("Отменить отправку? Новость не увидит никто, текст не сохранится."))) return;
    try { await call("adm_news", { op: "unsched" }); toast("Отправка отменена"); re(); } catch (x) { fail(x); }
  };
  box.querySelector("#nwa").onclick = () => newsEdit(r, null, re);
  box.querySelectorAll("[data-nwe]").forEach((b) => (b.onclick = () => newsEdit(r, r.news.find((n) => n.id === b.dataset.nwe), re)));
  box.querySelectorAll("[data-nwd]").forEach((b) => (b.onclick = async () => {
    if (!(await ask("Удалить новость? Сообщения в MAX останутся у людей."))) return;
    try { await call("adm_news", { op: "del", id: b.dataset.nwd }); toast("Удалено"); re(); } catch (x) { fail(x); }
  }));
  if ((again || 0) < 40 && r.news.some((n) => n.sent && !n.sent.done)) setTimeout(() => { if (box.isConnected) newsAdmin(box, (again || 0) + 1); }, 4000);
}
