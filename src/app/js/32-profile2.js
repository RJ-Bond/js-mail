
// ---------- Профиль: обложка, плитки «О вас», место по папкам, график, щит, визитка, достижения
// Обложки: ключ → [название, цвета градиента]; «» — в цвет темы, «photo» — размытое фото профиля. Белый текст читается на каждой
const PZC = { "": ["В цвет темы"], photo: ["Моё фото"], sea: ["Море", "#0c4a6e", "#0e7490", "#0f766e"], sunset: ["Закат", "#7c2d12", "#be185d", "#7e22ce"], forest: ["Лес", "#14532d", "#166534", "#3f6212"],
  night: ["Ночь", "#0f172a", "#1e3a8a", "#4c1d95"], rose: ["Роза", "#9f1239", "#be185d", "#a21caf"], coffee: ["Кофе", "#44260f", "#78350f", "#9a3412"], graphite: ["Графит", "#1f2937", "#374151", "#475569"] };
const pzCov = (p) => { const k = PZC[p.cov] ? p.cov : ""; return k === "photo" && !p.photo ? "" : k; };
const pzGrad = (k) => (PZC[k] && PZC[k][1] ? "linear-gradient(120deg," + PZC[k].slice(1).join(",") + ")" : "");
// Мини-график без осей: числа → плавная линия с заливкой
function pzSpark(v) {
  if (v.filter((x) => x > 0).length < 2) return "";
  const mx = Math.max(...v), p = flowPath(v.map((x, i) => [(i / (v.length - 1)) * 100, 25 - (x / mx) * 21]));
  return '<svg class="pzsp" viewBox="0 0 100 28" preserveAspectRatio="none" aria-hidden="true"><path class="f" d="' + p + 'L100 28L0 28Z"/><path d="' + p + '" vector-effect="non-scaling-stroke"/></svg>';
}
// Обложка: фото, имя, адрес, два действия и три цифры
function pzCover(o) {
  const { p, d, name, st, x, sec, fr } = o, ms = ((st && st.months) || []).map((m) => (m.in || 0) + (m.out || 0)), n = ms.length ? ms[ms.length - 1] : null;
  const wk = ((x && x.days) || []).map((y) => y.in + y.out), days = p.since ? Math.max(1, Math.floor((Date.now() / 1000 - p.since) / 86400)) : 0, ok = sec.filter((i) => i[0]).length, k = pzCov(p);
  return '<div class="card pfh c-' + (k || "acc") + '" id="pzh"' + (pzGrad(k) ? ' style="background:' + pzGrad(k) + '"' : "") + ">" + (k === "photo" ? '<img class="pzbg" alt="" src="' + e(p.photo) + '">' : "") +
    '<div class="pzsn" aria-hidden="true"><i></i><i></i><i></i><i></i><i></i><i></i><svg viewBox="0 0 400 42" preserveAspectRatio="none"><path class="a" d="M0 22q40-14 90-6t110-2 110-4 90 8v24H0z"/><path class="b" d="M0 32q50-14 110-6t120-4 170 4v16H0z"/></svg></div>' +
    '<button class="pfav" data-pe="photo" aria-label="Фото профиля" title="Профиль заполнен на ' + Math.round(fr * 100) + '%">' + avatar(name, d.a, p.photo, p.avc) + pfRing(fr) + (PREVIEW ? "" : '<span class="pfcam">' + ic("img") + "</span>") + "</button>" +
    '<div class="pft"><b>' + e(name || "Без имени") + '</b><div class="muted">' + e(d.a) + '</div><div class="pzo" id="pzo" hidden></div></div>' +
    (PREVIEW ? "" : '<div class="pza"><button type="button" id="pzed0">' + ic("pen") + "<span>Изменить</span></button><button type=\"button\" id=\"pzsh\">" + ic("share") + "<span>Поделиться визиткой</span></button></div>") +
    '<div class="pfk"><div><b>' + (n === null ? "—" : NUMB(n)) + "</b><span>" + (n === null ? "писем" : plural(n, "письмо", "письма", "писем")) + " за месяц</span>" + (pzSpark(ms) || pzSpark(wk)) + "</div>" +
    "<div" + (p.since ? ' title="С нами с ' + fmtDay(p.since) + '"' : "") + "><b>" + (days ? NUMB(days) : "—") + "</b><span>" + (days ? plural(days, "день", "дня", "дней") + " с нами" : "с нами") + "</span></div>" +
    '<button type="button" id="pzks"><b>' + ok + " из " + sec.length + '</b><span>защита ящика</span><i class="pzb"><i style="width:' + Math.round((ok / sec.length) * 100) + '%"></i></i></button></div></div>';
}
// «О вас» плитками: нажатие открывает правку прямо здесь
function pzTiles(p, name, dn) {
  const all = dn.n === dn.it.length, off = Number(sget(LS, "jsm_pfban") || 0) > Date.now();
  // Заполненное — плитками, пустое — одной строкой «Добавить»
  const AD = [];
  const T = (k, i, t, v, c, hint) => !v && !PREVIEW ? (AD.push('<button type="button" class="pzt pzn" data-pe="' + k + '"' + (hint ? ' title="' + hint + '"' : "") + ">" + ic(i) + "<span>" + t + "</span></button>"), "") : '<button type="button" class="pzt" data-pe="' + k + '" style="--c:' + c + '"><span class="tic">' + ic(i) + "</span><span class=\"pzx\"><small>" + t + "</small><b" + (v ? "" : ' class="no"') + ">" + (v || "Добавить") + "</b>" + (hint ? "<em>" + hint + "</em>" : "") + "</span>" + ic("chev", "chev") + "</button>";
  return '<div class="card" id="pzme"><div class="chead"><h2>' + ic("user") + " О вас</h2>" + (all || PREVIEW ? "" : '<span class="pzdn">' + dn.n + " из " + dn.it.length + "</span>") + "</div>" + (all || PREVIEW ? "" : '<div class="pzdb"><div class="pbar"><i style="width:' + Math.round((dn.n / dn.it.length) * 100) + '%"></i></div>' + (off ? "" : '<button type="button" id="pbx" title="Не показывать на главной «Заполните профиль»">Не напоминать</button>') + "</div>") + '<div class="pzg">' + T("name", "user", "Имя", e(name), "#6366f1", "так видят ваши письма") +
    T("photo", "img", "Фото", p.photo ? (p.phs === "own" ? "Своё фото" : "Из MAX") : p.phs === "none" ? "Инициалы" : "", "#8b5cf6") +
    T("bday", "gift", "День рождения", p.bday ? fmtBday(p.bday) : "", "#ec4899", p.bday ? "" : "бот поздравит") + T("sex", "userp", "Пол", (SEXN[p.sex] || "").replace(/^./, (c) => c.toUpperCase()), "#0d9488") +
    T("rec", "mail", "Запасной адрес", e(p.rec || ""), p.recok ? "#059669" : "#b45309", p.rec ? (p.recok ? "подтверждён" : "не подтверждён") : "нужен, если забудете пароль") + T("tz", "clock", "Часовой пояс", p.tz ? e(tzName(p.tz)) : "", "#0284c7", p.tz ? "" : "сейчас " + e(tzName(""))) +
    "</div>" + (AD.length ? '<div class="pzad"><span class="muted">Добавить</span>' + AD.join("") + "</div>" : "") + '<div class="pzed" id="pzed" hidden></div></div>';
}
// Правка на месте: имя, дата рождения, пол
function pzEdit(k, p, name, after) {
  const B = $("#pzed"); if (!B) return;
  const on = B.dataset.k === k && !B.hidden;
  document.querySelectorAll(".pzt").forEach((x) => x.classList.toggle("on", !on && x.dataset.pe === k));
  B.dataset.k = k; B.hidden = on; if (on) return;
  const sv = async (act, a, t) => { try { const r = await call(act, a); hap("n", "success"); toast(t); return r; } catch (y) { fail(y); return null; } };
  if (k === "name") {
    B.innerHTML = '<label class="lbl" for="pnm">Имя — его увидят получатели в поле «От кого»</label><div class="pzr"><input id="pnm" maxlength="60" autocomplete="name" value="' + e(name || "") + '" placeholder="Имя и фамилия"><button type="button" id="pns">Сохранить</button></div>';
    const I = B.querySelector("#pnm"), S = B.querySelector("#pns");
    I.onkeydown = (ev) => { if (ev.key === "Enter") S.click(); if (ev.key === "Escape") pzEdit(k, p, name, after); };
    S.onclick = async () => { if (!I.value.trim()) return toast("Введите имя", true); const r = await sv("myname", { name: I.value }, "Имя сохранено"); if (r) { ME.name = r.name; after(); } };
    I.focus();
  } else if (k === "bday") {
    B.innerHTML = '<div class="lbl">День рождения — год можно не указывать</div><div class="pzr">' + bdayIn("pbd", p.bday) + '<button type="button" id="pbs">Сохранить</button>' + (p.bday ? '<button type="button" class="sec" id="pbx1">Убрать</button>' : "") + '</div><p class="muted">Дату видите вы и администратор. В этот день бот пришлёт поздравление.</p>';
    const go1 = async (b) => { if (await sv("myprofset", { bday: b, asked: true }, b ? "Сохранено — в этот день бот вас поздравит" : "Дата убрана")) after(); };
    B.querySelector("#pbs").onclick = () => { const b = bdayVal(B, "pbd"); if (!b) return toast("Выберите день и месяц", true); go1(b); };
    if (B.querySelector("#pbx1")) B.querySelector("#pbx1").onclick = () => go1("");
  } else {
    B.innerHTML = '<div class="lbl">Пол — чтобы поздравлять правильно</div>' + sexSeg(p.sex, "psx");
    segPick(B, "#psx", "data-sx", async (b) => { if (await sv("myprofset", { sex: b.dataset.sx, asked: true }, "Сохранено")) after(); });
  }
  B.scrollIntoView({ block: "nearest", behavior: RMO() ? "auto" : "smooth" });
}
// Шторка «Изменить»: обложка меняется сразу, рядом — фото и имя
function pzLook(p, ed, after) {
  const cur = pzCov(p), m = sheet("<h3>" + ic("pen") + ' Изменить профиль</h3><div class="lbl">Обложка · <b id="pzcn">' + PZC[cur][0] + '</b></div><div class="pzcv">' + Object.keys(PZC).filter((k) => k !== "photo" || p.photo).map((k) =>
    '<button type="button" data-cv="' + k + '" class="' + (k === cur ? "on" : "") + '" title="' + PZC[k][0] + '" aria-label="Обложка: ' + PZC[k][0] + '" style="background:' + (pzGrad(k) || "linear-gradient(135deg,var(--accb,var(--acc)),var(--acc2))") + '">' + (k === "photo" ? '<img alt="" src="' + e(p.photo) + '">' : "") + ic("check") + "</button>").join("") +
    '</div><p class="muted">Обложку видите только вы — на всех своих устройствах.</p><div class="btns"><button type="button" class="sec" data-pz1="photo">' + ic("img") + 'Фото</button><button type="button" class="sec" data-pz1="name">' + ic("user") + "Имя</button></div>");
  m.querySelectorAll("[data-pz1]").forEach((b) => (b.onclick = () => { m.close(); ed[b.dataset.pz1](); }));
  m.querySelectorAll("[data-cv]").forEach((b) => (b.onclick = async () => {
    hap("s");
    try { const r = await call("myprofset", { cov: b.dataset.cv }); p.cov = r.prof ? r.prof.cov || b.dataset.cv : b.dataset.cv; } catch (y) { return fail(y); }
    m.querySelectorAll("[data-cv]").forEach((y) => y.classList.toggle("on", y === b)); m.querySelector("#pzcn").textContent = PZC[b.dataset.cv][0]; after();
  }));
}
// Место: кольцо по папкам. Считается отдельным запросом и помнится пять минут
const PZS = { a: "", t: 0, r: null };
function pzSpace(d) {
  const p = d.q > 0 ? pct(d.used, d.q) : 0;
  return '<div class="card" id="pfspace"><div class="chead"><h2>' + ic("disk") + ' Место в ящике</h2><span class="muted">' + (d.q > 0 ? "свободно " + fmtB(Math.max(0, d.q - d.used)) + " из " + fmtB(d.q) : "без ограничения") + '</span></div><div class="pfsp"><div class="dntb" id="pfspb">' +
    donut(PREVIEW ? [{ s: d.used, c: "var(--in)" }] : [], PREVIEW && d.q > 0 ? d.q : Math.max(1, d.used), fmtB(d.used), d.q > 0 ? "занято " + p + "%" : "занято") + '</div><div class="pzl" id="pfspd">' + (PREVIEW ? "" : '<div class="sk" style="height:14px;margin:9px 0"></div>'.repeat(4)) + "</div></div></div>";
}
async function pzSpaceLoad(d, st, again) {
  const D = $("#pfspd"); if (!D || PREVIEW) return;
  let sp; try { sp = PZS.a === d.a && Date.now() - PZS.t < 300000 ? PZS.r : await call0("myspace"); } catch (y) { D.innerHTML = '<div class="muted">По папкам посчитать не вышло — попробуйте позже.</div>'; return; }
  Object.assign(PZS, { a: d.a, t: PZS.r === sp ? PZS.t : Date.now(), r: sp });
  if (!D.isConnected) return;
  const L = (sp && sp.list) || [], tot = L.reduce((a, y) => a + y.size, 0), cm = st && st.months && st.months[st.months.length - 1], gr = cm && cm.size !== null && cm.size !== undefined ? d.used - cm.size : null;
  const grow = gr === null || Math.abs(gr) < 1024 ? "" : '<p class="muted">С начала месяца ' + (gr > 0 ? "+" : "−") + fmtB(Math.abs(gr)) + "</p>";
  if (!tot) { D.innerHTML = '<div class="muted">Папки пока пустые — место появится, когда придут письма.</div>'; return; }
  const col = (y, i) => (frole(y) === "trash" ? "var(--mute)" : frole(y) === "junk" ? "var(--bad)" : ["var(--in)", "var(--out)", "var(--spam)", "#8b5cf6", "#ec4899"][i % 5]);
  const S = L.slice(0, 5).map((y, i) => ({ s: y.size, c: col(y, i), y })), rest = L.slice(5).reduce((a, y) => a + y.size, 0), tj = L.filter((y) => ["trash", "junk"].includes(frole(y))).reduce((a, y) => a + y.size, 0);
  if (rest) S.push({ s: rest, c: "var(--line)" });
  $("#pfspb").innerHTML = donut(S, tot, fmtB(d.used), d.q > 0 ? "занято " + pct(d.used, d.q) + "%" : "занято");
  D.innerHTML = S.map((z) => (z.y ? '<button type="button" class="pzf" data-fid="' + e(z.y.id) + '">' : '<div class="pzf">') + '<i style="background:' + z.c + '"></i><span>' + e(z.y ? fnm(z.y) : "Другие папки") + "</span><b>" + (z.y && z.y.est ? "≈" : "") + e(fmtB(z.s)) + "</b>" + (z.y ? "</button>" : "</div>")).join("") + grow +
    (tj >= 1048576 ? '<button type="button" class="sec" id="spcl">' + ic("trash") + "Очистить корзину и спам · " + e(fmtB(tj)) + "</button>" : "");
  D.querySelectorAll("[data-fid]").forEach((r) => (r.onclick = () => mailsPage(r.dataset.fid)));
  const cl = D.querySelector("#spcl");
  if (cl) cl.onclick = async () => {
    if (!(await dangerAsk({ title: "Очистить «Корзину» и «Спам»?", text: "Письма оттуда удалятся навсегда. Вернуть их не получится." }))) return;
    cl.disabled = true;
    try { let k = 0; for (const r of ["trash", "junk"]) k += (await call("myclean", { role: r })).n || 0; PZS.a = ""; doneFx("«Корзина» и «Спам» пусты", "Удалено писем: " + k); again(); } catch (y) { fail(y); cl.disabled = false; }
  };
}
// Письма: по дням (учёт дней начат недавно — последняя неделя) или по месяцам
let PZR = "d";
function pzStats(st, x) {
  const ms = ((st && st.months) || []).filter((m) => m.in !== null), full = ms.filter((m) => m.in + m.out + (m.spam || 0) > 0), sd = (st && st.days) || [], wk = (x && x.days) || [], D = sd.length >= 7 ? sd : wk, two = full.length > 1 && D.length > 1;
  const r = two ? PZR : D.length > 1 ? "d" : "m", hd = '<div class="chead"><h2>' + ic("chart") + " Письма</h2>" + (two ? '<div class="mini">' + [["d", "По дням"], ["m", "По месяцам"]].map((y) => '<button type="button" data-pzr="' + y[0] + '" class="' + (r === y[0] ? "on" : "") + '">' + y[1] + "</button>").join("") + "</div>" : "") + "</div>";
  if (!full.length && !D.some((y) => y.in + y.out > 0)) return hd + empty("gauge", "Писем пока не было", "Здесь появится график, когда придут первые.", "", "empty-stats");
  const c = ms[ms.length - 1] || { in: 0, out: 0, spam: 0 }, F = r === "m" || D[0].spam !== undefined ? FLS : FLS.slice(0, 2);
  const P = r === "m" ? ms.slice(ms.indexOf(full[0])).map((m) => { const k = Number(m.m.slice(5)) - 1; return { d: MONS[k], in: m.in, out: m.out, spam: m.spam || 0 }; }) : D;
  return hd + '<div class="flks">' + FLS.map((s) => '<div class="flk" style="--c:' + s[2] + '"><span>' + s[1] + "</span><b>" + NUMB(c[s[0]] || 0) + "</b></div>").join("") + '<span class="muted pzm">за этот месяц</span></div>' + (P.length > 1 ? flowChart("pz", P, F, { h: 150, al: r === "m" ? "Письма по месяцам" : "Письма по дням" }) : "");
}
function pzStatsDraw(st, x) {
  const C = $("#pfst"); if (!C) return;
  C.innerHTML = pzStats(st, x); bindFlow(C);
  C.querySelectorAll("[data-pzr]").forEach((b) => (b.onclick = () => { hap("s"); PZR = b.dataset.pzr; pzStatsDraw(st, x); }));
}
// Щит: заполнен на долю выполненного, рядом — один совет
function pzShield(sec) {
  const ok = sec.filter((i) => i[0]).length, pc = ok / sec.length, bad = sec.find((i) => !i[0]), c = ok === sec.length ? "var(--ok)" : pc >= 0.6 ? "var(--warn)" : "var(--bad)", h = 74 * pc, P = "M40 4 72 15v24c0 20-13 32-32 39C21 71 8 59 8 39V15z";
  return '<div class="card pzs" style="--c:' + c + '"><svg viewBox="0 0 80 82" aria-hidden="true"><defs><clipPath id="pzcp"><path d="' + P + '"/></clipPath></defs><path class="b" d="' + P + '"/><rect class="f" clip-path="url(#pzcp)" x="0" width="80" y="' + (78 - h).toFixed(1) + '" height="' + h.toFixed(1) + '"/><path class="o" d="' + P + '"/><text x="40" y="47" text-anchor="middle">' + Math.round(pc * 100) + '%</text></svg><div class="t"><b>' +
    (bad ? e(bad[2]) : "Ящик хорошо защищён") + '</b><p class="muted">' + (bad ? e(bad[3]) : "Пароль, входы и пересылка — всё как надо.") + '</p><div class="btns">' + (bad ? '<button type="button" data-fix="' + bad[4] + '">' + bad[5] + "</button>" : "") + '<button type="button" class="sec" data-pzgo="sec">Вся защита</button></div></div></div>';
}
// Визитка: письмо глазами получателя
function pzCard(p, d, name) {
  return '<div class="card pzv"><h2>' + ic("eye") + ' Как вас видят в письме</h2><div class="pzm1"><div class="pzmh">' + avatar(name, d.a, p.photo, p.avc) + "<div><b>" + e(name || d.a.split("@")[0]) + "</b><small>" + e(d.a) + '</small></div></div><div class="pzmb"><i></i><i></i><i></i></div><div class="pzms">' + (d.sig ? e(d.sig) : '<span class="muted">Подписи пока нет</span>') + "</div></div>" +
    (PREVIEW ? "" : '<div class="btns"><button type="button" class="sec" id="pzsg">' + ic("pen") + (d.sig ? "Подпись" : "Добавить подпись") + '</button><button type="button" class="sec" id="pzqr">' + ic("qr") + "QR-код контакта</button></div>") + "</div>";
}
// Достижения: что уже есть и ближайшее следующее
function pzAch(o) {
  const { p, d, st, x, fr } = o, tot = ((st && st.months) || []).reduce((a, m) => a + (m.in || 0) + (m.out || 0), 0), G = [[], []], add = (on, i, t, c, s) => G[on ? 0 : 1].push('<div class="pzh1' + (on ? "" : " no") + '" style="--c:' + c + '"><span class="tic">' + ic(i) + "</span><span class=\"t\"><b>" + t + "</b>" + (s ? "<small>" + s + "</small>" : "") + "</span></div>");
  if (p.since) { const s = new Date(p.since * 1000); add(true, "cal", "С нами с " + MONG[s.getMonth()], "#6366f1", String(s.getFullYear())); }
  const L = [10, 100, 500, 1000, 5000, 10000], got = L.filter((n) => tot >= n).pop(), nx = L.find((n) => tot < n);
  if (got) add(true, "mail", NUMB(got) + " писем", "#0284c7", "за полгода " + NUMB(tot));
  if (!PREVIEW) add(!!d.tfa, "shield", "Защищён кодом", "#059669", d.tfa ? "второй фактор включён" : "включите второй фактор");
  add(!!p.recok, "key", "Не потеряется", "#b45309", p.recok ? "есть запасной адрес" : "добавьте запасной адрес");
  add(fr === 1, "user", "Профиль заполнен", "#8b5cf6", fr === 1 ? "всё указано" : "готово " + Math.round(fr * 100) + "%");
  if (x && x.apps && x.apps.length) add(true, "phone", "Свои пароли устройств", "#db2777", String(x.apps.length));
  if (nx) add(false, "send", NUMB(nx) + " писем", "#0284c7", "уже " + NUMB(tot));
  return '<div class="card pzha"><h2>' + ic("star") + ' Достижения</h2><div class="pzh">' + G[0].join("") + (G[1].length ? '<button type="button" class="pzhm" id="pzhm">' + ic("plus") + "Ещё " + G[1].length + "</button>" : "") + "</div>" + (G[1].length ? '<div class="pzh" id="pzhn" hidden>' + G[1].join("") + "</div>" : "") + "</div>";
}
// Чей это профиль, если ящиков несколько: профиль — у ящика, с которым вошли, остальные рядом ссылками
function pzOthers() {
  myBoxes().then((r) => {
    const B = $("#pzo"), L = (r.list || []).filter((x) => x.a); if (!B || !L.length) return;
    B.innerHTML = '<span>Вы вошли с этим ящиком. ' + (L.length > 1 ? "Другие ваши:" : "Другой ваш:") + "</span>" + L.slice(0, 3).map((x) => '<button type="button" data-pzb="' + e(x.a) + '" title="Открыть этот ящик">' + e(x.a) + "</button>").join("");
    B.hidden = false; B.querySelectorAll("[data-pzb]").forEach((b) => (b.onclick = () => accPick(b.dataset.pzb)));
  }).catch(() => null);
}
