// ---------- Почта: папки (цвет, значок, порядок, меню), выбор писем, перетаскивание, «Напомнить позже», адресная книга, рассылки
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
async function mailsPage(fid, acc) {
  if (PREVIEW) return toast(NOPV, true);
  const W3 = wide(), TOUCH = "ontouchstart" in window;
  markTab("mail");
  SHBOX = acc || "";
  const m = W3
    ? page('<div class="m3"><div class="m3f"><button class="big" id="mnew">' + ic("pen") + 'Написать</button><div class="msrch">' + ic("search") + '<input id="msq" type="search" placeholder="Поиск: тема, текст, адрес" maxlength="100" enterkeyhint="search"></div><div class="seg" id="fseg">' + SK.chips(4) + '</div></div><div class="card m3l" id="mlist">' + SK.mrows(8) + '</div><div class="m3r" id="mread">' + mEmpty() + "</div></div>", "Почта")
    : page('<div class="seg" id="fseg">' + SK.chips(4) + '</div><div class="btns" style="margin:0 0 12px"><button class="big" id="mnew">' + ic("pen") + 'Написать письмо</button></div><div class="msrch">' + ic("search") + '<input id="msq" type="search" placeholder="Поиск: тема, текст, адрес" maxlength="100" enterkeyhint="search"></div><div class="card" id="mlist">' + SK.mrows(6) + "</div>", "Почта");
  if (W3) { m.classList.add("full"); document.body.classList.remove("split"); }
  const acc0 = SHBOX, oc0 = m.onclose;
  m.onclose = () => { if (SHBOX === acc0) SHBOX = ""; if (oc0) oc0(); };
  accBar(m, acc0);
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
  // Телефон: папки не влезают — стрелка «ещё» прокручивает ленту
  if (!W3) {
    const w = document.createElement("div"), nb = document.createElement("button");
    w.className = "segw"; seg.before(w); w.appendChild(seg);
    nb.className = "segm"; nb.type = "button"; nb.setAttribute("aria-label", "Ещё папки"); nb.innerHTML = ic("chev");
    nb.onclick = () => { hap("s"); seg.scrollBy({ left: seg.clientWidth * 0.7, behavior: "smooth" }); };
    w.appendChild(nb);
  }
  let ALL = [], FL = [], FP = {}, showHid = false, cur = fid || "", pos = 0, total = 0, gen = 0, st = { g: "" }, Q = "", qt = 0, busy = false, IO = null;
  const SEL = new Set();
  let lastPick = null;
  const withFl = (l) => { const i = l.findIndex((x) => x.role === "inbox"); if (i >= 0) l.splice(i + 1, 0, { id: "@flagged", name: "Отмеченные", role: "flagged", total: 0, unread: 0, parent: "" }); return l; };
  const loadFL = async (quiet) => {
    const r = quiet ? await call0("myfolders") : await call("myfolders");
    ALL = withFl(r.folders); FP = r.fp || {};
    FL = folderTree(ALL, FP, showHid);
  };
  try { await loadFL(); } catch (x) { FL = []; }
  if (!cur) cur = (FL.find((x) => x.role === "inbox") || {}).id || "";
  const fo = () => ALL.find((x) => x.id === cur) || { role: "inbox", name: "Inbox" };
  const isTo = () => ["sent", "drafts"].includes(frole(fo()));
  // ---- Выбор нескольких писем: панель действий
  const bar = document.createElement("div"); bar.className = "selb"; bar.hidden = true;
  (W3 ? box : m.querySelector(".pgc") || m).appendChild(bar);
  const rowOf = (id) => box.querySelector('.ml[data-mid="' + (window.CSS && CSS.escape ? CSS.escape(id) : id) + '"]');
  const selUpd = () => {
    box.classList.toggle("selm", SEL.size > 0);
    box.querySelectorAll(".ml[data-mid]").forEach((r) => r.classList.toggle("pick", SEL.has(r.dataset.mid)));
    bar.hidden = !SEL.size;
    if (!SEL.size) return;
    const role = frole(fo()), bin = role === "trash" || role === "junk";
    const b = (op, icn, t, cls) => '<button class="' + (cls || "") + '" data-bk="' + op + '" title="' + t + '" aria-label="' + t + '">' + ic(icn) + "<span>" + t + "</span></button>";
    bar.innerHTML = '<div class="selh"><button class="ib" data-bk="x" title="Снять выбор" aria-label="Снять выбор">' + ic("x") + "</button><b>" + SEL.size + "</b> " + plural(SEL.size, "выбрано", "выбрано", "выбрано") +
      '<button class="lnk" data-bk="all">Все</button></div><div class="selo">' +
      (bin ? b(role === "junk" ? "notspam" : "restore", "in", role === "junk" ? "Не спам" : "Вернуть") :
        b("read", "check", "Прочитано") + b("unread", "mail", "Непрочитано") + b("flag", "star", "Важное") + (role === "drafts" || role === "sent" ? "" : b("snooze", "clock", "Напомнить")) + b("move", "folder", "В папку") + (role === "drafts" || role === "sent" ? "" : b("spam", "spam", "Спам"))) +
      b("del", "trash", bin ? "Насовсем" : "Удалить", "dng") + "</div>";
    bar.querySelectorAll("[data-bk]").forEach((x) => (x.onclick = () => selAct(x.dataset.bk)));
  };
  const selClear = () => { SEL.clear(); lastPick = null; selUpd(); };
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
    if (op === "del" && bin && !(await ask("Удалить насовсем " + n + " " + plural(n, "письмо", "письма", "писем") + "? Вернуть их не получится."))) return;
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
      ids.forEach((id) => SEL.delete(id)); selUpd();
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
  m.addEventListener("keydown", (ev) => { if (ev.key === "Escape" && SEL.size) { ev.stopPropagation(); selClear(); } });
  // ---- Папки: меню (правая кнопка, долгое нажатие, «⋯» в заголовке)
  const kidsOf = (id) => ALL.filter((x) => x.parent === id);
  const fmenu = (f) => {
    const role = frole(f), own = ownFolder(f), n = f.id === cur ? total : f.total || 0;
    const it = [];
    if (f.unread || f.id === "@flagged") it.push(["read", "check", "Прочитать все"]);
    if (f.id !== "@flagged" && role !== "drafts" && n) it.push(["clear", "trash", role === "trash" || role === "junk" ? "Очистить насовсем" : "Очистить — всё в «Корзину»"]);
    if (own) it.push(["ren", "pen", "Переименовать"], ["sub", "plus", "Подпапка"]);
    if (f.id !== "@flagged") it.push(["sty", "sliders", "Цвет и значок"]);
    if (own) {
      const sib = FL.filter((x) => ownFolder(x) && (x.parent || "") === (f.parent || "") && !x.hid);
      const i = sib.findIndex((x) => x.id === f.id);
      if (i > 0) it.push(["up", "up", "Выше"]);
      if (i >= 0 && i < sib.length - 1) it.push(["down", "down", "Ниже"]);
      it.push(["rule", "sliders", "Правило: письма сюда"], [f.hid ? "show" : "hide", "eye", f.hid ? "Показывать в списке" : "Скрыть из списка"], ["del", "trash", "Удалить папку"]);
    }
    if (!it.length) return;
    const s = sheet('<div class="mmh"><b>' + ic(fIcon(f, FP)) + " " + e(fnm(f)) + '</b><div class="muted">' + n + " " + plural(n, "письмо", "письма", "писем") + (f.unread ? " · непрочитанных " + f.unread : "") + '</div></div><div class="mmenu">' +
      it.map((x) => '<button class="' + (x[0] === "del" ? "dng" : "") + '" data-fo="' + x[0] + '">' + ic(x[1]) + x[2] + "</button>").join("") + "</div>");
    s.querySelectorAll("[data-fo]").forEach((b) => (b.onclick = async () => {
      const op = b.dataset.fo;
      if (op === "ren") { s.close(); return folderName("Переименовать папку", f.name, async (v) => { const r = await call("myfolder", { op: "ren", id: f.id, name: v }); toast(r.message); m.refresh(); }); }
      if (op === "sub") { s.close(); return folderName("Подпапка в «" + fnm(f) + "»", "", async (v) => { const r = await call("myfolder", { op: "add", name: v, parent: f.id }); toast(r.message); m.refresh(); }); }
      if (op === "sty") { s.close(); return fstyleSheet(f, FP, (fp) => { FP = fp; FL = folderTree(ALL, FP, showHid); chips(); head(); }); }
      if (op === "rule") { s.close(); return rulesSheet(null, { act: "move", to: f.id }); }
      s.close();
      try {
        if (op === "read" || op === "clear") {
          if (op === "clear" && !(await ask((role === "trash" || role === "junk" ? "Удалить насовсем все письма в «" : "Переложить в «Корзину» все письма из «") + fnm(f) + "»? Писем: " + n + "."))) return;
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
          if (!(await ask("Удалить папку «" + fnm(f) + "»?" + (n ? " " + n + " " + plural(n, "письмо перейдёт", "письма перейдут", "писем перейдут") + " в «Корзину»." : "")))) return;
          const r = await call("myfolder", { op: "del", id: f.id }); toast(r.message);
          if (cur === f.id) cur = (ALL.find((x) => x.role === "inbox") || {}).id || "";
          m.refresh();
        }
      } catch (x) { fail(x); }
    }));
  };
  const head = () => {
    const f = fo(), h2 = box.querySelector("h2"); if (!h2) return;
    if (Q) { h2.innerHTML = "Найдено в «" + e(fnm(f)) + "»: " + total; return; }
    h2.innerHTML = e(fnm(f)) + ": " + total + (frole(f) === "trash" || frole(f) === "junk" ? ' <span class="muted" style="font-weight:400;font-size:12.5px">· удаляются насовсем</span>' : "") +
      '<button class="fopt" aria-label="Папка" title="Действия с папкой">' + ic("more") + "</button>";
    h2.querySelector(".fopt").onclick = () => fmenu(f);
  };
  const more = async () => {
    if (busy) return;
    busy = true;
    const g = gen, f = fo();
    try {
      const r = await call("mymails", Q ? { pos: pos, box: cur, q: Q } : { pos: pos, box: cur });
      if (g !== gen) return;
      total = r.total;
      if (!pos) { box.innerHTML = "<h2></h2>"; box.appendChild(bar); head(); }
      const old = box.querySelector("#mm"); if (old) old.remove();
      if (!r.list.length && !pos && Q) box.insertAdjacentHTML("beforeend", empty("search", "Ничего не найдено", "Попробуйте другое слово или другую папку.", "", "empty-search"));
      else if (!r.list.length && !pos) box.insertAdjacentHTML("beforeend", empty(FICON[frole(f)] || "in", frole(f) === "trash" ? "Корзина пуста" : "Писем нет", "В папке «" + (fnm(f)) + "» пусто.", "", ["trash", "junk"].includes(frole(f)) ? "empty-trash" : "empty-inbox"));
      if (!pos) st = { g: "" };
      box.insertAdjacentHTML("beforeend", mailRows(r.list, isTo(), st));
      pos += r.list.length;
      if (pos < total && r.list.length) {
        box.insertAdjacentHTML("beforeend", '<div class="btns" id="mm"><button class="sec">Показать ещё</button></div>');
        const mb = box.querySelector("#mm"); mb.querySelector("button").onclick = () => more().catch(fail);
        // Дальше — сами, когда список докрутили до конца
        if (window.IntersectionObserver) { if (IO) IO.disconnect(); IO = new IntersectionObserver((es) => { if (es.some((x) => x.isIntersecting)) { IO.disconnect(); more().catch(() => null); } }, { rootMargin: "400px" }); IO.observe(mb); }
      }
      bind();
      selUpd();
    } finally { busy = false; }
  };
  const bind = () => bindMails(box, () => { total--; pos--; head(); }, frole(fo()), {
    fid: cur, reload: () => open(cur), into: rd,
    sel: { active: () => SEL.size > 0, has: (id) => SEL.has(id), ids: () => [...SEL], toggle: pick },
    drag: W3 && !TOUCH,
  });
  const open = (id) => {
    if (rd && id !== cur) rd.innerHTML = mEmpty();
    if (id !== cur) { SEL.clear(); lastPick = null; }
    cur = id; pos = 0; gen++; busy = false;
    if (IO) IO.disconnect();
    seg.querySelectorAll("[data-f]").forEach((b) => b.classList.toggle("on", b.dataset.f === cur));
    box.innerHTML = SK.mrows(6);
    more().catch((x) => { box.innerHTML = errBox(x.message); });
  };
  // Перетаскивание писем на папку (компьютер)
  const dropOp = (x) => { const r = frole(x); return r === "trash" ? ["del", ""] : r === "junk" ? ["spam", ""] : r === "flagged" ? ["flag", ""] : ["drafts", "sent"].includes(r) ? null : frole(fo()) === "junk" && r === "inbox" ? ["notspam", ""] : ["move", x.id]; };
  const chips = () => {
    const nh = ALL.filter((x) => (FP.h || []).includes(x.id)).length;
    seg.innerHTML = FL.map((x) => {
      const c = fColor(x, FP);
      return '<button data-f="' + e(x.id) + '" class="' + (x.id === cur ? "on" : "") + (x.role === "trash" || x.role === "junk" ? " mut" : "") + (x.depth ? " fd fd" + Math.min(x.depth, 3) : "") + (x.hid ? " fhid" : "") + '"' + (c ? ' style="--fc:' + c + '"' : "") + ">" +
        ic(fIcon(x, FP), c ? "fcol" : "") + e(fnm(x)) + (x.unread && x.role !== "trash" ? ' <span class="cnt">' + x.unread + "</span>" : "") + "</button>";
    }).join("") +
      (nh ? '<button data-hd="1" class="mut">' + ic("eye") + (showHid ? "Убрать скрытые" : "Скрытые: " + nh) + "</button>" : "") +
      '<button data-nf="1" class="mut">' + ic("plus") + "Папка</button>";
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
    const ib = ALL.find((x) => x.role === "inbox"); if (ib) setUnread(ib.unread);
  };
  // Счётчики папок — тихо, без перерисовки списка
  const counts = () => loadFL(true).then(() => { if (FL.length) chips(); }).catch(() => null);
  if (FL.length) chips(); else seg.style.display = "none";
  // Поиск по текущей папке: через полсекунды после ввода
  const qi = m.querySelector("#msq");
  qi.oninput = () => { clearTimeout(qt); qt = setTimeout(() => { const v = qi.value.trim(); if (v === Q) return; Q = v; open(cur, true); }, 450); };
  qi.onkeydown = (ev) => { if (ev.key === "Escape" && qi.value) { ev.stopPropagation(); qi.value = ""; qi.oninput(); } };
  m.refresh = async () => {
    try { await loadFL(); if (FL.length) { seg.style.display = ""; chips(); } } catch (x) { /* список останется прежним */ }
    if (!ALL.some((x) => x.id === cur)) cur = (ALL.find((x) => x.role === "inbox") || {}).id || "";
    open(cur);
  };
  // Новые письма появляются сами: раз в 30 секунд, пока страница на экране
  const live = setInterval(async () => {
    if (!m.isConnected) return clearInterval(live);
    if (document.hidden || Q || SEL.size || busy || cur === "@flagged" || !box.querySelector("h2")) return;
    let r;
    try { r = await call0("mymails", { pos: 0, box: cur }); } catch (x) { return; }
    if (!m.isConnected || Q || SEL.size) return;
    const have = new Set([...box.querySelectorAll(".ml[data-mid]")].map((x) => x.dataset.mid)), top = [];
    for (const x of r.list || []) { if (have.has(x.id)) break; top.push(x); }
    if (!top.length) return;
    if (!have.size) return open(cur);
    const tmp = document.createElement("div"); tmp.innerHTML = mailRows(top, isTo(), { g: "" });
    tmp.querySelectorAll(".ml").forEach((x) => x.classList.add("fresh"));
    const anchor = box.querySelector(".mgrp, .ml"), lastG = [...tmp.querySelectorAll(".mgrp")].pop();
    [...tmp.childNodes].forEach((x) => box.insertBefore(x, anchor));
    if (anchor && anchor.classList.contains("mgrp") && lastG && anchor.textContent === lastG.textContent) anchor.remove();
    total = r.total; pos += top.length; head(); bind(); counts();
  }, 30000);
  open(cur);
}
// Переключатель «мой ящик / общие» над письмами — если пользователь участник общего ящика
function accBar(m, acc0) {
  call("myshared").then((r) => {
    const L = r.list || [];
    if (!L.length || !m.isConnected) return;
    const d = document.createElement("div"); d.className = "accb";
    d.innerHTML = ic("userp") + '<div class="seg">' + [{ a: "", name: "Мой ящик" }].concat(L).map((x) => '<button data-acc="' + e(x.a) + '" class="' + (x.a === acc0 ? "on" : "") + '" title="' + e(x.a || myBox()) + '">' + e(x.a ? x.a.split("@")[0] + "@" : x.name) + "</button>").join("") + "</div>";
    d.querySelectorAll("[data-acc]").forEach((b) => (b.onclick = () => { if (b.dataset.acc === acc0) return; hap("s"); m.close(true); mailsPage("", b.dataset.acc); }));
    const host = m.querySelector(".m3f") || m.querySelector(".pgc");
    host.insertAdjacentElement("afterbegin", d);
    if (acc0) { const t = m.querySelector(".pghd b"); if (t) t.textContent = "Общий ящик " + acc0; }
  }).catch(() => null);
}
