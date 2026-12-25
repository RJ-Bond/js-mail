// Последний вход: [время, откуда] или null
function seenBest(s) {
  if (!s) return null;
  const c = [];
  if (s.mail && s.mail.ts) c.push([s.mail.ts, VIA[s.mail.via] || s.mail.via || "почта"]);
  if (s.app) c.push([s.app, VIA.app]);
  if (s.web) c.push([s.web, VIA.web]);
  c.sort((a, b) => b[0] - a[0]);
  return c[0] || null;
}
// Все входы в ящик, свежие первыми: [значок, коротко, полностью, когда, подробности]
function seenList(s) {
  const r = [];
  if (s && s.mail && s.mail.ts) {
    const v = s.mail.via || "", w = v === "http", o = /^submission/.test(v);
    r.push([w ? "cloud" : o ? "send" : "mail", w ? "Веб-почта" : o ? "Отправка" : "Программа", w ? "Веб-почта и облако" : "Почтовая программа", s.mail.ts, (w ? "" : VIA[v] || v) + (s.mail.ip ? (w ? "" : " · ") + "IP " + s.mail.ip : "")]);
  }
  if (s && s.app) r.push(["max", "MAX", "Мини-приложение MAX", s.app, ""]);
  if (s && s.web) r.push(["globe", "Сайт", "Сайт почты", s.web, ""]);
  return r.sort((a, b) => b[3] - a[3]);
}
const seenIc = (k) => (k === "max" ? '<span class="mxi"></span>' : ic(k));
// Свежесть входа: сутки — зелёный, месяц — обычный, дальше — жёлтый
const seenAge = (ts) => { const d = Date.now() / 1000 - ts; return d < 86400 ? "on" : d < 30 * 86400 ? "" : "old"; };
// Список ящиков: откуда входили последний раз и когда; остальные способы — значками рядом
function seenChips(s) {
  const l = seenList(s);
  if (!l.length) return '<div class="lgs"><span class="lgc old">' + ic("clock") + "<span>ещё не заходил</span></span></div>";
  const b = l[0];
  return '<div class="lgs"><span class="lgc ' + seenAge(b[3]) + '" title="' + e(b[2]) + '">' + seenIc(b[0]) + "<b>" + b[1] + "</b><span>" + ago(b[3]) + "</span></span>" +
    l.slice(1).map((x) => '<span class="lgi" title="' + e(x[2]) + '" role="img" aria-label="' + e(x[2]) + '">' + seenIc(x[0]) + "</span>").join("") + "</div>";
}
function seenHtml(s, own) {
  const r = seenList(s);
  if (!r.length) return '<div class="muted">' + (own ? "Входов пока не было." : "Пользователь ещё ни разу не входил в ящик.") + "</div>";
  return '<div class="lgl">' + r.map((x, i) => '<div class="lgr' + (i ? "" : " top") + '"><span class="tic">' + seenIc(x[0]) + '</span><div class="t"><div class="a">' + x[2] + "</div>" + (x[4] ? '<div class="muted">' + e(x[4]) + "</div>" : "") +
    '</div><span class="lgw ' + seenAge(x[3]) + '">' + ago(x[3]) + "</span></div>").join("") + "</div>";
}
// Официальный значок MAX: подсказка при наведении, «MAX» при нажатии
const MXI = (n, cls) => '<span class="mxi' + (cls ? " " + cls : "") + '" title="' + (n ? "MAX · " + e(n) : "MAX") + '" role="img" aria-label="MAX"' + (n ? ' data-mxn="' + e(n) + '"' : "") + "></span>";
document.addEventListener("click", (ev) => {
  const x = ev.target && ev.target.closest ? ev.target.closest(".mxi") : null;
  if (!x || x.closest("button")) return;
  ev.preventDefault(); ev.stopPropagation();
  toast(x.dataset.mxn ? "MAX · " + x.dataset.mxn : "MAX");
}, true);
const ago = (ts) => { if (!ts) return "никогда"; const s = Date.now() / 1000 - ts; if (s < 3600) return Math.max(1, Math.round(s / 60)) + " мин назад"; if (s < 86400) return Math.round(s / 3600) + " ч назад"; return Math.round(s / 86400) + " дн. назад"; };
function usage(u, q, pre) {
  if (!(q > 0)) return '<div class="muted">' + fmtB(u) + " · без ограничения</div>";
  const p = pct(u, q);
  return '<div class="muted">' + (pre || "") + fmtB(u) + " из " + fmtB(q) + " (" + p + '%)</div><div class="bar"><i class="' + barCls(p) + '" style="width:' + p + '%"></i></div>';
}

function niceMax(v) {
  if (v <= 4) return 4;
  const p = Math.pow(10, Math.floor(Math.log10(v)));
  for (const k of [1, 2, 2.5, 5, 10]) if (k * p >= v) return k * p;
  return 10 * p;
}
const fmtN = (n) => (n >= 1000 ? (n / 1000).toFixed(n >= 10000 ? 0 : 1) + "k" : String(n));
let DISKXY = [], DISKPTS = [];
function diskChart(pts, total, days) {
  if (!pts || pts.length < 2) return "";
  const L = 0, W0 = 320, H = 60, t0 = pts[0][0], tl = pts[pts.length - 1][0] || t0 + 1;
  const vals = pts.map((p) => p[1]), lo = Math.min(...vals), hi = Math.max(...vals);
  const mx = Math.max(total || 0, hi) || 1;
  // Прогноз: до заполнения диска, но не дальше половины ширины графика
  const fd = days && total ? Math.min(days, Math.max(7, (tl - t0) / 86400)) : 0;
  const t1 = tl + fd * 86400, cur = vals[vals.length - 1];
  const xy = pts.map((p) => [L + ((p[0] - t0) / Math.max(1, t1 - t0)) * (W0 - L), H - (p[1] / mx) * (H - 6)]);
  const fv = fd ? cur + ((total - cur) / days) * fd : 0;
  const fy = H - (fv / mx) * (H - 6);
  const line = xy.map((p, i) => (i ? "L" : "M") + p[0].toFixed(1) + " " + p[1].toFixed(1)).join(" ");
  const dt = (ts) => { const d = new Date(ts * 1000); return String(d.getDate()).padStart(2, "0") + "." + String(d.getMonth() + 1).padStart(2, "0"); };
  const last = xy[xy.length - 1];
  DISKXY = xy; DISKPTS = pts;
  return '<svg class="scr" viewBox="0 0 ' + W0 + " " + (H + 14) + '" role="img" aria-label="Занято на диске">' +
    '<line id="dcur" x1="0" x2="0" y1="6" y2="' + H + '" stroke="var(--acc)" stroke-width="1" stroke-dasharray="2 2" opacity="0"/>' +
    '<line x1="0" x2="' + W0 + '" y1="6" y2="6" stroke="var(--line)" stroke-dasharray="3 3"/>' +
    '<text x="2" y="17" font-size="9" fill="var(--mute)">' + (total ? "диск " + e(fmtB(total)) : e(fmtB(mx))) + "</text>" +
    '<path d="' + line + " L" + last[0].toFixed(1) + " " + H + " L" + L + " " + H + ' Z" fill="var(--acc)" opacity=".12"/><path d="' + line + '" fill="none" stroke="var(--acc)" stroke-width="2"/>' +
    (fd ? '<path d="M' + last[0].toFixed(1) + " " + last[1].toFixed(1) + " L" + W0 + " " + fy.toFixed(1) + '" fill="none" stroke="' + (days < 30 ? "var(--bad)" : "var(--warn)") + '" stroke-width="2" stroke-dasharray="4 3"/>' +
      (fd >= days ? '<circle cx="' + (W0 - 3) + '" cy="' + fy.toFixed(1) + '" r="3" fill="var(--bad)"/>' : "") : "") +
    '<circle cx="' + last[0].toFixed(1) + '" cy="' + last[1].toFixed(1) + '" r="3" fill="var(--acc)"/>' +
    '<text x="2" y="' + (H + 12) + '" font-size="9" fill="var(--mute)">' + dt(t0) + "</text>" +
    '<text x="' + W0 + '" y="' + (H + 12) + '" font-size="9" text-anchor="end" fill="var(--mute)">' + dt(t1) + "</text></svg>" +
    '<div class="cd">Сейчас <b>' + e(fmtB(vals[vals.length - 1])) + "</b> · за период от " + e(fmtB(lo)) + " до " + e(fmtB(hi)) + "</div>";
}

// Что занимает диск: полоса и подписи
function diskParts(d) {
  const p = d.dparts, tot = d.disk.total;
  if (!p || !tot) return '<div class="muted" style="margin-top:8px">Что занимает место — посчитается в фоне, загляните через пару минут.</div>';
  const used = d.disk.used, other = Math.max(0, used - p.mail - p.cloud - p.docker - p.logs);
  const it = [["Почта", p.mail, "var(--in)"], ["Облако", p.cloud, "var(--acc2)"], ["Docker", p.docker, "var(--acc)"], ["Логи", p.logs, "var(--spam)"], ["Система", other, "var(--mute)"]].filter((x) => x[1] > 0);
  // Кольцо: доли почты, облака, Docker, логов и системы; в центре — сколько свободно
  const R = 38, C = 2 * Math.PI * R;
  let off = 0;
  const segs = it.map((x) => { const l = Math.max(0.6, (x[1] / tot) * C); const sg = '<circle class="dps" cx="50" cy="50" r="' + R + '" fill="none" stroke="' + x[2] + '" stroke-width="12" stroke-dasharray="' + Math.max(0, l - 1.2).toFixed(1) + " " + C.toFixed(1) + '" stroke-dashoffset="' + (-off).toFixed(1) + '" transform="rotate(-90 50 50)"><title>' + x[0] + ": " + e(fmtB(x[1])) + "</title></circle>"; off += l; return sg; }).join("");
  return '<div class="dpr"><div class="dprc"><svg viewBox="0 0 100 100"><circle cx="50" cy="50" r="' + R + '" fill="none" stroke="var(--line)" stroke-width="12"/>' + segs + '</svg><div class="dprt"><b>' + e(fmtB(Math.max(0, tot - used))) + "</b><span>свободно</span></div></div>" +
    '<div class="dprl">' + it.map((x) => '<div style="--c:' + x[2] + '"><i></i><span>' + x[0] + "</span><b>" + e(fmtB(x[1])) + "</b><em>" + Math.round((x[1] / tot) * 100) + "%</em></div>").join("") +
    '<div style="--c:var(--line)"><i></i><span>Свободно</span><b>' + e(fmtB(Math.max(0, tot - used))) + "</b><em>" + Math.round(((tot - used) / tot) * 100) + "%</em></div></div></div>";
}
// Прогноз места под графиком диска
function diskFc(d) {
  const p = d.diskh || [];
  let rate = 0;
  if (p.length >= 2) { const a = p[Math.max(0, p.length - 15)], b = p[p.length - 1]; if (b[0] > a[0]) rate = (b[1] - a[1]) / ((b[0] - a[0]) / 86400); }
  if (!d.disk.days) return '<div class="row"><span class="k">Прогноз</span><span class="v" style="color:var(--ok)">' + (rate > 0 ? "растёт медленно — места хватит надолго" : "рост не заметен") + "</span></div>";
  const end = new Date(Date.now() + d.disk.days * 86400000), col = d.disk.days < 30 ? "bad" : d.disk.days < 90 ? "warn" : "ok";
  return '<div class="row"><span class="k">Закончится</span><span class="v" style="color:var(--' + col + ')">через ~' + d.disk.days + " дн. (" + String(end.getDate()).padStart(2, "0") + "." + String(end.getMonth() + 1).padStart(2, "0") + "." + end.getFullYear() + ")</span></div>" +
    (rate > 0 ? '<div class="row"><span class="k">Растёт</span><span class="v">~' + e(fmtB(rate)) + " в день</span></div>" : "");
}
// Карточки «Обзора»: скрыть и поменять порядок
const DKN = { why: "Требует внимания", tiles: "Показатели", mail: "Письма", upd: "Обновления", rq: "Заявки", sec: "Безопасность", ev: "Последние события", sys: "Сервер", check: "Проверка", svc: "Службы", disk: "Место на диске" };
const DKD = Object.keys(DKN);
// Карточка, которой ещё не было в сохранённом порядке, встаёт после своей соседки по умолчанию, а не в конец
function dashOrder() {
  const o = ((PREF.dash && PREF.dash.o) || []).filter((k) => DKN[k]);
  DKD.forEach((k, i) => { if (o.includes(k)) return; const prev = DKD.slice(0, i).reverse().find((x) => o.includes(x)); o.splice(prev ? o.indexOf(prev) + 1 : 0, 0, k); });
  return o;
}
function applyDash(M) {
  const hid = new Set((PREF.dash && PREF.dash.h) || []);
  for (const k of dashOrder()) M.querySelectorAll(':scope > [data-dk="' + k + '"]').forEach((el) => (hid.has(k) ? el.remove() : M.appendChild(el)));
  const b = document.createElement("div");
  b.className = "btns"; b.style.justifyContent = "center";
  b.innerHTML = '<button class="sec" id="dcfg">' + ic("sliders") + "Настроить обзор</button>";
  M.appendChild(b);
  b.querySelector("#dcfg").onclick = dashCfg;
}
// Широкий экран: карточка, оставшаяся в ряду одна, растягивается на всю ширину — без пустой половины
function dashLone(M) {
  if (!wide()) return;
  const R = M.querySelector(":scope > .dmain") || M;
  const cs = [...R.children].filter((x) => x.dataset.dk && !["hp", "why", "tiles", "mail", "upd", "rq"].includes(x.dataset.dk));
  cs.forEach((x) => x.classList.remove("lone"));
  for (const x of cs) { const t = x.offsetTop; if (!cs.some((y) => y !== x && Math.abs(y.offsetTop - t) < 4)) x.classList.add("lone"); }
}
window.addEventListener("resize", () => { clearTimeout(dashLone.t); dashLone.t = setTimeout(() => { if (TAB === "dash" && $("#main")) dashLone($("#main")); }, 200); });
// Плотность админки: просторно или компактно — для всех её разделов на этом устройстве
const admDens = () => '<div class="lbl">Плотность админки</div><div class="seg fit">' + [["", "Просторно"], ["1", "Компактно"]].map(([k, t]) => '<button type="button" class="' + ((PREF.adn || "") === k ? "on" : "") + '" data-adn="' + k + '">' + t + "</button>").join("") + "</div>";
const admDensBind = (m) => m.querySelectorAll("[data-adn]").forEach((b) => (b.onclick = () => { PREF.adn = b.dataset.adn; savePrefs(); hap("s"); m.querySelectorAll("[data-adn]").forEach((x) => x.classList.toggle("on", x === b)); }));
function dashCfg() {
  let o = dashOrder();
  const hid = new Set((PREF.dash && PREF.dash.h) || []);
  const m = sheet("<h3>" + ic("sliders") + ' Настроить обзор</h3><p class="muted">Выключите ненужные карточки и расставьте остальные стрелками.</p>' + admDens() + wintSeg() + '<div id="dco"></div><div class="btns"><button id="dcs">' + ic("ok") + 'Готово</button><button class="sec" id="dcr">Как было</button></div>');
  const draw = () => {
    m.querySelector("#dco").innerHTML = o.map((k, i) => '<div class="dco' + (hid.has(k) ? " off" : "") + '"><label><input type="checkbox" data-dh="' + k + '"' + (hid.has(k) ? "" : " checked") + "><span>" + e(DKN[k]) + "</span></label>" +
      '<button class="sec" data-du="' + i + '"' + (i ? "" : " disabled") + ' aria-label="Выше">▲</button><button class="sec" data-dd="' + i + '"' + (i < o.length - 1 ? "" : " disabled") + ' aria-label="Ниже">▼</button></div>').join("");
    m.querySelectorAll("[data-dh]").forEach((c) => (c.onchange = () => { if (c.checked) hid.delete(c.dataset.dh); else hid.add(c.dataset.dh); draw(); }));
    m.querySelectorAll("[data-du]").forEach((b) => (b.onclick = () => { const i = +b.dataset.du; [o[i - 1], o[i]] = [o[i], o[i - 1]]; hap("s"); draw(); }));
    m.querySelectorAll("[data-dd]").forEach((b) => (b.onclick = () => { const i = +b.dataset.dd; [o[i + 1], o[i]] = [o[i], o[i + 1]]; hap("s"); draw(); }));
  };
  draw();
  admDensBind(m);
  wintBind(m);
  m.querySelector("#dcs").onclick = () => { PREF.dash = { o: o, h: [...hid] }; savePrefs(); m.close(); vDash().catch(fail); };
  m.querySelector("#dcr").onclick = () => { delete PREF.dash; savePrefs(); m.close(); vDash().catch(fail); };
}
