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
async function vEvents() {
  const d = await call("adm_events");
  const flt = { all: () => true, bad: (x) => x.kind === "bad" || x.kind === "warn", login: (x) => x.icon === "🔐", adm: (x) => x.kind === "adm", upd: (x) => ["📦", "🔄", "💾"].includes(x.icon) };
  if (!flt[EVF]) EVF = "all";
  let h = '<div class="seg evf">' + [["all", "Все"], ["bad", "Проблемы"], ["login", "Входы"], ["adm", "Действия админа"], ["upd", "Обновления и бэкапы"]].map(([k, t]) => { const n = d.events.filter(flt[k]).length; return '<button class="' + (k === EVF ? "on" : "") + '" data-f="' + k + '">' + t + (n ? ' <span class="cnt">' + n + "</span>" : "") + "</button>"; }).join("") + "</div>";
  const list = d.events.filter(flt[EVF]);
  if (!list.length) h += '<div class="card">' + (EVF === "bad" ? empty("check", "Проблем не было", "За три дня на сервере всё шло гладко.", "", "all-ok") : EVF === "login" ? empty("lock", "Входов не было", "За три дня в ящики никто не входил из новых мест.") : empty("clock", "Тихо", "За три дня ничего не произошло.")) + "</div>";
  const dayName = (ts) => { const a = new Date(ts * 1000), n = new Date(); const t0 = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime() / 1000;
    return ts >= t0 ? "Сегодня" : ts >= t0 - 86400 ? "Вчера" : String(a.getDate()).padStart(2, "0") + "." + String(a.getMonth() + 1).padStart(2, "0"); };
  let cur = "";
  for (const x of list) {
    const dn = dayName(x.ts);
    if (dn !== cur) { if (cur) h += "</div>"; h += '<div class="day">' + dn + '</div><div class="card evt">'; cur = dn; }
    h += '<div class="ev k-' + e(x.kind || "info") + '"' + (x.go ? ' data-go="' + e(x.go) + '" style="cursor:pointer"' : "") + '><span class="i ' + e(x.kind) + '">' + ic(EVI[x.icon] || "more") + '</span><div class="t"><div>' + e(x.title) + '</div><div class="muted">' + (x.sub ? e(x.sub) : "") + '</div></div><time>' + hhmm(new Date(x.ts * 1000)) + "</time>" + (x.go ? ic("chev", "chev") : "") + "</div>";
  }
  if (cur) h += "</div>";
  h += '<div class="btns"><button class="sec" id="evrep">' + ic("list") + "Отчёт за месяц</button></div>";
  $("#main").innerHTML = h;
  $("#evrep").onclick = () => reportSheet("");
  $("#main").querySelectorAll("[data-f]").forEach((b) => (b.onclick = () => { EVF = b.dataset.f; hap("s"); vEvents(); }));
  $("#main").querySelectorAll("[data-go]").forEach((x) => (x.onclick = () => go(x.dataset.go)));
}
