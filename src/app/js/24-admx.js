// ---------- Админка: общие части «Обзора», «Событий», «Ящиков» и «Пользователей»
// Понятное имя контейнера JS Mail
function CNM(n) {
  const k = { npm: "NPM — сайты и сертификаты", "stalwart-mail": "Почта (Stalwart)", "js-mail-roundcube": "Roundcube", "js-mail-hook": "Приём запросов панели", "js-mail-read": "Быстрое чтение почты", "nextcloud-aio-mastercontainer": "Nextcloud — мастер AIO" };
  if (k[n]) return k[n];
  if (/^nextcloud-aio-/.test(n)) return "Nextcloud · " + n.replace("nextcloud-aio-", "");
  return n;
}
// Коротко для заголовка и кнопки: одно слово, без пояснения
const CNS = (n) => ({ npm: "NPM", "stalwart-mail": "Stalwart", "js-mail-roundcube": "Roundcube" })[n] || (/^nextcloud-aio-/.test(n) ? "Nextcloud" : n);
// Паспорт сервера: версии, IP, система, время работы, обновления — одной строкой фишек
function passport(d) {
  const p = d.pass || {}, os = d.os || {}, upd = (d.upd || []).length + (d.newv ? 1 : 0) + (os.n > 0 ? 1 : 0);
  const chip = (i, t, attr, c) => '<span class="ppc' + (c ? " " + c : "") + '"' + (attr || "") + ">" + ic(i) + t + "</span>";
  // На виду — только сбой страницы состояния; остальное видно в плитках или лежит под «О сервере»
  const main = [], more = [];
  if (p.ip) more.push(chip("globe", "IP <b>" + e(p.ip) + "</b>", ' data-ip="' + e(p.ip) + '" title="Внешний адрес сервера — нажмите, чтобы скопировать" role="button" tabindex="0"', "tap"));
  more.push(chip("eye", d.mon ? "сторож" : "нет сторожа", ' data-mon="1" role="button" tabindex="0" title="Внешний сервис, который сообщит, если сервер пропадёт"', d.mon ? "ok tap" : "warn tap"));
  if (d.stp !== undefined) (d.stp === "down" ? main : more).push(chip("globe", { ok: "страница: всё работает", down: "страница: сбой", maint: "страница: идут работы", off: "страница скрыта" }[d.stp] || "страница состояния", ' data-stp="1" role="button" tabindex="0" title="Публичная страница состояния почты"', (d.stp === "down" ? "warn " : d.stp === "ok" ? "ok " : "") + "tap"));
  // Обновления и перезагрузка — одним чипом: ведут в одно место
  if (upd || os.reboot) more.push(chip(os.reboot ? "refresh" : "up", (upd ? "обновлений: <b>" + upd + "</b>" : "") + (upd && os.reboot ? " · " : "") + (os.reboot ? "перезагрузка" : ""), ' data-pu="1" role="button" tabindex="0" title="' + e(os.reboot ? "Нужна перезагрузка: " + os.reboot : "Что можно обновить") + '"', os.reboot ? "warn tap" : "tap"));
  if (!upd) more.push(chip("ok", "всё обновлено", "", "ok"));
  more.unshift(chip("server", "JS Mail <b>" + e(d.version) + "</b>", ' title="Версия JS Mail"'),
    ...(p.stv ? [chip("mail", "Stalwart <b>" + e(p.stv) + "</b>", ' title="Версия почтового сервера"')] : []),
    ...(p.os ? [chip("cpu", e(p.os.replace(/ GNU\/Linux/, "")), ' title="Система' + (p.kern ? ", ядро " + e(p.kern) : "") + '"')] : []));
  return '<div class="pport">' + main.join("") + '<span class="ppx">' + more.join("") + "</span>" +
    '<button type="button" class="ppc tap ppm" data-ppm aria-expanded="false">' + ic("more") + "<span>О сервере</span></button></div>";
}
// Две колонки на широком экране: слева карточки, справа живая лента событий и заявки
const dsplit = () => window.innerWidth >= 1180;
function dashSplit(M) {
  if (!dsplit()) return;
  const side = ["rq", "ev", "sec"].map((k) => M.querySelector(':scope > [data-dk="' + k + '"]')).filter(Boolean);
  if (!side.length) return;
  const dm = document.createElement("div"), ds = document.createElement("aside");
  dm.className = "dmain"; ds.className = "dside";
  const head = [...M.children].filter((x) => x.dataset.dk === "hp");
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
  return '<div class="li evl' + (fresh ? " fresh" : "") + (x.nw ? " nwp" : "") + '" data-ek="' + e(x.ek) + '"><span class="tic" style="--c:' + EVC(x) + '"' + (x.nw ? ' title="Вход с нового места"' : "") + ">" + ic(EVI[x.icon] || "more") + '</span><div class="t"><div class="evh"><span class="a">' + e(x.title) + "</span><time>" + ago(x.ts) + "</time></div>" +
    // Детали — одной строкой ниже, «новое место» — отдельной меткой
    (x.nw || x.sub || x.org ? '<div class="muted evd">' + (x.nw ? '<span class="nwm">новое место</span>' : evPl(x) === "known" ? '<span class="nwm kn" title="Отсюда или через этого провайдера в ящик уже входили">знакомое место</span>' : "") + "<span>" + evFlag(x) + e(evSub(x)) + "</span></div>" : "") + "</div></div>";
}
function evFeed(list, n, old) {
  const ev = evGroup(list).slice(0, n), seen = old ? new Set(old) : null;
  return '<div class="chead"><h2>' + ic("list") + ' Последние события' + (dsplit() ? '<i class="live" title="Обновляется сама"></i>' : "") + '</h2><a href="#" id="evall">Все →</a></div>' +
    (ev.length ? ev.map((x) => evLine(x, seen && !seen.has(x.ek))).join("") : empty("clock", "Тихо", "За три дня на сервере ничего не произошло.", "", "all-ok"));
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
      const nw = evGroup(r.events).slice(0, 7).map((x) => x.ek);
      if (nw.join() === old.join()) return;
      c.innerHTML = evFeed(r.events, 7, old); bindEvFeed(c.parentNode || c);
    } catch (x) { /* тихо: попробуем в следующий раз */ }
  }, 30000);
}
// Флаги рисуем сами: в Windows флагов-эмодзи нет, там вместо них буквы. Полосы: h — поперёк, v — вдоль, цифра после цвета — ширина;
// x — скандинавский крест: поле, крест, [внутренний крест]. Кого здесь нет — эмодзи
const FLH = { RU: "fff 0039a6 d52b1e", DE: "000 d00 ffce00", NL: "ae1c28 fff 21468b", LU: "ed2939 fff 00a1de", AT: "ed2939 fff ed2939", HU: "cd2a3e fff 436f4d", BG: "fff 00966e d62612", EE: "0072ce 000 fff", LT: "fdb913 006a44 c1272d",
  LV: "9e3039*2 fff 9e3039*2", AM: "d90012 0033a0 f2a800", UA: "0057b7 ffd700", PL: "fff dc143c", ID: "f00 fff", MC: "ce1126 fff", ES: "aa151b f1bf00*2 aa151b", TH: "a51931 f4f5f8 2d2a4a*2 f4f5f8 a51931" };
const FLV = { FR: "002395 fff ed2939", IT: "009246 fff ce2b37", IE: "169b62 fff ff883e", BE: "000 fdda24 ef3340", RO: "002b7f fcd116 ce1126", NG: "008751 fff 008751" };
const FLX = { FI: "fff 003580", SE: "006aa7 fecc00", DK: "c8102e fff", NO: "ba0c2f fff 00205b", IS: "02529c fff dc1e35" };
const flStar = (x, y, r, c) => '<path fill="' + c + '" d="M' + Array.from({ length: 10 }, (_, i) => { const a = Math.PI * (i / 5 - 0.5), q = i % 2 ? r * 0.382 : r; return (x + q * Math.cos(a)).toFixed(2) + " " + (y + q * Math.sin(a)).toFixed(2); }).join("L") + 'z"/>';
const FLO = {
  JP: () => '<path fill="#fff" d="M0 0h30v20H0z"/><circle cx="15" cy="10" r="6" fill="#bc002d"/>',
  CH: () => '<path fill="#da291c" d="M0 0h30v20H0z"/><path fill="#fff" d="M13 4h4v4h4v4h-4v4h-4v-4H9V8h4z"/>',
  AE: () => '<path fill="#00732f" d="M0 0h30v7H0z"/><path fill="#fff" d="M0 6.67h30v6.66H0z"/><path d="M0 13.33h30V20H0z"/><path fill="#f00" d="M0 0h7.5v20H0z"/>',
  CZ: () => '<path fill="#fff" d="M0 0h30v10H0z"/><path fill="#d7141a" d="M0 10h30v10H0z"/><path fill="#11457e" d="M0 0l15 10L0 20z"/>',
  VN: () => '<path fill="#da251d" d="M0 0h30v20H0z"/>' + flStar(15, 10.4, 6, "#ff0"),
  CN: () => '<path fill="#de2910" d="M0 0h30v20H0z"/>' + flStar(5, 5, 3, "#ffde00") + [[10, 2], [12, 4], [12, 7], [10, 9]].map((p) => flStar(p[0], p[1], 1, "#ffde00")).join(""),
  TR: () => '<path fill="#e30a17" d="M0 0h30v20H0z"/><circle cx="10.6" cy="10" r="5" fill="#fff"/><circle cx="11.9" cy="10" r="4" fill="#e30a17"/>' + flStar(17, 10, 2.6, "#fff"),
  GB: () => '<path fill="#012169" d="M0 0h30v20H0z"/><path d="M0 0l30 20M30 0L0 20" stroke="#fff" stroke-width="4"/><path d="M0 0l30 20M30 0L0 20" stroke="#c8102e" stroke-width="1.6"/><path d="M15 0v20M0 10h30" stroke="#fff" stroke-width="6.6"/><path d="M15 0v20M0 10h30" stroke="#c8102e" stroke-width="4"/>',
  US: () => '<path fill="#fff" d="M0 0h30v20H0z"/>' + Array.from({ length: 7 }, (_, i) => '<path fill="#b22234" d="M0 ' + (i * 40 / 13).toFixed(2) + "h30v" + (20 / 13).toFixed(2) + 'H0z"/>').join("") + '<path fill="#3c3b6e" d="M0 0h12.5v10.77H0z"/><g fill="#fff">' + Array.from({ length: 20 }, (_, i) => '<circle cx="' + (1.6 + (i % 5) * 2.3).toFixed(1) + '" cy="' + (1.7 + Math.floor(i / 5) * 2.45).toFixed(2) + '" r=".55"/>').join("") + "</g>",
};
function flagArt(c) {
  const st = (l, v) => { const a = l.split(" ").map((x) => x.split("*")), n = a.reduce((s, x) => s + Number(x[1] || 1), 0), W = v ? 30 : 20; let o = 0;
    return a.map((x) => { const w = W * Number(x[1] || 1) / n, r = '<rect fill="#' + x[0] + '" ' + (v ? 'x="' + o.toFixed(2) + '" height="20" width="' + (w + 0.1).toFixed(2) : 'y="' + o.toFixed(2) + '" width="30" height="' + (w + 0.1).toFixed(2)) + '"/>'; o += w; return r; }).join(""); };
  if (FLH[c]) return st(FLH[c], false);
  if (FLV[c]) return st(FLV[c], true);
  if (FLX[c]) { const a = FLX[c].split(" "); return '<path fill="#' + a[0] + '" d="M0 0h30v20H0z"/><path stroke="#' + a[1] + '" stroke-width="' + (a[2] ? 5 : 4) + '" d="M10.5 0v20M0 10h30"/>' + (a[2] ? '<path stroke="#' + a[2] + '" stroke-width="2.5" d="M10.5 0v20M0 10h30"/>' : ""); }
  return FLO[c] ? FLO[c]() : "";
}
function flagCc(cc) {
  const c = String(cc || "").toUpperCase(); if (!/^[A-Z]{2}$/.test(c)) return "";
  const a = flagArt(c);
  return '<span class="flg" title="' + c + '">' + (a ? '<svg viewBox="0 0 30 20" aria-hidden="true">' + a + "</svg>" : String.fromCodePoint(...[...c].map((x) => 0x1f1a5 + x.charCodeAt(0)))) + "</span> ";
}
// Флаг по домену провайдера (mts.ru → Россия), когда страна адреса неизвестна
function flag(org) {
  const t = String(org || "").toLowerCase().split(".").pop();
  if (!/^[a-z]{2}$/.test(t) || ["io", "me", "tv", "co", "cc", "ai", "fm", "ws", "su", "to", "ly", "gg", "eu"].includes(t)) return "";
  return flagCc(t === "uk" ? "gb" : t);
}
const evFlag = (x) => flagCc(x.cc) || flag(x.org);
// Событие одной строкой: у входа — сколько раз, страна, провайдер и чем; IP — в подробностях
const evVia = (v) => (/\((\w+)\)$/.exec(v || "") || [])[1] || v || "";
function evSub(x) {
  if (!x.via) return x.sub || "";
  const n = (x.grp || []).length, pl = n > 1 ? new Set(x.grp.map((y) => (y.cc || "") + "|" + (y.org || y.ip || ""))).size : 1;
  if (pl > 1) return n + " " + plural(n, "раз", "раза", "раз") + " · из разных мест: " + pl;
  return [n > 1 ? n + " " + plural(n, "раз", "раза", "раз") : "", ccName(x), x.org || "", x.cc || x.org ? "" : x.ip, evVia(x.via)].filter(Boolean).join(" · ");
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
function fillRing(p, inf, used) {
  // Без ограничения кольцо не нужно — просто сколько занято
  if (inf) return '<span class="frg frn" title="Без ограничения">' + (used ? fmtB(used) : "пусто") + "</span>";
  const R = 15, C = 2 * Math.PI * R, col = p >= 90 ? "var(--bad)" : p >= 80 ? "var(--warn)" : "var(--acc)";
  return '<span class="frg"><svg viewBox="0 0 36 36"><circle cx="18" cy="18" r="' + R + '" fill="none" stroke="var(--line)" stroke-width="4"/>' +
    '<circle cx="18" cy="18" r="' + R + '" fill="none" stroke="' + col + '" stroke-width="4" stroke-linecap="round" stroke-dasharray="' + ((Math.max(p, 2) / 100) * C).toFixed(1) + " " + C.toFixed(1) + '" transform="rotate(-90 18 18)"/>' +
    '</svg><b style="color:' + col + '">' + p + "%</b></span>";
}
// Сводка над списком ящиков: место, активность, кто не заходил, почти полные
function boxStats(d) {
  const L = d.boxes, now = Date.now() / 1000;
  const act = L.filter((b) => { const s = seenBest(b.seen); return s && now - s[0] < 7 * 86400; }).length;
  const nol = L.filter((b) => !seenBest(b.seen)).length, full = L.filter((b) => b.q > 0 && pct(b.used, b.q) >= 80).length;
  const c = (i, col, l, n, sub, f) => '<div class="card bst' + (f ? " tap" : "") + '"' + (f ? ' data-bf="' + f + '"' : "") + '><span class="tic" style="--c:var(--' + col + ')">' + ic(i) + '</span><div><div class="l">' + l + '</div><div class="n">' + n + '</div><div class="muted">' + sub + "</div></div></div>";
  return '<div class="bsts">' +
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
// Домены приглашения: «@a.ru» и «@b.ru» — человек сам выбирает, в каком нужен ящик
const invDoms = (i) => (i.domains && i.domains.length ? i.domains : [i.domain || i.dom]);
const invDomsH = (i) => invDoms(i).map((x) => "<span class=\"nw\">@" + e(x) + "</span>").join(" / ");
// Форма нового приглашения (вкладка «Пользователи» и «+»): доменов можно отметить несколько; выбор запоминается
function invForm(doms) {
  const was = sget(LS, "jsm_invdoms").split(" ").filter((x) => doms.includes(x)), on = (x) => !was.length || was.includes(x);
  return '<div class="ivf"><div class="lbl">' + (doms.length > 1 ? "Домены на выбор" : "Домен") + '</div><div class="ivds">' +
    doms.map((x) => '<button type="button" class="ivd' + (on(x) ? " on" : "") + '" data-ivd="' + e(x) + '" aria-pressed="' + on(x) + '"' + (doms.length > 1 ? "" : " disabled") + "><i>" + ic("ok") + "</i><span>@" + e(x) + "</span></button>").join("") + "</div>" +
    (doms.length > 1 ? '<div class="muted ivn"></div>' : "") +
    '<div class="form"><div><label>Человек</label><input id="in" type="number" min="1" max="500" value="10"></div><div><label>Дней</label><input id="idy" type="number" min="1" max="90" value="7"></div></div></div>';
}
function invFormBind(root) {
  const B = [...root.querySelectorAll("[data-ivd]")], nt = root.querySelector(".ivn"), sel = () => B.filter((b) => b.classList.contains("on")).map((b) => b.dataset.ivd);
  const upd = () => { if (nt) nt.textContent = sel().length > 1 ? "Человек сам выберет один из отмеченных доменов." : "Ящик создастся только в этом домене. Отметьте ещё один — человек сможет выбрать."; };
  B.forEach((b) => (b.onclick = () => {
    if (b.classList.contains("on") && sel().length < 2) return toast("Нужен хотя бы один домен", true);
    b.setAttribute("aria-pressed", b.classList.toggle("on")); hap("s"); upd(); sset(LS, "jsm_invdoms", sel().join(" "));
  }));
  upd();
  return () => ({ domains: sel(), n: Number(root.querySelector("#in").value), days: Number(root.querySelector("#idy").value) });
}
function invCard(i) {
  const used = i.n ? Math.max(0, i.n - i.left) : null, now = Date.now() / 1000, dl = Math.max(0, Math.ceil((i.exp - now) / 86400));
  const p = i.n ? Math.round((used / i.n) * 100) : 0, ln = i.link || i.web || "";
  return '<div class="card inv">' + (ln ? '<button class="iqr" data-qr="' + e(ln) + '" title="QR-код крупно" aria-label="QR-код"><span class="qrs" data-qrl="' + e(ln) + '">' + ic("qr") + "</span></button>" : '<span class="iqr noq" aria-hidden="true">' + ic("ticket") + "</span>") +
    '<div class="ivb"><div class="ivh"><b>' + invDomsH(i) + '</b><span class="pill' + (dl <= 1 ? " warn" : "") + '">' + (dl ? "ещё " + dl + " " + plural(dl, "день", "дня", "дней") : "последний день") + "</span></div>" +
    (used !== null ? '<div class="bar"><i style="width:' + Math.max(2, p) + '%"></i></div><div class="muted">занято <b>' + used + " из " + i.n + "</b> · до " + fmtD(i.exp) + "</div>"
      : '<div class="bar non"></div><div class="muted">осталось мест: <b>' + i.left + "</b> · до " + fmtD(i.exp) + "</div>") +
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
