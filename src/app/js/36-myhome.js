// ---------- «Мой ящик»: приветствие, действия в строках писем, «Ждут ответа», место по папкам, живое обновление
const WDN = ["воскресенье", "понедельник", "вторник", "среда", "четверг", "пятница", "суббота"];
function hello(first) {
  const hr = new Date().getHours();
  return (hr < 5 ? "Доброй ночи" : hr < 12 ? "Доброе утро" : hr < 18 ? "Добрый день" : "Добрый вечер") + (first ? ", " + first : "") + "!";
}
function todayStr() { const d = new Date(), w = WDN[d.getDay()]; return w[0].toUpperCase() + w.slice(1) + ", " + d.getDate() + " " + MONG[d.getMonth()]; }
// Ответить прямо из списка: письмо загружается и открывается ответ с цитатой
async function quickReply(id) {
  const m = await call("mymail", { id: id });
  const body = (m.text && /\S/.test(m.text) ? m.text : html2text(m.html || "")) || "", sj = m.subj || "";
  compose({ to: m.rt || m.fe, re: id, subj: (/^(re|ответ)[:.]/i.test(sj) ? "" : "Re: ") + sj,
    text: "\n\n" + fmtDT(m.ts) + ", " + (m.from || "") + " пишет:\n" + body.split("\n").slice(0, 300).map((l) => "> " + l).join("\n") });
}
// Кнопки при наведении на письмо: «Ответить», «Прочитано», «В архив», «Удалить»; нажатие на строку
// открывает письмо панелью справа, строка остаётся подсвеченной
function rowActs(root, f, reload, gone) {
  if (PREVIEW) return;
  const role = (f && f.role) || "", back = role === "junk" ? ["notspam", "Не спам"] : role === "trash" ? ["restore", "Вернуть"] : null, few = role === "sent" || role === "drafts";
  const arch = !back && !few && role !== "archive" && f && f.folders ? (f.folders.find((x) => frole(x) === "archive") || {}).id : "";
  root.querySelectorAll(".ml[data-mid]").forEach((r) => {
    if (r.querySelector(".mha")) return;
    const id = r.dataset.mid;
    r.insertAdjacentHTML("beforeend", '<span class="mha">' + (back ? '<button class="sec ib" data-q="bk" title="' + back[1] + '" aria-label="' + back[1] + '">' + ic("in") + "</button>" : few ? "" : '<button class="sec ib" data-q="re" title="Ответить" aria-label="Ответить">' + ic("reply") + '</button><button class="sec ib" data-q="rd" title="' + (r.classList.contains("new") ? "Прочитано" : "Непрочитанным") + '" aria-label="Прочитано">' + ic(r.classList.contains("new") ? "ok" : "mail") + "</button>" +
      (["", "inbox", "archive"].includes(role) ? '<button class="sec ib" data-q="sn" title="Напомнить позже" aria-label="Напомнить позже">' + ic("clock") + "</button>" : "")) +
      (arch ? '<button class="sec ib" data-q="ar" title="В архив" aria-label="В архив">' + ic("pkg") + "</button>" : "") + '<button class="sec ib dz" data-q="del" title="Удалить" aria-label="Удалить">' + ic("trash") + "</button></span>");
    const bar = r.querySelector(".mha");
    bar.addEventListener("pointerdown", (ev) => ev.stopPropagation());
    bar.addEventListener("contextmenu", (ev) => ev.stopPropagation());
    bar.querySelectorAll("[data-q]").forEach((b) => (b.onclick = async (ev) => {
      ev.stopPropagation(); hap("s");
      const q = b.dataset.q;
      try {
        if (q === "re") return await quickReply(id);
        if (q === "sn") return snoozeAsk([id], () => { if (r.classList.contains("new")) setUnread(UNREAD - 1); rowOut(r, gone); });
        if (q === "del" && back && !(await dangerAsk({ title: "Удалить письмо навсегда?", text: "Вернуть его не получится.", list: [rowInfo(r)] }))) return;
        if (q === "bk" || (q === "del" && back)) { const x = await call("mymailact", { id: id, op: q === "bk" ? back[0] : "del" }); rowOut(r, gone); toast(x.message); return; }
        if (q === "rd") {
          const nw = r.classList.contains("new");
          await call("mymailact", { id: id, op: nw ? "read" : "unread" });
          r.classList.toggle("new", !nw); setUnread(UNREAD + (nw ? -1 : 1));
          b.innerHTML = ic(nw ? "mail" : "ok"); b.title = nw ? "Непрочитанным" : "Прочитано";
          return;
        }
        const res = await call("mymailact", q === "ar" ? { id: id, op: "move", to: arch } : { id: id, op: "del" });
        if (r.classList.contains("new") && !few) setUnread(UNREAD - 1);
        rowOut(r, gone);
        toast(q === "ar" ? "В архиве" : res.message || "Удалено", false, async () => {
          await call("mymailact", q === "ar" ? { id: id, op: "move", to: (f.folders.find((x) => frole(x) === "inbox") || {}).id } : { id: id, op: "restore" });
          if (reload) reload();
        });
      } catch (x) { fail(x); }
    }));
    r.addEventListener("click", () => { if (!r.isConnected) return; root.querySelectorAll(".ml.sel").forEach((x) => x.classList.remove("sel")); r.classList.add("sel"); }, true);
  });
}
// Ждут ответа: письма людей за 2–14 дней без вашего ответа
function waitHtml(list) {
  if (!list || !list.length) return "";
  return '<div class="card feed" id="mywait"><h2><span>' + ic("reply") + ' Ждут ответа <span class="pill warn">' + list.length + '</span></span></h2><div class="muted wsub">Письма от людей за две недели, на которые вы не ответили</div>' + list.map((x) => mailRow(x, false)).join("") + "</div>";
}
// «Скоро»: события календаря почтового сервера на неделю. Время без пояса и «весь день» — как записано
function soonHtml(list) {
  const n = new Date(), day = (d) => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
  const L = (list || []).filter((x) => x.s && !(x.e && new Date(x.e) <= n));
  if (!L.length) return "";
  return '<div class="card feed soon"><h2><span>' + ic("cal") + " Скоро</span></h2>" + L.map((x) => {
    const d = new Date(x.s), k = Math.round((day(d) - day(n)) / 86400000), now = d <= n;
    const w = k <= 0 ? "Сегодня" : k === 1 ? "Завтра" : WDN[d.getDay()][0].toUpperCase() + WDN[d.getDay()].slice(1);
    return '<div class="snr"><span class="sdt"><b>' + d.getDate() + "</b><small>" + MOS[d.getMonth()] + '</small></span><div class="t"><b>' + e(x.t || "Без названия") + '</b><small class="muted"><span>' + w + "</span> · <span>" + (x.ad ? "весь день" : now ? "идёт сейчас" : hhmm(d)) + "</span>" + (x.l ? ' · <span data-noen>' + e(x.l) + "</span>" : "") + "</small></div></div>";
  }).join("") + "</div>";
}
// Сводка справа от писем: из последних писем — свежие коды (3 часа) и заказы (две недели)
const DG_CODE = [/(?:^|[^a-zа-яё])(?:код|code|пин|pin|пароль|password)(?![a-zа-яё]*(?:товар|заказ))([^\d\n]{0,40}?)(\d{3}[ -]\d{3}|\d{4,8})(?!\d)/i, /(?:^|\s)()(\d{4,8})(?:\s*(?:[—–-]|is)\s*)(?:ваш |your )?(?:[a-zа-яё]+ ){0,2}(?:код|code)/i];
function digestOf(list) {
  const now = Date.now(), codes = [], ord = [];
  for (const x of list || []) {
    const t = (x.subj || "") + " · " + (x.prev || ""), age = now - new Date(x.ts).getTime();
    let c = "";
    if (age < 3 * 3600000) for (const re of DG_CODE) { const k = c ? null : re.exec(t); if (k && !/заказ|товар|order|регион|стран/i.test(k[1]) && !/^(19|20)\d\d$/.test(k[2])) c = k[2].replace(/\D/g, ""); }
    if (c) { codes.push({ x: x, c: c }); continue; }
    if (age > 14 * 86400000 || /скидк|акци|промокод|распродаж|sale|% off/i.test(t) || !/заказ|посылк|отправлени|доставк|\border\b|parcel|shipment/i.test(t)) continue;
    const n = /(?:№|#)\s*([a-zа-я]{0,4}[\d-]{4,20})/i.exec(t), s = /передан|отправлен(?!и)|доставлен|готов|прибыл|в пути|оформлен|принят|собран|shipped|delivered|ready|on its way/i.test(t);
    if (n || s) ord.push({ x: x, n: n ? n[1] : "" });
  }
  return { codes: codes.slice(0, 3), ord: ord.slice(0, 4) };
}
function digestHtml(r) {
  const D = digestOf(r.recent), W5 = (r.wait || []).slice(0, 6);
  // Код — крупно, нажатие на строку его копирует; письмо открывается кнопкой справа
  const code = (o) => '<div class="dgr dgk"><button type="button" class="dgb" data-dcp="' + e(o.c) + '" data-dct="Код скопирован" title="Скопировать код"><span class="t"><b data-noen>' + (o.c.length === 6 ? o.c.slice(0, 3) + " " + o.c.slice(3) : o.c) + '</b><small class="muted"><span data-noen>' + e(o.x.from || "") + "</span> · <span>" + ago(new Date(o.x.ts).getTime() / 1000) + "</span></small></span>" + ic("copy") + '</button><button type="button" class="sec ib" data-am="' + e(o.x.id) + '" title="Открыть письмо" aria-label="Открыть письмо">' + ic("mail") + "</button></div>";
  const row = (o, i, act) => '<div class="dgr"><button type="button" class="dgb" data-am="' + e(o.x.id) + '" title="Открыть письмо"><span class="tic">' + ic(i) + '</span><span class="t"><b data-noen>' + e(o.x.subj || "(без темы)") + '</b><small class="muted"><span data-noen>' + e(o.x.from || "") + "</span> · <span>" + ago(new Date(o.x.ts).getTime() / 1000) + "</span></small></span></button>" + act + "</div>";
  const cp = (v, t) => '<button type="button" class="sec ib" data-dcp="' + e(v) + '" title="' + t + '" aria-label="' + t + '">' + ic("copy") + "</button>";
  return (W5.length ? '<div class="card feed mhwt"><h2><span>' + ic("reply") + ' Ждут ответа <span class="pill warn">' + r.wait.length + "</span></span></h2>" + W5.map((x) => mailRow(x, false)).join("") + "</div>" : "") +
    (D.codes.length || D.ord.length ? '<div class="card feed dgc"><h2><span>' + ic(D.codes.length ? "key" : "pkg") + (D.codes.length && D.ord.length ? " Коды и заказы" : D.codes.length ? " Коды из писем" : " Заказы") + "</span></h2>" +
      D.codes.map(code).join("") + D.ord.map((o) => row(o, "pkg", o.n ? cp(o.n, "Скопировать номер") : "")).join("") + "</div>" : "") +
    soonHtml(r.cal) + attsHtml(r.atts);
}
// Последние вложения; нажатие открывает письмо
const attTone = (n) => { const x = (/\.([a-z0-9]{1,5})$/i.exec(n) || ["", ""])[1].toLowerCase(); return [x || "файл", /^pdf$/.test(x) ? "#c2333c" : /^(docx?|odt|rtf|txt)$/.test(x) ? "#2563eb" : /^(xlsx?|ods|csv)$/.test(x) ? "#15803d" : /^(pptx?|odp)$/.test(x) ? "#c2410c" : /^(png|jpe?g|gif|webp|heic|svg)$/.test(x) ? "#7c3aed" : "#526077"]; };
function attsHtml(list) {
  if (!list || !list.length) return "";
  return '<div class="card feed atl"><h2><span>' + ic("clip") + " Последние вложения</span></h2>" + list.map((x) => {
    const t = attTone(x.n);
    return '<button class="atr" data-am="' + e(x.id) + '" title="Открыть письмо"><i style="background:' + t[1] + '">' + e(t[0].slice(0, 4).toUpperCase()) + '</i><span class="t"><b>' + e(x.n) + '</b><small class="muted">' + e(x.from || "") + '</small></span><small class="muted">' + fmtB(x.z) + "</small></button>";
  }).join("") + "</div>";
}
// Место по папкам: полоса из долей и подписи; корзину и спам можно очистить одной кнопкой
const SPC = ["var(--in)", "var(--out)", "var(--acc2)", "var(--spam)", "var(--acc)", "#ec4899"];
function spaceBar(sp, d, f) {
  const L = (sp && sp.list) || [], tot = L.reduce((a, x) => a + x.size, 0);
  if (!tot) return "";
  const col = (x, i) => (frole(x) === "trash" ? "var(--mute)" : frole(x) === "junk" ? "var(--bad)" : SPC[i % SPC.length]);
  const top = L.slice(0, 5), rest = L.slice(5).reduce((a, x) => a + x.size, 0);
  const segs = top.map((x, i) => ({ n: fnm(x), s: x.size, c: col(x, i), id: x.id, est: x.est })).concat(rest ? [{ n: "Другие папки", s: rest, c: "var(--line)" }] : []);
  const tj = L.filter((x) => ["trash", "junk"].includes(frole(x))), tjs = tj.reduce((a, x) => a + x.size, 0);
  return '<div class="spb">' + segs.map((x) => '<i style="width:' + Math.max(1.5, (x.s / tot) * 100).toFixed(1) + "%;background:" + x.c + '" title="' + e(x.n) + ": " + e(fmtB(x.s)) + '"></i>').join("") + "</div>" +
    '<div class="spl">' + segs.map((x) => '<div class="spi"' + (x.id ? ' data-fid="' + e(x.id) + '"' : "") + '><i style="background:' + x.c + '"></i><span>' + e(x.n) + "</span><b>" + (x.est ? "≈" : "") + e(fmtB(x.s)) + "</b><em>" + Math.round((x.s / tot) * 100) + "%</em></div>").join("") + "</div>" +
    (tjs >= 1048576 ? '<div class="btns"><button class="sec" id="spcl">' + ic("trash") + "Очистить корзину и спам · " + e(fmtB(tjs)) + "</button></div>" : "");
}
// Каждые 30 секунд, пока открыт «Мой ящик»: новые письма появляются сами
function myLive(render) {
  clearInterval(myLive.t);
  if (PREVIEW) return;
  myLive.t = setInterval(async () => {
    if (TAB !== "my" || !$("#myfeed")) return clearInterval(myLive.t);
    if (document.hidden || document.querySelector(".modal, .page")) return;
    try { render(await call0("my_more", MYACC ? { acc: MYACC } : undefined)); } catch (x) { /* в следующий раз */ }
  }, 30000);
}

// Мои ящики: основной и привязанные. MYACC — выбранный («» — основной): им живут «Мой ящик», «Почта» и «Написать»
let MYACC = "", MYMAIN = "";
const MYB = { at: 0, p: null };
// Выбранный ящик помнится на устройстве вместе с тем, какой ящик был основным в тот момент:
// после обновления страницы открывается выбранный, а если с тех пор основной сменили звёздочкой
// (или устройство новое) — основной (он хранится на сервере)
const accKey = () => "jsm_myacc:" + String((ME && ME.box) || "").toLowerCase();
function accLoad() {
  if (accLoad.done || PREVIEW || !ME || !ME.box) return;
  accLoad.done = true;
  const v = String(sget(LS, accKey()) || ""), i = v.indexOf("\n");
  // Старая запись без отметки основного считается устаревшей: решает основной с сервера
  if (i > 0) { const a = v.slice(0, i); MYACC = a === "-" ? "" : a; accLoad.seen = v.slice(i + 1); }
  accLoad.pending = true;
}
// Основной ящик узнаём до первой отрисовки: иначе сначала мелькает ящик входа (или выбранный раньше), а потом страница перерисовывается
async function accReady() {
  accLoad();
  if (!accLoad.pending) return;
  accLoad.pending = false;
  // Основной ящик — из ленты ящиков (тот же запрос, что рисует ленту); не узнали — откроется запомненный
  const chk = myBoxes().then((r) => {
    if (r.fail) return false;
    const m = r.main || "", ok = (a) => !a || (r.list || []).some((x) => x.a === a), was = MYACC;
    if (accLoad.seen === undefined || accLoad.seen !== m || !ok(MYACC)) accSet(ok(m) ? m : "");
    return was !== MYACC;
  }).catch(() => false);
  // Это устройство уже знает основной — рисуем сразу, проверка следом (сменили на другом устройстве — перерисуем)
  if (accLoad.seen !== undefined) { chk.then((ch) => { hdrAcc(); if (ch && TAB === "my") vMy().catch(() => null); }); return; }
  await chk; hdrAcc();
}
function accSet(a) { MYACC = a || ""; accLoad.pending = false; accLoad.seen = MYMAIN; sset(LS, accKey(), (MYACC || "-") + "\n" + MYMAIN); }
function myBoxes() {
  if (PREVIEW || !ME || !ME.box) return Promise.resolve({ list: [{ a: "" }], sug: [], adm: false });
  if (MYB.p && Date.now() - MYB.at < 60000) return MYB.p;
  MYB.at = Date.now();
  // Один запрос: ящики, основной и числа по каждому (старый сервер без myboxes — как раньше, по запросу на ящик)
  // Готовый ответ из стартового пакета — без нового запроса
  const pk = preKey("myboxes"), ph = PRE.get(pk);
  if (ph) PRE.delete(pk);
  MYB.p = (ph && Date.now() < ph.t ? ph.p : call0("myboxes")).catch(() => call0("myboxes")).catch(() => call0("mylinks")).then(async (r) => {
    const L = [{ a: "", name: ME.name || "" }].concat(r.list || []);
    if (r.cnt) L.forEach((x) => { const c = r.cnt[(x.a || ME.box || "").toLowerCase()] || {}; x.un = c.un || 0; x.used = c.used || 0; x.q = c.q || 0; x.lm = c.lm || null; x.lms = c.lms || null; });
    else await Promise.all(L.map((x) => call0("my", x.a ? { acc: x.a } : undefined).then((y) => { const b = y.box || {}; x.un = b.unread || 0; x.used = b.used || 0; x.q = b.q || 0; }).catch(() => null)));
    MYMAIN = r.main || "";
    if (MYACC && !L.some((x) => x.a === MYACC)) accSet("");
    accSort(L);
    setOther(L.reduce((s, x) => s + (x.a === MYACC ? 0 : x.un || 0), 0));
    return { list: L, sug: r.sug || [], adm: !!r.adm, main: MYMAIN };
  }).catch(() => { MYB.p = null; return { list: [{ a: "" }], sug: [], adm: false, fail: true }; });
  return MYB.p;
}
// Свой цвет у каждого домена: основной — фирменный, остальные — бирюзовый, оранжевый, синий, малиновый
const ACCT = ["#0d9488,#0891b2,#22c55e", "#ea580c,#e11d48,#f59e0b", "#2563eb,#0ea5e9,#6366f1", "#9333ea,#c026d3,#db2777"];
function accTone(L, a) {
  // Порядок доменов — от ящика входа, а не от ленты: цвет не меняется, когда основным становится другой ящик
  const ds = [myBox().split("@")[1]];
  L.map((x) => x.a).filter(Boolean).sort().forEach((a2) => { const d = a2.split("@")[1]; if (!ds.includes(d)) ds.push(d); });
  const i = ds.indexOf((a || myBox()).split("@")[1]);
  return i > 0 ? ACCT[(i - 1) % ACCT.length] : "";
}
function toneCss(t) { if (!t) return ""; const c = t.split(","); return "--acc:" + c[0] + ";--acc2:" + c[1] + ";--acc3:" + c[2] + ";--glow:" + c[0] + "66"; }
const accAddr = (x) => x.a || myBox();
async function accPick(a) {
  hap("s");
  if (a === MYACC && TAB === "my") return;
  accSet(a); hdrAcc();
  if (TAB !== "my") return go("my");
  // Выбор в ленте меняется сразу, прежний ящик виден, пока не пришёл новый: замена — одним кадром
  const st = document.querySelector("#myaccs .myaccs"), mn = $("#main"), ax = a ? { acc: a } : undefined;
  if (st) accSel(st, a, true);
  mn.classList.add("swt");
  await Promise.allSettled(preMulti([["my", ax], ["my_more", ax], ["myfolders", ax]]));
  if (TAB !== "my" || MYACC !== a) return;
  mn.classList.add("still");
  try { await vMy(); } catch (x) { fail(x); } finally { mn.classList.remove("still", "swt"); }
}
// Порядок ящиков: свой (перетащили) или основной первым
function accSort(L) {
  const o = Array.isArray(PREF.mbo) ? PREF.mbo : [], ix = (x) => { const i = o.indexOf(accAddr(x).toLowerCase()); return i < 0 ? 99 : i; };
  return L.sort((x, y) => ix(x) - ix(y) || (y.a === MYMAIN) - (x.a === MYMAIN));
}
// Выбранный ящик в ленте; «таблетка» переезжает к нему, а если лента тем временем перерисована — продолжает путь
function accSel(st, a, move) {
  const old = st.querySelector(".myac.on"), nw = [...st.querySelectorAll(".myac:not(.add)")].find((b) => b.dataset.acc === a), p = st.querySelector(".mysl");
  if (move && old && nw && old !== nw) accSel.m = { x: old.offsetLeft, w: old.offsetWidth, t: performance.now() };
  st.querySelectorAll(".myac:not(.add)").forEach((b) => { b.classList.toggle("on", b === nw); if (b === nw) b.setAttribute("aria-current", "true"); else b.removeAttribute("aria-current"); });
  if (!nw || !p) return;
  const to = { transform: "translateX(" + nw.offsetLeft + "px)", width: nw.offsetWidth + "px" }, m = accSel.m, dt = m ? performance.now() - m.t : 999;
  p.style.setProperty("--slc", nw.style.getPropertyValue("--acc") || "var(--acc)"); Object.assign(p.style, to);
  if (dt < 280 && !RMO() && p.animate) p.animate([{ transform: "translateX(" + m.x + "px)", width: m.w + "px" }, to], { duration: 280, easing: "cubic-bezier(.3,.8,.3,1)" }).currentTime = dt;
}
// Перетащить ящик на другое место: мышью — сразу, пальцем — после удержания. Порядок помнит устройство
function accDrag(st, L) {
  const C = [...st.querySelectorAll(".myac:not(.add)")];
  C.forEach((b, i) => {
    let on = false, sx = 0, sy = 0, tm = 0, k = i, pid = null;
    const step = b.offsetWidth + (parseFloat(getComputedStyle(st).columnGap) || 0);
    const start = () => { on = true; st.classList.add("drgn"); b.classList.add("drg"); hap("i", "light"); };
    const stop = (save) => {
      clearTimeout(tm); pid = null; document.removeEventListener("pointermove", move); document.removeEventListener("pointerup", up); document.removeEventListener("pointercancel", cancel);
      if (!on) return;
      on = false; st.classList.remove("drgn"); b.classList.remove("drg"); C.forEach((c) => (c.style.transform = ""));
      b.dataset.drag = "1"; setTimeout(() => delete b.dataset.drag, 60);
      if (!save || k === i) return;
      const o = C.map((c) => c.dataset.acc); o.splice(k, 0, o.splice(i, 1)[0]);
      PREF.mbo = o.map((a) => (a || myBox()).toLowerCase()); savePrefs(); hap("s"); accSort(L); accStrip(st.parentNode, L);
    };
    const move = (ev) => {
      if (ev.pointerId !== pid) return;
      const dx = ev.clientX - sx;
      if (!on) { if (ev.pointerType === "mouse" ? Math.abs(dx) > 6 : false) start(); else { if (Math.hypot(dx, ev.clientY - sy) > 8) stop(false); return; } }
      b.style.transform = "translateX(" + dx + "px)";
      const mid = b.offsetLeft + b.offsetWidth / 2 + dx;
      k = C.filter((c, j) => j !== i && c.offsetLeft + c.offsetWidth / 2 < mid).length;
      C.forEach((c, j) => { if (j !== i) c.style.transform = j > i && j <= k ? "translateX(-" + step + "px)" : j < i && j >= k ? "translateX(" + step + "px)" : ""; });
    };
    const up = (ev) => { if (ev.pointerId === pid) stop(true); }, cancel = (ev) => { if (ev.pointerId === pid) stop(false); };
    b.addEventListener("pointerdown", (ev) => {
      if (ev.button || ev.target.closest("[data-main]") || pid !== null) return;
      pid = ev.pointerId; sx = ev.clientX; sy = ev.clientY; k = i;
      if (ev.pointerType !== "mouse") tm = setTimeout(start, 380);
      document.addEventListener("pointermove", move); document.addEventListener("pointerup", up); document.addEventListener("pointercancel", cancel);
    });
    b.addEventListener("touchmove", (ev) => { if (on) ev.preventDefault(); }, { passive: false });
    b.addEventListener("contextmenu", (ev) => { if (on) ev.preventDefault(); });
    b.addEventListener("dragstart", (ev) => ev.preventDefault());
  });
}
// Лента «Мои ящики»: вид — из «Оформления» (PREF.mbv); нажатие — переключить страницу
const MBV = { "": "Переключатель", card: "Цветные карточки", tab: "Вкладки", dot: "Кружки" };
// Выбор вида в «Оформлении» — картинками; виден, когда ящиков больше одного
const mbvHtml = () => (sget(LS, "jsm_multi") !== "1" ? "" : '<div class="lbl">Лента ящиков</div><div class="skins mbs">' + Object.keys(MBV).map((k) => { const on = (MBV[PREF.mbv] ? PREF.mbv : "") === k; return '<button type="button" class="' + (on ? "on" : "") + '" data-lkp="mbv" data-v="' + k + '" aria-pressed="' + on + '"><i class="skp mbp p-' + (k || "seg") + '"><em></em><em></em><em></em></i><span>' + MBV[k] + "</span></button>"; }).join("") + "</div>");
function accStrip(host, L) {
  if (!host) return;
  if (L.length < 2) { host.innerHTML = ""; return; }
  const v = MBV[PREF.mbv] ? PREF.mbv : "", ok = '<svg viewBox="0 0 10 10" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M2 5.300l2 2L8 3"/></svg>';
  host.innerHTML = '<div class="myaccs v-' + (v || "seg") + '"><i class="mysl"></i>' + L.map((x) => {
    const a = accAddr(x), i = a.indexOf("@"), main = x.a === MYMAIN;
    return '<button class="myac" data-acc="' + e(x.a) + '" title="' + e(a) + '" style="' + toneCss(accTone(L, x.a)) + '"><span class="mav">' + avatar(x.a ? x.name || a : ME.name || a, a) +
      (x.un ? '<span class="cnt" title="Непрочитанные во «Входящих»">' + (x.un > 99 ? "99+" : x.un) + "</span>" : '<span class="mok" title="Всё прочитано">' + ok + "</span>") + '</span><span class="t"><b>' + e(a.slice(0, i)) + "</b><small>" + e(a.slice(i)) + "</small></span>" +
      '<span class="myst' + (main ? " on" : "") + '" role="button" tabindex="0" data-main="' + e(x.a) + '" title="' + (main ? "Основной ящик — открывается первым" : "Сделать основным") + '" aria-label="' + (main ? "Основной ящик" : "Сделать основным") + '">' + ic("star") + "</span></button>";
  }).join("") + '<button class="myac add" data-acc="@add" title="Добавить свой ящик на другом домене" aria-label="Добавить свой ящик на другом домене">' + ic("plus") + "</button></div>";
  const st = host.firstChild;
  accSel(st, MYACC, false);
  const on = st.querySelector(".myac.on");
  if (on && on.offsetLeft + on.offsetWidth > st.clientWidth) st.scrollLeft = on.offsetLeft - 12;
  // «Вкладка» — цвета карточки приветствия под ней
  const mf = document.querySelector("#mcard .mcf");
  if (v === "tab" && on && mf) { const c = /rgba?\([^)]*\)/.exec(getComputedStyle(mf).backgroundImage); if (c) on.style.setProperty("--tab", c[0]); }
  host.querySelectorAll("[data-acc]").forEach((b) => (b.onclick = (ev) => {
    if (b.dataset.drag || ev.target.closest("[data-main]")) return;
    if (b.dataset.acc === "@add") return linkSheet(() => { MYB.p = null; hdrAcc(); vMy().catch(() => null); });
    accPick(b.dataset.acc);
  }));
  host.querySelectorAll("[data-main]").forEach((s) => {
    const go1 = (ev) => { ev.stopPropagation(); ev.preventDefault(); accMain(s.dataset.main); };
    s.onclick = go1;
    s.onkeydown = (ev) => { if (ev.key === "Enter" || ev.key === " ") go1(ev); };
  });
  accDrag(st, L);
}
// Сделать ящик основным: открывается первым на новом устройстве и стоит первым в списках
async function accMain(a) {
  if (a === MYMAIN) return toast("Этот ящик уже основной");
  try {
    const r = await call("mylinks", { op: "main", addr: a || myBox() });
    MYMAIN = r.main || ""; MYB.p = null; hap("n", "success"); toast(r.message);
    hdrAcc(); if (TAB === "my") vMy().catch(() => null);
  } catch (x) { fail(x); }
}
// Переключатель ящика в шапке на компьютере — на всех страницах «Моей почты»
function hdrAcc() {
  const w = $("#hacw");
  if (!w || PREVIEW || !ME || !ME.box) return;
  accLoad();
  myBoxes().then((r) => {
    const L = r.list;
    if (!w.isConnected) return;
    if (L.length < 2) { w.innerHTML = ""; return; }
    const pf = hdrAcc.p, c = L.find((x) => x.a === (pf ? "" : MYACC)) || L[0], oth = L.filter((x) => x !== c).reduce((n, x) => n + (x.un || 0), 0);
    w.innerHTML = '<button class="hb hacc" id="hacc" title="' + (pf ? "Профиль — у ящика, с которым вы вошли" : "Мои ящики — переключить") + '" aria-haspopup="dialog" style="' + toneCss(accTone(L, c.a)) + '"><span class="myacd"></span><span>' + e(accAddr(c)) + "</span>" +
      (oth ? '<i class="hacn" title="Непрочитанные в других ящиках">' + oth + "</i>" : "") + ic("chev", "dn") + "</button>";
    w.querySelector("#hacc").onclick = () => accSheet(L);
  }).catch(() => null);
}
function accSheet(L) {
  const s = menuSheet("<h3>" + ic("userp") + ' Мои ящики</h3><div class="mmenu accl">' + L.map((x) => {
    const a = accAddr(x);
    return '<button data-acc="' + e(x.a) + '" class="' + (x.a === MYACC ? "on" : "") + '" style="' + toneCss(accTone(L, x.a)) + '">' + avatar(x.a ? x.name || a : ME.name || a, a) +
      '<span class="t"><b>' + e(a) + '</b><small><span class="myacd"></span>' + (x.a === MYMAIN ? "основной" : x.a ? "привязан" : "ящик входа") + "</small></span>" + (x.un ? '<span class="cnt">' + x.un + "</span>" : "") + (x.a === MYACC ? ic("check") : "") + "</button>";
  }).join("") + '<button data-acc="@add">' + ic("plus") + '<span class="t"><b>Привязать ещё ящик</b><small>свой адрес на другом домене</small></span></button></div>');
  s.querySelectorAll("[data-acc]").forEach((b) => (b.onclick = () => {
    s.close();
    if (b.dataset.acc === "@add") return linkSheet(() => { MYB.p = null; hdrAcc(); if (TAB === "my") vMy().catch(() => null); });
    accPick(b.dataset.acc);
  }));
}
