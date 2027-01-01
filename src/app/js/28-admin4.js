
// ---------- Админка: столбики по времени, шапка на телефоне, путь бэкапа, лента версий, страны атак
const T2 = (n) => String(n).padStart(2, "0");
// Ось времени: 1 — сутки по часу, 3 — три дня по три часа; всегда 24 столбика, границы — по часам устройства
function slotAxis(days) {
  const w = days === 3 ? 3 : 1, d = new Date(); d.setMinutes(0, 0, 0); d.setHours(d.getHours() - (d.getHours() % w) + w - 24 * w);
  const S = Array.from({ length: 24 }, (_, i) => { const a = new Date(d); a.setHours(a.getHours() + i * w); const b = new Date(a); b.setHours(b.getHours() + w);
    return { ts: a.getTime() / 1000, day: T2(a.getDate()) + "." + T2(a.getMonth() + 1), t: T2(a.getHours()) + ":00–" + T2(b.getHours()) + ":00", l: w === 3 ? (a.getHours() < 3 ? T2(a.getDate()) + "." + T2(a.getMonth() + 1) : "") : a.getHours() % 6 ? "" : T2(a.getHours()) + ":00" }; });
  return { S, at: (ts) => { let i = S.length - 1; while (i >= 0 && S[i].ts > ts) i--; return i; } };
}
// Ряды столбиков над общей осью: R — [{n: название, c: цвет, v: числа, b: из них проблемы}]; у каждого ряда своя высота и свой максимум
function slotBars(S, R, o) {
  o = o || {};
  const tt = (i) => S[i].day + ", " + S[i].t;
  return '<div class="tbs">' + R.map((r) => { const mx = Math.max(1, ...r.v), sum = r.v.reduce((a, x) => a + x, 0);
    return '<div class="tbr" style="--c:' + r.c + '">' + (r.n ? '<div class="tbrh"><span>' + r.n + "</span><b>" + NUMB(sum) + "</b></div>" : "") + '<div class="tbrb">' + r.v.map((n, i) => { const b = r.b ? r.b[i] : 0, t = tt(i) + ": " + n;
      return '<button type="button" data-ti="' + i + '" class="' + (n ? "" : "z") + (o.sel === i ? " on" : "") + '" title="' + t + '" aria-label="' + t + '"><i style="height:' + (n ? Math.max(8, (n / mx) * 100).toFixed(1) : 0) + '%">' + (b ? '<u style="height:' + ((b / n) * 100).toFixed(1) + '%"></u>' : "") + "</i></button>"; }).join("") + "</div></div>"; }).join("") +
    '<div class="tbx" aria-hidden="true">' + S.map((x, i) => (x.l && i < (wide() ? 21 : 19) ? '<span style="left:' + ((i / S.length) * 100).toFixed(2) + '%">' + x.l + "</span>" : "")).join("") + '<span class="z">сейчас</span></div></div>';
}

// Телефон: название раздела — сразу в шапке, рядом «назад» к настройкам; отдельной крупной строки нет
function admHead(t) {
  const a = admMode(), sub = a && !["dash", "boxes", "people", "c_more"].includes(t);
  let b = $("#hbk");
  if (!b) { b = document.createElement("button"); b.type = "button"; b.id = "hbk"; b.setAttribute("aria-label", "Назад к настройкам"); b.innerHTML = ic("chev"); b.onclick = () => { hap("s"); go("c_more"); }; $("#hd").prepend(b); }
  b.hidden = !sub; document.body.classList.toggle("adsub", sub);
  if (a) $("#ttl").textContent = VIEWS[t][1];
}

// «Входы»: лента по часам — удачные и подборы пароля отдельными рядами
let LGAX = null;
function lgChart(d) {
  if (!d.hrs) return "";
  const A = LGAX = slotAxis(d.d), ok = Array(24).fill(0), bad = Array(24).fill(0);
  for (const x of d.hrs) { const i = A.at(x[0]); if (i >= 0) { ok[i] += x[1]; bad[i] += x[2]; } }
  A.ok = ok; A.bad = bad;
  return slotBars(A.S, [{ n: "Удачные входы", c: "var(--acc)", v: ok }, { n: "Неудачные попытки", c: "var(--bad)", v: bad }]) + '<div class="cd tbn" id="lgn"' + (hintOn("lgbar") ? ">Нажмите на столбик — покажу, сколько было за это время" : " hidden>") + "</div>";
}
function lgChartBind(box) {
  box.querySelectorAll(".tbs [data-ti]").forEach((b) => (b.onclick = () => {
    const i = Number(b.dataset.ti); hap("s");
    box.querySelectorAll(".tbs [data-ti]").forEach((x) => x.classList.toggle("on", Number(x.dataset.ti) === i));
    box.querySelector("#lgn").hidden = false; box.querySelector("#lgn").innerHTML = "<b>" + LGAX.S[i].day + ", " + LGAX.S[i].t + "</b>: удачных " + LGAX.ok[i] + ", неудачных " + LGAX.bad[i];
  }));
}

// «Бэкапы»: путь письма — сервер, шифрование, хранилище; у каждого шага своё состояние
function bkPath(b) {
  const old = b.last && Date.now() / 1000 - b.last > 1.5 * 86400, ck = b.chk && b.chk.ts ? b.chk : null;
  const st = b.conf ? [["server", "Сервер", b.last ? "копия снята " + ago(b.last) : "первая копия — ночью", b.last ? (old ? "warn" : "ok") : "mute"],
    ["lock", "Шифрование", "открыть можно только вашим ключом", "ok"],
    ["cloud", "Хранилище", ck ? (ck.ok ? "копии читаются · " + ago(ck.ts) : "есть ошибки в копиях") : "проверка копий ещё не шла", ck ? (ck.ok ? "ok" : "bad") : "mute"]]
    : [["server", "Сервер", "вся почта — только здесь", "warn"], ["lock", "Шифрование", "ключ появится при настройке", "mute"], ["cloud", "Хранилище", "ещё не выбрано", "mute"]];
  return '<div class="card pth' + (b.conf ? "" : " off") + '">' + st.map((x) => '<div class="pths ' + x[3] + '"><span class="pthi">' + ic(x[0]) + '<i class="pthd">' + ic({ ok: "check", warn: "clock", bad: "x", mute: "more" }[x[3]]) + "</i></span><div><b>" + x[1] + "</b><small>" + x[2] + "</small></div></div>").join('<i class="pthl" aria-hidden="true"></i>') + "</div>";
}

// «Обзор», когда чинить нечего: что сервер сделал за неделю
function calmCard(d) {
  const D = (d.mail && d.mail.days) || [], W = D.slice(-7), P = D.slice(-14, -7), sum = (L, k) => L.reduce((a, x) => a + (x[k] || 0), 0); if (W.length < 2) return "";
  const n = sum(W, "in") + sum(W, "out"), was = P.length === 7 ? sum(P, "in") + sum(P, "out") : 0, df = was ? Math.round(((n - was) / was) * 100) : 0, sp = sum(W, "spam"), m = (d.mail && d.mail.month) || {};
  const it = (i, c, v, t) => '<div class="clm"><span class="tic" style="--c:var(--' + c + ')">' + ic(i) + "</span><div><b>" + v + "</b><small>" + t + "</small></div></div>";
  return '<div class="card clmc" data-dk="why"><h2>' + ic("check") + ' Спокойная неделя</h2><div class="clmg">' + it("mail", "acc", NUMB(n), plural(n, "письмо прошло", "письма прошло", "писем прошло") + (Math.abs(df) >= 5 ? ", на " + Math.abs(df) + "% " + (df > 0 ? "больше" : "меньше") : "")) +
    it("spam", "spam", NUMB(sp), "спама отсеяно") + it("shield", "ok", NUMB(m.ban || 0), plural(m.ban || 0, "атака отбита", "атаки отбиты", "атак отбито") + " за месяц") +
    (d.backup && d.backup.conf && d.backup.last ? it("cloud", "ok", ago(d.backup.last), "последний бэкап") : "") + "</div></div>";
}

// «Обновления»: один список — JS Mail, контейнеры, Debian; у каждого состояние, кнопка и возврат к прежней версии
function updList(el, d, r) {
  if (!el || !d) return;
  const os = d.os || {}, up = d.upd || [], nv = (r && r.newv) || d.newv || "", notes = (r && r.notes) || [], busy = jobLive(d.job) ? " disabled" : "";
  const b = (job, i, t, c) => '<button type="button" data-uj="' + job + '"' + (c ? ' class="' + c + '"' : "") + busy + ">" + (i ? ic(i) : "") + t + "</button>";
  const row = (c, i, t, sub, btn, more) => '<div class="ulr ' + c + '"><span class="tic">' + ic(i) + '</span><div class="t"><b>' + t + '</b><div class="muted">' + sub + "</div>" + (more || "") + "</div>" + (btn ? '<div class="ulb">' + btn + "</div>" : ic("check", "uok")) + "</div>";
  const nt = nv && notes.length ? notes.slice(0, 6).map((n) => '<div class="wnv">' + (notes.length > 1 ? "<b>" + e(n.v) + "</b>" : "") + "<ul>" + n.items.slice(0, 12).map((x) => "<li>" + e(x) + "</li>").join("") + "</ul></div>").join("") : "";
  const cn = up.map((u) => '<div class="muted">' + e(u.n.replace(" (почта)", "")) + (u.new && u.cur !== u.new ? ": " + e(u.cur) + " → <b>" + e(u.new) + "</b>" : ": новая сборка") + "</div>").join("");
  const back = [r && r.bak ? '<div class="ulh"><span>JS Mail ' + e(r.bak) + "<small>прошлая версия. Почта и настройки при возврате не меняются</small></span>" + b("selfrollback", "", "Вернуть", "sec") + "</div>" : "",
    r && r.rts ? '<div class="ulh"><span>Контейнеры до ' + fmtTs(r.rts) + "<small>NPM и Stalwart — какими были до обновления</small></span>" + b("rollback", "", "Откатить", "sec") + "</div>" : ""].join("");
  el.innerHTML = '<div class="card ull">' +
    row(nv ? "warn" : "ok", "pkg", "JS Mail", nv ? e(d.version) + " → <b>" + e(nv) + "</b> · вышла новая версия" : e(d.version) + " · последняя", nv ? b("selfupdate", "up", "Обновить") : "", nt) +
    row(up.length ? "warn" : "ok", "up", "Контейнеры", up.length ? "можно обновить: " + up.length : "свежие" + (d.lupd && d.lupd.cont ? " · обновлялись " + ago(d.lupd.cont) : ""), up.length ? b("update", "up", "Обновить") : "", cn) +
    row(os.n || os.reboot ? "warn" : "ok", "server", "Debian", (os.n ? os.n + " " + plural(os.n, "обновление", "обновления", "обновлений") + (os.sec ? " · из них безопасности " + os.sec : "") : "всё стоит") + (os.reboot ? " · нужна перезагрузка" : ""),
      (os.n ? b("osupd", "up", "Обновить") : "") + (os.reboot ? b("reboot", "refresh", "Перезагрузить", "sec") : "")) +
    (back ? '<details class="ulk"><summary>' + ic("refresh") + "<span>Вернуть прежнюю версию</span>" + ic("chev", "chev") + "</summary>" + back + "</details>" : "") + "</div>";
  el.querySelectorAll("[data-uj]").forEach((x) => (x.onclick = () => runJob(x.dataset.uj).catch(fail)));
}

// «Защита»: откуда атаки — полосы по странам и доля VPN; страна — из своей базы, без неё — по домену провайдера
function atkFrom(ips) {
  const L = (ips && ips.blocked) || [], cn = {}; let unk = 0;
  for (const x of L) { const m = x.cc ? [0, x.cc] : /title="([A-Z]{2})"/.exec(flag(x.org)); if (m) cn[m[1]] = (cn[m[1]] || 0) + 1; else unk++; }
  const A = Object.entries(cn).sort((a, b) => b[1] - a[1]), top = A.slice(0, 5), rest = A.slice(5).reduce((a, x) => a + x[1], 0), mx = Math.max(1, rest, unk, ...top.map((x) => x[1])), vp = L.filter((x) => x.k).length;
  const row = (t, n, mu) => '<div class="crw' + (mu ? " mu" : "") + '"><span>' + t + "</span><b>" + n + '</b><i><u style="width:' + ((n / mx) * 100).toFixed(1) + '%"></u></i></div>';
  return '<div class="gsw"><div class="gsh"><b>Откуда</b><span>сейчас в блоке ' + L.length + "</span></div>" + (L.length ? top.map((x) => row(flagCc(x[0]) + e(ccName({ cc: x[0], cn: x[0] }) || x[0]), x[1])).join("") + (rest ? row("Другие страны", rest, 1) : "") + (unk ? row("Страна неизвестна", unk, 1) : "") +
    (vp ? '<div class="crv">' + ic("shield") + "<span>VPN и дата-центры: <b>" + vp + " из " + L.length + "</b></span></div>" : "") : '<div class="muted">Никто не заблокирован.</div>') + "</div>";
}
