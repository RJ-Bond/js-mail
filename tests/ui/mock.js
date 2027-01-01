// Подставной сервер для проверки вида мини-приложения (только для стенда)
(function () {
  const P = new URLSearchParams(location.search);
  const scn = P.get("s") || "admin";
  const theme = P.get("theme") || "";
  try { localStorage.setItem("jsm_pref", JSON.stringify({ theme: theme, acc: P.get("acc") || "violet", onb: 1, bg: P.get("bg") || "", mbv: P.get("mbv") || "", skin: P.get("skin") || "", fs: P.get("fs") || "", fest: P.has("fest") ? "" : "0" })); localStorage.setItem("jsm_lang", P.get("lang") || "ru"); } catch (x) {}
  if (scn !== "login") { try { sessionStorage.setItem("jsm_sid", "test"); } catch (x) {} }
  const now = Math.floor(Date.now() / 1000);
  const iso = (s) => new Date((now - s) * 1000).toISOString();
  const days = Array.from({ length: 30 }, (_, i) => ({ d: String((i % 28) + 1).padStart(2, "0") + ".12", in: (i * 7) % 23, out: (i * 3) % 9, spam: i % 4 }));
  const boxes = [
    ["ivan@example.com", "Иван Петров", 1.2e9, 5368709120, true, 1, 3600],
    ["anna@example.com", "Анна Смирнова", 4.9e9, 5368709120, true, 0, 86400 * 2],
    ["info@example.com", "", 0.3e9, 0, true, 0, 0],
    ["sales@example.com", "Отдел продаж", 2.2e9, 10737418240, false, 0, 600],
    ["admin@example.com", "Администратор", 0.8e9, 5368709120, true, 1, 120],
  ].map((b) => ({ a: b[0], name: b[1], used: b[2], q: b[3], send: b[4], user: b[5] ? 7 : 0, seen: b[6] ? { mail: { ts: now - b[6], via: "imap", ip: "198.51.100.23" }, app: b[0] === "admin@example.com" ? now - 60 : b[5] ? now - 86400 * 2 : 0, web: b[0] === "admin@example.com" ? now - 86400 * 40 : b[0] === "anna@example.com" ? now - 7200 : 0 } : null, aliases: "", lnk: b[0] === "info@example.com" ? "admin@example.com" : "" }));
  const R = {
    me: { wint: P.get("wint") || "", role: P.has("dadm") ? "dadmin" : "admin", doms: P.has("dadm") ? ["example.org"] : [], mdoms: ["example.com", "example.org"], name: "Админ", host: "mail.example.com", version: "__JSV__", box: "admin@example.com", nc: "https://webmail.example.com", wm: "rc", requests: 1, unread: 3, web: true, onb: true },
    dash: {
      services: [{ n: "NPM", ok: true, since: now - 90000, rs: 0 }, { n: "Почта", ok: true, since: now - 90000, rs: 0 }, { n: "Roundcube", ok: true, since: now - 90000, rs: 0 }, { n: "Fail2ban", ok: true }, { n: "Бот MAX", ok: true }],
      mem: { used: 1.6e9, total: 3.9e9 }, disk: { used: 21e9, total: 60e9, days: 240 },
      health: { ts: now - 1800, n: 0, stale: false, problems: [], cats: "" }, queue: 2, people: { requests: 1, users: 4 },
      backup: { conf: true, last: now - 7200 }, ssl: 62, version: "__JSV__", newv: "", uptime: "12 дн. 3 ч",
      mail: { days: days, month: { in: 312, out: 97, spam: 41, ban: 12 } }, diskh: [], upd: [], job: null, sys: null, sec: { ban: 3, fail: 17, logins: 42, ips: 9, blocked: 5, newl: [{ ts: now - 3600, a: "anna@example.com", ip: "198.51.100.23", org: "Example Telecom" }] }, dparts: null,
      lupd: { cont: now - 86400 * 3, self: now - 86400 }, wm: { rc: true, label: "Roundcube", url: "https://webmail.example.com" },
    },
    boxes: { boxes: boxes, domains: P.has("twodom") ? ["example.com", "example.org"] : ["example.com"], quota: 5, dq: { "example.com": { def: 5, lim: 100 } }, disk: { used: 18e9, total: 40e9 } },
    myfolders: { folders: [{ id: "f1", role: "inbox", name: "Inbox", total: 42, unread: 3 }, { id: "f2", role: "sent", name: "Sent", total: 17 }, { id: "f3", role: "drafts", name: "Drafts", total: 1 }, { id: "f4", role: "junk", name: "Junk", total: 5 }, { id: "f5", role: "trash", name: "Trash", total: 2 }, { id: "f6", role: "", name: "Проекты", total: 6 }] },
    mymails: { total: 42, list: [
      { id: "m1", from: "Анна Смирнова", to: "", subj: "Отчёт за ноябрь", prev: "Привет! Отправляю отчёт, посмотри, пожалуйста, до пятницы…", ts: iso(600), seen: false, att: true },
      { id: "m2", from: "Яндекс", subj: "Вход в аккаунт", prev: "Выполнен вход с нового устройства", ts: iso(7200), seen: false },
      { id: "m3", from: "Иван Петров", subj: "Re: встреча", prev: "Давай в четверг в 15:00", ts: iso(86400 + 100), seen: true },
      { id: "m4", from: "Сервис доставки", fe: "info@example.net", subj: "Ваш заказ в пути", prev: "Трек-номер: 12345", ts: iso(86400 * 3), seen: true },
      { id: "m5", from: "Mailer-Daemon", subj: "Не доставлено", prev: "", ts: iso(86400 * 9), seen: true, dsn: true },
    ] },
    mymail: { subj: "Отчёт за ноябрь", from: "Анна Смирнова <anna@example.com>", fe: "anna@example.com", rt: "anna@example.com", to: "admin@example.com", toe: ["admin@example.com"], cce: [], ts: iso(600), role: "inbox",
      text: "Привет!\n\nОтправляю отчёт за ноябрь. Посмотри, пожалуйста, до пятницы — особенно раздел про продажи.\n\nСпасибо,\nАнна", att: [{ name: "отчёт-ноябрь.pdf", size: 482000, type: "application/pdf" }] },
    winfo: { host: "mail.example.com", mdoms: ["example.com", "example.org"], domains: ["example.com"], mode: "open", web: true, max: true, quota: 5 },
    box: { box: Object.assign({}, boxes[0], { fw: "", vac: { on: false, text: "" }, sig: "", unread: 3 }) },
    box_more: { days: ["19.12", "20.12", "21.12", "22.12", "23.12", "24.12", "25.12"].map((d, i) => ({ d: d, in: i * 3 % 7, out: i % 3 })), recent: [], logins: [], apps: [], wait: [], cal: [], atts: [], mua: { c: 40, l: [{ n: "Thunderbird", os: "Windows", k: "pc", ts: Math.floor(Date.now() / 1000) - 7200 }, { n: "Apple Mail", os: "iPhone", k: "phone", ts: Math.floor(Date.now() / 1000) - 90000 }] } },
    events: { events: [] },
    mymailact: { ok: true, message: "Перенесено в «Корзину»", gone: true },
  };
  R.myfolders.folders.push({ id: "f7", role: "", name: "Клиенты", total: 3, unread: 1, parent: "f6" }, { id: "f8", role: "", name: "Отложено", total: 1, parent: "" });
  R.myfolders.fp = { c: { f6: "green" }, i: { f6: "work" }, o: [], h: [] };
  R.mymails.list.forEach((x, i) => { x.fe = ["anna@example.com", "noreply@yandex.ru", "ivan@example.com", "news@shop.ru", "mailer-daemon@x"][i]; });
  R.mymails.list[0].sz = 3565000; R.mymails.list.forEach((x, i) => { x.mb = i === 3 ? "f6" : "f1"; });
  // Три письма одного отправителя за день — сворачиваются в одну строку
  { const x = R.mymails.list[0]; R.mymails.list.splice(1, 0, Object.assign({}, x, { id: "g1", subj: "Ещё одно письмо от того же отправителя", seen: true }), Object.assign({}, x, { id: "g2", subj: "И третье", seen: false })); }
  { const ml = R.mymails; R.mymails = (a) => (a && a.pos ? { total: ml.total, list: [] } : a && (a.q || a.f) ? { total: 2, list: ml.list.slice(0, 2) } : ml); }
  // Письма по id: с картинкой из интернета, недоставленное, с несколькими получателями и вложениями
  { const m0 = R.mymail;
    m0.to = "Админ <admin@example.com>, Иван Петров <ivan@example.com>, Ольга <olga@example.net>"; m0.toe = ["admin@example.com", "ivan@example.com", "olga@example.net"];
    m0.att = m0.att.concat([{ name: "фото-склада.jpg", size: 1250000, type: "image/jpeg" }, { name: "смета.xlsx", size: 38000, type: "application/vnd.ms-excel" }]);
    R.mymail = (a) => (a && a.id === "m5" ? { subj: "Undelivered Mail Returned to Sender", from: "Mail Delivery System <mailer-daemon@example.com>", fe: "mailer-daemon@example.com", to: "admin@example.com", toe: ["admin@example.com"], cce: [], ts: iso(86400 * 9), role: "inbox", text: "This is the mail system.", att: [],
        dsn: { temp: false, why: "У получателя нет такого адреса — проверьте написание", rcpt: ["olga@exampel.net"], line: "550 5.1.1 <olga@exampel.net>: Recipient address rejected: User unknown", kind: "user", subj: "Смета на январь" } }
      : a && a.id === "m2" ? { subj: "Вход в аккаунт", from: "Яндекс <noreply@yandex.ru>", fe: "noreply@yandex.ru", to: "admin@example.com", toe: ["admin@example.com"], cce: [], ts: iso(7200), role: "inbox", text: "Выполнен вход с нового устройства",
        html: '<div style="font-family:Arial"><img src="https://img.example.net/logo.png" width="120" height="40" alt="Логотип"><h2>Выполнен вход</h2><p>С нового устройства выполнен вход в ваш аккаунт.</p><img src="https://img.example.net/banner.png" width="400" height="120" alt=""></div>', att: [] }
      : m0);
    // Рассылка, свёрстанная жёстко под компьютер: wideml=1 — картинка в таблице, 2 — блоки по 600, 3 — то, что не сузить
    if (P.get("wideml")) {
      const im = (w, h, c) => '<img width="' + w + '" height="' + h + '" src="data:image/svg+xml,' + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="' + w + '" height="' + h + '"><rect width="100%" height="100%" fill="' + c + '"/><circle cx="' + w / 2 + '" cy="' + h / 2 + '" r="' + h / 3 + '" fill="#fde68a"/></svg>') + '">';
      const tx = "<p style='font-size:16px;margin:16px'>Обычный текст рассылки: он должен читаться без прокрутки вбок.</p>";
      const H = { 1: '<table width="600" cellpadding="0" cellspacing="0" align="center"><tr><td width="600" bgcolor="#000" style="padding:30px 0 0">' + im(600, 900, "#7f1d1d") + "</td></tr><tr><td>" + tx + "</td></tr></table>",
        2: '<div style="width:600px;min-width:600px;margin:0 auto;background:#eef"><div style="width:600px">' + im(600, 260, "#1e3a8a") + "</div><div style='padding:0 24px'>" + tx + im(552, 200, "#065f46") + "</div></div>",
        3: '<table width="640" style="min-width:640px"><tr><td>' + im(320, 200, "#7f1d1d") + "</td><td>" + im(320, 200, "#1e3a8a") + "</td></tr></table><p style='white-space:nowrap'>Строка без переносов, которая заведомо длиннее экрана телефона — и ещё длиннее</p>" };
      R.mymail = Object.assign({}, m0, { subj: "Рассылка шире экрана", html: H[P.get("wideml")], text: "x", att: [] });
    } }
  R.myatt = { url: "data:image/svg+xml," + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="160" height="90"><rect width="160" height="90" fill="#cbd5e1"/><rect x="20" y="40" width="50" height="35" fill="#94a3b8"/><rect x="80" y="25" width="60" height="50" fill="#64748b"/></svg>') };
  R.myfpref = (a) => { const fp = R.myfolders.fp; if (a.op === "set") { fp.c[a.id] = a.c; fp.i[a.id] = a.i; } if (a.op === "order") fp.o = a.o; if (a.op === "hide") fp.h = (fp.h || []).filter((x) => x !== a.id).concat(a.on ? [a.id] : []); window.LOGQ && LOGQ.push("fpref " + JSON.stringify(a)); return { ok: true, fp: fp }; };
  R.mybulk = (a) => { window.LOGQ && LOGQ.push("bulk " + a.op + " " + a.ids.join(",") + " " + (a.to || "")); return { ok: true, n: a.ids.length, gone: ["move", "del", "spam", "notspam", "restore"].includes(a.op), message: "Готово: " + a.ids.length }; };
  R.mysnooze = (a) => { window.LOGQ && LOGQ.push("snooze " + a.ids.join(",")); return { ok: true, gone: true, message: "Письмо вернётся во «Входящие» в срок" }; };
  R.mybook = (a) => (a.op === "list" ? { list: [{ e: "anna@example.com", n: "Анна Смирнова" }] } : { ok: true, message: "Сохранено в адресной книге" });
  R.mysubs = { list: [{ e: "news@shop.ru", n: "Магазин", c: 12, ts: iso(3600), u: "https://shop.ru/u", b: false }, { e: "digest@site.com", n: "", c: 3, ts: iso(86400 * 4), u: "mailto:u@site.com", b: true }] };
  R.mycontacts = { list: [{ e: "anna@example.com", n: "Анна Смирнова" }, { e: "ivan@example.com", n: "Иван Петров" }, { e: "andrey@firma.ru", n: "" }, { e: "sales@example.com", n: "Отдел продаж" }], sig: "С уважением,\nАдмин\nadmin@example.com" };
  R.mysched = { list: [{ id: "a1b2", at: now + 86400 - (now % 86400) + 6 * 3600, to: "anna@example.com", subj: "Поздравление с праздником" }, { id: "c3d4", at: now + 3 * 86400, to: "ivan@example.com, sales@example.com", subj: "Напоминание: отчёт" }] };
  R.myimport = { imp: P.get("imp") === "run" ? { st: "run", n: 412, t: 1290, from: "ivan.petrov@yandex.ru", ts: now - 300 } : P.get("imp") === "ok" ? { st: "ok", moved: 1290, skipped: 0, errs: 0, from: "ivan.petrov@yandex.ru", ts: now - 7200 } : { st: "none" } };
  R.my = { box: { a: "admin@example.com", q: 5368709120, used: 1.2e9, unread: 3, last: now - 600, lfrom: "Анна", vac: { on: false, text: "" }, fw: "", watch: true, wp: { quiet: "23-8", prev: true, from: "", sd: true }, sig: "С уважением,\nАдмин", seen: null, ask: null, news: { id: "n1", ts: now - 86400, t: "**Что нового в почте** ✨", b: "Несколько ящиков — один вход." } } };
  R.my_more = { recent: [], apps: [], logins: [] };
  // «Настройка»: входы программы за 20 минут и проверка своего IP (?ipbl=1 — адрес заблокирован, ?conn=0 — ещё не подключались)
  R.myconn = (a) => (a.op === "poll" ? { logins: P.get("conn") === "0" ? [] : [{ ts: new Date((now - 240) * 1000).toISOString(), ip: "198.51.100.23", via: "imaps", n: 2 }] }
    : a.op === "unblock" ? { ip: "198.51.100.40", blocked: false, ok: true, message: "Блокировка снята — попробуйте подключиться ещё раз" }
    : { ip: "198.51.100.40", blocked: P.has("ipbl") });
  R.me.prof = { bday: P.has("bday") ? "1990-12-21" : "", sex: "", tz: "Europe/Moscow", rec: "", recok: false, photo: "", asked: false, since: now - 86400 * 200, dn: "Админ Админов" };
  R.myprof = { prof: Object.assign({}, R.me.prof, P.get("full") ? { bday: "1990-03-12", sex: "m", rec: "admin.home@yandex.ru", recok: true, asked: true } : {}) };
  R.myprofset = (a) => ({ ok: true, prof: Object.assign(R.myprof.prof, a) });
  if (P.get("cov")) R.myprof.prof.cov = P.get("cov");
  R.mystats = { started: now - 86400 * 200, days: P.get("days0") ? [] : Array.from({ length: 30 }, (_, i) => { const t = new Date((now - (29 - i) * 86400) * 1000), z = (n) => String(n).padStart(2, "0"); return { d: z(t.getDate()) + "." + z(t.getMonth() + 1), in: [4, 6, 7, 5, 8, 1, 2][i % 7] + (i % 4), out: [1, 2, 3, 1, 2, 0, 0][i % 7], spam: i % 5 === 2 ? 2 : 0 }; }), months: ["2026-07", "2026-08", "2026-09", "2026-10", "2026-11", "2026-12"].map((m, i) => ({ m: m, in: [120, 98, 143, 160, 151, 87][i], out: [34, 22, 41, 52, 47, 19][i], spam: [12, 9, 15, 20, 18, 6][i], size: 1.0e9 + i * 3e7 })) };
  R.my_more = { recent: [{ id: "r1", from: "Книжный клуб", fe: "news@example.org", subj: "Подборка книг на зимние каникулы", ts: iso(600), seen: false, bulk: true }, { id: "r2", from: "Анна Смирнова", fe: "anna@example.com", subj: "Договор на январь", ts: iso(3600 * 5), seen: false }, { id: "r3", from: "Сервис доставки", fe: "info@example.net", subj: "Ваш заказ передан курьеру", ts: iso(86400 * 3), seen: true, bulk: true }, { id: "r4", from: "Спортзал", fe: "club@example.org", subj: "Расписание тренировок на январь", ts: iso(86400 * 8), seen: true, bulk: true }], wait: [{ id: "w1", from: "Иван Петров", fe: "ivan@example.com", subj: "Когда сможешь посмотреть смету?", ts: iso(86400 * 3), seen: true }, { id: "w2", from: "Ольга", fe: "olga@example.net", subj: "Фото с выходных", ts: iso(86400 * 6), seen: false }], apps: [{ id: "a1", desc: "iPhone Ивана", ts: iso(86400 * 400) }, { id: "a2", desc: "Ноутбук", ts: iso(86400 * 30) }], logins: [{ ts: iso(600), ip: "198.51.100.23", via: "imaps", n: 4 }, { ts: iso(7200), ip: "192.168.1.5", via: "https", n: 1 }] };
  R.boxes.boxes.forEach((b, i) => { b.gh = [["2026-08", (b.used || 0) * 0.3], ["2026-09", (b.used || 0) * 0.42], ["2026-10", (b.used || 0) * 0.5], ["2026-11", (b.used || 0) * 0.7], ["2026-12", (b.used || 0) * (i % 2 ? 0.75 : 1)]]; });
  { const bx = R.box; if (bx && bx.box) bx.box.gh = R.boxes.boxes[0].gh; }
  { const nd = new Date(), at = (k, h) => new Date(nd.getFullYear(), nd.getMonth(), nd.getDate() + k, h, 0).toISOString(), z = (n) => String(n).padStart(2, "0"), d2 = new Date(nd.getFullYear(), nd.getMonth(), nd.getDate() + 2);
    R.my_more.cal = [{ t: "Планёрка", s: at(1, 10), e: at(1, 11), ad: false, l: "Переговорная" }, { t: "Сдать отчёт", s: d2.getFullYear() + "-" + z(d2.getMonth() + 1) + "-" + z(d2.getDate()) + "T00:00:00", e: "", ad: true, l: "" }];
    R.my_more.atts = [{ id: "r2", n: "Договор на январь.pdf", z: 248000, ts: iso(3600 * 5), from: "Анна Смирнова" }, { id: "w1", n: "Смета ремонта.xlsx", z: 51200, ts: iso(86400 * 3), from: "Иван Петров" }]; }
  R.my_more.ppl = P.get("ppl0") ? 0 : 1; R.my_more.recent.forEach((x, i) => { x.prev = i === 1 ? "Добрый день! Отправляю договор, посмотрите до пятницы." : "**************** Короткий текст письма ( ) "; });
  R.my_more.recent.push({ id: "r5", from: "Банк", fe: "bank@example.org", subj: "Вход в личный кабинет", prev: "Ваш код подтверждения: 482913. Никому его не сообщайте.", ts: iso(900), seen: true, bulk: true }, { id: "r6", from: "Книжный магазин", fe: "shop@example.org", subj: "Заказ № 10482-77 готов к выдаче", prev: "Ждём вас до субботы", ts: iso(86400), seen: true, bulk: true }, { id: "r7", from: "Магазин", fe: "sale@example.org", subj: "Скидки на заказ до 90%", prev: "Промокод 555777", ts: iso(600), seen: true, bulk: true });
  window.RMOCK = R;
  if (P.get("mt")) R.me.mt = { on: false, a: now + 86400, b: now + 86400 + 1800, t: "Обновляем сервер, почта может быть недоступна" };
  if (P.get("pmust")) { R.me.pmust = true; R.me.web = true; R.me.role = "user"; }
  R.my_more.days = [{ d: "20.12", in: 4, out: 1 }, { d: "21.12", in: 7, out: 2 }];
  R.my.box.pts = now - 86400 * 250; R.my.box.doms = ["example.com"];
  // Новости: закреплённая с картинкой, обновление со списком, работы, старые простые (как из бота)
  const NIMG = "img/nw-0123456789abcdef01234567.jpg";
  const NEWS = [
    { id: "a1a1a1a1a1a1", ts: now - 7200, t: "Почта переезжает на новый сервер", k: "work", cv: P.get("nopic") ? "" : NIMG, pin: now + 86400 * 5, b: "Переносим почту на сервер побыстрее. Письма не потеряются.\n\n## Когда\n- **суббота**, 27 декабря, 23:00–23:30\n- почта может быть недоступна до 30 минут\n\n> Пароли и настройки остаются прежними — делать ничего не нужно.\n\n[[Настроить телефон|setup]]", rx: { up: 7, heart: 2 }, my: "up", seen: false },
    { id: "a2a2a2a2a2a2", ts: now - 86400 * 2, t: "Что нового в почте", k: "upd", ver: "1.36.60", b: "Мы обновили почту — всё уже работает.\n\n## Что нового\n- **Лента ящиков** — четыре вида на выбор\n- письма открываются быстрее\n\n[[Выбрать вид|look]]", rx: { party: 3 }, my: "", seen: false },
    { id: "a3a3a3a3a3a3", ts: now - 86400 * 9, t: "Осторожно: письма якобы от администратора", k: "warn", b: "Мы никогда не просим пароль.", rx: {}, my: "", seen: true, aud: { d: ["example.com"], u: [] } },
    { id: "a4a4a4a4a4a4", ts: now - 86400 * 40, t: "**Привет!** Мы обновили почту", b: "Несколько ящиков — **один вход**.\n- раз\n- два", rx: {}, my: "", seen: true },
  ];
  R.news = { news: NEWS };
  R.newsact = (a) => { const n = NEWS.find((x) => x.id === a.id), rx = Object.assign({}, n.rx); if (a.op === "r") { if (n.my) rx[n.my] = Math.max(0, (rx[n.my] || 1) - 1); if (a.v) rx[a.v] = (rx[a.v] || 0) + 1; n.my = a.v; n.rx = rx; } return { ok: true, rx: n.rx, my: n.my }; };
  if (P.get("pin")) { R.my.box.news = NEWS[0]; R.my.box.newsun = 2; }
  const ADMN = { ok: true, bot: true, users: 4, mx: [["admin@example.com", "sales@example.org"], ["anna@example.com"], ["ivan@example.com"], ["olga@example.org"]],
    news: NEWS.map((n, i) => Object.assign({}, n, { st: { v: [9, 14, 11, 3][i], c: [4, 6, 0, 0][i] }, sent: [{ ok: 2, bad: 0, tot: 4, done: false }, { ok: 4, bad: 0, tot: 4, done: true }, { ok: 2, bad: 1, tot: 3, done: true }, null][i] })) };
  R.adm_news = (a) => a.op === "log" ? { cur: "1.36.62", last: "1.36.60", vers: [{ v: "1.36.62", items: ["Лента ящиков — четыре вида на выбор", "Порядок ящиков меняется перетаскиванием"] }, { v: "1.36.61", items: ["«Мой ящик» наряднее: плотный снег на карточках и настоящие снежинки на фоне. Ёлка крупнее, с золотой звездой и на сугробе, а солнце больше не лежит под числами и не мешает их читать", "Обновление страницы больше не дёргает «Мой ящик»"] }, { v: "1.36.60", items: ["Приложение отвечает быстрее"] }] }
    : a.op === "img" ? { ok: true, img: NIMG } : ADMN;
  R.dash.sys = { cpu: 2, load: [0.03, 0.13, 0.14], cores: 2, temp: null, swap: { used: 1.1e9, total: 2e9 }, cont: { run: 12, all: 14, down: [{ n: "js-mail-roundcube", own: true }, { n: "vrising-server", own: false }] }, hist: Array.from({ length: 98 }, (_, i) => [now - (97 - i) * 600, i % 23 === 0 ? 18 : 3 + (i % 5), 56 + Math.round(Math.sin(i / 9) * 3)]) };
  R.dash.mem = { used: 1.1e9, total: 1.9e9 }; R.dash.backup = P.has("bk") ? { conf: true, last: now - 3600 * 5, time: "03:30", keep: [7, 4, 6], place: "storage.example.net/mail-backup", chk: { ts: now - 86400 * 3, ok: true } } : { conf: false, last: 0, time: "03:30", keep: [7, 4, 6], place: "", chk: null };
  R.dash.mail.hours = P.has("nohr") ? null : Array.from({ length: 24 }, (_, i) => { const h = (new Date().getHours() + 1 + i) % 24, k = h > 7 && h < 20 ? 1 : 0; return { d: String(h).padStart(2, "0") + ":00", in: k * (3 + ((h * 5) % 7)) + (h % 9 === 0 ? 1 : 0), out: k * ((h * 3) % 5), spam: h % 6 === 0 ? 1 : 0 }; });
  R.dash.sec.days = [4, 9, 2, 0, 14, 6, 3].map((n, i) => { const x = new Date((now - (6 - i) * 86400) * 1000); return { d: String(x.getDate()).padStart(2, "0") + "." + String(x.getMonth() + 1).padStart(2, "0"), n }; });
  R.dash.diskh = P.has("bk") ? Array.from({ length: 30 }, (_, i) => [now - (29 - i) * 86400, 17e9 + i * 1.4e8]) : [];
  if (P.has("good")) { R.dash.queue = 0; R.dash.people.requests = 0; R.dash.sys.cont.down = []; R.dash.services[3].rs = 0; } R.dash.uptime = "20 ч 8 мин";
  if (P.get("tight")) { R.dash.mem = { used: 1.75e9, total: 1.9e9 }; R.dash.sys.load = [2.6, 1.9, 1.2]; }
  R.dash.services.forEach((x, i) => { x.wk = i === 1 ? [1, 1, 0.92, 1, 1, 1, 1] : i === 3 ? [null, null, 1, 1, 0.7, 1, 1] : [1, 1, 1, 1, 1, 1, 1]; });
  R.dash.services[3].rs = 2;
  R.dash.pass = { stv: "0.12.4", ip: "203.0.113.24", os: "Debian GNU/Linux 13 (trixie)", kern: "6.12.38" }; R.dash.dparts = { mail: 6.2e9, cloud: 0, docker: 9.1e9, logs: 0.4e9 };
  R.adm_events = R.events = { events: [{ ts: now - 300, icon: "🔐", kind: "info", title: "Вход в anna@example.com", sub: "IP 198.51.100.23 · mts.ru · почтовая программа (IMAP) · ×3", ip: "198.51.100.23", org: "mts.ru", cc: "RU", via: "почтовая программа (IMAP)", n: 3, nw: true, pl: "new", nts: now - 400 }, ...[["203.0.113.18", "PLAY2GO - FZCO", "DE", "vpn"], ["198.51.100.121", 'PJSC "Vimpelcom"', "RU", ""], ["192.0.2.52", "WAIcore Ltd", "KZ", "dc"]].map((y, i) => ({ ts: now - 600 - i * 300, icon: "🔐", kind: "info", title: "Вход в olga@example.com", sub: "IP " + y[0] + " · " + y[1] + " · почтовая программа (IMAP) · ×1", ip: y[0], org: y[1], cc: y[2], k: y[3], via: "почтовая программа (IMAP)", n: 1, nw: false, pl: "known" })), { ts: now - 1500, icon: "🔐", kind: "info", title: "Вход в ivan@example.com", sub: "IP 88.12.4.1 · telekom.de · веб / JMAP · ×1", ip: "88.12.4.1", org: "telekom.de" }, { ts: now - 5000, icon: "🧑‍💼", kind: "adm", title: "admin@example.com: изменил размер ящика", sub: "anna@example.com" }, { ts: now - 3600, icon: "💾", kind: "ok", title: "Бэкап готов", sub: "1.2 ГБ за 48 с" }, { ts: now - 7200, icon: "🛡", kind: "info", title: "Заблокирован IP 45.1.2.3", sub: "подбор пароля", ip: "45.1.2.3" }, { ts: now - 40000, icon: "🛡", kind: "bad", title: "Заблокирован IP 45.1.2.9", sub: "Fail2ban · stalwart", ip: "45.1.2.9" }, { ts: now - 60000, icon: "🙋", kind: "info", title: "Заявка: Пётр → petr@example.com", sub: "новый ящик · ждёт решения", go: "people" }, { ts: now - 90000, icon: "📦", kind: "ok", title: "Обновлены контейнеры", sub: "Почта 0.11 → 0.12" }, { ts: now - 95000, icon: "🩺", kind: "bad", title: "Проверка: 1 проблема", sub: "SPF не найден" }] };
  if (P.get("inv")) R.winfo.inv = { dom: "example.com", doms: P.get("inv")[1] === "2" ? ["example.com", "example.org"] : ["example.com"], left: 7, exp: now + 86400 * 5 };
  R.wregcheck = (a) => a.login === "ivan" ? { ok: false, msg: "Адрес ivan@example.com уже занят", addr: "ivan@example.com", sug: ["ivan26", "ivan.mail", "i.van"] } : { ok: true, msg: "", addr: a.login + "@example.com", sug: [] };
  R.wlstart = { code: "0123456789abcdef", key: "k", link: "https://max.ru/bot?start=wl", svg: '<svg viewBox="0 0 29 29"><rect width="29" height="29" fill="#fff"/>' + Array.from({ length: 160 }, (_, i) => '<rect x="' + ((i * 7) % 29) + '" y="' + ((i * 11) % 29) + '" width="1" height="1"/>').join("") + "</svg>" };
  R.wlpoll = { wait: true };
  if (P.get("user")) { R.me.web = false; R.me.role = "user"; }
  if (P.get("empty")) { R.boxes.boxes = []; R.mymails = { total: 0, list: [] }; }
  R.multi = (a) => ({ res: a.list.map((x) => { const f = R[x.action]; return typeof f === "function" ? f(x.args || {}) : f !== undefined ? f : { error: "Неизвестное действие" }; }) });
  R.adm_users = { requests: [{ id: "r5", kind: "new", uid: "5", name: "Пётр", ts: now - 600, addr: "petr@example.com" }], reg: { mode: "req", on: true, web: true, url: "https://mail.example.com/js-mail-app/", dmax: 1, quota: 1, domains: ["example.com"], today: 0 }, domains: ["example.com", "example.org"],
    invites: [{ domain: "example.com", domains: ["example.com", "example.org"], left: 9, n: 10, exp: now + 86400 * 5, code: "jec1f2a7b3c", link: "https://max.ru/jsmail_bot?start=jec1f2a7b3c" }, { domain: "example.com", left: 2, n: 20, exp: now + 86400 * 1, code: "j0a9b8c7d6e", link: "https://max.ru/jsmail_bot?start=j0a9b8c7d6e" }, { domain: "example.com", left: 5, exp: now + 86400 * 30, code: "j11aa22bb33", link: "" , web: "https://mail.example.com/js-mail-app/?inv=j11aa22bb33"}],
    users: [{ uid: "7", name: "Алексей", addr: "aleksey@example.com", ts: now - 86400 * 2, bday: "1990-11-22", sex: "m" }, { uid: "8", name: "Анна", addr: "anna@example.com", ts: now - 86400 * 9 }], others: [{ addr: "nastya@example.org", name: "Анастасия", src: "web", ts: now - 86400 * 4, bday: "1992-03-08", sex: "f" }, { addr: "ivan@example.com", name: "", src: "adm", ts: now - 86400 * 20 }], svcn: 2, news: [], bot: true };
  // Новый пользователь мини-приложения, пришёл по приглашению на два домена
  if (P.has("newinv")) { R.me = Object.assign({}, R.me, { role: "none", box: "", name: "Иван Петров" }); R.regmeta = { mode: "open", domains: ["example.com", "example.org"], quota: 5, pend: "", pkind: "", name: "Иван Петров", inv: { left: 3, exp: now + 86400 * 5 }, sug: ["ivan.petrov"], nc: true }; R.regsug = { sug: ["i.petrov"] }; R.regcheck = (x) => ({ ok: true, msg: "", addr: x.login + "@" + x.dom }); }
  R.myspace = { list: [{ id: "f1", name: "Inbox", role: "inbox", total: 15, size: 14e6 }, { id: "f3", name: "Sent", role: "sent", total: 40, size: 4.2e6 }, { id: "f5", name: "Trash", role: "trash", total: 12, size: 1.8e6 }, { id: "f6", name: "Junk", role: "junk", total: 5, size: 0.6e6 }, { id: "f7", name: "Работа", role: "", total: 3, size: 0.4e6, est: true }] };
  R.adm_qr = { svg: '<svg viewBox="0 0 21 21" xmlns="http://www.w3.org/2000/svg"><path fill="#111" d="M0 0h7v7H0zM14 0h7v7h-7zM0 14h7v7H0zM9 2h2v2H9zM10 9h3v3h-3zM15 10h2v4h-2zM9 15h3v2H9zM16 16h4v3h-4z"/><path fill="#fff" d="M1 1h5v5H1zM15 1h5v5h-5zM1 15h5v5H1z"/><path fill="#111" d="M2 2h3v3H2zM16 2h3v3h-3zM2 16h3v3H2z"/></svg>' }; R.adm_restart = { ok: true, message: "Контейнер запущен" };
  if (P.get("later")) ADMN.later = { t: "С Новым годом!", b: "Поздравляем", ts: now + 86400 * 9, silent: false };
  // 1.36.14: второй фактор, входы на сайт, общие ящики, сторож, Debian, подпись домена
  R.dash.pass = R.dash.pass || { stv: "1.3.1", ip: "203.0.113.7", os: "Debian GNU/Linux 13 (trixie)", kern: "6.12.0" };
  R.dash.mon = false; R.dash.stp = "ok";
  R.dash.os = { n: 7, sec: 2, pkgs: ["openssl", "libssl3", "tzdata", "curl"], ts: now - 3600, auto: true, ua: now - 86400, reboot: "новое ядро 6.12.9 (работает 6.12.0)" };
  R.my2fa = (a) => (a.op === "new" ? { secret: "JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP", uri: "otpauth://totp/x?secret=JBSWY3DPEHPK3PXP", svg: R.adm_qr.svg } : a.op === "on" ? { ok: true, codes: ["a1b2c3d4e5", "f6a7b8c9d0", "0a1b2c3d4e", "5f6a7b8c9d", "e0f1a2b3c4", "d5e6f7a8b9", "c0d1e2f3a4", "b5c6d7e8f9"] } : { on: false, left: 0, admin: true });
  R.myphoto = (a) => ({ ok: true, prof: Object.assign({}, R.myprof.prof, a.op === "color" ? { avc: a.h === "" ? null : Number(a.h) } : a.op === "del" ? { photo: "", phs: "none" } : {}) });
  R.mywebsess = { list: [{ ts: iso(600), ip: "203.0.113.20", org: "Ростелеком", live: true, me: true }, { ts: iso(3600 * 5), t: now - 3600 * 5, ip: "192.0.2.77", org: "МТС", live: true }, { ts: iso(86400 * 3), ip: "198.51.100.4", org: "", live: false }], admin: true, ttl: 86400 };
  R.mywebkill = () => ({ ok: true, message: "Вход завершён — на том устройстве нужно будет войти снова" });
  R.myshared = { list: [{ a: "anna@example.org", name: "", own: true }, { a: "sales@example.com", name: "Отдел продаж" }], al: ["info@example.com"] };
  const LCX = { c: "0123456789abcdef01234567", ts: now - 1800, a: "ivan@example.com", ip: "198.51.100.23", org: "Example Telecom", ln: "почтовая программа (IMAP)", st: "new" };
  R.wlc = (a) => (a.v ? Object.assign({}, LCX, { ok: true, st: a.v, message: a.v === "no" ? "Адрес заблокирован, входы на сайте завершены. Теперь смените пароль" : "Спасибо! Отмечено, что это вы" }) : LCX);
  R.mylc = (a) => (a.op && a.op !== "list" ? R.wlc({ v: a.op }) : { list: [LCX] });
  let MAINB = P.get("mainb") || "";
  R.mylinks = (a) => { if (a.op === "main") { MAINB = a.addr === "admin@example.com" ? "" : a.addr; return { ok: true, main: MAINB, message: "Основной ящик — " + a.addr }; }
    return { ok: true, message: "Готово", list: [{ a: "anna@example.org", name: "", own: true }].concat(P.get("accs3") ? [{ a: "sales@example.net", name: "Отдел продаж", own: true }] : []), sug: ["ivan.p@example.org"], main: MAINB }; };
  R.myboxes = () => Object.assign({ cnt: { "admin@example.com": { un: 3, used: 1.2e9, q: 5368709120, lm: { id: "r2", ts: iso(3600), from: "Анна Смирнова", fe: "anna@example.com", subj: "Договор на январь", seen: false } }, "anna@example.org": { un: 2, used: 2e8, q: 0, lm: { id: "q1", ts: iso(7200), from: "Книжный клуб", fe: "news@example.org", subj: "Встреча в четверг", seen: false }, lms: [{ id: "q1", ts: iso(7200), from: "Книжный клуб", fe: "news@example.org", subj: "Встреча в четверг", seen: false }, { id: "q2", ts: iso(86400 * 2), from: "Иван Петров", fe: "ivan@example.com", subj: "Фото с дачи", seen: false }, { id: "q3", ts: iso(86400 * 12), from: "Библиотека", fe: "lib@example.org", subj: "Книга ждёт вас", seen: true }] } } }, R.mylinks({}));
  if (P.has("good")) R.dash.os = { n: 0, sec: 0, pkgs: [], ts: now - 3600, auto: true, ua: now - 86400, reboot: "" };
  const PEOPLE = { scr: { text: "<i>Панель ›</i>\n👥 <b>Доступ к боту</b>\n━━ <i>mail.example.com</i> ━━\n👑 Админ Админов · <code>1234567</code>\n\n🔔 Получают оповещения:\n• основной чат <code>7654321</code>\n• Дежурные · <code>7654322</code>\n\nДобавить человека: пусть он найдёт бота в MAX и нажмёт «Начать» — вам придёт запрос с кнопками.\nГруппа: добавьте бота в чат администратором и нажмите в нём «Присылать сюда».", attachments: [{ type: "inline_keyboard", payload: { buttons: [[{ type: "callback", text: "✖ Не присылать: Дежурные", payload: "e/rm:7654322" }], [{ type: "callback", text: "⬅️ Назад", payload: "e/people" }, { type: "callback", text: "🏠 Панель", payload: "e/menu" }]] } }] } };
  // Экран бота для страниц настроек: у каждой свой раздел (раньше на всех был «Бэкапы»)
  const BOTS = { "e/sec:mail": ["📮", "Почта", "Ящики, домены, журнал, спам, тест доставки.", [["📋 Ящики", "e/boxes"], ["➕ Новый ящик", "e/wait:mbadd"], ["🌐 Домены", "e/domains"], ["📬 Очередь", "e/queue"], ["📜 Журнал", "e/log"], ["🗑️ Спам", "e/spam"], ["✉️ Тест доставки", "job:testsend"], ["✉️ Тест на адрес", "e/wait:sendto"], ["🙋 Пользователи и заявки", "e/users"], ["🎟 Приглашения", "e/inv"], ["📥 Перенос почты", "e/migrate"], ["📲 Инструкции", "u/help"]]],
    "e/sec:guard": ["🛡", "Защита", "Fail2ban следит за подбором паролей.\nСпам-листы: 3 подключено.", [["🚫 Блокировки", "e/unban"], ["📋 Спам-листы", "e/rbl"]]],
    "e/sec:net": ["🌐", "Домены и DNS", "Релей, DNS-записи, reg.ru, мониторинг, автонастройка программ, порты.", [["📤 Релей", "e/relay"], ["🌍 DNS-записи", "job:dns"], ["🔄 DNS reg.ru", "e/ddns"], ["🛰️ Мониторинг", "e/monitor"], ["🪄 Автонастройка", "job:clients"], ["🧰 Порты", "job:ports"], ["🚫 Спам-листы", "e/rbl"], ["🔒 MTA-STS", "e/mtasts"]]],
    "e/updates": ["🔄", "Обновления", "JS Mail и контейнеры свежие.", [["✅ Авто: JS Mail ночью", "e/autoupd:script"], ["⬜ Авто: контейнеры по вс.", "e/autoupd:containers"], ["✅ Авто: перезагрузка", "e/autoupd:reboot"], ["⚠️ Откатить контейнеры", "e/ask:rollback"]]],
    "e/ssl": ["🔐", "SSL", "✅ mail.example.com — ещё 62 дн.\n✅ webmail.example.com — ещё 71 дн.", [["🔄 Продлить mail.example.com", "e/sslrenew:1"], ["🔄 Продлить webmail.example.com", "e/sslrenew:2"], ["📮 Передать в почту", "job:synccerts"]]],
    "e/sec:notify": ["🔔", "Оповещения", "Присылаю в MAX: проблемы, бэкапы, входы с новых мест.", [["✏️ Что присылать", "e/ntf"]]],
    "e/sec:server": ["🖥", "Сервер", "Удаление JS Mail — только в консоли сервера.", [["🔐 SSL-сертификаты", "e/ssl"], ["✉️ Roundcube", "e/wmst"], ["🚀 Применить настройки", "e/ask:install"], ["⚠️ Перезагрузка", "e/ask:reboot"]]] };
  R.adm_bot = (a) => { if (/people/.test(a.p || "")) return PEOPLE; const b = BOTS[a.p];
    if (b) return { scr: { text: "<i>Панель › " + b[1] + "</i>\n" + b[0] + " <b>" + b[1] + "</b>\n\n" + b[2], attachments: [{ type: "image", payload: { token: "x" } }, { type: "inline_keyboard", payload: { buttons: [b[3].map((x) => ({ type: "callback", text: x[0], payload: x[1] })), [{ type: "callback", text: "🏠 Панель", payload: "e/menu" }]] } }] } };
    return ({ scr: { text: "<i>Панель › Бэкапы</i>\n💾 <b>Бэкапы</b>\n\nКопии почты в хранилище S3: ящики, настройки и сертификаты.\nРасписание: каждый день в 03:30.", attachments: [{ type: "inline_keyboard", payload: { buttons: [[{ type: "callback", text: "💾 Бэкап сейчас", payload: "e/ask:backup" }, { type: "callback", text: "🔎 Проверить бэкапы", payload: "e/bk:chk" }], [{ type: "callback", text: "🗂️ Снимки", payload: "e/bk:list" }], [{ type: "callback", text: "🏠 Панель", payload: "e/menu" }]] } }] } }); };
  R.mysigtpl = { tpl: { text: "С уважением,\nАдмин\nООО «Пример»", logo: "" } };
  R.adm_shared = (a) => (a.op === "list" || !a.op ? { list: [{ id: "g1", a: "sales@example.com", name: "Отдел продаж", used: 3.1e8, mem: ["anna@example.com", "ivan@example.com"] }, { id: "g2", a: "support@example.com", name: "", used: 0, mem: [] }], domains: ["example.com"] } : { ok: true, message: "Готово" });
  R.adm_sigtpl = (a) => (a.op === "get" ? { tpl: { text: "С уважением,\n{name}\n{addr}", logo: "" } } : { ok: true, message: "Готово" });
  R.adm_domq = () => ({ ok: true, message: "Сохранено" });
  // Админка: очередь, «Где письмо?», IP, восстановление, что нового, статистика, журнал, уведомления, помощники, шаблоны
  R.adm_queue = (a) => (a.op ? { ok: true, message: "Готово" } : { list: [
    { id: "q1", ts: now - 7200, next: now + 900, from: "ivan@example.com", size: 48213, rc: [{ a: "client@example.net", st: "TemporaryFailure", err: "550 5.7.1 Message rejected: DKIM signature verification failed", n: 3 }] },
    { id: "q2", ts: now - 1800, next: now + 300, from: "anna@example.com", size: 912345, rc: [{ a: "boss@example.org", st: "TemporaryFailure", err: "Connection timed out", n: 1 }] },
    { id: "q3", auto: true, ts: now - 12000, next: now + 300, from: "noreply-dmarc@example.com", size: 2700, rc: [{ a: "dmarc_agg@example.net", st: "TemporaryFailure", err: "Timeout while reading greeting", n: 5 }] }] });
  R.adm_trace = (a) => ({ q: a.q, h: a.h, list: [
    { t: now - 200, ic: "⛔", tx: "отклонено — нет такого ящика: ivna@example.com [198.51.100.20]", q: "" },
    { t: now - 300, ic: "⏳", tx: "не доставлено: " + a.q + " — 550 5.7.1 DKIM signature verification failed", q: "71" },
    { t: now - 310, ic: "📤", tx: "отправлено: ivan@example.com → " + a.q, q: "71" },
    { t: now - 4000, ic: "🗑️", tx: "в «Спам»: " + a.q + " → anna@example.com", q: "" },
    { t: now - 4010, ic: "📥", tx: "принято: " + a.q + " → anna@example.com [198.51.100.20]", q: "70" },
    { t: now - 9000, ic: "✅", tx: "во «Входящие»: " + a.q + " → ivan@example.com", q: "" },
    { t: now - 9010, ic: "📥", tx: "принято: " + a.q + " → ivan@example.com [198.51.100.20]", q: "69" }] });
  R.adm_sendlog = () => ({ h: 24, q: "", n: { ok: 2, wait: 1, fail: 1 }, list: [
    { t: now - 600, f: "anna@example.com", r: "ivan@example.org", st: "ok", d: "mx.example.org" },
    { t: now - 3600, f: "admin@example.com", r: "client@example.net", st: "wait", d: "Connection timed out" },
    { t: now - 7200, f: "anna@example.com", r: "nobody@example.org", st: "fail", d: "550 5.1.1 No such user" },
    { t: now - 9000, f: "admin@example.com", r: "olga@example.org", st: "ok", d: "mx.example.org" }] });
  R.mydevs = { apps: { a1: { ts: now - 1500, ip: "198.51.100.23", via: "imaps", cc: "RU", org: "МТС" } }, mua: [{ n: "Thunderbird", os: "Windows", k: "pc", ts: now - 7200 }, { n: "Apple Mail", os: "iPhone", k: "phone", ts: now - 90000 }] };
  R.myqr = R.myqr || { svg: R.adm_qr.svg, url: "https://mail.example.net/?go=setup" };
  R.mylogmap = { n: 6, list: [{ org: "mts.ru", n: 3, last: now - 1800, ips: ["198.51.100.23", "198.51.100.40", "198.51.100.77"] }, { org: "локальная сеть", n: 1, last: now - 7200, ips: ["192.168.1.15"] },
    { org: "telekom.de", n: 1, last: now - 86400 * 6, ips: ["203.0.113.8"] }, { org: "", n: 1, last: now - 86400 * 20, ips: ["192.0.2.55"] }] };
  R.adm_net = () => ({ nat: true, hp: "no", hts: now - 1200, rts: now - 900, ip: "203.0.113.10", lip: "192.168.1.20",
    mt: '/ip firewall nat add chain=dstnat src-address=192.168.1.0/24 dst-address=203.0.113.10 protocol=tcp dst-port=25,80,443 action=dst-nat to-addresses=192.168.1.20 comment="js-mail hairpin"\n/ip firewall nat add chain=srcnat src-address=192.168.1.0/24 dst-address=192.168.1.20 protocol=tcp dst-port=25,80,443 action=masquerade comment="js-mail hairpin"',
    rbl: [{ k: "ip", n: "Spamhaus", z: "zen.spamhaus.org", st: "ok", u: "https://check.spamhaus.org/" }, { k: "ip", n: "Barracuda", z: "b.barracudacentral.org", st: "bad", u: "https://www.barracudacentral.org/rbl/removal-request" }, { k: "ip", n: "SpamCop", z: "bl.spamcop.net", st: "ok", u: "" }, { k: "dom", n: "Spamhaus DBL", z: "example.com", st: "ok", u: "" }] });
  R.adm_sec = (a) => { const n = P.get("sec") || "", I = (k, g, st, t, d, fix, go) => ({ k, g, st, t, d: d || "", fix: !!fix, go: go || "" });
    if (a.op === "lock") return { conf: true, days: P.get("lock") === "on" || P.get("lock") === "fail" ? 30 : 0, last: P.get("lock") === "on" ? { ts: now - 7200, st: "ok", n: 412 } : P.get("lock") === "fail" ? { ts: now - 7200, st: "fail", msg: "у ключа хранилища нет прав (AccessDenied)" } : null };
    if (a.op === "changes") return { list: [{ ts: now - 3600, k: "ssh", t: "Вход по SSH с нового адреса: ivan · 203.0.113.7 · Нидерланды · example-hosting.net · по паролю в 14:20" }, { ts: now - 90000, k: "cron", t: "Новое задание по расписанию: /etc/cron.d/backup-site" }, { ts: now - 200000, k: "key", t: "Новый ключ SSH у ivan: ivan@laptop (SHA256:Zk1xExampleFingerprint)" }] };
    if (a.op === "rules") return { list: [{ a: "anna@example.com", k: "fwd", to: "anna.home@example.net", keep: true, name: "" }, { a: "ivan@example.com", k: "hide", to: "в корзину", name: "Банк" }] };
    if (a.op) { window.LOGQ && LOGQ.push("sec " + JSON.stringify(a)); return { ok: true, message: "Готово" }; }
    const ok = [I("fw", "srv", "ok", "Брандмауэр включён", "Снаружи открыты только нужные порты."), I("ports", "srv", "ok", "Лишних открытых портов нет", "Все порты, которые слушает сервер, нужны почте."), I("f2b", "srv", "ok", "Подбор пароля SSH блокируется", "Fail2ban закрывает доступ после пяти ошибок."), I("uid0", "srv", "ok", "Полные права только у root", "Других пользователей с номером 0 нет."), I("att", "mail", "ok", "Об опасных вложениях предупреждаем", "Перед программой, скриптом или архивом с паролем панель спросит ещё раз."), I("jsm", "bak", "ok", "JS Mail свежая", "Версия 1.39.0. Обновления проверяются по подписи автора.")];
    return { ts: now, att: "warn", items: n === "ok" ? ok.concat([I("adm2", "acc", "ok", "У администраторов включён второй фактор", "Опасные действия в панели тоже просят код из приложения.")]) : ok.concat([
      I("adm2", "acc", "bad", "Администраторы без второго фактора: 1", "admin@example.com. Один украденный пароль откроет всю почту. Включается в «Профиле».", false, "prof"),
      I("sshr", "srv", "warn", "root входит по SSH с паролем", "Имя root знают все, остаётся подобрать пароль. Исправление запретит root вход по паролю: заходите своим пользователем и выполняйте su или sudo, вход root по ключу останется.", true),
      I("chg", "acc", "warn", "Изменения на сервере за неделю: 3", "Новые пользователи, ключи, задания, входы по SSH. Посмотрите, ваши ли они.", false, "changes"),
      I("fwd", "mail", "warn", "Правил, уводящих или прячущих письма: 2", "Проверьте, что их поставили сами владельцы ящиков.", false, "rules"),
      I("osupd", "bak", "warn", "Ждут исправления безопасности: 4", "Обычно ставятся ночью; можно сейчас — почта не останавливается.", true),
      I("lock", "bak", "warn", "Бэкапы можно стереть с сервера", "Взломщик удалит и почту, и копии. Включите защиту копий в «Бэкапах».", false, "c_backup")]) }; };
  // Код перед опасным действием: code2=1 — первый запрос с просьбой кода, 111111 — неверный
  if (P.has("code2")) R.adm_pass = (a) => (!a.code2 ? { error: "Подтвердите действие кодом из приложения", code2: true } : a.code2 === "111111" ? { error: "Код не подошёл — введите свежий", code2: true, bad: true } : { ok: true, password: "Dem0-Passw0rd" });
  // Письмо с ссылками-обманками и опасными вложениями
  if (P.has("trap")) { R.mymail = { subj: "Срочно: подтвердите счёт", from: "Служба безопасности <info@bills.example.net>", fe: "info@bills.example.net", to: "admin@example.com", toe: ["admin@example.com"], cce: [], ts: iso(3600), role: "inbox", text: "x", auth: { spf: "pass", dkim: "none", dmarc: "none" },
      html: '<div style="font-family:Arial"><p>Подтвердите счёт:</p><p><a id="l1" href="https://sberbank.example.net/login?id=4417">www.sberbank.ru</a></p><p><a id="l2" href="https://example.org/help">Помощь</a></p></div>',
      att: [{ name: "Счёт №4417.pdf.js", type: "application/javascript", size: 18432 }, { name: "Документы.zip", type: "application/zip", size: 240000 }, { name: "Договор.pdf", type: "application/pdf", size: 90000 }] };
    const u0 = R.myatt.url; R.myatt = (a) => (a.n === 0 ? { url: u0, w: { k: "exe", n: [], hid: false } } : a.n === 1 ? { url: u0, w: { k: "enc", n: ["Счёт.exe"] } } : { url: u0 }); }
  R.adm_ips = (a) => (a.op ? { ok: true, message: "Готово" } : { blocked: [
    { id: "b0", ip: "198.51.100.31", why: "clientProbe", ts: now - 1200, till: now + 600000, src: "st", org: "example-isp.net", cc: "RU" },
    { id: "b1", ip: "203.0.113.45", why: "authFailure", ts: now - 5400, till: now + 80000, src: "st", org: "example-hosting.net", cc: "NL", k: "dc" },
    { ip: "198.51.100.77", why: "f2b:sshd", ts: 0, till: 0, src: "f2b", org: "", cc: "NL", k: "vpn" }],
    allowed: [{ id: "a1", ip: "192.168.0.0/16", note: "", sys: true, ts: now - 864000 }, { id: "a2", ip: "203.0.113.10", note: "Офис", sys: false, ts: now - 86400 }] });
  R.adm_restore = (a) => (a.op === "snaps" ? { list: Array.from({ length: 17 }, (_, i) => ({ id: "a1b2c3" + (10 + i), ts: now - 86400 * i - 3600 * 5, size: 4.1e9 - i * 3e7, add: 4e7 + (i % 5) * 1e7 })).filter((_, i) => i !== 6) }
    : a.op === "status" ? { st: P.has("rsrun") ? { st: "run", addr: "anna@example.com", msg: "Копирую письма", n: 120, tot: 480, upd: now } : null } : { ok: true, message: "Восстановление началось" });
  R.adm_mua = () => ({ ok: true, message: "Программа указана" });
  R.adm_logins = (a) => ({ hrs: Array.from({ length: a.d === 3 ? 72 : 24 }, (_, i) => [now - i * 3600, [6, 9, 14, 11, 8, 3, 1, 0][i % 8] + (i % 5), i === 3 || i === 4 ? 18 : i % 7 === 0 ? 2 : 0]), geo: now - 3600, mua: { "admin@example.com": { l: [], c: 0 }, "anna@example.com": { l: [{ n: "Thunderbird", os: "Windows", k: "pc", ts: now - 7200 }], c: 12, set: { n: "Apple Mail", os: "iPhone", k: "phone" } } }, d: a.d === 3 ? 3 : 1, fails: [
    { ts: now - 600, ip: "203.0.113.77", via: "imaps", n: 38, an: 12, who: [{ a: "admin@example.com", real: true }, { a: "test" }, { a: "support" }, { a: "postmaster@example.com" }, { a: "sales" }], cc: "SA", cn: "SA", org: "Example Cloud", bl: true },
    { ts: now - 5000, ip: "192.0.2.200", via: "submissions", n: 4, an: 1, who: [{ a: "anna@example.com", real: true }], cc: "RU", cn: "Россия", org: "Example Telecom" },
    { ts: now - 9100, ip: "198.51.100.88", via: "smtp", n: 2, an: 0, who: [], cc: "US", cn: "США", org: "" }, { ts: now - 9900, ip: "172.19.0.3", via: "http", n: 1, an: 1, who: [{ a: "info@example.com", real: true }], inn: true }], list: [
    { ts: now - 120, a: "admin@example.com", ip: "198.51.100.23", via: "imaps", n: 27, cc: "RU", cn: "Россия", org: "Example Telecom", me: true },
    { ts: now - 900, a: "admin", ip: "172.18.0.1", via: "http", n: 14, inn: true },
    { ts: now - 4000, a: "anna@example.com", ip: "203.0.113.52", via: "imaps", n: 165, cc: "RU", cn: "Россия", org: "Пример Мобайл", pw: "Телефон Анны" },
    { ts: now - 9000, a: "anna@example.com", ip: "192.0.2.121", via: "submissions", n: 2, cc: "NL", cn: "Нидерланды", org: "Example Hosting", k: "dc", nw: true },
    { ts: now - 20000, a: "admin", ip: "172.18.0.7", via: "http", n: 4, inn: true },
    { ts: now - 70000, a: "admin@example.com", ip: "172.19.0.3", via: "http", n: 2, inn: true }] });
  R.adm_whatsnew = () => ({ cur: "__JSV__", newv: "9.9.0", bak: "1.0.0", rts: now - 86400 * 3, notes: [{ v: "9.9.0", items: ["Очередь отправки и «Где письмо?» в мини-приложении", "Блокировки IP и свои адреса", "Восстановление одного ящика из бэкапа"] }] });
  R.adm_slow = () => ({ n: 1843, p50: 240, p95: 1650, top: [
    { a: "mymails", n: 412, p50: 610, p95: 3400, max: 5200 }, { a: "adm_health", n: 18, p50: 1900, p95: 2600, max: 2900 },
    { a: "dash", n: 96, p50: 380, p95: 1100, max: 1700 }, { a: "mymail", n: 233, p50: 260, p95: 720, max: 1300 }, { a: "me", n: 301, p50: 90, p95: 210, max: 480 }] });
  R.adm_stats = () => ({ m: "2026-12", months: ["2026-12", "2026-11"], tot: { in: 1834, out: 642, spam: 211, rcpt: 903, ban: 17 },
    out: [{ a: "ivan@example.com", n: 210 }, { a: "anna@example.com", n: 160 }, { a: "sales@example.com", n: 72 }], in: [{ a: "info@example.com", n: 512 }, { a: "anna@example.com", n: 301 }],
    spam: [{ a: "info@example.com", n: 120 }, { a: "ivan@example.com", n: 33 }], dom: [{ d: "example.com", in: 1500 }, { d: "example.org", in: 334 }],
    grow: [{ a: "anna@example.com", now: 3e9, was: 2.6e9, d: 4e8 }, { a: "ivan@example.com", now: 1.2e9, was: 1.1e9, d: 1e8 }], hours: P.has("nohr") ? null : Array.from({ length: 7 }, (_, w) => Array.from({ length: 24 }, (_, h) => (h > 7 && h < 20 && w < 5 ? 6 + ((h * 7 + w * 5) % 17) : (h + w) % 11 === 0 ? 3 : 0))), pdays: Array.from({ length: 30 }, (_, i) => ({ d: i + 1, n: 55 + ((i * 29) % 60), in: 40 + ((i * 17) % 45) })), since: "1 2026-12", prev: { in: 1620, out: 700, spam: 160, rcpt: 950, ban: 25 }, days: Array.from({ length: 21 }, (_, i) => ({ d: i + 1, in: 60 + ((i * 37) % 50), out: 20 + ((i * 13) % 25), spam: 5 + ((i * 7) % 12) })) });
  R.adm_audit = () => ({ who: ["Админ", "Мария"], list: [{ ts: now - 300, who: "Админ", act: "adm_regok", tx: "одобрена заявка", det: "nastya@example.org" }, 
    { ts: now - 600, who: "Админ", act: "adm_boxadd", tx: "создан ящик", det: "petr@example.com" },
    { ts: now - 4000, who: "Мария", act: "adm_ips:unban", tx: "разблокирован IP", det: "203.0.113.77 · unban" },
    { ts: now - 90000, who: "Админ", act: "adm_mb:quota", tx: "изменён размер ящика", det: "anna@example.com · quota" }] });
  R.adm_notif = (a) => (a.op === "list" || !a.op ? { seen: now - 5000, unread: 2, list: [
    { ts: now - 1200, h: "⚠️ Вход в ящик с нового места", t: "ivan@example.com\nIP 203.0.113.45", lvl: "warn" },
    { ts: now - 3000, h: "💾 Бэкап выполнен", t: "Снимок a1b2c3d4 · 1,2 ГБ", lvl: "info" },
    { ts: now - 90000, h: "🔄 Обновление JS Mail", t: "Версия 1.35.0", lvl: "info" }] } : { ok: true, key: "BExampleKeyOnlyForTests" });
  R.adm_dadm = () => ({ ok: true, domains: ["example.com", "example.org"], list: [{ a: "maria@example.org", doms: ["example.org"] }] });
  R.adm_tpl = () => ({ ok: true, shared: ["sales@example.com", "support@example.com"], list: [{ id: "0a1b2c3d", name: "Бухгалтерия", q: 10, sig: "С уважением,\n{name}\nБухгалтерия", sh: ["support@example.com"] }] });
  R.adm_bulk = (a) => ({ ok: true, n: (a.list || []).length, bad: [], message: "Готово" });
  R.adm_av = (a) => (P.get("av") === "1" || a.op === "on" ? { on: true, run: true, mem: 1180, found: 3, db: 1797836000, total: 7900, free: 3100, need: 1400, needTotal: 3000, st: null } : { on: false, run: false, mem: null, found: 0, db: null, total: 7900, free: 3100, need: 1400, needTotal: 3000, st: null });
  R.adm_dkim = (a) => ({ ok: true, dk: { keys: [], pend: a.op === "new", ready: false, age: 0, since: 0, till: 0 } });
  R.adm_domdns = (a) => ({ ...(window.__un ? { un: 3, age: a.op === "peek" ? 7200 : 0 } : {}), dom: a.dom, zone: a.dom, host: "mail.example.com", ok: 3, need: 3, ns: ["ns1.reg.ru", "ns2.reg.ru"], dns: "1.1.1.1", ex: { dnssec: "nods", bimi: "", dmarc: "quarantine", dkim: { keys: [{ sel: "v1-rsa-20251201", st: "active", alg: "rsa", day: 1764547200, dns: null }, { sel: "v1-ed25519-20251201", st: "active", alg: "ed25519", day: 1764547200, dns: null }], pend: false, ready: false, age: 385, since: 0, till: 0 } }, rows: [
    { req: true, zone: a.dom, n: "@", full: a.dom, t: "MX", pr: "10", w: "", port: "", v: "mail.example.com", st: "diff", cur: "10 mx.old-hosting.example" },
    { req: true, zone: a.dom, n: "@", full: a.dom, t: "TXT", pr: "", w: "", port: "", v: "v=spf1 mx -all", st: "ok", cur: "" },
    { req: true, zone: a.dom, n: "_dmarc", full: "_dmarc." + a.dom, t: "TXT", pr: "", w: "", port: "", v: "v=DMARC1; p=quarantine; rua=mailto:postmaster@" + a.dom, st: "ok", cur: "" },
    { req: true, zone: a.dom, n: "202612r._domainkey", full: "202612r._domainkey." + a.dom, t: "TXT", pr: "", w: "", port: "", v: "v=DKIM1; k=rsa; h=sha256; p=MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAx0example0key0only0for0tests0x0example0key0only0for0tests0x0example0key0only0for0tests0x0example0key0only0for0tests0x0example0key0only0for0tests0x0example0key0only0for0tests0x0example0key0only0for0tests0x0example0key0only0for0tests0x0example0key0only0for0tests0x0example0key0only0for0tests0x0example0key0only0for0tests0x0example0key0only0for0tests0", st: P.has("dkcut") ? "diff" : "miss", cur: P.has("dkcut") ? "v=DKIM1;k=rsa;h=sha256;p=MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAx0example0key0only0for0tests0x0example0key0only0for0tests0x0example0key0only0for0tests0x0example0key0only0for0tests0x0example0key0only0for0tests0x0example0key0only0for0tests0x0e" : "", cut: P.has("dkcut") ? 246 : 0 },
    { req: true, zone: a.dom, n: "202612e._domainkey", full: "202612e._domainkey." + a.dom, t: "TXT", pr: "", w: "", port: "", v: "v=DKIM1; k=ed25519; h=sha256; p=Example0Ed25519Key0ForTests0Only=", st: "miss", cur: "" },
    { req: true, zone: "", n: "203.0.113.10", full: "203.0.113.10", t: "PTR", pr: "", w: "", port: "", v: "mail.example.com", st: "ok", cur: "", ptr: true, nat: false },
    { req: false, zone: a.dom, n: "_imaps._tcp", full: "_imaps._tcp." + a.dom, t: "SRV", pr: "0", w: "1", port: "993", v: "mail.example.com", st: "miss", cur: "" },
    { req: false, zone: a.dom, n: "autoconfig", full: "autoconfig." + a.dom, t: "CNAME", pr: "", w: "", port: "", v: "mail.example.com", st: "ok", cur: "" }] });
  R.adm_bimi = (a) => (a.op === "set" ? { ok: true, message: "Логотип загружен — добавьте запись в DNS" } : { ok: true, message: "Логотип убран" });
  R.adm_status = (a) => (a.op === "st" ? { on: true, url: "https://mail.example.com/js-mail-app/status", s: { ts: Math.floor(Date.now() / 1000) - 120, state: "ok", up30: 99.93, svc: [{ k: "in", n: "Приём писем", ok: true }, { k: "out", n: "Отправка писем", ok: true }, { k: "imap", n: "Почта в программах и на телефоне", ok: true }] } } : { ok: true, message: "Готово" });
  R.adm_monitor = (a) => (a.op === "st" ? { on: false, host: "", kind: "", last: null } : { ok: true, message: "Готово" });
  // Свой адрес панели: wh=on — подключён, wh=run — подключается
  // Тест доставки не пройден; запустили его снова — прошёл, и проблема исчезает
  if (P.get("deltest")) {
    let st = "", t0 = 0;
    R.adm_health = () => ({ ts: now - 1200, n: st === "ok" ? 0 : 1, stale: false, sections: st === "ok" ? [] : [{ id: "mail", icon: "📬", name: "Доставка писем", items: [{ cat: "mail", text: P.get("deltest") === "2" ? "Тест доставки 27.12 06:10 не пройден — js-mail test-send" : "Тест доставки сегодня 06:10 не пройден: Mail.ru: example.com: временно отказал отправителю (451): try later", fix: "Повторите тест.", job: "testsend" }] }] });
    R.adm_job = () => { st = "ok"; t0 = Math.floor(Date.now() / 1000); return { message: "Проверяю доставку" }; };
    R.adm_jobst = () => ({ job: { act: "testsend", t0, end: t0 + 1, now: Math.floor(Date.now() / 1000), state: "ok" } });
  }
  let WH = P.get("wh") || "";
  R.adm_webhost = (a) => {
    if (a.op === "set") { WH = "run"; return { ok: true, message: "Подключаю " + a.h }; }
    if (a.op === "off") { WH = ""; return { ok: true, message: "Убираю свой адрес" }; }
    const b = { host: WH === "on" ? "mail.example.org" : "", url: WH === "on" ? "https://mail.example.org/" : "https://mail.example.com/js-mail-app/", app: "https://mail.example.com/js-mail-app/", ip: "203.0.113.10", mh: "mail.example.com", sug: "mail.example.org", st: WH === "run" ? { st: "run", h: "mail.example.org" } : {} };
    return a.h ? Object.assign(b, { q: a.h, dns: a.h === "mail.example.org" ? { ok: false, cur: "" } : { ok: true, cur: "203.0.113.10" } }) : b;
  };
  // Папка: сведения перед удалением, очистка с «Вернуть», автоочистка; bigbin — в «Корзине» много писем (кнопка с удержанием)
  if (P.get("bigbin")) R.myfolders.folders.find((x) => x.id === "f5").total = 120;
  R.myfolder = (a) => {
    const f = R.myfolders.folders.find((x) => x.id === a.id) || {}, bin = f.role === "trash" || f.role === "junk";
    if (a.op === "info") return { n: f.total || 0, size: 12.4e6, est: false, old: iso(86400 * 40), kids: a.id === "f6" ? 1 : 0, list: [{ from: "Книжный клуб", subj: "Подборка книг на зимние каникулы", ts: iso(86400 * 2) }, { from: "Сервис доставки", subj: "Ваш заказ передан курьеру", ts: iso(86400 * 5) }].slice(0, f.total || 0), auto: Number(P.get("autoc") || 0) };
    if (a.op === "clear") return { ok: true, n: f.total || 0, message: bin ? "Удалено насовсем: " + f.total : "В «Корзину»: " + f.total, back: bin ? undefined : ["m1", "m2"] };
    if (a.op === "back") return { ok: true, n: 2, message: "Вернулось писем: 2" };
    if (a.op === "auto") return { ok: true, auto: a.days, message: a.days ? "Письма старше " + a.days + " дн. будут удаляться сами" : "Автоочистка выключена" };
    return { ok: true, message: "Готово" };
  };
  // Привязанный ящик: «Мой ящик» с acc — его сводка; lnadm — администратору предложен ящик на другом домене
  const MY0 = R.my; R.my = (x) => (x && x.acc ? { box: Object.assign({}, MY0.box, { a: x.acc, q: 0, used: 2.1e8, unread: 2, lfrom: "Книжный клуб", ask: null }) } : MY0);
  if (P.get("lnadm")) R.mylinks = () => ({ list: [], sug: ["admin@example.org"], adm: true });
  if (P.get("lastbox")) localStorage.setItem("jsm_lastbox", JSON.stringify({ a: "ivan@example.com", n: "Иван Петров" }));
  if (P.get("lnkfail")) R.wlogin = () => ({ error: "Неверный адрес или пароль", left: 4, lnk: true });
  // Большие файлы ссылкой и уведомления на устройстве; push=1 — подставная подписка браузера
  R.mybig = (a) => (a.op === "del" ? { ok: true, message: "Файл удалён — ссылка больше не работает" } : { mb: 1024, days: 14, list: P.get("bigno") ? [] : [{ id: "a".repeat(40), n: "Съёмка склада.mp4", s: 412000000, ts: now - 90000, exp: now + 12 * 86400, dl: 2 }, { id: "c".repeat(40), n: "Чертежи цеха, все листы.zip", s: 68000000, ts: now - 9000, exp: now + 14 * 86400, dl: 0 }] });
  R.adm_big = (a) => ({ ok: true, message: "Готово", mb: a.op === "set" ? a.mb : 1024, days: 14, n: 7, s: 1300000000 });
  R.mypush = (a) => (a.op === "vapid" ? { key: "BEl6" + "A".repeat(83) } : a.op === "sub" ? { ok: true, message: "Уведомления включены на этом устройстве" } : { ok: true, left: false, message: "Уведомления на этом устройстве выключены" });
  if (P.get("push")) { let sb = null; const g = { pushManager: { getSubscription: async () => sb, subscribe: async () => (sb = { toJSON: () => ({ endpoint: "https://push.example.net/1", keys: {} }), unsubscribe: async () => { sb = null; window.UNSUB = true; } }) } };
    Object.defineProperty(navigator, "serviceWorker", { value: { ready: Promise.resolve(g), getRegistration: async () => g, register: async () => g, addEventListener: () => null } });
    let pm = "default"; window.PushManager = window.PushManager || function () {}; window.Notification = { get permission() { return pm; }, requestPermission: async () => (pm = "granted") }; }
  window.LOGQ = [];
  if (P.get("ws")) { sessionStorage.setItem("jsm_sid", "w.testsession0123456789abcdef"); localStorage.setItem("jsm_wsid", "w.testsession0123456789abcdef"); }
  R.mymatts = (a) => ({ m: Object.fromEntries((a.ids || []).map((x, i) => [x, i % 2 ? [{ i: 0, n: "Договор поставки № 18 от 21 декабря.docx", z: 48000, t: "application/msword" }] : [{ i: 0, n: "отчёт-ноябрь.pdf", z: 482000, t: "application/pdf" }, { i: 1, n: "смета.xlsx", z: 38000, t: "application/vnd.ms-excel" }, { i: 2, n: "фото-склада.jpg", z: 1250000, t: "image/jpeg" }]])) });
  if (P.get("genuine")) { const m1 = R.mymail; R.mymail = (a) => Object.assign({}, m1(a), { auth: { spf: "pass", dkim: "pass", dmarc: "pass", srv: P.get("genuine") === "bad" ? "mx.evil.test" : "mail.example.com" } }); }
  // Свой бренд: brand=1 — страница уже с ним (как после hook.js); загрузка картинок — сразу «готово»
  { let B = P.get("brand") ? { name: "Ромашка", acc: "green", logo: false, v: "1" } : null; if (B) window.JSMB = B;
    R.adm_brand = (a) => { if (a.op === "set") { window.BRSET = a; B = { name: a.name, acc: a.acc, logo: !!a.logo, v: "2" }; } if (a.op === "reset") B = null; return Object.assign({ brand: B, dom: "example.com", host: "mail.example.com", wm: "rc" }, a.op ? { ok: true, message: "Готово" } : {}); };
    const X = window.XMLHttpRequest; window.UPS = [];
    window.XMLHttpRequest = function () { const x = new X(); let up = false, big = false; const o0 = x.open, s0 = x.send, h0 = x.setRequestHeader;
      x.open = function (m, u) { up = /(up|big)$/.test(u); big = /big$/.test(u); if (!up) o0.apply(x, arguments); }; x.setRequestHeader = function () { if (!up) h0.apply(x, arguments); };
      x.send = function (f) { if (!up) return s0.apply(x, arguments); window.UPS.push(f); setTimeout(() => { Object.defineProperty(x, "status", { value: 200 }); Object.defineProperty(x, "responseText", { value: JSON.stringify(big ? { big: String(window.UPS.length).padStart(40, "b"), size: f.size, exp: 1767225600 + 14 * 86400 } : { f: String(window.UPS.length).padStart(32, "a") }) }); x.onload(); }, 20); };
      return x; }; }
  window.fetch = async (u, o) => {
    const q = JSON.parse((o && o.body) || "{}"), a = q.action || q.pre; window.LOGQ.push(a + (a === "multi" ? ":" + q.args.list.map((x) => x.action).join(",") : ""));
    await new Promise((r) => setTimeout(r, 60));
    const body = typeof R[a] === "function" ? R[a](q.args || {}) : R[a] !== undefined ? R[a] : { ok: true, message: "Готово" };
    // Отпечатки ответов, как в src/hook/hook.js: не изменилось — {_s: 1}
    const slim = (x, h) => { if (typeof h !== "string" || !x || x.error) return x; const t = JSON.stringify(x); let n = 5381; for (let i = 0; i < t.length; i++) n = ((n * 33) ^ t.charCodeAt(i)) >>> 0; n = "h" + n + "." + t.length; if (n === h) { window.SAMEN = (window.SAMEN || 0) + 1; return { _s: 1 }; } return Object.assign(JSON.parse(t), { _h: n }); };
    const out = a === "multi" && body.res ? { res: body.res.map((x, i) => slim(x, q.args.list[i]._h)) } : slim(body, q._h);
    return { status: 200, json: async () => JSON.parse(JSON.stringify(out)) };
  };
})();
