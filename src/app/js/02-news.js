// Новости. Разметка как в боте: **жирный**, __курсив__, ~~зачёркнутый~~, `код`, [текст](https://…), «- » — пункт списка
function nmd(t) {
  return e(t).replace(/\[([^\]\n]+)\]\((https:\/\/[^)\s"]+)\)/g, '<a href="$2" target="_blank" rel="noopener">$1</a>')
    .replace(/(^|[\s(])(https:\/\/[^\s<]+[^\s<.,;:!?)])/g, '$1<a href="$2" target="_blank" rel="noopener">$2</a>')
    .replace(/\*\*([^*\n]+)\*\*/g, "<b>$1</b>").replace(/__([^_\n]+)__/g, "<i>$1</i>").replace(/~~([^~\n]+)~~/g, "<s>$1</s>").replace(/`([^`\n]+)`/g, "<code>$1</code>")
    .replace(/^[-*] /gm, "• ");
}
// Ссылки в новостях — через MAX, чтобы открывались и внутри мини-приложения
document.addEventListener("click", (ev) => { const a = ev.target.closest && ev.target.closest(".nwb a, .mxm a"); if (a) { ev.preventDefault(); openLink(a.href); } });
// Заголовок новости — простым текстом: разметка (**жирный**, _курсив_) в нём не нужна
const newsT = (t) => String(t || "").replace(/\*\*|__|~~|`/g, "").replace(/(^|\s)[*_](\S[^*_]*\S|\S)[*_](?=\s|$)/g, "$1$2").trim();
function newsItem(n, full) {
  return '<div class="nwi"><b>' + e(newsT(n.t)) + '</b><div class="muted">' + fmtD(n.ts) + (n.ed ? " · изменено" : "") + "</div><div class=\"nwb" + (full ? "" : " clamp") + '">' + nmd(n.b) + "</div></div>";
}
async function newsPage() {
  const m = page('<div class="card"><h2>' + ic("news") + ' Новости</h2><div id="nwl"><div class="sk" style="height:80px"></div></div></div>', "Новости");
  try {
    const r = await call("news"), l = r.news || [];
    if (l.length) sset(LS, "jm_news_seen", l[0].id);
    m.querySelector("#nwl").innerHTML = l.length ? l.map((n) => newsItem(n, true)).join("") : empty("news", "Новостей пока нет", "Здесь появятся объявления администратора.", "", "empty-news");
  } catch (x) { fail(x); }
}
// Редактор новости: панель разметки, эмодзи, шаблоны, черновик, предпросмотр «в приложении» и «в MAX»
const NWEM = ["📣", "🎉", "✅", "⚠️", "🛠", "🔒", "📮", "📱", "💡", "🗓", "⏰", "🚀", "❤️", "🙏", "👋", "🔥"];
const NWTPL = [
  ["🛠 Плановые работы", "Плановые работы", "**Когда:** 20 декабря, 23:00–23:30 (мск)\n\nПочта может быть недоступна до 30 минут. Письма не потеряются — они придут, как только всё заработает.\n\nСпасибо за терпение 🙏"],
  ["🎉 Обновление", "Новое в почте", "Мы обновили почту. Что нового:\n\n- **…** — …\n- **…** — …\n\nЗагляните в мини-приложение — всё уже там."],
  ["⚠️ Важно", "Важно: осторожно, мошенники", "Мы **никогда** не просим пароль от почты в письмах и сообщениях.\n\nЕсли пришло такое письмо — не отвечайте и нажмите «Это спам». Сомневаетесь — напишите администратору."],
];
// Местное время для поля «когда» и обратно в секунды
const dtLoc = (d) => new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 16);
const dtTxt = (ts) => { const d = new Date(ts * 1000); return d.getDate() + " " + MONG[d.getMonth()] + " в " + hhmm(d); };
// Поздравление с Новым годом: готовый текст и 31 декабря, 12:00 — администратор меняет что угодно и подтверждает
function nyGreet(r, done) {
  const at = new Date(new Date().getFullYear(), 11, 31, 12, 0);
  newsEdit(r, null, done, { t: "С Новым годом!", b: "Дорогие коллеги и друзья!\n\nПоздравляем вас с наступающим **Новым годом**! Пусть в нём будет больше хороших новостей, а письма приходят только нужные.\n\nСпасибо, что вы с нами! 🎄", at: at > new Date() ? at : null });
}
function newsEdit(r, n0, done, ps) {
  const DK = "jsm_nwdraft", dr = n0 ? null : ps ? ps : (() => { try { return JSON.parse(sget(LS, DK) || "null"); } catch (x) { return null; } })();
  const mdl = (ME && ME.mdoms) || [];
  // Как в линии сообщений бота: почтовые домены (больше двух — «+N»), точки — без ссылок
  const host = (mdl.length ? mdl.slice(0, 2).join(" · ") + (mdl.length > 2 ? " +" + (mdl.length - 2) : "") : (ME && ME.host) || "").replace(/\./g, "․"), wd = wide();
  const tb = [["b", "Жирный (Ctrl+B)", "<b>Ж</b>"], ["i", "Курсив (Ctrl+I)", "<i>К</i>"], ["s", "Зачёркнутый", "<s>З</s>"], ["c", "Код", "<code>{}</code>"], ["a", "Ссылка (Ctrl+K)", ic("link")], ["l", "Список", ic("list")], ["e", "Эмодзи", "🙂"]];
  const m = sheet("<h3>" + ic("news") + " " + (n0 ? "Изменить новость" : "Новость") + "</h3>" +
    (n0 ? "" : '<div class="nwtp">' + NWTPL.map((x, i) => '<button class="sec" data-tp="' + i + '">' + e(x[0]) + "</button>").join("") + "</div>") +
    '<div class="nwg"><div class="nwedc">' +
    '<div class="nwf"><input id="nwt" maxlength="120" placeholder="Заголовок" autocomplete="off"><small id="nwtc"></small></div>' +
    '<div class="nwbar">' + tb.map((x) => '<button type="button" data-md="' + x[0] + '" title="' + x[1] + '" aria-label="' + x[1] + '">' + x[2] + "</button>").join("") + '<span class="seg nwmode" id="nwmd"><button class="on" data-pm="0">Текст</button><button data-pm="1">' + ic("eye") + "Как увидят</button></span></div>" +
    '<div class="nwem" id="nwem" hidden>' + NWEM.map((x) => "<button type=\"button\" data-em=\"" + x + "\">" + x + "</button>").join("") + "</div>" +
    '<div class="nwf"><textarea id="nwb" rows="9" maxlength="3000" placeholder="Текст новости. Выделите слово и нажмите Ж, чтобы сделать его жирным."></textarea><small id="nwbc"></small></div>' +
    '<div class="muted nwhint">**жирный** · __курсив__ · ~~зачёркнутый~~ · [текст](https://…) · «- » — пункт списка</div></div>' +
    '<div class="nwpv" id="nwpv"' + (wd ? "" : " hidden") + '><div class="nwpl">' + ic("phone") + 'В приложении</div><div class="card nwc0" id="nwpa"></div>' +
    '<div class="nwpl">' + MXI("", "") + 'В MAX</div><div class="mxb"><div class="mxm" id="nwpm"></div><div class="mxk">📮 Мой ящик</div></div></div></div>' +
    tgl("nws", (n0 ? "Разослать ещё раз в MAX" : "Разослать в MAX"), r.bot ? r.users + " " + plural(r.users, "пользователь", "пользователя", "пользователей") + (n0 ? " · изменения увидят и без рассылки" : "") : "бот не подключён", !n0 && r.bot, "send") +
    '<div id="nwsl">' + tgl("nwq", "Без звука", "придёт тихо, не разбудит", false, "bell") + (n0 || !r.bot ? "" : '<div class="lbl">Когда</div><div class="nwat"><input type="datetime-local" id="nwat" aria-label="Когда отправить"><button type="button" class="sec" id="nwatx">Сразу</button></div><div class="muted">Пусто — сразу. Со временем новость появится и уйдёт в MAX в назначенную минуту.</div>') + "</div>" +
    '<div class="btns nwbtn"><button id="nwo">' + ic(n0 ? "ok" : "send") + (n0 ? "Сохранить" : "Опубликовать") + "</button>" + (r.bot ? '<button class="sec" id="nwme">' + MXI("", "") + "Прислать себе</button>" : "") + '<button class="sec nwx" data-close>Отмена</button></div>');
  m.querySelector(".sheet").classList.add("nwed");
  const T = m.querySelector("#nwt"), B = m.querySelector("#nwb"), S = m.querySelector('[data-tg="nws"]'), Q = m.querySelector('[data-tg="nwq"]');
  if (!r.bot) S.disabled = true;
  T.value = n0 ? n0.t : dr ? dr.t || "" : ""; B.value = n0 ? n0.b : dr ? dr.b || "" : "";
  const grow = () => { B.style.height = "auto"; B.style.height = Math.min(wd ? 420 : 320, Math.max(160, B.scrollHeight + 2)) + "px"; };
  const draw = () => {
    const t = T.value.trim() || "Заголовок", b = B.value.trim() || "Текст новости";
    m.querySelector("#nwpa").innerHTML = newsItem({ t: t, b: b, ts: n0 ? n0.ts : Date.now() / 1000 }, true);
    m.querySelector("#nwpm").innerHTML = "📣 <b>" + e(t) + "</b><br><span class=\"mxr\">━━━ <i>" + e(host) + "</i> ━━━</span><br>" + nmd(b).replace(/\n/g, "<br>") + "<br><br><i>Все новости — в мини-приложении, «Мой ящик».</i>";
    m.querySelector("#nwtc").textContent = T.value.length + "/120"; m.querySelector("#nwbc").textContent = B.value.length + "/3000";
    m.querySelector("#nwbc").classList.toggle("warn", B.value.length > 2700);
    m.querySelector("#nwsl").hidden = !S.checked;
    if (!n0 && !ps) sset(LS, DK, T.value || B.value ? JSON.stringify({ t: T.value, b: B.value }) : "");
  };
  // Обернуть выделение разметкой; без выделения — вставить заготовку и выделить слово внутри
  const wrap = (l, r2, ph) => {
    const a = B.selectionStart, z = B.selectionEnd, sel = B.value.slice(a, z) || ph;
    B.setRangeText(l + sel + r2, a, z, "end");
    B.setSelectionRange(a + l.length, a + l.length + sel.length); B.focus(); draw(); grow();
  };
  const md = (k) => {
    if (k === "b") wrap("**", "**", "жирный");
    else if (k === "i") wrap("__", "__", "курсив");
    else if (k === "s") wrap("~~", "~~", "текст");
    else if (k === "c") wrap("`", "`", "код");
    else if (k === "a") {
      // Выделение запоминаем: окно ввода забирает фокус у текста
      const s0 = B.selectionStart, e0 = B.selectionEnd;
      askText("Ссылка", "Куда ведёт ссылка — адрес, начинающийся с https://", "https://", "Вставить").then((u) => {
        if (!u) return;
        if (!/^https:\/\/\S+$/.test(u.trim())) return toast("Нужна ссылка, начинающаяся с https://", true);
        B.focus(); B.setSelectionRange(s0, e0);
        wrap("[", "](" + u.trim() + ")", "текст ссылки");
      });
    } else if (k === "l") {
      const a = B.value.lastIndexOf("\n", B.selectionStart - 1) + 1, z0 = B.value.indexOf("\n", B.selectionEnd), z = z0 < 0 ? B.value.length : z0;
      const blk = B.value.slice(a, z).split("\n").map((x) => (/^[-*] /.test(x) ? x.slice(2) : "- " + x)).join("\n");
      B.setRangeText(blk, a, z, "end"); B.focus(); draw(); grow();
    } else if (k === "e") m.querySelector("#nwem").hidden = !m.querySelector("#nwem").hidden;
  };
  m.querySelectorAll("[data-md]").forEach((b) => (b.onmousedown = (ev) => ev.preventDefault(), b.onclick = () => md(b.dataset.md)));
  m.querySelectorAll("[data-em]").forEach((b) => (b.onmousedown = (ev) => ev.preventDefault(), b.onclick = () => { B.setRangeText(b.dataset.em, B.selectionStart, B.selectionEnd, "end"); B.focus(); draw(); }));
  m.querySelectorAll("[data-tp]").forEach((b) => (b.onclick = async () => {
    const x = NWTPL[+b.dataset.tp];
    if ((T.value.trim() || B.value.trim()) && !(await ask("Заменить написанное шаблоном?"))) return;
    T.value = x[1]; B.value = x[2]; hap("s"); draw(); grow(); B.focus();
  }));
  m.querySelectorAll("[data-pm]").forEach((b) => (b.onclick = () => {
    const pv = b.dataset.pm === "1";
    m.querySelectorAll("[data-pm]").forEach((x) => x.classList.toggle("on", x === b));
    m.querySelector("#nwpv").hidden = !pv && !wd; m.querySelector(".nwedc").classList.toggle("pvon", pv);
  }));
  B.onkeydown = (ev) => {
    if (!(ev.ctrlKey || ev.metaKey)) return;
    const k = { b: "b", i: "i", k: "a" }[ev.key.toLowerCase()] || { KeyB: "b", KeyI: "i", KeyK: "a" }[ev.code];
    if (k) { ev.preventDefault(); md(k); }
  };
  T.oninput = draw; B.oninput = () => { draw(); grow(); }; S.onchange = draw;
  draw(); setTimeout(grow, 30);
  if (dr && !ps && (dr.t || dr.b)) toast("Восстановлен черновик");
  const AT = m.querySelector("#nwat"), atSync = () => { const b = m.querySelector("#nwo"); if (AT) b.innerHTML = ic(AT.value && S.checked ? "clock" : "send") + (AT.value && S.checked ? "Запланировать" : "Опубликовать"); };
  if (AT) {
    AT.min = dtLoc(new Date()); if (ps && ps.at) AT.value = dtLoc(ps.at);
    AT.oninput = atSync; m.querySelector("#nwatx").onclick = () => { AT.value = ""; atSync(); };
    S.addEventListener("change", atSync); atSync();
  }
  const vals = () => { const t = T.value.trim(), b = B.value.trim(); if (!t || !b) { toast("Нужны заголовок и текст", true); return null; } return { t: t, b: b }; };
  if (m.querySelector("#nwme")) m.querySelector("#nwme").onclick = async (ev) => {
    const v = vals(); if (!v) return;
    const bt = ev.currentTarget; bt.disabled = true;
    try { await call("adm_news", { op: "test", t: v.t, b: v.b }); toast("Отправил вам в MAX — посмотрите, как выглядит"); } catch (x) { fail(x); }
    bt.disabled = false;
  };
  m.querySelector("#nwo").onclick = async () => {
    const v = vals(); if (!v) return;
    const send = S.checked;
    if (send && AT && AT.value) {
      const ts = Math.floor(new Date(AT.value).getTime() / 1000);
      if (!(ts > Date.now() / 1000 + 60)) return toast("Это время уже прошло — выберите позже или нажмите «Сразу»", true);
      if (!(await ask((r.later ? "Уже запланирована новость «" + r.later.t + "» — новая её заменит. " : "") + dtTxt(ts) + " сообщение в MAX получат: " + r.users + " " + plural(r.users, "пользователь", "пользователя", "пользователей") + ". Запланировать?"))) return;
      try { await call("adm_news", { op: "sched", t: v.t, b: v.b, at: ts, silent: Q.checked }); if (!ps) sset(LS, DK, ""); m.close(); hap("n", "success"); toast("Запланировано: " + dtTxt(ts)); done(); } catch (x) { fail(x); }
      return;
    }
    if (send && !(await ask((n0 ? "Разослать новость ещё раз: " : "Разослать новость: ") + r.users + " " + plural(r.users, "пользователь получит", "пользователя получат", "пользователей получат") + " сообщение в MAX. Продолжить?"))) return;
    const bt = m.querySelector("#nwo"); bt.disabled = true;
    try {
      await call("adm_news", Object.assign({ op: n0 ? "edit" : "add", t: v.t, b: v.b, send: send, silent: Q.checked }, n0 ? { id: n0.id } : {}));
      if (!n0) sset(LS, DK, "");
      m.close(); hap("n", "success"); toast(n0 ? "Новость изменена" : send ? "Опубликовано — рассылка пошла" : "Новость опубликована"); done();
    } catch (x) { fail(x); bt.disabled = false; }
  };
}
async function newsAdmin(box, again) {
  let r;
  try { r = await call("adm_news", { op: "list" }); } catch (x) { box.innerHTML = ""; return; }
  const st = (n) => !n.sent ? "не рассылалась" : n.sent.done ? "доставлено " + n.sent.ok + " из " + n.sent.tot + (n.sent.bad ? ", не дошло " + n.sent.bad : "") : "рассылается… " + (n.sent.ok + n.sent.bad) + " из " + n.sent.tot;
  // Каждая новость — как её увидят в боте: пузырь сообщения, под ним — полоса доставки
  const dlv = (n) => {
    if (!n.sent) return '<div class="nwd"><span class="muted">' + ic("bell") + " в MAX не рассылалась — видна в приложении и на сайте</span></div>";
    const t = Math.max(1, n.sent.tot), ok = Math.round((n.sent.ok / t) * 100), bad = Math.round((n.sent.bad / t) * 100);
    return '<div class="nwd"><div class="nwdl"><i class="ok" style="width:' + ok + '%"></i><i class="bad" style="width:' + bad + '%"></i></div><span class="muted">' + e(st(n)) + "</span></div>";
  };
  box.innerHTML = '<div class="card"><div class="chead"><h2>' + ic("news") + ' Новости</h2><button id="nwa">' + ic("pen") + "Написать</button></div>" +
    (r.later ? '<div class="nwlt"><span class="tic">' + ic("clock") + '</span><div class="t"><b>' + e(r.later.t) + '</b><div class="muted">Уйдёт всем ' + e(dtTxt(r.later.ts)) + '</div></div><button class="sec" id="nwlx">' + ic("x") + "Отменить</button></div>"
      : festNY() === "pre" && r.bot ? '<div class="nwlt"><span class="tic">' + ic("gift") + '</span><div class="t"><b>Поздравить всех с Новым годом</b><div class="muted">Текст готов — поправьте и выберите время</div></div><button id="nwny">Поздравить</button></div>' : "") +
    (r.news.length ? r.news.slice(0, 6).map((n) => '<div class="nwi"><div class="bub mxm"><div class="bubh">' + ic("bell") + " JS Mail · " + fmtD(n.ts) + "</div><b>" + e(n.t) + '</b><div class="bubt nwb clamp">' + nmd(n.b || "") + "</div></div>" + dlv(n) +
      '<div class="act"><button class="sec ib" data-nwe="' + e(n.id) + '" aria-label="Изменить" title="Изменить">' + ic("pen") + '</button><button class="sec ib" data-nwd="' + e(n.id) + '" aria-label="Удалить" title="Удалить">' + ic("trash") + "</button></div></div>").join("")
      : empty("news", "Новостей пока нет", "Новость увидят все пользователи на «Мой ящик» в мини-приложении и на сайте, а бот пришлёт её в MAX.", "", "empty-news")) + "</div>";
  if (box.querySelector("#nwny")) box.querySelector("#nwny").onclick = () => nyGreet(r, () => newsAdmin(box, 0));
  if (box.querySelector("#nwlx")) box.querySelector("#nwlx").onclick = async () => {
    if (!(await ask("Отменить отправку? Новость не увидит никто, текст не сохранится."))) return;
    try { await call("adm_news", { op: "unsched" }); toast("Отправка отменена"); newsAdmin(box, 0); } catch (x) { fail(x); }
  };
  box.querySelector("#nwa").onclick = () => newsEdit(r, null, () => newsAdmin(box, 0));
  box.querySelectorAll("[data-nwe]").forEach((b) => (b.onclick = () => newsEdit(r, r.news.find((n) => n.id === b.dataset.nwe), () => newsAdmin(box, 0))));
  box.querySelectorAll("[data-nwd]").forEach((b) => (b.onclick = async () => {
    if (!(await ask("Удалить новость? Сообщения в MAX останутся у людей."))) return;
    try { await call("adm_news", { op: "del", id: b.dataset.nwd }); toast("Удалено"); newsAdmin(box, 0); } catch (x) { fail(x); }
  }));
  if ((again || 0) < 40 && r.news.some((n) => n.sent && !n.sent.done)) setTimeout(() => { if (box.isConnected) newsAdmin(box, (again || 0) + 1); }, 4000);
}
