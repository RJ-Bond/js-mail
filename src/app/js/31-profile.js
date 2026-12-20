// ---------- Профиль: имя, о себе, безопасность, почта, уведомления, статистика, оформление
const SEXN = { m: "мужской", f: "женский" };
const MONG = ["января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа", "сентября", "октября", "ноября", "декабря"];
const MONS = ["янв", "фев", "мар", "апр", "май", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"];
const TZS = [["Europe/Kaliningrad", "Калининград, МСК−1"], ["Europe/Moscow", "Москва, МСК"], ["Europe/Samara", "Самара, МСК+1"], ["Asia/Yekaterinburg", "Екатеринбург, МСК+2"],
  ["Asia/Omsk", "Омск, МСК+3"], ["Asia/Novosibirsk", "Новосибирск, МСК+4"], ["Asia/Krasnoyarsk", "Красноярск, МСК+4"], ["Asia/Irkutsk", "Иркутск, МСК+5"],
  ["Asia/Yakutsk", "Якутск, МСК+6"], ["Asia/Vladivostok", "Владивосток, МСК+7"], ["Asia/Magadan", "Магадан, МСК+8"], ["Asia/Kamchatka", "Камчатка, МСК+9"]];
const devTz = () => { try { return Intl.DateTimeFormat().resolvedOptions().timeZone || ""; } catch (x) { return ""; } };
const tzName = (z) => { const f = TZS.find((x) => x[0] === z); return f ? f[1] : z ? z.replace(/_/g, " ") : "как у сервера"; };
const fmtBday = (s) => { const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(s || ""); return m ? Number(m[3]) + " " + MONG[Number(m[2]) - 1] + " " + m[1] : ""; };
const fmtDay = (ts) => { const d = new Date(ts * 1000); return d.getDate() + " " + MONG[d.getMonth()] + " " + d.getFullYear(); };
const sexSeg = (cur, id) => '<div class="seg" id="' + id + '">' + [["", "Не указывать"], ["m", "Мужской"], ["f", "Женский"]].map(([k, t]) => '<button type="button" data-sx="' + k + '" class="' + (k === (cur || "") ? "on" : "") + '">' + t + "</button>").join("") + "</div>";
const segPick = (root, sel, attr, on) => root.querySelectorAll(sel + " [" + attr + "]").forEach((b) => (b.onclick = () => { hap("s"); root.querySelectorAll(sel + " [" + attr + "]").forEach((x) => x.classList.toggle("on", x === b)); if (on) on(b); }));
const segVal = (root, sel, key) => { const b = root.querySelector(sel + " .on"); return b ? b.dataset[key] || "" : ""; };
// Дата рождения: от 5 до 120 лет
const bdayIn = (id, v) => { const y = new Date().getFullYear(); return '<input type="date" id="' + id + '" value="' + e(v || "") + '" min="' + (y - 120) + '-01-01" max="' + (y - 5) + '-12-31">'; };

// Проверки безопасности ящика: [в порядке?, значок, что, пояснение, исправить, кнопка]
function secItems(d, x, p) {
  const now = Date.now() / 1000, it = [];
  const age = d.pts ? now - d.pts : p && p.since ? now - p.since : 0;
  it.push(age > 180 * 86400 ? [false, "key", d.pts ? "Пароль не меняли " + Math.floor(age / (30 * 86400)) + " мес." : "Пароль давно не меняли", "Время от времени пароль лучше менять.", "pass", "Сменить"]
    : [true, "key", "Пароль меняли недавно"]);
  if (p) it.push(p.recok ? [true, "mail", "Запасной адрес: " + p.rec] : [false, "mail", "Нет запасного адреса", "Без него забытый пароль восстановит только администратор.", "rec", "Указать"]);
  const ext = (d.fw || "").split(/[,\s]+/).filter((a) => a.includes("@") && !(d.doms || []).includes(a.split("@")[1].toLowerCase()));
  it.push(ext.length ? [false, "fwd", "Письма пересылаются наружу: " + ext.join(", "), "Если вы не включали пересылку сами — выключите её и смените пароль.", "fwd", "Проверить"] : [true, "fwd", "Пересылки наружу нет"]);
  if (x && x.logins) {
    const ips = new Set(x.logins.filter((l) => !innerIp(l.ip)).map((l) => l.ip));
    it.push(ips.size >= 4 ? [false, "lock", "Входы с " + ips.size + " разных адресов за 3 дня", "Посмотрите, все ли они ваши.", "log", "Посмотреть"] : [true, "lock", "Входы за 3 дня обычные"]);
  }
  if (x && x.apps) {
    const old = x.apps.filter((a) => a.ts && now - isoTs(a.ts) > 365 * 86400).length;
    it.push(old ? [false, "phone", "Паролям устройств больше года: " + old, "Если устройства уже нет — удалите его пароль.", "dev", "Посмотреть"] : [true, "phone", "Старых паролей устройств нет"]);
  }
  return it;
}
function secHtml(it) {
  const n = it.filter((i) => i[0]).length, all = n === it.length, pc = Math.round((n * 100) / it.length);
  return '<div class="card sprog" id="pfsec"><div class="sph"><div class="spn' + (all ? "" : " warn") + '">' + n + "<span>/" + it.length + "</span></div><div><b>" + (all ? "Безопасность в порядке" : "Есть что проверить: " + (it.length - n)) +
    '</b><div class="muted">' + (all ? "Пароль, входы и пересылка — всё как надо" : "Исправить можно прямо здесь") + '</div></div></div><div class="spbar"><i style="width:0" data-w="' + pc + '%"></i></div>' +
    it.map((i) => '<div class="spi' + (i[0] ? " ok" : "") + '"><span class="spc">' + ic(i[0] ? "check" : i[1]) + '</span><span class="t">' + e(i[2]) + (i[0] ? "" : '<small class="muted">' + e(i[3]) + "</small>") + "</span>" +
      (i[0] ? "" : '<button class="sec" data-fix="' + i[4] + '">' + i[5] + "</button>") + "</div>").join("") +
    // Действия — строками с пояснением: понятно, что произойдёт, до нажатия
    '<div class="list spa">' + [["mp", "key", "Новый пароль", "старый перестанет работать в почтовых программах", ""], ["lo", "logout", "Выйти везде", "новый пароль, пароли всех устройств удаляются", "dng"], ["nm", "x", "Это не я", "кто-то вошёл без вас: новый пароль сразу и сигнал администратору", "dng"]]
      .map((a) => '<button class="li ' + a[4] + '" id="' + a[0] + '"><span class="tic">' + ic(a[1]) + '</span><div class="t"><div class="a">' + a[2] + '</div><div class="muted">' + a[3] + "</div></div>" + ic("chev", "chev") + "</button>").join("") + "</div></div>";
}
// Почта по месяцам: столбики «пришло» и «ушло»
function statsHtml(st, d) {
  const ms = (st && st.months) || [], has = ms.filter((m) => m.in !== null);
  if (!has.length) return '<div class="card"><h2>' + ic("gauge") + " Статистика</h2>" + empty("gauge", "Статистики пока нет", "Она собирается с момента установки сервера — загляните через пару дней.") + "</div>";
  const mx = Math.max(1, ...has.map((m) => Math.max(m.in || 0, m.out || 0)));
  const cur = ms[ms.length - 1];
  const fi = ms.findIndex((m) => (m.in || 0) + (m.out || 0) > 0), msv = fi < 0 ? ms.slice(-3) : ms.slice(Math.min(fi, Math.max(0, ms.length - 3)));
  const bars = msv.map((m) => { const k = Number(m.m.slice(5)) - 1; return '<div class="stc" title="' + e(MONS[k] + ": пришло " + (m.in || 0) + ", ушло " + (m.out || 0) + ", спам " + (m.spam || 0)) + '"><div class="stb"><i class="si" style="height:' + (m.in ? Math.max(4, Math.round((m.in * 100) / mx)) : 0) + '%"></i><i class="so" style="height:' + (m.out ? Math.max(4, Math.round((m.out * 100) / mx)) : 0) + '%"></i></div><span>' + MONS[k] + "</span></div>"; }).join("");
  const grow = cur.size !== null ? d.used - cur.size : null;
  return '<div class="card" id="pfst"><h2>' + ic("gauge") + ' Статистика</h2><div class="stg">' + bars + '</div><div class="stl"><span><i class="si"></i>пришло</span><span><i class="so"></i>ушло</span></div>' +
    '<div class="tiles st3"><div class="tile"><div class="n">' + (cur.in || 0) + '</div><div class="l">пришло в этом месяце</div></div><div class="tile"><div class="n">' + (cur.out || 0) + '</div><div class="l">отправлено</div></div><div class="tile"><div class="n">' + (cur.spam || 0) + '</div><div class="l">в спам</div></div></div>' +
    '<div class="muted" style="margin-top:8px">Ящик занимает ' + fmtB(d.used) + (grow !== null ? " · за месяц " + (grow >= 0 ? "+" : "−") + fmtB(Math.abs(grow)) : "") + ".</div></div>";
}
// Оформление: тема, цвет, список писем, размер текста
function looksHtml() {
  return '<div class="card" id="pflook"><h2>' + ic("sun") + ' Оформление</h2><div class="seg fit">' + [["", "Авто"], ["light", "Светлая"], ["dark", "Тёмная"], ["time", "По времени"]].map(([k, t]) => '<button class="' + (PREF.theme === k ? "on" : "") + '" data-th="' + k + '">' + t + "</button>").join("") + "</div>" +
    '<div class="accs">' + Object.keys(ACC).map((k) => '<button class="' + (PREF.acc === k ? "on" : "") + '" data-ac="' + k + '" aria-label="Цвет: ' + ACCN[k] + '" title="' + ACCN[k] + '" style="background:linear-gradient(135deg,' + ACC[k][0] + "," + ACC[k][1] + " 60%," + ACC[k][2] + ')"></button>').join("") + "</div>" +
    '<div class="lbl">Список писем</div><div class="seg fit">' + [["", "Обычный"], ["1", "Компактный"]].map(([k, t]) => '<button class="' + ((PREF.dense || "") === k ? "on" : "") + '" data-dn="' + k + '">' + t + "</button>").join("") + "</div>" +
    '<div class="lbl">Письма в тёмной теме</div><div class="seg fit">' + [["", "Тоже тёмные"], ["1", "Как прислали"]].map(([k, t]) => '<button class="' + ((PREF.mlight || "") === k ? "on" : "") + '" data-ml="' + k + '">' + t + "</button>").join("") + "</div>" +
    '<div class="lbl">Размер текста</div><div class="seg fit">' + [["", "Обычный"], ["l", "Крупный"], ["xl", "Очень крупный"]].map(([k, t]) => '<button class="' + ((PREF.fs || "") === k ? "on" : "") + '" data-fs="' + k + '">' + t + "</button>").join("") + "</div>" +
    langSeg() +
    '<div class="muted" style="margin-top:10px">MAX не сообщает свою тему, поэтому «Авто» — как в настройках телефона. «По времени» — тёмная с 20:00 до 7:00. Оформление запоминается на этом устройстве.</div></div>';
}
function looksBind(M, again) {
  const set = (k, v) => { PREF[k] = v; savePrefs(); hap("s"); again(); };
  M.querySelectorAll("[data-th]").forEach((b) => (b.onclick = () => set("theme", b.dataset.th)));
  M.querySelectorAll("[data-ac]").forEach((b) => (b.onclick = () => set("acc", b.dataset.ac)));
  M.querySelectorAll("[data-fs]").forEach((b) => (b.onclick = () => set("fs", b.dataset.fs)));
  M.querySelectorAll("[data-dn]").forEach((b) => (b.onclick = () => set("dense", b.dataset.dn)));
  M.querySelectorAll("[data-ml]").forEach((b) => (b.onclick = () => set("mlight", b.dataset.ml)));
  langBind(M);
}
const pfRow = (k, icn, t, v, warn) => '<div class="li" data-pe="' + k + '"><span class="tic"' + (warn ? ' style="--c:var(--warn)"' : "") + ">" + ic(icn) + '</span><div class="t"><div class="a">' + t + '</div><div class="muted">' + v + "</div></div>" + ic("chev", "chev") + "</div>";

async function vProf() {
  const pa = PREVIEW ? { addr: PREVIEW.a } : {};
  const [p, d, x, st] = await Promise.all([
    call("myprof", pa).then((r) => r.prof),
    PREVIEW ? call("box", { addr: PREVIEW.a }).then((r) => r.box) : call("my").then((r) => r.box),
    (PREVIEW ? call("box_more", { addr: PREVIEW.a }) : call("my_more")).catch(() => null),
    call("mystats", pa).catch(() => null),
  ]);
  if (!PREVIEW) ME.prof = p;
  const name = p.dn || (PREVIEW ? PREVIEW.name : ME.name) || "";
  const wp = d.wp || { quiet: "", prev: true, from: "" };
  let h = '<div class="card pfh"><div class="pfav">' + avatar(name, d.a, p.photo) + '</div><div class="pft"><b>' + e(name || "Без имени") + '</b><div class="muted">' + e(d.a) + "</div>" +
    '<div class="pfs">' + (p.since ? ic("clock") + "С нами с " + fmtDay(p.since) : "") + "</div></div>" +
    '<button class="sec ib" data-pe="name" aria-label="Изменить имя">' + ic("pen") + "</button>" +
    // Пилюли под именем: день рождения, часовой пояс, запасной адрес — нажатие открывает настройку
    '<div class="pfp">' + (p.bday ? '<button data-pe="bday">🎂 ' + e(fmtBday(p.bday).replace(/ \d{4}.*$/, "")) + "</button>" : "") +
    (p.tz ? '<button data-pe="tz">' + ic("clock") + e(tzName(p.tz).replace(/ \(.*$/, "")) + "</button>" : "") +
    '<button data-pe="rec" class="' + (p.recok ? "ok" : "no") + '">' + ic(p.recok ? "check" : "mail") + (p.recok ? "запасной адрес" : "нет запасного адреса") + "</button></div></div>";
  if (!p.bday && !p.asked && !PREVIEW)
    h += '<div class="card pfask"><h2>' + ic("gift") + ' Расскажите о себе</h2><div class="muted">Укажите дату рождения — бот поздравит вас. Её видите вы и администратор. Можно не заполнять.</div>' +
      '<div class="lbl">Дата рождения</div>' + bdayIn("pab", "") + '<div class="lbl">Пол</div>' + sexSeg(p.sex, "pas") +
      '<div class="btns"><button id="pasv">' + ic("check") + 'Сохранить</button><button class="sec" id="panot">Не сейчас</button></div></div>';
  h += '<div class="card"><h2>' + ic("user") + ' О себе</h2><div class="list">' +
    pfRow("name", "user", "Имя", e(name || "не указано") + " · так видят ваши письма") +
    pfRow("bday", "gift", "Дата рождения", p.bday ? fmtBday(p.bday) : "не указана") +
    pfRow("bday", "userp", "Пол", SEXN[p.sex] || "не указан") +
    pfRow("tz", "clock", "Часовой пояс", e(tzName(p.tz)) + " · для уведомлений и поздравлений") +
    pfRow("rec", "mail", "Запасной адрес", p.rec ? e(p.rec) + (p.recok ? " · подтверждён" : " · не подтверждён") : "не указан — нужен, если забудете пароль", !p.recok) + "</div></div>";
  h += secHtml(secItems(d, x, p));
  if (!PREVIEW) h += '<div class="card" id="pfweb"><h2>' + ic("shield") + " Вход на сайт</h2>" + SK.rows(2) + "</div>";
  if (x) {
    h += '<div class="card" id="mydev"><h2>' + ic("phone") + " Мои устройства</h2>" + (x.apps.length ? x.apps.map((a) => '<div class="li" style="cursor:default"><span class="tic">' + ic("phone") + '</span><div class="t"><div class="a">' + e(a.desc || "без названия") + '</div><div class="muted">свой пароль' + (a.ts ? " · с " + fmtD(isoTs(a.ts)) : "") + "</div></div>" +
      (a.id ? '<button class="sec" data-ad="' + e(a.id) + '" data-an="' + e(a.desc || "без названия") + '" aria-label="Удалить">' + ic("trash") + "</button>" : "") + "</div>").join("") : empty("phone", "Отдельных паролей нет", "Все устройства входят основным паролем. Свой пароль у телефона пригодится, если он потеряется.")) +
      '<div class="btns"><button class="sec" id="ma2"' + (x.apps.length >= 5 ? " disabled" : "") + ">" + ic("plus") + "Добавить устройство</button></div>" + (x.apps.length >= 5 ? '<div class="muted">Не больше 5 — удалите ненужные.</div>' : "") + "</div>";
    h += '<div class="card" id="mylog"><h2>' + ic("lock") + " Входы за 3 дня</h2>" + (d.seen && d.seen.mail && d.seen.mail.ts ? '<div class="muted" style="margin:-4px 0 6px">Последний вход из почтовой программы: ' + ago(d.seen.mail.ts) + " · " + e(VIA[d.seen.mail.via] || d.seen.mail.via || "") + "</div>" : "") + (x.logins.length ? x.logins.map((l) => '<div class="li" style="cursor:default"><span class="tic">' + ic(/sub/.test(l.via) ? "send" : /http/.test(l.via) ? "globe" : /sieve/.test(l.via) ? "sliders" : "mail") + '</span><div class="t"><div class="a">' + e(VIA[l.via] || l.via) + '</div><div class="muted">' + (innerIp(l.ip) ? "внутренний адрес " : "IP ") + e(l.ip) + " · " + ago(isoTs(l.ts)) + (l.n > 1 ? " · ×" + l.n : "") + "</div></div></div>").join("") : empty("lock", "Входов не было", "За 3 дня в ящик никто не входил.")) + "</div>";
  }
  const vt = d.vac.text ? (d.vac.text.length > 40 ? d.vac.text.slice(0, 40) + "…" : d.vac.text) : "";
  h += '<div class="card"><h2>' + ic("mail") + " Почта</h2>" +
    tgl("fwd", "Пересылка", d.fw ? e(d.fw) + ' · <a href="#" data-ed="fwd">изменить</a>' : "копии писем на другой адрес", !!d.fw, "fwd") +
    tgl("vac", "Автоответ", d.vac.on ? (vt ? "«" + e(vt) + "» · " : "включён · ") + '<a href="#" data-ed="vac">изменить</a>' : "ответ всем, кто пишет, пока вас нет", d.vac.on, "sun") + sigRow(d.sig) +
    '<div class="tg lnk" id="myrul"><span class="tl"><span class="tic">' + ic("sliders") + '</span><span class="tt">Правила для входящих<small id="myruls">сами раскладывают письма по папкам</small></span></span>' + ic("chev", "chev") + "</div>" +
    '<div class="tg lnk" id="mybook"><span class="tl"><span class="tic">' + ic("user") + '</span><span class="tt">Адресная книга<small>подсказываются первыми, когда пишете письмо</small></span></span>' + ic("chev", "chev") + "</div>" +
    '<div class="tg lnk" id="mysubs"><span class="tl"><span class="tic">' + ic("news") + '</span><span class="tt">Мои рассылки<small>отписаться или убрать в «Спам» одной кнопкой</small></span></span>' + ic("chev", "chev") + "</div>" +
    '<div class="tg lnk" id="myimp"><span class="tl"><span class="tic">' + ic("down") + '</span><span class="tt">Перенести почту из старого ящика<small id="myimps">Яндекс, Mail.ru, Gmail и другие</small></span></span>' + ic("chev", "chev") + "</div></div>";
  const qt = wp.quiet ? "тихо " + wp.quiet.replace("-", "–") : "без тихих часов";
  h += '<div class="card" id="pfntf"><h2>' + ic("bell") + " Уведомления</h2>" + (ME.web && !PREVIEW
    ? tgl("bn", "В этом браузере", "уведомление о новом письме, пока сайт открыт", BN.on(), "bell") + '<div class="muted" style="margin-top:8px">А в любое время — в боте MAX: откройте его, там уведомления включаются одной кнопкой.</div><div class="btns" id="pfbot" hidden><a class="btn sec" target="_blank" rel="noopener">' + MXI("", "") + " Открыть бота в MAX</a></div>"
    : tgl("watch", "Новые письма в MAX", d.watch ? "бот пришлёт уведомление" + (wp.from ? " · только от выбранных" : "") : "уведомления выключены", d.watch, "bell") +
      tgl("sd", "Сводка спама", "раз в день в 9:00, если что-то попало в «Спам»", wp.sd !== false, "spam") +
      '<div class="tg lnk" data-ed="wp"><span class="tl"><span class="tic">' + ic("clock") + '</span><span class="tt">Тихие часы и отправители<small>' + qt + (wp.prev === false ? " · без начала письма" : "") + "</small></span></span>" + ic("chev", "chev") + "</div>" +
      '<div class="muted" style="margin-top:8px">Время — по вашему поясу: ' + e(tzName(p.tz)) + ' · <a href="#" data-pe="tz">изменить</a>. По нему же тихие часы, сводка спама, отложенные письма и поздравление с днём рождения.</div>') + "</div>";
  h += statsHtml(st, d);
  if (!PREVIEW) h += looksHtml();
  const M = $("#main");
  M.innerHTML = h;
  requestAnimationFrame(() => requestAnimationFrame(() => { const b = M.querySelector(".spbar i"); if (b) b.style.width = b.dataset.w; }));
  // Вход паролем на сайте: ссылка на бота, где включаются уведомления
  if ($("#pfbot")) pre("winfo").then((r) => { const b = $("#pfbot"); if (b && r.bot) { b.querySelector("a").href = r.bot; b.hidden = false; } }).catch(() => null);
  moreRows($("#mylog"), 3);
  const again = () => (TAB === "prof" ? vProf() : null);
  // Правка «о себе»
  const edit = {
    name: () => (PREVIEW ? call("myname").catch(fail) : nameSheet(name, again)),
    bday: () => (PREVIEW ? call("myprofset").catch(fail) : aboutSheet(p, again)),
    tz: () => (PREVIEW ? call("myprofset").catch(fail) : tzSheet(p, again)),
    rec: () => (PREVIEW ? call("myrec").catch(fail) : recSheet(p, again)),
  };
  M.querySelectorAll("[data-pe]").forEach((r) => (r.onclick = (ev) => { ev.preventDefault(); edit[r.dataset.pe](); }));
  if ($("#pasv")) {
    segPick(M, "#pas", "data-sx");
    $("#pasv").onclick = async () => {
      const b = $("#pab").value, s = segVal(M, "#pas", "sx");
      if (!b && !s) return toast("Укажите дату рождения или нажмите «Не сейчас»", true);
      try { await call("myprofset", { bday: b, sex: s, asked: true }); hap("n", "success"); toast(b ? "Спасибо! В этот день бот вас поздравит" : "Сохранено"); again(); } catch (y) { fail(y); }
    };
    $("#panot").onclick = async () => { try { await call("myprofset", { asked: true }); again(); } catch (y) { fail(y); } };
  }
  // Безопасность
  const fix = {
    pass: () => $("#mp").click(), rec: () => edit.rec(), fwd: () => myFwd(d), log: () => jump($("#mylog")), dev: () => jump($("#mydev")),
  };
  M.querySelectorAll("[data-fix]").forEach((b) => (b.onclick = () => Promise.resolve().then(fix[b.dataset.fix]).catch(fail)));
  $("#mp").onclick = async () => { if (PREVIEW) return call("mypass").catch(fail); passSheet(d.a, true, again); };
  $("#lo").onclick = async () => {
    if (PREVIEW) return call("mylogoutall").catch(fail);
    if (!(await ask("Выйти на всех устройствах? Пароль сменится, а все пароли устройств удалятся — на телефонах и в программах нужно будет войти заново."))) return;
    try { const r = await call("mylogoutall"); secretSheet("Новый пароль", d.a, r.password, "Все устройства отключены" + (r.apps ? " (удалено паролей: " + r.apps + ")" : "") + ". Войдите заново с этим паролем там, где нужна почта."); again(); } catch (y) { fail(y); }
  };
  $("#nm").onclick = async () => {
    if (PREVIEW) return call("mynotme").catch(fail);
    const ip = x && x.logins ? (x.logins.find((l) => !innerIp(l.ip)) || {}).ip || "" : "";
    if (!(await ask("Сменить пароль и сообщить администратору? Почтовые программы на ваших устройствах попросят новый пароль."))) return;
    try { const r = await call("mynotme", { ip: ip }); secretSheet("Новый пароль", d.a, r.password, "Администратор предупреждён. Если в «Моих устройствах» есть незнакомые — удалите их."); again(); } catch (y) { fail(y); }
  };
  M.querySelectorAll("[data-ad]").forEach((b) => (b.onclick = async () => {
    if (!(await ask("Удалить пароль «" + b.dataset.an + "»? Это устройство больше не войдёт в почту, остальные продолжат работать."))) return;
    try { await call("myappdel", { id: b.dataset.ad }); toast("Устройство отключено"); again(); } catch (y) { fail(y); }
  }));
  if ($("#ma2")) $("#ma2").onclick = () => (PREVIEW ? call("myapp").catch(fail) : addDevice(again));
  if ($("#pfweb")) webSec($("#pfweb"));
  // Почта и уведомления
  M.querySelector("[data-sig]").onclick = () => sigSheet(d.sig, name, d.a, async (t, l) => { await call("mysig", { text: t, logo: l }); again(); }, { logo: d.sigl, tpl: () => call("mysigtpl").then((r) => r.tpl) });
  onTg(M, {
    fwd: async (on) => { if (on) { myFwd(d); return false; } await call("myfwd", { to: "off" }); toast("Пересылка выключена"); again(); },
    vac: async (on) => { if (on) { myVac(d); return false; } await call("myvac", { on: false }); toast("Автоответ выключен"); again(); },
    bn: async (on) => { if (!(await bnSet(on))) return false; toast(on ? "Уведомления в браузере включены" : "Уведомления в браузере выключены"); },
    watch: async (on) => { await call("mywatch"); toast(on ? "Новые письма будут приходить в MAX" : "Уведомления выключены"); again(); },
    sd: async (on) => { await call("mywprefs", Object.assign({}, wp, { sd: on })); toast(on ? "Сводка спама включена" : "Сводка спама выключена"); d.wp = Object.assign({}, wp, { sd: on }); },
    ed_fwd: () => myFwd(d), ed_vac: () => myVac(d), ed_wp: () => (PREVIEW ? call("mywprefs").catch(fail) : wpSheet(d.wp, again)),
  });
  $("#myimp").onclick = () => (PREVIEW ? call("myimport").catch(fail) : impSheet(again));
  $("#myrul").onclick = () => (PREVIEW ? toast(NOPV, true) : rulesSheet(again));
  $("#mybook").onclick = () => (PREVIEW ? toast(NOPV, true) : bookSheet());
  $("#mysubs").onclick = () => subsPage();
  if (!PREVIEW) call("myrules").then((r) => { const n = (r.rules || []).length; if (n && $("#myruls")) $("#myruls").textContent = n + " " + plural(n, "правило", "правила", "правил"); }).catch(() => null);
  if (!PREVIEW) call("myimport").then((r) => { const t = impLine(r.imp); if (t && $("#myimps")) $("#myimps").innerHTML = t; }).catch(() => null);
  if (!PREVIEW) looksBind(M, again);
}
function nameSheet(cur, after) {
  const m = sheet("<h3>" + ic("user") + ' Имя</h3><p class="muted">Так вас видят получатели писем: «От кого». Меняется и в почтовых программах, которые берут имя с сервера.</p>' +
    '<input id="pnm" maxlength="60" autocomplete="name" value="' + e(cur || "") + '" placeholder="Имя и фамилия"><div class="btns"><button id="pns">Сохранить</button></div>');
  const I = m.querySelector("#pnm");
  I.onkeydown = (ev) => { if (ev.key === "Enter") m.querySelector("#pns").click(); };
  m.querySelector("#pns").onclick = async () => {
    if (!I.value.trim()) return toast("Введите имя", true);
    try { const r = await call("myname", { name: I.value }); ME.name = r.name; $("#sub").textContent = ME.host + " · " + r.name; m.close(); toast("Имя сохранено"); after(); } catch (y) { fail(y); }
  };
  setTimeout(() => I.focus(), 300);
}
function aboutSheet(p, after) {
  const m = sheet("<h3>" + ic("gift") + ' О себе</h3><p class="muted">Видите вы и администратор. В день рождения бот пришлёт поздравление.</p>' +
    '<div class="lbl">Дата рождения</div>' + bdayIn("pbd", p.bday) + '<div class="lbl">Пол</div>' + sexSeg(p.sex, "psx") +
    '<div class="btns"><button id="pbs">Сохранить</button>' + (p.bday ? '<button class="sec" id="pbc">Убрать дату</button>' : "") + "</div>");
  segPick(m, "#psx", "data-sx");
  const save = async (b) => { try { await call("myprofset", { bday: b, sex: segVal(m, "#psx", "sx"), asked: true }); m.close(); toast("Сохранено"); after(); } catch (y) { fail(y); } };
  m.querySelector("#pbs").onclick = () => save(m.querySelector("#pbd").value);
  if (m.querySelector("#pbc")) m.querySelector("#pbc").onclick = () => save("");
}
function tzSheet(p, after) {
  const dz = devTz(), list = TZS.slice();
  if (dz && !list.some((x) => x[0] === dz)) list.unshift([dz, dz.replace(/_/g, " ")]);
  if (p.tz && !list.some((x) => x[0] === p.tz)) list.unshift([p.tz, p.tz.replace(/_/g, " ")]);
  const m = sheet("<h3>" + ic("clock") + ' Часовой пояс</h3><p class="muted">По нему бот считает тихие часы, присылает сводку спама и поздравление в 9 утра.</p>' +
    (dz ? '<button class="sec wide" id="tzd">' + ic("zap") + "Как на этом устройстве: " + e(tzName(dz)) + "</button>" : "") +
    '<div class="list" style="margin-top:8px">' + list.map((x) => '<div class="li" data-tz="' + e(x[0]) + '"><div class="t"><div class="a">' + e(x[1]) + "</div></div>" + (x[0] === p.tz ? ic("check", "chev") : "") + "</div>").join("") + "</div>");
  const save = async (z) => { try { await call("myprofset", { tz: z }); m.close(); toast("Часовой пояс: " + tzName(z)); after(); } catch (y) { fail(y); } };
  m.querySelectorAll("[data-tz]").forEach((r) => (r.onclick = () => save(r.dataset.tz)));
  if (m.querySelector("#tzd")) m.querySelector("#tzd").onclick = () => save(dz);
}
function recSheet(p, after) {
  const m = sheet("<h3>" + ic("mail") + ' Запасной адрес</h3><p class="muted">Если забудете пароль, на сайте почты нажмите «Забыли пароль?» — сюда придёт код для нового. Укажите адрес на другом сервисе: Яндекс, Mail.ru, Gmail.</p>' +
    (p.recok ? '<div class="cp"><div style="min-width:0"><div class="k">Сейчас</div><div class="v mono">' + e(p.rec) + "</div></div>" + ic("check") + "</div>" : "") +
    '<div class="lbl">' + (p.recok ? "Заменить на" : "Адрес") + '</div><input id="rca" type="email" autocapitalize="off" spellcheck="false" placeholder="ivan@yandex.ru">' +
    '<div id="rcc" hidden><div class="lbl">Код из письма</div><input id="rcn" inputmode="numeric" autocomplete="one-time-code" maxlength="6" placeholder="6 цифр"><div class="rst" id="rcs"></div></div>' +
    '<div class="btns"><button id="rcg">' + ic("send") + 'Прислать код</button><button id="rcv" hidden>' + ic("check") + "Подтвердить</button>" + (p.rec ? '<button class="sec" id="rcd">' + ic("trash") + "Убрать</button>" : "") + "</div>");
  const A = m.querySelector("#rca"), C = m.querySelector("#rcn");
  m.querySelector("#rcg").onclick = async (ev) => {
    const b = ev.currentTarget; b.disabled = true;
    try {
      const r = await call("myrec", { op: "set", email: A.value });
      m.querySelector("#rcc").hidden = false; m.querySelector("#rcv").hidden = false; b.textContent = "Прислать ещё раз";
      m.querySelector("#rcs").className = "rst ok"; m.querySelector("#rcs").textContent = "Письмо с кодом ушло на " + r.sent + " — проверьте и папку «Спам»";
      C.focus();
    } catch (y) { fail(y); }
    b.disabled = false;
  };
  C.oninput = () => { C.value = C.value.replace(/\D/g, ""); if (C.value.length === 6) m.querySelector("#rcv").click(); };
  m.querySelector("#rcv").onclick = async () => {
    try { await call("myrec", { op: "verify", code: C.value }); hap("n", "success"); m.close(); toast("Запасной адрес подтверждён"); after(); }
    catch (y) { m.querySelector("#rcs").className = "rst bad"; m.querySelector("#rcs").textContent = y.message; C.select(); }
  };
  if (m.querySelector("#rcd")) m.querySelector("#rcd").onclick = async () => {
    if (!(await ask("Убрать запасной адрес? Восстановить пароль сможет только администратор."))) return;
    try { await call("myrec", { op: "del" }); m.close(); toast("Запасной адрес убран"); after(); } catch (y) { fail(y); }
  };
  setTimeout(() => A.focus(), 300);
}
// Сайт: «Забыли пароль?» — код на запасной адрес
function forgotSheet(inf) {
  const m = sheet("<h3>" + ic("key") + ' Забыли пароль?</h3><p class="muted">Если у ящика указан запасной адрес, пришлём на него код — с ним зададите новый пароль.</p>' +
    '<div class="lbl">Ваш ящик</div><input id="fga" type="email" autocapitalize="off" spellcheck="false" autocomplete="username" placeholder="ivan@' + e(inf.domains[0] || inf.host.replace(/^mail\./, "")) + '">' +
    '<div id="fgc" hidden><div class="lbl">Код из письма</div><input id="fgn" inputmode="numeric" autocomplete="one-time-code" maxlength="6" placeholder="6 цифр"></div><div class="rst" id="fgs"></div>' +
    '<div class="btns"><button id="fgg">' + ic("send") + 'Прислать код</button><button id="fgv" hidden>' + ic("check") + "Задать новый пароль</button></div>" +
    '<div class="muted" style="margin-top:10px">Запасного адреса нет? ' + (inf.max ? "Войдите через MAX — там пароль не нужен, а новый задаётся в «Профиле». Или напишите администратору." : "Напишите администратору сервера.") + "</div>");
  const A = m.querySelector("#fga"), C = m.querySelector("#fgn"), S = m.querySelector("#fgs");
  m.querySelector("#fgg").onclick = async (ev) => {
    const b = ev.currentTarget;
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(A.value.trim())) return toast("Введите адрес ящика целиком", true);
    b.disabled = true;
    try {
      await pre("wforgot", { addr: A.value.trim() });
      m.querySelector("#fgc").hidden = false; m.querySelector("#fgv").hidden = false; b.textContent = "Прислать ещё раз";
      S.className = "rst ok"; S.textContent = "Если у ящика есть подтверждённый запасной адрес, код уже в пути. Письмо идёт до пары минут — загляните и в «Спам».";
      C.focus();
    } catch (y) { S.className = "rst bad"; S.textContent = y.message; }
    setTimeout(() => (b.disabled = false), 20000);
  };
  C.oninput = () => { C.value = C.value.replace(/\D/g, ""); };
  m.querySelector("#fgv").onclick = async () => {
    try {
      const r = await pre("wreset", { addr: A.value.trim(), code: C.value });
      m.close(); hap("n", "success");
      if (r.need2fa) { secretSheet("Новый пароль", A.value.trim(), r.password, "Старый пароль больше не работает. Войдите с ним — сайт спросит код из приложения-аутентификатора."); return; }
      secretSheet("Новый пароль", A.value.trim(), r.password, "Старый пароль больше не работает — обновите его в почтовых программах. Вы уже вошли на сайт.");
      loggedIn();
    } catch (y) { S.className = "rst bad"; S.textContent = y.message; C.select(); }
  };
  setTimeout(() => A.focus(), 300);
}
// Вход на сайт: второй фактор, где выполнен вход, «Выйти на сайте везде»
async function webSec(C) {
  let st, ss;
  try { [st, ss] = await Promise.all([call("my2fa", { op: "st" }), call("mywebsess")]); } catch (x) { C.remove(); return; }
  if (!C.isConnected) return;
  const ttl = ss.admin ? "Вы администратор — вход на сайт действует сутки." : "Вход на сайт действует 30 дней или до закрытия браузера.";
  C.innerHTML = "<h2>" + ic("shield") + " Вход на сайт</h2>" +
    tgl("tfa", "Код из приложения", st.on ? "включён · резервных кодов: " + st.left : "второй шаг после пароля: 6 цифр из Яндекс Ключа, Google Authenticator и т. п.", st.on, "lock") +
    (st.on || !ss.admin ? "" : '<div class="tfwarn">' + ic("shield") + "<span>У ящика администратора второй фактор особенно важен: по паролю открывается панель сервера.</span></div>") +
    '<div class="lbl">Входы паролем на сайт</div>' +
    (ss.list.length ? ss.list.map((l) => '<div class="li" style="cursor:default"><span class="tic">' + ic("globe") + '</span><div class="t"><div class="a">' + e(l.org || (innerIp(l.ip) ? "внутренняя сеть" : "IP " + l.ip)) + (l.live ? ' <span class="pill ok">действует</span>' : "") + '</div><div class="muted">' + e(l.ip) + " · " + ago(isoTs(l.ts)) + "</div></div></div>").join("")
      : '<div class="muted">На сайт паролем этого ящика ещё не входили.</div>') +
    '<div class="muted" style="margin-top:8px">' + ttl + "</div>" +
    '<div class="btns"><button class="sec dng" id="wsout">' + ic("logout") + "Выйти на сайте везде</button></div>";
  moreRows(C, 3);
  C.querySelector("#wsout").onclick = async () => {
    if (!(await ask("Завершить все входы на сайт паролем? Пароль не меняется, почтовые программы продолжат работать." + (ME.web ? " Этот браузер останется в почте." : "")))) return;
    try { const r = await call("mywebout"); toast(r.message); webSec(C); } catch (y) { fail(y); }
  };
  onTg(C, { tfa: async (on) => { if (on) { tfaSetup(() => webSec(C)); return false; } tfaOff(() => webSec(C)); return false; } });
}
async function tfaSetup(after) {
  let r;
  try { r = await call("my2fa", { op: "new" }); } catch (x) { return fail(x); }
  const i = r.svg.indexOf("<svg"), sec = r.secret.replace(/(.{4})/g, "$1 ").trim();
  const m = sheet("<h3>" + ic("shield") + ' Код из приложения</h3><p class="muted">1. Установите приложение-аутентификатор: Яндекс Ключ, Google Authenticator, Microsoft Authenticator или 1Password.<br>2. Отсканируйте код' + (wide() ? " телефоном" : "") + " или добавьте ключ вручную.</p>" +
    (i >= 0 ? '<div class="qr">' + r.svg.slice(i) + "</div>" : "") +
    '<div class="tfk"><code>' + e(sec) + '</code><button class="sec ib" id="tfcp" aria-label="Скопировать">' + ic("copy") + "</button></div>" +
    (wide() ? "" : '<div class="btns"><a class="btn sec" href="' + e(r.uri) + '">' + ic("share") + "Открыть в приложении</a></div>") +
    '<div class="lbl">3. Введите 6 цифр из приложения</div><input id="tfn" class="tfc" inputmode="numeric" autocomplete="one-time-code" maxlength="6" placeholder="••••••"><div class="rst" id="tfs"></div>' +
    '<div class="btns"><button id="tfon" disabled>' + ic("check") + "Включить</button></div>");
  const N = m.querySelector("#tfn"), O = m.querySelector("#tfon"), S = m.querySelector("#tfs");
  m.querySelector("#tfcp").onclick = () => copyText(r.secret, "Ключ скопирован");
  N.oninput = () => { N.value = N.value.replace(/\D/g, "").slice(0, 6); O.disabled = N.value.length !== 6; };
  O.onclick = async () => {
    O.disabled = true;
    try {
      const z = await call("my2fa", { op: "on", code: N.value });
      m.close(); hap("n", "success"); after();
      const b = sheet("<h3>" + ic("key") + ' Резервные коды</h3><p class="muted">Если телефон потеряется — войдите одним из этих кодов. Каждый работает один раз. Сохраните их в надёжном месте: больше они не покажутся.</p>' +
        '<div class="tfbk">' + z.codes.map((c) => "<code>" + e(c) + "</code>").join("") + "</div>" +
        '<div class="btns"><button id="tfbc">' + ic("copy") + 'Скопировать все</button><button class="sec" id="tfbx">Сохранил</button></div>');
      b.querySelector("#tfbc").onclick = () => copyText(z.codes.join("\n"), "Коды скопированы");
      b.querySelector("#tfbx").onclick = () => b.close();
    } catch (y) { S.className = "rst bad"; S.textContent = y.message; N.select(); O.disabled = false; }
  };
  setTimeout(() => N.focus(), 300);
}
function tfaOff(after) {
  const m = sheet("<h3>" + ic("lock") + ' Выключить второй фактор?</h3><p class="muted">Вход на сайт снова будет только по паролю. Подтвердите кодом из приложения или резервным кодом.</p>' +
    '<input id="tfx" class="tfc" autocomplete="one-time-code" maxlength="12" placeholder="код"><div class="rst" id="tfs"></div><div class="btns"><button class="dng" id="tfxo">' + ic("x") + "Выключить</button></div>");
  const X = m.querySelector("#tfx"), S = m.querySelector("#tfs");
  m.querySelector("#tfxo").onclick = async () => {
    try { const r = await call("my2fa", { op: "off", code: X.value.trim() }); m.close(); toast(r.message); after(); } catch (y) { S.className = "rst bad"; S.textContent = y.message; X.select(); }
  };
  setTimeout(() => X.focus(), 300);
}
