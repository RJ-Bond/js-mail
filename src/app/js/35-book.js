// ---------- Почта: папки (цвет, значок, порядок, меню), выбор писем, перетаскивание, «Напомнить позже», адресная книга, рассылки
// Свёрнутые ветки папок (id родителей)
let FCLD = (() => {
  try {
    const v = JSON.parse(sget(LS, "jsm_fcld") || "[]");
    return Array.isArray(v) ? v : [];
  } catch (x) {
    return [];
  }
})();
const FCOL = { red: "#ef4444", orange: "#f97316", yellow: "#eab308", green: "#22c55e", teal: "#14b8a6", blue: "#3b82f6", violet: "#8b5cf6", pink: "#ec4899", gray: "#94a3b8" };
const FCOLN = { red: "Красный", orange: "Оранжевый", yellow: "Жёлтый", green: "Зелёный", teal: "Бирюзовый", blue: "Синий", violet: "Фиолетовый", pink: "Розовый", gray: "Серый" };
const FICS = ["folder", "work", "home", "cart", "card", "heart", "star", "tag", "user", "gift", "pkg", "news", "globe", "lock", "chart", "bell"];
const FSYS = ["inbox", "flagged", "drafts", "sent", "snoozed", "archive", "junk", "trash"];
// Дерево папок списком: системные, затем свои (в порядке пользователя, иначе по имени); подпапки — сразу под родителем
function folderTree(list, fp, all) {
  fp = fp || {};
  const o = fp.o || [],
    hid = new Set(fp.h || []),
    ids = new Set(list.map((x) => x.id)),
    kids = {};
  list.forEach((x) => {
    const p = x.parent && ids.has(x.parent) ? x.parent : "";
    (kids[p] = kids[p] || []).push(x);
  });
  const rk = (x) => {
    const i = FSYS.indexOf(frole(x));
    return i < 0 ? 50 : i;
  };
  const ps = (x) => {
    const i = o.indexOf(x.id);
    return i < 0 ? 1e4 : i;
  };
  const cmp = (a, b) => rk(a) - rk(b) || ps(a) - ps(b) || fnm(a).localeCompare(fnm(b), "ru");
  const out = [];
  const walk = (p, d, h) =>
    (kids[p] || []).sort(cmp).forEach((x) => {
      const hh = h || hid.has(x.id);
      x.depth = d;
      x.hid = hh;
      if (all || !hh) out.push(x);
      walk(x.id, d + 1, hh);
    });
  walk("", 0, false);
  return out;
}
const fIcon = (x, fp) => ((fp && fp.i) || {})[x.id] || FICON[frole(x)] || "folder";
const fColor = (x, fp) => FCOL[((fp && fp.c) || {})[x.id]] || "";
const ownFolder = (x) => !x.role && x.id !== "@flagged" && frole(x) !== "snoozed";

// Цвет и значок папки
function fstyleSheet(f, fp, done) {
  let c = ((fp && fp.c) || {})[f.id] || "",
    i = ((fp && fp.i) || {})[f.id] || "";
  const m = sheet(
    "<h3>" +
      ic("folder") +
      " " +
      e(fnm(f)) +
      '</h3><div class="lbl">Цвет</div><div class="fcols">' +
      '<button data-c="" class="fc0" title="Без цвета" aria-label="Без цвета">' +
      ic("x") +
      "</button>" +
      Object.keys(FCOL)
        .map((k) => '<button data-c="' + k + '" style="--fc:' + FCOL[k] + '" title="' + FCOLN[k] + '" aria-label="' + FCOLN[k] + '"></button>')
        .join("") +
      '</div><div class="lbl">Значок</div><div class="fics">' +
      FICS.map((k) => '<button data-i="' + k + '" aria-label="Значок">' + ic(k) + "</button>").join("") +
      '</div><div class="btns"><button id="fss">' +
      ic("check") +
      "Сохранить</button></div>",
  );
  const mark = () => {
    m.querySelectorAll("[data-c]").forEach((b) => b.classList.toggle("on", b.dataset.c === c));
    m.querySelectorAll("[data-i]").forEach((b) => {
      b.classList.toggle("on", b.dataset.i === (i || "folder"));
      b.style.color = FCOL[c] || "";
    });
  };
  m.querySelectorAll("[data-c]").forEach(
    (b) =>
      (b.onclick = () => {
        c = b.dataset.c;
        hap("s");
        mark();
      }),
  );
  m.querySelectorAll("[data-i]").forEach(
    (b) =>
      (b.onclick = () => {
        i = b.dataset.i === "folder" ? "" : b.dataset.i;
        hap("s");
        mark();
      }),
  );
  mark();
  m.querySelector("#fss").onclick = async () => {
    try {
      const r = await call("myfpref", { op: "set", id: f.id, c: c, i: i });
      m.close();
      hap("s");
      done(r.fp);
    } catch (x) {
      fail(x);
    }
  };
}

// «Напомнить позже»: письма уходят в «Отложено» и в срок возвращаются во «Входящие»
function snoozeAsk(ids, done) {
  laterSheet(async (ts) => {
    try {
      const r = await call("mysnooze", { ids: ids, at: Math.floor(ts / 1000) });
      hap("s");
      toast(r.message.replace("в срок", whenTxt(ts)));
      if (done) done();
    } catch (x) {
      fail(x);
    }
  }, "snz");
}

// Заблокировать отправителя: новые письма от него — сразу в «Спам»
async function blockSender(addr, done) {
  addr = String(addr || "")
    .trim()
    .toLowerCase();
  if (!addr) return toast("Адрес отправителя неизвестен", true);
  if (!(await ask("Заблокировать " + addr + "? Его новые письма будут сразу уходить в «Спам». Снять блокировку — в «Профиль» → «Почта» → «Правила для входящих»."))) return;
  try {
    const r = await call("myrule", { op: "add", kind: "from", v: addr, act: "block" });
    hap("s");
    toast(r.message);
    if (done) done();
  } catch (x) {
    fail(x);
  }
}

// Отписка: https — страница отправителя, mailto — готовое письмо
async function unsubGo(u) {
  u = String(u || "");
  if (/^https:/i.test(u)) {
    if (!(await ask("Открыть страницу отписки отправителя? Обычно отписка срабатывает сразу или после одной кнопки."))) return;
    if (INMAX()) openLink(u);
    else window.open(u, "_blank", "noopener");
    return;
  }
  const mm = /^mailto:([^?]+)(?:\?(.*))?$/i.exec(u);
  if (!mm) return toast("Ссылка отписки непонятная", true);
  const qs = new URLSearchParams(mm[2] || "");
  compose({ to: decodeURIComponent(mm[1]), subj: qs.get("subject") || "unsubscribe", text: qs.get("body") || "unsubscribe" });
}

// Адресная книга: свои контакты; они первыми подсказываются при вводе адреса
async function bookSheet(pre) {
  let L;
  try {
    L = (await call("mybook", { op: "list" })).list || [];
  } catch (x) {
    return fail(x);
  }
  const row = (c) =>
    '<div class="li" style="cursor:default">' +
    avatar(c.n || c.e, c.e) +
    '<div class="t"><div class="a">' +
    e(c.n || c.e) +
    "</div>" +
    (c.n ? '<div class="muted">' + e(c.e) + "</div>" : "") +
    '</div><button class="sec ib" data-bw="' +
    e(c.e) +
    '" data-bn="' +
    e(c.n || "") +
    '" title="Написать" aria-label="Написать">' +
    ic("pen") +
    '</button><button class="sec ib dz" data-bd="' +
    e(c.e) +
    '" title="Удалить" aria-label="Удалить">' +
    ic("trash") +
    "</button></div>";
  const list = () => (L.length ? L.map(row).join("") : '<div class="esm">' + empty("user", "Адресная книга пуста", "Адреса из книги первыми подсказываются, когда вы пишете письмо.") + "</div>");
  const m = sheet(
    "<h3>" +
      ic("user") +
      ' Адресная книга</h3><div class="list" id="bkl">' +
      list() +
      '</div><div class="rform"><div class="lbl">Новый контакт</div>' +
      '<input id="bkn" maxlength="80" placeholder="Имя"><input id="bke" inputmode="email" autocapitalize="off" spellcheck="false" maxlength="120" placeholder="адрес@почта.ру">' +
      '<div class="btns"><button id="bka">' +
      ic("plus") +
      "Сохранить</button></div></div>" +
      '<div class="rform"><div class="lbl">Загрузить контакты</div><div class="muted">Файл vCard (.vcf) или CSV. <b>Gmail:</b> contacts.google.com → «Экспортировать» → vCard или Google CSV. <b>Яндекс:</b> Почта → «Контакты» → «⋯» → «Сохранить контакты в файл». <b>iPhone:</b> iCloud.com → «Контакты» → выбрать все → «Экспортировать vCard». <b>Outlook:</b> «Люди» → «Управление» → «Экспорт контактов».</div>' +
      '<div class="btns"><label class="btn sec" for="bkf">' +
      ic("clip") +
      'Выбрать файл</label><input type="file" id="bkf" accept=".vcf,.vcard,.csv,text/vcard,text/x-vcard,text/csv" hidden></div><div class="muted" id="bki"></div></div>',
  );
  m.querySelector("#bkf").onchange = async (ev) => {
    const f = ev.target.files && ev.target.files[0],
      st = m.querySelector("#bki");
    ev.target.value = "";
    if (!f) return;
    if (f.size > 8 * 1048576) return toast("Файл больше 8 МБ", true);
    let c;
    try {
      c = bookParse(await bookRead(f));
    } catch (x) {
      return toast("Не удалось прочитать файл", true);
    }
    if (!c.length) return toast("В файле не нашлось адресов почты", true);
    if (
      !(await ask("Загрузить " + c.length + " " + plural(c.length, "адрес", "адреса", "адресов") + "? Уже записанные в книге не изменятся, у них только дополнится пустое имя.", { ok: "Загрузить" }))
    )
      return;
    let add = 0,
      upd = 0,
      skip = 0;
    try {
      for (let i = 0; i < c.length && i < 3000; i += 300) {
        st.textContent = "Загружаю… " + Math.min(i + 300, c.length) + " из " + c.length;
        const r = await call("mybook", { op: "import", list: c.slice(i, i + 300) });
        add += r.add || 0;
        upd += r.upd || 0;
        skip += r.skip || 0;
      }
      st.textContent = "";
      toast("Добавлено: " + add + (upd ? ", дополнено имён: " + upd : "") + (skip ? ", пропущено: " + skip : ""));
      L = (await call("mybook", { op: "list" })).list || [];
      m.querySelector("#bkl").innerHTML = list();
      bind();
    } catch (x) {
      st.textContent = "";
      fail(x);
    }
  };
  if (pre) {
    m.querySelector("#bkn").value = pre.n || "";
    m.querySelector("#bke").value = pre.e || "";
  }
  const bind = () => {
    m.querySelectorAll("[data-bw]").forEach(
      (b) =>
        (b.onclick = () => {
          m.close();
          compose({ to: b.dataset.bn ? b.dataset.bn.replace(/[<>",;]/g, "") + " <" + b.dataset.bw + ">" : b.dataset.bw });
        }),
    );
    m.querySelectorAll("[data-bd]").forEach(
      (b) =>
        (b.onclick = async () => {
          try {
            await call("mybook", { op: "del", e: b.dataset.bd });
            L = L.filter((x) => x.e !== b.dataset.bd);
            m.querySelector("#bkl").innerHTML = list();
            bind();
            hap("s");
          } catch (x) {
            fail(x);
          }
        }),
    );
  };
  bind();
  m.querySelector("#bka").onclick = async () => {
    const n = m.querySelector("#bkn").value.trim(),
      a = m.querySelector("#bke").value.trim(),
      b = m.querySelector("#bka");
    if (!a) return toast("Введите адрес", true);
    b.disabled = true;
    try {
      const r = await call("mybook", { op: "add", e: a, n: n });
      toast(r.message);
      L = L.filter((x) => x.e !== a.toLowerCase()).concat([{ e: a.toLowerCase(), n: n }]);
      m.querySelector("#bkl").innerHTML = list();
      bind();
      m.querySelector("#bkn").value = "";
      m.querySelector("#bke").value = "";
    } catch (x) {
      fail(x);
    } finally {
      b.disabled = false;
    }
  };
}

// Файл контактов: UTF-8, а если в нём «кракозябры» — Windows-1251 (старые выгрузки Outlook и Яндекса)
async function bookRead(f) {
  const b = await f.arrayBuffer();
  let t = new TextDecoder("utf-8").decode(b);
  if (/\uFFFD/.test(t)) {
    try {
      t = new TextDecoder("windows-1251").decode(b);
    } catch (x) {
      /* нет такой кодировки */
    }
  }
  return t.replace(/^\uFEFF/, "");
}
// vCard (Gmail, Яндекс, iPhone, Android) или CSV (Google CSV, Outlook, Яндекс) → [{e, n}]
function bookParse(t) {
  const out = [],
    seen = new Set();
  const put = (e0, n) => {
    const e1 = String(e0 || "")
      .trim()
      .toLowerCase()
      .replace(/^mailto:/, "");
    if (/^[^@\s<>",;]+@[a-z0-9.-]+\.[a-z0-9-]{2,}$/.test(e1) && !seen.has(e1)) {
      seen.add(e1);
      out.push({
        e: e1,
        n: String(n || "")
          .replace(/\s+/g, " ")
          .trim()
          .slice(0, 80),
      });
    }
  };
  if (/BEGIN:VCARD/i.test(t)) {
    const qp = (s) => {
      try {
        return decodeURIComponent(s.replace(/=\r?\n/g, "").replace(/=([0-9A-F]{2})/gi, "%$1"));
      } catch (x) {
        return s;
      }
    };
    const lines = t
      .replace(/\r\n|\r/g, "\n")
      .replace(/\n[ \t]/g, "")
      .split("\n");
    let n = "",
      fn = "",
      em = [];
    for (const l of lines) {
      const i = l.indexOf(":");
      if (i < 0) continue;
      const k = l.slice(0, i).toUpperCase(),
        v0 = l.slice(i + 1),
        v = /QUOTED-PRINTABLE/.test(k) ? qp(v0) : v0;
      const un = (s) => s.replace(/\\([,;nN\\])/g, (x, c) => (c === "n" || c === "N" ? " " : c));
      if (k === "BEGIN") {
        n = "";
        fn = "";
        em = [];
      } else if (/^(ITEM\d+\.)?FN\b/.test(k)) fn = un(v);
      else if (/^(ITEM\d+\.)?N\b/.test(k)) {
        const p = v.split(";").map(un);
        n = [p[1], p[2], p[0]].filter(Boolean).join(" ");
      } else if (/^(ITEM\d+\.)?EMAIL\b/.test(k)) em.push(v.trim());
      else if (k === "END") {
        em.forEach((x) => put(x, fn || n));
        em = [];
      }
    }
    return out;
  }
  // CSV: разделитель — запятая или точка с запятой, поля в кавычках
  const sep = (t.split("\n")[0].match(/;/g) || []).length > (t.split("\n")[0].match(/,/g) || []).length ? ";" : ",";
  const rows = [];
  let row = [],
    f = "",
    q = false;
  for (let i = 0; i < t.length; i++) {
    const ch = t[i];
    if (q) {
      if (ch === '"') {
        if (t[i + 1] === '"') {
          f += '"';
          i++;
        } else q = false;
      } else f += ch;
    } else if (ch === '"') q = true;
    else if (ch === sep) {
      row.push(f);
      f = "";
    } else if (ch === "\n" || ch === "\r") {
      if (ch === "\r" && t[i + 1] === "\n") i++;
      row.push(f);
      rows.push(row);
      row = [];
      f = "";
    } else f += ch;
  }
  if (f || row.length) {
    row.push(f);
    rows.push(row);
  }
  if (rows.length < 2) return out;
  const h = rows[0].map((x) => x.trim().toLowerCase());
  const col = (re) => h.findIndex((x) => re.test(x));
  const ce = h.map((x, i) => (/e-?mail|почт|адрес эл/.test(x) && !/type|тип|label|метка/.test(x) ? i : -1)).filter((i) => i >= 0);
  const cn = col(/^(name|display name|отображаемое имя|имя и фамилия|полное имя|full name)$/),
    cf = col(/^(first name|given name|имя)$/),
    cl = col(/^(last name|family name|фамилия)$/);
  for (const r of rows.slice(1)) {
    const nm = cn >= 0 && r[cn] ? r[cn] : [cf >= 0 ? r[cf] : "", cl >= 0 ? r[cl] : ""].filter(Boolean).join(" ");
    const es = ce.length ? ce.map((i) => r[i] || "") : r.filter((x) => /@/.test(x));
    es.forEach((x) =>
      String(x)
        .split(/\s*:::\s*|[\s,;]+/)
        .forEach((y) => put(y, nm)),
    );
  }
  return out;
}

// Мои рассылки: кто присылает, сколько, отписаться или заблокировать
async function subsPage() {
  if (PREVIEW) return toast(NOPV, true);
  const sk = skPage(SK.card(6), "Мои рассылки");
  let L;
  try {
    L = (await call("mysubs")).list || [];
  } catch (x) {
    sk.close(true);
    return fail(x);
  }
  if (sk.gone()) return;
  sk.close(true);
  const row = (s, i) =>
    '<div class="li sbs" style="cursor:default">' +
    avatar(s.n || s.e, s.e) +
    '<div class="t"><div class="a">' +
    e(s.n || s.e) +
    '</div><div class="muted">' +
    (s.n ? e(s.e) + " · " : "") +
    s.c +
    " " +
    plural(s.c, "письмо", "письма", "писем") +
    " · последнее " +
    ago(isoTs(s.ts)) +
    (s.b ? " · заблокирован" : "") +
    "</div>" +
    '<div class="btns" style="margin-top:6px">' +
    (s.u ? '<button class="sec" data-su="' + i + '">' + ic("x") + "Отписаться</button>" : "") +
    (s.b ? '<button class="sec" data-sub="' + i + '">' + ic("check") + "Разблокировать</button>" : '<button class="sec" data-sb="' + i + '">' + ic("ban") + "В «Спам»</button>") +
    "</div></div></div>";
  const pg = page(
    '<div class="card"><h2>' +
      ic("news") +
      " Рассылки: " +
      L.length +
      '</h2><div class="muted" style="margin:-4px 0 8px">Отправители писем с кнопкой отписки — по последним 400 письмам. Заблокированные сразу попадают в «Спам».</div><div class="list" id="sbl">' +
      (L.length ? L.map(row).join("") : empty("news", "Рассылок не найдено", "Здесь появятся магазины, сервисы и новостные письма, от которых можно отписаться.")) +
      "</div></div>",
    "Мои рассылки",
  );
  const draw = () => {
    pg.querySelector("#sbl").innerHTML = L.map(row).join("");
    bind();
  };
  const bind = () => {
    pg.querySelectorAll("[data-su]").forEach((b) => (b.onclick = () => unsubGo(L[+b.dataset.su].u)));
    pg.querySelectorAll("[data-sb]").forEach(
      (b) =>
        (b.onclick = () => {
          const s = L[+b.dataset.sb];
          blockSender(s.e, () => {
            s.b = true;
            draw();
          });
        }),
    );
    pg.querySelectorAll("[data-sub]").forEach(
      (b) =>
        (b.onclick = async () => {
          const s = L[+b.dataset.sub];
          try {
            const rl = ((await call("myrules")).rules || []).filter((r) => r.act === "block" && s.e.indexOf(r.v) >= 0);
            for (const r of rl) await call("myrule", { op: "del", id: r.id });
            s.b = false;
            draw();
            toast("Блокировка снята");
          } catch (x) {
            fail(x);
          }
        }),
    );
  };
  bind();
}
