// ---------- Админка: общие части «Обзора», «Событий», «Ящиков» и «Пользователей»
// Понятное имя контейнера JS Mail
function CNM(n) {
  const k = { npm: "NPM — сайты и сертификаты", "stalwart-mail": "Почта (Stalwart)", "js-mail-roundcube": "Roundcube", "js-mail-hook": "Приём запросов панели", "nextcloud-aio-mastercontainer": "Nextcloud — мастер AIO" };
  if (k[n]) return k[n];
  if (/^nextcloud-aio-/.test(n)) return "Nextcloud · " + n.replace("nextcloud-aio-", "");
  return n;
}
// Паспорт сервера: версии, IP, система, время работы, обновления — одной строкой фишек
function passport(d) {
  const p = d.pass || {}, os = d.os || {}, upd = (d.upd || []).length + (d.newv ? 1 : 0) + (os.n > 0 ? 1 : 0);
  const chip = (i, t, attr, c) => '<span class="ppc' + (c ? " " + c : "") + '"' + (attr || "") + ">" + ic(i) + t + "</span>";
  // На виду — то, что требует внимания, и IP; справочное (версии, система) — под «Подробнее»
  const main = [], more = [];
  // На телефоне IP — под «Подробнее»: на виду только то, что требует действий
  if (p.ip) (wide() ? main : more).push(chip("globe", "IP <b>" + e(p.ip) + "</b>", ' data-ip="' + e(p.ip) + '" title="Внешний адрес сервера — нажмите, чтобы скопировать" role="button" tabindex="0"', "tap"));
  (d.mon ? more : main).push(chip("eye", d.mon ? "сторож" : "нет сторожа", ' data-mon="1" role="button" tabindex="0" title="Внешний сервис, который сообщит, если сервер пропадёт"', d.mon ? "ok tap" : "warn tap"));
  if (d.stp !== undefined) (d.stp === "ok" || d.stp === "off" ? more : main).push(chip("globe", { ok: "страница: всё работает", down: "страница: сбой", maint: "страница: идут работы", off: "страница скрыта" }[d.stp] || "страница состояния", ' data-stp="1" role="button" tabindex="0" title="Публичная страница состояния почты"', (d.stp === "down" ? "warn " : d.stp === "ok" ? "ok " : "") + "tap"));
  // Обновления и перезагрузка — одним чипом: ведут в одно место
  if (upd || os.reboot) main.push(chip(os.reboot ? "refresh" : "up", (upd ? "обновлений: <b>" + upd + "</b>" : "") + (upd && os.reboot ? " · " : "") + (os.reboot ? "перезагрузка" : ""), ' data-pu="1" role="button" tabindex="0" title="' + e(os.reboot ? "Нужна перезагрузка: " + os.reboot : "Что можно обновить") + '"', os.reboot ? "warn tap" : "tap"));
  if (!upd) more.push(chip("ok", "всё обновлено", "", "ok"));
  more.unshift(chip("server", "JS Mail <b>" + e(d.version) + "</b>", ' title="Версия JS Mail"'),
    ...(p.stv ? [chip("mail", "Stalwart <b>" + e(p.stv) + "</b>", ' title="Версия почтового сервера"')] : []),
    ...(p.os ? [chip("cpu", e(p.os.replace(/ GNU\/Linux/, "")), ' title="Система' + (p.kern ? ", ядро " + e(p.kern) : "") + '"')] : []));
  return '<div class="pport" data-dk="pass">' + main.join("") + '<span class="ppx">' + more.join("") + "</span>" +
    '<button type="button" class="ppc tap ppm" data-ppm aria-expanded="false">' + ic("more") + "<span>Подробнее</span></button></div>";
}
// Две колонки на широком экране: слева карточки, справа живая лента событий и заявки
const dsplit = () => window.innerWidth >= 1180;
function dashSplit(M) {
  if (!dsplit()) return;
  const side = ["rq", "ev", "sec"].map((k) => M.querySelector(':scope > [data-dk="' + k + '"]')).filter(Boolean);
  if (!side.length) return;
  const dm = document.createElement("div"), ds = document.createElement("aside");
  dm.className = "dmain"; ds.className = "dside";
  const head = [...M.children].filter((x) => x.classList.contains("greet") || x.dataset.dk === "pass");
  const rest = [...M.children].filter((x) => !head.includes(x) && !side.includes(x) && !x.classList.contains("btns"));
  const tail = [...M.children].filter((x) => x.classList.contains("btns"));
  rest.forEach((x) => dm.appendChild(x));
  side.forEach((x) => ds.appendChild(x));
  M.append(dm, ds, ...tail);
  M.classList.add("dsplit");
}
// Лента событий для «Обзора»: последние N, новые подсвечиваются
const EVK = (x) => (x.kind === "bad" ? "bad" : x.kind === "warn" ? "warn" : x.kind === "ok" ? "ok" : "acc");
// Цвет значка по типу: вход — синий, блокировка — красный, бэкап — зелёный, обновление — фиолетовый, действие админа — янтарный
const EVTC = { "🔐": "var(--in)", "🛡": "var(--bad)", "💾": "var(--ok)", "📦": "var(--acc2)", "🔄": "var(--acc2)", "🧑‍💼": "#f59e0b", "🙋": "#ec4899", "✉️": "var(--in)" };
const EVC = (x) => (x.nw || x.kind === "warn" ? "var(--warn)" : x.kind === "bad" ? "var(--bad)" : EVTC[x.icon] || "var(--" + EVK(x) + ")");
function evLine(x, fresh) {
  return '<div class="li evl' + (fresh ? " fresh" : "") + (x.nw ? " nwp" : "") + '" data-ek="' + e(x.ts + "|" + x.title) + '"><span class="tic" style="--c:' + EVC(x) + '"' + (x.nw ? ' title="Вход с нового места"' : "") + ">" + ic(EVI[x.icon] || "more") + '</span><div class="t"><div class="evh"><span class="a">' + e(x.title) + "</span><time>" + ago(x.ts) + "</time></div>" +
    // Детали — одной строкой ниже, «новое место» — отдельной меткой
    (x.nw || x.sub || x.org ? '<div class="muted evd">' + (x.nw ? '<span class="nwm">новое место</span>' : "") + "<span>" + (x.org ? flag(x.org) : "") + e(x.sub || "") + "</span></div>" : "") + "</div></div>";
}
function evFeed(list, n, old) {
  const ev = (list || []).slice(0, n), seen = old ? new Set(old) : null;
  return '<div class="chead"><h2>' + ic("list") + ' Последние события' + (dsplit() ? '<i class="live" title="Обновляется сама"></i>' : "") + '</h2><a href="#" id="evall">Все →</a></div>' +
    (ev.length ? ev.map((x) => evLine(x, seen && !seen.has(x.ts + "|" + x.title))).join("") : empty("clock", "Тихо", "За три дня на сервере ничего не произошло.", "", "all-ok"));
}
function bindEvFeed(M) {
  const a = M.querySelector("#evall"); if (a) a.onclick = (ev) => { ev.preventDefault(); go("events"); };
  M.querySelectorAll("#evcard .evl").forEach((x) => (x.onclick = () => { EVSEL = x.dataset.ek; go("events"); }));
}
// Раз в 30 секунд — свежие события в ленту справа, пока открыт «Обзор»
function evLive() {
  clearInterval(evLive.t);
  if (!dsplit()) return;
  evLive.t = setInterval(async () => {
    const c = $("#evcard");
    if (TAB !== "dash" || !c || document.hidden) { if (!c || TAB !== "dash") clearInterval(evLive.t); return; }
    try {
      const r = await call0("adm_events");
      const old = [...c.querySelectorAll(".evl")].map((x) => x.dataset.ek);
      const nw = (r.events || []).slice(0, 12).map((x) => x.ts + "|" + x.title);
      if (nw.join() === old.join()) return;
      c.innerHTML = evFeed(r.events, 12, old); bindEvFeed(c.parentNode || c);
    } catch (x) { /* тихо: попробуем в следующий раз */ }
  }, 30000);
}
// Флаг страны по домену провайдера (mts.ru → 🇷🇺); без внешних служб, поэтому не у всех
function flag(org) {
  const t = String(org || "").toLowerCase().split(".").pop();
  if (!/^[a-z]{2}$/.test(t) || ["io", "me", "tv", "co", "cc", "ai", "fm", "ws", "su", "to", "ly", "gg", "eu"].includes(t)) return "";
  const c = (t === "uk" ? "gb" : t).toUpperCase();
  return '<span class="flg" title="' + e(c) + '">' + String.fromCodePoint(...[...c].map((x) => 0x1f1a5 + x.charCodeAt(0))) + "</span> ";
}
// Столбики с подсказкой: pts — [[подпись, значение]], fmt — как показать значение
function barChart(pts, color, fmt) {
  const W0 = 480, H = 130, n = pts.length, bw = W0 / Math.max(1, n), mx = niceMax(Math.max(1, ...pts.map((x) => x[1])));
  let s = '<svg class="scr bch" viewBox="0 0 ' + W0 + " " + (H + 16) + '" role="img">' +
    '<line x1="0" x2="' + W0 + '" y1="6" y2="6" stroke="var(--line)" stroke-dasharray="3 3"/><text x="2" y="17" font-size="10" fill="var(--mute)">' + e(fmt(mx)) + "</text>";
  pts.forEach((p, i) => {
    const hh = Math.max(1.5, (p[1] / mx) * (H - 8)), x = i * bw;
    s += '<rect class="hl" data-i="' + i + '" x="' + x.toFixed(1) + '" y="0" width="' + bw.toFixed(1) + '" height="' + H + '"/>' +
      '<rect x="' + (x + bw * 0.16).toFixed(1) + '" y="' + (H - hh).toFixed(1) + '" width="' + (bw * 0.68).toFixed(1) + '" height="' + hh.toFixed(1) + '" rx="' + Math.min(3, bw * 0.3).toFixed(1) + '" fill="' + color + '"' + (i === n - 1 ? "" : ' opacity=".72"') + "/>";
  });
  const lab = (i) => '<text x="' + (i === 0 ? 0 : i === n - 1 ? W0 : i * bw + bw / 2).toFixed(1) + '" y="' + (H + 13) + '" font-size="10" text-anchor="' + (i === 0 ? "start" : i === n - 1 ? "end" : "middle") + '" fill="var(--mute)">' + e(pts[i][0]) + "</text>";
  if (n) s += lab(0) + (n > 2 ? lab(Math.floor(n / 2)) : "") + lab(n - 1);
  return s + "</svg>";
}
function bindBar(box, pts, fmt, out) {
  const sv = box.querySelector("svg.bch"); if (!sv) return;
  const bw = 480 / pts.length;
  scrub(sv, (x) => Math.floor(x / bw), pts.length, (i) => {
    sv.querySelectorAll(".hl").forEach((r) => r.classList.toggle("on", Number(r.dataset.i) === i));
    out.innerHTML = "<b>" + e(pts[i][0]) + "</b>: " + e(fmt(pts[i][1]));
  });
}
// Нажатие на плитку: график за 30 дней (письма, диск) или за сутки (процессор, память)
function trendSheet(d, k, more) {
  const dd = (ts) => { const x = new Date(ts * 1000); return String(x.getDate()).padStart(2, "0") + "." + String(x.getMonth() + 1).padStart(2, "0"); };
  const days = d.mail.days || [], sy = d.sys || { hist: [] };
  const T = {
    in: ["in", "Принято писем", "var(--in)", days.map((x) => [x.d, x.in]), (v) => v + " " + plural(v, "письмо", "письма", "писем")],
    out: ["send", "Отправлено писем", "var(--out)", days.map((x) => [x.d, x.out]), (v) => v + " " + plural(v, "письмо", "письма", "писем")],
    spam: ["spam", "Спам", "var(--spam)", days.map((x) => [x.d, x.spam]), (v) => v + " " + plural(v, "письмо", "письма", "писем")],
    disk: ["disk", "Занято на диске", "var(--acc)", (d.diskh || []).slice(-30).map((x) => [dd(x[0]), x[1]]), (v) => fmtB(v)],
    cpu: ["cpu", "Процессор за сутки", cpuCol(sy.cpu || 0), (sy.hist || []).map((x) => [hhmm(new Date(x[0] * 1000)), x[1]]), (v) => Math.round(v) + "%"],
    mem: ["gauge", "Память за сутки", "var(--acc2)", (sy.hist || []).map((x) => [hhmm(new Date(x[0] * 1000)), x[2]]), (v) => Math.round(v) + "%"],
  }[k];
  if (!T) return more();
  const pts = T[3], vals = pts.map((x) => x[1]), sum = vals.reduce((a, v) => a + v, 0), mx = vals.length ? Math.max(...vals) : 0;
  const avg = vals.length ? sum / vals.length : 0, per = k === "cpu" || k === "mem" ? "сутки" : pts.length + " " + plural(pts.length, "день", "дня", "дней");
  const st = (l, v) => '<div class="tile"><div class="l">' + l + '</div><div class="n">' + e(v) + "</div></div>";
  const m = sheet("<h3>" + ic(T[0]) + " " + T[1] + ' <span class="muted" style="font-weight:400">· ' + per + "</span></h3>" +
    (pts.length < 2 ? empty("gauge", "Данных пока мало", "График появится, когда накопится хотя бы два дня.", "", "empty-stats") :
      '<div class="tiles st3">' + (k === "disk" ? st("сейчас", fmtB(vals[vals.length - 1])) + st("было", fmtB(vals[0])) + st("рост", fmtB(Math.max(0, vals[vals.length - 1] - vals[0])))
        : k === "cpu" || k === "mem" ? st("сейчас", T[4](vals[vals.length - 1])) + st("в среднем", T[4](avg)) + st("пик", T[4](mx))
          : st("всего", String(sum)) + st("в день", String(Math.round(avg * 10) / 10)) + st("максимум", String(mx))) + "</div>" +
      '<div class="tch">' + barChart(pts, T[2], T[4]) + '</div><div class="cd" id="tcd">Проведите по графику — покажу значение</div>') +
    '<div class="btns"><button class="sec" id="tmore">' + ic("chev") + "Подробнее на «Обзоре»</button></div>");
  if (pts.length >= 2) bindBar(m, pts, T[4], m.querySelector("#tcd"));
  m.querySelector("#tmore").onclick = () => { m.close(); setTimeout(more, 260); };
}
// Красная метка «почти полных» ящиков у пункта «Ящики»
const dashBoxes = {};
// Почти полные ящики видны в самом списке (фильтр «Почти полные»): значок в меню не нужен
function fullBadge() { setBadge(0, "boxes"); }
// Кольцо заполнения для карточки ящика на телефоне
function fillRing(p, inf) {
  // Без ограничения кольцо не нужно — короткая метка вместо пустого круга
  if (inf) return '<span class="frg frn">без<br>лимита</span>';
  const R = 15, C = 2 * Math.PI * R, col = p >= 90 ? "var(--bad)" : p >= 80 ? "var(--warn)" : "var(--acc)";
  return '<span class="frg"><svg viewBox="0 0 36 36"><circle cx="18" cy="18" r="' + R + '" fill="none" stroke="var(--line)" stroke-width="4"/>' +
    '<circle cx="18" cy="18" r="' + R + '" fill="none" stroke="' + col + '" stroke-width="4" stroke-linecap="round" stroke-dasharray="' + ((Math.max(p, 2) / 100) * C).toFixed(1) + " " + C.toFixed(1) + '" transform="rotate(-90 18 18)"/>' +
    '</svg><b style="color:' + col + '">' + p + "%</b></span>";
}
// Сводка над списком ящиков: место, активность, кто не заходил, почти полные
function boxStats(d) {
  const L = d.boxes, now = Date.now() / 1000, used = L.reduce((a, b) => a + (b.used || 0), 0);
  const act = L.filter((b) => { const s = seenBest(b.seen); return s && now - s[0] < 7 * 86400; }).length;
  const nol = L.filter((b) => !seenBest(b.seen)).length, full = L.filter((b) => b.q > 0 && pct(b.used, b.q) >= 80).length;
  const dk = d.disk || {}, free = dk.total ? Math.max(0, dk.total - dk.used) : 0;
  const c = (i, col, l, n, sub, f) => '<div class="card bst' + (f ? " tap" : "") + '"' + (f ? ' data-bf="' + f + '"' : "") + '><span class="tic" style="--c:var(--' + col + ')">' + ic(i) + '</span><div><div class="l">' + l + '</div><div class="n">' + n + '</div><div class="muted">' + sub + "</div></div></div>";
  return '<div class="bsts">' +
    c("disk", "acc", "Занято ящиками", e(fmtB(used)), dk.total ? "на диске свободно " + e(fmtB(free)) : "всего " + L.length + " " + plural(L.length, "ящик", "ящика", "ящиков")) +
    c("zap", "ok", "Активны за неделю", act + '<small> из ' + L.length + "</small>", L.length ? Math.round((act / L.length) * 100) + "% ящиков" : "—") +
    c("clock", nol ? "warn" : "mute", "Не заходили", String(nol), nol ? "ни одного входа" : "все хоть раз входили", nol ? "nolog" : "") +
    c("gauge", full ? "bad" : "mute", "Почти полные", String(full), full ? "заняты на 80% и больше" : "места всем хватает", full ? "full" : "") + "</div>";
}
// Быстрая смена размера ящика (из строки таблицы)
function quotaQuick(a, used, q) {
  const s = sheet("<h3>" + ic("gauge") + " Размер ящика</h3><p class=\"muted\">" + e(a) + ": сейчас " + (q > 0 ? fmtB(q) : "без ограничения") + ", занято " + fmtB(used) + '. Владельцу придёт сообщение в MAX.</p><div id="qqp"></div><div class="btns"><button id="qqs">Сохранить</button></div>');
  const qp = qPicker(s.querySelector("#qqp"), q > 0 ? Math.round(q / 1073741824) : 0, used);
  s.querySelector("#qqs").onclick = async () => { const g = qp.val(); if (!Number.isInteger(g)) return toast("Укажите размер в ГБ", true); try { const r = await mbcall(a, "quota", { gb: g }); s.close(); toast(r.message || "Сохранено"); vBoxes(); } catch (y) { fail(y); } };
}
// Схема регистрации: что происходит по шагам в выбранном режиме
function regSteps(mode, d) {
  const S = {
    open: [["search", "Человек находит бота в MAX"], ["userp", "Нажимает «Получить ящик» и выбирает адрес"], ["ok", "Ящик создаётся сразу — без вас"], ["gauge", "Не больше " + d.reg.dmax + " в сутки, один на человека"]],
    req: [["userp", "Человек просит ящик в боте"], ["bell", "Заявка приходит вам — сюда и в MAX"], ["ok", "Вы создаёте ящик или отклоняете"], ["send", "Бот сообщает человеку итог"]],
    off: [["ticket", "Вы создаёте приглашение"], ["share", "Отправляете ссылку или QR-код"], ["ok", "По ссылке ящик создаётся сразу"], ["ban", "Без приглашения бот ящик не даст"]],
  }[mode] || [];
  return '<div class="rgsteps">' + S.map((x, i) => '<div class="rgst"><span class="rgsn">' + (i + 1) + '</span><span class="tic">' + ic(x[0]) + "</span><span>" + e(x[1]) + "</span></div>").join('<i class="rgsa">' + ic("chev") + "</i>") + "</div>";
}
// Короткий вид ссылки: max.ru/бот?start=j…7f3a
const shortLink = (u) => { const m = String(u || "").match(/^https?:\/\/([^/?]+)(\/[^?]*)?\?(?:start|inv)=(\w+)$/); if (!m) return String(u || "").replace(/^https?:\/\//, ""); const c = m[3].length > 8 ? m[3].slice(0, 3) + "…" + m[3].slice(-4) : m[3]; return (m[1] === "max.ru" ? "@" + (m[2] || "").replace(/^\//, "") : m[1]) + " · " + c; };
function invCard(i) {
  const used = i.n ? Math.max(0, i.n - i.left) : null, now = Date.now() / 1000, dl = Math.max(0, Math.ceil((i.exp - now) / 86400));
  const p = i.n ? Math.round((used / i.n) * 100) : 0, ln = i.link || i.web || "";
  return '<div class="card inv">' + (i.link ? '<button class="iqr" data-qr="' + e(i.link) + '" title="QR-код крупно" aria-label="QR-код"><span class="qrs" data-qrl="' + e(i.link) + '">' + ic("qr") + "</span></button>" : "") +
    '<div class="ivb"><div class="ivh"><b>@' + e(i.domain) + '</b><span class="pill' + (dl <= 1 ? " warn" : "") + '">' + (dl ? "ещё " + dl + " " + plural(dl, "день", "дня", "дней") : "последний день") + "</span></div>" +
    (used !== null ? '<div class="bar"><i style="width:' + Math.max(2, p) + '%"></i></div><div class="muted">использовано <b>' + used + " из " + i.n + "</b> · до " + fmtD(i.exp) + "</div>"
      : '<div class="muted">осталось мест: <b>' + i.left + "</b> · до " + fmtD(i.exp) + "</div>") +
    (ln ? '<div class="ivl"><span class="mono" title="' + e(ln) + '">' + e(shortLink(ln)) + '</span><button class="sec ib" data-cp="' + e(ln) + '" title="Копировать ссылку" aria-label="Копировать">' + ic("copy") + "</button></div>" : '<div class="muted">Код: <code>' + e(i.code) + "</code></div>") +
    '<div class="act iact">' + (ln ? '<button data-cp="' + e(ln) + '">' + ic("copy") + 'Копировать</button><button class="sec ib" data-sh="' + e(ln) + '" title="Поделиться" aria-label="Поделиться">' + ic("share") + "</button>" : "") +
    '<button class="sec ib dz" data-del="' + e(i.code) + '" title="Удалить" aria-label="Удалить">' + ic("trash") + "</button></div></div></div>";
}
// Маленькие QR-коды в карточках приглашений: по одному запросу на каждое, не больше шести
function invQrs(root) {
  [...root.querySelectorAll("[data-qrl]")].slice(0, 6).forEach((el) => call0("adm_qr", { text: el.dataset.qrl }).then((r) => {
    const s = String(r.svg || ""), k = s.indexOf("<svg"); if (k >= 0 && el.isConnected) { el.innerHTML = s.slice(k); el.classList.add("on"); }
  }).catch(() => null));
}
// Почасовая активность над лентой: 72 столбика за три дня, проблемы — красным
function hourChart(list) {
  const now = Date.now() / 1000, h0 = Math.floor(now / 3600) * 3600 - 71 * 3600, all = Array(72).fill(0), bad = Array(72).fill(0);
  for (const x of list) { const i = Math.floor((x.ts - h0) / 3600); if (i >= 0 && i < 72) { all[i]++; if (x.kind === "bad" || x.kind === "warn") bad[i]++; } }
  // Лента времени, а не столбики: событий обычно мало, и редкие тонкие столбики читались как пустой график.
  // Точка на часе: больше событий — крупнее, с проблемами — красная; полосы суток и «сейчас» справа
  const mx = Math.max(1, ...all), W0 = 760, H = 44, bw = W0 / 72, cy = 22;
  let s = '<svg class="scr hch" viewBox="0 0 ' + W0 + " " + (H + 12) + '" role="img" aria-label="События по часам">';
  s += '<line x1="0" x2="' + W0 + '" y1="' + cy + '" y2="' + cy + '" stroke="var(--line)" stroke-width="2" stroke-linecap="round"/>';
  for (let i = 0; i < 72; i++) {
    const t = new Date((h0 + i * 3600) * 1000), x = i * bw;
    if (t.getHours() === 0) s += '<line x1="' + x.toFixed(1) + '" x2="' + x.toFixed(1) + '" y1="4" y2="' + (H - 4) + '" stroke="var(--line)" stroke-dasharray="3 3"/><text x="' + (x + 4).toFixed(1) + '" y="' + (H + 10) + '" font-size="10" fill="var(--mute)">' + String(t.getDate()).padStart(2, "0") + "." + String(t.getMonth() + 1).padStart(2, "0") + "</text>";
    s += '<rect class="hl" data-i="' + i + '" x="' + x.toFixed(1) + '" y="0" width="' + bw.toFixed(1) + '" height="' + H + '"/>';
    if (all[i]) {
      const r = 3 + 5 * Math.sqrt(all[i] / mx), c = bad[i] ? "var(--bad)" : "var(--acc)";
      s += '<circle cx="' + (x + bw / 2).toFixed(1) + '" cy="' + cy + '" r="' + (r + 3).toFixed(1) + '" fill="' + c + '" opacity=".16"/><circle cx="' + (x + bw / 2).toFixed(1) + '" cy="' + cy + '" r="' + r.toFixed(1) + '" fill="' + c + '"/>';
    }
  }
  s += '<text x="' + (W0 - 2) + '" y="' + (H + 10) + '" font-size="10" fill="var(--mute)" text-anchor="end">сейчас</text>';
  s += "</svg>";
  return { html: s, all: all, bad: bad, h0: h0 };
}
// Внешний сторож: сервер раз в 30 минут шлёт «я жив» в healthchecks.io или Uptime Kuma.
// Пропал сервер (свет, интернет, зависание) — сервис сам напишет на почту или в Telegram
async function monSheet() {
  let r;
  try { r = await call("adm_monitor", { op: "st" }); } catch (x) { return fail(x); }
  const st = r.on
    ? '<div class="status"><span class="ic">' + ic("eye") + "</span><div><b>Сторож включён</b><div class=\"muted\">" + e(r.kind === "kuma" ? "Uptime Kuma" : "healthchecks") + " · " + e(r.host) +
      (r.last ? " · последний сигнал " + ago(r.last.ts) + (r.last.ok ? "" : ' · <span style="color:var(--bad)">сервис не ответил</span>') : "") + "</div></div></div>"
    : "";
  const m = sheet("<h3>" + ic("eye") + ' Внешний сторож</h3><p class="muted">Если пропадёт свет или интернет или зависнет сервер, ни бот, ни панель ничего не сообщат — они на этом же сервере. Поэтому сервер каждые 30 минут шлёт сигнал «я жив» во внешний сервис. Нет сигнала час — сервис сам пришлёт вам письмо или сообщение в Telegram.</p>' + st +
    (r.on ? '<div class="btns"><button id="mot">' + ic("send") + 'Отправить сигнал</button><button class="sec dng" id="moo">' + ic("x") + "Выключить</button></div>"
      : '<div class="steps">' + [["Зарегистрируйтесь на healthchecks.io", 'Бесплатно: <a href="https://healthchecks.io" target="_blank" rel="noopener">healthchecks.io</a> → «Sign Up», вход по ссылке из письма.'],
        ["Создайте проверку", "«Add Check» → «Change Schedule…»: Period — 30 minutes, Grace Time — 30 minutes → «Save»."],
        ["Вставьте Ping URL", "Адрес вида https://hc-ping.com/1a2b… — сюда. Свой Uptime Kuma тоже подойдёт: монитор «Push», адрес Push URL."]]
        .map((x, i) => '<div class="step"><span class="sn">' + (i + 1) + '</span><div class="sc"><b>' + x[0] + '</b><div class="muted">' + x[1] + "</div></div></div>").join("") + "</div>" +
        '<input id="mou" type="url" autocomplete="off" spellcheck="false" placeholder="https://hc-ping.com/…"><div class="btns"><button class="big" id="mos">' + ic("check") + "Включить</button></div>"));
  const run = async (op, a) => { try { const z = await call("adm_monitor", Object.assign({ op: op }, a || {})); toast(z.message); m.close(); if (op !== "test") vDash(); } catch (x) { fail(x); } };
  if (m.querySelector("#mos")) m.querySelector("#mos").onclick = () => run("set", { url: m.querySelector("#mou").value.trim() });
  if (m.querySelector("#mot")) m.querySelector("#mot").onclick = () => run("test");
  if (m.querySelector("#moo")) m.querySelector("#moo").onclick = async () => { if (await ask("Выключить сторожа? Сервис перестанет получать сигналы и сообщит, что сервер пропал, — удалите проверку и там.")) run("off"); };
}
// Публичная страница состояния: ссылка, «Идут работы», скрыть / показать
async function stpSheet() {
  let r;
  try { r = await call("adm_status", { op: "st" }); } catch (x) { return fail(x); }
  const s = r.s || {}, mt = s.state === "maint";
  const lbl = { ok: "Всё работает", down: "Есть сбой: " + (s.svc || []).filter((x) => !x.ok).map((x) => x.n).join(", "), maint: "Идут работы: " + (s.note || "") }[s.state] || "Ещё нет данных";
  const m = sheet("<h3>" + ic("globe") + ' Страница состояния</h3><p class="muted">Открывается без входа: пользователи сами видят, работает ли почта, и не пишут «у меня не приходят письма». Сервер проверяет приём, отправку и чтение почты каждые 5 минут. Адресов, IP и текстов ошибок на странице нет.</p>' +
    (r.on ? '<div class="status"><span class="ic' + ({ ok: " sok", down: " sbad", maint: " swarn" }[s.state] || "") + '">' + ic(s.state === "ok" ? "check" : "zap") + "</span><div><b>" + e(lbl) + '</b><div class="muted">' + (s.up30 !== undefined ? "доступность за 30 дней " + e(s.up30) + "%" : "") + (s.ts ? " · проверено " + ago(s.ts) : "") + "</div></div></div>" +
      '<div class="secret">' + e(r.url) + '</div><div class="btns"><button class="sec" id="stc">' + ic("copy") + 'Скопировать</button><button class="sec" id="sto">' + ic("link") + "Открыть</button></div>" +
      "<h4>Работы на сервере</h4>" + (mt ? '<div class="btns"><button id="stm0">' + ic("check") + "Работы завершены</button></div>"
        : '<input id="stn" type="text" maxlength="200" placeholder="Например: обновляем сервер, до 23:30"><div class="btns"><button class="sec" id="stm">' + ic("sliders") + "Идут работы сейчас</button></div>") +
      (r.plan ? '<div class="status" style="margin-top:12px"><span class="ic">' + ic("clock") + "</span><div><b>Запланировано: " + e(whenTxt(r.plan.a * 1000)) + " — " + e(whenTxt(r.plan.b * 1000)) + '</b><div class="muted">' + e(r.plan.t) + '</div></div></div><div class="btns"><button class="sec" id="stpx">' + ic("x") + "Отменить план</button></div>"
        : mt ? "" : '<div class="lbl">Запланировать</div><div class="row2"><input id="stpa" type="datetime-local" aria-label="Начало"><select id="stpd" aria-label="Сколько продлится">' + [[15, "15 минут"], [30, "30 минут"], [60, "1 час"], [120, "2 часа"], [240, "4 часа"], [480, "8 часов"]].map((x) => '<option value="' + x[0] + '"' + (x[0] === 30 ? " selected" : "") + ">" + x[1] + "</option>").join("") + "</select></div>" +
          '<input id="stpt" type="text" maxlength="200" style="margin-top:8px" placeholder="Например: обновляем сервер, почта может быть недоступна">' + '<label class="tg"><span class="tl"><span class="tt">Сообщить всем в MAX и в новостях</span></span><input type="checkbox" id="stpm" checked><i></i></label>' +
          '<div class="btns"><button class="sec" id="stpo">' + ic("clock") + 'Запланировать</button></div><p class="muted" style="font-size:12.5px">За трое суток до начала пользователи увидят плашку в почте. В назначенное время на странице состояния само появится «Идут работы», а в конце — исчезнет.</p>') +
      '<div class="btns"><button class="sec dng" id="sth">' + ic("ban") + "Скрыть страницу</button></div>"
      : '<div class="btns"><button class="big" id="sts">' + ic("globe") + "Открыть страницу</button></div>"));
  const run = async (op, a) => { try { const z = await call("adm_status", Object.assign({ op: op }, a || {})); toast(z.message || "Готово"); m.close(); vDash(); } catch (x) { fail(x); } };
  const q = (s2) => m.querySelector(s2);
  if (q("#stc")) q("#stc").onclick = () => copyText(r.url);
  if (q("#sto")) q("#sto").onclick = () => openLink(r.url);
  if (q("#stm")) q("#stm").onclick = () => run("maint", { note: q("#stn").value.trim() });
  if (q("#stpa")) { const t = new Date(Date.now() + 86400e3); t.setHours(23, 0, 0, 0); q("#stpa").value = new Date(t - t.getTimezoneOffset() * 6e4).toISOString().slice(0, 16); }
  if (q("#stpo")) q("#stpo").onclick = () => { const t = Math.floor(new Date(q("#stpa").value).getTime() / 1000); if (!t) return toast("Укажите начало", true); run("plan", { at: t, till: t + Number(q("#stpd").value) * 60, note: q("#stpt").value.trim(), max: q("#stpm").checked }); };
  if (q("#stpx")) q("#stpx").onclick = () => run("planoff");
  if (q("#stm0")) q("#stm0").onclick = () => run("maintoff");
  if (q("#sth")) q("#sth").onclick = async () => { if (await ask("Скрыть страницу состояния? По ссылке будет «не найдено». Открыть снова можно здесь же.")) run("hide"); };
  if (q("#sts")) q("#sts").onclick = () => run("show");
}
// Debian: сколько пакетов ждёт (и сколько — безопасность), нужна ли перезагрузка
function osUpdHtml(os, busy) {
  const n = os.n || 0;
  return '<div class="up osu"><span class="tic">' + ic("cpu") + '</span><div class="t"><b>Система Debian</b><div class="muted">' +
    (n ? n + " " + plural(n, "пакет", "пакета", "пакетов") + (os.sec ? ' · <span style="color:var(--bad)">безопасность: ' + os.sec + "</span>" : "") : "пакеты обновлены") +
    (os.auto ? " · заплатки безопасности ставятся сами" + (os.ua ? " (" + ago(os.ua) + ")" : "") : "") +
    (os.reboot ? '<br><span style="color:var(--warn)">Нужна перезагрузка: ' + e(os.reboot) + "</span>" : "") + "</div>" +
    (os.pkgs && os.pkgs.length ? '<details class="osp"><summary class="muted">Что обновится</summary><div class="muted">' + e(os.pkgs.join(", ")) + (n > os.pkgs.length ? " и ещё " + (n - os.pkgs.length) : "") + "</div></details>" : "") + "</div></div>" +
    '<div class="btns">' + (n ? '<button class="sec" id="osupd"' + (busy ? " disabled" : "") + ">" + ic("up") + "Обновить Debian</button>" : "") +
    (os.reboot ? '<button class="sec" id="osrb"' + (busy ? " disabled" : "") + ">" + ic("refresh") + "Перезагрузить</button>" : "") + "</div>";
}
