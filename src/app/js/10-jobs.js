// ---------- Задания на сервере: запуск и ход
const JOBN = { update: "Обновление контейнеров", selfupdate: "Обновление JS Mail", backup: "Бэкап", health: "Проверка сервера", testsend: "Тест доставки", testru: "Яндекс, Mail.ru и Gmail", sslrenew: "Продление SSL", synccerts: "Сертификаты", rollback: "Откат контейнеров", selfrollback: "Возврат прежней версии JS Mail", install: "Применение настроек", ncapps: "Приложения Nextcloud", wmrc: "Переход на Roundcube", wmnc: "Переход на Nextcloud", osupd: "Обновление Debian", reboot: "Перезагрузка сервера" };
const JOBASK = { backup: "Сделать бэкап сейчас? Почта остановится примерно на минуту.",
  update: "Обновить контейнеры? Сначала делается бэкап, при сбое — автооткат. Почта и сайты будут недоступны несколько минут.",
  selfupdate: "Обновить JS Mail до новой версии? Панель перезапустится.",
  selfrollback: "Вернуть прежнюю версию JS Mail? Почта и настройки не меняются, панель перезапустится.",
  osupd: "Обновить пакеты Debian? Почта не останавливается. Если обновится ядро, потом понадобится перезагрузка." };
const TYPET = { reboot: "Почта, сайты и панель будут недоступны 1–3 минуты. Бот напишет до и после.", wmrc: "Почта не остановится, но веб-почта будет недоступна несколько минут.", wmnc: "Почта не остановится, но веб-почта будет недоступна несколько минут." };
async function runJob(job) {
  if (JOBASK[job] && !(await ask(JOBASK[job]))) return;
  let typed = "";
  if (TYPEW[job] && (typed = await askTyped(JOBN[job] + "?", TYPET[job] || "", TYPEW[job], "Начать")) === null) return;
  const r = await call("adm_job", { job: job, typed: typed });
  toast(r.message || "Запущено");
  if (r.track) { if (TAB === "dash") vDash(); else go("dash"); }
}
let JOBT = null;
function jobHtml(j) {
  if (!j) return "";
  const el = Math.max(0, (j.end || j.now || 0) - j.t0), name = JOBN[j.act] || "Задание";
  const sec = (x) => (x < 60 ? x + " с" : Math.floor(x / 60) + " мин " + (x % 60) + " с");
  if (j.state === "queued" || j.state === "run") {
    const p = j.total ? Math.min(100, Math.round(((j.n - 0.5) * 100) / j.total)) : 0;
    return '<div class="jp"><div class="jt"><span>' + e(name) + '</span><span class="muted">' + sec(el) + "</span></div>" +
      '<div class="muted">' + (j.state === "queued" ? "Запускаю…" : j.total ? "Шаг " + j.n + " из " + j.total + (j.step ? ": " + e(j.step) : "") : e(j.step || "Выполняется…")) + "</div>" +
      '<div class="bar' + (j.total ? "" : " ind") + '"><i style="width:' + Math.max(4, p) + '%"></i></div>' + (j.offline ? '<div class="muted" style="margin-top:6px">Связь с сервером прервалась — службы перезапускаются, жду…</div>' : "") + "</div>";
  }
  if (j.state === "fail") return '<div class="jp fail"><div class="jt"><span>' + ic("x") + " " + e(name) + ' — ошибка</span></div><div class="muted">' + e(j.msg || "Подробности — в сообщении бота в MAX.") + "</div></div>";
  return '<div class="jp ok"><div class="jt"><span>' + ic("ok") + " " + e(name) + ' — готово</span><span class="muted">за ' + sec(el) + "</span></div>" +
    (j.act === "selfupdate" ? '<div class="btns"><button data-reload>' + ic("refresh") + "Перезапустить панель</button></div>" : "") + "</div>";
}
const jobLive = (j) => !!j && (j.state === "queued" || j.state === "run");
// Следим за заданием, пока открыт «Обзор»: ход — в карточке, итог — всплывашкой
function trackJob() {
  if (JOBT) return;
  let miss = 0, last = null;
  const t0 = Date.now();
  const tick = async () => {
    const box = $("#jobbox");
    if (TAB !== "dash" || !box || Date.now() - t0 > 3600e3) { JOBT = null; return; }
    let j;
    try { j = (await call("adm_jobst")).job; miss = 0; } catch (x) { miss++; j = last ? Object.assign({}, last, { offline: true }) : null; }
    const box2 = $("#jobbox");
    if (j && box2) { if (!j.offline) last = j; box2.innerHTML = jobHtml(j); bindJob(box2); }
    if (j && !jobLive(j)) {
      JOBT = null;
      if (j.state === "fail") toast((JOBN[j.act] || "Задание") + ": ошибка", true); else toast((JOBN[j.act] || "Задание") + " — готово");
      if (["update", "wmrc", "wmnc"].includes(j.act)) setTimeout(() => { if (TAB === "dash") vDash(); }, 1500);
      return;
    }
    JOBT = setTimeout(tick, miss ? 6000 : 3000);
  };
  JOBT = setTimeout(tick, 1500);
}
function bindJob(root) { root.querySelectorAll("[data-reload]").forEach((b) => (b.onclick = () => location.reload())); }

// Быстрые действия: кнопка «+»
function quick() {
  const it = [["userp", "Новый ящик", "адрес, имя и квота — пароль сразу", newBox], ["ticket", "Приглашение", "ссылка или QR-код для пользователей", newInvite],
    ["check", "Проверить сервер", "итог придёт в MAX", () => runJob("health")], ["send", "Тест доставки", "примут ли Яндекс, Mail.ru и Gmail", () => runJob("testsend")], ["mail", "Тест на адрес", "письмо на ваш Gmail или Яндекс с каждого домена", sendTo],
    ["cloud", "Бэкап сейчас", "почта остановится примерно на минуту", () => runJob("backup")]];
  const m = sheet('<h3>Быстрые действия</h3><div class="qa">' + it.map((x, i) => '<button data-q="' + i + '"><span class="tic">' + ic(x[0]) + "</span><span>" + x[1] + "<small>" + x[2] + "</small></span></button>").join("") + "</div>");
  m.querySelectorAll("[data-q]").forEach((b) => (b.onclick = () => { m.close(); Promise.resolve().then(it[Number(b.dataset.q)][3]).catch(fail); }));
}
// Тест доставки на свой адрес: письмо с каждого домена (или с одного)
async function sendTo() {
  const d = await call("boxes");
  if (!d.domains.length) return toast("Сначала подключите почтовый домен", true);
  let last = ""; try { last = localStorage.getItem("jsm-sendto") || ""; } catch (x) {}
  const m = sheet("<h3>" + ic("send") + " Тест на адрес</h3>" +
    '<div class="lbl">Куда отправить</div><input id="sto" type="email" placeholder="you@gmail.com" autocapitalize="off" autocomplete="email" spellcheck="false" value="' + e(last) + '">' +
    (d.domains.length > 1 ? '<div class="lbl">С какого домена</div><select id="sdm" data-t="Домен"><option value="all">Со всех доменов — ' + d.domains.length + " " + plural(d.domains.length, "письмо", "письма", "писем") + "</option>" + d.domains.map((x) => '<option value="' + e(x) + '">' + e(x) + "</option>").join("") + "</select>" : "") +
    '<div class="muted" style="margin-top:8px">Письмо уйдёт с временного ящика js-mail-test@домен (он удалится сам). Откройте его и проверьте «Показать оригинал»: SPF, DKIM и DMARC должны быть PASS. Итог придёт в MAX через 1–3 минуты.</div>' +
    '<div class="btns"><button id="sgo">' + ic("send") + "Отправить</button></div>");
  const to = m.querySelector("#sto");
  setTimeout(() => to.focus(), 50);
  m.querySelector("#sgo").onclick = async () => {
    const v = to.value.trim().toLowerCase(), dm = m.querySelector("#sdm");
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(v)) return toast("Проверьте адрес", true);
    const b = m.querySelector("#sgo"); b.disabled = true;
    try { const r = await call("adm_job", { job: "sendto", to: v, dom: dm ? dm.value : "" }); try { localStorage.setItem("jsm-sendto", v); } catch (x) {} m.close(); toast(r.message || "Отправляю"); }
    catch (x) { b.disabled = false; fail(x); }
  };
}
// Шапка на компьютере
let BOXQ = "", BFLT = "";
function boxFilter() {
  const q = BOXQ.trim().toLowerCase();
  let n = 0;
  document.querySelectorAll('#main[data-v=boxes] .swr, #main[data-v=boxes] .btab tbody tr').forEach((r) => {
    r.hidden = (!!q && !r.textContent.toLowerCase().includes(q)) || (!!BFLT && !(r.dataset.f || "").split(" ").includes(BFLT));
    if (!r.hidden) n++;
  });
  const z = $("#bnone"); if (z) z.hidden = n > 0;
}
// Признаки ящика для быстрых фильтров: почти полный, не заходил, не отправляет
const boxFlags = (b) => [b.q > 0 && pct(b.used, b.q) >= 80 ? "full" : "", seenBest(b.seen) ? "" : "nolog", b.send ? "" : "nosend"].filter(Boolean).join(" ");
// Сортировка таблицы ящиков: a — адрес, u — место, s — последний вход
let BSORT = { k: "a", d: 1 };
function boxTable(list) {
  const key = (b) => BSORT.k === "u" ? (b.q > 0 ? b.used / b.q : 0) * 1e12 + b.used : BSORT.k === "s" ? ((seenBest(b.seen) || [0])[0] || 0) : b.a.toLowerCase();
  const l = list.slice().sort((x, y) => { const a = key(x), b = key(y); return (a < b ? -1 : a > b ? 1 : 0) * BSORT.d; });
  const th = (k, t) => '<th data-s="' + k + '">' + t + (BSORT.k === k ? ic(BSORT.d > 0 ? "up" : "down") : "") + "</th>";
  return '<table class="btab"><thead><tr><th class="cb"><input type="checkbox" id="ball" aria-label="Выбрать все"></th>' + th("a", "Ящик") + th("u", "Место") + th("s", "Последний вход") + "<th>Ограничения</th></tr></thead><tbody>" +
    l.map((b) => {
      const p = pct(b.used, b.q), sb = seenBest(b.seen);
      return '<tr data-a="' + e(b.a) + '" data-f="' + boxFlags(b) + '"><td class="cb"><input type="checkbox" data-c="' + e(b.a) + '" aria-label="Выбрать ' + e(b.a) + '"></td>' +
        '<td><div class="bt1">' + avatar(b.name, b.a, b.ph) + '<div style="min-width:0"><b>' + e(b.a) + "</b>" + lnkChip(b) + (b.name || b.user ? '<div class="muted">' + (b.user ? MXI(b.user) + " " : "") + e(b.name || "") + "</div>" : "") + "</div></div></td>" +
        "<td>" + (b.q > 0 ? '<div class="bqr"><div class="bar bq"><i class="' + (p >= 90 ? "bad" : p >= 70 ? "warn" : "ok") + '" style="width:' + Math.max(2, p) + '%"></i></div><b class="bqp ' + (p >= 90 ? "bad" : p >= 70 ? "warn" : "") + '">' + p + '%</b></div><div class="muted">' + fmtB(b.used) + " из " + fmtB(b.q) + "</div>" : '<div class="bar inf"></div><div class="muted">' + fmtB(b.used) + " · без ограничения</div>") + "</td>" +
        "<td>" + (sb ? '<span class="bsn ' + ((Date.now() / 1000 - sb[0]) < 86400 ? "on" : (Date.now() / 1000 - sb[0]) < 30 * 86400 ? "" : "old") + '"></span>' + ago(sb[0]) : '<span class="bsn old"></span><span style="color:var(--warn)">не заходил</span>') + "</td>" +
        // Статус — только когда что-то не так: зелёная плашка у каждой строки лишь шумит
        "<td>" + (b.send ? "" : '<span class="pill bad">не отправляет</span>') +
        // Быстрые действия появляются при наведении на строку
        '<span class="rha"><button class="sec ib" data-rp="' + e(b.a) + '" title="Новый пароль" aria-label="Пароль">' + ic("key") + '</button><button class="sec ib" data-rq="' + e(b.a) + '" data-u="' + (b.used || 0) + '" data-q="' + (b.q || 0) + '" title="Размер ящика" aria-label="Размер">' + ic("gauge") + '</button><button class="sec ib" data-rv="' + e(b.a) + '" data-n="' + e(b.user || b.name || "") + '" title="Открыть как пользователь" aria-label="Открыть как пользователь">' + ic("eye") + "</button>" + (ME.box && ME.box.toLowerCase() === b.a.toLowerCase() ? "" : '<button class="sec ib rdz" data-rd="' + e(b.a) + '" title="Удалить ящик" aria-label="Удалить ящик">' + ic("trash") + "</button>") + "</span></td></tr>";
    }).join("") + "</tbody></table>";
}
function bindBoxTable(M, d) {
  const sel = () => [...M.querySelectorAll("[data-c]:checked")].map((x) => x.dataset.c);
  const bulk = M.querySelector("#bulk");
  const upd = () => {
    const n = sel().length;
    bulk.hidden = !n; M.querySelector("#bseln").textContent = "Выбрано: " + n; document.body.classList.toggle("fbon", !!n);
    M.querySelectorAll("tbody tr").forEach((r) => r.classList.toggle("chk", !!r.querySelector("[data-c]:checked")));
    const all = M.querySelector("#ball"), vis = [...M.querySelectorAll("tbody tr:not([hidden]) [data-c]")];
    all.checked = vis.length > 0 && vis.every((x) => x.checked); all.indeterminate = n > 0 && !all.checked;
  };
  M.querySelectorAll("[data-c]").forEach((c) => { c.onclick = (ev) => ev.stopPropagation(); c.onchange = upd; });
  M.querySelectorAll("td.cb").forEach((td) => (td.onclick = (ev) => { ev.stopPropagation(); if (ev.target.tagName !== "INPUT") { const c = td.querySelector("input"); c.checked = !c.checked; upd(); } }));
  M.querySelector("#ball").onchange = (ev) => { M.querySelectorAll("tbody tr:not([hidden]) [data-c]").forEach((x) => (x.checked = ev.target.checked)); upd(); };
  M.querySelectorAll("th[data-s]").forEach((h) => (h.onclick = () => { const k = h.dataset.s; BSORT = { k: k, d: BSORT.k === k ? -BSORT.d : k === "a" ? 1 : -1 }; hap("s"); vBoxes(d); }));
  M.querySelectorAll("[data-rp]").forEach((b) => (b.onclick = (ev) => { ev.stopPropagation(); passSheet(b.dataset.rp, false); }));
  M.querySelectorAll("[data-rq]").forEach((b) => (b.onclick = (ev) => { ev.stopPropagation(); quotaQuick(b.dataset.rq, Number(b.dataset.u), Number(b.dataset.q)); }));
  M.querySelectorAll("[data-rv]").forEach((b) => (b.onclick = (ev) => { ev.stopPropagation(); previewStart(b.dataset.rv, b.dataset.n); }));
  M.querySelectorAll("[data-rd]").forEach((b) => (b.onclick = (ev) => { ev.stopPropagation(); boxDel(b.dataset.rd, () => vBoxes()); }));
  M.querySelector("#bclr").onclick = () => { M.querySelectorAll("[data-c]").forEach((x) => (x.checked = false)); upd(); };
  const each = async (list, fn, okText) => {
    let ok = 0, bad = 0;
    for (const a of list) { try { await fn(a); ok++; } catch (x) { bad++; } }
    toast(okText + ": " + ok + (bad ? " · не вышло: " + bad : ""), bad > 0 && !ok);
    vBoxes();
  };
  M.querySelector("#bq").onclick = () => {
    const list = sel(); if (!list.length) return;
    const s = sheet("<h3>" + ic("gauge") + " Размер ящиков</h3><div class=\"muted\">Для " + list.length + " " + plural(list.length, "ящика", "ящиков", "ящиков") + ": " + list.slice(0, 4).map(e).join(", ") + (list.length > 4 ? " и др." : "") + '</div><div id="bqp" style="margin-top:10px"></div><div class="btns"><button id="bqs">' + ic("check") + "Применить</button></div>");
    const qp = qPicker(s.querySelector("#bqp"), null, null);
    s.querySelector("#bqs").onclick = () => { const q = qp.val(); if (!Number.isInteger(q)) return toast("Выберите размер", true); s.close(); each(list, (a) => mbcall(a, "quota", { gb: q }), "Размер изменён"); };
  };
  M.querySelector("#bsend").onclick = async () => {
    const list = sel(); if (!list.length) return;
    if (!(await ask("Запретить отправку писем для " + list.length + " " + plural(list.length, "ящика", "ящиков", "ящиков") + "? Принимать почту они продолжат."))) return;
    each(list, (a) => call("adm_send", { addr: a, on: false }), "Отправка запрещена");
  };
  M.querySelector("#bsendon").onclick = () => { const list = sel(); if (list.length) each(list, (a) => call("adm_send", { addr: a, on: true }), "Отправка разрешена"); };
  bulkExtra(M, sel);
}
function hdrX() {
  const x = $("#hx"); if (!x) return;
  const adm = admMode();
  // Видно, что открыта панель сервера: полоса над шапкой и щит у заголовка
  document.body.classList.toggle("admm", adm && !PREVIEW);
  x.innerHTML = (adm ? '<label class="hs">' + ic("search") + '<input id="hsq" type="search" placeholder="Найти ящик…" autocomplete="off"></label>' +
    '<button class="hb" id="hck" title="Проверить сервер — итог придёт в MAX">' + ic("check") + "<span>Проверить</span></button>" +
    '<button class="hb hbl" id="hbell" title="Проблем нет">' + ic("bell") + '<i id="hbn" hidden></i></button>' : "") +
    '<button class="hb" id="hrf" title="Обновить">' + ic("refresh") + "</button>" +
    (adm ? '<button class="hb pri" id="hnew" title="Новый ящик, приглашение, проверка, тест доставки, бэкап">' + ic("plus") + "<span>Создать</span></button>"
      : ME && ME.box && !PREVIEW ? '<span id="hacw"></span><button class="hb" id="hml" title="Все письма">' + ic("mail") + '<span>Почта</span></button><button class="hb pri" id="hcw" title="Новое письмо">' + ic("pen") + "<span>Написать</span></button>" : "");
  $("#hrf").onclick = () => { if (TAB) go(TAB); };
  // Телефон: аватар в шапке — меню «Мои ящики, профиль, выход»
  let hav = $("#hav");
  if (ME && !PREVIEW && (ME.box || ME.web)) {
    if (!hav) { hav = document.createElement("button"); hav.id = "hav"; hav.className = "hav"; hav.setAttribute("aria-label", "Мои ящики и профиль"); $("#hd").appendChild(hav); }
    hav.innerHTML = avatar(ME.name || ME.box || "", ME.box || "", (ME.prof && ME.prof.photo) || ME.mph || "", ME.prof && ME.prof.avc);
    hav.onclick = () => { hap("s"); acctMenu(); };
  } else if (hav) hav.remove();
  if (!adm) {
    if ($("#hml")) $("#hml").onclick = () => mailsPage();
    if ($("#hcw")) $("#hcw").onclick = () => compose();
    hdrAcc();
    return;
  }
  const q = $("#hsq");
  q.value = BOXQ;
  q.oninput = async () => { BOXQ = q.value; if (TAB !== "boxes") { await go("boxes"); q.focus(); } boxFilter(); };
  q.onkeydown = (ev) => { if (ev.key === "Escape") { q.value = ""; BOXQ = ""; boxFilter(); q.blur(); } };
  $("#hck").onclick = () => runJob("health").catch(fail);
  $("#hnew").onclick = quick;
  $("#hbell").onclick = () => notifSheet().catch(fail);
  if (!hdrX.np) { hdrX.np = setInterval(notifPoll, 60000); notifPoll(); }
  if (!hdrX.dl && /[?&]v=notif\b/.test(location.search)) { hdrX.dl = 1; setTimeout(() => notifSheet().catch(fail), 700); }
}
// Точка у логотипа: зелёная пульсирует — всё хорошо, красная — есть проблемы, жёлтая — проверка не шла
function pulse(kind) {
  const k = kind === "bad" ? "bad" : kind === "ok" ? "ok" : "warn";
  for (const host of [$("#tabs .sbh"), $("#hd")]) {
    if (!host) continue;
    let d = host.querySelector(".lpd");
    if (!d) { d = document.createElement("i"); d.className = "lpd"; host.appendChild(d); }
    d.className = "lpd " + k; d.title = k === "ok" ? "Сервер в порядке" : k === "bad" ? "Есть проблемы — смотрите «Проверку»" : "Проверка ещё не выполнялась";
  }
}
function hbell(n, kind) {
  HBN = [n, kind];
  if (admMode()) pulse(n ? "bad" : kind);
  const b = $("#hbell"), i = $("#hbn"); if (!b || !i) return;
  const t = n + NOTU;
  i.hidden = !t; i.textContent = t > 9 ? "9+" : String(t || "");
  b.classList.toggle("bad", !!n);
  b.title = (n ? n + " " + plural(n, "проблема", "проблемы", "проблем") : kind === "ok" ? "Проблем нет" : "Проверка ещё не выполнялась") + (NOTU ? " · новых уведомлений: " + NOTU : "") + " — открыть уведомления";
}
