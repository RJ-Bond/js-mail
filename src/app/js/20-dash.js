// ---------- Обзор (администратор)
let DASHD = null;
document.addEventListener("click", (ev) => { if (ev.target.closest("#wmsw") && DASHD && DASHD.wm) wmSwitch(DASHD); });
function greet() { const hr = new Date().getHours(), first = (ME.name || "").split(" ")[0]; return (hr < 5 ? "Доброй ночи" : hr < 12 ? "Доброе утро" : hr < 18 ? "Добрый день" : "Добрый вечер") + (first ? ", " + first : ""); }
// Здоровье сервера одним числом: каждая часть весит своё, неизвестное не считается.
// Остановленная служба — не выше 59 %, другая срочная проблема — не выше 84 %, любое замечание — не выше 99 %
function healthOf(d, hl, ownDown, urgent) {
  const now = Date.now() / 1000, R = [], add = (k, i, t, w, f, v, attr) => R.push({ k, i, t, w, f, v, attr });
  const okS = d.services.filter((x) => x.ok).length, nS = d.services.length, stop = nS - okS + ownDown.length;
  add("svc", "pkg", "Службы", 25, nS ? Math.max(0, okS - ownDown.length) / nS : null, stop ? "стоит: " + stop : "все работают", ' data-to="svccard"');
  const S = (hl && hl.sections) || [], hn = S.length ? S.reduce((a, x) => a + x.items.length, 0) : d.health.n, seen = d.health.n !== null && !d.health.stale;
  add("chk", "shield", "Проверка", 25, !seen ? null : S.length ? S.filter((x) => !x.items.length).length / S.length : hn ? Math.max(0, 1 - hn * 0.2) : 1,
    !seen ? "ещё не шла" : hn ? hn + " " + plural(hn, "замечание", "замечания", "замечаний") : "норма", ' data-hst="1"');
  const bd = d.backup.last ? (now - d.backup.last) / 86400 : 1e9;
  add("bkp", "cloud", "Бэкап", 20, !d.backup.conf ? 0 : bd < 1.5 ? 1 : bd < 3 ? 0.6 : 0.2, !d.backup.conf ? "не настроен" : d.backup.last ? ago(d.backup.last) : "ещё не было", ' data-goto="c_backup"');
  const dp = pct(d.disk.used, d.disk.total), mp = pct(d.mem.used, d.mem.total), soon = d.disk.days && d.disk.days < 30;
  add("disk", "disk", "Диск", 10, dp >= 90 ? 0 : dp >= 80 || soon ? 0.5 : 1, dp + "%" + (soon ? " · на " + d.disk.days + " дн." : ""), ' data-to="diskcard" data-tr="disk"');
  add("ssl", "lock", "SSL", 10, d.ssl === null ? null : d.ssl >= 20 ? 1 : d.ssl >= 7 ? 0.5 : 0, d.ssl === null ? "нет данных" : "ещё " + d.ssl + " дн.", ' data-to="sec:ssl"');
  if (d.sys) add("cpu", "cpu", "Процессор", 3, d.sys.cpu >= 90 ? 0.4 : 1, d.sys.cpu + "%", ' data-to="syscard" data-tr="cpu"');
  add("mem", "gauge", "Память", 3, mp >= 90 ? 0.4 : 1, mp + "%", d.sys ? ' data-to="syscard" data-tr="mem"' : ' data-to="syscard"');
  const un = (d.upd || []).length + (d.newv ? 1 : 0), rb = !!(d.os && d.os.reboot), cd = d.lupd && d.lupd.cont ? (now - d.lupd.cont) / 86400 : 0;
  add("upd", "up", "Обновления", 4, un || rb ? 0.5 : cd > 120 ? 0.7 : 1, rb ? "перезагрузка" : un ? "есть: " + un : cd > 120 ? "давно не было" : "всё свежее", ' data-upd="1"');
  const K = R.filter((x) => x.f !== null), W = K.reduce((a, x) => a + x.w, 0);
  let p = W ? Math.round((K.reduce((a, x) => a + x.w * x.f, 0) * 100) / W) : 0;
  const cap = stop ? 59 : urgent ? 84 : K.some((x) => x.f < 1) ? 99 : 100;
  return { p: Math.min(p, cap), cap: p > cap ? cap : 0, stop, urgent, R };
}
const hpC = (x) => (x.f === null ? "mute" : x.f >= 1 ? "ok" : x.k === "svc" ? "bad" : x.f >= 0.5 ? "warn" : "bad");
function healthHtml(H) {
  const c = H.p >= 90 ? "ok" : H.p >= 60 ? "warn" : "bad", C = 2 * Math.PI * 52, low = H.R.filter((x) => x.f !== null && x.f < 1).sort((a, b) => b.w * (1 - b.f) - a.w * (1 - a.f));
  return '<div class="card hpc" id="hpcard" data-dk="hp">' + (festNY() ? '<i class="grl" aria-hidden="true"></i>' : "") + '<button type="button" class="hpr" id="hpwhy" title="Из чего складывается" style="--c:var(--' + c + ')"><svg viewBox="0 0 120 120" aria-hidden="true"><circle cx="60" cy="60" r="52"/><circle class="rg" cx="60" cy="60" r="52" stroke-dasharray="0 ' + C.toFixed(1) + '" data-da="' + ((C * H.p) / 100).toFixed(1) + " " + C.toFixed(1) + '" transform="rotate(-90 60 60)"/></svg><span><b>' + H.p + "<small>%</small></b></span></button>" +
    '<div class="hpt"><b>Сервер здоров на ' + H.p + '%</b><div class="muted">' + (low.length ? "Снижают: " + low.slice(0, 3).map((x) => x.t).join(", ") + (low.length > 3 ? " и ещё " + (low.length - 3) : "") : "Всё работает, замечаний нет") + '</div><button type="button" class="hpq" id="hpq">Из чего складывается' + ic("chev") + "</button></div>" +
    '<div class="hpl">' + H.R.map((x) => '<button type="button" class="hpi c-' + hpC(x) + '"' + x.attr + ">" + ic(x.i) + "<span><small>" + x.t + "</small><b>" + e(x.v) + "</b></span><i></i></button>").join("") + "</div></div>";
}
function healthSheet(H) {
  sheet("<h2>" + ic("gauge") + " Здоровье сервера — " + H.p + "%</h2>" + '<div class="hpw">' + H.R.map((x) => '<div class="hpwr c-' + hpC(x) + '">' + ic(x.i) + '<div class="t"><b>' + x.t + '</b><div class="muted">' + e(x.v) + '</div></div><span class="hpwb"><i style="width:' + (x.f === null ? 0 : Math.round(x.f * 100)) + '%"></i></span><em>' + (x.f === null ? "—" : String(Math.round(x.w * x.f * 10) / 10).replace(".", ",") + " из " + x.w) + "</em></div>").join("") + "</div>" +
    '<div class="muted" style="margin-top:10px">' + (H.cap ? (H.stop ? "Пока что-то остановлено, выше 59% не бывает." : H.urgent ? "Пока есть срочное в «Требует внимания», выше 84% не бывает." : "") + " " : "") + "Чего панель не знает, в счёт не идёт.</div>");
}
// Последний «Обзор» показываем сразу (пока крутится стрелка у «Сервер работает…»), свежий — следом, на том же месте
let DASHS = null;
async function vDash() {
  const n = go.n, live = () => TAB === "dash" && go.n === n, shown = () => !!document.querySelector("#main .greet");
  const was = shown();
  if (!DASHS) { const b = (BC.get() || {}).d || {}, g = (a) => b[preKey(a)] || null; if (g("dash")) DASHS = { d: g("dash"), hl: g("adm_health"), evs: g("adm_events"), rq: null }; }
  if (DASHS && !was) dashDraw(DASHS, false, true); else if (was) { const w = $("#dwait"); if (w) w.hidden = false; }
  const load = async () => {
    const hp = call("adm_health").catch(() => (DASHS ? DASHS.hl : null)), ep = call("adm_events").catch(() => (DASHS ? DASHS.evs : null));
    // Были заявки — спрашиваем их сразу, а не после сводки
    const wasRq = DASHS && DASHS.d.people && DASHS.d.people.requests, rp = wasRq ? call("adm_users").catch(() => null) : null;
    const d = await call("dash"), s = { d, hl: DASHS && DASHS.hl, evs: DASHS && DASHS.evs, rq: DASHS && DASHS.rq };
    if (live() && !shown()) dashDraw(s, false, true);
    [s.hl, s.evs, s.rq] = await Promise.all([hp, ep, d.people && d.people.requests ? rp || call("adm_users").catch(() => null) : null]);
    DASHS = s;
    if (live()) dashDraw(s, shown(), false);
  };
  if (!DASHS || was) return load();
  load().catch((x) => {
    if (!live()) return;
    if (x.message === "auth") { $("#main").innerHTML = errBox("Откройте панель из бота в MAX ещё раз — кнопка «📊 Панель».", true); if ($("#rt")) $("#rt").onclick = () => go("dash"); return; }
    const w = $("#dwait"); if (w) w.hidden = true;
    fail(x);
  });
}
// again — перерисовка поверх показанного: без повторных анимаций и прыжка страницы; wait — свежие данные ещё в пути
function dashDraw(s, again, wait) {
  const { d, hl, evs, rq } = s, Y = window.scrollY, FT = document.querySelector("#main > .upd");
  const SVCI = { NPM: ["globe", "сайты и сертификаты"], "Почта": ["mail", "приём и отправка писем"], Nextcloud: ["cloud", "облако и веб-почта"], Roundcube: ["mail", "веб-почта в браузере"], Fail2ban: ["shield", "защита от подбора паролей"], "Бот MAX": ["bell", "уведомления и панель"] };
  const now = Date.now() / 1000;
  // Службы — мини-карточки: что это, сколько работает и полоска «неделя» (доля часов в работе по дням)
  const WD = ["вс", "пн", "вт", "ср", "чт", "пт", "сб"];
  const svc = d.services.map((x) => { const m = SVCI[x.n] || ["server", ""];
    const wk = x.wk || [], wkn = wk.filter((v) => v !== null), up = wkn.length ? Math.round((wkn.reduce((a, v) => a + v, 0) / wkn.length) * 1000) / 10 : null;
    const strip = '<div class="svw">' + Array.from({ length: 7 }, (_, i) => { const v = wk[i] === undefined ? null : wk[i], dd = new Date(Date.now() - (6 - i) * 86400000);
      return '<i class="' + (v === null ? "" : v >= 0.99 ? "ok" : v >= 0.9 ? "warn" : "bad") + '" title="' + WD[dd.getDay()] + " " + dd.getDate() + ": " + (v === null ? "нет данных" : Math.round(v * 100) + "% времени в работе") + '"></i>'; }).join("") + "</div>";
    return '<div class="svc2' + (x.ok ? "" : " bad") + '"><div class="svh"><span class="tic" style="--c:var(--' + (x.ok ? "acc" : "bad") + ')">' + ic(m[0]) + '</span><div class="t"><b>' + e(x.n) + "</b><small>" + e(m[1]) + '</small></div><span class="dot' + (x.ok ? "" : " bad") + '"></span></div>' +
      '<div class="svs">' + (x.ok ? (x.since ? "работает " + dur(now - x.since).replace(/ \d+ мин$/, "") : "работает") : "<b>остановлена</b>") + (x.rs ? ' · <span style="color:var(--warn)">' + x.rs + " " + plural(x.rs, "перезапуск", "перезапуска", "перезапусков") + "</span>" : "") + "</div>" +
      strip + '<div class="svf"><span>неделя</span><span>' + (up === null ? "копится" : up + "%") + "</span></div></div>"; }).join("");
  const JOBL = { synccerts: ic("lock") + "Передать сертификаты", testsend: ic("send") + "Тест доставки", backup: ic("cloud") + "Бэкап сейчас", selfupdate: ic("up") + "Обновить JS Mail", update: ic("up") + "Обновить" };
  const dp = pct(d.disk.used, d.disk.total), mp = pct(d.mem.used, d.mem.total);
  const days = d.mail.days || [], last7 = days.slice(-7), today = days[days.length - 1] || { in: 0, out: 0, spam: 0 };
  let h = "", st;
  // Что остановлено: свои контейнеры JS Mail можно перезапустить отсюда, чужие — только показываем
  const down = (d.sys && d.sys.cont && d.sys.cont.down) || [], ownDown = down.filter((x) => x.own), alienDown = down.filter((x) => !x.own);
  const svDown = d.services.filter((x) => !x.ok && (x.n === "Fail2ban" || x.n === "Бот MAX"));
  if (d.health.stale) st = ["warn", "↻", "После перезагрузки ещё не проверялось", "проверка запустится сама через пару минут"];
  else if (d.health.n === null) st = ["none", "?", "Проверка ещё не выполнялась", "нажмите «Проверить»"];
  else if (d.health.n === 0 && (ownDown.length || svDown.length)) {
    // Одной фразой: что именно не так
    const nm = [...svDown.map((x) => x.n), ...ownDown.map((x) => CNM(x.n))], k = nm.length;
    // Что именно стоит — в «Требует внимания» ниже: здесь только число, без повтора имён
    st = ["warn", "!", k + " " + plural(k, "проблема", "проблемы", "проблем") + " — ниже", "проверка " + ago(d.health.ts)];
  }
  else if (d.health.n === 0) st = ["ok", "✓", "Всё в порядке", "проверка " + ago(d.health.ts)];
  else st = ["bad", "!", d.health.n + " " + plural(d.health.n, "проблема", "проблемы", "проблем"), (d.health.cats || "") + " · " + ago(d.health.ts)];
  const mails = today.in + today.out;
  // «Требует внимания»: остановленные службы, проблемы проверки, бэкапы, диск, система — одним списком, важное первым.
  // sev: 0 — чинить сейчас, 1 — скоро, 2 — к сведению
  const att = [], os = d.os || {};
  for (const x of ownDown) att.push({ s: 0, i: "pkg", t: CNM(x.n) + " — остановлен", h: "контейнер <code>" + e(x.n) + "</code>", b: '<button data-rs="' + e(x.n) + '">' + ic("refresh") + "Перезапустить</button>" });
  for (const x of svDown) att.push({ s: 0, i: x.n === "Fail2ban" ? "shield" : "bell", t: x.n + " — служба остановлена", h: "в консоли: <code>sudo systemctl restart " + (x.n === "Fail2ban" ? "fail2ban" : "js-mail-bot") + "</code>" });
  if (hl && hl.sections) for (const sc of hl.sections) for (const it of sc.items) att.push({ s: 0, i: SECI[sc.id] || "more", t: it.text, h: e(it.fix), b: (it.job ? '<button data-job="' + e(it.job) + '">' + (JOBL[it.job] || "Запустить") + "</button>" : "") + (it.box ? '<button data-box="' + e(it.box) + '">' + ic("in") + "Открыть ящик</button>" : "") + '<button class="sec" data-show="' + e(sc.id) + '">Подробнее</button>' });
  if (!d.backup.conf) att.push({ s: 0, i: "cloud", t: "Бэкапы не настроены", h: "Если с сервером что-то случится, почту не вернуть.", b: '<button class="sec" data-goto="c_backup">Настроить</button>' });
  else if (d.backup.last && now - d.backup.last > 3 * 86400) att.push({ s: 0, i: "cloud", t: "Бэкап не делался " + Math.floor((now - d.backup.last) / 86400) + " дн.", h: "Сделайте его сейчас — почта остановится примерно на минуту.", b: '<button data-job="backup">' + JOBL.backup + "</button>" });
  if (d.disk.days && d.disk.days < 30) att.push({ s: 0, i: "disk", t: "Место на диске закончится через ~" + d.disk.days + " дн.", h: "Удалите лишние письма и старые бэкапы или увеличьте диск." });
  // Заявки без подробностей (список не загрузился) — строкой здесь, а не отдельной карточкой
  const rqShort = !(rq && rq.requests && rq.requests.length) && d.people && d.people.requests;
  if (rqShort) att.push({ s: 1, i: "userp", t: "Ждут решения: " + d.people.requests, h: "Заявки на ящики — создайте или отклоните во вкладке «Пользователи».", b: '<button class="sec" id="gp">Открыть</button>' });
  if (os.reboot) att.push({ s: 1, i: "refresh", t: "Нужна перезагрузка сервера", h: "Обновления системы заработают после неё. Почта будет недоступна пару минут.", b: '<button class="sec" data-upd>Подробнее</button>' });
  if (d.newv) att.push({ s: 2, i: "up", t: "Вышла JS Mail " + d.newv, h: "У вас " + e(d.version) + ". Можно обновить отсюда — итог придёт и в MAX.", b: '<button class="sec" data-job="selfupdate">' + JOBL.selfupdate + "</button>" });
  // Весна, а снег ещё идёт — напомнить выключить (март — ноябрь)
  const mon = new Date().getMonth();
  if (WINT === "on" && mon > 1 && mon < 11) att.push({ s: 2, i: "sun", t: "Зима кончилась, а зимний режим включён", h: "Снег и гирлянду видят все пользователи.", b: '<button class="sec" data-wint="off">Выключить</button>' });
  // Под Новый год — поздравить пользователей одной кнопкой; «Не нужно» убирает до следующего года
  const nyk = String(new Date().getFullYear());
  if (festNY() === "pre" && d.people && d.people.users && sget(LS, "jsm_nygr") !== nyk) att.push({ s: 2, i: "gift", t: "Поздравить пользователей с Новым годом", h: "Сообщение в MAX в назначенное время — текст уже готов.", b: '<button data-nyg="1">Поздравить</button><button class="sec" data-nyg="0">Не нужно</button>' });
  att.sort((a, b) => a.s - b.s);
  // Плашка у приветствия говорит то же, что и список ниже
  const an = att.filter((x) => x.s < 2).length, sp = an && st[0] !== "none" && !d.health.stale ? [att[0].s ? "warn" : "bad", "!", "Требует внимания: " + an, "проверка " + ago(d.health.ts)] : st;
  h += '<div class="greet"><span class="gtx">Сервер работает ' + e(d.uptime) + " · сегодня " + mails + " " + plural(mails, "письмо", "письма", "писем") + '</span><i id="dwait" class="dwait" title="Обновляю данные"' + (wait ? "" : " hidden") + ">" + ic("refresh") + '</i><button class="stp st-' + sp[0] + '" id="stp" title="' + e(sp[3]) + '"><i>' + sp[1] + "</i>" + e(sp[2]) + "<small>" + e(sp[3]) + "</small></button></div>";
  h += passport(d);
  // Главное число «Обзора»: здоровье сервера и из чего оно складывается
  const HP = healthOf(d, hl, ownDown, att.some((x) => !x.s));
  h += healthHtml(HP);
  if (att.length) {
    const ar = (x) => '<div class="why"><span class="tic" style="--c:var(--' + ["bad", "warn", "acc"][x.s] + ')">' + ic(x.i) + '</span><div class="t"><b>' + e(x.t) + '</b><div class="muted">' + x.h + "</div></div>" + (x.b ? '<div class="act">' + x.b + "</div>" : "") + "</div>";
    h += '<div class="card attn s' + att[0].s + '" id="whycard" data-dk="why"><h2>' + ic(att[0].s ? "clock" : "zap") + ' Требует внимания <span class="pill ' + ["bad", "warn", ""][att[0].s] + '">' + att.length + "</span></h2>" + att.slice(0, 4).map(ar).join("") +
      (att.length > 4 ? '<details class="attm"><summary>Ещё ' + (att.length - 4) + "</summary>" + att.slice(4).map(ar).join("") + "</details>" : "") + "</div>";
  }
  // Обновления контейнеров и ход последнего задания
  const upd = d.upd || [], j = d.job, jshow = !!j && (jobLive(j) || (j.end && j.now - j.end < 900 && ["update", "selfupdate", "backup", "rollback", "wmrc", "wmnc", "osupd"].includes(j.act)));
  const osOn = os.n > 0 || !!os.reboot;
  if (upd.length || jshow || osOn) {
    h += '<div class="card" id="updcard" data-dk="upd">' + (upd.length ? "<h2>" + ic("up") + " Доступны обновления</h2>" : osOn ? "<h2>" + ic("up") + " Система</h2>" : "");
    for (const u of upd) {
      const nm = u.n.replace(" (почта)", "");
      const what = u.cur && u.new && u.cur !== u.new ? e(u.cur) + " → <b>" + e(u.new) + "</b>" : u.cur ? e(u.cur) + ": новая сборка" + (u.bd ? " от " + e(u.bd) : "") : "новая версия" + (u.bd ? " от " + e(u.bd) : "");
      h += '<div class="up"><span class="tic">' + ic(/Nextcloud/.test(u.n) ? "cloud" : /Nginx/.test(u.n) ? "globe" : "mail") + '</span><div class="t"><b>' + e(nm) + '</b><div class="muted">' + what + (u.ncv ? " · сейчас Nextcloud " + e(u.ncv) : "") + "</div></div></div>";
    }
    if (upd.length) h += '<div class="btns"><button data-job="update"' + (jobLive(j) ? " disabled" : "") + ">" + ic("up") + (upd.length > 1 ? "Обновить всё" : "Обновить") + '</button></div><div class="muted" style="margin-top:8px">' + (d.backup.conf ? "Сначала делается бэкап, при" : "Бэкапы не настроены — обновление пройдёт без страховочной копии. При") + " сбое — автооткат. Почта и сайты недоступны несколько минут.</div>";
    if (osOn) h += osUpdHtml(os, jobLive(j));
    h += '<div id="jobbox">' + (jshow ? jobHtml(j) : "") + "</div></div>";
  }
  // Заявки — сразу с кнопками
  if (rq && rq.requests && rq.requests.length) {
    h += '<div class="card" id="rqcard" data-dk="rq"><div class="chead"><h2>' + ic("userp") + " Ждут решения: " + rq.requests.length + "</h2></div>";
    for (const r of rq.requests.slice(0, 3))
      h += '<div class="rq">' + avatar(r.name, r.addr) + '<div class="t"><b>' + e(r.name || "без имени") + '</b><div class="muted">' + (r.kind === "link" ? "привязать свой: " : "новый ящик: ") + e(r.addr) + " · " + ago(r.ts) + "</div>" +
        '<div class="act"><button data-ok="' + e(r.id) + '" data-k="' + e(r.kind) + '" data-n="' + e(r.name || "") + '" data-a="' + e(r.addr) + '">' + ic("ok") + (r.kind === "link" ? "Привязать" : "Создать") + '</button><button class="sec" data-no="' + e(r.id) + '">' + ic("x") + "Отклонить</button></div></div></div>";
    if (rq.requests.length > 3) h += '<div class="btns"><button class="sec" id="gp">Ещё ' + (rq.requests.length - 3) + " — во вкладке «Пользователи»</button></div>";
    h += "</div>";
  }
  // Плитки: нажатие ведёт к подробностям
  const tile = (o) => '<div class="card tile" data-to="' + o.to + '"' + (o.tr ? ' data-tr="' + o.tr + '" title="Нажмите — график за ' + (o.tr === "cpu" || o.tr === "mem" ? "сутки" : "30 дней") + '"' : "") + '><div class="th"><span class="tl"><span class="tic" style="--c:' + o.c + '">' + ic(o.i) + '</span><span class="l">' + o.l + "</span></span>" + ic("chev", "chev") + "</div>" +
    '<div class="nr"><div class="n"' + (typeof o.n === "number" ? ' data-n="' + o.n + '"' + (o.s ? ' data-s="' + o.s + '"' : "") : "") + (o.col ? ' style="color:' + o.col + '"' : "") + ">" + o.n + (o.s || "") + "</div>" + (o.dl || "") + "</div>" + (o.x || "") + "</div>";
  // Изменение к вчерашнему дню: ▲/▼ и цвет — хорошо это или плохо
  const yest = days[days.length - 2], dlt = (k, badUp) => {
    if (!yest) return "";
    const df = today[k] - yest[k];
    if (!df) return '<span class="dlt" title="Столько же, сколько вчера">= вчера</span>';
    return '<span class="dlt ' + ((df > 0) === !badUp ? "g" : "b") + '" title="Вчера: ' + yest[k] + '">' + (df > 0 ? "▲ " : "▼ ") + Math.abs(df) + "</span>";
  };
  const dlab = last7.map((x) => x.d || "");
  h += '<div class="tiles kpis" data-dk="tiles">' +
    '<div class="tgh">' + ic("mail") + 'Почта<span>сегодня · к вчерашнему</span></div>' +
    tile({ to: "mailcard", tr: "in", i: "in", c: "var(--in)", l: "Принято", n: today.in, dl: dlt("in"), x: spark(last7.map((x) => x.in), "var(--in)", false, dlab) }) +
    tile({ to: "mailcard", tr: "out", i: "send", c: "var(--out)", l: "Отправлено", n: today.out, dl: dlt("out"), x: spark(last7.map((x) => x.out), "var(--out)", false, dlab) }) +
    tile({ to: "mailcard", tr: "spam", i: "spam", c: "var(--spam)", l: "Спам", n: today.spam, dl: dlt("spam", true), x: spark(last7.map((x) => x.spam), "var(--spam)", false, dlab) }) +
    tile({ to: "sec:mail", i: "clock", c: d.queue ? "var(--warn)" : "var(--ok)", l: "Очередь", n: d.queue, dl: d.queue ? '<span class="dlt b">ждут</span>' : '<span class="dlt g">' + ic("check") + "норма</span>", col: "var(--" + (d.queue ? "warn" : "ok") + ")", x: '<div class="bar"><i class="' + (d.queue ? "warn" : "ok") + '" style="width:' + (d.queue ? Math.min(100, 10 + d.queue * 3) : 100) + '%"></i></div><div class="muted" style="margin-top:4px">' + (d.queue ? "ждут отправки" : "все письма ушли") + "</div>" }) + "</div>";
  // Безопасность за сутки
  const sc = d.sec;
  if (sc) {
    const sn = (n, l, c) => '<div class="ksn"><b' + (c ? ' style="color:var(--' + c + ')"' : "") + ">" + n + "</b><span>" + l + "</span></div>";
    h += '<div class="card' + (sc.fail > 50 ? " lb-bad" : sc.newl.length ? " lb-warn" : "") + '" id="seccard" data-dk="sec"><h2>' + ic("shield") + ' Безопасность <span class="muted" style="font-weight:400">· сутки</span></h2><div class="ksns">' +
      sn(sc.ban, "заблокировано IP", sc.ban ? "warn" : "") + sn(sc.fail, "неудачных входов", sc.fail > 50 ? "bad" : sc.fail ? "warn" : "") + sn(sc.logins, "входов · " + sc.ips + " IP", "") + "</div>" +
      (sc.newl.length ? '<div class="muted" style="margin:8px 0 2px">Входы с нового места:</div>' + sc.newl.slice(0, 3).map((x) => '<div class="li" style="cursor:default"><span class="tic" style="--c:var(--warn)">' + ic("lock") + '</span><div class="t"><div class="a">' + e(x.a) + '</div><div class="muted">IP ' + e(x.ip) + (x.org ? " · " + e(x.org) : "") + " · " + ago(x.ts) + "</div></div></div>").join("")
        : '<div class="muted" style="margin-top:8px">Входов с новых мест не было' + (sc.blocked ? " · сейчас в блоке " + sc.blocked + " IP" : "") + ".</div>") +
      '<div class="btns"><button class="sec" data-bot="e/unban">' + ic("shield") + 'Блокировки</button><button class="sec" data-bot="e/logins">' + ic("lock") + "Входы за сутки</button></div></div>";
  }
  // Последние события
  if (evs && evs.events) {
    h += '<div class="card" id="evcard" data-dk="ev">' + evFeed(evs.events, dsplit() ? 6 : 5) + "</div>";
  }
  // Проверка по разделам
  const hn = hl && hl.sections ? hl.sections.reduce((a, x) => a + x.items.length, 0) : (d.health.n || 0);
  const hcOn = (hl && hl.sections) || (d.health.problems && d.health.problems.length);
  if (hcOn) h += '<div class="card' + (hn ? " lb-bad" : "") + '" id="hcard" data-dk="check"><h2>Проверка</h2>';
  if (hl && hl.sections) {
    for (const sc of hl.sections) {
      const n = sc.items.length, nob = !n && sc.id === "backup" && !d.backup.conf;
      // Бэкапы выключены — это не ошибка проверки, но и не «✓»: то же, что в «Требует внимания»
      h += '<div class="hsec"><div class="sech" data-sec="' + sc.id + '"><span class="tl"><span class="tic" style="--c:var(--' + (n ? "bad" : nob ? "warn" : "acc") + ')">' + ic(SECI[sc.id] || "more") + "</span>" + e(sc.name) + '</span><span class="cnt ' + (n ? "bad" : nob ? "warn" : "ok") + '">' + (n ? n + " ▾" : nob ? "не настроены" : "✓") + "</span></div>";
      if (n) {
        h += '<div class="secb" data-secb="' + sc.id + '"' + (hl.sections.filter((x) => x.items.length)[0] === sc ? "" : " hidden") + ">";
        for (const it of sc.items) {
          h += '<div class="pi"><div class="pt">• ' + e(it.text) + '</div><div class="pf">' + e(it.fix) + "</div>";
          for (const r of it.rec || []) h += '<div class="rec"><div class="rn">' + e(r.name) + " · " + e(r.type) + '</div><div class="rv">' + e(r.val) + '</div><div class="act"><button class="sec" data-cp="' + e(r.val) + '">' + ic("copy") + 'Значение</button><button class="sec" data-cp="' + e(r.name) + '">Имя</button></div></div>';
          if (it.job) h += '<div class="act"><button data-job="' + e(it.job) + '">' + (JOBL[it.job] || "Запустить") + "</button></div>";
          if (it.box) h += '<div class="act"><button data-box="' + e(it.box) + '">' + ic("in") + "Открыть ящик</button></div>";
          if (it.url) h += '<div class="act"><a class="btn sec" href="' + e(it.url) + '" target="_blank" rel="noopener">' + ic("globe") + "Заявка на удаление</a></div>";
          h += "</div>";
        }
        h += "</div>";
      }
      h += "</div>";
    }
  } else if (d.health.problems && d.health.problems.length) h += d.health.problems.map((p) => '<div class="prob">• ' + e(p) + "</div>").join("");
  if (hcOn) h += '<div class="btns"><button data-job="health">' + ic("refresh") + "Проверить снова</button></div></div>";
  const svBad = d.services.some((x) => !x.ok);
  DASHD = d;
  h += '<div class="card' + (svBad ? " lb-bad" : "") + '" id="svccard" data-dk="svc"><h2>Службы</h2><div class="svc2s">' + svc + "</div></div>";
  h += '<div class="card" id="mailcard" data-dk="mail"><div class="chead"><h2>Почта по дням</h2><div class="mini"><button data-r="7">7 дней</button><button data-r="30">30 дней</button></div></div><div id="mc"></div><div class="row"><span class="k">В этом месяце</span><span class="v mvals"><span class="mv-in">' + ic("in") + "принято " + d.mail.month.in + '</span><span class="mv-out">' + ic("send") + "отправлено " + d.mail.month.out + '</span><span class="mv-spam">' + ic("spam") + "спам " + d.mail.month.spam + "</span></span></div>" +
    '<div class="row"><span class="k">Блокировок атак</span><span class="v">' + d.mail.month.ban + "</span></div></div>";
  h += '<div class="card' + (d.disk.days && d.disk.days < 30 ? " lb-bad" : d.disk.days && d.disk.days < 90 ? " lb-warn" : "") + '" id="diskcard" data-dk="disk"><h2>Место на диске</h2>' + diskChart(d.diskh, d.disk.total, d.disk.days) + diskParts(d) + diskFc(d) + (!d.diskh || d.diskh.length < 2 ? '<div class="muted dkn">' + ic("clock") + "График роста появится через пару дней.</div>" : "") + "</div>";
  const sy = d.sys;
  // Сервер: кольца загрузки, график за сутки, нагрузка по минутам, строки со значками и подсказка, если тесно
  const swp = sy && sy.swap.total ? pct(sy.swap.used, sy.swap.total) : null;
  const srow = (i, c, k, v) => '<div class="sysr"><span class="tic" style="--c:' + c + '">' + ic(i) + '</span><span class="k">' + k + '</span><span class="v">' + v + "</span></div>";
  const hint = sy && sy.load[0] > sy.cores ? "Процессор перегружен: задач больше, чем ядер. Посмотрите «Состояние» — что занимает сервер."
    : mp >= 85 && swp !== null && swp >= 40 ? "Памяти мало — сервер уходит в подкачку, и почта работает медленнее. Поможет добавить ОЗУ."
    : dp >= 90 ? "Диск почти заполнен — освободите место, иначе письма перестанут приходить." : "";
  h += '<div class="card' + (hint ? " lb-warn" : "") + '" id="syscard" data-dk="sys"><div class="chead"><h2>' + ic("server") + " Сервер</h2>" + (sy ? '<span class="pill ' + (ownDown.length ? "warn" : "ok") + '">' + (ownDown.length ? "не всё запущено" : "всё работает") + "</span>" : "") + "</div>" +
    '<div class="gaus">' + (sy ? gauge(sy.cpu, "Процессор", sy.cores + " " + plural(sy.cores, "ядро", "ядра", "ядер"), cpuCol(sy.cpu)) : "") +
    gauge(mp, "Память", fmtB(d.mem.used) + " из " + fmtB(d.mem.total), cpuCol(mp)) +
    (swp !== null ? gauge(swp, "Подкачка", fmtB(sy.swap.used) + " из " + fmtB(sy.swap.total), swp >= 50 ? "var(--warn)" : "var(--ok)") : "") +
    gauge(dp, "Диск", fmtB(d.disk.used) + " из " + fmtB(d.disk.total), dp >= 90 ? "var(--bad)" : dp >= 80 ? "var(--warn)" : "var(--acc)") + "</div>" +
    (hint ? '<div class="syh">' + ic("zap") + "<span>" + hint + "</span></div>" : "") +
    (sy && sy.hist.length > 2 ? sysChart(sy.hist) : "") +
    (sy ? '<div class="sysr"><span class="tic" style="--c:' + cpuCol(Math.round((sy.load[0] * 100) / Math.max(1, sy.cores))) + '">' + ic("gauge") + '</span><span class="k">Нагрузка<small class="ldh"> за 1 · 5 · 15 мин</small></span><span class="ldb" title="Средняя нагрузка за 1, 5 и 15 минут; ' + sy.cores + " " + plural(sy.cores, "ядро", "ядра", "ядер") + ' — это 100%">' +
      sy.load.map((x, i) => { const q = Math.min(100, Math.round((x * 100) / Math.max(1, sy.cores))); return '<span class="ldc"><i style="background:' + cpuCol(q) + '"></i><small>' + ["1", "5", "15"][i] + " мин</small><b>" + x.toFixed(2) + "</b></span>"; }).join("") +
      "</span></div>" : "") +
    (sy && sy.temp !== null ? srow("sun", sy.temp >= 80 ? "var(--bad)" : sy.temp >= 65 ? "var(--warn)" : "var(--ok)", "Температура", sy.temp + " °C") : "") +
    (sy ? srow("pkg", ownDown.length ? "var(--warn)" : "var(--ok)", "Контейнеры", '<span class="cdots">' + Array.from({ length: Math.min(sy.cont.all, 24) }, (_, i) => '<i class="' + (i < sy.cont.run ? "" : "off") + '"></i>').join("") + "</span>" + sy.cont.run + " из " + sy.cont.all) : "") +
    srow("cloud", d.backup.conf ? "var(--ok)" : "var(--bad)", "Бэкап", d.backup.conf ? ago(d.backup.last) : '<span class="pill bad">не настроен</span>') +
    srow("clock", "var(--acc)", "Без перерыва", e(d.uptime)) +
    srow("up", d.newv ? "var(--warn)" : "var(--acc)", "JS Mail", e(d.version) + (d.newv ? ' <span class="pill warn">есть ' + e(d.newv) + "</span>" : ' <span class="pill ok">последняя</span>')) + "</div>";
  // Чужие контейнеры (не JS Mail) — к сведению, серой строкой внизу, не среди тревог
  const alien = alienDown.length ? '<div class="muted dalien">' + ic("server") + "<span>Остановлены ваши контейнеры вне JS Mail: " + alienDown.slice(0, 6).map((x) => "<code>" + e(x.n) + "</code>").join(", ") + (alienDown.length > 6 ? " и ещё " + (alienDown.length - 6) : "") + " — панель их не трогает.</span></div>" : "";
  $("#main").innerHTML = h;
  if (TAB === "dash") $("#lt").textContent = greet();
  const M = $("#main");
  applyDash(M);
  if (alien) { const b = M.querySelector(":scope > .btns"); if (b) b.insertAdjacentHTML("beforebegin", alien); else M.insertAdjacentHTML("beforeend", alien); }
  dashSplit(M);
  dashLone(M);
  bindSpark(M);
  bindSys(M);
  ringGo(M, again);
  hbell(hn, st[0]);
  setBadge(rq && rq.requests ? rq.requests.length : d.people ? d.people.requests : 0);
  setBadge(hn + ownDown.length + svDown.length, "dash");
  HLD = hl; cfgBadges();
  if (d.people) setCnt("people", d.people.users);
  if (!("boxes" in CNT) || !dashBoxes.t || Date.now() - dashBoxes.t > 300000) { dashBoxes.t = Date.now(); CNT.boxes = CNT.boxes || 0; call("boxes").then((r) => { setCnt("boxes", r.boxes.length); fullBadge(r.boxes); }).catch(() => null); }
  if ($("#gp")) $("#gp").onclick = () => go("people");
  bindChart($("#mailcard"), d.mail.days);
  const openSec = (id) => { const b = M.querySelector('[data-secb="' + id + '"]'); if (b) b.hidden = false; return M.querySelector('[data-sec="' + id + '"]'); };
  M.querySelectorAll("[data-bot]").forEach((b) => (b.onclick = () => botPage(b.dataset.bot, b.textContent.trim())));
  M.querySelectorAll("[data-to]").forEach((t) => (t.onclick = () => {
    const to = t.dataset.to, tr = t.dataset.tr;
    if (tr) return trendSheet(d, tr, () => jump($("#" + to)));
    if (to.startsWith("sec:")) { const x = openSec(to.slice(4)); jump(x ? x.closest(".card") : $("#hcard")); } else jump($("#" + to));
  }));
  M.querySelectorAll("[data-rs]").forEach((b) => (b.onclick = async () => {
    const n = b.dataset.rs;
    if (!(await ask("Перезапустить " + CNM(n) + "? Контейнер " + n + " запустится заново — это займёт до минуты."))) return;
    b.disabled = true; b.innerHTML = ic("refresh", "spin") + "Запускаю…";
    try { const r = await call("adm_restart", { cont: n }); hap("n", "success"); toast(r.message || "Запущено"); vDash(); } catch (x) { fail(x); b.disabled = false; b.innerHTML = ic("refresh") + "Перезапустить"; }
  }));
  M.querySelectorAll("[data-ip]").forEach((b) => (b.onclick = (ev) => { ev.stopPropagation(); copyText(b.dataset.ip, "IP скопирован"); }));
  M.querySelectorAll("[data-mon]").forEach((b) => (b.onclick = () => monSheet()));
  M.querySelectorAll("[data-ppm]").forEach((b) => (b.onclick = () => { const o = b.parentNode.classList.toggle("all"); b.setAttribute("aria-expanded", o ? "true" : "false"); b.querySelector("span").textContent = o ? "Скрыть" : "Подробнее"; hap("s"); }));
  M.querySelectorAll("[data-stp]").forEach((b) => (b.onclick = () => stpSheet()));
  M.querySelectorAll("[data-goto]").forEach((b) => (b.onclick = () => go(b.dataset.goto)));
  M.querySelectorAll("[data-upd]").forEach((b) => (b.onclick = () => ($("#updcard") ? jump($("#updcard")) : go("c_upd"))));
  if ($("#osupd")) $("#osupd").onclick = () => runJob("osupd").catch(fail);
  if ($("#osrb")) $("#osrb").onclick = () => runJob("reboot").catch(fail);
  M.querySelectorAll("[data-pu]").forEach((b) => (b.onclick = () => ($("#updcard") ? jump($("#updcard")) : botPage("e/updates", "Обновления"))));
  bindEvFeed(M);
  evLive();
  M.querySelectorAll("[data-show]").forEach((b) => (b.onclick = () => { const x = openSec(b.dataset.show); jump(x || $("#hcard")); }));
  // Карточка состояния ведёт к проблеме: первый раздел проверки с замечаниями
  const stGo = () => {
    if ($("#whycard")) return jump($("#whycard"));
    if (st[0] === "none" || st[0] === "warn") { runJob("health").catch(fail); return; }
    const sb = hl && hl.sections ? hl.sections.find((x) => x.items.length) : null;
    const x = sb ? openSec(sb.id) : null;
    if ($("#hcard")) jump(x || $("#hcard")); else dashCfg();
  };
  if ($("#stp")) $("#stp").onclick = stGo;
  wintBind(M, () => vDash().catch(fail));
  M.querySelectorAll("[data-nyg]").forEach((b) => (b.onclick = async () => {
    const off = () => { sset(LS, "jsm_nygr", nyk); vDash().catch(fail); };
    if (b.dataset.nyg === "0") return off();
    b.disabled = true;
    try { const r = await call("adm_news", { op: "list" }); if (!r.bot) toast("Бот MAX не подключён", true); else nyGreet(r, off); } catch (x) { fail(x); }
    b.disabled = false;
  }));
  M.querySelectorAll("[data-hst]").forEach((b) => (b.onclick = stGo));
  for (const id of ["#hpwhy", "#hpq"]) if ($(id)) $(id).onclick = () => healthSheet(HP);
  // «Скорость панели» — чипом рядом с IP: обычный ответ за сутки; медленно — жёлтый или красный, ведёт в «Сервер»
  call0("adm_slow").then((r) => {
    const pp = $("#main .pport"); if (!pp || !r || !r.n || pp.querySelector(".ppsl")) return;
    const ms = r.p50, t = ms >= 1000 ? (ms / 1000).toFixed(1).replace(".", ",") + " с" : ms + " мс", c = r.p95 >= 3000 ? "bad" : r.p95 >= 1200 ? "warn" : "";
    const ch = document.createElement("span");
    ch.className = "ppc tap ppsl" + (c ? " " + c : ""); ch.setAttribute("role", "button"); ch.tabIndex = 0;
    ch.title = "Обычный ответ панели за сутки; 95 из 100 запросов — быстрее " + (r.p95 >= 1000 ? (r.p95 / 1000).toFixed(1).replace(".", ",") + " с" : r.p95 + " мс") + ". Подробнее — «Сервер»";
    ch.innerHTML = ic("zap") + "панель <b>" + t + "</b>";
    ch.onclick = () => go("c_server");
    (c ? pp : pp.querySelector(".ppx") || pp).insertBefore(ch, c ? pp.querySelector(".ppx") : null);
  }).catch(() => null);
  if ($("#evall")) $("#evall").onclick = (ev) => { ev.preventDefault(); go("events"); };
  const ds = $("#diskcard svg.scr");
  if (ds && DISKXY.length) {
    const dt = (ts) => { const x = new Date(ts * 1000); return String(x.getDate()).padStart(2, "0") + "." + String(x.getMonth() + 1).padStart(2, "0"); };
    scrub(ds, (x) => { let b = 0; DISKXY.forEach((q, i) => { if (Math.abs(q[0] - x) < Math.abs(DISKXY[b][0] - x)) b = i; }); return b; }, DISKXY.length, (i) => {
      const q = DISKXY[i], c = ds.querySelector("#dcur"), dot = ds.querySelector("circle");
      c.setAttribute("x1", q[0]); c.setAttribute("x2", q[0]); c.setAttribute("opacity", "1");
      if (dot) { dot.setAttribute("cx", q[0]); dot.setAttribute("cy", q[1]); }
      $("#diskcard .cd").innerHTML = "<b>" + dt(DISKPTS[i][0]) + "</b>: занято <b>" + e(fmtB(DISKPTS[i][1])) + "</b>";
    });
  }
  M.querySelectorAll("[data-sec]").forEach((x) => (x.onclick = () => { const b = M.querySelector('[data-secb="' + x.dataset.sec + '"]'); if (b) { b.hidden = !b.hidden; hap("s"); } }));
  M.querySelectorAll("[data-cp]").forEach((b) => (b.onclick = () => copyText(b.dataset.cp)));
  M.querySelectorAll("[data-box]").forEach((b) => (b.onclick = () => boxSheet(b.dataset.box)));
  M.querySelectorAll("[data-ok]").forEach((b) => (b.onclick = () => regApprove(b, vDash)));
  M.querySelectorAll("[data-no]").forEach((b) => (b.onclick = async () => { if (!(await ask("Отклонить заявку? Человеку придёт сообщение."))) return; b.disabled = true; try { await call("adm_regno", { id: b.dataset.no }); toast("Заявка отклонена"); vDash(); } catch (x) { fail(x); b.disabled = false; } }));
  M.querySelectorAll("[data-job]").forEach((b) => (b.onclick = async () => {
    b.disabled = true;
    try { await runJob(b.dataset.job); } catch (x) { fail(x); }
    b.disabled = false;
  }));
  bindJob(M);
  if (jobLive(j)) trackJob();
  countUp(M);
  if (again) { if (FT) { const b = FT.querySelector("b"); if (b) b.textContent = "Обновлено в " + hhmm(new Date()); M.appendChild(FT); } window.scrollTo(0, Y); }
}
