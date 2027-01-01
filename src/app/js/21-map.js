// ---------- «Входы»: карта мира с границами стран (контуры — 21-world.js) — откуда заходят и откуда подбирают пароль
// Центры стран: код, долгота и широта, по 2 знака
const WCC = "ADi59jAEnfejAFolbvAGbtgdAIbpg2ALk09wAMmha4AOjro9ARbhueAS0xosATje86AUvfrrAWb0hlAXjz4sAZmra4BAjr93BBc1heBDr0ejBEig7cBFhthnBGki9gBHn1dyBIkzluBJi8idBLbpg5BMbjcaBNtgjqBObjpfBRconvBSa7ebBTr1dlBWkdqwBYks6kBZ94gcCA9i7sCDkdlqCFk1j6CGjil6CHit8eCIhfiwCK21qnCLawttCMj9jfCNsdb4COapjwCR9li9CUa4f5CVfmgwCWb3hoCYlabkCZjj7lDEj178DJm9hsDKix5uDMbvgtDOayfvDZi9deECa6lcEEkk57EGkzduEHgsegERlvgtEShna3ETlyimFIkm3mFJzsppFKc4yuFMxtj3FOhb49FRi88cGAj6l3GBhq6hGDbuhpGEmc9mGGhq7oGHhvitGLdv0wGMgghcGNgwi5GQj1kjGRk9acGSeczjGT8ygqGUwghcGWgihpGYc3jnHKteexHMpcz7HN9cgzHRjn8tHTaqfvHUjx8aIDtel0IEh66oILlhciIMhj6eINpyesIOp8mxIQmdc3IRnfc7ISg53iITj799JEhs7qJMa9g2JOlockJPvsb4KElrksKGpg9tKHshhjKI29kgKMmbo2KNbqgaKPupa6KRurb5KWmrd2KY9vfrKZoq80LAsdfzLBllbuLCbwh8LIiy8aLKq2iwLRh2j7LSktswLTkd63LUil7lLVkh5oLYjsdpMAh5cxMCiq97MDku8aMEjx9gMFbpg3MGmoq5MHz3j1MKk59sMLhngaMMrnf9MNsa8dMOtcezMPwkgvMRgyfiMSbsggMTjfbbMUnrqeMVpcjtMWlfoiMX7reiMYtgjzMZljplNAjpqwNCyjqoNEixg9NFyssrNGitidNI9ihiNLik6xNOiz4kNPqdddNRyol3NU10q2NZz1wrOMnlffPA9zinPEaknePF32ppPGwemqPHu4goPKoxcwPLjx6yPMcd8cPN56rhPRbcg2PSlicdPTh7aaPWvgixPYc5r6QAn4e5ROkh8nRSk292RUmh61RWkzlhSAmgehSBy0njSCnjm7SDkzgnSEjo43SGsdklSHhfp8SIjh8kSKjy7vSLgtinSMj895SNgjh3SOmkjoSRcejuSSl0izSTinkwSV94h9SXbpg3SYlubjSZl5s2TCatf3TDjvguTFoxy6TGi3inTHs3gwTJp3alTLuknbTMnxagTNiybsTO0hqmTRljahTTbvi5TWu3ekTZlhmmUAl47rUGl8klUS8tahUYcetrUZob9qVAj89pVCbvheVEbdj1VGbjg0VIbjg6VNsmghVUyop1WF07osWS0romXKk39iYEmrgoZAkisqZMkrokZWkzq1";
const GMW = 12000, GMT = 1150, GMB = 7750; // ширина мира и видимые края: север без пустого льда, юг без Антарктиды
const gmXY = (lo, la) => { const y = (l) => Math.log(Math.tan(Math.PI / 4 + (l * Math.PI) / 360)); return [(((lo < -169 ? lo + 360 : lo) + 169) / 360) * GMW, ((y(83.7) - y(la)) / (2 * Math.PI)) * GMW]; };
let GMC = null, GMP = null, GMV = null; // центры, контуры, где остановился просмотр
const ccXY = (cc) => { if (!GMC) { GMC = {}; for (const k of WCC.matchAll(/([A-Z]{2})(..)(..)/g)) GMC[k[1]] = gmXY((parseInt(k[2], 36) / 1295) * 360 - 180, 78.1 - (parseInt(k[3], 36) / 1295) * 47 * 2.857); } return GMC[cc] || null; };
function gmPaths() {
  if (GMP) return GMP;
  let s = WAS, i = 0; const num = () => { const a = WAB.indexOf(s[i++]); return a < 60 ? a : 60 + (a - 60) * 84 + WAB.indexOf(s[i++]); }, zz = (n) => (n & 1 ? -(n + 1) / 2 : n / 2);
  const A = [], own = [], C = {}; let line = "";
  while (i < s.length) { let n = num(), x = num() * 60 + num(), y = num() * 60 + num(); const l = [[x, y]]; while (n--) { x += zz(num()); y += zz(num()); l.push([x, y]); } A.push(l); }
  s = WCS; i = 0;
  while (i < s.length) {
    const cc = s.slice(i, i + 2); i += 2; let d = "";
    for (let r = num(); r--;) { const p = []; for (let n = num(); n--;) { const k = zz(num()), j = k < 0 ? ~k : k; (own[j] = own[j] || new Set()).add(cc); p.push(...(k < 0 ? A[j].slice().reverse() : A[j])); } d += "M" + p.join(" ") + "z"; }
    C[cc] = d;
  }
  own.forEach((o, k) => { if (o.size > 1) line += "M" + A[k].join(" "); });
  return (GMP = { C: C, line: line });
}
function gmData(d) {
  const P = {}, add = (x, k) => { if (x.inn || !ccXY(x.cc)) return; const o = P[x.cc] || (P[x.cc] = { cc: x.cc, cn: ccName(x) || x.cc, ok: 0, bad: 0, nw: 0, ts: 0 }); o[k] += x.n; if (x.nw) o.nw = 1; if (k === "ok") o.ts = Math.max(o.ts, x.ts || 0); };
  (d.list || []).forEach((x) => add(x, "ok")); (d.fails || []).forEach((x) => add(x, "bad"));
  return Object.values(P).sort((a, b) => b.ok + b.bad - a.ok - a.bad);
}
function lgMap(d) {
  const L = gmData(d); if (!L.length) return "";
  const W = gmPaths(), by = {}; L.forEach((o) => { by[o.cc] = o; });
  const R = (n) => Math.round(10 + Math.min(12, Math.log10(n) * 5)), num = (n) => (n > 999 ? Math.round(n / 1000) + "k" : n);
  const c = (k, n, x) => '<circle class="' + k + '" cx="' + x + '" r="' + R(n) + '"/><text x="' + x + '" y="4">' + num(n) + "</text>";
  const dot = (o) => {
    const two = o.ok && o.bad, a = R(o.ok || 1), b = R(o.bad || 1), k = o.nw ? "n" : "g";
    return '<g class="gmd" data-wm="' + o.cc + '" data-h="' + Math.max(o.ok ? a : 0, o.bad ? b : 0) + '">' + (o.ok && Date.now() / 1000 - o.ts < 900 ? '<circle class="gmo ' + k + '" cx="' + (two ? -b : 0) + '" r="' + a + '"/>' : "") +
      (o.bad ? c("b", o.bad, two ? a : 0) : "") + (o.ok ? c(k, o.ok, two ? -b : 0) : "") + '<text class="gmn" y="' + (Math.max(o.ok ? a : 0, o.bad ? b : 0) + 14) + '">' + e(o.cn) + "</text></g>";
  };
  const row = (o) => '<button type="button" class="wmrw" data-wr="' + o.cc + '">' + flagCc(o.cc) + "<span>" + e(o.cn) + "</span>" + (o.ok ? '<em class="g">' + o.ok + "</em>" : "") + (o.bad ? '<em class="b">' + o.bad + "</em>" : "") + "</button>";
  const land = Object.keys(W.C).map((k) => '<path data-gc="' + k + '"' + (by[k] ? ' class="' + (by[k].ok ? (by[k].nw ? "n" : "g") : "b") + '"' : "") + ' d="' + W.C[k] + '"/>').join("");
  const rows = '<div class="wmrs">' + L.slice(0, 8).map(row).join("") + "</div>", fold = !wide();
  // Телефон: сначала страны списком, карта — по кнопке
  return '<div class="wmp' + (fold ? " fold" : "") + '">' + (fold ? rows + '<details class="gmdt"' + (lgMap.on ? " open" : "") + "><summary>" + ic("globe") + "<span>Карта</span>" + ic("chev", "chev") + "</summary>" : "") + '<div class="gmp"><svg viewBox="0 ' + GMT + " " + GMW + " " + (GMB - GMT) + '" preserveAspectRatio="xMidYMid slice" role="img" aria-label="Карта: откуда входят"><g class="gml">' + land + '</g><path class="gmb" d="' + W.line + '"/><path class="gms"/>' + L.slice().reverse().map(dot).join("") + "</svg>" +
    '<div class="gmz"><button type="button" data-gz="in" aria-label="Приблизить карту">+</button><button type="button" data-gz="out" aria-label="Отдалить карту">−</button><button type="button" data-gz="all" aria-label="Весь мир">' + ic("globe") + '</button><button type="button" data-gz="fit" aria-label="К местам входов">' + ic("pin") + '</button></div><div class="gmt" hidden></div></div>' +
    '<div class="wmk">' + (L.some((o) => o.ok && !o.nw) ? '<span class="g">входы</span>' : "") + (L.some((o) => o.ok && o.nw) ? '<span class="n">новое место</span>' : "") + (L.some((o) => o.bad) ? '<span class="b">неудачные попытки</span>' : "") + "</div>" + (fold ? "</details>" : rows) + "</div>";
}
function lgMapBind(box, d) {
  const root = box.querySelector(".gmp"); if (!root) return;
  // Карта свёрнута — рисуем, когда откроют; страна из списка открывает её сама
  const dt = root.closest(".gmdt");
  if (dt) dt.addEventListener("toggle", () => { lgMap.on = dt.open; });
  if (dt && !dt.open) {
    dt.addEventListener("toggle", () => lgMapBind(box, d), { once: true });
    box.querySelectorAll("[data-wr]").forEach((b) => (b.onclick = () => { dt.addEventListener("toggle", () => setTimeout(() => { b.click(); root.scrollIntoView({ block: "center", behavior: "smooth" }); }, 30), { once: true }); dt.open = true; }));
    return;
  }
  const svg = root.querySelector("svg"), tip = root.querySelector(".gmt"), dots = [...root.querySelectorAll(".gmd")], L = gmData(d), by = {}; L.forEach((o) => { by[o.cc] = o; });
  const pts = L.map((o) => ccXY(o.cc)), H = GMB - GMT, still = () => document.documentElement.classList.contains("still") || matchMedia("(prefers-reduced-motion:reduce)").matches;
  let v = null, sel = "", raf = 0, moved = !!GMV; // moved — человек сам двигал карту, дальше кадр не подбираем
  const asp = () => (root.clientWidth || 1000) / (root.clientHeight || 440);
  // Вид — центр и ширина; за края мира не уезжаем
  const lim = (n) => { const w = Math.max(700, Math.min(Math.max(GMW, H * asp()), n.w)), h = w / asp(); return { w: w, x: w >= GMW ? GMW / 2 : Math.max(w / 2, Math.min(GMW - w / 2, n.x)), y: h >= H ? GMT + H / 2 : Math.max(GMT + h / 2, Math.min(GMB - h / 2, n.y)) }; };
  const show = (n) => {
    v = lim(n); if (moved) GMV = v; const h = v.w / asp(), k = v.w / (root.clientWidth || 1000), used = [];
    svg.setAttribute("viewBox", [v.x - v.w / 2, v.y - h / 2, v.w, h].map((x) => x.toFixed(1)).join(" "));
    // Точки и подписи — всегда одного размера; подпись не уходит за край и прячется, если налезает на соседей
    dots.forEach((g) => { const p = ccXY(g.dataset.wm); g.setAttribute("transform", "translate(" + p.map((x) => x.toFixed(1)).join(" ") + ") scale(" + k.toFixed(3) + ")"); const r = Number(g.dataset.h); used.push([p[0] / k - r, p[1] / k - r, p[0] / k + r, p[1] / k + r]); });
    dots.slice().reverse().forEach((g) => { const p = ccXY(g.dataset.wm), t = g.querySelector(".gmn"), r = Number(g.dataset.h), w = t.textContent.length * 3.6 + 3, sx = (p[0] - v.x + v.w / 2) / k, sy = (p[1] - v.y + h / 2) / k + r, R = (root.clientWidth || 1000) - (sy < 196 ? 54 : 4), dx = sx < 0 || sx > R ? 0 : Math.max(w + 4 - sx, Math.min(0, R - w - sx)), b = [p[0] / k + dx - w, p[1] / k + r + 3, p[0] / k + dx + w, p[1] / k + r + 17], hit = used.some((u) => u[0] < b[2] && u[2] > b[0] && u[1] < b[3] && u[3] > b[1]); t.setAttribute("x", dx.toFixed(0)); t.classList.toggle("off", hit); if (!hit) used.push(b); });
  };
  const fly = (n) => {
    cancelAnimationFrame(raf); n = lim(n); if (!v || still()) return show(n);
    const a = v, t0 = performance.now(), st = (t) => { if (!svg.isConnected) return; const q = Math.min(1, (t - t0) / 420), s = 1 - (1 - q) ** 3; show({ w: a.w * (n.w / a.w) ** s, x: a.x + (n.x - a.x) * s, y: a.y + (n.y - a.y) * s }); if (q < 1) raf = requestAnimationFrame(st); };
    raf = requestAnimationFrame(st);
  };
  // Все точки в кадре; справа место под кнопки, снизу — под подпись
  const fit = () => {
    const X = pts.map((p) => p[0]), Y = pts.map((p) => p[1]), a = Math.min(...X), b = Math.max(...X), c = Math.min(...Y), f = Math.max(...Y), px = root.clientWidth || 1000, py = root.clientHeight || 440;
    const w = Math.max(2000, ((b - a) * px) / Math.max(120, px - 190), ((f - c) * px) / Math.max(100, py - 100)), k = w / px;
    return { x: (a + b) / 2 + 36 * k, y: (c + f) / 2 + 6 * k, w: w };
  };
  const pick = (cc, go) => {
    sel = cc; box.querySelectorAll("[data-wm],[data-wr],[data-gc]").forEach((x) => x.classList.toggle("on", !!cc && (x.dataset.wm || x.dataset.wr || x.dataset.gc) === cc));
    svg.querySelector(".gms").setAttribute("d", (cc && gmPaths().C[cc]) || ""); tip.hidden = !cc; if (!cc) return;
    const o = by[cc]; tip.innerHTML = flagCc(cc) + "<div><b>" + e(o ? o.cn : ccName({ cc: cc }) || cc) + "</b>" + (o ? (o.ok ? "<span>" + o.ok + " " + plural(o.ok, "вход", "входа", "входов") + " · последний " + ago(o.ts) + "</span>" : "") + (o.bad ? '<span class="b">' + o.bad + " " + plural(o.bad, "неудачная попытка", "неудачные попытки", "неудачных попыток") + "</span>" : "") : "<span>Отсюда не входили</span>") + "</div>";
    if (go) { moved = true; const p = ccXY(cc); fly({ x: p[0], y: p[1], w: Math.min(v.w, 2400) }); }
  };
  show(GMV || fit());
  box.querySelectorAll("[data-wr]").forEach((b) => { b.onclick = () => { hap("s"); const on = sel === b.dataset.wr; pick(on ? "" : b.dataset.wr, !on); if (on) { moved = false; GMV = null; fly(fit()); } }; });
  root.querySelectorAll("[data-gz]").forEach((b) => { b.onclick = () => { hap("s"); const z = b.dataset.gz; moved = z !== "fit"; if (!moved) GMV = null; fly(z === "fit" ? fit() : z === "all" ? { x: 0, y: 0, w: 1e6 } : { x: v.x, y: v.y, w: v.w * (z === "in" ? 0.55 : 1.8) }); }; });
  // Тащим одним пальцем вбок или мышью, двумя пальцами — ещё и приближаем; прокрутка страницы остаётся
  const F = new Map(); let mv = 0;
  const mid = () => { const l = [...F.values()], n = l.length; return { x: l.reduce((a, p) => a + p[0], 0) / n, y: l.reduce((a, p) => a + p[1], 0) / n, d: n > 1 ? Math.hypot(l[0][0] - l[1][0], l[0][1] - l[1][1]) : 0 }; };
  const at = (m, w) => { const r = root.getBoundingClientRect(), k = v.w / r.width; const ux = v.x + (m.x - r.left - r.width / 2) * k, uy = v.y + (m.y - r.top - r.height / 2) * k; return { w: w, x: ux - (m.x - r.left - r.width / 2) * (w / r.width), y: uy - (m.y - r.top - r.height / 2) * (w / r.width) }; };
  svg.onpointerdown = (ev) => { if (ev.button) return; if (!F.size) mv = 0; F.set(ev.pointerId, [ev.clientX, ev.clientY]); cancelAnimationFrame(raf); };
  svg.onpointermove = (ev) => {
    if (!F.has(ev.pointerId)) return; const a = mid(); F.set(ev.pointerId, [ev.clientX, ev.clientY]); const b = mid(), k = v.w / root.clientWidth; mv += Math.abs(b.x - a.x) + Math.abs(b.y - a.y) + Math.abs(b.d - a.d);
    if (mv < 6) return; moved = true; if (!svg.hasPointerCapture(ev.pointerId)) svg.setPointerCapture(ev.pointerId);
    show({ w: v.w, x: v.x - (b.x - a.x) * k, y: v.y - (b.y - a.y) * k }); if (a.d && b.d) show(at(b, (v.w * a.d) / b.d));
  };
  svg.onpointerup = svg.onpointercancel = (ev) => F.delete(ev.pointerId);
  svg.onpointerleave = (ev) => { if (!svg.hasPointerCapture(ev.pointerId)) F.delete(ev.pointerId); };
  svg.onclick = (ev) => { if (mv >= 6) return; const t = ev.target.closest("[data-wm],[data-gc]"), cc = t ? t.dataset.wm || t.dataset.gc : ""; pick(cc === sel ? "" : cc); };
  svg.ondblclick = (ev) => { moved = true; fly(at({ x: ev.clientX, y: ev.clientY }, v.w * 0.55)); };
  // Колёсико крутит страницу; с Ctrl и щипком на тачпаде — приближает карту
  root.addEventListener("wheel", (ev) => { if (!ev.ctrlKey) return; ev.preventDefault(); moved = true; cancelAnimationFrame(raf); show(at({ x: ev.clientX, y: ev.clientY }, v.w * Math.exp(Math.max(-60, Math.min(60, ev.deltaY)) * 0.008))); }, { passive: false });
  if (window.ResizeObserver) { let w0 = root.clientWidth; new ResizeObserver(() => { if (root.clientWidth && root.clientWidth !== w0) { w0 = root.clientWidth; cancelAnimationFrame(raf); show(moved ? v : fit()); } }).observe(root); }
}
