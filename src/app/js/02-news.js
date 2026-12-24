// Новости. Разметка внутри строки — как в боте: **жирный**, __курсив__, ~~зачёркнутый~~, `код`, [текст](https://…)
function nmd(t) {
  return e(t).replace(/\[([^\]\n]+)\]\((https:\/\/[^)\s"]+)\)/g, '<a href="$2" target="_blank" rel="noopener">$1</a>')
    .replace(/(^|[\s(])(https:\/\/[^\s<]+[^\s<.,;:!?)])/g, '$1<a href="$2" target="_blank" rel="noopener">$2</a>')
    .replace(/\*\*([^*\n]+)\*\*/g, "<b>$1</b>").replace(/__([^_\n]+)__/g, "<i>$1</i>").replace(/~~([^~\n]+)~~/g, "<s>$1</s>").replace(/`([^`\n]+)`/g, "<code>$1</code>");
}
// Ссылки в новостях — через MAX, чтобы открывались и внутри мини-приложения; в редакторе ссылка — просто текст
document.addEventListener("click", (ev) => {
  const t = ev.target.closest ? ev.target : null; if (!t) return;
  const a = t.closest(".mxm a, .nzt a"); if (a) { ev.preventDefault(); if (!a.closest("[contenteditable]")) openLink(a.href); return; }
  const b = t.closest(".nzb[data-ng]"); if (b && !b.closest("[data-nopv], [contenteditable]")) { ev.preventDefault(); ev.stopPropagation(); const n = b.closest("[data-nw]"); nwGo(b.dataset.ng, n ? n.dataset.nw : ""); }
});
// Заголовок новости — простым текстом: разметка (**жирный**, _курсив_) в нём не нужна
const newsT = (t) => String(t || "").replace(/\*\*|__|~~|`/g, "").replace(/(^|\s)[*_](\S[^*_]*\S|\S)[*_](?=\s|$)/g, "$1$2").trim();
// Вид новости: [название, значок, рисунок обложки, значок в MAX]; цвет — классом nzk-…
const NWK = { "": ["Новость", "news", "📣", "📣"], upd: ["Обновление", "refresh", "🚀", "🆕"], work: ["Работы", "sliders", "🛠️", "🛠"], warn: ["Важно", "shield", "⚠️", "⚠️"], fest: ["Праздник", "gift", "🎉", "🎉"] };
const nwk = (n) => NWK[n.k || ""] || NWK[""];
// Куда ведёт кнопка новости: ключ → [название раздела, переход]
const NWGO = {
  mail: ["Почта", () => mailsPage()], compose: ["Новое письмо", () => compose({})], prof: ["Профиль", () => nwTab("prof", "me")], sec: ["Безопасность", () => nwTab("prof", "sec")],
  notif: ["Уведомления и автоответ", () => nwTab("prof", "ntf")], look: ["Вид и темы", () => nwTab("prof", "look")], setup: ["Настройка на устройстве", () => nwTab("setup")],
  rules: ["Правила для писем", () => rulesSheet()], book: ["Контакты", () => bookSheet()], subs: ["Мои рассылки", () => subsPage()], help: ["Помощь", () => askAdmin()],
};
async function nwTab(t, pane) { if (pane) PFTAB = pane; if (admMode()) setMode(""); await go(t); }
function nwGo(to, id) {
  hap("s");
  if (id) nwAct(id, "c");
  if (/^https:\/\//.test(to)) return openLink(to);
  if (!NWGO[to]) return;
  document.querySelectorAll(".page, .modal").forEach((p) => p.close && p.close(true));
  Promise.resolve().then(NWGO[to][1]).catch(fail);
}
// Отметки: v — открыл, c — нажал кнопку, r — реакция. Просмотр глазами пользователя ничего не отмечает
const nwAct = (id, op, v) => (PREVIEW || !id ? Promise.resolve(null) : call("newsact", { id: id, op: op, v: v || "" }).catch((x) => { if (op === "r") throw x; return null; }));

// Текст новости по блокам: «## » — раздел, «- » — список, «> » — плашка, «---» — черта, ![](картинка), [[Кнопка|куда]]
const NWIMG = /^!\[[^\]]*\]\((img\/nw-[0-9a-f]{24}\.(?:jpg|png))\)\s*$/, NWBTN = /^\[\[([^\]|]+)\|([^\]|\s]+)\]\]\s*$/;
function nwBlocks(t) {
  const out = []; let gap = true;
  String(t || "").replace(/\r/g, "").split("\n").forEach((l) => {
    let m; const last = gap ? null : out[out.length - 1];
    const add = (b) => { out.push(b); gap = false; };
    if (!l.trim()) { gap = true; return; }
    if ((m = /^#{2,3} (.+)/.exec(l))) add({ k: "h", t: m[1].replace(/\*\*/g, "") });
    else if ((m = NWIMG.exec(l))) add({ k: "img", u: m[1] });
    else if ((m = NWBTN.exec(l))) add({ k: "btn", t: m[1], g: m[2] });
    else if (/^-{3,}\s*$/.test(l)) add({ k: "hr" });
    else if ((m = /^> ?(.*)/.exec(l))) { if (last && last.k === "q") last.l.push(m[1]); else add({ k: "q", l: [m[1]] }); }
    else if ((m = /^[-*•] (.*)/.exec(l))) { if (last && last.k === "ul") last.l.push(m[1]); else add({ k: "ul", l: [m[1]] }); }
    else if (last && last.k === "p") last.l.push(l);
    else add({ k: "p", l: [l] });
  });
  return out;
}
const nwBtnOk = (g) => /^https:\/\/\S+$/.test(g) || !!NWGO[g];
// ed — для редактора: картинки и кнопки цельные, с крестиком
function nwBody(t, ed) {
  const x = ed ? '<button type="button" class="nzdel" aria-label="Убрать" title="Убрать">' + ic("x") + "</button>" : "";
  return nwBlocks(t).map((b) => b.k === "h" ? "<h3>" + nmd(b.t) + "</h3>"
    : b.k === "img" ? '<figure data-img="' + b.u + '"' + (ed ? ' contenteditable="false"' : "") + '><img src="' + b.u + '" alt="" loading="lazy">' + x + "</figure>"
      : b.k === "btn" ? (nwBtnOk(b.g) || ed ? '<div class="nzbw" data-t="' + e(b.t) + '" data-g="' + e(b.g) + '"' + (ed ? ' contenteditable="false"' : "") + '><button type="button" class="nzb" data-ng="' + e(b.g) + '">' + e(b.t) + ic("chev") + "</button>" + x + "</div>" : "")
        : b.k === "hr" ? "<hr>" : b.k === "q" ? "<blockquote>" + b.l.map(nmd).join("<br>") + "</blockquote>"
          : b.k === "ul" ? "<ul>" + b.l.map((l) => "<li>" + nmd(l) + "</li>").join("") + "</ul>" : "<p>" + b.l.map(nmd).join("<br>") + "</p>").join("");
}
// Первые слова новости простым текстом — для строки ленты и закреплённой карточки
const nwLead = (t) => { const l = nwBlocks(t), p = l.filter((b) => b.k === "p"); return (p.length ? p : l.filter((b) => b.k === "ul" || b.k === "q")).map((b) => b.l.join(b.k === "ul" ? "; " : " ")).join(" ").replace(/\[([^\]]+)\]\([^)]+\)/g, "$1").replace(/\*\*|__|~~|`/g, "").slice(0, 220); };
const nwImg = (cv) => (/^img\/nw-[0-9a-f]{24}\.(jpg|png)$/.test(cv || "") ? cv : "");
const nwEmo = (n) => (n.cv && !nwImg(n.cv) ? n.cv : nwk(n)[2]);
const nwCls = (n) => "nzk-" + (NWK[n.k || ""] && n.k ? n.k : "any");
const nwBadge = (n) => '<span class="nzkb">' + ic(nwk(n)[1]) + nwk(n)[0] + "</span>";
const nwCover = (n) => { const u = nwImg(n.cv), em = e(nwEmo(n)); return '<div class="nzcv' + (u ? " cvp" : "") + '">' + (u ? '<img src="' + u + '" alt="">' : '<i aria-hidden="true">' + em + '</i><i aria-hidden="true">' + em + '</i><span aria-hidden="true">' + em + "</span>") + nwBadge(n) + "</div>"; };
const NWRX = [["up", "👍", "Полезно"], ["heart", "❤️", "Нравится"], ["party", "🎉", "Ура"]];
const nwRx = (n) => '<div class="nzr">' + NWRX.map((x) => '<button type="button" data-rx="' + x[0] + '" class="' + (n.my === x[0] ? "on" : "") + '" aria-pressed="' + (n.my === x[0]) + '" aria-label="' + x[2] + '" title="' + x[2] + '"><span>' + x[1] + "</span>" + ((n.rx || {})[x[0]] ? "<b>" + n.rx[x[0]] + "</b>" : "") + "</button>").join("") + "</div>";
const nwDate = (ts) => { const d = new Date(ts * 1000), y = d.getFullYear(); return d.getDate() + " " + MONG[d.getMonth()] + (y === new Date().getFullYear() ? "" : " " + y); };
// Новость целиком: обложка, заголовок, текст блоками, реакции. o.fold — кнопка «Свернуть», o.pv — просмотр в редакторе
function newsItem(n, o) {
  o = o || {};
  return '<article class="nza card ' + nwCls(n) + '" data-nw="' + e(n.id || "") + '"' + (o.pv ? " data-nopv" : "") + ">" + nwCover(n) + '<div class="nzin"><h1 data-noen>' + e(newsT(n.t)) + '</h1><div class="nzmt"><span>' + nwDate(n.ts) + "</span>" + (n.ed ? "<span>изменено</span>" : "") + (n.pin ? "<span>" + ic("star") + "закреплено</span>" : "") + "</div>" +
    '<div class="nzt" data-noen>' + nwBody(n.b) + '</div><div class="nzf">' + nwRx(n) + (o.fold ? '<button type="button" class="sec nzup">' + ic("chev") + "Свернуть</button>" : "") + "</div></div></article>";
}
const newsRow = (n, nu) => '<button type="button" class="card nzrow ' + nwCls(n) + (nu ? " new" : "") + '" data-nwo="' + e(n.id) + '" aria-expanded="false"><span class="nzi">' + (nwImg(n.cv) ? '<img src="' + nwImg(n.cv) + '" alt="" loading="lazy">' : e(nwEmo(n))) + '</span><span class="t"><b data-noen>' + e(newsT(n.t)) + "</b><small>" + nwk(n)[0] + " · " + nwDate(n.ts) + (n.pin ? " · закреплено" : "") + "</small></span>" + (nu ? '<i class="nzdot" title="Не прочитано"></i>' : "") + ic("chev") + "</button>";
// Лента: свежая (или открытая по ссылке) — целиком, остальные — строками с датой; непрочитанные — с точкой
async function newsPage(id) {
  const pg = page('<div id="nwl" class="nzl"><div class="sk" style="height:220px"></div><div class="sk" style="height:60px"></div></div>', "Новости"), L = pg.querySelector("#nwl");
  let l;
  try { l = (await call("news")).news || []; } catch (x) { L.innerHTML = errBox(x.message); L.querySelector("#rt").onclick = () => { pg.close(true); newsPage(id); }; return; }
  if (!l.length) { L.innerHTML = '<div class="card">' + empty("news", "Новостей пока нет", "Здесь появятся объявления администратора.", "", "empty-news") + "</div>"; return; }
  // Прочитанное до появления отметок на сервере помнит это устройство: та новость и всё, что старше
  const newest = l[0], li = l.findIndex((n) => n.id === sget(LS, "jm_news_seen")), old = Date.now() / 1000 - 30 * 86400;
  l.forEach((n, i) => { n.nu = !n.seen && !(li >= 0 && i >= li) && n.ts > old; });
  l = l.filter((n) => n.pin).concat(l.filter((n) => !n.pin));
  const seen = (n) => {
    if (!n.seen) nwAct(n.id, "v");
    n.seen = true; n.nu = false;
    if (n.id === newest.id) sset(LS, "jm_news_seen", n.id);
    if (!l.some((x) => x.nu)) { const p = document.querySelector("#mynews .pill"); if (p) p.remove(); }
  };
  const find = (el) => l.find((n) => n.id === el);
  const draw = (el, n, open) => {
    const t = document.createElement("template"); t.innerHTML = open ? newsItem(n, { fold: l.length > 1 }) : newsRow(n, n.nu);
    const x = t.content.firstChild; el.replaceWith(x); return x;
  };
  const first = l.find((n) => n.id === id) || l[0];
  L.innerHTML = l.map((n) => (n === first ? newsItem(n, { fold: l.length > 1 }) : newsRow(n, n.nu))).join("");
  seen(first);
  if (first !== l[0]) L.querySelector(".nza").scrollIntoView({ block: "start" });
  L.addEventListener("click", async (ev) => {
    const o = ev.target.closest("[data-nwo]"), up = ev.target.closest(".nzup"), rb = ev.target.closest("[data-rx]");
    if (o) { const n = find(o.dataset.nwo); hap("s"); seen(n); const a = draw(o, n, true); a.classList.add("in"); return; }
    if (up) { const a = up.closest(".nza"); hap("s"); const r = draw(a, find(a.dataset.nw), false); r.scrollIntoView({ block: "nearest" }); r.focus({ preventScroll: true }); return; }
    if (rb) {
      if (PREVIEW) return toast(NOPV, true);
      const a = rb.closest(".nza"), n = find(a.dataset.nw), v = n.my === rb.dataset.rx ? "" : rb.dataset.rx, was = { my: n.my, rx: n.rx };
      const show = () => { a.querySelector(".nzr").outerHTML = nwRx(n); };
      // Сразу на экране, потом — ответ сервера
      n.rx = Object.assign({}, n.rx); if (n.my) n.rx[n.my] = Math.max(0, (n.rx[n.my] || 1) - 1); if (v) n.rx[v] = (n.rx[v] || 0) + 1;
      n.my = v; hap("i", "light"); show();
      if (v) { const b = a.querySelector('[data-rx="' + v + '"]'); if (b) { b.classList.add("pop"); b.focus({ preventScroll: true }); } }
      try { const r = await nwAct(n.id, "r", v); if (r && r.rx) { n.rx = r.rx; n.my = r.my; } } catch (x) { Object.assign(n, was); show(); fail(x); }
    }
  });
}
// Новость на «Моём ящике»: закреплённая — карточкой над лентой ящиков, обычная — одной строкой
function nwHome(n, un) {
  if (!n || sget(LS, "jm_news_hide") === String(n.id)) return "";
  const nu = !n.seen && sget(LS, "jm_news_seen") !== n.id, x = '<button class="ib nwx" id="nwx" title="Скрыть до следующей новости" aria-label="Скрыть новость">' + ic("x") + "</button>";
  const pill = nu ? '<span class="pill">' + (un > 1 ? un + " " + plural(un, "новая", "новые", "новых") : "новое") + "</span>" : "";
  const when = "<small>" + mtime(new Date(n.ts * 1000).toISOString()) + "</small>", u = nwImg(n.cv);
  if (!n.pin) return '<div class="card nwc1 ' + nwCls(n) + '" id="mynews" role="link" tabindex="0"><span class="nwi1">' + ic(nwk(n)[1]) + '</span><span class="t"><b data-noen>' + e(newsT(n.t)) + "</b>" + pill + when + '</span><span class="nwgo">' + ic("chev") + "</span>" + x + "</div>";
  const bt = nwBlocks(n.b).find((b) => b.k === "btn" && nwBtnOk(b.g));
  return '<div class="card nzpin ' + nwCls(n) + '" id="mynews" role="link" tabindex="0" data-nw="' + e(n.id) + '"><span class="nzi">' + (u ? '<img src="' + u + '" alt="">' : e(nwEmo(n))) + '</span><div class="t"><div class="nzph">' + nwBadge(n) + when + pill + "</div><b data-noen>" + e(newsT(n.t)) + "</b><p data-noen>" + e(nwLead(n.b)) + '</p></div><div class="nzpa">' + (bt ? '<button type="button" class="nzb" data-noen data-ng="' + e(bt.g) + '">' + e(bt.t) + ic("chev") + "</button>" : '<span class="nzb gh">Подробнее' + ic("chev") + "</span>") + "</div>" + x + "</div>";
}
