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
  if (r.track) { if (TAB === "dash") vDash(); else go("dash"); } else watchJob(job);
}
// Проверка идёт в фоне: закончилась — обновляем открытый экран, чтобы решённая проблема сразу исчезла
async function watchJob(act) {
  if (PREVIEW || !["testsend", "testru", "sendto", "health"].includes(act)) return;
  const n = watchJob.n = (watchJob.n || 0) + 1, t0 = Date.now();
  while (Date.now() - t0 < 600000) {
    await new Promise((r) => setTimeout(r, 4000));
    if (watchJob.n !== n) return;
    if (document.hidden) continue;
    let j; try { j = (await call("adm_jobst")).job; } catch (x) { continue; }
    // Старое задание с тем же именем не считаем: наше началось после нажатия (по часам сервера)
    if (!j || j.act !== act || jobLive(j) || (j.now && j.t0 < j.now - (Date.now() - t0) / 1000 - 3)) continue;
    HLDT = 0;
    toast((JOBN[act] || "Задание") + (j.state === "fail" ? ": есть замечания — подробности в MAX" : " — готово"), j.state === "fail");
    if (TAB === "dash") vDash(); else if (/^c_|^more$/.test(TAB) && !BACK.length && VIEWS[TAB]) VIEWS[TAB][2]();
    return;
  }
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
function quick(ev) {
  const it = [["userp", "Новый ящик", "адрес, имя и квота — пароль сразу", newBox], ["ticket", "Приглашение", "ссылка или QR-код для пользователей", newInvite],
    ["check", "Проверить сервер", "итог придёт в MAX", () => runJob("health")], ["send", "Тест доставки", "примут ли Яндекс, Mail.ru и Gmail", () => runJob("testsend")], ["mail", "Тест на адрес", "письмо на ваш Gmail или Яндекс с каждого домена", sendTo],
    ["cloud", "Бэкап сейчас", "почта остановится примерно на минуту", () => runJob("backup")]];
  // Что создать — отдельной группой от проверок; на компьютере — меню под кнопкой, на телефоне — окно снизу
  const sh = async () => { const d = await call("boxes"); sharedNew(d.domains, () => { if (TAB === "boxes") go("boxes"); }); };
  const nw = async () => { const r = await call("adm_news", { op: "list" }); newsEdit(r, null, () => toast("Новость сохранена")); };
  it.splice(1, 0, ["userp", "Общий ящик", "один адрес на нескольких человек", sh]);
  it.splice(3, 0, ["news", "Новость", "в мини-приложении, на сайте и в MAX", nw]);
  // Проверки, тесты и бэкап — под одной кнопкой: раскрываются на месте
  const chk = '<button type="button" class="qck" aria-expanded="false"><span class="tic">' + ic("check") + "</span><span>Проверить<small>сервер, доставка писем, бэкап</small></span>" + ic("chev", "chev") + '</button><div class="qcb" hidden>' + "@@</div>";
  const btn = (x) => '<button data-q="' + it.indexOf(x) + '"><span class="tic">' + ic(x[0]) + "</span><span>" + x[1] + "<small>" + x[2] + "</small></span></button>";
  const body = (c) => '<div class="' + c + '">' + it.slice(0, 4).map(btn).join("") + chk.replace("@@", () => it.slice(4).map(btn).join("")) + "</div>";
  const fold = (r) => { const b = r.querySelector(".qck"), x = r.querySelector(".qcb"); b.onclick = () => { x.hidden = !x.hidden; b.setAttribute("aria-expanded", String(!x.hidden)); hap("s"); }; };
  const run = (k) => Promise.resolve().then(it[k][3]).catch(fail);
  const b0 = ev && ev.currentTarget;
  if (wide() && b0) {
    const old = document.querySelector(".qmenu"); if (old) { old.remove(); return; }
    const mm = document.createElement("div"); mm.className = "qmenu"; mm.setAttribute("role", "menu");
    mm.innerHTML = body("qmb"); fold(mm);
    const r = b0.getBoundingClientRect();
    mm.style.top = r.bottom + 8 + "px"; mm.style.right = Math.max(8, innerWidth - r.right) + "px";
    document.body.appendChild(mm);
    const off = (e2) => { if (!mm.contains(e2.target) && e2.target !== b0 && !b0.contains(e2.target)) shut(); };
    const esc = (e2) => { if (e2.key === "Escape") shut(); };
    const shut = () => { mm.remove(); document.removeEventListener("mousedown", off); document.removeEventListener("keydown", esc); };
    setTimeout(() => { document.addEventListener("mousedown", off); document.addEventListener("keydown", esc); });
    mm.querySelectorAll("[data-q]").forEach((b) => (b.onclick = () => { shut(); run(Number(b.dataset.q)); }));
    return;
  }
  const m = sheet("<h3>Создать</h3>" + body("qa")); fold(m);
  m.querySelectorAll("[data-q]").forEach((b) => (b.onclick = () => { m.close(); run(Number(b.dataset.q)); }));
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
    try { const r = await call("adm_job", { job: "sendto", to: v, dom: dm ? dm.value : "" }); try { localStorage.setItem("jsm-sendto", v); } catch (x) {} m.close(); toast(r.message || "Отправляю"); watchJob("sendto"); }
    catch (x) { b.disabled = false; fail(x); }
  };
}
// Шапка на компьютере
let BOXQ = "", BFLT = "";
function boxFilter() {
  const q = BOXQ.trim().toLowerCase();
  let n = 0;
  document.querySelectorAll('#main[data-v=boxes] .swr, #main[data-v=boxes] .btab tbody tr, #main[data-v=boxes] .bxk').forEach((r) => {
    r.hidden = (!!q && !r.textContent.toLowerCase().includes(q)) || (!!BFLT && !(r.dataset.f || "").split(" ").includes(BFLT));
    if (!r.hidden) n++;
  });
  const z = $("#bnone"); if (z) z.hidden = n > 0;
}
// Признаки ящика для быстрых фильтров: почти полный, не заходил, не отправляет
const boxFlags = (b) => [b.q > 0 && pct(b.used, b.q) >= 80 ? "full" : "", seenBest(b.seen) ? "" : "nolog", b.send ? "" : "nosend"].filter(Boolean).join(" ");
// Сортировка таблицы ящиков: a — адрес, u — место, s — последний вход
let BSORT = { k: "a", d: 1 };
// Рост ящика: снимок размера на 1-е число каждого месяца (до полугода) и сейчас
function grow(b) { const g = b.gh || []; return g.length ? (b.used || 0) - g[g.length - 1][1] : null; }
function growHtml(b) {
  const v = grow(b), pt = (b.gh || []).map((x) => x[1]).concat(b.used || 0);
  if (v === null) return '<span class="muted">нет данных</span>';
  // Рост меньше мегабайта — ровная серая линия: иначе пара килобайт растягивалась на всю высоту
  const flat = Math.abs(v) < 1048576;
  if (flat) pt.fill(0);
  const mx = Math.max(...pt), mn = Math.min(...pt), W = 64, H = 20;
  const xy = pt.map((y, i) => ((i / Math.max(1, pt.length - 1)) * W).toFixed(1) + "," + (H - 2 - (mx > mn ? (y - mn) / (mx - mn) : 0.5) * (H - 4)).toFixed(1)).join(" ");
  const fast = v > 1048576 * 100 && v > (b.used || 0) * 0.2;
  return '<span class="bgw' + (fast ? " fast" : flat ? " flat" : "") + '"><svg viewBox="0 0 ' + W + " " + H + '" width="' + W + '" height="' + H + '" aria-hidden="true"><polyline points="' + xy + '" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linejoin="round" stroke-linecap="round"/></svg><b>' + (flat ? "без изменений" : (v > 0 ? "+" : "−") + fmtB(Math.abs(v))) + "</b></span>";
}
function boxTable(list) {
  const key = (b) => BSORT.k === "g" ? grow(b) || 0 : BSORT.k === "u" ? (b.q > 0 ? b.used / b.q : 0) * 1e12 + b.used : BSORT.k === "s" ? ((seenBest(b.seen) || [0])[0] || 0) : b.a.toLowerCase();
  const l = list.slice().sort((x, y) => { const a = key(x), b = key(y); return (a < b ? -1 : a > b ? 1 : 0) * BSORT.d; });
  const th = (k, t) => '<th data-s="' + k + '">' + t + (BSORT.k === k ? ic(BSORT.d > 0 ? "up" : "down") : "") + "</th>";
  return '<table class="btab"><thead><tr><th class="cb"><input type="checkbox" id="ball" aria-label="Выбрать все"></th>' + th("a", "Ящик") + th("u", "Место") + th("g", "Рост за месяц").replace("<th ", '<th class="bgr" ') + th("s", "Последний вход") + '<th class="rhc" aria-label="Действия"></th></tr></thead><tbody>' +
    l.map((b) => {
      const p = pct(b.used, b.q);
      return '<tr data-a="' + e(b.a) + '" data-f="' + boxFlags(b) + '"><td class="cb"><input type="checkbox" data-c="' + e(b.a) + '" aria-label="Выбрать ' + e(b.a) + '"></td>' +
        '<td><div class="bt1">' + avatar(b.name, b.a, b.ph) + '<div style="min-width:0"><b>' + e(b.a) + "</b>" + (b.name || !b.send ? '<div class="muted">' + (b.send ? "" : '<b class="bxns">не отправляет</b>' + (b.name ? " · " : "")) + e(b.name || "") + "</div>" : "") + "</div></div></td>" +
        "<td>" + (b.q > 0 ? '<div class="bqr"><div class="bar bq"><i class="' + (p >= 90 ? "bad" : p >= 70 ? "warn" : "ok") + '" style="width:' + Math.max(2, p) + '%"></i></div><b class="bqp ' + (p >= 90 ? "bad" : p >= 70 ? "warn" : "") + '">' + p + '%</b></div><div class="muted">' + fmtB(b.used) + " из " + fmtB(b.q) + "</div>" : '<div class="bar inf"></div><div class="muted">' + fmtB(b.used) + " · без ограничения</div>") + "</td>" +
        "<td class=\"bgr\">" + growHtml(b) + "</td>" +
        "<td>" + seenLine(b.seen, true) + "</td>" +
        // «Не отправляет» — у адреса; в последней колонке только быстрые действия при наведении
        '<td class="rhc">' +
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
// Общий поиск в шапке: ящики, пользователи MAX, разделы настроек и отчётов; адрес целиком — «Где письмо?».
// На странице «Ящики» поле, как раньше, фильтрует таблицу.
const GS = { bx: null, us: null };
function gsBind(q) {
  const lab = q.closest(".hs"); let dd = null, sel = 0, res = [];
  const load = () => {
    if (!GS.bx) GS.bx = call0("boxes").then((d) => d.boxes || [], () => (GS.bx = null, []));
    if (!GS.us) GS.us = call0("adm_users").then((d) => d.users || [], () => (GS.us = null, []));
  };
  const close = () => { if (dd) dd.remove(); dd = null; };
  const pick = (r) => { close(); q.value = ""; BOXQ = ""; q.blur(); r.go(); };
  const draw = () => {
    if (!dd) { dd = document.createElement("div"); dd.className = "gsd"; dd.setAttribute("role", "listbox"); lab.appendChild(dd); }
    dd.innerHTML = res.length ? res.map((r, i) => '<button type="button" role="option" class="gsi' + (i === sel ? " on" : "") + '" data-i="' + i + '"><span class="tic">' + ic(r.i) + '</span><span class="t"><b>' + e(r.t) + "</b>" + (r.s ? "<small>" + e(r.s) + "</small>" : "") + '</span><span class="gsk">' + e(r.k) + "</span></button>").join("")
      : '<div class="gse">Ничего не нашлось</div>';
    dd.querySelectorAll("[data-i]").forEach((b) => (b.onmousedown = (ev) => { ev.preventDefault(); pick(res[Number(b.dataset.i)]); }));
  };
  const find = async () => {
    const v = q.value.trim().toLowerCase();
    if (TAB === "boxes") { close(); BOXQ = q.value; boxFilter(); return; }
    if (!v) { close(); return; }
    load();
    const has = (...xs) => xs.some((x) => String(x || "").toLowerCase().includes(v));
    const secs = [["dash", "home", "Обзор", ""], ["events", "clock", "События", ""], ["logins", "lock", "Входы", "кто и откуда входил в ящики за сутки"], ["boxes", "in", "Ящики", ""], ["people", "userp", "Пользователи", "заявки, приглашения, регистрация"],
      ...CFG.map((c) => [c[0], c[1], c[2], c[4]]), ...REP.map((r) => [r[0], r[1], r[2], ""])]
      .filter((x) => has(x[2], x[3])).slice(0, 4).map((x) => ({ i: x[1], t: x[2], s: x[3], k: "раздел", go: () => go(x[0]) }));
    const [bx, us] = await Promise.all([GS.bx || [], GS.us || []]);
    if (q.value.trim().toLowerCase() !== v) return;
    const boxes = bx.filter((b) => has(b.a, b.name, b.user)).slice(0, 6).map((b) => ({ i: "mail", t: b.a, s: b.name || b.user || "", k: "ящик", go: () => boxSheet(b.a) }));
    const users = us.filter((u) => has(u.name, u.addr)).slice(0, 3).map((u) => ({ i: "user", t: u.name || u.addr, s: u.addr, k: "MAX", go: () => { PTAB = "users"; go("people"); } }));
    res = [...boxes, ...users, ...secs];
    if (/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(v)) res.push({ i: "search", t: "Где письмо: " + v, s: "что сервер делал с письмами этого адреса", k: "журнал", go: () => { TRQ = v; go("r_trace"); } });
    sel = 0; draw();
  };
  q.onfocus = load;
  q.oninput = () => { find().catch(() => null); };
  q.onblur = () => setTimeout(close, 150);
  q.onkeydown = (ev) => {
    if (ev.key === "Escape") { q.value = ""; BOXQ = ""; if (TAB === "boxes") boxFilter(); close(); q.blur(); return; }
    if (!dd || !res.length) return;
    if (ev.key === "ArrowDown" || ev.key === "ArrowUp") { ev.preventDefault(); sel = (sel + (ev.key === "ArrowDown" ? 1 : res.length - 1)) % res.length; draw(); }
    else if (ev.key === "Enter") { ev.preventDefault(); pick(res[sel]); }
  };
}
function hdrX() {
  const x = $("#hx"); if (!x) return;
  const adm = admMode() && !PREVIEW;
  // Видно, что открыта панель сервера: полоса над шапкой и щит у заголовка
  document.body.classList.toggle("admm", adm);
  x.innerHTML = (adm ? '<label class="hs">' + ic("search") + '<input id="hsq" type="search" placeholder="Поиск: ящик, человек, раздел…" autocomplete="off"></label>' +
    '<button class="hb" id="hck" title="Проверить сервер — итог придёт в MAX">' + ic("check") + "<span>Проверить</span></button>" +
    '<button class="hb hbl" id="hbell" title="Проблем нет">' + ic("bell") + '<i id="hbn" hidden></i></button>' : "") +
    (adm ? '<button class="hb pri" id="hnew" title="Новый ящик, приглашение, проверка, тест доставки, бэкап">' + ic("plus") + "<span>Создать</span></button>"
      : ME && ME.box && !PREVIEW ? '<span id="hacw"></span><button class="hb pri" id="hcw" title="Новое письмо">' + ic("pen") + "<span>Написать</span></button>" : "");
  // Вместо кнопки «Обновить»: вернулись на вкладку через минуту и больше — страница перечитывается сама
  // (не трогаем открытое окно, письмо и набор текста)
  if (!hdrX.vis) {
    hdrX.vis = 1; let hid = 0;
    document.addEventListener("visibilitychange", () => {
      if (document.hidden) { hid = Date.now(); return; }
      const busy = document.querySelector(".modal") || (document.activeElement && /^(INPUT|TEXTAREA|SELECT)$/.test(document.activeElement.tagName)) || document.activeElement?.isContentEditable;
      if (hid && Date.now() - hid > 60000 && TAB && !busy && !["mail", "my"].includes(TAB)) go(TAB);
      hid = 0;
    });
  }
  // Телефон: аватар в шапке — меню «Мои ящики, профиль, выход»
  let hav = $("#hav");
  if (ME && !PREVIEW && (ME.box || ME.web)) {
    if (!hav) { hav = document.createElement("button"); hav.id = "hav"; hav.className = "hav"; hav.setAttribute("aria-label", "Мои ящики и профиль"); $("#hd").appendChild(hav); }
    hav.innerHTML = avatar(ME.name || ME.box || "", ME.box || "", (ME.prof && ME.prof.photo) || ME.mph || "", ME.prof && ME.prof.avc);
    hav.onclick = () => { hap("s"); acctMenu(); };
  } else if (hav) hav.remove();
  if (!adm) {
    if ($("#hcw")) $("#hcw").onclick = () => compose();
    hdrAcc();
    return;
  }
  const q = $("#hsq");
  q.value = BOXQ;
  gsBind(q);
  $("#hck").onclick = () => runJob("health").catch(fail);
  $("#hnew").onclick = (ev) => quick(ev);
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
