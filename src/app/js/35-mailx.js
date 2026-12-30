// ---------- Почта: папки (цвет, значок, порядок, меню), выбор писем, перетаскивание, «Напомнить позже», адресная книга, рассылки
// Свёрнутые ветки папок (id родителей)
let FCLD = (() => { try { const v = JSON.parse(sget(LS, "jsm_fcld") || "[]"); return Array.isArray(v) ? v : []; } catch (x) { return []; } })();
const FCOL = { red: "#ef4444", orange: "#f97316", yellow: "#eab308", green: "#22c55e", teal: "#14b8a6", blue: "#3b82f6", violet: "#8b5cf6", pink: "#ec4899", gray: "#94a3b8" };
const FCOLN = { red: "Красный", orange: "Оранжевый", yellow: "Жёлтый", green: "Зелёный", teal: "Бирюзовый", blue: "Синий", violet: "Фиолетовый", pink: "Розовый", gray: "Серый" };
const FICS = ["folder", "work", "home", "cart", "card", "heart", "star", "tag", "user", "gift", "pkg", "news", "globe", "lock", "chart", "bell"];
const FSYS = ["inbox", "flagged", "drafts", "sent", "snoozed", "archive", "junk", "trash"];
// Дерево папок списком: системные, затем свои (в порядке пользователя, иначе по имени); подпапки — сразу под родителем
function folderTree(list, fp, all) {
  fp = fp || {};
  const o = fp.o || [], hid = new Set(fp.h || []), ids = new Set(list.map((x) => x.id)), kids = {};
  list.forEach((x) => { const p = x.parent && ids.has(x.parent) ? x.parent : ""; (kids[p] = kids[p] || []).push(x); });
  const rk = (x) => { const i = FSYS.indexOf(frole(x)); return i < 0 ? 50 : i; };
  const ps = (x) => { const i = o.indexOf(x.id); return i < 0 ? 1e4 : i; };
  const cmp = (a, b) => rk(a) - rk(b) || ps(a) - ps(b) || fnm(a).localeCompare(fnm(b), "ru");
  const out = [];
  const walk = (p, d, h) => (kids[p] || []).sort(cmp).forEach((x) => { const hh = h || hid.has(x.id); x.depth = d; x.hid = hh; if (all || !hh) out.push(x); walk(x.id, d + 1, hh); });
  walk("", 0, false);
  return out;
}
const fIcon = (x, fp) => ((fp && fp.i) || {})[x.id] || FICON[frole(x)] || "folder";
const fColor = (x, fp) => FCOL[((fp && fp.c) || {})[x.id]] || "";
const ownFolder = (x) => !x.role && x.id !== "@flagged" && frole(x) !== "snoozed";

// Цвет и значок папки
function fstyleSheet(f, fp, done) {
  let c = ((fp && fp.c) || {})[f.id] || "", i = ((fp && fp.i) || {})[f.id] || "";
  const m = sheet("<h3>" + ic("folder") + " " + e(fnm(f)) + '</h3><div class="lbl">Цвет</div><div class="fcols">' +
    '<button data-c="" class="fc0" title="Без цвета" aria-label="Без цвета">' + ic("x") + "</button>" +
    Object.keys(FCOL).map((k) => '<button data-c="' + k + '" style="--fc:' + FCOL[k] + '" title="' + FCOLN[k] + '" aria-label="' + FCOLN[k] + '"></button>').join("") +
    '</div><div class="lbl">Значок</div><div class="fics">' + FICS.map((k) => '<button data-i="' + k + '" aria-label="Значок">' + ic(k) + "</button>").join("") +
    '</div><div class="btns"><button id="fss">' + ic("check") + "Сохранить</button></div>");
  const mark = () => {
    m.querySelectorAll("[data-c]").forEach((b) => b.classList.toggle("on", b.dataset.c === c));
    m.querySelectorAll("[data-i]").forEach((b) => { b.classList.toggle("on", b.dataset.i === (i || "folder")); b.style.color = FCOL[c] || ""; });
  };
  m.querySelectorAll("[data-c]").forEach((b) => (b.onclick = () => { c = b.dataset.c; hap("s"); mark(); }));
  m.querySelectorAll("[data-i]").forEach((b) => (b.onclick = () => { i = b.dataset.i === "folder" ? "" : b.dataset.i; hap("s"); mark(); }));
  mark();
  m.querySelector("#fss").onclick = async () => { try { const r = await call("myfpref", { op: "set", id: f.id, c: c, i: i }); m.close(); hap("s"); done(r.fp); } catch (x) { fail(x); } };
}

// «Напомнить позже»: письма уходят в «Отложено» и в срок возвращаются во «Входящие»
function snoozeAsk(ids, done) {
  laterSheet(async (ts) => {
    try { const r = await call("mysnooze", { ids: ids, at: Math.floor(ts / 1000) }); hap("s"); toast(r.message.replace("в срок", whenTxt(ts))); if (done) done(); } catch (x) { fail(x); }
  }, "snz");
}

// Заблокировать отправителя: новые письма от него — сразу в «Спам»
async function blockSender(addr, done) {
  addr = String(addr || "").trim().toLowerCase();
  if (!addr) return toast("Адрес отправителя неизвестен", true);
  if (!(await ask("Заблокировать " + addr + "? Его новые письма будут сразу уходить в «Спам». Снять блокировку — в «Профиль» → «Почта» → «Правила для входящих»."))) return;
  try { const r = await call("myrule", { op: "add", kind: "from", v: addr, act: "block" }); hap("s"); toast(r.message); if (done) done(); } catch (x) { fail(x); }
}

// Отписка: https — страница отправителя, mailto — готовое письмо
async function unsubGo(u) {
  u = String(u || "");
  if (/^https:/i.test(u)) {
    if (!(await ask("Открыть страницу отписки отправителя? Обычно отписка срабатывает сразу или после одной кнопки."))) return;
    if (INMAX()) openLink(u); else window.open(u, "_blank", "noopener");
    return;
  }
  const mm = /^mailto:([^?]+)(?:\?(.*))?$/i.exec(u); if (!mm) return toast("Ссылка отписки непонятная", true);
  const qs = new URLSearchParams(mm[2] || "");
  compose({ to: decodeURIComponent(mm[1]), subj: qs.get("subject") || "unsubscribe", text: qs.get("body") || "unsubscribe" });
}

// Адресная книга: свои контакты; они первыми подсказываются при вводе адреса
async function bookSheet(pre) {
  let L;
  try { L = (await call("mybook", { op: "list" })).list || []; } catch (x) { return fail(x); }
  const row = (c) => '<div class="li" style="cursor:default">' + avatar(c.n || c.e, c.e) + '<div class="t"><div class="a">' + e(c.n || c.e) + "</div>" + (c.n ? '<div class="muted">' + e(c.e) + "</div>" : "") +
    '</div><button class="sec ib" data-bw="' + e(c.e) + '" data-bn="' + e(c.n || "") + '" title="Написать" aria-label="Написать">' + ic("pen") + '</button><button class="sec ib dz" data-bd="' + e(c.e) + '" title="Удалить" aria-label="Удалить">' + ic("trash") + "</button></div>";
  const list = () => (L.length ? L.map(row).join("") : '<div class="esm">' + empty("user", "Адресная книга пуста", "Адреса из книги первыми подсказываются, когда вы пишете письмо.") + "</div>");
  const m = sheet("<h3>" + ic("user") + ' Адресная книга</h3><div class="list" id="bkl">' + list() + '</div><div class="rform"><div class="lbl">Новый контакт</div>' +
    '<input id="bkn" maxlength="80" placeholder="Имя"><input id="bke" inputmode="email" autocapitalize="off" spellcheck="false" maxlength="120" placeholder="адрес@почта.ру">' +
    '<div class="btns"><button id="bka">' + ic("plus") + "Сохранить</button></div></div>" +
    '<div class="rform"><div class="lbl">Загрузить контакты</div><div class="muted">Файл vCard (.vcf) или CSV. <b>Gmail:</b> contacts.google.com → «Экспортировать» → vCard или Google CSV. <b>Яндекс:</b> Почта → «Контакты» → «⋯» → «Сохранить контакты в файл». <b>iPhone:</b> iCloud.com → «Контакты» → выбрать все → «Экспортировать vCard». <b>Outlook:</b> «Люди» → «Управление» → «Экспорт контактов».</div>' +
    '<div class="btns"><label class="btn sec" for="bkf">' + ic("clip") + 'Выбрать файл</label><input type="file" id="bkf" accept=".vcf,.vcard,.csv,text/vcard,text/x-vcard,text/csv" hidden></div><div class="muted" id="bki"></div></div>');
  m.querySelector("#bkf").onchange = async (ev) => {
    const f = ev.target.files && ev.target.files[0], st = m.querySelector("#bki");
    ev.target.value = "";
    if (!f) return;
    if (f.size > 8 * 1048576) return toast("Файл больше 8 МБ", true);
    let c;
    try { c = bookParse(await bookRead(f)); } catch (x) { return toast("Не удалось прочитать файл", true); }
    if (!c.length) return toast("В файле не нашлось адресов почты", true);
    if (!(await ask("Загрузить " + c.length + " " + plural(c.length, "адрес", "адреса", "адресов") + "? Уже записанные в книге не изменятся, у них только дополнится пустое имя.", { ok: "Загрузить" }))) return;
    let add = 0, upd = 0, skip = 0;
    try {
      for (let i = 0; i < c.length && i < 3000; i += 300) {
        st.textContent = "Загружаю… " + Math.min(i + 300, c.length) + " из " + c.length;
        const r = await call("mybook", { op: "import", list: c.slice(i, i + 300) });
        add += r.add || 0; upd += r.upd || 0; skip += r.skip || 0;
      }
      st.textContent = "";
      toast("Добавлено: " + add + (upd ? ", дополнено имён: " + upd : "") + (skip ? ", пропущено: " + skip : ""));
      L = (await call("mybook", { op: "list" })).list || [];
      m.querySelector("#bkl").innerHTML = list(); bind();
    } catch (x) { st.textContent = ""; fail(x); }
  };
  if (pre) { m.querySelector("#bkn").value = pre.n || ""; m.querySelector("#bke").value = pre.e || ""; }
  const bind = () => {
    m.querySelectorAll("[data-bw]").forEach((b) => (b.onclick = () => { m.close(); compose({ to: b.dataset.bn ? b.dataset.bn.replace(/[<>",;]/g, "") + " <" + b.dataset.bw + ">" : b.dataset.bw }); }));
    m.querySelectorAll("[data-bd]").forEach((b) => (b.onclick = async () => {
      try { await call("mybook", { op: "del", e: b.dataset.bd }); L = L.filter((x) => x.e !== b.dataset.bd); m.querySelector("#bkl").innerHTML = list(); bind(); hap("s"); } catch (x) { fail(x); }
    }));
  };
  bind();
  m.querySelector("#bka").onclick = async () => {
    const n = m.querySelector("#bkn").value.trim(), a = m.querySelector("#bke").value.trim(), b = m.querySelector("#bka");
    if (!a) return toast("Введите адрес", true);
    b.disabled = true;
    try {
      const r = await call("mybook", { op: "add", e: a, n: n }); toast(r.message);
      L = L.filter((x) => x.e !== a.toLowerCase()).concat([{ e: a.toLowerCase(), n: n }]);
      m.querySelector("#bkl").innerHTML = list(); bind(); m.querySelector("#bkn").value = ""; m.querySelector("#bke").value = "";
    } catch (x) { fail(x); } finally { b.disabled = false; }
  };
}

// Файл контактов: UTF-8, а если в нём «кракозябры» — Windows-1251 (старые выгрузки Outlook и Яндекса)
async function bookRead(f) {
  const b = await f.arrayBuffer();
  let t = new TextDecoder("utf-8").decode(b);
  if (/\uFFFD/.test(t)) { try { t = new TextDecoder("windows-1251").decode(b); } catch (x) { /* нет такой кодировки */ } }
  return t.replace(/^\uFEFF/, "");
}
// vCard (Gmail, Яндекс, iPhone, Android) или CSV (Google CSV, Outlook, Яндекс) → [{e, n}]
function bookParse(t) {
  const out = [], seen = new Set();
  const put = (e0, n) => { const e1 = String(e0 || "").trim().toLowerCase().replace(/^mailto:/, ""); if (/^[^@\s<>",;]+@[a-z0-9.-]+\.[a-z0-9-]{2,}$/.test(e1) && !seen.has(e1)) { seen.add(e1); out.push({ e: e1, n: String(n || "").replace(/\s+/g, " ").trim().slice(0, 80) }); } };
  if (/BEGIN:VCARD/i.test(t)) {
    const qp = (s) => { try { return decodeURIComponent(s.replace(/=\r?\n/g, "").replace(/=([0-9A-F]{2})/gi, "%$1")); } catch (x) { return s; } };
    const lines = t.replace(/\r\n|\r/g, "\n").replace(/\n[ \t]/g, "").split("\n");
    let n = "", fn = "", em = [];
    for (const l of lines) {
      const i = l.indexOf(":"); if (i < 0) continue;
      const k = l.slice(0, i).toUpperCase(), v0 = l.slice(i + 1), v = /QUOTED-PRINTABLE/.test(k) ? qp(v0) : v0;
      const un = (s) => s.replace(/\\([,;nN\\])/g, (x, c) => (c === "n" || c === "N" ? " " : c));
      if (k === "BEGIN") { n = ""; fn = ""; em = []; }
      else if (/^(ITEM\d+\.)?FN\b/.test(k)) fn = un(v);
      else if (/^(ITEM\d+\.)?N\b/.test(k)) { const p = v.split(";").map(un); n = [p[1], p[2], p[0]].filter(Boolean).join(" "); }
      else if (/^(ITEM\d+\.)?EMAIL\b/.test(k)) em.push(v.trim());
      else if (k === "END") { em.forEach((x) => put(x, fn || n)); em = []; }
    }
    return out;
  }
  // CSV: разделитель — запятая или точка с запятой, поля в кавычках
  const sep = (t.split("\n")[0].match(/;/g) || []).length > (t.split("\n")[0].match(/,/g) || []).length ? ";" : ",";
  const rows = []; let row = [], f = "", q = false;
  for (let i = 0; i < t.length; i++) {
    const ch = t[i];
    if (q) { if (ch === '"') { if (t[i + 1] === '"') { f += '"'; i++; } else q = false; } else f += ch; }
    else if (ch === '"') q = true;
    else if (ch === sep) { row.push(f); f = ""; }
    else if (ch === "\n" || ch === "\r") { if (ch === "\r" && t[i + 1] === "\n") i++; row.push(f); rows.push(row); row = []; f = ""; }
    else f += ch;
  }
  if (f || row.length) { row.push(f); rows.push(row); }
  if (rows.length < 2) return out;
  const h = rows[0].map((x) => x.trim().toLowerCase());
  const col = (re) => h.findIndex((x) => re.test(x));
  const ce = h.map((x, i) => (/e-?mail|почт|адрес эл/.test(x) && !/type|тип|label|метка/.test(x) ? i : -1)).filter((i) => i >= 0);
  const cn = col(/^(name|display name|отображаемое имя|имя и фамилия|полное имя|full name)$/), cf = col(/^(first name|given name|имя)$/), cl = col(/^(last name|family name|фамилия)$/);
  for (const r of rows.slice(1)) {
    const nm = cn >= 0 && r[cn] ? r[cn] : [cf >= 0 ? r[cf] : "", cl >= 0 ? r[cl] : ""].filter(Boolean).join(" ");
    const es = ce.length ? ce.map((i) => r[i] || "") : r.filter((x) => /@/.test(x));
    es.forEach((x) => String(x).split(/\s*:::\s*|[\s,;]+/).forEach((y) => put(y, nm)));
  }
  return out;
}

// Мои рассылки: кто присылает, сколько, отписаться или заблокировать
async function subsPage() {
  if (PREVIEW) return toast(NOPV, true);
  const sk = skPage(SK.card(6), "Мои рассылки");
  let L;
  try { L = (await call("mysubs")).list || []; } catch (x) { sk.close(true); return fail(x); }
  if (sk.gone()) return;
  sk.close(true);
  const row = (s, i) => '<div class="li sbs" style="cursor:default">' + avatar(s.n || s.e, s.e) + '<div class="t"><div class="a">' + e(s.n || s.e) + '</div><div class="muted">' + (s.n ? e(s.e) + " · " : "") + s.c + " " + plural(s.c, "письмо", "письма", "писем") + " · последнее " + ago(isoTs(s.ts)) + (s.b ? " · заблокирован" : "") + "</div>" +
    '<div class="btns" style="margin-top:6px">' + (s.u ? '<button class="sec" data-su="' + i + '">' + ic("x") + "Отписаться</button>" : "") +
    (s.b ? '<button class="sec" data-sub="' + i + '">' + ic("check") + "Разблокировать</button>" : '<button class="sec" data-sb="' + i + '">' + ic("ban") + "В «Спам»</button>") + "</div></div></div>";
  const pg = page('<div class="card"><h2>' + ic("news") + " Рассылки: " + L.length + '</h2><div class="muted" style="margin:-4px 0 8px">Отправители писем с кнопкой отписки — по последним 400 письмам. Заблокированные сразу попадают в «Спам».</div><div class="list" id="sbl">' +
    (L.length ? L.map(row).join("") : empty("news", "Рассылок не найдено", "Здесь появятся магазины, сервисы и новостные письма, от которых можно отписаться.")) + "</div></div>", "Мои рассылки");
  const draw = () => { pg.querySelector("#sbl").innerHTML = L.map(row).join(""); bind(); };
  const bind = () => {
    pg.querySelectorAll("[data-su]").forEach((b) => (b.onclick = () => unsubGo(L[+b.dataset.su].u)));
    pg.querySelectorAll("[data-sb]").forEach((b) => (b.onclick = () => { const s = L[+b.dataset.sb]; blockSender(s.e, () => { s.b = true; draw(); }); }));
    pg.querySelectorAll("[data-sub]").forEach((b) => (b.onclick = async () => {
      const s = L[+b.dataset.sub];
      try {
        const rl = ((await call("myrules")).rules || []).filter((r) => r.act === "block" && s.e.indexOf(r.v) >= 0);
        for (const r of rl) await call("myrule", { op: "del", id: r.id });
        s.b = false; draw(); toast("Блокировка снята");
      } catch (x) { fail(x); }
    }));
  };
  bind();
}

// Почта по папкам, по 25 писем; fid — с какой папки начать (по умолчанию «Входящие»)
async function mailsPage(fid, acc, f0) {
  if (PREVIEW) return toast(NOPV, true);
  const W3 = wide(), TOUCH = "ontouchstart" in window;
  markTab("mail");
  // Без явного ящика — выбранный в переключателе («Мой ящик», шапка)
  await accReady();
  if (acc === undefined) acc = MYACC;
  const sh0 = SHBOX;
  SHBOX = acc || "";
  // Поиск: «/» — к полю; под ним фильтры (непрочитанные, с вложениями, от кого, период, во всех папках)
  const srch = '<div class="msrch">' + ic("search") + '<input id="msq" type="search" placeholder="Поиск" aria-label="Поиск: тема, текст, адрес" maxlength="100" enterkeyhint="search">' + (W3 && !TOUCH ? '<kbd title="Нажмите «/», чтобы искать">/</kbd>' : "") + '</div><div class="mflt" id="mflt" hidden></div>';
  const m = W3
    ? page('<div class="m3' + (PREF.mlay === "nop" ? " nop" : PREF.mlay === "cmp" ? " cmp" : "") + '"><div class="m3f"><button class="big" id="mnew">' + ic("pen") + "Написать</button>" + srch + '<div class="seg" id="fseg">' + SK.chips(8) + '</div></div><div class="card m3l" id="mlist">' + SK.mlist(8) + '</div><i class="m3s" role="separator" aria-orientation="vertical" tabindex="0" title="Потяните, чтобы изменить ширину; двойное нажатие — как было"></i><div class="m3r" id="mread">' + mEmpty() + "</div></div>", "Почта")
    : page('<div class="seg" id="fseg" hidden></div><nav class="mfs" id="mfs" aria-label="Папки"></nav><div class="msq0" id="msw" hidden>' + srch + '</div>' + mtBar() + '<div class="card" id="mlist">' + SK.mlist(6) + '</div><button class="mfab" id="mnew" aria-label="Написать письмо">' + ic("pen") + "<span>Написать</span></button>", "Почта");
  if (W3) { m.classList.add("full"); document.body.classList.remove("split"); if (sget(LS, "jsm_m3fc") === "1") m.querySelector(".m3").classList.add("fc"); sbMail(m); }
  else m.classList.add("mlp");
  const acc0 = SHBOX, oc0 = m.onclose;
  m.onclose = () => { if (SHBOX === acc0) SHBOX = sh0; if (SBMP === m) sbMail(null); if (oc0) oc0(); };
  let SHL = [], SHC = {};
  accBar(m, acc0, (L, c) => { SHL = L; SHC = c; });
  m.querySelector("#mnew").onclick = () => compose({ acc: acc0 });
  // Телефон: листаем вниз — «Написать» сжимается до кружка и не закрывает письма, вверх — снова с подписью
  if (!W3) { let y0 = 0; m.addEventListener("scroll", () => { const y = m.scrollTop, end = y + m.clientHeight > m.scrollHeight - 40; if (Math.abs(y - y0) < 8 && !end) return; m.querySelector("#mnew").classList.toggle("mini", y > 24 && (y > y0 || end)); y0 = y; }, { passive: true }); }
  // Запланированные письма — строкой среди папок (компьютер), значком в ряду папок и в их списке (телефон)
  let SCHN = 0;
  const schedDraw = (n) => { if (n === SCHN) return; SCHN = n; if (FL.length) chips(); };
  const schedBtn = () => call0("mysched").then((r) => { const n = (r.list || []).length; BC.put("schn", null, { n }); schedDraw(n); }).catch(() => null);
  const box = m.querySelector("#mlist"), seg = m.querySelector("#fseg"), rd = m.querySelector("#mread"), m3 = m.querySelector(".m3");
  // Телефон: папки — списком под названием папки в шапке, поиск — за значком
  const hdb = m.querySelector(".pghd b");
  let mft = null;
  if (!W3) {
    hdb.outerHTML = '<button class="mft" id="mft" aria-haspopup="dialog">' + (acc0 ? '<small class="mfa">' + e(acc0) + "</small>" : "") + '<span class="mfn">Почта</span>' + ic("chev", "dn") + '</button><span class="pgsp"></span><button class="ib mfsr" id="mfsr" aria-label="Поиск" title="Поиск">' + ic("search") + "</button>";
    mft = m.querySelector("#mft");
    mft.onclick = () => { hap("s"); fsheet(); };
    m.querySelector("#mfsr").onclick = () => { const w = m.querySelector("#msw"); w.hidden = !w.hidden; if (!w.hidden) qi.focus(); else if (qi.value || fAct()) { qi.value = ""; Q = ""; for (const k in F) F[k] = k === "d" ? 0 : k === "fr" ? "" : false; fdraw(); open(cur); } };
  }
  let ALL = [], FL = [], FP = {}, showHid = false, cur = fid || "", pos = 0, total = 0, gen = 0, st = { g: "" }, Q = "", qt = 0, busy = false, IO = null;
  const F = { u: false, a: false, fr: "", d: 0, all: false };
  const fAct = () => !!(F.u || F.a || F.fr || F.d || F.all || F.td);
  // Вкладки над «Входящими»: все, рассылки (n), непрочитанные (u)
  let TF = f0 && f0.u ? "u" : "", TC = null;
  if (f0 && f0.td) F.td = true;
  const inb = () => frole(fo()) === "inbox";
  const qf = () => (fAct() || (TF && inb()) ? { f: Object.assign({}, F, TF && inb() ? { [TF]: true } : {}) } : {});
  const mtabs = () => {
    const old = box.querySelector(".mtabs");
    if (!inb() || Q) { if (old) old.remove(); return; }
    const un = (ALL.find((x) => x.role === "inbox") || {}).unread || 0, nl = TC === null ? 0 : Math.max(0, un - TC);
    const d = document.createElement("div"); d.className = "mtabs"; d.setAttribute("role", "tablist");
    d.innerHTML = [["", "Все", W3 ? 0 : TF ? fo().total || 0 : total], ["n", "Рассылки", nl], ["u", "Непрочитанные", un]].map((x) => '<button role="tab" data-tf="' + x[0] + '" aria-selected="' + (TF === x[0]) + '" class="' + (TF === x[0] ? "on" : "") + '">' + x[1] + (x[2] ? "<i>" + (x[2] > 99 ? "99+" : x[2]) + "</i>" : "") + "</button>").join("");
    // Числа не изменились — вкладки не трогаем
    if (old && old.innerHTML === d.innerHTML) return;
    const sl = old ? old.scrollLeft : 0; if (old) old.replaceWith(d); else box.querySelector("h2").insertAdjacentElement("afterend", d);
    if (sl) d.scrollLeft = sl;
    d.querySelectorAll("[data-tf]").forEach((b) => (b.onclick = () => { if (TF === b.dataset.tf) return; TF = b.dataset.tf; SEL.clear(); hap("s"); open(cur); }));
  };
  // Сколько непрочитанных от людей — из сводки ящика (у общих ящиков её нет — вкладки без чисел)
  const ax = acc0 ? { acc: acc0 } : undefined;
  const tcLoad = () => (MORE = call0("my_more", ax).then((x) => { BC.put("my_more", ax, x); if (x && x.ppl !== null && x.ppl !== undefined) { TC = x.ppl; if (m.isConnected && box.querySelector("h2")) mtabs(); } return x; }).catch(() => null));
  let MORE = null;
  const mr0 = BC.of("my_more", ax);
  if (mr0 && mr0.ppl !== null && mr0.ppl !== undefined) TC = mr0.ppl;
  const SEL = new Set();
  // SELM — режим выбора по кнопке «Выбрать»: ещё ничего не отмечено, но нажатие на письмо уже отмечает его
  let lastPick = null, SELM = false;
  const withFl = (l) => { const i = l.findIndex((x) => x.role === "inbox"); if (i >= 0) l.splice(i + 1, 0, { id: "@flagged", name: "Отмеченные", role: "flagged", total: 0, unread: 0, parent: "" }); return l; };
  const loadFL = async (quiet) => {
    const r = quiet ? await call0("myfolders") : await call("myfolders");
    if (quiet) BC.put("myfolders", ax, r);
    ALL = withFl(r.folders.slice()); FP = r.fp || {};
    FL = folderTree(ALL, FP, showHid);
  };
  // Папки с прошлого раза — сразу, свежие счётчики следом (без ожидания сервера)
  const bcF = BC.of("myfolders", ax);
  let swrF = false;
  if (bcF && bcF.folders && !PREVIEW) { ALL = withFl(bcF.folders.slice()); FP = bcF.fp || {}; FL = folderTree(ALL, FP, showHid); swrF = true; }
  else try { await loadFL(); } catch (x) { FL = []; }
  if (!cur) cur = (FL.find((x) => x.role === "inbox") || {}).id || "";
  const fo = () => ALL.find((x) => x.id === cur) || { role: "inbox", name: "Inbox" };
  const isTo = () => ["sent", "drafts"].includes(frole(fo()));
  // ---- Выбор нескольких писем: панель действий
  const bar = document.createElement("div"); bar.className = "selb"; bar.hidden = true;
  (W3 ? box : m.querySelector(".pgc") || m).appendChild(bar);
  const rowOf = (id) => box.querySelector('.ml[data-mid="' + (window.CSS && CSS.escape ? CSS.escape(id) : id) + '"]');
  const selUpd = () => {
    box.classList.toggle("selm", SELM || SEL.size > 0); box.classList.toggle("selc", SELM);
    box.querySelectorAll(".ml[data-mid]").forEach((r) => r.classList.toggle("pick", SEL.has(r.dataset.mid)));
    bar.hidden = !SEL.size && !SELM;
    if (bar.hidden) return;
    const role = frole(fo()), bin = role === "trash" || role === "junk", ds = role === "drafts" || role === "sent", narrow = !wide() && window.innerWidth < 520;
    const b = (op, icn, t, cls) => '<button class="' + (cls || "") + '" data-bk="' + op + '" title="' + t + '" aria-label="' + t + '">' + ic(icn) + "<span>" + t + "</span></button>";
    bar.innerHTML = '<div class="selh"><button class="ib" data-bk="x" title="Снять выбор" aria-label="Снять выбор">' + ic("x") + "</button>" + (SEL.size ? "<b>" + SEL.size + "</b> " + plural(SEL.size, "выбрано", "выбрано", "выбрано") : "Нажмите на письма") +
      '<button class="lnk" data-bk="all">Все</button></div><div class="selo">' +
      (bin ? b(role === "junk" ? "notspam" : "restore", "in", role === "junk" ? "Не спам" : "Вернуть") :
        b("read", "check", "Прочитано") + (narrow ? "" : b("unread", "mail", "Непрочитано")) + b("flag", "star", "Важное") + (narrow || ds ? "" : b("snooze", "clock", "Напомнить")) + b("move", "folder", "В папку") + (narrow || ds ? "" : b("spam", "spam", "Спам"))) +
      b("del", "trash", bin ? "Насовсем" : "Удалить", "dng") + (narrow && !bin ? b("more", "more", "Ещё") : "") + "</div>";
    bar.classList.toggle("binb", bin);
    bar.querySelectorAll(".selo button").forEach((x) => (x.disabled = !SEL.size));
    bar.querySelectorAll("[data-bk]").forEach((x) => (x.onclick = () => {
      if (x.dataset.bk !== "more") return selAct(x.dataset.bk);
      // Узкий экран: редкие действия — в «Ещё», чтобы панель не обрезалась справа
      const R = [["unread", "mail", "Непрочитано"]].concat(ds ? [] : [["snooze", "clock", "Напомнить"], ["spam", "spam", "В спам"]]);
      const m = sheet("<h3>" + SEL.size + " " + plural(SEL.size, "письмо", "письма", "писем") + '</h3><div class="mmenu">' + R.map((y) => '<button data-sm="' + y[0] + '">' + ic(y[1]) + y[2] + "</button>").join("") + "</div>");
      m.querySelectorAll("[data-sm]").forEach((y) => (y.onclick = () => { m.close(); selAct(y.dataset.sm); }));
    }));
  };
  const selClear = () => { SELM = false; SEL.clear(); lastPick = null; selUpd(); };
  const pick = (r, ev) => {
    const id = r.dataset.mid; hap("s");
    if (ev && ev.shiftKey && lastPick) {
      const rows = [...box.querySelectorAll(".ml[data-mid]")], a = rows.findIndex((x) => x.dataset.mid === lastPick), z = rows.indexOf(r);
      if (a >= 0 && z >= 0) rows.slice(Math.min(a, z), Math.max(a, z) + 1).forEach((x) => SEL.add(x.dataset.mid));
    } else if (SEL.has(id)) SEL.delete(id); else SEL.add(id);
    lastPick = id; selUpd();
  };
  const rowFlag = (r, on) => { const ms = r.querySelector(".ms"), f = ms && ms.querySelector(".mfl"); if (on && ms && !f) ms.insertAdjacentHTML("afterbegin", '<span class="mfl" title="Важное">' + ic("star") + "</span>"); if (!on && f) f.remove(); };
  // Действие над письмами (выбранными или перетащенными)
  const bulk = async (op, to, ids) => {
    ids = ids || [...SEL];
    if (!ids.length) return;
    const role = frole(fo()), bin = role === "trash" || role === "junk", n = ids.length;
    if (op === "del" && bin) {
      const l = ids.slice(0, 4).map(rowOf).filter(Boolean).map(rowInfo);
      if (!(await dangerAsk({ title: "Удалить навсегда " + n + " " + plural(n, "письмо", "письма", "писем") + "?", text: "Вернуть их не получится.", list: l, more: n - l.length, hold: n > 50 }))) return;
    }
    try {
      const r = await call("mybulk", { ids: ids, op: op, to: to || "" });
      hap("s");
      const back = r.gone && cur !== "@flagged" && !Q && !(op === "del" && bin) && to !== cur ? async () => { await call("mybulk", { ids: ids, op: "move", to: cur }); open(cur); } : null;
      toast(r.message, false, back);
      ids.forEach((id) => {
        const row = rowOf(id); if (!row) return;
        if (r.gone) { rowOut(row); total--; pos--; if (rd && rd.dataset.mid === id && rd.close) rd.close(); }
        else if (op === "read") row.classList.remove("new"); else if (op === "unread") row.classList.add("new");
        else if (op === "flag" || op === "unflag") rowFlag(row, op === "flag");
      });
      if (r.gone) setTimeout(head, 340);
      ids.forEach((id) => SEL.delete(id)); if (!SEL.size) SELM = false; selUpd();
      counts();
    } catch (x) { fail(x); }
  };
  const selAct = async (op) => {
    if (op === "x") return selClear();
    if (op === "all") { box.querySelectorAll(".ml[data-mid]").forEach((r) => SEL.add(r.dataset.mid)); return selUpd(); }
    const ids = [...SEL];
    if (op === "snooze") return snoozeAsk(ids, () => { ids.forEach((id) => { const r = rowOf(id); if (r) { rowOut(r); total--; pos--; } }); selClear(); setTimeout(head, 340); counts(); });
    if (op === "move") return moveSheet(null, () => null, (to) => bulk("move", to, ids));
    bulk(op, "", ids);
  };
  m.addEventListener("keydown", (ev) => { if (ev.key === "Escape" && (SELM || SEL.size)) { ev.stopPropagation(); selClear(); } });
  // Компьютер: рамка — потянуть мышью от кружка письма или с пустого места списка, выбираются письма под рамкой
  if (W3 && !TOUCH) box.addEventListener("mousedown", (ev) => {
    if (ev.button !== 0 || ev.shiftKey || PREVIEW) return;
    const t = ev.target, row = t.closest(".ml[data-mid]");
    if (row ? !t.closest(".avw") : t.closest("button,a,input,textarea,select,h2,.selb,.fempty,.empty")) return;
    ev.preventDefault();
    const pos0 = (cx, cy) => { const b = box.getBoundingClientRect(); return [cx - b.left + box.scrollLeft, cy - b.top + box.scrollTop]; };
    const [x0, y0] = pos0(ev.clientX, ev.clientY), base = new Set(SEL);
    let cx = ev.clientX, cy = ev.clientY, lz = null, on = false, raf = 0, auto = 0;
    const upd = () => {
      raf = 0;
      const [x1, y1] = pos0(cx, cy), top = Math.min(y0, y1), bot = Math.max(y0, y1);
      if (!lz) { lz = document.createElement("div"); lz.className = "lasso"; box.appendChild(lz); }
      Object.assign(lz.style, { left: Math.min(x0, x1) + "px", top: top + "px", width: Math.abs(x1 - x0) + "px", height: bot - top + "px" });
      const b = box.getBoundingClientRect();
      SEL.clear(); base.forEach((id) => SEL.add(id));
      box.querySelectorAll(".ml[data-mid]").forEach((r) => { const rr = r.getBoundingClientRect(), a = rr.top - b.top + box.scrollTop, z = a + rr.height; if (z > top && a < bot) SEL.add(r.dataset.mid); });
      selUpd();
    };
    const mv = (e2) => {
      cx = e2.clientX; cy = e2.clientY;
      if (!on && Math.abs(cy - ev.clientY) + Math.abs(cx - ev.clientX) < 6) return;
      on = true; if (!raf) raf = requestAnimationFrame(upd);
    };
    // У края списка — прокрутка, рамка тянется дальше
    auto = setInterval(() => {
      if (!on) return;
      const b = box.getBoundingClientRect(), d = cy < b.top + 30 ? -14 : cy > b.bottom - 30 ? 14 : 0;
      if (d) { box.scrollTop += d; if (!raf) raf = requestAnimationFrame(upd); }
    }, 30);
    const up = () => {
      document.removeEventListener("mousemove", mv); document.removeEventListener("mouseup", up); clearInterval(auto);
      if (raf) { cancelAnimationFrame(raf); upd(); }
      if (lz) lz.remove();
      if (!on) return;
      lastPick = null; hap("s");
      // Отпустили над кружком — клик не должен снять только что выбранное
      const eat = (e3) => { e3.stopPropagation(); e3.preventDefault(); };
      document.addEventListener("click", eat, { capture: true, once: true });
      setTimeout(() => document.removeEventListener("click", eat, { capture: true }), 0);
    };
    document.addEventListener("mousemove", mv); document.addEventListener("mouseup", up);
  });
  // Строки уходят по очереди — перед очисткой открытой папки
  const rowsOut = () => new Promise((ok) => {
    const rs = [...box.querySelectorAll(".ml[data-mid]")].slice(0, 24);
    if (!rs.length) return ok();
    rs.forEach((r, i) => { r.style.transitionDelay = i * 35 + "ms"; r.classList.add("fly"); });
    setTimeout(ok, rs.length * 35 + 380);
  });
  const MONG = ["января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа", "сентября", "октября", "ноября", "декабря"];
  const dLong = (t) => { const d = new Date(t); return isNaN(d) ? "" : d.getDate() + " " + MONG[d.getMonth()] + (d.getFullYear() !== new Date().getFullYear() ? " " + d.getFullYear() : ""); };
  const szT = (x) => (x.est ? "≈ " : "") + fmtB(x.size);
  const fInfo = (f) => (f.id === "@flagged" ? Promise.resolve(null) : call("myfolder", { op: "info", id: f.id }).catch(() => null));
  const binOf = (r) => r === "trash" || r === "junk";
  const npl = (n) => n + " " + plural(n, "письмо", "письма", "писем");
  // Очистить папку: «Корзина» и «Спам» — насовсем; остальные — в «Корзину» с «Вернуть»
  const clearGo = async (f, pI) => {
    const role = frole(f), bin = binOf(role), n = f.id === cur ? total : f.total || 0;
    pI = pI || fInfo(f);
    const ok = await dangerAsk({
      title: bin ? "Удалить навсегда " + npl(n) + "?" : "Переложить " + npl(n) + " в «Корзину»?",
      text: bin ? "Папка «" + fnm(f) + "». Вернуть их не получится." : "Папка «" + fnm(f) + "». Сразу после — кнопка «Вернуть», потом — из «Корзины».",
      soft: !bin, ico: bin ? "trash" : "pkg", ok: bin ? "Удалить навсегда" : "В «Корзину»", hold: bin && n > 50,
      load: pI.then((x) => x && { list: x.list, more: x.n - x.list.length, info: (bin ? "Освободится " : "Это ") + szT(x) + (x.old ? " · самое старое — " + dLong(x.old) : ""), hold: bin && x.n > 50 }),
    });
    if (!ok) return;
    if (f.id === cur) await rowsOut();
    try {
      const r = await call("myfolder", { op: "clear", id: f.id }), x = await pI;
      if (bin) doneFx(fnm(f) + " — пусто", x && x.size ? "Освобождено " + szT(x) : r.message);
      else toast(r.message, false, r.back ? async () => { const z = await call("myfolder", { op: "back", id: f.id, ids: r.back }); if (f.id === cur) open(cur); counts(); return z.message; } : null, { t: "Вернуть", ms: 10000 });
    } catch (x) { fail(x); }
    if (f.id === cur) open(cur); counts();
  };
  // «Корзина» и «Спам» разом
  const clearBoth = async (fs) => {
    const ps = fs.map(fInfo), n = fs.reduce((s, x) => s + (x.id === cur ? total : x.total || 0), 0);
    const ok = await dangerAsk({
      title: "Очистить «Корзину» и «Спам»?", text: npl(n) + " удалятся навсегда. Вернуть их не получится.", hold: n > 50,
      load: Promise.all(ps).then((xs) => { xs = xs.filter(Boolean); const l = [].concat(...xs.map((x) => x.list)).sort((a2, b2) => (a2.ts < b2.ts ? 1 : -1)).slice(0, 4), sz = xs.reduce((s, x) => s + x.size, 0);
        return { list: l, more: n - l.length, info: "Освободится " + (xs.some((x) => x.est) ? "≈ " : "") + fmtB(sz) }; }),
    });
    if (!ok) return;
    if (fs.some((x) => x.id === cur)) await rowsOut();
    try {
      for (const x of fs) await call("myfolder", { op: "clear", id: x.id });
      const xs = (await Promise.all(ps)).filter(Boolean), sz = xs.reduce((s, x) => s + x.size, 0);
      doneFx("«Корзина» и «Спам» пусты", sz ? "Освобождено " + (xs.some((x) => x.est) ? "≈ " : "") + fmtB(sz) : "");
    } catch (x) { fail(x); }
    open(cur); counts();
  };
  // Автоочистка «Корзины» и «Спама»
  const autoSheet = (days, after) => {
    const V = [[0, "Выключено", "письма лежат, пока вы их не удалите"], [7, "Старше 7 дней", ""], [14, "Старше 14 дней", ""], [30, "Старше 30 дней", "обычно этого хватает, чтобы передумать"], [60, "Старше 60 дней", ""], [90, "Старше 90 дней", ""]];
    const s = sheet("<h3>" + ic("clock") + ' Очищать автоматически</h3><p class="muted">Каждую ночь из «Корзины» и «Спама» удаляются письма старше выбранного срока. Остальные папки не трогаются.</p><div class="mmenu fmn">' +
      V.map((v) => '<button data-ad="' + v[0] + '" class="' + (v[0] === days ? "on" : "") + '"><span class="t"><b>' + v[1] + "</b>" + (v[2] ? "<small>" + v[2] + "</small>" : "") + "</span>" + (v[0] === days ? ic("check") : "") + "</button>").join("") + "</div>");
    s.querySelectorAll("[data-ad]").forEach((b) => (b.onclick = async () => {
      s.close();
      try { const r = await call("myfolder", { op: "auto", days: Number(b.dataset.ad) }); hap("s"); toast(r.message); if (after) after(r.auto); } catch (x) { fail(x); }
    }));
  };
  // ---- Папки: меню (правая кнопка, долгое нажатие, «⋯» в заголовке)
  const kidsOf = (id) => ALL.filter((x) => x.parent === id);
  const fmenu = (f) => {
    const role = frole(f), own = ownFolder(f), n = f.id === cur ? total : f.total || 0, bin = binOf(role);
    const other = bin ? ALL.find((x) => frole(x) === (role === "trash" ? "junk" : "trash")) : null, on = other ? (other.id === cur ? total : other.total || 0) : 0;
    // Обычные действия — с подписью, что будет; удаление — отдельным красным блоком внизу
    const it = [], dz = [];
    if (f.unread || f.id === "@flagged") it.push(["read", "check", "Прочитать все", f.unread ? "снять «новое» у " + npl(f.unread) : "снять «новое» у важных"]);
    if (own) it.push(["ren", "pen", "Переименовать", "письма останутся на месте"], ["sub", "plus", "Подпапка", "новая папка внутри «" + fnm(f) + "»"]);
    if (f.id !== "@flagged") it.push(["sty", "sliders", "Цвет и значок", "как папка выглядит в списке"]);
    if (bin) it.push(["auto", "clock", "Очищать автоматически", "<span id=\"fmau\">…</span>"]);
    if (own) {
      const sib = FL.filter((x) => ownFolder(x) && (x.parent || "") === (f.parent || "") && !x.hid);
      const i = sib.findIndex((x) => x.id === f.id);
      if (i > 0) it.push(["up", "up", "Выше", "порядок в списке папок"]);
      if (i >= 0 && i < sib.length - 1) it.push(["down", "down", "Ниже", "порядок в списке папок"]);
      it.push(["rule", "sliders", "Правило: письма сюда", "складывать сюда письма от нужных отправителей"], [f.hid ? "show" : "hide", "eye", f.hid ? "Показывать в списке" : "Скрыть из списка", f.hid ? "вернуть папку в список" : "папка останется, вернуть можно внизу списка"]);
    }
    if (f.id !== "@flagged" && role !== "drafts" && n) dz.push(["clear", "trash", bin ? "Очистить насовсем" : "Очистить — всё в «Корзину»", npl(n) + '<span class="fmsz"></span>' + (bin ? " — восстановить нельзя" : " — вернуть можно из «Корзины»")]);
    if (bin && n && on) dz.push(["both", "trash", "Очистить «Корзину» и «Спам»", npl(n + on) + " всего — восстановить нельзя"]);
    if (own) dz.push(["del", "trash", "Удалить папку", n ? npl(n) + " перейдут в «Корзину»" : "папка пустая"]);
    if (!it.length && !dz.length) return;
    const col = fColor(f, FP) || { inbox: "#3b82f6", sent: "#10b981", drafts: "#94a3b8", trash: "#ef4444", junk: "#f59e0b", archive: "#8b5cf6" }[role] || "var(--acc)";
    const btn = (x, dng) => '<button class="' + (dng ? "dng" : "") + '" data-fo="' + x[0] + '">' + ic(x[1]) + '<span class="t"><b>' + x[2] + "</b><small>" + x[3] + "</small></span></button>";
    const s = sheet('<div class="fmh" style="--fc:' + col + '"><span class="fmi">' + ic(fIcon(f, FP)) + '</span><div class="t"><b>' + e(fnm(f)) + "</b><small>" + npl(n) + (f.unread ? " · непрочитанных " + f.unread : "") + '</small><small class="fmx"><span class="sk" style="display:inline-block;width:140px;height:11px"></span></small></div></div>' +
      (it.length ? '<div class="mmenu fmn">' + it.map((x) => btn(x)).join("") + "</div>" : "") +
      (dz.length ? '<div class="fmd"><div class="fmdh">' + ic("trash") + " Удаление</div>" + '<div class="mmenu fmn">' + dz.map((x) => btn(x, 1)).join("") + "</div></div>" : ""));
    const pI = fInfo(f);
    let AUTO = 0;
    const auT = (d) => (d ? "письма старше " + d + " дн. удаляются ночью" : "выключено");
    pI.then((x) => {
      const el = s.querySelector(".fmx"); if (!el) return;
      if (!x) { el.textContent = ""; return; }
      el.textContent = [x.n ? szT(x) : "", x.old ? "самое старое — " + dLong(x.old) : "", x.kids ? "подпапок " + x.kids : ""].filter(Boolean).join(" · ");
      const z = s.querySelector(".fmsz"); if (z && x.size) z.textContent = ", " + szT(x);
      AUTO = x.auto || 0; const au = s.querySelector("#fmau"); if (au) au.textContent = auT(AUTO);
    });
    s.querySelectorAll("[data-fo]").forEach((b) => (b.onclick = async () => {
      const op = b.dataset.fo;
      if (op === "ren") { s.close(); return folderName("Переименовать папку", f.name, async (v) => { const r = await call("myfolder", { op: "ren", id: f.id, name: v }); toast(r.message); m.refresh(); }); }
      if (op === "sub") { s.close(); return folderName("Подпапка в «" + fnm(f) + "»", "", async (v) => { const r = await call("myfolder", { op: "add", name: v, parent: f.id }); toast(r.message); m.refresh(); }); }
      if (op === "sty") { s.close(); return fstyleSheet(f, FP, (fp) => { FP = fp; FL = folderTree(ALL, FP, showHid); chips(); head(); }); }
      if (op === "rule") { s.close(); return rulesSheet(null, { act: "move", to: f.id }); }
      if (op === "auto") { s.close(); return autoSheet(AUTO, autoSet); }
      if (op === "clear") { s.close(); return clearGo(f, pI); }
      if (op === "both") { s.close(); return clearBoth([f, other]); }
      s.close();
      try {
        if (op === "read") {
          const r = await call("myfolder", { op: op, id: f.id }); hap("s"); toast(r.message);
          if (f.id === cur) open(cur); counts(); return;
        }
        if (op === "up" || op === "down") {
          const own2 = folderTree(ALL, FP, true).filter(ownFolder).map((x) => x.id);
          const sib = FL.filter((x) => ownFolder(x) && (x.parent || "") === (f.parent || "") && !x.hid).map((x) => x.id);
          const j = sib.indexOf(f.id), k = op === "up" ? j - 1 : j + 1, a = own2.indexOf(sib[j]), z = own2.indexOf(sib[k]);
          [own2[a], own2[z]] = [own2[z], own2[a]];
          const r = await call("myfpref", { op: "order", o: own2 }); FP = r.fp; FL = folderTree(ALL, FP, showHid); chips(); hap("s"); return;
        }
        if (op === "hide" || op === "show") {
          const r = await call("myfpref", { op: "hide", id: f.id, on: op === "hide" }); FP = r.fp; FL = folderTree(ALL, FP, showHid); chips(); hap("s");
          toast(op === "hide" ? "Папка скрыта — «Скрытые» внизу списка" : "Папка снова в списке"); return;
        }
        if (op === "del") {
          if (kidsOf(f.id).length) return toast("Сначала удалите подпапки «" + fnm(f) + "»", true);
          if (!(await dangerAsk({ title: "Удалить папку «" + fnm(f) + "»?", ico: "folder", ok: "Удалить папку",
            text: n ? npl(n) + " перейдут в «Корзину» — оттуда их можно вернуть." : "Папка пустая — письма не затронуты.",
            load: n ? pI.then((x) => x && { list: x.list, more: x.n - x.list.length, info: szT(x) + (x.old ? " · самое старое — " + dLong(x.old) : "") }) : null }))) return;
          if (f.id === cur) await rowsOut();
          const r = await call("myfolder", { op: "del", id: f.id }); doneFx("Папка удалена", n ? npl(n) + " — в «Корзине»" : r.message);
          if (cur === f.id) cur = (ALL.find((x) => x.role === "inbox") || {}).id || "";
          m.refresh();
        }
      } catch (x) { fail(x); }
    }));
  };
  // «Корзина» и «Спам»: строка о том, когда письма удаляются сами (срок общий для обеих папок)
  let BINA = null, binaQ = false;
  const autoSet = (d) => { BINA = d || 0; binLine(); };
  const binLine = () => {
    const f = fo(), h2 = box.querySelector("h2"), old = box.querySelector(".binau");
    if (!h2 || !binOf(frole(f)) || Q || fAct() || !total) { if (old) old.remove(); return; }
    const el = old || document.createElement("div"); el.className = "binau";
    if (!old) h2.after(el);
    if (BINA === null) {
      el.innerHTML = '<span class="sk"></span>';
      if (!binaQ) { binaQ = true; call0("myfolder", { op: "info", id: f.id }).then((x) => autoSet(x && x.auto)).catch(() => { const x = box.querySelector(".binau"); if (x) x.remove(); }).finally(() => { binaQ = false; }); }
      return;
    }
    el.innerHTML = ic("clock") + "<span>" + (BINA ? "Старше " + BINA + " " + plural(BINA, "дня", "дней", "дней") + " удаляются сами" : "Письма лежат, пока вы их не удалите") + '</span><button type="button" class="lnk">' + (BINA ? "Изменить" : "Удалять старые") + "</button>";
    el.querySelector("button").onclick = () => { hap("s"); autoSheet(BINA, autoSet); };
  };
  const head = (wait) => {
    m.classList.toggle("binp", binOf(frole(fo())));
    const f = fo(), h2 = box.querySelector("h2"); if (!h2) return;
    if (!wait) binLine();
    // Писем ещё нет: имя папки и число из списка папок, при поиске и на вкладках числа пока не знаем
    if (wait && (Q || fAct())) { h2.innerHTML = "Ищем…"; return; }
    if (wait) total = f.total || 0;
    if (Q || fAct()) { h2.innerHTML = "Найдено " + (F.all ? "во всех папках" : "в «" + e(fnm(f)) + "»") + ": " + total; return; }
    // Телефон: имя папки уже в шапке — здесь только число писем
    h2.innerHTML = (W3 ? e(fnm(f)) + ": " + total : '<span class="mlcnt">' + total + " " + plural(total, "письмо", "письма", "писем") + "</span>") + (binOf(frole(f)) && total ? '<span class="bina"><button type="button" class="sec" data-bin="sel">' + ic("check") + 'Выбрать</button><button type="button" class="sec dng" data-bin="clr">' + ic("trash") + "Очистить</button></span>" : "") +
      '<button class="fopt" aria-label="Папка" title="Действия с папкой">' + ic("more") + "</button>" +
      (W3 ? '<button class="fopt flay" aria-label="Вид" title="Вид списка и письма">' + ic("cols") + "</button>" : "");
    h2.querySelector(".fopt:not(.flay)").onclick = () => fmenu(f);
    const bs = h2.querySelector("[data-bin=sel]"); if (bs) { bs.onclick = () => { hap("s"); if (SELM) return selClear(); SELM = true; selUpd(); }; h2.querySelector("[data-bin=clr]").onclick = () => { hap("s"); clearGo(f); }; }
    const lb = h2.querySelector(".flay"); if (lb) lb.onclick = laySheet;
  };
  // Первая страница списка с прошлого раза: показываем сразу, свежая следом заменяет её, только если что-то изменилось
  const a0 = () => Object.assign({}, ax, { pos: 0, box: cur });
  const more = async () => {
    if (busy) return;
    busy = true;
    const g = gen, f = fo();
    try {
      const r = await call("mymails", Object.assign({ pos: pos, box: cur }, Q ? { q: Q } : {}, qf()));
      if (g !== gen) return;
      put(r, f);
    } finally { if (g === gen) busy = false; }
  };
  // Дальше — сами, когда список докрутили до конца
  const arm = () => {
    const mb = box.querySelector("#mm"); if (!mb || !window.IntersectionObserver) return;
    if (IO) IO.disconnect();
    IO = new IntersectionObserver((es) => { if (es.some((x) => x.isIntersecting)) { IO.disconnect(); more().catch(() => null); } }, { rootMargin: "400px" }); IO.observe(mb);
  };
  // Строки писем встают на место за один кадр; hold — дальше пока не догружать
  const put = (r, f, hold) => {
      total = r.total;
      if (!pos) { box.innerHTML = "<h2></h2>"; box.appendChild(bar); head(); mtabs(); }
      const old = box.querySelector("#mm"); if (old) old.remove();
      if (!r.list.length && !pos && (Q || fAct() || (TF && inb()))) box.insertAdjacentHTML("beforeend", (TF && inb() && !Q && !fAct() ? empty("check", TF === "u" ? "Всё прочитано" : "Рассылок нет", "Остальные письма — на вкладке «Все».", "", "empty-inbox") : empty("search", "Ничего не найдено", "Попробуйте другое слово или другую папку.", "", "empty-search")));
      else if (!r.list.length && !pos) {
        const rl = frole(f), bn = binOf(rl);
        box.insertAdjacentHTML("beforeend", '<div class="fempty' + (bn ? " clean" : "") + '">' + empty(FICON[rl] || "in", rl === "trash" ? "Корзина пуста" : rl === "junk" ? "Спама нет" : "Здесь пусто",
          rl === "trash" ? "Удалённые письма будут лежать здесь, пока вы их не очистите." : rl === "junk" ? "Подозрительные письма будут попадать сюда, а не во «Входящие»." : "В папке «" + fnm(f) + "» пока нет писем.",
          bn ? '<button class="sec" id="eauto">' + ic("clock") + "Очищать автоматически</button>" : "", bn ? "empty-trash" : "empty-inbox") + "</div>");
        const ea = box.querySelector("#eauto");
        if (ea) ea.onclick = () => call("myfolder", { op: "info", id: f.id }).then((x) => autoSheet((x && x.auto) || 0, autoSet)).catch(fail);
      }
      if (!pos) st = { g: "" };
      box.insertAdjacentHTML("beforeend", mailRows(r.list, isTo(), st, { fn: fName, at: frole(fo()) !== "junk" }));
      attChips(box);
      if (Q) hlRows(box, Q);
      pos += r.list.length;
      if (pos < total && r.list.length) {
        box.insertAdjacentHTML("beforeend", '<div class="btns" id="mm"><button class="sec">Показать ещё</button></div>');
        const mb = box.querySelector("#mm"); mb.querySelector("button").onclick = () => more().catch(fail);
        if (!hold) arm();
      }
      bind();
      selUpd();
  };
  const fresh = (c) => {
    const g = gen, n = mailDirty.n, a = a0();
    call0("mymails", a).then((r) => {
      if (g !== gen || !m.isConnected || cur !== a.box) return;
      // Пока ждали, письма удалили или перенесли — этот ответ уже старый
      if (n !== mailDirty.n) return fresh(null);
      BC.put("mymails", a, r); OFF.put("mymails", a, r);
      const same = c && JSON.stringify(c) === JSON.stringify(r);
      // Письмо открыто или идёт выбор — строки не меняем: новые придут следующей проверкой
      if (!same && (SEL.size || (rd && rd.dataset.mid) || document.querySelector(".modal") || document.querySelectorAll(".page").length > 1 || pos > (r.list || []).length + 5)) { total = r.total; head(); }
      else {
        const y = box.scrollTop, y2 = m.scrollTop;
        if (!same || !box.querySelector("h2")) { pos = 0; put(r, fo()); } else arm();
        box.scrollTop = y; m.scrollTop = y2;
      }
    }).catch((x) => {
      if (g !== gen || !m.isConnected) return;
      if (x.message === "Нет связи с сервером") OFF.get("mymails", a).then((o) => { if (o) OFF.note(o.at); }).catch(() => null);
      else box.innerHTML = errBox(x.message);
    });
  };
  const bind = () => bindMails(box, () => { total--; pos--; head(); }, frole(fo()), {
    fid: cur, reload: () => open(cur), into: rd,
    sel: { active: () => SELM || SEL.size > 0, has: (id) => SEL.has(id), ids: () => [...SEL], toggle: pick },
    drag: W3 && !TOUCH,
  }) || acts();
  // Кнопки при наведении: ответить, прочитано, в архив, удалить
  const acts = () => { if (W3 && !TOUCH && !["trash", "junk", "sent", "drafts"].includes(frole(fo()))) rowActs(box, { folders: ALL }, () => open(cur), () => { total--; pos--; head(); }); };
  let lastK = "";
  const open = (id) => {
    if (rd && id !== cur) { if (rd.dataset.mid && rd.close) rd.close(); else paneHome(rd); }
    if (id !== cur) { SELM = false; SEL.clear(); lastPick = null; TF = ""; }
    const k = JSON.stringify([id, Q, TF, F]), again = k === lastK && !!box.querySelector(".ml[data-mid]");
    lastK = k;
    cur = id; pos = 0; gen++; busy = false;
    if (IO) IO.disconnect();
    seg.querySelectorAll("[data-f]").forEach((b) => b.classList.toggle("on", b.dataset.f === cur));
    phead();
    const c = Q || fAct() || TF ? null : BC.of("mymails", a0());
    if (c && c.list) { put(c, fo(), true); box.scrollTop = 0; fresh(c); return; }
    // Тот же список после действия — прежние строки стоят, пока не придут новые; иначе — заготовка под заголовком и вкладками
    if (!again) { box.innerHTML = "<h2></h2>"; head(true); mtabs(); box.insertAdjacentHTML("beforeend", SK.mlist(8, true)); box.scrollTop = 0; }
    more().catch((x) => { box.innerHTML = errBox(x.message); });
  };
  // Перетаскивание писем на папку (компьютер)
  const dropOp = (x) => { const r = frole(x); return r === "trash" ? ["del", ""] : r === "junk" ? ["spam", ""] : r === "flagged" ? ["flag", ""] : ["drafts", "sent"].includes(r) ? null : frole(fo()) === "junk" && r === "inbox" ? ["notspam", ""] : ["move", x.id]; };
  const chips = () => {
    const nh = ALL.filter((x) => (FP.h || []).includes(x.id)).length;
    // Подпапки сворачиваются стрелкой у родителя (запоминается); свёрнутая ветка — с суммой непрочитанных
    const stack = [];
    const schAt = SCHN ? Math.max(FL.findIndex((x) => x.role === "drafts"), FL.findIndex((x) => x.role === "sent")) : -2;
    const schB = '<button data-sch="1" title="Запланированные">' + ic("cal") + '<span class="fn">Запланированные</span> <span class="cnt">' + SCHN + "</span></button>";
    seg.innerHTML = FL.map((x, i) => {
      const c = fColor(x, FP), d = x.depth || 0, kids = (FL[i + 1] && (FL[i + 1].depth || 0) > d);
      while (stack.length && stack[stack.length - 1].d >= d) stack.pop();
      const hide = stack.some((s) => s.cl);
      const cl = kids && FCLD.includes(x.id);
      if (kids) stack.push({ d, cl });
      let un = x.unread && x.role !== "trash" ? x.unread : 0;
      if (cl) for (let k = i + 1; k < FL.length && (FL[k].depth || 0) > d; k++) un += FL[k].role !== "trash" ? FL[k].unread || 0 : 0;
      return '<button data-f="' + e(x.id) + '" class="' + (x.id === cur ? "on" : "") + (x.role === "trash" || x.role === "junk" ? " mut" : "") + (d ? " fd fd" + Math.min(d, 3) : "") + (x.hid ? " fhid" : "") + (hide ? " fsub-h" : "") + '"' + (c ? ' style="--fc:' + c + '"' : "") + ' title="' + e(fnm(x)) + '">' +
        ic(fIcon(x, FP), c ? "fcol" : "") + '<span class="fn">' + e(fnm(x)) + "</span>" + (un ? ' <span class="cnt">' + un + "</span>" : "") +
        (kids ? '<i class="fexp' + (cl ? "" : " on") + '" data-fx="' + e(x.id) + '" role="button" aria-label="' + (cl ? "Показать" : "Скрыть") + ' подпапки">' + ic("chev") + "</i>" : "") + "</button>" + (i === schAt ? schB : "");
    }).join("") +
      (SCHN && schAt < 0 ? schB : "") +
      (nh ? '<button data-hd="1" class="mut" title="Скрытые папки">' + ic("eye") + '<span class="fn">' + (showHid ? "Убрать скрытые" : "Скрытые: " + nh) + "</span></button>" : "") +
      '<div class="m3ft"><button data-nf="1" class="mut" title="Новая папка">' + ic("plus") + '<span class="fn">Папка</span></button>' +
      (W3 ? '<button data-fc="1" class="mut m3fcb" title="' + (m3.classList.contains("fc") ? "Развернуть папки" : "Свернуть папки") + '">' + ic("chev") + '<span class="fn">Свернуть</span></button>' : "") + "</div>";
    seg.querySelectorAll("[data-sch]").forEach((b) => (b.onclick = () => { hap("s"); schedSheet(schedBtn); }));
    seg.querySelectorAll("[data-fx]").forEach((t) => (t.onclick = (ev) => {
      ev.stopPropagation(); const id = t.dataset.fx;
      FCLD = FCLD.includes(id) ? FCLD.filter((z) => z !== id) : FCLD.concat(id); sset(LS, "jsm_fcld", JSON.stringify(FCLD.slice(-60))); hap("s"); chips();
    }));
    const fcb = seg.querySelector("[data-fc]");
    if (fcb) fcb.onclick = () => { const on = m3.classList.toggle("fc"); sset(LS, "jsm_m3fc", on ? "1" : ""); hap("s"); chips(); };
    seg.querySelector("[data-nf]").onclick = () => folderName("Новая папка", "", async (v) => { const r = await call("myfolder", { op: "add", name: v }); toast(r.message); m.refresh(); });
    const hb = seg.querySelector("[data-hd]"); if (hb) hb.onclick = () => { showHid = !showHid; FL = folderTree(ALL, FP, showHid); chips(); };
    seg.querySelectorAll("[data-f]").forEach((b) => {
      let lp = false, tm = 0, sx = 0, sy = 0;
      const f = ALL.find((x) => x.id === b.dataset.f);
      b.onclick = () => { if (lp) { lp = false; return; } if (b.dataset.f !== cur || Q) { hap("s"); open(b.dataset.f); } };
      if (!f) return;
      const menu = () => { lp = true; hap("i", "medium"); fmenu(f); };
      b.addEventListener("pointerdown", (ev) => { lp = false; sx = ev.clientX; sy = ev.clientY; clearTimeout(tm); if (ev.pointerType !== "mouse") tm = setTimeout(menu, 480); });
      b.addEventListener("pointermove", (ev) => { if (Math.abs(ev.clientX - sx) > 8 || Math.abs(ev.clientY - sy) > 8) clearTimeout(tm); });
      for (const t of ["pointerup", "pointercancel", "pointerleave"]) b.addEventListener(t, () => clearTimeout(tm));
      b.addEventListener("contextmenu", (ev) => { ev.preventDefault(); clearTimeout(tm); if (!lp) menu(); });
      if (!W3 || TOUCH) return;
      const op = dropOp(f);
      b.addEventListener("dragover", (ev) => { if (!op || f.id === cur || ![...ev.dataTransfer.types].includes("text/x-jsm-mails")) return; ev.preventDefault(); ev.dataTransfer.dropEffect = "move"; b.classList.add("dro"); });
      b.addEventListener("dragleave", () => b.classList.remove("dro"));
      b.addEventListener("drop", (ev) => {
        b.classList.remove("dro"); if (!op) return;
        let ids = [];
        try { ids = JSON.parse(ev.dataTransfer.getData("text/x-jsm-mails") || "[]"); } catch (x) { ids = []; }
        if (!ids.length) return;
        ev.preventDefault(); bulk(op[0], op[1], ids);
      });
    });
    const on = seg.querySelector(".on"); if (on && on.scrollIntoView) on.scrollIntoView({ inline: "center", block: "nearest" });
    const fend = () => seg.classList.toggle("end", seg.scrollLeft + seg.clientWidth >= seg.scrollWidth - 4);
    seg.onscroll = fend; fend();
    const ib = ALL.find((x) => x.role === "inbox"); if (ib && !acc0) setUnread(ib.unread);
    phead();
    if (rd && !rd.dataset.mid) paneHome(rd);
  };
  // Телефон: название папки в шапке и ряд главных папок над письмами. Последняя кнопка — полный список;
  // открыта другая папка — она показана на этой кнопке
  const phead = () => {
    if (!mft) return;
    const f = fo(), un = (x) => (x.unread && x.role !== "trash" ? x.unread : 0);
    mft.querySelector(".mfn").innerHTML = e(fnm(f)) + (un(f) ? ' <span class="cnt">' + f.unread + "</span>" : "");
    const T = ["inbox", "sent", "junk", "trash"].map((r) => ALL.find((x) => frole(x) === r)).filter(Boolean), other = !T.some((x) => x.id === cur) && ALL.some((x) => x.id === cur);
    const b = (id, on, i, t, n, sh) => '<button type="button" data-mf="' + e(id) + '" title="' + e(t) + '" aria-label="' + e(t) + '" class="' + (on ? "on" : "") + '"' + (on ? ' aria-current="true"' : "") + "><b>" + ic(i) + (n ? "<i>" + (n > 99 ? "99+" : n) + "</i>" : "") + "</b><span>" + e(sh || t) + "</span></button>";
    // Подпись — под каждым значком: угадывать не нужно
    const el = m.querySelector("#mfs"), h = !ALL.length ? "" : T.map((x) => b(x.id, x.id === cur, fIcon(x, FP), fnm(x), un(x))).join("") + (other ? b("@all", true, fIcon(f, FP), fnm(f), 0) : "") + (SCHN ? b("@sch", false, "cal", "Запланированные", SCHN, "Позже") : "") + (other ? "" : b("@all", false, "folder", "Все папки", 0, "Папки"));
    if (el.dataset.h === h) return;
    el.innerHTML = h; el.dataset.h = h;
    el.querySelectorAll("[data-mf]").forEach((x) => (x.onclick = () => { const id = x.dataset.mf; if (id === "@all") { hap("s"); return fsheet(); } if (id === "@sch") { hap("s"); return schedSheet(schedBtn); } if (id !== cur || Q || fAct()) { hap("s"); open(id); } }));
  };
  // Счётчики папок — тихо, без перерисовки списка
  SCHN = (BC.of("schn") || {}).n || 0;
  schedBtn();
  const counts = () => loadFL(true).then(() => { if (FL.length) chips(); if (box.querySelector("h2")) mtabs(); }).catch(() => null);
  if (FL.length) chips(); else if (W3) seg.style.display = "none";
  if (swrF) counts();
  // Поиск по текущей папке: через полсекунды после ввода
  const qi = m.querySelector("#msq");
  qi.oninput = () => { clearTimeout(qt); qt = setTimeout(() => { const v = qi.value.trim(); if (v === Q) return; Q = v; fshow(); open(cur, true); }, 450); };
  qi.onkeydown = (ev) => { if (ev.key === "Escape" && qi.value) { ev.stopPropagation(); qi.value = ""; qi.oninput(); } };
  // Фильтры поиска
  const flt = m.querySelector("#mflt");
  let qfoc = false;
  const fshow = () => { flt.hidden = !(qfoc || Q || fAct()); };
  const PER = { 7: "За неделю", 30: "За месяц", 365: "За год" };
  const fdraw = () => {
    flt.innerHTML = [["u", "Непрочитанные", "mail"], ["a", "С вложениями", "clip"], ["fr", F.fr ? "От: " + F.fr : "От кого…", "user"], ["td", "Сегодня", "sun"], ["d", PER[F.d] || "За всё время", "clock"], ["all", "Во всех папках", "folder"]]
      .map((x) => '<button type="button" data-fk="' + x[0] + '" class="' + (F[x[0]] ? "on" : "") + '">' + ic(x[2]) + e(x[1]) + "</button>").join("") +
      (fAct() ? '<button type="button" data-fk="x" class="mut">' + ic("x") + "Сбросить</button>" : "");
    flt.querySelectorAll("[data-fk]").forEach((b) => {
      b.onmousedown = (ev) => ev.preventDefault();
      b.onclick = async () => {
        const k = b.dataset.fk;
        if (k === "x") { F.u = F.a = F.all = F.td = false; F.fr = ""; F.d = 0; }
        else if (k === "fr") { const v = await askText("От кого", "Имя, адрес или домен отправителя", F.fr, "Найти"); if (v === null) return; F.fr = v.trim().slice(0, 100); }
        else if (k === "d") F.d = F.d === 0 ? 7 : F.d === 7 ? 30 : F.d === 30 ? 365 : 0;
        else F[k] = !F[k];
        hap("s"); fdraw(); fshow(); open(cur, true);
      };
    });
  };
  fdraw();
  if (fAct()) { fshow(); if (!W3) m.querySelector("#msw").hidden = false; }
  qi.addEventListener("focus", () => { qfoc = true; fshow(); });
  qi.addEventListener("blur", () => { qfoc = false; setTimeout(fshow, 150); });
  // Имя папки у строки — когда список из разных папок
  const fName = (id) => (cur === "@flagged" || F.all ? (ALL.find((x) => x.id === id) ? fnm(ALL.find((x) => x.id === id)) : "") : "");
  // Телефон: папки шторкой (и общие ящики сверху)
  const fsheet = () => {
    const nh = ALL.filter((x) => (FP.h || []).includes(x.id)).length;
    const s = sheet((SHL.length ? '<div class="lbl">Ящики</div><div class="mmenu accl">' + SHL.map((x) => '<button data-sa="' + e(x.a) + '" class="' + (x.a === acc0 ? "on" : "") + '">' + avatar(x.name || x.a || ME.name, x.a || myBox()) + '<span class="t"><b>' + e(x.a ? x.name || x.a.split("@")[0] : "Мой ящик") + "</b><small>" + e(x.a || myBox()) + "</small></span>" + (SHC[x.a] ? '<span class="cnt">' + SHC[x.a] + "</span>" : "") + "</button>").join("") + (PREVIEW ? "" : '<button data-sa="@add" class="mut">' + ic("plus") + "Добавить ящик</button>") + "</div>" : "") +
      '<div class="lbl">Папки</div><div class="mmenu fsh">' + FL.map((x) => {
        const c = fColor(x, FP);
        return '<button data-sf="' + e(x.id) + '" class="' + (x.id === cur ? "on" : "") + (x.depth ? " fd fd" + Math.min(x.depth, 3) : "") + (x.hid ? " fhid" : "") + '"' + (c ? ' style="--fc:' + c + '"' : "") + ">" + ic(fIcon(x, FP), c ? "fcol" : "") + "<span>" + e(fnm(x)) + "</span>" +
          (x.unread && x.role !== "trash" ? '<span class="cnt">' + x.unread + "</span>" : "") + "</button>";
      }).join("") + (SCHN ? '<button data-sf="@sch">' + ic("cal") + "<span>Запланированные</span>" + '<span class="cnt">' + SCHN + "</span></button>" : "") + (nh ? '<button data-sf="@hid" class="mut">' + ic("eye") + (showHid ? "Убрать скрытые" : "Скрытые: " + nh) + "</button>" : "") + '<button data-sf="@new" class="mut">' + ic("plus") + "Новая папка</button></div>" +
      '<div class="muted fshh">Долгое нажатие на папку — переименовать, цвет, порядок</div>');
    s.querySelectorAll("[data-sa]").forEach((b) => (b.onclick = () => { s.close(); if (b.dataset.sa === "@add") return linkSheet(() => { m.close(true); mailsPage("", acc0); }); if (b.dataset.sa === acc0) return; hap("s"); m.close(true); mailsPage("", b.dataset.sa); }));
    s.querySelectorAll("[data-sf]").forEach((b) => {
      const id = b.dataset.sf, f = ALL.find((x) => x.id === id);
      let tm = 0, lp = false;
      b.onclick = () => {
        if (lp) { lp = false; return; }
        s.close();
        if (id === "@sch") return schedSheet(schedBtn);
        if (id === "@new") return folderName("Новая папка", "", async (v) => { const r = await call("myfolder", { op: "add", name: v }); toast(r.message); m.refresh(); });
        if (id === "@hid") { showHid = !showHid; FL = folderTree(ALL, FP, showHid); chips(); return fsheet(); }
        if (id !== cur || Q || fAct()) { hap("s"); open(id); }
      };
      if (!f) return;
      b.addEventListener("pointerdown", () => { lp = false; clearTimeout(tm); tm = setTimeout(() => { lp = true; hap("i", "medium"); s.close(); fmenu(f); }, 480); });
      for (const t of ["pointerup", "pointercancel", "pointerleave", "pointermove"]) b.addEventListener(t, (ev) => { if (t !== "pointermove" || Math.abs(ev.movementY) > 3) clearTimeout(tm); });
      b.addEventListener("contextmenu", (ev) => { ev.preventDefault(); clearTimeout(tm); if (!lp) { s.close(); fmenu(f); } });
    });
  };
  // Компьютер: вид — письмо справа, письмо вместо списка, компактный список
  const lay = () => {
    if (!m3) return;
    m3.classList.toggle("nop", PREF.mlay === "nop"); m3.classList.toggle("cmp", PREF.mlay === "cmp");
    if (PREF.mlay === "nop") rd.dataset.back = "1"; else { delete rd.dataset.back; m3.classList.remove("rd"); }
    if (PREF.mlay === "nop" && rd.dataset.mid) m3.classList.add("rd");
  };
  const laySheet = () => {
    const o = [["", "cols", "Письмо справа", "Список и письмо рядом"], ["nop", "mail", "Письмо на месте списка", "Письмо открывается крупно, назад — стрелкой или Esc"], ["cmp", "list", "Компактный список", "Одна строка на письмо, больше писем на экране"]];
    const s = sheet("<h3>" + ic("cols") + ' Вид почты</h3><div class="mmenu lays">' + o.map((x) => '<button data-ly="' + x[0] + '" class="' + ((PREF.mlay || "") === x[0] ? "on" : "") + '">' + ic(x[1]) + '<span class="t"><b>' + x[2] + "</b><small>" + x[3] + "</small></span>" + ((PREF.mlay || "") === x[0] ? ic("check") : "") + "</button>").join("") + "</div>");
    s.querySelectorAll("[data-ly]").forEach((b) => (b.onclick = () => { PREF.mlay = b.dataset.ly; savePrefs(); s.close(); hap("s"); lay(); }));
  };
  if (rd) {
    rd.onopen = () => { if (PREF.mlay === "nop") m3.classList.add("rd"); };
    rd.onshut = () => m3.classList.remove("rd");
    // Пустая правая колонка: сколько непрочитанных, «Ждут ответа», клавиши
    // Оба списка появляются вместе: иначе «с вложениями» вставало первым, а «Ждут ответа» его сдвигало
    let WAIT = acc0 ? [] : mr0 ? mr0.wait || [] : null, LATT = (BC.of("latt", ax) || {}).l || null, HL = null;
    // Папки, куда возвращаются: черновики, отложенные, отмеченные
    const quick = () => { const q = [["drafts", "pen", "Черновики"], ["snoozed", "clock", "Отложено"]].map((x) => { const f = ALL.find((y) => frole(y) === x[0]); return f && f.total ? [f.id, x[1], x[2], f.total] : null; }).filter(Boolean).filter((x) => x[0] !== cur);
      return q.length ? '<div class="mhq">' + q.map((x) => '<button type="button" class="sec" data-hq="' + e(x[0]) + '">' + ic(x[1]) + x[2] + " <b>" + x[3] + "</b></button>").join("") + "</div>" : ""; };
    rd.home = () => {
      const ib = ALL.find((x) => x.role === "inbox"), un = ib ? ib.unread || 0 : 0;
      const was = rd.querySelector(".mhome"), hh = mtBar() + '<div class="m3e mhome"><span class="mhi">' + ic(un ? "mail" : "check") + "</span><h3>" + (un ? un + " " + plural(un, "непрочитанное", "непрочитанных", "непрочитанных") + (cur === (ib || {}).id ? "" : " во «Входящих»") : "Всё прочитано") + "</h3>" +
        '<div class="muted">Выберите письмо в списке — оно откроется здесь.</div>' + (un && ib && cur !== ib.id ? '<div class="btns"><button class="sec" id="mhin">' + ic("in") + "Открыть «Входящие»</button></div>" : "") +
        quick() + '<div id="mhw"></div><div id="mha"></div>' +
        (TOUCH ? "" : '<details class="mkeys"><summary title="Быстрые клавиши">?</summary><b>Клавиши</b><div><kbd>/</kbd><span>поиск</span></div><div><kbd>J</kbd><kbd>K</kbd><span>следующее и предыдущее письмо</span></div><div><kbd>C</kbd><span>новое письмо</span></div><div><kbd>R</kbd><span>ответить</span></div><div><kbd>Ctrl</kbd><span>+ щелчок — выбрать несколько</span></div><div><kbd>Esc</kbd><span>закрыть письмо, снять выбор</span></div></details>') + "</div>";
      // Обновились только счётчики — без повторного «проявления»; ничего не изменилось — не трогаем
      if (was && rd.jsh === hh) return;
      rd.innerHTML = hh; rd.jsh = hh;
      if (was) rd.querySelector(".mhome").style.animation = "none";
      rd.querySelectorAll("[data-hq]").forEach((b) => (b.onclick = () => { hap("s"); open(b.dataset.hq); }));
      const hi = rd.querySelector("#mhin"); if (hi) hi.onclick = () => { hap("s"); open(ib.id); };
      const lst = (sel, l, t) => {
        const w = rd.querySelector(sel), h = l && l.length ? '<div class="card feed mhwt"><h2><span>' + t + "</span></h2>" + l.map((x) => mailRow(x, false)).join("") + "</div>" : "";
        if (!w || w.jsh === h) return; w.jsh = h; w.innerHTML = h;
        w.querySelectorAll(".ml[data-mid]").forEach((r) => (r.onclick = () => mailPage(r.dataset.mid, { into: rd, closed: () => null })));
      };
      const both = () => { if (!WAIT || !LATT) return; lst("#mhw", WAIT.slice(0, 5), ic("reply") + ' Ждут ответа <span class="pill warn">' + WAIT.length + "</span>"); lst("#mha", LATT, ic("clip") + " Недавно с вложениями"); };
      both();
      // Свежее — один раз за открытие страницы
      if (!HL && ib) {
        const la = Object.assign({}, ax, { pos: 0, box: ib.id, f: { a: true } });
        HL = Promise.all([(MORE || tcLoad()).then((x) => { if (x && !acc0) WAIT = x.wait || []; }), call0("mymails", la).then((x) => { LATT = ((x && x.list) || []).filter((y) => y.att).slice(0, 3); BC.put("latt", ax, { l: LATT }); }).catch(() => null)])
          .then(() => { WAIT = WAIT || []; LATT = LATT || []; if (!rd.dataset.mid) rd.both(); });
      }
      rd.both = both;
    };
    lay();
    // Ширина списка: тянем границу мышью или стрелками, помним на устройстве
    const sp = m.querySelector(".m3s"), setW = (px) => { const mx = m3.clientWidth - box.offsetLeft - 380; px = Math.round(Math.max(340, Math.min(mx, px))); m3.style.setProperty("--mlw", px + "px"); return px; };
    const w0 = Number(sget(LS, "jsm_mlw") || 0); if (w0) setW(w0);
    const spos = () => { sp.style.left = box.offsetLeft + box.offsetWidth + "px"; };
    new ResizeObserver(spos).observe(box); spos();
    sp.onpointerdown = (ev) => {
      ev.preventDefault(); sp.setPointerCapture(ev.pointerId); sp.classList.add("on");
      const x0 = ev.clientX, b0 = box.offsetWidth; let px = b0;
      sp.onpointermove = (e2) => { px = setW(b0 + e2.clientX - x0); };
      sp.onpointerup = sp.onpointercancel = () => { sp.onpointermove = null; sp.classList.remove("on"); sset(LS, "jsm_mlw", String(px)); };
    };
    sp.ondblclick = () => { m3.style.removeProperty("--mlw"); sset(LS, "jsm_mlw", ""); };
    sp.onkeydown = (ev) => { const d = ev.key === "ArrowLeft" ? -24 : ev.key === "ArrowRight" ? 24 : 0; if (d) { ev.preventDefault(); sset(LS, "jsm_mlw", String(setW(box.offsetWidth + d))); } };
    if (!rd.dataset.mid) paneHome(rd);
  }
  // Клавиши (компьютер): / — поиск, J/K — соседние письма, C — новое, R — ответить
  if (W3) m.addEventListener("keydown", (ev) => {
    const t = ev.target;
    if (ev.ctrlKey || ev.metaKey || ev.altKey || document.querySelector(".modal") || (t && (t.closest("input,textarea,select,[contenteditable]")))) return;
    const k = ev.key.toLowerCase();
    if (ev.key === "/") { ev.preventDefault(); qi.focus(); qi.select(); }
    else if (k === "j" || k === "k" || k === "о" || k === "л") {
      ev.preventDefault(); const d = k === "j" || k === "о" ? 1 : -1;
      if (rd.dataset.mid && rd.mnav) rd.mnav(d); else { const r = box.querySelector(".ml[data-mid]"); if (r) r.click(); }
    }
    else if (k === "c" || k === "с") { ev.preventDefault(); compose({ acc: acc0 }); }
    else if ((k === "r" || k === "к") && rd.dataset.mid) { const b = rd.querySelector('[data-rp="re"]'); if (b) { ev.preventDefault(); b.click(); } }
    else if (ev.key === "Escape" && rd.dataset.mid && rd.close && !SEL.size) { ev.preventDefault(); rd.close(); box.querySelectorAll(".ml.sel").forEach((x) => x.classList.remove("sel")); }
  });
  m.refresh = async () => {
    try { await loadFL(); if (FL.length) { seg.style.display = ""; chips(); } } catch (x) { /* список останется прежним */ }
    if (!ALL.some((x) => x.id === cur)) cur = (ALL.find((x) => x.role === "inbox") || {}).id || "";
    open(cur);
  };
  // Новые письма появляются сами: раз в 30 секунд, пока страница на экране
  const live = setInterval(async () => {
    if (!m.isConnected) return clearInterval(live);
    if (document.hidden || Q || fAct() || SEL.size || busy || cur === "@flagged" || !box.querySelector("h2")) return;
    let r;
    const tf0 = TF, c0 = cur;
    try { r = await call0("mymails", Object.assign(a0(), qf())); } catch (x) { return; }
    if (!TF && c0 === cur && m.isConnected) BC.put("mymails", a0(), r);
    if (!m.isConnected || Q || fAct() || SEL.size || tf0 !== TF || c0 !== cur) return;
    const have = new Set([...box.querySelectorAll(".ml[data-mid]")].map((x) => x.dataset.mid)), top = [];
    for (const x of r.list || []) { if (have.has(x.id)) break; top.push(x); }
    if (!top.length) return;
    if (!have.size) return open(cur);
    const tmp = document.createElement("div"); tmp.innerHTML = mailRows(top, isTo(), { g: "" });
    tmp.querySelectorAll(".ml").forEach((x) => x.classList.add("fresh"));
    const anchor = box.querySelector(".mgrp, .ml"), lastG = [...tmp.querySelectorAll(".mgrp")].pop();
    [...tmp.childNodes].forEach((x) => box.insertBefore(x, anchor));
    if (anchor && anchor.classList.contains("mgrp") && lastG && anchor.textContent === lastG.textContent) anchor.remove();
    total = r.total; pos += top.length; head(); bind(); counts(); tcLoad();
  }, 30000);
  if (!MORE) tcLoad();
  open(cur);
}
// Переключатель ящиков (мой и общие: info@, sales@) — с непрочитанными во «Входящих» каждого.
// Свои ящики под одним входом: привязка паролем второго ящика, переключение — в «Почте»
async function linkSheet(after, pre0) {
  let L = [];
  try { L = (await call("mylinks", { op: "list" })).list || []; } catch (x) { return fail(x); }
  const m = sheet("<h3>" + ic("userp") + ' Мои другие ящики</h3><p class="muted">Например, рабочий и личный адрес на разных доменах. Привяжите второй ящик — и переключайтесь между ними в «Почте» без выхода: письма, ответы и «От кого» — из выбранного ящика.</p>' +
    '<div class="list" id="lnl"></div>' +
    '<div class="lbl">Привязать ящик</div><input id="lna" type="email" autocapitalize="off" autocomplete="off" spellcheck="false" placeholder="адрес, например ivan@example.org">' +
    '<div style="margin-top:8px">' + pwField("lnp", "пароль этого ящика", "current-password") + "</div>" +
    '<div class="btns"><button id="lnok">' + ic("plus") + 'Привязать</button></div><p class="muted" style="font-size:12.5px">Пароль нужен один раз — подтвердить, что ящик ваш. Хранится только сама привязка.</p>');
  pwBind(m);
  const draw = () => {
    m.querySelector("#lnl").innerHTML = (L.length ? L.map((x) => '<div class="li" style="cursor:default">' + avatar(x.name || x.a, x.a) + '<div class="t"><div class="a">' + e(x.a) + '</div><div class="muted">' + e(x.name || "привязан") + '</div></div><button class="sec ib" data-lnd="' + e(x.a) + '" title="Отвязать" aria-label="Отвязать">' + ic("x") + "</button></div>").join("")
      : '<div class="muted" style="margin-bottom:4px">Пока только ' + e(myBox()) + ".</div>");
    m.querySelectorAll("[data-lnd]").forEach((b) => (b.onclick = async () => {
      if (!(await ask("Отвязать " + b.dataset.lnd + "? Сам ящик и письма останутся, он просто пропадёт из переключателя."))) return;
      try { const r = await call("mylinks", { op: "del", addr: b.dataset.lnd }); L = r.list || []; toast(r.message); draw(); if (after) after(); } catch (x) { fail(x); }
    }));
  };
  draw();
  const A = m.querySelector("#lna"), P = m.querySelector("#lnp"), B = m.querySelector("#lnok");
  const go1 = async () => {
    const a = A.value.trim().toLowerCase();
    if (!/^[^@\s]+@[^@\s]+\.[a-z]{2,}$/.test(a)) { toast("Впишите адрес ящика", true); return A.focus(); }
    if (!P.value) { toast("Впишите пароль этого ящика", true); return P.focus(); }
    B.disabled = true;
    try { const r = await call("mylinks", { op: "add", addr: a, pass: P.value }); L = r.list || []; A.value = ""; P.value = ""; hap("n", "success"); toast(r.message); draw(); if (after) after(); }
    catch (x) { fail(x); P.select(); } finally { B.disabled = false; }
  };
  B.onclick = go1;
  A.addEventListener("keydown", (ev) => { if (ev.key === "Enter") { ev.preventDefault(); P.focus(); } });
  P.addEventListener("keydown", (ev) => { if (ev.key === "Enter") { ev.preventDefault(); go1(); } });
  if (pre0) { A.value = pre0; setTimeout(() => P.focus(), 250); } else setTimeout(() => A.focus(), 250);
}
// Меню «кто я»: по нажатию на своё имя внизу меню (компьютер) или на аватар в шапке (телефон)
function acctMenu() {
  if (PREVIEW || !ME) return;
  const nm = ME.name || ME.box || "Администратор", ph = (ME.prof && ME.prof.photo) || ME.mph || "";
  const s = sheet('<div class="acmh">' + avatar(nm, ME.box || "", ph, ME.prof && ME.prof.avc) + '<div class="t"><b>' + e(nm) + "</b><small>" + e(ME.box || (ME.role === "admin" ? "администратор" : "")) + "</small></div></div>" +
    (ME.box ? '<div class="lbl">Мои ящики</div><div class="mmenu accl" id="acml"><button disabled>' + ic("refresh", "spin") + "<span>Загружаю…</span></button></div>" : "") +
    '<div class="mmenu">' + (ME.box ? '<button data-am="prof">' + ic("user") + "Профиль</button>" : "") +
    (ME.role === "admin" && ME.box ? '<button data-am="mode">' + ic(admMode() ? "mail" : "shield") + (admMode() ? "Моя почта" : "Админка") + "</button>" : "") +
    (ME.web ? '<button data-am="out" class="dng">' + ic("logout") + "Выйти</button>" : "") + "</div>");
  s.querySelectorAll("[data-am]").forEach((b) => (b.onclick = () => { s.close(); const k = b.dataset.am; if (k === "prof") { if (admMode()) setMode(""); go("prof"); } else if (k === "mode") setMode(admMode() ? "" : "adm"); else webLogout(); }));
  if (!ME.box) return;
  call0("mylinks").then(async (r) => {
    const L = [{ a: "", name: "" }].concat(r.list || []), cnt = {};
    await Promise.all(L.map((x) => call0("myfolders", { acc: x.a || myBox() }).then((f) => { const ib = (f.folders || []).find((y) => y.role === "inbox"); cnt[x.a] = ib ? ib.unread || 0 : 0; }).catch(() => null)));
    const el = s.querySelector("#acml"); if (!el) return;
    el.innerHTML = L.map((x) => '<button data-aa="' + e(x.a) + '">' + avatar(x.a ? x.name || x.a : nm, x.a || myBox(), x.a ? "" : ph) + '<span class="t"><b>' + e(x.a || myBox()) + "</b><small>" + (x.a ? "привязан" : "основной") + "</small></span>" + (cnt[x.a] ? '<span class="cnt">' + cnt[x.a] + "</span>" : "") + "</button>").join("") +
      '<button data-aa="@add" class="mut">' + ic("plus") + '<span class="t"><b>Добавить ящик</b><small>свой адрес на другом домене</small></span></button>';
    el.querySelectorAll("[data-aa]").forEach((b) => (b.onclick = () => { s.close(); hap("s"); const a = b.dataset.aa; if (a === "@add") return linkSheet(() => { MYB.p = null; }); if (admMode()) setMode(""); accSet(a); hdrAcc(); if (TAB === "my") vMy().catch(() => null); mailsPage("", a); }));
  }).catch(() => { const el = s.querySelector("#acml"); if (el) el.innerHTML = '<button data-aa="@add">' + ic("plus") + "Добавить ящик</button>"; const b = s.querySelector("[data-aa]"); if (b) b.onclick = () => { s.close(); linkSheet(); }; });
}
// Подсказка на «Мой ящик»: у этого человека есть ещё ящик (то же имя; у администратора — то же имя до «@» на другом домене)
function linkSug(host) {
  if (!host || PREVIEW) return;
  myBoxes().then((r) => {
    const no = (PREF.lnx || []), a = (r.sug || []).find((x) => !no.includes(x));
    if (!a || !host.isConnected || host.querySelector(".lsg")) return;
    host.insertAdjacentHTML("afterbegin", '<div class="card lsg"><span class="tic">' + ic("userp") + '</span><div class="t"><b>' + (r.adm ? "Это тоже ваш ящик? " : "У вас есть ещё ящик ") + e(a) + '</b><span class="muted">' + (r.adm ? "Привяжите в одно нажатие, без пароля — и переключайтесь между ящиками здесь и в «Почте»" : "Привяжите — и переключайтесь между ящиками без выхода") + "</span></div>" +
      '<div class="btns"><button id="lsgy">' + ic("plus") + 'Привязать</button><button class="sec" id="lsgn">Не надо</button></div></div>');
    const c = host.querySelector(".lsg"), done = () => { c.remove(); MYB.p = null; hdrAcc(); if (TAB === "my") vMy().catch(() => null); };
    c.querySelector("#lsgy").onclick = async (ev) => {
      if (!r.adm) return linkSheet(done, a);
      ev.currentTarget.disabled = true;
      try { const z = await call("adm_mb", { addr: a, op: "link" }); hap("n", "success"); toast(z.message); done(); } catch (x) { fail(x); ev.currentTarget.disabled = false; }
    };
    c.querySelector("#lsgn").onclick = () => { PREF.lnx = no.concat(a).slice(-20); savePrefs(); c.remove(); hap("s"); };
  }).catch(() => null);
}
// Компьютер: кнопка над «Написать»; телефон: список ящиков в шторке папок (cb отдаёт его странице)
function accBar(m, acc0, cb) {
  if (PREVIEW) return;
  const mk = (r) => [{ a: "", name: "" }].concat((r && r.list) || []);
  // Кнопка — сразу, с прошлого раза: раньше она вставала над «Написать» последней и сдвигала всю колонку
  const c0 = BC.of("myshared"), l0 = mk(c0);
  if (!c0 && acc0) l0.push({ a: acc0, name: "", own: MYACC === acc0 });
  accDraw(m, acc0, l0, BC.of("accnt") || {}, c0 ? cb : null);
  call0("myshared").then(async (r) => {
    BC.put("myshared", null, r);
    const all = mk(r), cnt = {};
    await Promise.all(all.slice(0, 8).map((x) => call0("myfolders", { acc: x.a || myBox() }).then((f) => { const ib = (f.folders || []).find((y) => y.role === "inbox"); cnt[x.a] = ib ? ib.unread || 0 : 0; }).catch(() => null)));
    if (!m.isConnected) return;
    BC.put("accnt", null, cnt);
    accDraw(m, acc0, all, cnt, cb);
  }).catch(() => null);
}
// Кнопка ящика видна всегда: в её меню — «Привязать ещё ящик», даже если ящик пока один
function accDraw(m, acc0, all, cnt, cb) {
    if (cb) cb(all, cnt);
    if (acc0) { const t = m.querySelector(".pghd b"), x = all.find((y) => y.a === acc0); if (t) t.textContent = (x && x.own ? "Ящик " : "Общий ящик ") + acc0; }
    const host = m.querySelector(".m3f"); if (!host) return;
    const c = all.find((x) => x.a === acc0) || all[0], other = all.filter((x) => x.a !== acc0).reduce((s, x) => s + (cnt[x.a] || 0), 0);
    const d = document.createElement("button"); d.className = "accd"; d.type = "button"; d.setAttribute("aria-haspopup", "dialog");
    d.innerHTML = avatar(c.name || c.a || ME.name, c.a || myBox()) + '<span class="t"><b>' + e(c.a ? (c.own ? c.a.split("@")[1] : c.name || c.a.split("@")[0]) : all.some((y) => y.own) ? myBox().split("@")[1] || "Мой ящик" : "Мой ящик") + "</b><small>" + e(c.a || myBox()) + "</small></span>" +
      (other ? '<span class="cnt" title="Непрочитанные в других ящиках">' + other + "</span>" : "") + ic("chev", "dn");
    d.onclick = () => {
      const s = sheet("<h3>" + ic("userp") + ' Ящики</h3><div class="mmenu accl">' + all.map((x) => '<button data-acc="' + e(x.a) + '" class="' + (x.a === acc0 ? "on" : "") + '">' + avatar(x.name || x.a || ME.name, x.a || myBox()) +
        '<span class="t"><b>' + e(x.a ? x.name || x.a.split("@")[0] : "Мой ящик") + "</b><small>" + e(x.a || myBox()) + (x.own ? " · мой" : x.a ? " · общий" : "") + "</small></span>" + (cnt[x.a] ? '<span class="cnt">' + cnt[x.a] + "</span>" : "") + (x.a === acc0 ? ic("check") : "") + "</button>").join("") + '<button data-lnk="1">' + ic("plus") + '<span class="t"><b>Привязать ещё ящик</b><small>свой адрес на другом домене</small></span></button></div>');
      s.querySelector("[data-lnk]").onclick = () => { s.close(); linkSheet(() => { m.close(true); mailsPage("", acc0); }); };
      s.querySelectorAll("[data-acc]").forEach((b) => (b.onclick = () => {
        s.close(); if (b.dataset.acc === acc0) return; hap("s");
        // Свой ящик (не общий) — запоминается и для «Мой ящик»
        const t = all.find((y) => y.a === b.dataset.acc); if (!b.dataset.acc || (t && t.own)) { accSet(b.dataset.acc); hdrAcc(); }
        m.close(true); mailsPage("", b.dataset.acc);
      }));
    };
    const old = host.querySelector(".accd");
    if (old && old.innerHTML === d.innerHTML) { old.onclick = d.onclick; return; }
    if (old) old.replaceWith(d); else host.insertAdjacentElement("afterbegin", d);
}
// Найденные слова — подсветкой в строках писем
function hlRows(root, q) {
  const w = String(q || "").trim().split(/\s+/).filter((x) => x.length > 1).map((x) => x.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"));
  if (!w.length) return;
  const re = new RegExp("(" + w.join("|") + ")", "gi");
  root.querySelectorAll(".ml:not([data-hl])").forEach((r) => {
    r.dataset.hl = "1";
    r.querySelectorAll(".mf>span:first-child, .ms, .mp").forEach((el) => {
      const tw = document.createTreeWalker(el, NodeFilter.SHOW_TEXT), ns = [];
      while (tw.nextNode()) ns.push(tw.currentNode);
      ns.forEach((n) => {
        if (n.parentNode.closest(".tnb,.msz,.mfc,.dsn,.snz")) return;
        re.lastIndex = 0; if (!re.test(n.nodeValue)) return;
        const f = document.createElement("span"); f.innerHTML = e(n.nodeValue).replace(re, "<mark>$1</mark>");
        n.replaceWith(...f.childNodes);
      });
    });
  });
}
