async function rulesSheet(after, pre) {
  let R, F;
  try {
    [R, F] = await Promise.all([call("myrules"), call("myfolders")]);
  } catch (x) {
    return fail(x);
  }
  const fl = F.folders.filter((x) => !["drafts", "sent", "trash", "junk"].includes(x.role));
  const fn = (id) => {
    const f = F.folders.find((x) => x.id === id);
    return f ? fnm(f) : "папку";
  };
  const list = () =>
    R.rules.length
      ? R.rules
          .map(
            (r) =>
              '<div class="li" style="cursor:default"><span class="tic">' +
              ic(r.kind === "subj" ? "tag" : "user") +
              '</span><div class="t"><div class="a">' +
              (r.kind === "subj" ? "Тема" : "Отправитель") +
              " содержит «" +
              e(r.v) +
              '»</div><div class="muted">→ ' +
              (r.act === "move" ? "в «" + e(fn(r.to)) + "»" : RACT[r.act] || "") +
              '</div></div><button class="sec ib dz" data-rd="' +
              e(r.id) +
              '" title="Удалить" aria-label="Удалить">' +
              ic("trash") +
              "</button></div>",
          )
          .join("")
      : '<div class="esm">' + empty("sliders", "Правил пока нет", "Например: письма от «shop.ru» — в папку «Магазины», с темой «Отчёт» — отметить важным.", "", "empty-rules") + "</div>";
  const m = sheet(
    "<h3>" +
      ic("sliders") +
      ' Правила для входящих</h3><div id="rlist">' +
      list() +
      "</div>" +
      '<div class="rform"><div class="lbl">Новое правило</div><div class="seg fit" id="rk"><button class="on" data-k="from">Отправитель</button><button data-k="subj">Тема</button></div>' +
      '<input id="rv" maxlength="120" placeholder="содержит: адрес, домен или слово" autocapitalize="off" spellcheck="false">' +
      '<select id="ra" data-t="Что сделать"><option value="move">Переложить в папку</option><option value="read">Отметить прочитанным</option><option value="flag">Отметить важным</option><option value="trash">Сразу в корзину</option></select>' +
      '<select id="rt" data-t="Папка">' +
      fl.map((x) => '<option value="' + e(x.id) + '">' + e(fnm(x)) + "</option>").join("") +
      "</select>" +
      '<div class="btns"><button id="radd">' +
      ic("plus") +
      'Добавить правило</button></div><div class="muted">Правила срабатывают для новых писем и в почтовых программах тоже.</div></div>',
  );
  let K = "from";
  const A = m.querySelector("#ra"),
    T = m.querySelector("#rt");
  m.querySelectorAll("#rk button").forEach(
    (b) =>
      (b.onclick = () => {
        K = b.dataset.k;
        m.querySelectorAll("#rk button").forEach((x) => x.classList.toggle("on", x === b));
        m.querySelector("#rv").placeholder = K === "subj" ? "тема содержит слово или фразу" : "содержит: адрес, домен или слово";
      }),
  );
  A.onchange = () => {
    T.hidden = A.value !== "move";
  };
  if (pre) {
    if (pre.act) A.value = pre.act;
    if (pre.to) T.value = pre.to;
    if (pre.kind) m.querySelector('#rk [data-k="' + pre.kind + '"]').click();
    if (pre.v) m.querySelector("#rv").value = pre.v;
    A.onchange();
    setTimeout(() => m.querySelector("#rv").focus(), 300);
  }
  const bindDel = () =>
    m.querySelectorAll("[data-rd]").forEach(
      (b) =>
        (b.onclick = async () => {
          if (!(await ask("Удалить это правило?"))) return;
          try {
            const r = await call("myrule", { op: "del", id: b.dataset.rd });
            toast(r.message);
            R = await call("myrules");
            m.querySelector("#rlist").innerHTML = list();
            bindDel();
            if (after) after();
          } catch (x) {
            fail(x);
          }
        }),
    );
  bindDel();
  m.querySelector("#radd").onclick = async () => {
    const v = m.querySelector("#rv").value.trim(),
      b = m.querySelector("#radd");
    if (!v) return toast("Укажите, что искать", true);
    if (A.value === "move" && !T.value) return toast("Выберите папку", true);
    b.disabled = true;
    try {
      const r = await call("myrule", { op: "add", kind: K, v: v, act: A.value, to: T.value });
      toast(r.message);
      hap("n", "success");
      m.querySelector("#rv").value = "";
      R = await call("myrules");
      m.querySelector("#rlist").innerHTML = list();
      bindDel();
      if (after) after();
    } catch (x) {
      fail(x);
    } finally {
      b.disabled = false;
    }
  };
}
// Подсказки адресов под полем «Кому»: последний адрес после запятой ищется по имени и адресу
function acBind(inp, list, o) {
  o = o || {};
  const dd = document.createElement("div");
  dd.className = "acl";
  dd.hidden = true;
  (o.after || inp.closest("label") || inp).after(dd);
  let M = [];
  const tok = () => {
    const v = inp.value,
      i = v.lastIndexOf(",");
    return {
      pre: i >= 0 ? v.slice(0, i + 1) + " " : "",
      q: v
        .slice(i + 1)
        .trim()
        .toLowerCase(),
    };
  };
  const pick = (c) => {
    if (o.pick) {
      dd.hidden = true;
      o.pick(c);
      return inp.focus();
    }
    const t = tok();
    inp.value = t.pre + (c.n ? c.n.replace(/[<>",;]/g, "") + " <" + c.e + ">" : c.e) + ", ";
    dd.hidden = true;
    inp.dispatchEvent(new Event("input"));
    inp.focus();
  };
  const show = () => {
    const L = list() || [],
      t = tok(),
      have = inp.value.toLowerCase();
    if (!t.q) {
      dd.hidden = true;
      return;
    }
    M = L.filter((c) => (c.e.indexOf(t.q) >= 0 || (c.n || "").toLowerCase().indexOf(t.q) >= 0) && !(o.has && o.has(c.e)) && have.indexOf(c.e + ">,") < 0 && have.indexOf(c.e + ",") < 0).slice(0, 5);
    if (!M.length || (M.length === 1 && M[0].e === t.q)) {
      dd.hidden = true;
      return;
    }
    dd.innerHTML = M.map((c, i) => '<button type="button" data-i="' + i + '"><b>' + e(c.n || c.e) + "</b>" + (c.n ? "<small>" + e(c.e) + "</small>" : "") + "</button>").join("");
    dd.hidden = false;
    dd.querySelectorAll("button").forEach((b) =>
      b.addEventListener("pointerdown", (ev) => {
        ev.preventDefault();
        pick(M[+b.dataset.i]);
      }),
    );
  };
  inp.addEventListener("input", show);
  inp.addEventListener("keydown", (ev) => {
    if ((ev.key === "Enter" || ev.key === "Tab") && !dd.hidden && M.length) {
      ev.preventDefault();
      pick(M[0]);
    } else if (ev.key === "Escape") dd.hidden = true;
  });
  inp.addEventListener("blur", () => setTimeout(() => (dd.hidden = true), 150));
}
// «сегодня в 18:00», «завтра в 9:00», «пн, 22.12 в 9:00»
function whenTxt(ms) {
  const d = new Date(ms),
    n = new Date(),
    hm = d.getHours() + ":" + String(d.getMinutes()).padStart(2, "0");
  const day = (x) => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime();
  const dd = Math.round((day(d) - day(n)) / 864e5);
  if (dd === 0) return "сегодня в " + hm;
  if (dd === 1) return "завтра в " + hm;
  if (dd === 2) return "послезавтра в " + hm;
  return ["вс", "пн", "вт", "ср", "чт", "пт", "сб"][d.getDay()] + ", " + String(d.getDate()).padStart(2, "0") + "." + String(d.getMonth() + 1).padStart(2, "0") + " в " + hm;
}
// Выбор времени: «Отправить позже» (kind пусто) или «Напомнить позже» (kind = "snz")
function laterSheet(cb, kind) {
  const snz = kind === "snz",
    maxD = snz ? 90 : 30;
  const now = new Date(),
    at = (dd, h) => {
      const d = new Date(now.getFullYear(), now.getMonth(), now.getDate() + dd, h, 0, 0);
      return d.getTime();
    };
  const opts = [];
  if (now.getHours() < 17) opts.push(["Сегодня вечером", at(0, 18)]);
  opts.push(["Завтра утром", at(1, 9)]);
  if (!snz) opts.push(["Завтра днём", at(1, 14)]);
  const toSat = (6 - now.getDay() + 7) % 7;
  if (snz && toSat > 1) opts.push(["В выходные", at(toSat, 10)]);
  const toMon = (8 - now.getDay()) % 7 || 7;
  if (toMon > 1) opts.push(["В понедельник", at(toMon, 9)]);
  if (snz) opts.push(["Через неделю", at(7, 9)]);
  const iso = (t) => {
    const d = new Date(t - new Date(t).getTimezoneOffset() * 6e4);
    return d.toISOString().slice(0, 16);
  };
  const m = sheet(
    "<h3>" +
      ic("clock") +
      (snz ? " Напомнить позже" : " Отправить позже") +
      '</h3><div class="whn">' +
      opts
        .slice(0, 4)
        .map((x, i) => '<button class="sec" data-w="' + i + '"><b>' + x[0] + "</b><small>" + whenTxt(x[1]) + "</small></button>")
        .join("") +
      "</div>" +
      '<div class="lbl">Своё время</div><input type="datetime-local" id="wdt" min="' +
      iso(Date.now() + 120000) +
      '" max="' +
      iso(Date.now() + maxD * 864e5) +
      '" value="' +
      iso(at(1, 9)) +
      '">' +
      '<div class="btns"><button id="wok">' +
      ic("clock") +
      (snz ? "Напомнить" : "Запланировать") +
      '</button></div><p class="muted">' +
      (snz
        ? "Письмо спрячется в папку «Отложено» и в срок вернётся во «Входящие» непрочитанным; если ящик привязан к MAX — бот напомнит."
        : "Письмо полежит в «Черновиках» и уйдёт само, даже если телефон выключен. Отменить можно в «Почте» → «Запланированные».") +
      "</p>",
  );
  m.querySelectorAll("[data-w]").forEach(
    (b) =>
      (b.onclick = () => {
        m.close();
        cb(opts[+b.dataset.w][1]);
      }),
  );
  m.querySelector("#wok").onclick = () => {
    const v = m.querySelector("#wdt").value,
      t = v ? new Date(v).getTime() : 0;
    if (!t || t < Date.now() + 60000) return toast("Выберите время позже, чем сейчас", true);
    if (t > Date.now() + maxD * 864e5) return toast(snz ? "Не дальше чем через три месяца" : "Не дальше чем через месяц", true);
    m.close();
    cb(t);
  };
}
// Запланированные письма: отправить сейчас или отменить
async function schedSheet(after) {
  let r;
  try {
    r = await call("mysched");
  } catch (x) {
    return fail(x);
  }
  const L = r.list || [];
  const m = sheet(
    "<h3>" +
      ic("clock") +
      ' Запланированные</h3><div class="list">' +
      (L.length
        ? L.map(
            (x) =>
              '<div class="li sli" style="cursor:default"><span class="tic">' +
              ic("clock") +
              '</span><div class="t"><div class="a">' +
              e(x.subj || "без темы") +
              '</div><div class="muted">' +
              e(x.to) +
              " · " +
              whenTxt(x.at * 1000) +
              "</div>" +
              '<div class="btns" style="margin-top:6px"><button class="sec" data-sn="' +
              e(x.id) +
              '">' +
              ic("send") +
              'Отправить сейчас</button><button class="sec" data-sx="' +
              e(x.id) +
              '">' +
              ic("x") +
              "Отменить</button></div></div></div>",
          ).join("")
        : empty("clock", "Ничего не запланировано", "Нажмите " + ic("clock") + " рядом с «Отправить», чтобы письмо ушло позже.")) +
      "</div>",
  );
  const act = async (id, op, b) => {
    b.disabled = true;
    try {
      const x = await call("myschedx", { id: id, op: op });
      toast(x.message);
      m.close();
      if (after) after();
    } catch (y) {
      fail(y);
      b.disabled = false;
    }
  };
  m.querySelectorAll("[data-sn]").forEach((b) => (b.onclick = () => act(b.dataset.sn, "now", b)));
  m.querySelectorAll("[data-sx]").forEach(
    (b) =>
      (b.onclick = async () => {
        if (await ask("Отменить отправку? Письмо останется в «Черновиках».")) act(b.dataset.sx, "cancel", b);
      }),
  );
}
// Название папки: новая или переименование
function folderName(title, val, cb) {
  const s = sheet(
    "<h3>" +
      ic("folder") +
      " " +
      e(title) +
      '</h3><input id="fnm" maxlength="60" placeholder="Например: Работа, Счета, Семья"><div class="btns"><button id="fns">' +
      ic("check") +
      "Сохранить</button></div>",
  );
  const i = s.querySelector("#fnm"),
    b = s.querySelector("#fns");
  i.value = val || "";
  setTimeout(() => i.focus(), 300);
  i.onkeydown = (ev) => {
    if (ev.key === "Enter") b.click();
  };
  b.onclick = async () => {
    const v = i.value.trim();
    if (!v) return toast("Введите название", true);
    b.disabled = true;
    try {
      await cb(v);
      s.close();
    } catch (x) {
      fail(x);
      b.disabled = false;
    }
  };
}
// «В папку…»: выбрать, куда перенести письмо
async function moveSheet(id, done, pickTo) {
  let fl,
    fp = {};
  try {
    const r = await call("myfolders");
    fp = r.fp || {};
    fl = folderTree(r.folders, fp).filter((x) => !["drafts", "sent", "junk", "trash"].includes(x.role));
  } catch (x) {
    return fail(x);
  }
  const m = sheet(
    "<h3>" +
      ic("folder") +
      ' В папку</h3><div class="list">' +
      fl
        .map(
          (x) =>
            '<div class="li' +
            (x.depth ? " fd" + Math.min(x.depth, 3) : "") +
            '" data-to="' +
            e(x.id) +
            '" data-tn="' +
            e(fnm(x)) +
            '"><span class="tic"' +
            (fColor(x, fp) ? ' style="--c:' + fColor(x, fp) + '"' : "") +
            ">" +
            ic(fIcon(x, fp)) +
            '</span><div class="t"><div class="a">' +
            e(fnm(x)) +
            '</div><div class="muted">' +
            x.total +
            " " +
            plural(x.total, "письмо", "письма", "писем") +
            "</div></div>" +
            ic("chev", "chev") +
            "</div>",
        )
        .join("") +
      '</div><div class="btns"><button class="sec" id="mvn">' +
      ic("plus") +
      "Новая папка</button></div>",
  );
  const mv = async (to, nm) => {
    if (pickTo) {
      m.close();
      return pickTo(to, nm);
    }
    try {
      await call("mymailact", { id: id, op: "move", to: to });
      m.close();
      hap("s");
      toast("Перенесено в «" + nm + "»");
      if (done) done();
    } catch (x) {
      fail(x);
    }
  };
  m.querySelectorAll("[data-to]").forEach((r) => (r.onclick = () => mv(r.dataset.to, r.dataset.tn)));
  m.querySelector("#mvn").onclick = () =>
    folderName("Новая папка", "", async (v) => {
      await call("myfolder", { op: "add", name: v });
      const f = (await call("myfolders")).folders.find((x) => !x.role && x.name.toLowerCase() === v.toLowerCase());
      if (f) await mv(f.id, f.name);
      else m.close();
    });
}
// Устройства: отдельный пароль на каждое
function addDevice(after) {
  const m = sheet(
    "<h3>" +
      ic("phone") +
      ' Новое устройство</h3><p class="muted">Отдельный пароль для телефона или программы. Если устройство потеряется — удалите его пароль, основной менять не придётся.</p>' +
      '<input id="dv" placeholder="Например: iPhone, рабочий ноутбук" maxlength="60"><div class="btns"><button id="dva">' +
      ic("plus") +
      "Создать пароль</button></div>",
  );
  m.querySelector("#dva").onclick = async () => {
    const b = m.querySelector("#dva");
    b.disabled = true;
    try {
      const r = await call("myapp", { desc: m.querySelector("#dv").value.trim() });
      m.close();
      secretSheet("Пароль для устройства", myBox(), r.password, "Вставьте его в почтовую программу вместо основного пароля. Показывается один раз.");
      if (after) after();
    } catch (x) {
      fail(x);
      b.disabled = false;
    }
  };
}
function askAdmin() {
  const m = sheet(
    "<h3>" +
      ic("bell") +
      ' Написать администратору</h3><div class="chat" id="qch"></div><p class="muted">Опишите, что случилось: не приходит почта, не входит на телефоне, нужен ещё ящик… ' +
      (ME.web ? "Ответ появится здесь и придёт письмом на ваш ящик." : "Ответ придёт в MAX и появится здесь.") +
      '</p><textarea id="qt" rows="5" maxlength="1500" placeholder="Например: с утра не отправляются письма с телефона"></textarea><div class="btns"><button id="qs">' +
      ic("send") +
      "Отправить</button></div>",
  );
  m.querySelector("#qs").onclick = async () => {
    const t = m.querySelector("#qt").value.trim();
    if (!t) return toast("Напишите, что случилось", true);
    const b = m.querySelector("#qs");
    b.disabled = true;
    try {
      await call("myask", { text: t });
      m.close();
      toast(ME.web ? "Отправлено — ответ появится здесь и придёт письмом" : "Отправлено — ответ придёт в MAX и появится здесь");
    } catch (x) {
      fail(x);
      b.disabled = false;
    }
  };
  if (PREVIEW) return;
  call("mychat")
    .then((r) => {
      const ms = (r && r.msgs) || [],
        c = m.querySelector("#qch");
      if (!ms.length || !c) return;
      c.innerHTML = ms
        .map((x) => '<div class="' + (x.f === "a" ? "ba" : "bu") + '"><div class="bt">' + e(x.t) + '</div><div class="bm">' + (x.f === "a" ? "Администратор · " : "") + ago(x.ts) + "</div></div>")
        .join("");
      c.scrollTop = c.scrollHeight;
      const t = $("#mh small");
      if (t) t.textContent = "задать вопрос";
      const n = $("#myans");
      if (n) n.remove();
    })
    .catch(() => null);
}
// QR-код в шторке: kind — profile | android | vcard
async function qrShow(kind, title, text, extra) {
  let r;
  try {
    r = await call("myqr", { kind: kind });
  } catch (x) {
    return fail(x);
  }
  const svg = String(r.svg || ""),
    i = svg.indexOf("<svg");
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
const IMPP = [
  [
    "yandex",
    "Яндекс",
    "https://id.yandex.ru/security/app-passwords",
    "Яндекс ID → «Безопасность» → «Пароли приложений» → «Почта». И в Почте: «Все настройки» → «Почтовые программы» → включите «С сервера imap.yandex.ru».",
  ],
  ["mailru", "Mail.ru", "https://account.mail.ru/user/2-step-auth/passwords/", "«Настройки» → «Безопасность» → «Пароли для внешних приложений» → «Добавить», доступ — «IMAP/SMTP»."],
  [
    "gmail",
    "Gmail",
    "https://myaccount.google.com/apppasswords",
    "Нужна двухэтапная проверка. Затем «Аккаунт Google» → «Пароли приложений» → создайте пароль. «Вся почта» не переносится — она дублирует папки.",
  ],
  ["other", "Другой", "", "Подойдёт любая почта с доступом по IMAP (порт 993, SSL). Адрес сервера есть в справке вашей почты — обычно imap.домен."],
];
async function impSheet(after) {
  let st = null;
  try {
    st = (await call("myimport")).imp;
  } catch (x) {
    st = null;
  }
  let tm = 0;
  const m = sheet('<div class="imp" id="impb"></div>');
  const body = m.querySelector("#impb");
  const prog = (s) => {
    const p = s.t ? Math.min(100, Math.round((s.n * 100) / s.t)) : 0;
    body.innerHTML =
      "<h3>" +
      ic("down") +
      ' Переношу почту</h3><p class="muted">Из ' +
      e(s.from) +
      " → " +
      e(myBox()) +
      '</p><div class="pbar"><i style="width:' +
      (s.t ? p : 8) +
      '%"></i></div><div class="muted">' +
      (s.t ? s.n + " из " + s.t + " · " + p + "%" : "Готовлюсь… считаю письма") +
      "</div>" +
      '<p class="muted">Можно закрыть — перенос идёт на сервере. Когда закончится, бот напишет в MAX.</p>';
  };
  const poll = async () => {
    if (!document.body.contains(body)) return;
    try {
      st = (await call("myimport")).imp;
    } catch (x) {
      return;
    }
    if (st.st === "run") {
      prog(st);
      tm = setTimeout(poll, 4000);
    } else {
      form();
      if (after) after();
    }
  };
  const form = () => {
    let pv = "yandex";
    const res =
      st && st.st !== "none" && st.st !== "run"
        ? '<div class="card ' +
          (st.st === "ok" ? "st-ok" : "st-bad") +
          '" style="margin:0 0 10px"><div class="status"><span class="ic">' +
          ic(st.st === "ok" ? "check" : "x") +
          "</span><div><b>" +
          (st.st === "ok" ? "Перенесено: " + st.moved + " " + plural(st.moved, "письмо", "письма", "писем") : "Последний перенос не удался") +
          '</b><div class="muted">' +
          (st.st === "ok"
            ? "из " + e(st.from) + " · " + ago(st.ts) + (st.skipped ? " · уже были: " + st.skipped : "") + ". Повторный перенос докачает только новые."
            : e(st.why || "Ошибок: " + st.errs)) +
          "</div></div></div></div>"
        : "";
    body.innerHTML =
      "<h3>" +
      ic("down") +
      " Перенести почту</h3>" +
      res +
      '<div class="prov seg">' +
      IMPP.map((x) => '<button data-pv="' + x[0] + '">' + x[1] + "</button>").join("") +
      "</div>" +
      '<label class="lbl" for="isrv" id="isrvl" hidden>IMAP-сервер</label><input id="isrv" hidden placeholder="imap.firma.ru" autocapitalize="off" spellcheck="false">' +
      '<label class="lbl" for="ilog">Адрес старого ящика</label><input id="ilog" inputmode="email" autocapitalize="off" spellcheck="false" placeholder="ivan@yandex.ru"' +
      (st && st.from ? ' value="' + e(st.from) + '"' : "") +
      ">" +
      '<label class="lbl" for="ipw">Пароль приложения</label><input id="ipw" type="password" autocomplete="off" placeholder="не обычный пароль">' +
      '<div class="hint" id="ihint"></div>' +
      tgl("iall", "Перенести «Корзину» и «Спам»", "обычно не нужно", false, "trash") +
      '<div class="btns"><button id="igo">' +
      ic("down") +
      "Начать перенос</button></div>" +
      '<p class="muted">Письма копируются в те же папки, в старом ящике ничего не удаляется. Повтор не создаёт дублей. Пароль не сохраняется.</p>';
    const setPv = (k) => {
      pv = k;
      const x = IMPP.find((y) => y[0] === k);
      body.querySelectorAll("[data-pv]").forEach((b) => b.classList.toggle("on", b.dataset.pv === k));
      body.querySelector("#isrv").hidden = body.querySelector("#isrvl").hidden = k !== "other";
      body.querySelector("#ihint").innerHTML = "<b>Пароль приложения:</b> " + e(x[3]) + (x[2] ? ' <a href="' + x[2] + '" target="_blank" rel="noopener">Открыть →</a>' : "");
    };
    body.querySelectorAll("[data-pv]").forEach(
      (b) =>
        (b.onclick = () => {
          hap("s");
          setPv(b.dataset.pv);
        }),
    );
    const lg = body.querySelector("#ilog");
    const guess = () => {
      const d = (lg.value.split("@")[1] || "").toLowerCase();
      const k = /^(yandex\.|ya\.ru)/.test(d) ? "yandex" : /^(mail|inbox|list|bk)\.ru$/.test(d) ? "mailru" : /^(gmail|googlemail)\.com$/.test(d) ? "gmail" : "";
      if (k && k !== pv) setPv(k);
    };
    lg.addEventListener("change", guess);
    setPv(pv);
    guess();
    body.querySelector("#igo").onclick = async (ev) => {
      const b = ev.currentTarget;
      if (!lg.value.trim()) {
        toast("Введите адрес старого ящика", true);
        return lg.focus();
      }
      if (!body.querySelector("#ipw").value) {
        toast("Введите пароль приложения", true);
        return body.querySelector("#ipw").focus();
      }
      b.disabled = true;
      try {
        const r = await call("myimport", {
          op: "start",
          host: pv,
          server: body.querySelector("#isrv").value,
          login: lg.value.trim(),
          pass: body.querySelector("#ipw").value,
          all: body.querySelector("[data-tg=iall]").checked,
        });
        st = r.imp;
        hap("n", "success");
        toast("Перенос начался");
        if (st.st === "run") {
          prog(st);
          tm = setTimeout(poll, 4000);
        } else form();
      } catch (x) {
        fail(x);
        b.disabled = false;
      }
    };
  };
  if (st && st.st === "run") {
    prog(st);
    tm = setTimeout(poll, 4000);
  } else form();
  const cl = m.close;
  m.close = () => {
    clearTimeout(tm);
    cl();
  };
}
// Настройки уведомлений о новых письмах
function wpSheet(wp, after) {
  wp = wp || { quiet: "", prev: true, from: "" };
  const Q = [
    ["", "Нет"],
    ["22-7", "22–7"],
    ["23-8", "23–8"],
    ["0-9", "0–9"],
  ];
  let q = Q.some((x) => x[0] === wp.quiet) ? wp.quiet : "";
  const m = sheet(
    "<h3>" +
      ic("bell") +
      " Уведомления о письмах</h3>" +
      '<div class="lbl">Тихие часы — уведомления приходят без звука</div><div class="seg">' +
      Q.map((x) => '<button class="' + (x[0] === q ? "on" : "") + '" data-q="' + x[0] + '">' + x[1] + "</button>").join("") +
      "</div>" +
      tgl("pp", "Только письма от людей", "без рассылок, магазинов и автоматических писем", !!wp.ppl, "user") +
      tgl("pv", "Показывать начало письма", "иначе — только от кого и тема", wp.prev !== false, "eye") +
      '<div class="lbl">Только от этих отправителей</div><textarea id="wf" rows="3" placeholder="boss@firma.ru, @bank.ru, nalog.ru">' +
      e(wp.from || "") +
      "</textarea>" +
      '<div class="muted" style="margin-top:6px">Адреса или домены через запятую. Пусто — обо всех письмах во «Входящих». Спам не присылается.</div><div class="btns"><button id="ws">Сохранить</button></div>',
  );
  m.querySelectorAll("[data-q]").forEach(
    (b) =>
      (b.onclick = () => {
        q = b.dataset.q;
        hap("s");
        m.querySelectorAll("[data-q]").forEach((x) => x.classList.toggle("on", x === b));
      }),
  );
  m.querySelector("#ws").onclick = async () => {
    try {
      await call("mywprefs", { quiet: q, prev: m.querySelector("[data-tg=pv]").checked, ppl: m.querySelector("[data-tg=pp]").checked, from: m.querySelector("#wf").value });
      m.close();
      toast("Сохранено");
      if (after) after();
    } catch (x) {
      fail(x);
    }
  };
}
