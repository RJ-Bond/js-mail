// ---------- События (администратор)
let EVF = "all";
// Как сменить веб-почту: только из консоли сервера (с бэкапом и вопросами)
// Смена веб-почты прямо отсюда: задание на сервере (бэкап, остановка старой, запуск новой), ход — в «Обзоре», итог — в MAX
function wmSwitch(d) {
  const rc = !d.wm.rc, to = rc ? "Roundcube" : "Nextcloud", job = rc ? "wmrc" : "wmnc", cmd = "sudo js-mail webmail " + to.toLowerCase();
  const dom = (rc ? "webmail." : "cloud.") + (d.wm.md || (ME.host || "").replace(/^mail\./, ""));
  const li = (i, t) => '<div class="wmi"><span class="tic">' + ic(i) + "</span><span>" + t + "</span></div>";
  const s = sheet("<h3>" + ic("refresh") + " Перейти на " + to + "</h3>" +
    '<p class="muted">Сейчас — <b>' + e(d.wm.label) + "</b>. " + (rc ? "Roundcube — только веб-почта, около 100 МБ памяти." : "Nextcloud — облако: файлы, календари, контакты и почта; нужно от 4 ГБ памяти.") + "</p>" +
    '<div class="wml">' +
    (rc ? li("cloud", "Nextcloud остановится — файлы и календари станут недоступны, но его данные сохранятся: можно вернуться") : li("mail", "Roundcube остановится")) +
    li("globe", "Адрес: <b>" + e(dom) + "</b> — у регистратора нужна A-запись на этот сервер") +
    li("cloud", "Сначала — бэкап, если он настроен") + li("mail", "Почта не останавливается, ящики и письма не меняются") +
    (rc ? "" : li("sliders", "Новый Nextcloud потом настраивается в мастере AIO — адрес пришлёт бот")) +
    li("clock", "Займёт несколько минут; ход — на «Обзоре», итог придёт в MAX") + "</div>" +
    '<div class="btns"><button id="wmgo">' + ic(rc ? "mail" : "cloud") + "Перейти на " + to + "</button></div>" +
    '<details class="wmcl"><summary>Или в консоли сервера</summary><div class="secret">' + e(cmd) + '</div><div class="btns"><button class="sec" id="wmc">' + ic("copy") + "Скопировать команду</button></div></details>");
  s.querySelector("#wmc").onclick = () => copyText(cmd, "Команда скопирована");
  s.querySelector("#wmgo").onclick = async (ev) => {
    const b = ev.currentTarget; b.disabled = true;
    try { await runJob(job); s.close(); } catch (x) { fail(x); b.disabled = false; }
  };
}
let EVSEL = "";
const EVKN = { bad: "Проблема", warn: "Внимание", ok: "Успешно", info: "Сведения", adm: "Действие администратора" };
// Подробности события: на компьютере — панелью справа, на телефоне — листом снизу
function evDetail(x) {
  const dt = new Date(x.ts * 1000);
  return '<div class="evd"><div class="evdh"><span class="tic big" style="--c:' + EVC(x) + '">' + ic(EVI[x.icon] || "more") + '</span><div><span class="pill ' + (x.kind === "bad" ? "bad" : x.kind === "warn" ? "warn" : x.kind === "ok" ? "ok" : "") + '">' + e(EVKN[x.kind] || "Событие") + "</span>" +
    (x.nw ? ' <span class="pill warn">новое место</span>' : "") + "<h3>" + e(x.title) + "</h3></div></div>" +
    (x.sub ? '<div class="evds">' + e(x.sub) + "</div>" : "") +
    '<div class="row"><span class="k">Когда</span><span class="v">' + String(dt.getDate()).padStart(2, "0") + "." + String(dt.getMonth() + 1).padStart(2, "0") + " в " + hhmm(dt) + " · " + ago(x.ts) + "</span></div>" +
    (x.ip ? '<div class="row"><span class="k">IP</span><span class="v mono">' + e(x.ip) + "</span></div>" : "") +
    (x.org ? '<div class="row"><span class="k">Провайдер</span><span class="v">' + flag(x.org) + e(x.org) + "</span></div>" : "") +
    (x.grp && x.grp.length > 1 ? '<div class="evgl">' + x.grp.slice(0, 30).map((y) => "<div><time>" + hhmm(new Date(y.ts * 1000)) + "</time><span>" + e(y.ip ? y.ip + (y.org ? " · " + y.org : "") : y.sub || y.title) + "</span></div>").join("") + "</div>" : "") +
    (x.nw ? '<div class="syh">' + ic("zap") + "<span>С этого места в ящик ещё не входили. Если это не владелец ящика — заблокируйте IP и смените пароль.</span></div>" : "") +
    '<div class="btns">' + (x.go ? '<button data-eg="' + e(x.go) + '">' + ic("chev") + (x.go === "people" ? "К заявкам" : "Открыть") + "</button>" : "") +
    (x.ip ? '<button class="sec" data-cp="' + e(x.ip) + '">' + ic("copy") + "IP</button>" : "") +
    (x.icon === "🔐" ? '<button class="sec" data-bot="e/logins">' + ic("lock") + "Входы за сутки</button>" : "") +
    (x.icon === "🛡" || x.nw ? '<button class="sec" data-bot="e/unban">' + ic("shield") + "Блокировки</button>" : "") + "</div></div>";
}
function bindEvd(root) {
  root.querySelectorAll("[data-eg]").forEach((b) => (b.onclick = () => go(b.dataset.eg)));
  root.querySelectorAll("[data-cp]").forEach((b) => (b.onclick = () => copyText(b.dataset.cp, "IP скопирован")));
  root.querySelectorAll("[data-bot]").forEach((b) => (b.onclick = () => botPage(b.dataset.bot, b.textContent.trim())));
}
async function vEvents() {
  const d = await call("adm_events");
  const flt = { all: () => true, bad: (x) => x.kind === "bad" || x.kind === "warn", login: (x) => x.icon === "🔐", adm: (x) => x.kind === "adm", upd: (x) => ["📦", "🔄", "💾"].includes(x.icon) };
  if (!flt[EVF]) EVF = "all";
  const list = d.events.filter(flt[EVF]), side = wide() && window.innerWidth >= 1100;
  const hc = hourChart(list);
  let h = '<div class="seg evf">' + [["all", "Все"], ["bad", "Проблемы"], ["login", "Входы"], ["adm", "Действия админа"], ["upd", "Обновления и бэкапы"]].map(([k, t]) => { const n = d.events.filter(flt[k]).length; return '<button class="' + (k === EVF ? "on" : "") + '" data-f="' + k + '">' + t + (n ? ' <span class="cnt">' + n + "</span>" : "") + "</button>"; }).join("") + "</div>";
  h += '<div class="card evch"><div class="chead"><h2>' + ic("chart") + ' По часам <span class="muted" style="font-weight:400">· 3 дня</span></h2><span class="legend"><span style="--c:var(--acc)">события</span><span style="--c:var(--bad)">проблемы</span></span></div>' + hc.html + '<div class="cd" id="hcd">' + list.length + " " + plural(list.length, "событие", "события", "событий") + " · проведите по графику</div></div>";
  let f = "";
  if (!list.length) f += '<div class="card">' + (EVF === "bad" ? empty("check", "Проблем не было", "За три дня на сервере всё шло гладко.", "", "all-ok") : EVF === "login" ? empty("lock", "Входов не было", "За сутки в ящики никто не входил.") : EVF === "adm" ? empty("shield", "Действий не было", "Здесь появится, кто и что менял в панели.") : empty("clock", "Тихо", "За три дня ничего не произошло.", "", "all-ok")) + "</div>";
  const dayName = (ts) => { const a = new Date(ts * 1000), n = new Date(); const t0 = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime() / 1000;
    return ts >= t0 ? "Сегодня" : ts >= t0 - 86400 ? "Вчера" : String(a.getDate()).padStart(2, "0") + "." + String(a.getMonth() + 1).padStart(2, "0"); };
  let cur = "";
  const GR = evGroup(list);
  GR.forEach((x, i) => {
    const dn = dayName(x.ts);
    if (dn !== cur) { if (cur) f += "</div>"; f += '<div class="day">' + dn + '</div><div class="card evt">'; cur = dn; }
    f += '<div class="ev k-' + e(x.kind || "info") + (x.nw ? " nwp" : "") + '" data-ei="' + i + '" tabindex="0"><span class="i ' + e(x.kind) + '" style="--c:' + EVC(x) + '">' + ic(EVI[x.icon] || "more") + '</span><div class="t"><div>' + e(x.title) + (x.nw ? ' <span class="pill warn">новое место</span>' : "") + '</div><div class="muted">' + (x.org ? flag(x.org) : "") + (x.sub ? e(x.sub) : "") + '</div></div><time>' + hhmm(new Date(x.ts * 1000)) + "</time>" + ic("chev", "chev") + "</div>";
  });
  if (cur) f += "</div>";
  f += '<div class="btns"><button class="sec" id="evrep">' + ic("list") + "Отчёт за месяц</button></div>";
  h += side ? '<div class="evsplit"><div class="evfeed">' + f + '</div><aside class="card evside" id="evside">' + empty("list", "Выберите событие", "Подробности, IP и что можно сделать — появятся здесь.") + "</aside></div>" : f;
  $("#main").innerHTML = h;
  const M = $("#main");
  $("#evrep").onclick = () => reportSheet("");
  M.querySelectorAll("[data-f]").forEach((b) => (b.onclick = () => { EVF = b.dataset.f; hap("s"); vEvents(); }));
  const open = (i) => {
    const x = GR[i]; if (!x) return;
    M.querySelectorAll("[data-ei]").forEach((r) => r.classList.toggle("sel", Number(r.dataset.ei) === i));
    if (side) { const sd = $("#evside"); sd.innerHTML = evDetail(x); bindEvd(sd); sd.classList.remove("in"); void sd.offsetWidth; sd.classList.add("in"); }
    else { const m = sheet(evDetail(x)); bindEvd(m); }
  };
  M.querySelectorAll("[data-ei]").forEach((r) => { r.onclick = () => { hap("s"); open(Number(r.dataset.ei)); }; r.onkeydown = (ev) => { if (ev.key === "Enter") open(Number(r.dataset.ei)); }; });
  // Переход из ленты «Обзора»: сразу показать нужное событие
  if (EVSEL) { const i = GR.findIndex((x) => x.grp.some((y) => y.ts + "|" + y.title === EVSEL)); EVSEL = ""; if (i >= 0) { open(i); const r = M.querySelector('[data-ei="' + i + '"]'); if (r) r.scrollIntoView({ block: "center" }); } }
  else if (side && list.length) open(0);
  // Подсказка над почасовым графиком
  const sv = M.querySelector("svg.hch"), out = M.querySelector("#hcd");
  scrub(sv, (x) => Math.floor(x / (760 / 72)), 72, (i) => {
    sv.querySelectorAll(".hl").forEach((r) => r.classList.toggle("on", Number(r.dataset.i) === i));
    const t = new Date((hc.h0 + i * 3600) * 1000);
    out.innerHTML = "<b>" + dayName(hc.h0 + i * 3600) + ", " + String(t.getHours()).padStart(2, "0") + ":00–" + String((t.getHours() + 1) % 24).padStart(2, "0") + ":00</b>: " + hc.all[i] + " " + plural(hc.all[i], "событие", "события", "событий") + (hc.bad[i] ? ', <span style="color:var(--bad)">проблем ' + hc.bad[i] + "</span>" : "");
  });
}
