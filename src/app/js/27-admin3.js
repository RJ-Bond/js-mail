// ---------- Админка: обложки, живые плитки, плавные графики, календарь бэкапов, оценка защиты
const NUMB = (n) => String(Math.round(n)).replace(/\B(?=(\d{3})+(?!\d))/g, "\u00a0");
const pDays = (n) => n + " " + plural(n, "день", "дня", "дней");

// Плавная линия без «заноса» выше и ниже самих значений (монотонные касательные)
function flowPath(P) {
  const n = P.length; if (n < 2) return n ? "M" + P[0][0] + " " + P[0][1] : "";
  const d = [], m = []; for (let i = 0; i < n - 1; i++) d.push((P[i + 1][1] - P[i][1]) / (P[i + 1][0] - P[i][0]));
  for (let i = 0; i < n; i++) m.push(i === 0 ? d[0] : i === n - 1 ? d[n - 2] : d[i - 1] * d[i] <= 0 ? 0 : (2 * d[i - 1] * d[i]) / (d[i - 1] + d[i]));
  let s = "M" + P[0][0].toFixed(1) + " " + P[0][1].toFixed(1);
  for (let i = 0; i < n - 1; i++) { const h = (P[i + 1][0] - P[i][0]) / 3; s += "C" + (P[i][0] + h).toFixed(1) + " " + (P[i][1] + m[i] * h).toFixed(1) + " " + (P[i + 1][0] - h).toFixed(1) + " " + (P[i + 1][1] - m[i + 1] * h).toFixed(1) + " " + P[i + 1][0].toFixed(1) + " " + P[i + 1][1].toFixed(1); }
  return s;
}
// График во всю ширину: D — точки {d: подпись, ключ: число}, S — ряды [ключ, название, цвет, пунктир?], o.len — сколько точек на всей оси
const FLW = {};
const FLS = [["in", "принято", "var(--in)"], ["out", "отправлено", "var(--out)"], ["spam", "спам", "var(--spam)"]];
function flowChart(id, D, S, o) {
  o = o || {};
  const L = Math.max(2, o.len || D.length), mx = niceMax(Math.max(1, ...D.flatMap((x) => S.map((s) => x[s[0]] || 0)))), X = (i) => (i / (L - 1)) * 1000, Y = (v) => 198 - (v / mx) * 188;
  FLW[id] = { D, S, L, mx };
  const body = S.map((s) => { const P = D.map((x, i) => [i, x[s[0]]]).filter((x) => x[1] !== null && x[1] !== undefined).map((x) => [X(x[0]), Y(x[1])]); if (!P.length) return "";
    const p = flowPath(P); return (s[3] ? "" : '<path d="' + p + "L" + P[P.length - 1][0].toFixed(1) + " 200L" + P[0][0].toFixed(1) + ' 200Z" fill="' + s[2] + '" opacity=".1"/>') + '<path d="' + p + '" fill="none" stroke="' + s[2] + '" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" vector-effect="non-scaling-stroke"' + (s[3] ? ' stroke-dasharray="5 5"' : "") + "/>"; }).reverse().join("");
  const lab = o.lab || D.map((x) => x.d), step = Math.max(1, Math.ceil(L / (wide() ? 8 : 5))), T = [];
  for (let i = 0; i < L; i += step) if (L - 1 - i >= step * 0.6 || i === L - 1) T.push(i);
  if (T[T.length - 1] !== L - 1) T.push(L - 1);
  return '<div class="flw" data-flw="' + id + '"' + (o.h ? ' style="--fh:' + o.h + 'px"' : "") + '><div class="flwy"><span>' + fmtN(mx) + "</span><span>" + fmtN(mx / 2) + '</span><span>0</span></div><div class="flwp" role="img" aria-label="' + e(o.al || "График") + '"><svg viewBox="0 0 1000 200" preserveAspectRatio="none" aria-hidden="true">' +
    [10, 104, 198].map((y) => '<line x1="0" x2="1000" y1="' + y + '" y2="' + y + '" stroke="var(--line)" vector-effect="non-scaling-stroke"/>').join("") + body + "</svg>" +
    '<i class="flwx"></i>' + S.map((s) => '<i class="flwd" style="--c:' + s[2] + '"></i>').join("") + '<div class="flwt"></div></div><div class="flwl">' +
    T.map((i) => '<span style="left:' + (X(i) / 10).toFixed(1) + '%"' + (i === 0 ? ' class="a"' : i === L - 1 ? ' class="z"' : "") + ">" + e(lab[i] !== undefined ? lab[i] : i + 1) + "</span>").join("") + "</div></div>";
}
function bindFlow(root) {
  root.querySelectorAll("[data-flw]").forEach((el) => {
    const { D, S, L, mx } = FLW[el.dataset.flw], p = el.querySelector(".flwp"), x = p.querySelector(".flwx"), ds = p.querySelectorAll(".flwd"), t = p.querySelector(".flwt");
    let last = -1;
    const mv = (ev) => {
      const r = p.getBoundingClientRect(), i = Math.max(0, Math.min(D.length - 1, Math.round(((ev.clientX - r.left) / r.width) * (L - 1)))), l = (i / (L - 1)) * 100;
      if (i !== last) { last = i; if (ev.pointerType !== "mouse") hap("s"); }
      x.style.left = l + "%";
      S.forEach((s, k) => { const v = D[i][s[0]], no = v === null || v === undefined; ds[k].hidden = no; ds[k].style.left = l + "%"; ds[k].style.top = no ? 0 : ((198 - (v / mx) * 188) / 200) * 100 + "%"; });
      t.innerHTML = "<b>" + e(D[i].t || D[i].d) + "</b>" + S.map((s) => { const v = D[i][s[0]]; return v === null || v === undefined ? "" : '<span><i style="background:' + s[2] + '"></i>' + s[1] + " <b>" + NUMB(v) + "</b></span>"; }).join("");
      t.style.left = Math.max(wide() ? 8 : 20, Math.min(wide() ? 92 : 80, l)) + "%"; p.classList.add("on");
    };
    p.onpointermove = p.onpointerdown = mv; p.onpointerleave = () => { p.classList.remove("on"); last = -1; };
  });
}

// ---------- «Обзор»: письма одним графиком — сутки по часам, неделя или месяц
let RANGE = [1, 7, 30].includes(Number(sget(LS, "jsm_range"))) ? Number(sget(LS, "jsm_range")) : 0;
function mailFlow(d) {
  const all = d.mail.days || [], hrs = d.mail.hours;
  if (!RANGE) RANGE = all.reduce((a, x) => a + x.in + x.out + x.spam, 0) < 60 ? 7 : 30;
  const D = RANGE === 1 ? hrs || [] : all.slice(-RANGE), was = RANGE === 7 ? all.slice(-14, -7) : [], sum = (L, k) => L.reduce((a, x) => a + (x[k] || 0), 0);
  const tot = FLS.map((s) => { const n = sum(D, s[0]), w = sum(was, s[0]), df = was.length === 7 ? n - w : 0, good = (df > 0) === (s[0] !== "spam");
    return '<div class="flk" style="--c:' + s[2] + '"><span>' + s[1] + "</span><b>" + NUMB(n) + "</b>" + (df ? '<em class="' + (s[0] === "spam" ? (good ? "g" : "b") : "") + '" title="На прошлой неделе: ' + w + '">' + (df > 0 ? "▲ " : "▼ ") + Math.abs(df) + "</em>" : "") + "</div>"; }).join("");
  return '<div class="chead"><h2>' + ic("mail") + ' Письма</h2><div class="mini">' + [[1, "День"], [7, "Неделя"], [30, "Месяц"]].map((x) => '<button data-r="' + x[0] + '" class="' + (RANGE === x[0] ? "on" : "") + '">' + x[1] + "</button>").join("") + "</div></div>" +
    (D.length ? '<div class="flks">' + tot + "</div>" + flowChart("mail", RANGE === 1 ? D.map((x) => Object.assign({ t: x.d + "–" + x.d.slice(0, 2) + ":59" }, x)) : D, FLS, { al: "Письма " + (RANGE === 1 ? "по часам" : "по дням") })
      : '<div class="flno">' + ic("clock") + "<span>" + (RANGE === 1 ? "Почасовой учёт только начался — график появится, когда придут первые письма." : "Статистика появится через сутки.") + "</span></div>") +
    '<div class="flf"><span>' + ic("shield") + "Атак отбито за месяц: <b>" + NUMB(d.mail.month.ban || 0) + '</b></span><button type="button" class="lnkb" data-goto="r_stats">Вся статистика' + ic("chev") + "</button></div>";
}
function bindMail(el, d) {
  if (!el) return;
  const draw = () => { el.innerHTML = mailFlow(d); bindFlow(el);
    el.querySelectorAll("[data-r]").forEach((b) => (b.onclick = () => { RANGE = Number(b.dataset.r); sset(LS, "jsm_range", String(RANGE)); hap("s"); draw(); }));
    el.querySelector("[data-goto]").onclick = () => go("r_stats"); };
  draw();
}

// Обложка «Обзора»: одно число, одна фраза и главное действие; цвет — по состоянию
function dashCover(d, H, x) {
  const C = 2 * Math.PI * 52, low = H.R.filter((y) => y.f !== null && y.f < 1).sort((a, b) => b.w * (1 - b.f) - a.w * (1 - a.f));
  const lv = H.stop || H.p < 60 ? "bad" : x.an || H.p < 90 ? "warn" : "ok";
  const sub = x.none ? x.none : low.length ? "Снижают оценку: " + low.slice(0, 3).map((y) => y.t.toLowerCase().replace("ssl", "SSL")).join(", ") + (low.length > 3 ? " и ещё " + (low.length - 3) : "") : "Службы работают, замечаний нет";
  return '<div class="card dcv l-' + lv + '" id="hpcard" data-dk="hp">' + (festNY() ? '<i class="grl" aria-hidden="true"></i>' : "") +
    '<svg class="dcvw" viewBox="0 0 600 200" preserveAspectRatio="none" aria-hidden="true"><path d="M0 200C120 110 220 190 340 130S520 60 600 110V200H0z"/><path d="M0 200C140 130 260 200 380 160S540 120 600 150V200H0z"/></svg>' +
    '<button type="button" class="hpr dcvr" id="hpwhy" title="Из чего складывается"><svg viewBox="0 0 120 120" aria-hidden="true"><circle cx="60" cy="60" r="52"/><circle class="rg" cx="60" cy="60" r="52" stroke-dasharray="0 ' + C.toFixed(1) + '" data-da="' + ((C * H.p) / 100).toFixed(1) + " " + C.toFixed(1) + '" transform="rotate(-90 60 60)"/></svg><span><b><span data-n="' + H.p + '">' + H.p + "</span><small>%</small></b></span></button>" +
    '<div class="dcvt"><div class="greet"><span class="gtx">Работает ' + e(d.uptime) + (x.ts ? " · проверка " + ago(x.ts) : "") + '</span><i id="dwait" class="dwait" title="Обновляю данные"' + (x.wait ? "" : " hidden") + ">" + ic("refresh") + '</i></div><b class="dcvn">' + x.t + '</b><div class="dcvs">' + e(sub) + "</div>" +
    '<div class="dcvb"><button type="button" class="dcvf" id="stp">' + ic(x.an ? "zap" : "refresh") + (x.an ? "Исправить" : "Проверить сейчас") + '</button><button type="button" class="dcvq" id="hpq">Из чего складывается</button></div></div>' + passport(d) + "</div>";
}
// Живые плитки: спокойные — бледные, проблемные — яркие; линии — за сутки (диск — за месяц).
// lvCalc считает их, liveTiles рисует: одну-две проблемные «Обзор» забирает строкой в «Что исправить»
function lvCalc(d, H, cov) {
  const sy = d.sys, hs = (sy && sy.hist) || [], hl = hs.map((x) => hhmm(new Date(x[0] * 1000))), by = {}; H.R.forEach((x) => (by[x.k] = x));
  const dp = pct(d.disk.used, d.disk.total), mp = pct(d.mem.used, d.mem.total), st = (k) => (by[k] ? hpC(by[k]) : "ok"), dh = (d.diskh || []).slice(-30);
  const T = (o) => o;
  // Неделя служб: худшая доля часов в работе за каждый день
  const wk = Array.from({ length: 7 }, (_, i) => { const v = d.services.map((x) => (x.wk || [])[i]).filter((y) => y !== null && y !== undefined); return v.length ? Math.min(...v) : null; });
  const un = (d.upd || []).length + (d.newv ? 1 : 0), os = d.os || {}, okS = d.services.filter((x) => x.ok).length, L = [];
  if (sy) L.push(T({ c: st("cpu"), at: ' data-to="syscard" data-tr="cpu"', i: "cpu", l: "Процессор", n: sy.cpu, s: "%", sub: sy.cores + " " + plural(sy.cores, "ядро", "ядра", "ядер"), x: hs.length > 2 ? spark(hs.map((x) => x[1]), "var(--tc)", false, hl, "%") : "" }));
  L.push(T({ c: mp >= 80 && st("mem") === "ok" ? "warn" : st("mem"), at: ' data-to="syscard" data-tr="mem"', i: "gauge", l: "Память", n: mp, s: "%", sub: fmtB(d.mem.used) + " из " + fmtB(d.mem.total), x: hs.length > 2 ? spark(hs.map((x) => x[2]), "var(--tc)", false, hl, "%") : lvBar(mp) }));
  L.push(T({ c: st("disk"), at: ' data-to="diskcard" data-tr="disk"', i: "disk", l: "Диск", n: dp, s: "%", sub: d.disk.days ? "хватит на ~" + pDays(d.disk.days) : "свободно " + fmtB(Math.max(0, d.disk.total - d.disk.used)),
    x: dh.length > 2 ? spark(dh.map((x) => pct(x[1], d.disk.total)), "var(--tc)", false, dh.map((x) => fmtD(x[0]).slice(0, 5)), "%") : lvBar(dp) }));
  L.push(T({ k: "ssl", c: st("ssl"), at: ' data-goto="c_ssl"', i: "lock", l: "SSL", n: d.ssl === null || d.ssl === undefined ? "—" : d.ssl, s: d.ssl === null || d.ssl === undefined ? "" : "\u00a0" + plural(d.ssl, "день", "дня", "дней"), sub: d.ssl === null || d.ssl === undefined ? "нет данных" : "продлится сам", x: d.ssl ? lvBar((d.ssl / 90) * 100) : "" }));
  L.push(T({ k: "bkp", c: st("bkp"), at: ' data-goto="c_backup"', i: "cloud", l: "Бэкап", n: !d.backup.conf ? "Нет" : d.backup.last ? ago(d.backup.last).replace(" назад", "") : "Ждём", sub: !d.backup.conf ? "не настроен" : d.backup.last ? "назад" + (d.backup.time ? ", дальше в " + e(d.backup.time) : "") : "ещё не было" }));
  L.push(T({ k: "svc", c: st("svc"), at: ' data-to="svccard"', i: "pkg", l: "Службы", n: H.stop ? "Стоит " + H.stop : okS + " из " + d.services.length, sub: H.stop ? "нужно запустить" : "все работают", x: '<div class="svw" title="Работа по дням за неделю">' + wk.map((v) => '<i class="' + (v === null ? "" : v >= 0.99 ? "ok" : v >= 0.9 ? "warn" : "bad") + '"></i>').join("") + "</div>" }));
  L.push(T({ k: "queue", c: d.queue > 20 ? "bad" : d.queue ? "warn" : "ok", at: ' data-goto="c_mail"', i: "clock", l: "Очередь", n: d.queue, sub: d.queue ? plural(d.queue, "письмо ждёт", "письма ждут", "писем ждут") + " отправки" : "все письма ушли" }));
  L.push(T({ k: "upd", c: os.reboot || os.sec ? "warn" : un ? "info" : "ok", at: ' data-upd="1"', i: "up", l: "Обновления", n: un + (os.n > 0 ? 1 : 0) || "Свежее", sub: os.reboot ? "нужна перезагрузка" : un || os.n > 0 ? "можно поставить" : "ставить нечего" }));
  const hot = (o) => o.c === "bad" || o.c === "warn", V = L.filter((o) => !(hot(o) && cov && cov.has(o.k))), P = V.filter((o) => o.c === "bad").concat(V.filter((o) => o.c === "warn")), G = V.filter((o) => !hot(o));
  return { P, G, cut: V.length < L.length };
}
const lvBar = (p) => '<div class="lvb"><i style="width:' + Math.max(2, Math.min(100, p)) + '%"></i></div>';
// Плитка строкой для «Что исправить»: [заголовок, пояснение]
const lvRow = (o) => [o.k === "queue" ? "В очереди " + o.n + " " + plural(o.n, "письмо", "письма", "писем") : o.l + ": " + o.n + (o.s || ""), o.k === "queue" ? "Сервер отправит их сам, как только получатель ответит." : o.sub || ""];
function liveTiles(C) {
  const P = C.P, G = C.G;
  // Проблемные — крупными плитками и первыми; исправные — ячейками одной строки
  const big = (o) => '<div class="card tile lvt c-' + o.c + '"' + o.at + ' role="button" tabindex="0"><div class="lvh">' + ic(o.i) + "<span>" + o.l + '</span></div><div class="n"' + (typeof o.n === "number" ? ' data-n="' + o.n + '" data-s="' + (o.s || "") + '"' : "") + ">" + o.n + (o.s || "") + '</div><div class="lvs">' + (o.sub || "") + "</div>" + (o.x || '<div class="lve"></div>') + "</div>";
  const cell = (o) => '<div class="okc c-' + o.c + '"' + o.at + ' role="button" tabindex="0" title="' + e(o.sub || "") + '"><span>' + ic(o.i) + o.l + "</span><b>" + o.n + (o.s || "") + "</b>" + (o.x || '<div class="lve"></div>') + "</div>";
  return '<div class="lvw" data-dk="tiles">' + (P.length ? '<div class="lvts">' + P.map(big).join("") + "</div>" : "") +
    (G.length ? '<div class="card oks"><div class="okh">' + ic("check") + (C.cut || P.length ? "Остальное в порядке" : "Всё в порядке") + '</div><div class="okg">' + G.map(cell).join("") + "</div></div>" : "") + "</div>";
}

// ---------- События: одинаковые подряд — одной строкой
function evGroup(list) {
  const out = [], day = (t) => new Date(t * 1000).toDateString();
  for (const x of list || []) {
    if (x.sub) x.sub = x.sub.replace(/ · ×1$/, "");
    const ban = x.icon === "🛡" && /^Заблокирован IP/.test(x.title), key = ban ? "ban" : x.icon + "|" + x.title, p = x.icon === "🔐" ? out.find((y) => y.key === key && !y.nw && day(y.ts) === day(x.ts)) : out[out.length - 1];
    if (p && p.key === key && !x.nw && !p.nw && day(p.ts) === day(x.ts)) p.grp.push(x); else out.push(Object.assign({}, x, { key: key, ek: x.ts + "|" + x.title, grp: [x] }));
  }
  return out.map((g) => { const n = g.grp.length; if (n < 2) return g;
    if (g.key === "ban") { g.title = "Заблокировано " + n + " IP"; g.sub = g.grp.map((x) => x.ip || "").filter(Boolean).slice(0, 3).join(", ") + (n > 3 ? " и ещё " + (n - 3) : ""); g.ip = ""; g.org = ""; g.cc = ""; if (g.grp.some((x) => x.kind === "bad")) g.kind = "bad"; }
    else g.sub = n + " " + plural(n, "раз", "раза", "раз") + (g.sub ? " · " + g.sub : "");
    return g; });
}

// ---------- Обложки разделов настроек: свой рисунок и цвет, состояние крупно, главное действие
ILL.globe = '<g class="ilf"><circle cx="80" cy="50" r="30" fill="var(--card)" stroke="url(#ilg)" stroke-width="3"/><path d="M50 50h60M80 20c-20 18-20 42 0 60M80 20c20 18 20 42 0 60M55 34c14 8 36 8 50 0M55 66c14-8 36-8 50 0" fill="none" stroke="url(#ilg)" stroke-width="2.4" stroke-linecap="round"/></g>';
ILL.up = '<g class="ilf"><path d="M50 40l30-14 30 14v30L80 84 50 70z" fill="var(--card)" stroke="url(#ilg)" stroke-width="3" stroke-linejoin="round"/><path d="M50 40l30 13 30-13M80 53v31" fill="none" stroke="var(--line)" stroke-width="3"/></g><path d="M80 44V12m-9 9 9-9 9 9" fill="none" stroke="url(#ilg)" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"/>';
ILL.server = '<g class="ilf">' + [20, 42, 64].map((y) => '<rect x="48" y="' + y + '" width="64" height="18" rx="6" fill="var(--card)" stroke="url(#ilg)" stroke-width="3"/><circle cx="59" cy="' + (y + 9) + '" r="2.6" fill="url(#ilg)"/><path d="M70 ' + (y + 9) + 'h30" stroke="var(--line)" stroke-width="3" stroke-linecap="round"/>').join("") + "</g>";
// Цвет и рисунок раздела; действие — [подпись, значок, что сделать]
const CVR = { c_mail: ["#2563eb", "#60a5fa", "mail"], c_guard: ["#0f766e", "#2dd4bf", "shield"], c_dns: ["#7c3aed", "#a78bfa", "globe"], c_backup: ["#0369a1", "#38bdf8", "cloud"], c_upd: ["#c2410c", "#fb923c", "up"], c_brand: ["#7e22ce", "#c084fc", "server"], c_access: ["#be185d", "#f472b6", "user"], c_server: ["#475569", "#94a3b8", "server"] };
const cvClr = (k) => { const c = CVR[k] || CVR.c_server; return "--sl:" + c[0] + ";--sd:" + c[1]; };
const cfgLvl = { ok: ["check", "в порядке"], warn: ["clock", "внимание"], bad: ["ban", "нужно исправить"], acc: ["check", "в порядке"], mute: ["clock", "нет данных"] };
function cfgAct(k, d) {
  const J = (l, i, j) => [l, i, () => runJob(j).catch(fail)], tap = (s) => () => { const b = $("#main " + s); if (b) b.click(); };
  switch (k) {
    case "c_mail": return J("Тест доставки", "send", "testsend");
    case "c_guard": return ["Заблокировать IP", "ban", tap("#ipb")];
    case "c_dns": return ["Проверить записи", "refresh", () => { const b = $("#main .ddr.low") || $("#main .ddr:not(.done)") || $("#main .ddr"), x = b ? b.closest("[data-dom]") : $("#main [data-dom]"); if (x) domDnsPage(x.dataset.dom); }];
    case "c_backup": return d.backup.conf ? null : ["Как настроить", "chev", () => jump($("#bkc"))];
    case "c_upd": return d.newv ? J("Обновить JS Mail", "up", "selfupdate") : (d.upd || []).length ? J("Обновить контейнеры", "up", "update") : null;
    case "c_access": return ["К пользователям", "user", () => go("people")];
    case "c_server": {
      const dn = ((d.sys && d.sys.cont && d.sys.cont.down) || []).filter((x) => x.own);
      return dn.length ? ["Запустить" + (dn.length > 1 ? " " + CNS(dn[0].n) : ""), "refresh", () => contStart(dn[0].n, $("#cva"), async () => { DASHD = null; if (TAB === k) await go(k); })] : J("Проверить сервер", "refresh", "health");
    }
  }
  return null;
}
// Главное о разделе — первой фразой: сама проблема, а не «работает 41 день»; всё остальное — подписью
function cfgTitle(k, d, t) {
  const ps = t.split(" · "), up = (re) => { const i = ps.findIndex((x) => re.test(x)); if (i > 0) ps.unshift(ps.splice(i, 1)[0].replace(/^./, (x) => x.toUpperCase())); };
  if (k === "c_upd" && d) { const n = (d.upd || []).length + (d.newv ? 1 : 0) + ((d.os || {}).n > 0 ? 1 : 0); if (n || !(d.os || {}).reboot) ps.unshift(n ? "Доступны обновления: " + n : "Всё обновлено"); else up(/^нужна перезагрузка/); }
  // Есть проблема с доставкой — она и есть заголовок, а не «Очередь пуста» под красной меткой
  if (k === "c_mail" && cfgSec("mail").length) {
    const x = e(cfgSec("mail")[0].text).split(" · "), m = x.join(" · "), q = ps.join(" · ").replace(" · " + m, "").replace(" — все письма ушли", "").split(" · ");
    const c = m.search(/: | — /); ps.splice(0, ps.length, c > 0 ? m.slice(0, c) : m, ...(c > 0 && !/^ — js-mail/.test(m.slice(c)) ? [m.slice(c).replace(/^(: | — )/, "")] : []), ...q);
    return ps;
  }
  if (k === "c_server") { if (d && d.disk && pct(d.disk.used, d.disk.total) >= 80) up(/^диск /); up(/остановлен/); }
  if (k === "c_server" && d && d.sys) for (let j = ps.length - 1; j > 0; j--) if (/^(Работает|диск|память) /.test(ps[j])) ps.splice(j, 1);
  const i = ps[0].indexOf(" — "); if (i > 0) { const s = ps[0].slice(i + 3); ps.splice(0, 1, ps[0].slice(0, i), s.replace(/^./, (x) => x.toUpperCase())); }
  return ps;
}
function cfgCover(k, d) {
  let [c, t] = cfgInfo(k, d); if (!t) { c = "mute"; t = "Состояние неизвестно"; }
  const p = cfgTitle(k, d, t), a = d && cfgAct(k, d), L = cfgLvl[c] || cfgLvl.mute;
  return '<div class="card cfgh cvr ' + c + '" style="' + cvClr(k) + '"><div class="cvt"><span class="cvpl">' + ic(L[0]) + "<span>" + L[1] + '</span></span><b class="cvn">' + p[0] + '</b><div class="cvs">' + p.slice(1).join(" · ") + "</div>" +
    (a ? '<button type="button" class="cva" id="cva">' + ic(a[1]) + a[0] + "</button>" : "") + '</div><div class="cvi">' + illo((CVR[k] || CVR.c_server)[2]) + "</div></div>";
}
function cvrSet(hd, c, title, sub) {
  if (!hd) return;
  for (const x of ["ok", "warn", "bad", "acc", "mute"]) hd.classList.toggle(x, x === c);
  hd.querySelector(".cvpl").innerHTML = ic(cfgLvl[c][0]) + "<span>" + cfgLvl[c][1] + "</span>"; hd.querySelector(".cvn").textContent = title; hd.querySelector(".cvs").textContent = sub || "";
}
// Плитка раздела на главной «Настроек»
function cfgTile(k, i, name, info, sub, d) {
  const [t, s, n, cls] = info, L = cfgLvl[t], hot = t === "bad" || t === "warn";
  return '<button type="button" class="cftl ' + (hot ? t : "") + '" data-cg="' + k + '" style="' + cvClr(k) + '"><span class="cfth"><span class="cfti">' + ic(i) + "</span>" + (n ? '<i class="badge cfgn' + (cls ? " " + cls : "") + '">' + n + "</i>" : L && s ? '<i class="cftd ' + t + '" title="' + L[1] + '"></i>' : "") + "</span><b>" + name + "</b><small>" + (hot && s ? cfgTitle(k, d, s)[0] : sub) + "</small></button>";
}

// ---------- «Бэкапы»: календарь копий, последняя и следующая; не настроены — три шага
function bkpCard(el, d, sp) {
  const b = d.backup;
  if (!b.conf) {
    const cmd = "sudo js-mail backup-setup";
    el.innerHTML = bkPath(b) + '<div class="card bks3"><h2>' + ic("cloud") + ' Настроить за три шага</h2><p class="muted">Копия почты каждую ночь уходит в хранилище вне этого сервера, зашифрованная. Сломается сервер — письма останутся.</p><div class="steps">' +
      [["Заведите хранилище S3", "Подойдёт любое: Yandex Object Storage, Selectel, VK Cloud, Backblaze. Создайте в нём бакет — это папка для копий. Доступ — закрытый."],
        ["Получите ключ доступа", "В кабинете хранилища создайте ключ с правом чтения, записи и удаления. Понадобятся Access Key и Secret Key."],
        ["Запустите настройку на сервере", 'Мастер спросит адрес хранилища, бакет и ключ, а затем сам проверит доступ:<div class="bkcm"><code>' + cmd + '</code><button type="button" class="sec ib" id="bkcp" title="Скопировать команду" aria-label="Скопировать команду">' + ic("copy") + "</button></div>В конце он покажет ключ шифрования. Сохраните его не на этом сервере: без него копии не открыть."]]
        .map((x, i) => '<div class="step"><span class="sn">' + (i + 1) + '</span><div class="sc"><b>' + x[0] + '</b><div class="muted">' + x[1] + "</div></div></div>").join("") + "</div></div>";
    el.querySelector("#bkcp").onclick = () => copyText(cmd, "Команда скопирована");
    return;
  }
  const draw = (L) => {
    if (!el.isConnected) return;
    const now = new Date(), t0 = new Date(now.getFullYear(), now.getMonth(), now.getDate()), dw = (t0.getDay() + 6) % 7, s0 = new Date(t0); s0.setDate(s0.getDate() - dw - 28);
    const key = (x) => x.toDateString(), by = {}; (L || []).slice().reverse().forEach((x) => (by[key(new Date(x.ts * 1000))] = x));
    const first = L && L.length ? L[L.length - 1].ts * 1000 : Infinity, [hh, mi] = String(b.time || "").split(":").map(Number), hasT = Number.isFinite(hh) && Number.isFinite(mi);
    const nx = new Date(t0); if (hasT) { nx.setHours(hh, mi); if (nx <= now) nx.setDate(nx.getDate() + 1); }
    let c = "";
    for (let i = 0; i < 35; i++) {
      const x = new Date(s0); x.setDate(s0.getDate() + i);
      const s = by[key(x)], fut = x > t0, isN = hasT && key(x) === key(nx), gone = !s && !fut && L && x.getTime() > first && key(x) !== key(now);
      const tt = fmtD(x / 1000).slice(0, 5) + ": " + (s ? "копия в " + hhmm(new Date(s.ts * 1000)) + (s.size ? ", " + fmtB(s.size) : "") : isN ? "следующая копия в " + b.time : gone ? "копии нет" : fut ? "ещё впереди" : "нет данных");
      c += "<" + (s ? 'button type="button" data-bks="' + e(s.id) + '"' : "div") + ' class="bkd' + (s ? " has" : "") + (gone ? " gone" : "") + (fut ? " fut" : "") + (isN ? " nxt" : "") + (key(x) === key(t0) ? " now" : "") + '" title="' + e(tt) + '" aria-label="' + e(tt) + '"><b>' + x.getDate() + "</b>" + (s ? "<small>" + (s.size ? fmtB(s.size) : hhmm(new Date(s.ts * 1000))) + "</small>" : isN ? "<small>" + e(b.time) + "</small>" : "<small></small>") + "</" + (s ? "button" : "div") + ">";
    }
    const l0 = L && L[0], row = (i, k, v, sub) => '<div class="bkr1"><span class="tic">' + ic(i) + '</span><div><small>' + k + "</small><b>" + v + "</b>" + (sub ? '<div class="muted">' + sub + "</div>" : "") + "</div></div>", kp = b.keep || [];
    const old = b.last && Date.now() / 1000 - b.last > 1.5 * 86400;
    el.innerHTML = bkPath(b) + '<div class="card bkw"><div class="bkcal"><div class="chead"><h2>' + ic("cal") + " Копии по дням</h2></div>" + '<div class="bkg">' + ["пн", "вт", "ср", "чт", "пт", "сб", "вс"].map((x) => "<i>" + x + "</i>").join("") + c + '</div><div class="muted bkh">' + (L ? (L.length ? "Нажмите на день с копией, чтобы вернуть из неё письма." : "Копий в хранилище пока нет.") : "Список копий не загрузился.") + "</div></div>" +
      '<div class="bkinf">' + row("check", "Последняя копия", b.last ? ago(b.last) : "ещё не было", (old ? '<span style="color:var(--warn)">давно — запустите бэкап</span>' : l0 && l0.size ? fmtB(l0.size) + (l0.add !== null && l0.add !== undefined ? ", новых данных " + fmtB(l0.add) : "") : "")) +
      (hasT ? row("clock", "Следующая копия", (key(nx) === key(now) ? "сегодня" : "завтра") + " в " + e(b.time), "каждый день; почта прервётся примерно на минуту") : "") +
      (b.place ? row("cloud", "Где лежат", '<span class="bkpl">' + e(b.place) + "</span>", "зашифрованы, открываются только вашим ключом") : "") +
      (kp.length === 3 ? row("list", "Сколько хранятся", "до " + (kp[0] + kp[1] + kp[2]) + " " + plural(kp[0] + kp[1] + kp[2], "копии", "копий", "копий"), "ежедневных " + kp[0] + ", еженедельных " + kp[1] + ", ежемесячных " + kp[2]) : "") +
      (b.chk && b.chk.ts ? row(b.chk.ok ? "shield" : "ban", "Проверка копий", b.chk.ok ? "читаются" : '<span style="color:var(--bad)">есть ошибки</span>', ago(b.chk.ts)) : "") +
      '<div class="btns bkb"><button type="button" id="bknow">' + ic("cloud") + 'Бэкап сейчас</button><button type="button" class="sec" id="bkchk">' + ic("search") + "Проверить</button></div></div></div>";
    el.querySelector("#bknow").onclick = () => runJob("backup").catch(fail);
    el.querySelector("#bkchk").onclick = (ev) => { const x = ev.currentTarget; x.disabled = true; hap("s"); call("adm_bot", { p: "job:bcheck" }).then((r) => toast(r.note || "Проверяю копии — итог придёт в MAX"), fail).finally(() => (x.disabled = false)); };
    el.querySelectorAll("[data-bks]").forEach((x) => (x.onclick = () => {
      el.querySelectorAll(".bkd.sel").forEach((y) => y.classList.remove("sel")); x.classList.add("sel");
      const s = $("#rss"); if (!s) return hap("s"); s.value = x.dataset.bks; s.dispatchEvent(new Event("change")); jump($("#rsc"));
    }));
  };
  el.innerHTML = SK.card(6);
  sp.then((r) => draw(r.list || []), () => draw(null));
}

// ---------- «Защита»: оценка, атаки за неделю, страны
function guardCard(el, d, P) {
  el.innerHTML = '<div class="card gsc">' + SK.card(5) + "</div>";
  const no = () => null;
  Promise.all([P.net.catch(no), P.av.catch(no), P.ips.catch(no), P.sec.catch(no)]).then(([net, av, ips, sr]) => {
    if (!el.isConnected) return;
    const X = (ok, st, g, a, b, go) => C.push({ k: "x", g, st: ok ? "ok" : st, t: ok ? a : b, d: "", go: go || "" }), f2 = d.services.find((x) => x.n === "Fail2ban"), bad = net && net.rbl ? net.rbl.filter((x) => x.st === "bad").length : 0, os = d.os, C = [];
    if (f2) X(f2.ok, "bad", "srv", "Подбор паролей блокируется", "Fail2ban остановлен — пароли можно подбирать", "c_server");
    if (net && net.rbl && net.rbl.some((x) => x.st === "ok" || x.st === "bad")) X(!bad, "bad", "mail", "Сервер не в спам-листах", "Сервер или домен в спам-листе: " + bad, "c_guard");
    if (d.ssl !== null && d.ssl !== undefined) X(d.ssl >= 7, "bad", "srv", "Соединение зашифровано", "Сертификат SSL почти истёк", "c_ssl");
    // Антивирусу нужна память: на маленьком сервере его отсутствие — не упрёк
    if (av && (av.on || av.total >= av.needTotal)) X(!!av.on, "warn", "mail", "Вложения проверяет антивирус", "Антивирус выключен", "c_guard");
    if (os && !(sr && sr.items.some((x) => x.k === "osupd"))) X(!os.sec, "warn", "bak", "Обновления безопасности стоят", "Ждут обновления безопасности: " + os.sec, "c_upd");
    if (d.sec) X(d.sec.fail <= 50, "warn", "acc", "Неудачных входов немного", "Много неудачных входов за сутки: " + d.sec.fail, "logins");
    // Одна оценка на всё: пункты «Проверки безопасности» и то, что видно только здесь
    const A = (sr ? sr.items : []).concat(C), N = A.filter((x) => x.st !== "ok").sort((a, b) => (a.st === "bad" ? 0 : 1) - (b.st === "bad" ? 0 : 1)), nb = N.filter((x) => x.st === "bad").length, p = secP(A), lv = nb ? "bad" : N.length ? "warn" : "ok";
    const W7 = (d.sec && d.sec.days) || [], mx = Math.max(1, ...W7.map((x) => x.n)), sum = W7.reduce((a, x) => a + x.n, 0);
    el.innerHTML = '<div class="card gsc"><div class="gss c-' + lv + '"><svg viewBox="0 0 120 136" aria-hidden="true"><defs><clipPath id="gsk"><path d="M60 6l48 18v38c0 34-20 56-48 68C32 118 12 96 12 62V24z"/></clipPath></defs><g clip-path="url(#gsk)"><rect width="120" height="136" class="gsb"/><rect width="120" height="136" class="gsf" style="--y:' + (130 - (124 * p) / 100).toFixed(1) + 'px"/></g><path d="M60 6l48 18v38c0 34-20 56-48 68C32 118 12 96 12 62V24z" class="gso"/></svg><b><span data-n="' + p + '">' + p + "</span><small>%</small></b></div>" +
      '<div class="gsl"><h2>' + (N.length ? "Исправить: " + N.length : "Защита в порядке") + "</h2>" + N.slice(0, 4).map((x) => '<div class="gsit ' + x.st + '">' + ic(x.st === "bad" ? "x" : "clock") + "<span>" + e(x.t) + "</span></div>").join("") + '<div class="gsit ok">' + ic("check") + "<span>В порядке: " + (A.length - N.length) + "</span></div>" +
      (sr ? '<button type="button" class="sec sfbn2" id="gsall">' + ic("shield") + (N.length ? "Посмотреть и исправить" : "Все проверки") + "</button>" : "") + "</div>" +
      '<div class="gsw"><div class="gsh"><b>Атаки за неделю</b><span>' + (W7.length ? "отбито " + sum : "") + "</span></div>" + (W7.length ? '<div class="gsg">' + W7.map((x) => '<div title="' + e(x.d) + ": " + x.n + '"><em>' + (x.n || "") + '</em><i style="height:' + (x.n ? Math.max(6, (x.n / mx) * 100) : 0) + '%"></i><small>' + e(x.d.slice(0, 2)) + "</small></div>").join("") + "</div>" : '<div class="muted">График появится через несколько минут.</div>') + "</div>" +
      atkFrom(ips) + "</div>";
    if (sr) el.querySelector("#gsall").onclick = () => { hap("s"); secPage(sr, C); };
    countUp(el);
  });
}

// ---------- «Домены и DNS»: карточка на домен со значками записей
const DMB = [["MX", (x) => x.t === "MX"], ["SPF", (x) => /^v=spf1/i.test(x.v || "")], ["DKIM", (x) => /_domainkey/.test(x.full || x.n || "")], ["DMARC", (x) => /^_dmarc/.test(x.n || "")], ["PTR", (x) => x.t === "PTR"]];
const DMBT = { MX: "куда приходит почта", SPF: "кто может отправлять от имени домена", DKIM: "подпись писем", DMARC: "что делать с подделками", PTR: "обратная запись IP", SSL: "сертификат почтового сервера" };
const dmBadge = (n, s, t) => '<span class="dmb ' + s + '" data-dmb="' + n + '" title="' + n + " — " + DMBT[n] + (t ? ": " + t : "") + '">' + (s === "wait" ? "<i></i>" : ic(s === "ok" ? "check" : s === "diff" ? "pen" : "x")) + n + "</span>";
// То же самое словами: доходят ли письма, верят ли им, защищено ли соединение; rows — null, пока DNS проверяется
function dmPlain(rows, ssl) {
  const st = (k) => { const f = DMB.find((x) => x[0] === k)[1], R = rows.filter(f); return !R.length || R.every((x) => x.st === "ok"); };
  const ln = (c, t, s) => '<div class="dml ' + c + '">' + (c === "wait" ? "<i></i>" : ic(c === "ok" ? "check" : c === "bad" ? "x" : "clock")) + "<span><b>" + t + "</b>" + (s ? "<small>" + s + "</small>" : "") + "</span></div>";
  const no = rows ? ["SPF", "DKIM", "DMARC", "PTR"].filter((k) => !st(k)) : [];
  return (!rows ? ln("wait", "Проверяю, доходят ли письма…", "") + ln("wait", "Проверяю, доверяют ли письмам…", "")
    : (st("MX") ? ln("ok", "Письма приходят", "") : ln("bad", "Письма могут не приходить", "запись MX не та или её нет")) +
      (no.length ? ln("warn", "Письма могут попадать в спам", "не готово: " + no.join(", ")) : ln("ok", "Письмам с домена доверяют", ""))) +
    (ssl === null || ssl === undefined ? "" : ssl >= 7 ? ln("ok", "Соединение защищено", "") : ln("bad", "Сертификат заканчивается", "осталось " + ssl + " дн."));
}
function domBadges(li, rows) {
  const w = li.querySelector(".dmbs"); if (!w) return;
  const ssl = w.querySelector("[data-dmb=SSL]"), sh = ssl ? ssl.outerHTML : "";
  w.innerHTML = DMB.map(([n, f]) => { const R = rows.filter(f); if (!R.length) return ""; const s = R.every((x) => x.st === "ok") ? "ok" : R.some((x) => x.st === "diff") ? "diff" : "miss"; return dmBadge(n, s, s === "ok" ? "в порядке" : s === "diff" ? "отличается" : "не найдена"); }).join("") + sh;
}

// ---------- «Ящики»: кто сколько занимает и вид карточками
function boxUsage(d) {
  const L = d.boxes.filter((b) => b.used > 0).sort((a, b) => b.used - a.used), sum = L.reduce((a, b) => a + b.used, 0), dk = d.disk || {}; if (!sum) return "";
  const top = L.slice(0, 5).map((b) => [b.a, b.used]), rest = L.slice(5).reduce((a, b) => a + b.used, 0); if (rest) top.push(["остальные", rest]);
  return '<div class="card bxu"><div class="chead"><h2>' + ic("disk") + " Кто сколько занимает</h2><span class=\"muted\">всего <b>" + fmtB(sum) + "</b>" + (dk.total ? " · на диске свободно " + fmtB(Math.max(0, dk.total - dk.used)) : "") + '</span><button type="button" class="lnkb bxut" id="bxut" aria-expanded="false">Подробнее' + ic("chev") + '</button></div><div class="bxub">' + top.map((x, i) => '<i style="flex:' + Math.max(0.012, x[1] / sum) + ";--k:" + (100 - i * 15) + '%" title="' + e(x[0]) + ": " + fmtB(x[1]) + '"></i>').join("") + '</div><div class="bxul">' +
    top.map((x, i) => "<" + (x[0].includes("@") ? 'button type="button" data-a="' + e(x[0]) + '"' : "span") + ' style="--k:' + (100 - i * 15) + '%"><i></i><span>' + e(x[0]) + "</span><b>" + fmtB(x[1]) + "</b></" + (x[0].includes("@") ? "button" : "span") + ">").join("") + "</div></div>";
}
function boxCards(list) {
  const R = 33, C = 2 * Math.PI * R;
  return '<div class="bxks">' + list.map((b) => {
    const p = pct(b.used, b.q), inf = !(b.q > 0);
    return '<div class="bxk" data-a="' + e(b.a) + '" data-f="' + boxFlags(b) + '" role="button" tabindex="0"><span class="bxr c-' + (p >= 90 ? "bad" : p >= 80 ? "warn" : "ok") + '"><svg viewBox="0 0 72 72" aria-hidden="true"><circle cx="36" cy="36" r="' + R + '"/>' + (inf ? "" : '<circle class="rg" cx="36" cy="36" r="' + R + '" stroke-dasharray="0 ' + C.toFixed(1) + '" data-da="' + ((Math.max(2, p) / 100) * C).toFixed(1) + " " + C.toFixed(1) + '" transform="rotate(-90 36 36)"/>') + "</svg>" + avatar(b.name, b.a, b.ph) + "</span>" +
      '<b class="bxa">' + e(b.a) + "</b>" + (b.name ? '<div class="bxn">' + e(b.name) + "</div>" : "") + '<div class="bxch">' + (b.send ? "" : '<b class="bxns">не отправляет</b>') + "</div>" +
      '<div class="bxm"><b>' + fmtB(b.used) + "</b>" + (inf ? " · без ограничения" : " из " + fmtB(b.q)) + '</div><div class="bxs">' + seenLine(b.seen) + "</div>" +
      '<div class="bxq"><button type="button" class="sec ib" data-kp="' + e(b.a) + '" title="Новый пароль" aria-label="Новый пароль">' + ic("key") + '</button><button type="button" class="sec ib" data-kq="' + e(b.a) + '" data-u="' + (b.used || 0) + '" data-q="' + (b.q || 0) + '" title="Размер ящика" aria-label="Размер ящика">' + ic("gauge") + '</button><button type="button" class="sec ib" data-kv="' + e(b.a) + '" data-n="' + e(b.user || b.name || "") + '" title="Открыть как пользователь" aria-label="Открыть как пользователь">' + ic("eye") + "</button></div></div>";
  }).join("") + "</div>";
}
function bindBoxCards(M) {
  const on = (s, f) => M.querySelectorAll(s).forEach((b) => (b.onclick = (ev) => { ev.stopPropagation(); f(b.dataset); }));
  on("[data-kp]", (x) => passSheet(x.kp, false)); on("[data-kq]", (x) => quotaQuick(x.kq, Number(x.u), Number(x.q))); on("[data-kv]", (x) => previewStart(x.kv, x.n));
  M.querySelectorAll(".bxk").forEach((x) => (x.onkeydown = (ev) => { if (ev.key === "Enter" && ev.target === x) x.click(); }));
}

// ---------- «Пользователи», вкладка «Заявки»: недавно принятые и приглашение с QR
function peopleMore(d) {
  const A = d.users.concat((d.others || []).filter((x) => x.src !== "adm")), U = A.sort((a, b) => b.ts - a.ts).slice(0, 5);
  return '<div class="card pmr"><div class="chead"><h2>' + ic("check") + " Недавно приняты</h2>" + (A.length > 5 ? '<button type="button" class="lnkb" data-ptgo="users">Все ' + A.length + ic("chev") + "</button>" : "") + '</div><div class="list">' +
    (U.length ? U.map((u) => '<div class="li" data-ptgo="users">' + avatar(u.name, u.addr, u.ph) + '<div class="t"><div class="a">' + e(u.name || "без имени") + '</div><div class="muted">' + e(u.addr) + "</div></div><time class=\"muted\">" + ago(u.ts) + "</time></div>").join("") : '<div class="muted">Когда вы примете первую заявку, человек появится здесь.</div>') + "</div></div>";
}
// Приглашение с QR: на компьютере всегда справа
function peopleInv(d) {
  const iv = d.invites.filter((x) => x.link || x.web).sort((a, b) => b.exp - a.exp)[0], ln = iv && (iv.link || iv.web);
  return '<div class="card pmi"><h2>' + ic("ticket") + " Пригласить без заявки</h2>" + (ln ? '<div class="pmq"><button type="button" class="iqr" data-qr="' + e(ln) + '" title="QR-код крупно" aria-label="QR-код"><span class="qrs" data-qrl="' + e(ln) + '">' + ic("qr") + '</span></button><div><b>' + invDomsH(iv) + '</b><div class="muted">осталось мест: ' + iv.left + " · до " + fmtD(iv.exp) + '</div><div class="muted">Человек наводит камеру или открывает ссылку — ящик создаётся сразу.</div></div></div><div class="btns"><button data-cp="' + e(ln) + '">' + ic("copy") + 'Скопировать ссылку</button><button class="sec" data-sh="' + e(ln) + '">' + ic("share") + "Поделиться</button></div>"
      : '<p class="muted">По ссылке или QR-коду ящик создаётся сразу, без вашего подтверждения. Действующей ссылки сейчас нет.</p><div class="btns"><button data-ptgo="inv">' + ic("plus") + "Создать приглашение</button></div>") + "</div>";
}

// ---------- «Статистика»: рекорды, часы и сравнение с прошлым месяцем
// Главное о месяце — словами: писем больше или меньше, что со спамом
function statSum(r, t, pv) {
  const D = r.days || [], all = t.in + t.out; if (!all) return "";
  // Прошлый месяц — по дням до того же числа: то же сравнение, что на графике ниже; нет дней — берём среднее
  const td = new Date(), [ry, rm] = r.m.split("-").map(Number), cur = td.getFullYear() === ry && td.getMonth() + 1 === rm, ld = cur ? td.getDate() : 31;
  const now = D.reduce((a, x) => a + (x.d <= ld ? x.in + x.out : 0), 0), pd = (r.pdays || []).reduce((a, x) => a + (x.d <= ld ? x.n : 0), 0), byd = !!(pd && now), was = byd ? pd : pv ? pv.in + pv.out : 0, n0 = byd ? now : all, vs = cur ? "к " + ld + "-му числу прошлого месяца" : "в прошлом месяце";
  const pr = (n, w) => (w ? Math.round(((n - w) / w) * 100) : 0), a = pr(n0, was), s = pv && pv.spam ? pr(t.spam, pv.spam) : 0;
  const w = (x) => (x > 0 ? "больше" : "меньше"), ttl = !was ? NUMB(all) + " " + plural(all, "письмо", "письма", "писем") + " за месяц" : Math.abs(a) < 3 ? "Писем столько же, сколько было " + vs : "Писем на " + Math.abs(a) + "% " + w(a) + ", чем было " + vs;
  const sp = !(pv && pv.spam) ? "" : Math.abs(s) < 5 ? "Спама столько же." : "Спама на " + Math.abs(s) + "% " + w(s) + (s >= 50 && t.spam > 30 ? " — загляните в «Защиту»." : ".");
  const b = D.reduce((x, y) => (y.in + y.out > x.in + x.out ? y : x), D[0] || { d: 1, in: 0, out: 0 });
  return '<div class="card stsm ' + (s >= 50 && t.spam > 30 ? "warn" : "ok") + '"><span class="stsi">' + ic(a < -2 ? "down" : "up") + '</span><div><b>' + ttl + "</b><span>" + [sp, D.length ? "Самый загруженный день — " + b.d + " " + MONG[Number(r.m.split("-")[1]) - 1] + "." : ""].filter(Boolean).join(" ") + "</span></div></div>";
}
function statMonth(r) {
  const D = r.days || []; if (!D.length) return "";
  const [y, mo] = r.m.split("-").map(Number), nd = new Date(y, mo, 0).getDate(), td = new Date(), cur = td.getFullYear() === y && td.getMonth() + 1 === mo, last = cur ? td.getDate() : nd, by = {}, pb = {};
  D.forEach((x) => (by[x.d] = x)); (r.pdays || []).forEach((x) => (pb[x.d] = x.n));
  const nm = (i) => i + " " + MONG[mo - 1], P = Array.from({ length: last }, (_, i) => Object.assign({ in: 0, out: 0, spam: 0 }, by[i + 1], { d: String(i + 1), t: nm(i + 1) })), lab = Array.from({ length: nd }, (_, i) => String(i + 1));
  // Принятое в прошлом месяце — пунктиром на весь месяц: видно, чего ждать в оставшиеся дни
  const gh = {}; (r.pdays || []).forEach((x) => { if (x.in !== undefined) gh[x.d] = x.in; });
  const ghost = Object.keys(gh).length > 0, C = ghost ? lab.map((_, i) => Object.assign({ in: null, out: null, spam: null, d: lab[i], t: nm(i + 1) }, P[i], { was: gh[i + 1] === undefined ? (i + 1 > 28 ? null : 0) : gh[i + 1] })) : P, FS = ghost ? FLS.concat([["was", "прошлый месяц, принято", "var(--mute)", 1]]) : FLS;
  const best = (k) => P.reduce((a, x) => (x[k] > a[k] ? x : a), P[0]), rec = (i, c, l, k) => { const b = best(k); return b[k] ? '<div class="stq" style="--c:var(--' + c + ')"><span class="tic">' + ic(i) + "</span><div><small>" + l + "</small><b>" + NUMB(b[k]) + "</b><span>" + b.t + "</span></div></div>" : ""; };
  const all = P.reduce((a, x) => a + x.in + x.out, 0), prevOn = (r.pdays || []).length > 0; let s1 = 0, s2 = 0;
  const cum = Array.from({ length: nd }, (_, i) => { s2 += pb[i + 1] || 0; if (i < last) s1 += P[i].in + P[i].out; return { d: lab[i], t: i + 1 + "-е число", now: i < last ? s1 : null, was: s2 }; });
  const now = cum[last - 1].now, was = cum[last - 1].was, df = was ? Math.round(((now - was) / was) * 100) : 0;
  return '<div class="card"><div class="chead"><h2>' + ic("chart") + ' По дням</h2><span class="legend">' + FS.map((s) => '<span style="--c:' + s[2] + '"' + (s[3] ? ' class="lgwas"' : "") + ">" + s[1] + "</span>").join("") + "</span></div>" + flowChart("stm", C, FS, { len: nd, lab: lab, al: "Письма по дням месяца", h: wide() ? 0 : 250 }) + "</div>" +
    '<div class="stqs">' + rec("in", "in", "Рекорд приёма", "in") + rec("send", "out", "Рекорд отправки", "out") + rec("spam", "spam", "Больше всего спама", "spam") + '<div class="stq" style="--c:var(--acc)"><span class="tic">' + ic("gauge") + "</span><div><small>В среднем за день</small><b>" + NUMB(all / last) + "</b><span>принято и отправлено</span></div></div></div>" +
    '<div class="st2">' + statHeat(r) + '<div class="card"><h2>' + ic("cal") + " Этот месяц и прошлый</h2>" + (prevOn ? '<div class="sthl"><b>' + (df ? (df > 0 ? "+" : "−") + Math.abs(df) + "%" : "Столько же") + "</b> к прошлому месяцу на " + last + "-е число</div>" + flowChart("stc", cum, [["now", "этот месяц", "var(--acc)"], ["was", "прошлый", "var(--mute)", 1]], { h: 150, al: "Нарастающим итогом" }) + '<div class="legend"><span style="--c:var(--acc)">этот месяц</span><span style="--c:var(--mute)">прошлый</span></div>' : '<div class="flno">' + ic("clock") + "<span>Сравнение появится, когда накопится данных за два месяца.</span></div>") + "</div></div>";
}
function statHeat(r) {
  const H = r.hours, WD = ["пн", "вт", "ср", "чт", "пт", "сб", "вс"], WF = ["в понедельник", "во вторник", "в среду", "в четверг", "в пятницу", "в субботу", "в воскресенье"], hd = '<div class="card"><h2>' + ic("clock") + " В какие часы пишут</h2>";
  if (!H) return hd + '<div class="flno">' + ic("clock") + "<span>Почасовой учёт только начался — карта заполнится за несколько дней.</span></div></div>";
  let mx = 1, bw = 0, bh = 0; H.forEach((x, w) => x.forEach((n, h) => { if (n > mx) { mx = n; bw = w; bh = h; } }));
  const h2 = (h) => String(h).padStart(2, "0") + ":00";
  return hd + '<div class="sthl"><b>Больше всего</b> ' + WF[bw] + ", " + h2(bh) + "–" + h2((bh + 1) % 24) + '</div><div class="sthm">' + H.map((x, w) => "<i>" + WD[w] + "</i>" + x.map((n, h) => '<span style="--v:' + (n ? Math.round(12 + (n / mx) * 88) : 0) + '%" title="' + WD[w] + ", " + h2(h) + ": " + n + '"></span>').join("")).join("") + "<i></i>" + Array.from({ length: 24 }, (_, h) => "<small>" + (h % 6 ? "" : h) + "</small>").join("") + '</div><div class="sthg"><span>меньше</span><i></i><span>больше</span></div></div>';
}
