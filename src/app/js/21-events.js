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
let EVSEL = "", EVH = 0;
const EVKN = { bad: "Проблема", warn: "Внимание", ok: "Успешно", info: "Сведения", adm: "Действие администратора" };
const evWhen = (ts) => { const d = new Date(ts * 1000); return String(d.getDate()).padStart(2, "0") + "." + String(d.getMonth() + 1).padStart(2, "0") + " в " + hhmm(d); };
// Место входа: new, known или wait (ещё не проверено); у группы — known, только если знакомы все
const evPl = (x) => (x.nw ? "new" : !x.pl ? "" : (x.grp || [x]).every((y) => y.pl === "known") ? "known" : "wait");
const evPlace = (x) => { const p = evPl(x); return p === "new" ? '<span class="pill warn">новое место</span>' : p === "known" ? '<span class="pill ok evkn">' + ic("check") + "знакомое место</span>" : ""; };
const evRow = (i, k, v) => '<div class="row"><span class="k">' + ic(i) + k + '</span><span class="v">' + v + "</span></div>";
// Подробности события: на компьютере — панелью справа, на телефоне — листом снизу
function evDetail(x) {
  return '<div class="evd"><div class="evdh"><span class="tic big" style="--c:' + EVC(x) + '">' + ic(EVI[x.icon] || "more") + '</span><div><span class="pill ' + (x.kind === "bad" ? "bad" : x.kind === "warn" ? "warn" : x.kind === "ok" ? "ok" : "") + '">' + e(EVKN[x.kind] || "Событие") + "</span>" +
    " " + evPlace(x) + "<h3>" + e(x.title) + "</h3></div></div>" +
    (x.sub && !x.via ? '<div class="evds">' + e(x.sub) + "</div>" : "") +
    // Откуда: флаг и страна крупно, под ними провайдер; рядом — если это адрес VPN или дата-центра
    (x.ip && (x.cc || x.org) ? '<div class="evpl"><span class="evfl">' + (evFlag(x) || ic("globe")) + '</span><div class="t"><b>' + e(ccName(x) || x.org) + "</b>" + (x.org && ccName(x) ? "<small>" + e(x.org) + "</small>" : "") + "</div>" + lgVpn(x) + "</div>" : "") +
    // Знакомое место или нет — прямым текстом: от этого зависит, надо ли что-то делать
    (evPl(x) === "new" ? '<div class="evst new">' + ic("zap") + "<div><b>Новое место</b><small>" + (x.nts ? "Первый вход отсюда — " + evWhen(x.nts) + ". " : "") + "Раньше в этот ящик отсюда не входили. Если это не владелец ящика — заблокируйте IP и смените пароль.</small></div></div>"
      : evPl(x) === "known" ? '<div class="evst ok">' + ic("check") + "<div><b>Знакомое место</b><small>Отсюда или через этого провайдера в ящик уже входили.</small></div></div>"
      : evPl(x) === "wait" ? '<div class="evst">' + ic("clock") + "<div><b>Место ещё проверяется</b><small>Вход совсем свежий — загляните через несколько минут.</small></div></div>" : "") +
    '<div class="evrs">' + evRow("clock", "Когда", evWhen(x.ts) + " · " + ago(x.ts)) +
    (x.via ? evRow(/IMAP|POP3/.test(x.via) ? "phone" : /SMTP/.test(x.via) ? "send" : "globe", "Чем", e(x.via[0].toUpperCase() + x.via.slice(1))) : "") +
    (x.n > 1 && !(x.grp && x.grp.length > 1) ? evRow("refresh", "Входов за сутки", String(x.n)) : "") +
    (x.ip ? evRow("pin", "IP", '<button type="button" class="evip mono" data-cp="' + e(x.ip) + '" aria-label="Скопировать IP" title="Скопировать">' + e(x.ip) + ic("copy") + "</button>") : "") + "</div>" +
    (x.grp && x.grp.length > 1 ? '<div class="evgh">' + ic("list") + (x.via ? "Все входы" : "Все события") + ' <span class="cnt">' + x.grp.length + '</span></div><div class="evgl">' + x.grp.slice(0, 30).map((y) => {
      const pl = y.ip ? [ccName(y), y.org].filter(Boolean).join(" · ") : "";
      return '<div><span class="evfl">' + (evFlag(y) || ic(y.ip ? "globe" : EVI[y.icon] || "more")) + '</span><span class="t"><b>' + e(pl || y.ip || y.sub || y.title) + "</b>" + (pl ? "<small>" + e(y.ip) + "</small>" : "") + "</span><time>" + hhmm(new Date(y.ts * 1000)) + "</time></div>"; }).join("") + "</div>" : "") +
    '<div class="btns evbt">' + (x.go ? '<button data-eg="' + e(x.go) + '">' + ic("chev") + (x.go === "people" ? "К заявкам" : "Открыть") + "</button>" : "") +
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
  if (EVSEL) EVH = 0;
  // Столбики по три часа; нажатый оставляет в списке только своё время
  const all = d.events.filter(flt[EVF]), side = wide() && window.innerWidth >= 1100, A = slotAxis(3), n24 = Array(24).fill(0), b24 = Array(24).fill(0);
  all.forEach((x) => { const i = A.at(x.ts); if (i >= 0) { n24[i]++; if (x.kind === "bad" || x.kind === "warn") b24[i]++; } });
  const hs = A.S.findIndex((x) => x.ts === EVH), list = hs < 0 ? all : all.filter((x) => A.at(x.ts) === hs);
  if (hs < 0) EVH = 0;
  let h = '<div class="seg evf">' + [["all", "Все"], ["bad", "Проблемы"], ["login", "Входы"], ["adm", "Действия админа"], ["upd", "Обновления и бэкапы"]].map(([k, t]) => { const n = d.events.filter(flt[k]).length; return '<button class="' + (k === EVF ? "on" : "") + '" data-f="' + k + '">' + t + (n ? ' <span class="cnt">' + n + "</span>" : "") + "</button>"; }).join("") + "</div>";
  h += '<div class="card evch"><div class="chead"><h2>' + ic("chart") + ' По часам <span class="muted" style="font-weight:400">· 3 дня</span></h2><span class="legend"><span style="--c:var(--acc)">события</span><span style="--c:var(--bad)">проблемы</span></span></div>' + slotBars(A.S, [{ c: "var(--acc)", v: n24, b: b24 }], { sel: hs }) + '<div class="cd tbn">' + (hs < 0 ? all.length + " " + plural(all.length, "событие", "события", "событий") + (wide() && hintOn("evbar") ? " · нажмите на столбик, чтобы оставить это время" : "") : '<button type="button" class="sec evhx" id="evhx">' + A.S[hs].day + ", " + A.S[hs].t + " · " + list.length + ic("x") + "</button>") + "</div></div>";
  let f = "";
  if (!list.length) f += '<div class="card">' + (EVF === "bad" ? empty("check", "Проблем не было", "За три дня на сервере всё шло гладко.", "", "all-ok") : EVF === "login" ? empty("lock", "Входов не было", "За сутки в ящики никто не входил.", "", "all-ok") : EVF === "adm" ? empty("shield", "Действий не было", "Здесь появится, кто и что менял в панели.", "", "all-ok") : EVF === "upd" ? empty("up", "Обновлений и бэкапов не было", "За три дня сервер не обновлялся и копии не делались.", "", "all-ok") : empty("clock", "Событий не было", "За три дня на сервере ничего не произошло.", "", "all-ok")) + "</div>";
  const dayName = (ts) => { const a = new Date(ts * 1000), n = new Date(); const t0 = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime() / 1000;
    return ts >= t0 ? "Сегодня" : ts >= t0 - 86400 ? "Вчера" : String(a.getDate()).padStart(2, "0") + "." + String(a.getMonth() + 1).padStart(2, "0"); };
  let cur = "";
  // Телефон: метка места — в строке с провайдером, заголовок остаётся в одну строку
  const GR = evGroup(list), nar = !wide();
  GR.forEach((x, i) => {
    const dn = dayName(x.ts);
    if (dn !== cur) { if (cur) f += "</div>"; f += '<div class="day">' + dn + '</div><div class="card evt">'; cur = dn; }
    f += '<div class="ev k-' + e(x.kind || "info") + (x.nw ? " nwp" : "") + '" data-ei="' + i + '" tabindex="0"><span class="i ' + e(x.kind) + '" style="--c:' + EVC(x) + '">' + ic(EVI[x.icon] || "more") + '</span><div class="t"><div>' + e(x.title) + (nar ? "" : " " + evPlace(x)) + '</div><div class="muted' + (nar ? " evpr" : "") + '">' + (nar ? evPlace(x) : "") + "<span>" + evFlag(x) + e(evSub(x)) + "</span></div></div><time>" + hhmm(new Date(x.ts * 1000)) + "</time>" + ic("chev", "chev") + "</div>";
  });
  if (cur) f += "</div>";
  f += '<div class="btns"><button class="sec" id="evrep">' + ic("list") + "Отчёт за месяц</button></div>";
  h += side ? '<div class="evsplit"><div class="evfeed">' + f + '</div><aside class="card evside" id="evside">' + empty("list", "Выберите событие", "Подробности, IP и что можно сделать — появятся здесь.") + "</aside></div>" : f;
  $("#main").innerHTML = h;
  const M = $("#main");
  $("#evrep").onclick = () => reportSheet("");
  M.querySelectorAll("[data-f]").forEach((b) => (b.onclick = () => { EVF = b.dataset.f; EVH = 0; hap("s"); vEvents(); }));
  M.querySelectorAll(".evch [data-ti]").forEach((b) => (b.onclick = () => { const i = Number(b.dataset.ti); if (!n24[i]) return; hap("s"); EVH = i === hs ? 0 : A.S[i].ts; vEvents().catch(fail); }));
  if ($("#evhx")) $("#evhx").onclick = () => { EVH = 0; hap("s"); vEvents().catch(fail); };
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
}
// ---------- Входы за сутки: по ящикам — чем входил, откуда и когда; входы самого сервера свёрнуты
const lgVia = (v) => (/^(submission|smtp)/.test(v) ? ["send", "Отправка писем"] : /^(http|jmap)/.test(v) ? ["cloud", "Веб-почта и облако"] : /^sieve/.test(v) ? ["sliders", "Фильтры и автоответ"] : ["phone", "Почтовая программа"]);
const lgProto = (v) => (/^imap/.test(v) ? "IMAP" : /^pop3/.test(v) ? "POP3" : /^(submission|smtp)/.test(v) ? "SMTP" : "");
// Кнопка в строке: заблокировать адрес или снять блокировку; свой и внутренний не трогаем
const lgBtn = (x, a) => (x.inn || x.me ? "" : x.bl ? '<button type="button" class="sec lgq1" data-lub="' + e(x.ip) + '">' + ic("lock") + "Разблокировать</button>" : '<button type="button" class="sec dng lgq1" data-lbl="' + e(x.ip) + '" data-la="' + e(a || "") + '">' + ic("ban") + "Заблокировать IP</button>");
// Страна по коду — словами браузера на языке приложения; не умеет — как прислал сервер
const ccName = (x) => { try { return x.cc && (new Intl.DisplayNames([LANG === "en" ? "en" : "ru"], { type: "region" }).of(x.cc) || x.cn); } catch (y) { return x.cn; } };
// Почтовая программа ящика: указанная вручную, затем найденные по письмам; ни той ни другой — кнопка «Указать программу»
const muaIc = (x) => ic(x.k === "phone" ? "phone" : x.k === "pc" ? "laptop" : x.k === "web" ? "cloud" : "mail");
const muaChip = (x, t) => '<span class="lgc" title="' + t + '">' + muaIc(x) + "<b>" + e(x.n) + "</b>" + (x.os ? "<span>" + e(x.os) + "</span>" : "") + "</span>";
function muaChips(v, a) {
  v = v || {};
  const l = (v.l || []).filter((x) => !v.set || x.n !== v.set.n);
  const b = (t, i) => '<button type="button" class="lgc muab" data-mua="' + e(a) + '" data-mv="' + e(JSON.stringify(v.set || {})) + '" title="Указать программу" aria-label="Указать программу">' + ic(i) + (t ? "<span>" + t + "</span>" : "") + "</button>";
  return '<div class="mua">' + (v.set ? '<span class="muted">Программа</span>' + muaChip(v.set, "Указано вручную") + b("", "pen") : "") +
    (l.length ? '<span class="muted">Пишет из</span>' + l.map((x) => muaChip(x, "Последнее письмо из этой программы — " + ago(x.ts))).join("") : "") +
    (!v.set && !l.length ? b("Указать программу", "plus") + (v.c === 0 ? '<span class="muted">или отправьте из неё любое письмо — определится сама</span>' : v.c ? '<span class="muted">писем без подписи: ' + v.c + "</span>" : "") : "") + "</div>";
}
// Единственная известная программа ящика — ею и называем вход; известно несколько — не гадаем
const muaOne = (v) => { const l = v ? (v.set ? [v.set] : (v.l || []).filter((x) => x.k !== "web")) : []; return l.length === 1 ? l[0] : null; };
const muaBind = (el, done) => el.querySelectorAll("[data-mua]").forEach((b) => (b.onclick = () => { hap("s"); let v = {}; try { v = JSON.parse(b.dataset.mv) || {}; } catch (x) { /* пусто */ } muaSheet(b.dataset.mua, v, done); }));
function muaSheet(a, v, done) {
  const P = ["Thunderbird", "Apple Mail", "Outlook", "Gmail", "Samsung Email", "FairEmail", "Spark"], O = ["iPhone", "iPad", "Android", "Windows", "Mac", "Linux"];
  const m = sheet("<h3>" + ic("mail") + ' Почтовая программа</h3><div class="muted">' + e(a) + '</div><div class="muted">Программу видно по отправленному письму. Если из неё только читают, определить её нельзя — укажите сами. Это ваша пометка: на вход и почту она не влияет.</div>' +
    '<div class="mua muap">' + P.map((x) => '<button type="button" class="lgc muab" data-mp="' + x + '">' + x + "</button>").join("") + "</div>" +
    '<div class="lbl">Название</div><input id="mun" maxlength="32" value="' + e(v.n || "") + '" placeholder="Например, Thunderbird">' +
    '<div class="lbl">Устройство</div><select id="muo" data-t="Устройство"><option value="">не указано</option>' + O.map((x) => '<option value="' + x + '"' + (v.os === x ? " selected" : "") + ">" + x + "</option>").join("") + "</select>" +
    '<div class="btns"><button id="mus">' + ic("check") + "Сохранить</button>" + (v.n ? '<button class="sec" id="mud">' + ic("x") + "Убрать</button>" : "") + "</div>");
  const n = m.querySelector("#mun");
  m.querySelectorAll("[data-mp]").forEach((b) => (b.onclick = () => { hap("s"); n.value = b.dataset.mp; m.querySelectorAll("[data-mp]").forEach((y) => y.classList.toggle("on", y === b)); }));
  const save = async (b, nm) => {
    b.disabled = true;
    try { const r = await call("adm_mua", { addr: a, n: nm, os: m.querySelector("#muo").value }); m.close(); hap("n", "success"); toast(r.message); done(); }
    catch (x) { b.disabled = false; fail(x); }
  };
  m.querySelector("#mus").onclick = (ev) => { if (!n.value.trim()) { n.focus(); return; } save(ev.currentTarget, n.value.trim()); };
  if (m.querySelector("#mud")) m.querySelector("#mud").onclick = (ev) => save(ev.currentTarget, "");
}
const lgPlace = (x) => [ccName(x), x.org].filter(Boolean).map(e).join(" · ");
// Адрес VPN или дата-центра: страна такого адреса — где стоит сервер, а не где человек
const lgVpn = (x) => (x.k ? '<span class="lgc" title="Страна здесь — где стоит сервер, а не где находится человек">' + ic("shield") + "<b>" + (x.k === "vpn" ? "VPN" : "VPN или хостинг") + "</b></span>" : "");
const lgWhen = (x) => { const dt = new Date(x.ts * 1000), t0 = new Date(); t0.setHours(0, 0, 0, 0); const k = Math.ceil((t0 - dt) / 864e5); return "<b>" + String(dt.getHours()).padStart(2, "0") + ":" + String(dt.getMinutes()).padStart(2, "0") + "</b>" + (k <= 0 ? "" : "<small>" + (k === 1 ? "вчера" : String(dt.getDate()).padStart(2, "0") + "." + String(dt.getMonth() + 1).padStart(2, "0")) + "</small>"); };
const LGBL = '<span class="lgc bad">' + '%i<b>заблокирован</b></span>';
// Строка входа — две строки: что и откуда; остальное (IP, метки, блокировка) раскрывается нажатием
const lgFlag = (x) => flagCc(x.cc) || ic(x.inn ? "server" : "globe");
const lgMk = (c, t) => '<i class="lgm ' + c + '">' + t + "</i>";
const lgMarks = (x) => (x.bl ? lgMk("bad", "в блоке") : "") + (x.nw ? lgMk("warn", "новое") : "") + (x.k ? lgMk("", "VPN") : "") + (x.me ? lgMk("ok", "вы") : "");
const lgRow = (cls, icn, name, x, right, body) => '<details class="lgd ' + cls + '"><summary><span class="tic">' + icn + '</span><div class="t"><div class="a"><span class="lgnm">' + name + "</span>" + lgMarks(x) + '</div><div class="lgp">' + lgFlag(x) + "<span>" + (x.inn ? "через сам сервер" : lgPlace(x) || e(x.ip)) + '</span></div></div><div class="lgx">' + lgWhen(x) + right + "</div>" + ic("chev", "chev") + '</summary><div class="lgbd">' + body + "</div></details>";
const lgKv = (i, t) => '<div class="lgp">' + ic(i) + "<span>" + t + "</span></div>";
// Неудачная попытка: адрес, откуда, какие имена пробовали
function lgFail(x) {
  const pr = lgProto(x.via), rest = x.an - x.who.length;
  return lgRow("fl", ic("key"), e(x.ip), x, '<span class="lgn bad" title="Неудачных попыток">' + ic("x") + x.n + "</span>",
    (pr ? lgKv("link", pr) : "") + '<div class="lgw1">' + (x.who.length ? x.who.map((w) => '<span class="' + (w.real ? "rl" : "") + '" title="' + (w.real ? "Такой ящик есть" : "Такого ящика нет") + '">' + (w.real ? ic("in") : "") + e(w.a) + "</span>").join("") + (rest > 0 ? "<span>ещё " + rest + "</span>" : "") : "<span>имя не указано</span>") + "</div>" +
    (x.me || x.bl || x.k ? '<div class="lgt">' + lgVpn(x) + (x.bl ? LGBL.replace("%i", ic("ban")) : "") + (x.me ? '<span class="lgc on">' + ic("check") + "<b>вы сейчас здесь</b></span>" : "") + "</div>" : "") + lgBtn(x));
}
function loginsHtml(d, f) {
  const all = d.list || [], sys = all.filter((x) => x.inn && !x.a.includes("@")), L = all.filter((x) => !sys.includes(x));
  const sum = (l) => l.reduce((a, x) => a + x.n, 0), out = L.filter((x) => !x.inn), nw = L.filter((x) => x.nw);
  const row = (x) => {
    const v = lgVia(x.via), pr = lgProto(x.via), one = v[0] === "phone" ? muaOne((d.mua || {})[x.a]) : null;
    return lgRow(x.nw ? "nw" : "", !x.pw && one ? muaIc(one) : ic(v[0]), x.pw ? e(x.pw) : one ? e(one.n) : v[1], x, x.n > 1 ? '<span class="lgn" title="Сколько раз входили">' + ic("refresh") + x.n + "</span>" : "",
      (pr || x.pw || one ? lgKv(v[0], v[1] + (pr ? " · " + pr : "")) : "") + (x.pw !== undefined ? lgKv("key", "пароль приложения") : "") + lgKv("link", e(x.ip)) +
      (x.nw || x.me || x.bl || x.k ? '<div class="lgt">' + lgVpn(x) + (x.bl ? LGBL.replace("%i", ic("ban")) : "") + (x.nw ? '<span class="lgc old">' + ic("pin") + "<b>новое место</b></span>" : "") + (x.me ? '<span class="lgc on">' + ic("check") + "<b>вы сейчас здесь</b></span>" : "") + "</div>" : "") + lgBtn(x, x.a));
  };
  const F = d.fails || [], fn = F.reduce((a, x) => a + x.n, 0);
  const fl = f && f !== "bad" || !F.length ? "" : '<div class="card lgb lgfl"><h2>' + ic("key") + ' Неудачные попытки <span class="muted" style="font-weight:400">· ' + fn + "</span></h2>" +
    '<div class="muted">Неверный пароль или имя. После пяти ошибок за 10 минут сервер блокирует адрес сам.</div>' + (f ? F : F.slice(0, 3)).map(lgFail).join("") +
    (!f && F.length > 3 ? '<button type="button" class="sec lgall" data-lf="bad">Показать все · ' + F.length + "</button>" : "") + "</div>";
  const G = new Map();
  L.filter((x) => (f === "out" ? !x.inn : f === "nw" ? x.nw : true)).forEach((x) => { if (!G.has(x.a)) G.set(x.a, []); G.get(x.a).push(x); });
  const chip = (k, t, n) => '<button type="button" class="' + (f === k ? "on" : "") + '" data-lf="' + k + '" aria-pressed="' + (f === k) + '">' + t + ' <span class="cnt">' + n + "</span></button>";
  const nb = new Set(L.map((x) => x.a)).size, na = new Set(out.map((x) => x.ip)).size;
  return '<div class="card"><div class="chead"><h2>' + ic("lock") + ' Входы в ящики</h2><div class="lgpd" role="group" aria-label="Период">' + [[1, "Сутки"], [3, "3 дня"]].map((x) => '<button type="button" class="' + (d.d === x[0] ? "on" : "") + '" data-ld="' + x[0] + '" aria-pressed="' + (d.d === x[0]) + '">' + x[1] + "</button>").join("") + '</div></div><div class="lgsm">' + nb + " " + plural(nb, "ящик", "ящика", "ящиков") + " · " + na + " " + plural(na, "адрес", "адреса", "адресов") + (nw.length ? ' · <b>' + nw.length + " " + plural(nw.length, "новое место", "новых места", "новых мест") + "</b>" : " · новых мест нет") + "</div>" + lgChart(d) +
    lgMap(d) + (L.length || F.length ? '<div class="seg lgf">' + chip("", "Все", L.length) + chip("out", "Снаружи", out.length) + (nw.length ? chip("nw", "Новые", nw.length) : "") + (F.length ? chip("bad", "Неудачные", F.length) : "") + "</div>" : "") + "</div>" +
    (f === "bad" ? "" : '<div class="lgcs' + (G.size > 1 ? " two" : "") + '">' + ([...G].map(([a, l]) => '<div class="card lgb"><div class="lgh">' + avatar("", a) + '<div class="t"><b>' + e(a) + "</b><small>" + sum(l) + " " + plural(sum(l), "вход", "входа", "входов") + " · последний " + ago(l[0].ts) + "</small>" + (l.every((x) => x.inn) ? "" : muaChips((d.mua || {})[a], a)) + "</div></div>" + l.map(row).join("") + "</div>").join("") ||
      '<div class="card">' + empty("lock", "Входов не было", d.d === 3 ? "За три дня в ящики никто не входил." : "За сутки в ящики никто не входил.") + "</div>") + "</div>") + fl +
    (sys.length && !f ? '<details class="card lgs0"><summary><span class="tic">' + ic("server") + '</span><div class="t"><b>Сам сервер</b><small>панель и проверки · ' + sum(sys) + " " + plural(sum(sys), "вход", "входа", "входов") + "</small></div>" + ic("chev", "chev") + '</summary><div class="muted">Это не человек: панель и проверки JS Mail обращаются к почтовому серверу изнутри, с адресов ' + [...new Set(sys.map((x) => x.ip))].map(e).join(", ") + ".</div></details>" : "") +
    (L.some((x) => x.n >= 50) && hintOn("lgmany") ? '<div class="muted lgq">' + ic("refresh") + "<span>Много входов с одного адреса — это нормально: почтовая программа сама проверяет новые письма.</span></div>" : "") +
    (hintOn("lgmua") && L.some((x) => lgVia(x.via)[0] === "phone" && !x.pw && !muaOne((d.mua || {})[x.a]) && !(((d.mua || {})[x.a] || {}).l || []).length) ? '<div class="muted lgq">' + ic("key") + "<span>Программа видна, если с неё отправляли письма и она их подписывает. Можно указать её вручную или дать устройству отдельный пароль: «Ящики» → ящик → «Приложения» — тогда каждый вход виден точно.</span></div>" : "") +
    (d.geo ? '<div class="muted lgq">' + ic("globe") + "<span>Страны и провайдеры — по базе от " + new Date(d.geo * 1000).toLocaleDateString(LANG === "en" ? "en-GB" : "ru-RU") + ". Поиск идёт на вашем сервере, адреса наружу не отправляются.</span></div>" : "") +
    '<div class="btns"><button id="lgr">' + ic("refresh") + 'Обновить</button><button class="sec" id="lgu">' + ic("shield") + "Блокировки</button></div>";
}
// Подтверждение блокировки: срок и предупреждение, если с адреса уже входили с верным паролем
function lgBlock(ip, a, done) {
  const m = sheet("<h3>" + ic("ban") + " Заблокировать " + e(ip) + '?</h3><div class="muted">С этого адреса нельзя будет ни входить в почту, ни отправлять письма. Если это мобильный интернет или VPN, адрес могут делить несколько людей.</div>' +
    (a ? '<div class="wrn lgwn">' + ic("key") + "<span>В <b>" + e(a) + "</b> отсюда вошли с верным паролем. Если это чужой — смените и пароль ящика: блокировка адреса его не меняет.</span></div>" : "") +
    '<div class="lbl">На сколько</div><select id="lbd" data-t="Срок"><option value="1">1 день</option><option value="7">неделю</option><option value="30" selected>месяц</option><option value="365">год</option></select>' +
    '<div class="btns"><button class="dng" id="lbg">' + ic("ban") + "Заблокировать</button></div>");
  m.querySelector("#lbg").onclick = async (ev) => {
    const b = ev.currentTarget; b.disabled = true;
    try { const r = await call("adm_ips", { op: "block", ip: ip, days: Number(m.querySelector("#lbd").value) }); m.close(); hap("n", "success"); toast(r.message); done().catch(fail); }
    catch (x) { b.disabled = false; fail(x); }
  };
}
// Рисует экран в box; ok() — экран ещё открыт. Возвращает функцию обновления
function loginsInto(box, ok) {
  let d = null, f = "", days = 1;
  const draw = () => {
    box.innerHTML = loginsHtml(d, f); lgChartBind(box);
    // Фильтры прокручиваются вбок: выбранный держим на виду
    lgMapBind(box, d);
    const sg = box.querySelector(".lgf"), on = sg && sg.querySelector(".on");
    if (on) sg.scrollLeft = on.offsetLeft - sg.offsetLeft - (sg.clientWidth - on.offsetWidth) / 2;
    box.querySelectorAll("[data-lf]").forEach((b) => (b.onclick = () => { hap("s"); f = b.dataset.lf; draw(); }));
    box.querySelectorAll("[data-ld]").forEach((b) => (b.onclick = () => { if (Number(b.dataset.ld) === d.d) return; hap("s"); days = Number(b.dataset.ld); box.querySelectorAll("[data-ld]").forEach((y) => y.classList.toggle("on", y === b)); load().catch(fail); }));
    muaBind(box, () => load().catch(fail));
    box.querySelectorAll("[data-lbl]").forEach((b) => (b.onclick = () => lgBlock(b.dataset.lbl, b.dataset.la, load)));
    box.querySelectorAll("[data-lub]").forEach((b) => (b.onclick = () => { b.disabled = true; call("adm_ips", { op: "unban", ip: b.dataset.lub }).then((r) => { toast(r.message); return load(); }, (x) => { b.disabled = false; fail(x); }); }));
    box.querySelector("#lgr").onclick = (ev) => { ev.currentTarget.disabled = true; load(); };
    box.querySelector("#lgu").onclick = () => botPage("e/unban", "Блокировки");
  };
  const load = async () => {
    try { const r = await call("adm_logins", { d: days }); if (ok()) { d = r; if (f === "bad" && !(d.fails || []).length) f = ""; draw(); } }
    catch (x) { if (!ok()) return; if (d) { fail(x); draw(); } else throw x; }
  };
  return load;
}
function loginsPage() {
  const m = page('<div id="lgpg">' + SK.card(3) + SK.card(4) + "</div>", "Входы за сутки"), box = m.querySelector("#lgpg");
  m.refresh = loginsInto(box, () => m.isConnected);
  m.refresh().catch((x) => { box.innerHTML = '<div class="card muted">Входы не загрузились: ' + e(x.message) + "</div>"; });
  return m;
}
// Тот же экран — раздел «Входы» в меню панели
async function vLogins() {
  const T = TAB, box = document.createElement("div");
  await loginsInto(box, () => TAB === T)();
  if (TAB !== T) return;
  $("#main").innerHTML = ""; $("#main").appendChild(box);
}
