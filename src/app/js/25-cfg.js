// ---------- Настройки сервера: разделы в левом меню, на телефоне — вкладка «Ещё»
let HLD = null, CFGJ = "";
// [вкладка, значок, название, раздел бота, что внутри]
// Шестое поле — раздел, внутрь которого вложен этот: в меню его нет, ссылка ведёт к его части в родителе
const CFG = [
  ["c_mail", "mail", "Почта", "e/sec:mail", "очередь, лимиты, релей, веб-почта"],
  ["c_guard", "shield", "Защита", "e/sec:guard", "блокировки, спам-листы"],
  ["c_dns", "globe", "Домены и DNS", "e/sec:net", "домены, записи, SSL, порты"],
  ["c_backup", "cloud", "Бэкапы", "e/sec:backup", "S3, расписание"],
  ["c_upd", "up", "Обновления", "e/updates", "контейнеры, JS Mail, Debian"],
  ["c_ssl", "lock", "SSL", "e/ssl", "сертификаты", "c_dns"],
  ["c_notify", "bell", "Оповещения", "e/sec:notify", "что присылать в MAX", "c_access"],
  ["c_access", "userp", "Доступ", "e/people", "администраторы бота, оповещения"],
  ["c_wm", "in", "Веб-почта", "", "Roundcube или Nextcloud", "c_mail"],
  ["c_server", "server", "Сервер", "e/sec:server", "диск, перезагрузка, состояние"],
];
const CFGM = CFG.filter((c) => !c[5]), cfgKids = (k) => CFG.filter((c) => c[5] === k);
const cfgSec = (id) => (HLD && HLD.sections ? (HLD.sections.find((x) => x.id === id) || { items: [] }).items : []);
// Состояние раздела: [цвет, текст строки, значок в меню, цвет значка]
function cfgInfo(k, d) {
  if (!d) return ["mute", "", 0, ""];
  const it = (id) => cfgSec(id), first = (l) => (l.length ? " · " + e(l[0].text) : "");
  const now = Date.now() / 1000, ld = (t) => (t ? (now - t) / 86400 : 1e9);
  switch (k) {
    case "c_mail": {
      const p = it("mail"), q = d.queue || 0, m = (d.mail && d.mail.month) || { in: 0, out: 0 };
      return [p.length ? "bad" : q ? "warn" : "ok", (q ? q + " " + plural(q, "письмо ждёт", "письма ждут", "писем ждут") + " в очереди" : "Очередь пуста — все письма ушли") + " · за месяц принято " + m.in + ", отправлено " + m.out + first(p), p.length || q, p.length ? "" : "warn"];
    }
    case "c_guard": {
      const s = d.sec;
      if (!s) return ["ok", "Fail2ban следит за подбором паролей", 0, ""];
      return [s.fail > 50 ? "bad" : s.ban || (s.newl || []).length ? "warn" : "ok", "За сутки заблокировано " + s.ban + " IP · неудачных входов " + s.fail + (s.blocked ? " · сейчас в блоке " + s.blocked + " IP" : "") + ((s.newl || []).length ? " · входов с новых мест: " + s.newl.length : ""), 0, ""];
    }
    case "c_dns": {
      const p = it("dns");
      return [p.length ? "bad" : HLD ? "ok" : "mute", p.length ? p.length + " " + plural(p.length, "проблема", "проблемы", "проблем") + " с DNS" + first(p) : HLD ? "Записи DNS в порядке" + (HLD.ts ? " · проверка " + ago(HLD.ts) : "") : "Проверка ещё не выполнялась", p.length, ""];
    }
    case "c_backup": {
      const b = d.backup || {}, p = it("backup");
      if (!b.conf) return ["bad", "Бэкапы не настроены — если с сервером что-то случится, почту не вернуть", "!", "warn"];
      const x = ld(b.last);
      return [p.length || x >= 3 ? "bad" : x >= 1.5 ? "warn" : "ok", (b.last ? "Последний бэкап " + ago(b.last) : "Бэкап ещё ни разу не выполнялся") + first(p), p.length || (x >= 3 ? "!" : 0), ""];
    }
    case "c_upd": {
      const n = (d.upd || []).length, os = d.os || {}, c = n + (d.newv ? 1 : 0) + (os.n > 0 ? 1 : 0);
      const t = ["JS Mail " + e(d.version) + (d.newv ? " → есть " + e(d.newv) : " · последняя"), n ? n + " " + plural(n, "контейнер", "контейнера", "контейнеров") + " можно обновить" : "контейнеры свежие"];
      if (os.n > 0) t.push("Debian: " + os.n + " " + plural(os.n, "обновление", "обновления", "обновлений") + (os.sec ? ", из них безопасности " + os.sec : ""));
      if (os.reboot) t.push("нужна перезагрузка");
      // Обновления — не тревога: серый значок; жёлтый — только обновления безопасности
      return [c || os.reboot ? "warn" : "ok", t.join(" · "), c, os.sec ? "warn" : "info"];
    }
    case "c_ssl": {
      const p = it("ssl");
      if (d.ssl === null || d.ssl === undefined) return [p.length ? "bad" : "mute", p.length ? e(p[0].text) : "Нет данных о сертификатах", p.length, ""];
      return [p.length || d.ssl < 7 ? "bad" : d.ssl < 14 ? "warn" : "ok", "Ближайший сертификат истекает через " + d.ssl + " дн. · продлевается сам" + first(p), p.length || (d.ssl < 14 ? "!" : 0), p.length || d.ssl < 7 ? "" : "warn"];
    }
    case "c_notify": return ["acc", "Уведомления о проблемах, входах и письмах приходят в бот MAX", 0, ""];
    case "c_access": {
      const pp = d.people || {};
      return [pp.requests ? "warn" : "acc", "Пользователей: " + (pp.users || 0) + (pp.requests ? " · ждут решения: " + pp.requests : ""), 0, ""];
    }
    case "c_wm": {
      if (!d.wm || !d.wm.url) return ["mute", "Веб-почта не установлена", 0, ""];
      const ok = !!((d.services || []).find((x) => x.n === d.wm.label) || {}).ok;
      return [ok ? "ok" : "bad", e(d.wm.label) + (ok ? " работает" : " не запущена") + " · " + e(d.wm.url.replace("https://", "")), ok ? 0 : "!", ""];
    }
    case "c_server": {
      const p = it("res").concat(it("svc")), down = ((d.sys && d.sys.cont && d.sys.cont.down) || []).filter((x) => x.own);
      const dp = pct(d.disk.used, d.disk.total), mp = pct(d.mem.used, d.mem.total);
      return [p.length || down.length || dp >= 90 ? "bad" : dp >= 80 || mp >= 90 ? "warn" : "ok",
        "Работает " + e(d.uptime) + " · диск " + fmtB(d.disk.used) + " из " + fmtB(d.disk.total) + " · память " + mp + "%" + (down.length ? " · остановлено: " + down.length : "") + first(p), p.length + down.length, ""];
    }
  }
  return ["mute", "", 0, ""];
}
// Значки у пунктов меню и сумма — на вкладке «Ещё»
function cfgBadges() {
  const d = DASHD;
  if (!d) { if (admMode() && !cfgBadges.ld) { cfgBadges.ld = 1; call("dash").then((x) => { if (!DASHD) DASHD = x; cfgBadges(); }).catch(() => null); } return; }
  let sum = 0, bad = false, warn = false;
  for (const c of CFGM) {
    // Сбой во вложенном разделе — точка у родителя
    const [, , n0, cls0] = cfgInfo(c[0], d), kb = cfgKids(c[0]).map((x) => cfgInfo(x[0], d)).find((x) => x[2] && !x[3]);
    const n = n0 && !cls0 ? n0 : kb ? kb[2] : n0, cls = n0 && !cls0 ? cls0 : kb ? kb[3] : cls0;
    // В меню — только сбои, точкой без числа: подробности и предупреждения — в самом разделе
    setBadge(n && !cls ? 1 : 0, c[0], "dotb");
    if (n && cls !== "info") { sum += typeof n === "number" ? n : 1; if (!cls) bad = true; else warn = true; }
  }
  // «Ещё»: красный — только если где-то сбой; информационные значки (обновления) в сумму не входят
  setBadge(sum, "c_more", bad ? "" : warn ? "warn" : "info");
}
const cfgHead = (k, d) => {
  const [c, t] = cfgInfo(k, d), ico = { ok: "check", warn: "clock", bad: "ban", acc: "bell", mute: "clock" }[c] || "check";
  return t ? '<div class="card cfgh ' + c + '"><span class="tic" style="--c:var(--' + (c === "mute" ? "mute" : c) + ')">' + ic(ico) + '</span><div class="t">' + t + "</div></div>" : "";
};
// «Доступ» одним экраном: адрес панели, регистрация (переключатель), пользователи MAX и заявки
async function accessCard(el) {
  const d = await call("adm_users"), mode = d.reg.mode;
  if (!el.isConnected) return;
  const RMI = [["open", "zap", "Открытая", "ящик сразу"], ["req", "userp", "По заявкам", "вы решаете"], ["off", "lock", "Закрыта", "только вы"]];
  const row = (id, i, c, t, sub, right) => '<div class="li acr" id="' + id + '"><span class="tic" style="--c:var(--' + c + ')">' + ic(i) + '</span><div class="t"><div class="a">' + t + '</div><div class="muted">' + sub + "</div></div>" + (right || ic("chev", "chev")) + "</div>";
  el.innerHTML = '<h2>' + ic("userp") + " Кто и как попадает в почту</h2>" +
    '<div class="acg"><div class="acm"><div class="l">Регистрация через бота</div><div class="acs" role="radiogroup">' + RMI.map((x) => '<button role="radio" aria-checked="' + (x[0] === mode) + '" class="' + (x[0] === mode ? "on " + x[0] : "") + '" data-arm="' + x[0] + '">' + ic(x[1]) + "<b>" + x[2] + "</b><small>" + x[3] + "</small></button>").join("") + "</div></div>" +
    '<div class="list">' + row("acu", "user", "acc", "Пользователи MAX: " + d.users.length, "привязали ящик к боту — получают уведомления о письмах") +
    row("acq", "userp", d.requests.length ? "warn" : "ok", "Заявки" + (d.requests.length ? ": " + d.requests.length : ""), d.requests.length ? "ждут вашего решения" : "новых нет", d.requests.length ? '<span class="badge">' + d.requests.length + "</span>" + ic("chev", "chev") : "") +
    row("aci", "ticket", "acc", "Приглашения: " + d.invites.length, "ссылка, по которой ящик создаётся сразу") + "</div></div>";
  const toP = (t) => () => { PTAB = t; go("people"); };
  el.querySelector("#acu").onclick = toP("users"); el.querySelector("#acq").onclick = toP("req"); el.querySelector("#aci").onclick = toP("inv");
  el.querySelectorAll("[data-arm]").forEach((b) => (b.onclick = async () => {
    const k = b.dataset.arm; if (k === mode) return;
    if (k === "open" && !(await ask("Открыть регистрацию для всех? Любой, кто найдёт бота в MAX, сможет сразу создать себе ящик."))) return;
    try { await call("adm_regmode", { mode: k }); hap("s"); toast(k === "open" ? "Открытая регистрация включена" : k === "req" ? "Регистрация по заявкам" : "Регистрация закрыта"); accessCard(el); } catch (x) { fail(x); }
  }));
}
// Плитки-цифры вверху раздела: главное о разделе одним взглядом
function cfgKpi(k, d) {
  if (!d) return "";
  const now = Date.now() / 1000, m = (d.mail && d.mail.month) || {}, sc = d.sec, os = d.os || {}, ld = (t) => (t ? (now - t) / 86400 : 1e9);
  const T = (i, c, l, n, sub) => '<div class="ckt" style="--c:var(--' + c + ')"><span class="tic">' + ic(i) + '</span><div><div class="l">' + l + '</div><div class="n">' + n + '</div><div class="muted">' + (sub || "") + "</div></div></div>";
  let L = [];
  if (k === "c_backup") L = [T("cloud", !d.backup.conf ? "bad" : ld(d.backup.last) < 1.5 ? "ok" : "warn", "Последний бэкап", d.backup.conf ? (d.backup.last ? ago(d.backup.last) : "ещё не было") : "нет", d.backup.conf ? "каждую ночь в 03:00" : "не настроены"),
    T("disk", d.disk.days && d.disk.days < 30 ? "bad" : "acc", "Свободно на диске", fmtB(Math.max(0, d.disk.total - d.disk.used)), "из " + fmtB(d.disk.total)), T("mail", "acc", "Почта за месяц", (m.in || 0) + (m.out || 0), "принято и отправлено")];
  else if (k === "c_ssl") L = d.ssl === null ? [] : [T("lock", d.ssl < 7 ? "bad" : d.ssl < 20 ? "warn" : "ok", "Сертификат", "ещё " + d.ssl + " дн.", d.ssl < 20 ? "продлевается сам — проверьте, что прошло" : "продлится сам"), T("clock", "acc", "Действует до", fmtD(now + d.ssl * 86400), "Let’s Encrypt, 90 дней")];
  else if (k === "c_mail") L = [T("clock", d.queue ? "warn" : "ok", "В очереди", d.queue, d.queue ? "ждут отправки" : "все письма ушли"), T("in", "in", "Принято за месяц", m.in || 0, ""), T("send", "out", "Отправлено", m.out || 0, "за месяц"), T("spam", "spam", "Спам", m.spam || 0, "за месяц")];
  else if (k === "c_guard") L = [T("ban", "bad", "Блокировок", m.ban || 0, "за месяц"), sc ? T("shield", sc.ban ? "warn" : "ok", "Заблокировано IP", sc.ban, "за сутки" + (sc.blocked ? " · сейчас в блоке " + sc.blocked : "")) : "", sc ? T("lock", sc.fail > 50 ? "bad" : sc.fail ? "warn" : "ok", "Неудачных входов", sc.fail, "за сутки") : "", sc ? T("globe", sc.newl.length ? "warn" : "ok", "Входы с новых мест", sc.newl.length, "за сутки") : ""].filter(Boolean);
  else if (k === "c_upd") L = [T("pkg", d.newv ? "warn" : "ok", "JS Mail", e(d.version), d.newv ? "вышла " + e(d.newv) : "последняя"), T("up", (d.upd || []).length ? "warn" : "ok", "Контейнеры", (d.upd || []).length ? (d.upd || []).length + " обн." : "свежие", d.lupd && d.lupd.cont ? "обновлялись " + ago(d.lupd.cont) : ""),
    T("server", os.n ? "warn" : "ok", "Debian", os.n ? os.n + " пак." : "всё стоит", os.reboot ? "нужна перезагрузка" : os.sec ? "безопасность: " + os.sec : "")];
  else if (k === "c_server" && d.sys) { const mp = pct(d.mem.used, d.mem.total), dp = pct(d.disk.used, d.disk.total);
    L = [T("cpu", d.sys.cpu > 80 ? "bad" : d.sys.cpu > 50 ? "warn" : "ok", "Процессор", d.sys.cpu + "%", "ядер " + d.sys.cores), T("gauge", mp > 90 ? "bad" : mp > 75 ? "warn" : "ok", "Память", mp + "%", fmtB(d.mem.used) + " из " + fmtB(d.mem.total)),
      T("disk", dp > 90 ? "bad" : dp > 80 ? "warn" : "ok", "Диск", dp + "%", d.disk.days ? "хватит на ~" + d.disk.days + " дн." : fmtB(d.disk.used)), T("clock", "acc", "Без перерыва", e(d.uptime), "без перезагрузки")]; }
  return L.length ? '<div class="ckp">' + L.join("") + "</div>" : "";
}
// Веб-почта: превью окна в цветах программы, статус и действия
function wmCard(d) {
  if (!(d && d.wm && d.wm.url)) return "";
  // Карточка с превью: условное окно веб-почты в цветах программы, статус и действия
  const rc = d.wm.rc, svc = (d.services || []).find((x) => x.n === d.wm.label), up = !svc || svc.ok;
  const pv = '<div class="wmpv ' + (rc ? "rc" : "nc") + '" aria-hidden="true"><div class="wmb"><i></i><i></i><i></i><span>' + e(d.wm.url.replace("https://", "")) + '</span></div><div class="wmw"><div class="wms">' + (rc ? "<b></b><i></i><i></i><i></i><i></i>" : "<b></b><b></b><b></b><b></b>") +
    '</div><div class="wml2">' + [1, 2, 3, 4].map((n) => '<div class="wmr"><u></u><div><i style="width:' + (40 + n * 9) + '%"></i><i style="width:' + (70 - n * 6) + '%"></i></div></div>').join("") + "</div></div></div>";
  return '<div class="card wmc">' + pv + '<div class="wmt"><div class="wmn"><span class="tic">' + ic(rc ? "mail" : "cloud") + "</span><div><b>" + e(d.wm.label) + '</b><div class="muted">' + (rc ? "только почта · лёгкая, ~100 МБ памяти" : "облако: файлы, календари и почта") + "</div></div>" +
    '<span class="pill ' + (up ? "ok" : "bad") + '">' + ic(up ? "check" : "x") + (up ? "работает" : "остановлена") + "</span></div>" +
    '<div class="wmu">' + ic("globe") + "<span>" + e(d.wm.url.replace("https://", "")) + '</span><button class="dcp" id="wmcp" title="Скопировать адрес" aria-label="Скопировать адрес">' + ic("copy") + "</button></div>" +
    '<div class="btns"><a class="btn" href="' + e(d.wm.url) + '" target="_blank" rel="noopener">' + ic("share") + 'Открыть</a><button class="sec" id="wmsw">' + ic("refresh") + "Сменить на " + (rc ? "Nextcloud" : "Roundcube") + "</button></div></div></div>";
  }
// Разделы, где кнопки бота — полоской сверху; то, что на странице или в меню уже есть, не повторяем
const CFGBAR = { c_mail: /^(e\/(boxes|domains|queue|users|inv)|e\/wait:mbadd|u\/)/, c_dns: /^e\/domains$/ };
// «Доступ» — вкладками
let ACTB = "reg";
const ACT = [["reg", "userp", "Регистрация"], ["adr", "globe", "Адрес панели"], ["dad", "shield", "Помощники"], ["bot", "zap", "Бот"], ["ntf", "bell", "Оповещения"]];
const acPane = (k, x) => '<div class="acp' + (ACTB === k ? " on" : "") + '" data-ap="' + k + '">' + x + "</div>";
const cfgBack = () => '<button class="cfgbk" id="cfgbk">' + ic("chev") + "Настройки</button>";
async function vCfg(k) {
  const c = CFG.find((x) => x[0] === k);
  if (c[5]) { CFGJ = k; return go(c[5]); }
  const T = TAB, kids = cfgKids(k);
  const [d, hl, bx] = await Promise.all([DASHD ? Promise.resolve(DASHD) : call("dash").catch(() => null), HLD ? Promise.resolve(HLD) : call("adm_health").catch(() => null), k === "c_dns" ? call("boxes") : null]);
  if (TAB !== T) return;
  if (d) DASHD = d;
  if (hl) HLD = hl;
  // Бэкапы не настроены: красная строка и карточка «Настроить S3» — без плиток «нет» и формы восстановления
  const noBk = k === "c_backup" && d && d.backup && !d.backup.conf;
  let h = cfgBack() + cfgHead(k, d) + (noBk ? "" : cfgKpi(k, d));
  const ac = k === "c_access", bar = CFGBAR[k];
  if (ac && CFGJ) { ACTB = "ntf"; CFGJ = ""; }
  if (bar && c[3]) h += '<div id="cfgb">' + SK.card(1) + "</div>";
  if (k === "c_dns" && bx) h += domCard(bx);
  if (ac) h += '<div class="seg ptabs" role="tablist">' + ACT.map((y) => '<button role="tab" aria-selected="' + (ACTB === y[0]) + '" data-act="' + y[0] + '" class="' + (ACTB === y[0] ? "on" : "") + '">' + ic(y[1]) + "<span>" + y[2] + "</span></button>").join("") + "</div>" + acPane("reg", '<div class="card acx" id="acx">' + SK.card(3) + "</div>");
  if (k === "c_server") h += '<div class="card slw" id="slw">' + SK.card(2) + "</div>";
  h += '<div id="cfgx">' + (ac ? acPane("adr", "") + acPane("dad", "") : "") + "</div>";
  if (c[3] && !bar) h += ac ? acPane("bot", '<div id="cfgb">' + SK.card(4) + "</div>") : '<div id="cfgb">' + SK.card(4) + "</div>";
  // Вложенные разделы (SSL в «Доменах», веб-почта в «Почте», оповещения в «Доступе») — ниже своим блоком
  for (const x of kids) h += (ac ? '<div class="acp' + (ACTB === "ntf" ? " on" : "") + '" data-ap="ntf">' : "") + '<div class="cfgsub" id="cfgs-' + x[0] + '"><h2 class="cfgst">' + ic(x[1]) + " " + x[2] + "</h2>" + cfgHead(x[0], d) + (x[0] === "c_wm" ? wmCard(d) : "") + (x[3] ? '<div id="cfgb-' + x[0] + '">' + SK.card(3) + "</div>" : "") + "</div>" + (ac ? "</div>" : "");
  const M = $("#main");
  M.innerHTML = h;
  M.querySelector("#cfgbk").onclick = () => go("c_more");
  // На телефоне вкладки шире экрана: выбранная — на виду
  const acSee = () => { const b = M.querySelector("[data-act].on"), r = b && b.parentNode; if (r) r.scrollLeft = b.offsetLeft - r.offsetLeft - (r.clientWidth - b.offsetWidth) / 2; };
  acSee();
  M.querySelectorAll("[data-act]").forEach((b) => (b.onclick = () => {
    hap("s"); ACTB = b.dataset.act;
    M.querySelectorAll("[data-ap]").forEach((y) => y.classList.toggle("on", y.dataset.ap === ACTB));
    M.querySelectorAll("[data-act]").forEach((y) => { y.classList.toggle("on", y === b); y.setAttribute("aria-selected", y === b); });
    acSee();
  }));
  if (k === "c_dns" && bx) bindDom(M, bx);
  if (!noBk) cfgExtra(k, M.querySelector("#cfgx"));
  if (M.querySelector("#wmcp")) M.querySelector("#wmcp").onclick = () => copyText(d.wm.url, "Адрес веб-почты скопирован");
  if (M.querySelector("#cfgpp")) M.querySelector("#cfgpp").onclick = () => go("people");
  if (k === "c_server") slowCard(M.querySelector("#slw"));
  if (k === "c_access") accessCard(M.querySelector("#acx")).catch(() => { const x = M.querySelector("#acx"); if (x) x.remove(); });
  if (c[3]) botView(M.querySelector("#cfgb"), c[3], { home: true, bar: !!bar, skip: bar, ttl: c[2], top: () => { const el = M.querySelector("#cfgb"); if (el && el.getBoundingClientRect().top < 0) el.scrollIntoView({ block: "start", behavior: "smooth" }); } });
  for (const x of kids) if (x[3]) botView(M.querySelector("#cfgb-" + x[0]), x[3], { home: true, ttl: x[2] });
  if (CFGJ) { const t = M.querySelector("#cfgs-" + CFGJ); CFGJ = ""; if (t) setTimeout(() => t.scrollIntoView({ block: "start", behavior: "smooth" }), 300); }
  cfgBadges();
}
// «Скорость панели»: сколько отвечают запросы мини-приложения за сутки и какие — дольше всех
const SLOWN = { multi: "Открытие страницы", me: "Вход и профиль", my: "Мой ящик", my_more: "Мой ящик — лента", mymails: "Список писем", mymail: "Письмо",
  myfolders: "Папки", dash: "Обзор", boxes: "Ящики", box: "Карточка ящика", adm_events: "События", adm_health: "Проверка сервера", adm_stats: "Статистика",
  mysend: "Отправка письма", adm_bot: "Экран бота", adm_users: "Пользователи", news: "Новости", myprof: "Профиль" };
async function slowCard(el) {
  if (!el) return;
  let r; try { r = await call("adm_slow"); } catch (x) { el.remove(); return; }
  if (!el.isConnected) return;
  const sec = (ms) => (ms >= 1000 ? (ms / 1000).toFixed(ms >= 10000 ? 0 : 1).replace(".", ",") + " с" : ms + " мс");
  const cls = (ms) => (ms >= 3000 ? "bad" : ms >= 1200 ? "warn" : "ok");
  if (!r.n) { el.innerHTML = '<h2>' + ic("zap") + ' Скорость панели</h2><div class="muted">Запросов за сутки ещё не было — данные появятся, когда панелью попользуются.</div>'; return; }
  el.innerHTML = '<div class="chead"><h2>' + ic("zap") + ' Скорость панели <span class="muted" style="font-weight:400">· сутки</span></h2></div>' +
    '<div class="slwk"><div><b class="' + cls(r.p50) + '">' + sec(r.p50) + '</b><small>обычный ответ</small></div><div><b class="' + cls(r.p95) + '">' + sec(r.p95) + '</b><small>95 из 100 быстрее</small></div><div><b>' + r.n + "</b><small>" + plural(r.n, "запрос", "запроса", "запросов") + "</small></div></div>" +
    '<div class="slwl">' + r.top.map((x) => '<div class="slwr"><div class="t"><b>' + e(SLOWN[x.a] || x.a) + '</b><small>' + x.n + " " + plural(x.n, "раз", "раза", "раз") + " · обычно " + sec(x.p50) + " · дольше всего " + sec(x.max) + '</small></div><span class="pill ' + cls(x.p95) + '">' + sec(x.p95) + "</span></div>").join("") + "</div>" +
    '<div class="muted slwh">Справа — время, быстрее которого отвечают 95 запросов из 100. Больше 3 секунд — повод проверить нагрузку сервера («Процессор», «Память» выше).</div>';
}
// Телефон: все настройки списком, со значками и строкой состояния
async function vCfgMore() {
  const T = TAB;
  const [d, hl] = await Promise.all([DASHD ? Promise.resolve(DASHD) : call("dash").catch(() => null), HLD ? Promise.resolve(HLD) : call("adm_health").catch(() => null)]);
  if (TAB !== T) return;
  if (d) DASHD = d;
  if (hl) HLD = hl;
  const row = (c) => { const [t, s, n, cls] = cfgInfo(c[0], d);
    return '<div class="li cfgr" data-cg="' + c[0] + '"><span class="tic" style="--c:var(--' + (t === "bad" || t === "warn" ? t : "acc") + ')">' + ic(c[1]) + '</span><div class="t"><div class="a">' + c[2] + '</div><div class="muted">' + (s && t !== "ok" && t !== "acc" ? s : c[4]) + "</div></div>" +
      (n ? '<i class="badge cfgn' + (cls ? " " + cls : "") + '">' + n + "</i>" : "") + ic("chev", "chev") + "</div>"; };
  const top = '<div class="card"><div class="list">' +
    '<div class="li cfgr" data-cg="events"><span class="tic">' + ic("clock") + '</span><div class="t"><div class="a">События</div><div class="muted">что было на сервере за 3 дня</div></div>' + ic("chev", "chev") + "</div>" +
    (ME.box ? '<div class="li cfgr" id="cfgmine"><span class="tic" style="--c:var(--in)">' + ic("mail") + '</span><div class="t"><div class="a">Моя почта</div><div class="muted">' + e(ME.box) + "</div></div>" + ic("chev", "chev") + "</div>" : "") + "</div></div>";
  const G = [["Почта и защита", ["c_mail", "c_guard", "c_dns"]], ["Обслуживание", ["c_backup", "c_upd", "c_server"]], ["Бот MAX", ["c_access"]]];
  $("#main").innerHTML = top + G.map((g) => '<div class="card"><h2>' + g[0] + '</h2><div class="list">' + g[1].map((k) => row(CFG.find((c) => c[0] === k))).join("") + "</div></div>").join("") +
    '<div class="card"><h2>Отчёты</h2><div class="list">' + REP.map((r) => '<div class="li cfgr" data-cg="' + r[0] + '"><span class="tic">' + ic(r[1]) + '</span><div class="t"><div class="a">' + r[2] + '</div><div class="muted">' + { r_stats: "кто сколько отправляет и получает", r_trace: "что стало с письмом", r_audit: "кто из администраторов что менял" }[r[0]] + "</div></div>" + ic("chev", "chev") + "</div>").join("") +
    '<div class="li cfgr" id="cfgnt"><span class="tic">' + ic("bell") + '</span><div class="t"><div class="a">Уведомления</div><div class="muted">' + (NOTU ? "новых: " + NOTU : "то же, что приходит в MAX; пуш на телефон") + "</div></div>" + ic("chev", "chev") + "</div></div></div>";
  $("#main").querySelectorAll("[data-cg]").forEach((x) => (x.onclick = () => { hap("s"); go(x.dataset.cg); }));
  if ($("#cfgmine")) $("#cfgmine").onclick = () => setMode("");
  $("#cfgnt").onclick = () => notifSheet().catch(fail);
  cfgBadges();
}
