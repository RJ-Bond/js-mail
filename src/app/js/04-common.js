// ---------- Общие элементы
const SK = {
  card: (n) => '<div class="card"><div class="sk" style="width:35%"></div>' + '<div class="sk"></div>'.repeat(n || 2) + "</div>",
  tiles: () => '<div class="tiles">' + '<div class="card"><div class="sk" style="width:60%"></div><div class="sk" style="height:24px;width:45%"></div><div class="sk"></div></div>'.repeat(4) + "</div>",
  list: (n) => '<div class="card">' + '<div class="li" style="cursor:default"><span class="av sk" style="margin:0"></span><div class="t"><div class="sk" style="width:70%"></div><div class="sk" style="width:40%"></div></div></div>'.repeat(n || 5) + "</div>",
  hero: () => '<div class="hero"><div class="sk" style="width:120px;height:120px;border-radius:50%;margin:0 auto;opacity:.4"></div></div>',
  mrows: (n) => '<div class="sk" style="width:32%;height:14px;margin-top:2px"></div>' + '<div class="ml" style="animation:none"><span class="avw"><span class="av sk" style="margin:0;border-radius:50%"></span></span><div class="t"><div class="sk" style="width:50%;margin-top:4px"></div><div class="sk" style="width:85%"></div></div></div>'.repeat(n || 6),
  // Список писем: заголовок и вкладки на своих местах, чтобы строки не съезжали, когда придут письма
  mlist: (n, body) => (body ? "" : '<h2><span class="sk skl" style="width:130px"></span></h2><div class="mtabs"><span class="sk" style="width:250px;height:31px;margin:0;border-radius:99px"></span></div>') +
    '<div class="skm"><div class="mgrp"><span class="sk skl" style="width:70px"></span></div>' + '<div class="ml"><span class="avw"><span class="av sk" style="margin:0;border-radius:50%"></span></span><div class="t"><div class="sk" style="width:50%;margin-top:4px"></div><div class="sk" style="width:85%"></div></div></div>'.repeat(n || 8) + "</div>",
  chips: (n) => '<span class="sk" style="display:inline-block;width:110px;height:36px;border-radius:99px;margin:0"></span>'.repeat(n || 4),
  mcard: () => '<div class="mcard"><div class="mci"><div class="mcf"><div class="mctop"><span class="sk" style="width:90px;opacity:.35;margin:0"></span></div><div class="mct"><div class="sk" style="width:55%;height:20px;opacity:.35"></div><div class="sk" style="width:40%;opacity:.3"></div></div><div class="mcst">' + '<div class="mcs1"><span class="sk" style="width:50%;height:18px;opacity:.35;margin:0"></span><span class="sk" style="width:80%;height:9px;opacity:.3;margin:6px 0 0"></span></div>'.repeat(3) + "</div></div></div></div>",
  agrid: () => '<div class="agrid card3">' + '<button disabled style="opacity:1"><b><span class="sk" style="display:block;width:24px;height:24px;margin:0"></span></b><span class="sk" style="display:block;width:60%;margin:8px auto 0"></span></button>'.repeat(6) + "</div>",
  rows: (n) => '<div class="card">' + '<div class="li" style="cursor:default"><span class="tic sk" style="margin:0"></span><div class="t"><div class="sk" style="width:40%"></div><div class="sk" style="width:65%"></div></div></div>'.repeat(n || 4) + "</div>",
  // Письмо: шапка с аватаром и темой, затем строки текста
  letter: () => '<div class="card"><div class="sk" style="width:62%;height:20px"></div><div class="li" style="cursor:default;padding:10px 0 4px"><span class="av sk" style="margin:0;border-radius:50%"></span><div class="t"><div class="sk" style="width:45%"></div><div class="sk" style="width:30%"></div></div></div></div>' +
    '<div class="card">' + [92, 100, 86, 97, 60, 0, 88, 74].map((w) => (w ? '<div class="sk" style="width:' + w + '%"></div>' : '<div style="height:10px"></div>')).join("") + "</div>",
  // Вход: значок, заголовок, два поля и кнопка
  auth: () => '<div class="auth"><div class="authc" style="max-width:420px"><span class="sk" style="display:block;width:76px;height:76px;border-radius:24px;margin:0 auto 16px"></span><div class="sk" style="width:50%;height:24px;margin:0 auto"></div><div class="sk" style="width:65%;margin:10px auto 22px"></div>' +
    '<div class="card"><div class="sk" style="width:30%"></div><div class="sk" style="height:44px;border-radius:14px"></div><div class="sk" style="width:22%;margin-top:14px"></div><div class="sk" style="height:44px;border-radius:14px"></div><div class="sk" style="height:50px;border-radius:16px;margin-top:18px"></div></div></div></div>',
  // Карточка с графиком
  chart: () => '<div class="card"><div class="sk" style="width:30%"></div><div class="sk" style="height:56px;border-radius:12px;margin-top:10px"></div></div>',
  steps: () => '<div class="card">' + '<div class="step"><span class="sk" style="width:28px;height:28px;border-radius:50%;margin:0;flex:none"></span><div class="sc" style="flex:1"><div class="sk" style="width:45%"></div><div class="sk" style="width:80%"></div></div></div>'.repeat(3) + "</div>",
};
const SKEL = {
  dash: () => SK.card(1) + SK.tiles() + SK.card(4) + '<div class="card"><div class="sk" style="width:35%"></div><div class="sk" style="height:110px"></div></div>',
  logins: () => SK.chart() + SK.list(4),
  events: () => '<div class="seg">' + SK.chips(5) + "</div>" + SK.chart() + SK.list(6),
  // Страницы настроек: строка состояния и список пунктов
  rep: () => SK.card(1) + SK.chart() + SK.list(5), c_more: () => '<div class="cftg">' + SK.card(1).repeat(8) + "</div>",
  cfg: () => SK.card(1) + SK.rows(5), boxes: () => SK.list(6), people: () => SK.card(3) + SK.list(3),
  my: () => SK.mcard() + '<div class="tiles">' + '<div class="card tile"><div class="sk" style="width:40%;height:24px;margin:0 auto"></div><div class="sk" style="width:60%;margin:8px auto 0"></div></div>'.repeat(2) + "</div>" + '<div class="ract">' + '<button disabled style="opacity:1"><b class="sk" style="margin:0 auto"></b><span class="sk" style="width:60%;height:10px;margin:8px auto 0;display:block"></span></button>'.repeat(4) + "</div>" + SK.rows(4),
  setup: () => '<div class="seg">' + SK.chips(5) + "</div>" + SK.steps() + SK.card(2),
  // Профиль: шапка с кругом, две колонки карточек
  prof: () => '<div class="card pfh pfsk"><span class="sk" style="width:76px;height:76px;border-radius:24px;margin:0;opacity:.35;flex:none"></span><div style="flex:1"><div class="sk" style="width:45%;height:18px;opacity:.35"></div><div class="sk" style="width:60%;opacity:.3"></div><div class="sk" style="width:35%;opacity:.25"></div></div></div>' +
    '<div class="pfgrid"><div class="pfcol">' + SK.rows(4) + SK.rows(2) + '</div><div class="pfcol">' + SK.card(4) + SK.rows(2) + "</div></div>",
};
// Цвет кружка с инициалами: жёлто-зелёные и бирюзовые темнее, чтобы белые буквы читались (контраст ≥ 4.5)
// Одиннадцать чистых оттенков (белые буквы читаются на каждом); раньше цвет был случайным, и часть людей получала болотный
const AVP = [[225, "#1d4ed8"], [26, "#b45309"], [175, "#0f766e"], [335, "#be185d"], [262, "#6d28d9"], [142, "#15803d"], [17, "#c2410c"], [192, "#0e7490"], [295, "#a21caf"], [243, "#4338ca"], [345, "#be123c"]];
// Отпечаток FNV-1a с перемешиванием: у прежнего похожие адреса часто попадали в один цвет
const avIdx = (s) => { let h = 2166136261; for (const c of s) h = Math.imul(h ^ c.charCodeAt(0), 16777619); h ^= h >>> 15; h = Math.imul(h, 2246822507); h ^= h >>> 13; return (h >>> 0) % AVP.length; };
// AVC — цвета, сдвинутые, чтобы соседи по списку различались; письмо и подсказки берут тот же цвет
const AVC = new Map(), avKey = (s) => String(s || "?").trim().toLowerCase();
const avHash = (s) => { const k = avKey(s), i = AVC.get(k); return AVP[i === undefined ? avIdx(k) : i]; };
// Список по порядку: отправителю, чей цвет уже занят одним из трёх предыдущих, — следующий свободный. Уже показанные не меняются
function avSpread(keys) {
  const last = [];
  for (const s of keys) {
    const k = avKey(s);
    if (last.some((x) => x[0] === k)) continue;
    let i = AVC.has(k) ? AVC.get(k) : avIdx(k);
    if (!AVC.has(k)) {
      for (let n = 0; n < AVP.length && last.some((x) => x[1] === i); n++) i = (i + 4) % AVP.length;
      AVC.set(k, i);
    }
    last.push([k, i]);
    if (last.length > 3) last.shift();
  }
}
// Свой оттенок из профиля — ближайший из набора
const avBg = (h) => { const d = (x) => Math.min(Math.abs(x - h), 360 - Math.abs(x - h)); return AVP.slice().sort((a, b) => d(a[0]) - d(b[0]))[0][1]; };
// Цветной кружок с инициалами; HUE — свой цвет из профиля
function avatar(name, addr, ph, hue) {
  if (ph && /^av\/[a-f0-9]{32}\.(jpg|png|webp)$/.test(ph)) return '<span class="av avp"><img src="' + ph + '" alt="" loading="lazy"></span>';
  const src = (name || addr || "?").trim();
  const w = src.includes("@") ? src.split("@")[0].split(/[._-]+/) : src.split(/\s+/);
  const ini = ((w[0] || "?")[0] + ((w[1] || "")[0] || "")).toUpperCase();
  const clr = Number.isFinite(hue) ? avBg(hue) : avHash(addr || src)[1];
  // Письмо от сайта или компании — поверх букв значок сайта (сервер берёт favicon домена; не нашёлся — остаются буквы)
  const dm = icoDom(addr), svc = dm && isSvc(name, addr);
  // Сервис или магазин — квадратный значок целиком; человек из компании — его буквы в круге и значок компании в углу
  if (dm && !svc) return '<span class="avz"><span class="av" style="background:' + clr + '">' + e(ini) + '</span><span class="avzc"><img class="avi" src="ico/' + dm + '.img" alt="" loading="lazy"></span></span>';
  return '<span class="av' + (svc ? " avs" : "") + '" style="background:' + clr + '">' + e(ini) + (dm ? '<img class="avi" src="ico/' + dm + '.img" alt="" loading="lazy">' : "") + "</span>";
}
// Похоже на рассылку или сервис, а не на человека: служебный адрес, название из нескольких слов не вида «Имя Фамилия»
// или одно слово, которое есть в домене (Steam — steampowered.com). Просто «Ольга» — человек
const SVCL = /^(no-?_?reply.*|.*[-_.]no-?reply|do-?not-?reply|robot|info|news|newsletter|mail|email|post|mailer?|notify|notifications?|support|service|shop|store|sales?|promo|club|bank|digest|hello|team|account|security|admin|postmaster|billing|orders?)@/i;
const isSvc = (name, addr) => {
  const a = String(addr || ""), w = String(name || "").trim().split(/\s+/);
  if (SVCL.test(a) || !w[0] || w[0].includes("@")) return true;
  if (w.length === 1) return a.split("@")[1].toLowerCase().includes(w[0].toLowerCase());
  return w.length > 3 || !w.every((x) => /^[A-ZА-ЯЁ][a-zа-яё'’.-]*$/.test(x));
};
// Домен для значка: не почтовые службы людей (gmail, mail.ru…) и не свои домены; адрес рассылки (news.steam.com) — до домена сайта
const FREEM = /^(gmail|googlemail|yandex|ya|mail|bk|inbox|list|internet|rambler|lenta|autorambler|ro|outlook|hotmail|live|msn|icloud|me|mac|yahoo|ymail|aol|proton|protonmail|pm|gmx|web|zoho|tutanota|tuta|qq|163|126|ukr|i)\.[a-z.]+$/;
const icoDom = (addr) => {
  const m = /@([a-z0-9.-]+\.[a-z]{2,24})$/i.exec(String(addr || "").trim());
  if (!m || PREVIEW || (typeof PREF === "object" && PREF && PREF.noico)) return "";
  let d = m[1].toLowerCase();
  const own = (typeof ME === "object" && ME && ME.mdoms) || [];
  if (own.some((x) => d === x || d.endsWith("." + x))) return "";
  const p = d.split("."), two = /^(co|com|org|net|gov|edu|ac|msk|spb)$/.test(p[p.length - 2] || "") && p.length > 2;
  d = p.slice(two ? -3 : -2).join(".");
  return FREEM.test(d) ? "" : d;
};
// Значок загрузился — показываем его на белом кружке; нет — убираем, остаются буквы
document.addEventListener("load", (ev) => { const t = ev.target; if (t && t.classList && t.classList.contains("avi")) { if (t.naturalWidth < 8) t.remove(); else t.parentNode.classList.add("avok"); } }, true);
document.addEventListener("error", (ev) => { const t = ev.target; if (t && t.classList && t.classList.contains("avi")) t.remove(); }, true);
// Цвет нагрузки: зелёный — норма, жёлтый — много, красный — на пределе
const cpuCol = (p) => (p >= 90 ? "var(--bad)" : p >= 70 ? "var(--warn)" : "var(--ok)");
// График процессора и памяти за сутки (точка раз в 10 минут): заливка, оси, подсказка под пальцем или мышью
function sysChart(hs) {
  const W = 320, H = 100, t0 = hs[0][0], t1 = hs[hs.length - 1][0] || t0 + 1;
  const X = (i) => (((hs[i][0] - t0) / Math.max(1, t1 - t0)) * W).toFixed(1), Y = (v) => (H - 2 - (Math.min(100, v) / 100) * (H - 6)).toFixed(1);
  const pts = (k) => hs.map((x, i) => X(i) + "," + Y(x[k])).join(" ");
  const area = (k, g) => '<polygon fill="url(#' + g + ')" points="0,' + H + " " + pts(k) + " " + W + "," + H + '"/>';
  const line = (k, c) => '<polyline fill="none" stroke="' + c + '" stroke-width="2" stroke-linejoin="round" stroke-linecap="round" vector-effect="non-scaling-stroke" points="' + pts(k) + '"/>';
  const hh = (t) => hhmm(new Date(t * 1000));
  const gr = (id, c) => '<linearGradient id="' + id + '" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="' + c + '" stop-opacity=".32"/><stop offset="1" stop-color="' + c + '" stop-opacity="0"/></linearGradient>';
  return '<div class="sysw"><div class="sysy"><span>100%</span><span>50%</span><span>0</span></div><div class="sysp" data-h="' + e(JSON.stringify(hs.map((x) => [x[0], Math.round(x[1]), Math.round(x[2])]))) + '">' +
    '<svg class="sysch" viewBox="0 0 ' + W + " " + H + '" preserveAspectRatio="none"><defs>' + gr("sgc", "#3b82f6") + gr("sgm", "#db2777") + "</defs>" +
    [0, 50, 100].map((p) => '<line x1="0" x2="' + W + '" y1="' + Y(p) + '" y2="' + Y(p) + '" stroke="var(--line)" stroke-dasharray="3 4" vector-effect="non-scaling-stroke"/>').join("") +
    area(2, "sgm") + area(1, "sgc") + line(2, "#db2777") + line(1, "#3b82f6") + "</svg>" +
    '<i class="syx"></i><i class="syd c"></i><i class="syd m"></i><div class="syt"></div></div></div>' +
    '<div class="sysl"><span><i style="background:#3b82f6"></i>процессор</span><span><i style="background:#db2777"></i>память</span><span class="muted">' + hh(t0) + " → " + hh(t1) + "</span></div>";
}
function bindSys(root) {
  const p = root.querySelector(".sysp"); if (!p) return;
  const hs = JSON.parse(p.dataset.h), t0 = hs[0][0], t1 = hs[hs.length - 1][0] || t0 + 1;
  const x = p.querySelector(".syx"), dc = p.querySelector(".syd.c"), dm = p.querySelector(".syd.m"), t = p.querySelector(".syt");
  const yp = (v) => ((98 - (Math.min(100, v) / 100) * 94) / 100) * 100;
  const mv = (ev) => {
    const r = p.getBoundingClientRect(), f = Math.max(0, Math.min(1, (ev.clientX - r.left) / r.width)), tt = t0 + f * (t1 - t0);
    let i = 0; for (let k = 1; k < hs.length; k++) if (Math.abs(hs[k][0] - tt) < Math.abs(hs[i][0] - tt)) i = k;
    const xp = ((hs[i][0] - t0) / Math.max(1, t1 - t0)) * 100;
    x.style.left = dc.style.left = dm.style.left = xp + "%"; dc.style.top = yp(hs[i][1]) + "%"; dm.style.top = yp(hs[i][2]) + "%";
    t.innerHTML = "<b>" + hhmm(new Date(hs[i][0] * 1000)) + '</b><span><i style="background:#3b82f6"></i>' + hs[i][1] + '%</span><span><i style="background:#db2777"></i>' + hs[i][2] + "%</span>";
    t.style.left = Math.max(14, Math.min(86, xp)) + "%";
    p.classList.add("on");
  };
  p.onpointermove = p.onpointerdown = mv;
  p.onpointerleave = () => p.classList.remove("on");
}
// Полукольцо-индикатор: доля, подпись, мелкая строка
function gauge(pc, l, sub, c) {
  const r = 26, C = 2 * Math.PI * r, A = C * 0.75, v = (A * Math.max(0, Math.min(100, pc))) / 100;
  return '<div class="gau" style="--c:' + c + '"><svg viewBox="0 0 64 64"><circle cx="32" cy="32" r="' + r + '" fill="none" stroke="var(--line)" stroke-width="6" stroke-linecap="round" stroke-dasharray="' + A.toFixed(1) + " " + C.toFixed(1) + '" transform="rotate(135 32 32)"/>' +
    '<circle class="rg" cx="32" cy="32" r="' + r + '" fill="none" stroke="' + c + '" stroke-width="6" stroke-linecap="round" stroke-dasharray="0 ' + C.toFixed(1) + '" data-da="' + v.toFixed(1) + " " + C.toFixed(1) + '" transform="rotate(135 32 32)"/></svg>' +
    "<b>" + Math.round(pc) + "<small>%</small></b><span>" + l + "</span><em>" + sub + "</em></div>";
}
// Кольца плавно наполняются после показа
function ringGo(root, now) {
  const rs = (root || document).querySelectorAll(".rg[data-da]");
  if (now) { rs.forEach((r) => { r.setAttribute("stroke-dasharray", r.dataset.da); r.removeAttribute("data-da"); }); return; }
  requestAnimationFrame(() => requestAnimationFrame(() => rs.forEach((r) => { r.setAttribute("stroke-dasharray", r.dataset.da); r.removeAttribute("data-da"); })));
}
// Линия тренда для плитки; rel — от наименьшего до наибольшего (видно даже малый рост)
// lab — подписи точек: на компьютере при наведении видно значение за день
function spark(vals, color, rel, lab, unit) {
  if (!vals || vals.length < 2) return "";
  const mn = rel ? Math.min(...vals) : 0, mx = Math.max(mn + 1, ...vals), W0 = 100, H = 26;
  const pts = vals.map((v, i) => ((i / (vals.length - 1)) * W0).toFixed(1) + "," + (H - 2 - ((v - mn) / (mx - mn)) * (H - 6)).toFixed(1)).join(" ");
  const area = '<polygon fill="' + color + '" opacity=".1" points="0,' + H + " " + pts + " " + W0 + "," + H + '"/>';
  const sv = lab ? '<div class="spk" data-sv="' + vals.join(",") + '" data-sl="' + e(lab.join("|")) + '" data-su="' + e(unit || "") + '" data-mn="' + mn + '" data-mx="' + mx + '" style="--c:' + color + '">' : "";
  return sv + '<svg viewBox="0 0 ' + W0 + " " + H + '" preserveAspectRatio="none">' + area + '<polyline fill="none" stroke="' + color + '" stroke-width="2" stroke-linejoin="round" vector-effect="non-scaling-stroke" points="' + pts + '"/></svg>' + (lab ? '<i class="spd"></i><span class="spt"></span></div>' : "");
}
// Подсказка над линией тренда: ближайшая точка под мышью
function bindSpark(root) {
  root.querySelectorAll(".spk").forEach((k) => {
    const v = k.dataset.sv.split(",").map(Number), l = k.dataset.sl.split("|"), u = k.dataset.su, d = k.querySelector(".spd"), t = k.querySelector(".spt");
    const mn = Number(k.dataset.mn), mx = Number(k.dataset.mx);
    // Мышь — при наведении; палец — касанием (и плитка тогда не открывается)
    k.onclick = (ev) => { if (k._touch) { ev.stopPropagation(); k._touch = false; } };
    k.onpointerdown = (ev) => { if (ev.pointerType !== "mouse") { k._touch = true; k.onmousemove(ev); clearTimeout(k._t); k._t = setTimeout(() => k.classList.remove("on"), 2500); } };
    k.onmousemove = (ev) => {
      const r = k.getBoundingClientRect(), i = Math.max(0, Math.min(v.length - 1, Math.round(((ev.clientX - r.left) / r.width) * (v.length - 1))));
      const x = (i / (v.length - 1)) * 100, y = ((24 - ((v[i] - mn) / (mx - mn)) * 20) / 26) * 100;
      d.style.left = t.style.left = x + "%"; d.style.top = y + "%";
      t.textContent = (l[i] ? l[i] + ": " : "") + v[i] + u;
      k.classList.add("on");
    };
    k.onmouseleave = () => k.classList.remove("on");
  });
}
// Число рядом с заголовком — значком, чтобы строка не ломалась
const hcnt = (n) => ' <span class="hcn">' + n + "</span>";
// Подсказка «как пользоваться»: показываем первые три раза на устройстве, дальше она только занимает место
const HNTS = {};
function hintOn(k) {
  if (!(k in HNTS)) { const n = Number(sget(LS, "jsm_h_" + k)) || 0; HNTS[k] = n < 3; if (n < 3) sset(LS, "jsm_h_" + k, String(n + 1)); }
  return HNTS[k];
}
const hhmm = (d) => String(d.getHours()).padStart(2, "0") + ":" + String(d.getMinutes()).padStart(2, "0");
