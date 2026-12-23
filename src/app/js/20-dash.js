// ---------- Обзор (администратор)
let DASHD = null;
document.addEventListener("click", (ev) => { if (ev.target.closest("#wmsw") && DASHD && DASHD.wm) wmSwitch(DASHD); });
function greet() { const hr = new Date().getHours(), first = (ME.name || "").split(" ")[0]; return (hr < 5 ? "Доброй ночи" : hr < 12 ? "Доброе утро" : hr < 18 ? "Добрый день" : "Добрый вечер") + (first ? ", " + first : ""); }
async function vDash() {
  const [d, hl, evs] = await Promise.all([call("dash"), call("adm_health").catch(() => null), call("adm_events").catch(() => null)]);
  const rq = d.people && d.people.requests ? await call("adm_users").catch(() => null) : null;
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
    // Что именно стоит — в карточке «Что не так?» ниже: здесь только число, без повтора имён
    st = ["warn", "!", k + " " + plural(k, "проблема", "проблемы", "проблем") + " — ниже", "проверка " + ago(d.health.ts)];
  }
  else if (d.health.n === 0) st = ["ok", "✓", "Всё в порядке", "проверка " + ago(d.health.ts)];
  else st = ["bad", "!", d.health.n + " " + plural(d.health.n, "проблема", "проблемы", "проблем"), (d.health.cats || "") + " · " + ago(d.health.ts)];
  const mails = today.in + today.out;
  h += '<div class="greet"><span class="gtx">Сервер работает ' + e(d.uptime) + " · сегодня " + mails + " " + plural(mails, "письмо", "письма", "писем") + '</span><button class="stp st-' + st[0] + '" id="stp" title="' + e(st[3]) + '"><i>' + st[1] + "</i>" + e(st[2]) + "<small>" + e(st[3]) + "</small></button></div>";
  h += passport(d);
  // Если стоит только то, что показывает «Что не так?», карточка состояния его не повторяет
  const whyOnly = (ownDown.length || svDown.length) && d.health.n === 0 && !d.health.stale;
  if (!whyOnly) h += '<div class="card st-' + st[0] + '" id="stcard" data-dk="st" style="cursor:pointer"><div class="status"><span class="ic">' + st[1] + '</span><div class="stx"><b>' + e(st[2]) + '</b><div class="muted">' + e(st[3]) + "</div></div>" + ic("chev", "chev") + "</div></div>";
  // «Что не так?»: какие контейнеры и службы стоят, с кнопкой «Перезапустить» для своих
  if (ownDown.length || svDown.length) {
    const wr = (i, c, t, sub, btn) => '<div class="why"><span class="tic" style="--c:var(--' + c + ')">' + ic(i) + '</span><div class="t"><b>' + t + '</b><div class="muted">' + sub + "</div></div>" + (btn || "") + "</div>";
    const wsev = "bad", wn = ownDown.length + svDown.length;
    h += '<div class="card' + (wn ? " lb-bad" : "") + '" id="whycard" data-dk="why"><div class="whyh s-' + wsev + '"><span class="tic">' + ic(wn ? "zap" : "server") + "</span><div><b>" + (wn ? "Что не так?" : "Чужие контейнеры стоят") + "</b><span>" +
      (wn ? "остановлено: " + wn + (ownDown.length ? " · можно перезапустить отсюда" : " · нужна консоль") : "JS Mail работает, это просто к сведению") + "</span></div></div>" +
      ownDown.map((x) => wr("pkg", "bad", e(CNM(x.n)), "контейнер <code>" + e(x.n) + "</code> остановлен", '<button data-rs="' + e(x.n) + '">' + ic("refresh") + "Перезапустить</button>")).join("") +
      svDown.map((x) => wr(x.n === "Fail2ban" ? "shield" : "bell", "bad", e(x.n), "служба остановлена · в консоли: <code>sudo systemctl restart " + (x.n === "Fail2ban" ? "fail2ban" : "js-mail-bot") + "</code>", "")).join("") +
      "</div>";
  }
  // Что сделать сегодня: самое важное из проверки, бэкапов, диска и обновлений
  const tH = [], todo = [];
  if (hl && hl.sections) for (const sc of hl.sections) for (const it of sc.items) tH.push({ i: SECI[sc.id] || "more", t: it.text, f: it.fix, sec: sc.id, job: it.job, box: it.box });
  if (!d.backup.conf) todo.push({ i: "cloud", t: "Бэкапы не настроены", f: "Если с сервером что-то случится, почту не вернуть. Настройте их в меню сервера: sudo js-mail → «Бэкапы»." });
  else if (d.backup.last && now - d.backup.last > 3 * 86400) todo.push({ i: "cloud", t: "Бэкап не делался " + Math.floor((now - d.backup.last) / 86400) + " дн.", f: "Сделайте его сейчас — почта остановится примерно на минуту.", job: "backup" });
  if (d.disk.days && d.disk.days < 30) todo.push({ i: "disk", t: "Место на диске закончится через ~" + d.disk.days + " дн.", f: "Удалите лишние письма и старые бэкапы или увеличьте диск." });
  if (d.newv) todo.push({ i: "refresh", t: "Вышла JS Mail " + d.newv, f: "У вас " + d.version + ". Можно обновить отсюда — итог придёт и в MAX.", job: "selfupdate" });
  // Проблемы проверки и прочие дела — через одно, чтобы в первые три попало разное
  // Заявки без подробностей (список не загрузился) — первой строкой дел, а не отдельной карточкой
  const rqShort = !(rq && rq.requests && rq.requests.length) && d.people && d.people.requests;
  if (rqShort) tH.unshift({ i: "userp", t: "Ждут решения: " + d.people.requests, f: "Заявки на ящики — создайте или отклоните во вкладке «Пользователи».", gp: 1 });
  const tO = todo.splice(0);
  while (tH.length || tO.length) { if (tH.length) todo.push(tH.shift()); if (tO.length) todo.push(tO.shift()); }
  if (todo.length)
    h += '<div class="card todo" data-dk="todo"><h2>' + ic("check") + " Что сделать сегодня</h2>" + todo.slice(0, 3).map((x, k) => '<div class="td"><span class="tic" style="--c:var(--' + (k ? "warn" : "bad") + ')">' + ic(x.i) + '</span><div class="t"><b>' + e(x.t) + '</b><div class="muted">' + e(x.f) + '</div><div class="act">' +
      (x.gp ? '<button id="gp">' + ic("userp") + "Открыть</button>" : "") + (x.job ? '<button data-job="' + e(x.job) + '">' + (JOBL[x.job] || "Запустить") + "</button>" : "") + (x.box ? '<button data-box="' + e(x.box) + '">' + ic("in") + "Открыть ящик</button>" : "") + (x.sec ? '<button class="sec" data-show="' + e(x.sec) + '">Подробнее</button>' : "") + "</div></div></div>").join("") +
      (todo.length > 3 ? '<div class="muted" style="margin-top:4px">И ещё ' + (todo.length - 3) + " — в разделе «Проверка».</div>" : "") + "</div>";
  // Обновления контейнеров и ход последнего задания
  const upd = d.upd || [], j = d.job, jshow = !!j && (jobLive(j) || (j.end && j.now - j.end < 900 && ["update", "selfupdate", "backup", "rollback", "wmrc", "wmnc", "osupd"].includes(j.act)));
  const os = d.os || {}, osOn = os.n > 0 || !!os.reboot;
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
  } else if (rqShort && !todo.length) h += '<div class="card" data-dk="rq"><div class="switch" style="border:0;padding:0"><span>' + ic("userp") + " <b>Ждут решения: " + d.people.requests + '</b></span><button id="gp">Открыть</button></div></div>';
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
  const dlab = last7.map((x) => x.d || ""), hlab = (hs) => hs.map((x) => hhmm(new Date(x[0] * 1000)));
  h += '<div class="tiles kpis" data-dk="tiles">' +
    '<div class="tgh">' + ic("mail") + 'Почта<span>сегодня · к вчерашнему</span></div>' +
    tile({ to: "mailcard", tr: "in", i: "in", c: "var(--in)", l: "Принято", n: today.in, dl: dlt("in"), x: spark(last7.map((x) => x.in), "var(--in)", false, dlab) }) +
    tile({ to: "mailcard", tr: "out", i: "send", c: "var(--out)", l: "Отправлено", n: today.out, dl: dlt("out"), x: spark(last7.map((x) => x.out), "var(--out)", false, dlab) }) +
    tile({ to: "mailcard", tr: "spam", i: "spam", c: "var(--spam)", l: "Спам", n: today.spam, dl: dlt("spam", true), x: spark(last7.map((x) => x.spam), "var(--spam)", false, dlab) }) +
    tile({ to: "sec:mail", i: "clock", c: d.queue ? "var(--warn)" : "var(--ok)", l: "Очередь", n: d.queue, dl: d.queue ? '<span class="dlt b">ждут</span>' : '<span class="dlt g">' + ic("check") + "норма</span>", col: "var(--" + (d.queue ? "warn" : "ok") + ")", x: '<div class="bar"><i class="' + (d.queue ? "warn" : "ok") + '" style="width:' + (d.queue ? Math.min(100, 10 + d.queue * 3) : 100) + '%"></i></div><div class="muted" style="margin-top:4px">' + (d.queue ? "ждут отправки" : "все письма ушли") + "</div>" }) +
    '<div class="tgh">' + ic("server") + 'Сервер<span>сейчас</span></div>' +
    tile({ to: "diskcard", tr: "disk", i: "disk", c: "var(--acc)", l: "Диск", n: dp, s: "%", x: spark((d.diskh || []).slice(-14).map((x) => Math.round((x[1] / Math.max(1, d.disk.total)) * 100)), "var(--acc)", true, (d.diskh || []).slice(-14).map((x) => fmtD(x[0])), "%") + '<div class="bar"><i class="' + barCls(dp) + '" style="width:' + dp + '%"></i></div><div class="muted" style="margin-top:4px">' + (d.disk.days ? "хватит на ~" + d.disk.days + " дн." : fmtB(d.disk.used) + " из " + fmtB(d.disk.total)) + "</div>" }) +
    tile({ to: "sec:ssl", i: "lock", c: "var(--acc2)", l: "SSL", n: d.ssl === null ? "—" : d.ssl, dl: d.ssl === null ? "" : d.ssl < 7 ? '<span class="dlt b">срочно</span>' : d.ssl < 20 ? '<span class="dlt w">скоро</span>' : '<span class="dlt g">' + ic("check") + "норма</span>", x: d.ssl === null ? '<div class="muted">нет данных</div>' : '<div class="bar"><i class="' + (d.ssl < 7 ? "bad" : d.ssl < 20 ? "warn" : "") + '" style="width:' + Math.max(3, Math.min(100, Math.round((d.ssl / 90) * 100))) + '%"></i></div><div class="muted" style="margin-top:4px">дней до продления · ' + fmtD(now + d.ssl * 86400) + "</div>" }) +
    (d.sys ? tile({ to: "syscard", tr: "cpu", i: "cpu", c: cpuCol(d.sys.cpu), l: "Процессор", n: d.sys.cpu, s: "%", x: spark(d.sys.hist.slice(-36).map((x) => x[1]), cpuCol(d.sys.cpu), false, hlab(d.sys.hist.slice(-36)), "%") + '<div class="bar"><i class="' + barCls(d.sys.cpu) + '" style="width:' + d.sys.cpu + '%"></i></div><div class="muted" style="margin-top:4px">нагрузка ' + d.sys.load[0].toFixed(2) + " · ядер " + d.sys.cores + "</div>" }) +
      tile({ to: "syscard", tr: "mem", i: "gauge", c: cpuCol(mp), l: "Память", n: mp, s: "%", x: spark(d.sys.hist.slice(-36).map((x) => x[2]), cpuCol(mp), false, hlab(d.sys.hist.slice(-36)), "%") + '<div class="bar"><i class="' + barCls(mp) + '" style="width:' + mp + '%"></i></div><div class="muted" style="margin-top:4px">' + fmtB(d.mem.used) + " из " + fmtB(d.mem.total) + "</div>" }) : "") + "</div>";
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
  // Сроки: SSL, бэкап, обновления — зелёный, жёлтый, красный
  const DLC = [];
  const dlr = (c, i, k, v) => (DLC.push(c), "") + '<div class="dlr"><span class="dot" style="background:var(--' + c + ')"></span>' + ic(i) + '<span class="k">' + k + '</span><span class="v" style="color:var(--' + (c === "ok" ? "ink" : c) + ')">' + v + "</span></div>";
  const ldays = (t) => (t ? (now - t) / 86400 : 1e9);
  let dlh = dlr(d.ssl === null ? "mute" : d.ssl < 7 ? "bad" : d.ssl < 20 ? "warn" : "ok", "lock", "SSL-сертификат", d.ssl === null ? "нет данных" : "ещё " + d.ssl + " дн.") +
    dlr(!d.backup.conf ? "bad" : ldays(d.backup.last) < 1.5 ? "ok" : ldays(d.backup.last) < 3 ? "warn" : "bad", "cloud", "Последний бэкап", d.backup.conf ? (d.backup.last ? ago(d.backup.last) : "ещё не было") : "не настроен") +
    dlr((d.upd || []).length ? "warn" : !d.lupd || !d.lupd.cont ? "mute" : ldays(d.lupd.cont) < 45 ? "ok" : ldays(d.lupd.cont) < 120 ? "warn" : "bad", "up", "Обновление контейнеров",
      (d.lupd && d.lupd.cont ? ago(d.lupd.cont) : "не обновлялись отсюда") + ((d.upd || []).length ? " · есть новые" : "")) +
    dlr(d.newv ? "warn" : "ok", "server", "JS Mail " + e(d.version), d.newv ? "есть " + e(d.newv) : d.lupd && d.lupd.self ? "последняя · " + ago(d.lupd.self) : "последняя");
  h += '<div class="card' + (DLC.includes("bad") ? " lb-bad" : DLC.includes("warn") ? " lb-warn" : "") + '" id="dlcard" data-dk="dl"><h2>' + ic("clock") + " Сроки</h2>" + dlh + "</div>";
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
      // Бэкапы выключены — это не ошибка проверки, но и не «✓»: то же, что в «Что сделать сегодня»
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
  h += '<div class="card' + (svBad ? " lb-bad" : "") + '" data-dk="svc"><h2>Службы</h2><div class="svc2s">' + svc + "</div></div>";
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
    srow("clock", "var(--acc)", "Работает", e(d.uptime)) +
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
  ringGo(M);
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
  if ($("#osupd")) $("#osupd").onclick = () => runJob("osupd").catch(fail);
  if ($("#osrb")) $("#osrb").onclick = () => runJob("reboot").catch(fail);
  M.querySelectorAll("[data-pu]").forEach((b) => (b.onclick = () => ($("#updcard") ? jump($("#updcard")) : botPage("e/updates", "Обновления"))));
  bindEvFeed(M);
  evLive();
  M.querySelectorAll("[data-show]").forEach((b) => (b.onclick = () => { const x = openSec(b.dataset.show); jump(x || $("#hcard")); }));
  // Карточка состояния ведёт к проблеме: первый раздел проверки с замечаниями
  const stGo = () => {
    if ($("#whycard") && (ownDown.length || svDown.length)) return jump($("#whycard"));
    if (st[0] === "none" || st[0] === "warn") { runJob("health").catch(fail); return; }
    const sb = hl && hl.sections ? hl.sections.find((x) => x.items.length) : null;
    const x = sb ? openSec(sb.id) : null;
    if ($("#hcard")) jump(x || $("#hcard")); else dashCfg();
  };
  for (const id of ["#stcard", "#stp"]) if ($(id)) $(id).onclick = stGo;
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
}
