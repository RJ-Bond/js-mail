// ---------- Профиль: имя, о себе, безопасность, почта, уведомления, статистика, оформление
const SEXN = { m: "мужской", f: "женский" };
const MONG = ["января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа", "сентября", "октября", "ноября", "декабря"];
const MONS = ["янв", "фев", "мар", "апр", "май", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"];
const TZS = [["Europe/Kaliningrad", "Калининград, МСК−1"], ["Europe/Moscow", "Москва, МСК"], ["Europe/Samara", "Самара, МСК+1"], ["Asia/Yekaterinburg", "Екатеринбург, МСК+2"],
  ["Asia/Omsk", "Омск, МСК+3"], ["Asia/Novosibirsk", "Новосибирск, МСК+4"], ["Asia/Krasnoyarsk", "Красноярск, МСК+4"], ["Asia/Irkutsk", "Иркутск, МСК+5"],
  ["Asia/Yakutsk", "Якутск, МСК+6"], ["Asia/Vladivostok", "Владивосток, МСК+7"], ["Asia/Magadan", "Магадан, МСК+8"], ["Asia/Kamchatka", "Камчатка, МСК+9"]];
const devTz = () => { try { return Intl.DateTimeFormat().resolvedOptions().timeZone || ""; } catch (x) { return ""; } };
const tzName = (z) => { const f = TZS.find((x) => x[0] === z); return f ? f[1] : z ? z.replace(/_/g, " ") : "как у сервера"; };
// Дата рождения: ГГГГ-ММ-ДД или --ММ-ДД (без года)
const fmtBday = (s) => { const m = /^(\d{4}|-)-(\d{2})-(\d{2})$/.exec(s || ""); return m ? Number(m[3]) + " " + MONG[Number(m[2]) - 1] + (m[1] === "-" ? "" : " " + m[1]) : ""; };
const fmtDay = (ts) => { const d = new Date(ts * 1000); return d.getDate() + " " + MONG[d.getMonth()] + " " + d.getFullYear(); };
const sexSeg = (cur, id) => '<div class="seg sgm" id="' + id + '">' + [["", "Не указывать"], ["m", "Мужской"], ["f", "Женский"]].map(([k, t]) => '<button type="button" data-sx="' + k + '" class="' + (k === (cur || "") ? "on" : "") + '">' + t + "</button>").join("") + "</div>";
const segPick = (root, sel, attr, on) => root.querySelectorAll(sel + " [" + attr + "]").forEach((b) => (b.onclick = () => { hap("s"); root.querySelectorAll(sel + " [" + attr + "]").forEach((x) => x.classList.toggle("on", x === b)); if (on) on(b); }));
const segVal = (root, sel, key) => { const b = root.querySelector(sel + " .on"); return b ? b.dataset[key] || "" : ""; };
// Дата рождения: день и месяц, год — по желанию (от 5 до 120 лет)
function bdayIn(id, v) {
  const m = /^(\d{4}|-)-(\d{2})-(\d{2})$/.exec(v || ""), y0 = new Date().getFullYear();
  const dd = m ? Number(m[3]) : 0, mm = m ? Number(m[2]) : 0, yy = m && m[1] !== "-" ? Number(m[1]) : 0;
  const o = (k, t, on) => '<option value="' + k + '"' + (on ? " selected" : "") + ">" + t + "</option>";
  let ds = o("", "День", !dd), ms = o("", "Месяц", !mm), ys = o("", "Год", !yy);
  for (let i = 1; i <= 31; i++) ds += o(i, i, i === dd);
  MONG.forEach((n, i) => (ms += o(i + 1, n, i + 1 === mm)));
  for (let i = y0 - 5; i >= y0 - 120; i--) ys += o(i, i, i === yy);
  return '<div class="bdp" id="' + id + '"><select data-b="d" aria-label="День">' + ds + '</select><select data-b="m" aria-label="Месяц">' + ms + '</select><select data-b="y" aria-label="Год">' + ys + "</select></div>";
}
const bdayVal = (root, id) => {
  const q = (k) => (root.querySelector("#" + id + ' [data-b="' + k + '"]') || {}).value || "", d = q("d"), m = q("m"), y = q("y"), z = (n) => String(n).padStart(2, "0");
  return d && m ? (y || "-") + "-" + z(m) + "-" + z(d) : "";
};

// Проверки безопасности ящика: [в порядке?, значок, что, пояснение, исправить, кнопка]
function secItems(d, x, p, tf) {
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
  if (tf) it.push(d.tfa ? [true, "shield", "Второй фактор включён"] : [false, "shield", "Второй фактор выключен", "Код из приложения защитит вход на сайт, даже если пароль кто-то узнает.", "tfa", "Включить"]);
  return it;
}
// Уровень защиты: щит с оценкой и список — что в порядке, что исправить
function secHtml(it) {
  const n = it.filter((i) => i[0]).length, all = n === it.length, pc = Math.round((n * 100) / it.length);
  const lv = all ? ["ok", "Отличная"] : pc >= 60 ? ["mid", "Хорошая"] : ["low", "Слабая"];
  return '<div class="card sprog' + (all ? " fold" : "") + '" id="pfsec"><div class="sph"' + (all ? ' role="button" tabindex="0" aria-expanded="false"' : "") + '><div class="spn lv-' + lv[0] + '">' + ic("shield") + "<span>" + n + "/" + it.length + "</span></div><div><div class=\"splv\">Уровень защиты</div><b>" + lv[1] + "</b>" +
    '<div class="muted">' + (all ? "Пароль, входы и пересылка — всё как надо" : "Есть что проверить: " + (it.length - n) + " · исправить можно прямо здесь") + '</div></div>' + (all ? ic("chev", "chev") : "") + '</div><div class="spbar lv-' + lv[0] + '"><i style="width:0" data-w="' + pc + '%"></i></div>' +
    it.slice().sort((a, b) => a[0] - b[0]).map((i) => '<div class="spi' + (i[0] ? " ok" : "") + '"><span class="spc">' + ic(i[0] ? "check" : i[1]) + '</span><span class="t">' + e(i[2]) + (i[0] ? "" : '<small class="muted">' + e(i[3]) + "</small>") + "</span>" +
      (i[0] ? "" : '<button class="sec" data-fix="' + i[4] + '">' + i[5] + "</button>") + "</div>").join("") +
    (!all && n ? '<button type="button" class="spmore" aria-expanded="false">' + ic("check") + "<span>Ещё " + n + " в порядке</span>" + ic("chev", "chev") + "</button>" : "") +
    // Действия — строками с пояснением: понятно, что произойдёт, до нажатия
    '<div class="list spa">' + [["mp", "key", "Новый пароль", "старый перестанет работать в почтовых программах", ""], ["lo", "logout", "Выйти везде", "новый пароль, пароли всех устройств удаляются", "dng"], ["nm", "x", "Это не я", "кто-то вошёл без вас: новый пароль сразу и сигнал администратору", "dng"]]
      .map((a) => '<button class="li ' + a[4] + '" id="' + a[0] + '"><span class="tic">' + ic(a[1]) + '</span><div class="t"><div class="a">' + a[2] + '</div><div class="muted">' + a[3] + "</div></div>" + ic("chev", "chev") + "</button>").join("") + "</div></div>";
}
// Почта по месяцам: столбики «пришло» и «ушло»
function statsHtml(st, d) {
  const ms = (st && st.months) || [], has = ms.filter((m) => m.in !== null);
  if (!has.length) return '<div class="card"><h2>' + ic("gauge") + " Статистика</h2>" + empty("gauge", "Статистики пока нет", "Она собирается с момента установки сервера — загляните через пару дней.", "", "empty-stats") + "</div>";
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
// Предпросмотр оформления: два письма и кнопка — меняются сразу с настройками
function looksPv() {
  const now = new Date().toISOString(), mk = (from, subj, prev, seen, att) => ({ id: "", from, subj, prev, seen, att, ts: now });
  return '<div class="lkpv" aria-hidden="true" data-noswipe><div class="lkh"><span>' + ic("in") + 'Входящие</span><span class="lkb">' + ic("pen") + "Написать</span></div>" +
    [mk("Анна Петрова", "Встреча в четверг", "Привет! Давай перенесём на 15:00, если удобно.", false, false), mk("Бухгалтерия", "Счёт за декабрь", "Документы во вложении, проверьте, пожалуйста.", true, true)].map((x) => mailRow(x, false)).join("") + "</div>";
}
function looksHtml() {
  const acc = ACC[effAcc()] ? effAcc() : "violet";
  return '<div id="pflook"><div class="card"><h2>' + ic("sun") + " Тема и цвет</h2>" + looksPv() + '<div class="seg fit thseg">' + [["", "Авто", "auto"], ["light", "Светлая", "sun"], ["dark", "Тёмная", "moon"], ["time", "По времени", "clock"]].map(([k, t, i]) => '<button class="' + ((PREF.theme || "") === k ? "on" : "") + '" data-th="' + k + '">' + ic(i) + "<span>" + t + "</span></button>").join("") + "</div>" + skinHtml() +
    '<div class="lbl">Цвет · <b class="acn">' + ACCN[acc] + '</b></div><div class="accs">' + Object.keys(ACC).filter((k) => k !== "xmas" || acc === k).map((k) => '<button class="' + (acc === k ? "on" : "") + '" data-ac="' + k + '" aria-label="Цвет: ' + ACCN[k] + '" title="' + ACCN[k] + '" style="background:linear-gradient(135deg,' + ACC[k][0] + "," + ACC[k][1] + " 60%," + ACC[k][2] + ')">' + (acc === k ? ic("check") : "") + "</button>").join("") + "</div>" +
    bgHtml() + segPref("Карточка приветствия", "sky", PREF.sky || "", [["", "По времени суток"], ["0", "В цвет темы"]]) +
    mbvHtml() +
    '</div><div class="card"><h2>' + ic("mail") + " Письма</h2>" +
    '<div class="lbl">Список писем</div><div class="seg fit">' + [["", "Обычный"], ["1", "Компактный"]].map(([k, t]) => '<button class="' + ((PREF.dense || "") === k ? "on" : "") + '" data-dn="' + k + '">' + t + "</button>").join("") + "</div>" +
    '<div class="lbl">Картинки в письмах</div><div class="seg fit">' + [["", "Показывать сразу"], ["0", "Скрывать до нажатия"]].map(([k, t]) => '<button class="' + ((PREF.mimg === "0" ? "0" : "") === k ? "on" : "") + '" data-mi="' + k + '">' + t + "</button>").join("") + "</div>" +
    '<div class="lbl">Письма в тёмной теме</div><div class="seg fit">' + [["", "Тоже тёмные"], ["1", "Как прислали"]].map(([k, t]) => '<button class="' + ((PREF.mlight || "") === k ? "on" : "") + '" data-ml="' + k + '">' + t + "</button>").join("") + "</div>" +
    '</div><div class="card"><h2>' + ic("sliders") + " Прочее</h2>" +
    '<div class="lbl">Размер текста</div><div class="seg fit">' + [["", "Обычный"], ["l", "Крупный"], ["xl", "Очень крупный"]].map(([k, t]) => '<button class="' + ((PREF.fs || "") === k ? "on" : "") + '" data-fs="' + k + '">' + t + "</button>").join("") + "</div>" +
    '<div class="lbl">Анимация</div><div class="seg fit">' + [["", "Включена"], ["1", "Выключена"]].map(([k, t]) => '<button class="' + ((PREF.still || "") === k ? "on" : "") + '" data-an="' + k + '">' + t + "</button>").join("") + "</div>" +
    segPref("Праздничное оформление", "fest", PREF.fest || "", [["", "Включено"], ["0", "Выключено"]]) +
    (ME.role === "admin" ? wintSeg() + admDens() : "") + langSeg() +
    '<div class="muted" style="margin-top:10px">MAX не сообщает свою тему, поэтому «Авто» — как в настройках телефона. «По времени» — тёмная с 20:00 до 7:00. «Чёрная» — для экранов OLED, бережёт заряд. Праздничное — снег и гирлянда с 20 декабря по 10 января и поздравление в день рождения. Оформление запоминается на этом устройстве.</div></div></div>';
}
function looksBind(M, again) {
  const set = (k, v) => { PREF[k] = v; savePrefs(); hap("s"); again(); };
  M.querySelectorAll("[data-th]").forEach((b) => (b.onclick = () => { if (PREF.skin === "oled" && b.dataset.th !== "dark") PREF.skin = ""; set("theme", b.dataset.th); }));
  skinBind(M, set);
  M.querySelectorAll("[data-ac]").forEach((b) => {
    b.onclick = () => set("acc", b.dataset.ac);
    // Наведение — название цвета в подписи
    const L = M.querySelector(".acn");
    b.onmouseenter = () => { if (L) L.textContent = ACCN[b.dataset.ac]; };
    b.onmouseleave = () => { if (L) L.textContent = ACCN[ACC[effAcc()] ? effAcc() : "violet"]; };
  });
  M.querySelectorAll("[data-fs]").forEach((b) => (b.onclick = () => set("fs", b.dataset.fs)));
  M.querySelectorAll("[data-dn]").forEach((b) => (b.onclick = () => set("dense", b.dataset.dn)));
  M.querySelectorAll("[data-ml]").forEach((b) => (b.onclick = () => set("mlight", b.dataset.ml)));
  M.querySelectorAll("[data-mi]").forEach((b) => (b.onclick = () => set("mimg", b.dataset.mi)));
  M.querySelectorAll("#pflook button[data-an]").forEach((b) => (b.onclick = () => set("still", b.dataset.an)));
  admDensBind(M);
  wintBind(M);
  langBind(M);
}
// Строка профиля: своя цветная иконка; пустое значение — метка «Добавить»
const pfRow = (k, icn, t, v, col, hint) => {
  const sm = v === null ? String(hint || "").replace(/^· /, "") : v;
  return '<div class="li" data-pe="' + k + '"><span class="tic" style="--c:' + col + '">' + ic(icn) + '</span><div class="t"><div class="a">' + t + "</div>" + (sm ? '<div class="muted">' + sm.charAt(0).toUpperCase() + sm.slice(1) + "</div>" : "") + "</div>" +
    (v === null ? '<span class="pfadd">' + ic("plus") + "Добавить</span>" : ic("chev", "chev")) + "</div>";
};
// Что заполнено в профиле: [ключ, название, есть?]
const pfDone = (p, name) => { const it = [["name", "Имя", !!name], ["photo", "Фото", !!p.photo], ["bday", "День рождения", !!p.bday], ["tz", "Часовой пояс", !!p.tz], ["rec", "Запасной адрес", !!p.recok]]; return { it: it, n: it.filter((x) => x[2]).length }; };
// Кольцо заполненности вокруг аватара
const pfRing = (f) => { const c = 2 * Math.PI * 47; return '<svg class="pfrg" viewBox="0 0 100 100"><circle cx="50" cy="50" r="47"/><circle class="on" cx="50" cy="50" r="47" stroke-dasharray="0 ' + c.toFixed(1) + '" data-da="' + (c * f).toFixed(1) + " " + c.toFixed(1) + '" transform="rotate(-90 50 50)"/></svg>'; };
// Кольцевая диаграмма: доли [{s, c}] от общего, подписи в центре
function donut(segs, tot, t1, t2) {
  const c = 2 * Math.PI * 40;
  let off = 0;
  const arcs = segs.filter((x) => x.s > 0).map((x) => { const l = Math.max(0.5, (x.s / tot) * c); const a = '<circle cx="50" cy="50" r="40" stroke="' + x.c + '" stroke-dasharray="' + Math.max(0.1, l - (segs.length > 1 ? 1.2 : 0)).toFixed(2) + " " + c.toFixed(2) + '" stroke-dashoffset="' + (-off).toFixed(2) + '" transform="rotate(-90 50 50)"/>'; off += l; return a; }).join("");
  return '<svg class="dnt" viewBox="0 0 100 100"><circle cx="50" cy="50" r="40" class="bg"/>' + arcs + '<text x="50" y="49" text-anchor="middle" class="d1">' + e(t1) + '</text><text x="50" y="63" text-anchor="middle" class="d2">' + e(t2) + "</text></svg>";
}
// Место в ящике: кольцо, по нажатию — по папкам
function pfSpace(d) {
  const p = d.q > 0 ? pct(d.used, d.q) : 0, col = p >= 90 ? "var(--bad)" : p >= 75 ? "var(--warn)" : "var(--acc)";
  return '<div class="card" id="pfspace"><h2>' + ic("disk") + ' Место в ящике</h2><div class="pfsp"><button class="dntb" id="pfspb" aria-label="Место по папкам">' +
    donut(d.q > 0 ? [{ s: d.used, c: col }] : [{ s: 1, c: col }], d.q > 0 ? d.q : 1, d.q > 0 ? p + "%" : fmtB(d.used), d.q > 0 ? "занято" : "без лимита") + "</button>" +
    '<div class="pfspt"><b>' + fmtB(d.used) + "</b>" + (d.q > 0 ? '<span class="muted">из ' + fmtB(d.q) + " · свободно " + fmtB(Math.max(0, d.q - d.used)) + "</span>" : '<span class="muted">без ограничения</span>') +
    (PREVIEW ? "" : '<button class="sec" id="pfspm">' + ic("folder") + "По папкам</button>") + '</div></div><div id="pfspd"></div></div>';
}
// Значок устройства по названию пароля
const devIc = (s) => (/mac|ноут|laptop|windows|win|пк|\bpc\b|компьютер|linux|desktop/i.test(s || "") ? "laptop" : /outlook|thunderbird|почт|mail/i.test(s || "") ? "mail" : "phone");
// Фото профиля: своё с устройства, из MAX или инициалы — и цвет кружка
function avSheet(p, name, a, after) {
  const HUES = [262, 222, 195, 165, 135, 42, 22, 0, 330, 295];
  const own = Number.isFinite(p.avc) ? p.avc : null;
  const m = sheet("<h3>" + ic("user") + ' Фото профиля</h3><div class="avpv">' + avatar(name, a, p.photo, own) + "</div>" +
    '<div class="btns avop"><button id="avup">' + ic("img") + (p.photo ? "Другое фото" : "Выбрать фото") + "</button>" + (p.photo ? '<button class="sec" id="avdl">' + ic("trash") + "Убрать фото</button>" : "") +
    (!ME.web && p.phs !== "max" ? '<button class="sec" id="avmx">' + MXI("", "") + " Фото из MAX</button>" : "") + '</div><input type="file" id="avf" accept="image/jpeg,image/png,image/webp" hidden>' +
    '<div class="lbl">Цвет кружка с инициалами</div><div class="avhs">' + ['<button data-h="" class="' + (own === null ? "on" : "") + '" aria-label="Авто" title="Авто" style="background:conic-gradient(#f43f5e,#f59e0b,#22c55e,#06b6d4,#6366f1,#f43f5e)"></button>'].concat(HUES.map((h) => '<button data-h="' + h + '" class="' + (own === h ? "on" : "") + '" aria-label="Цвет" style="background:' + avBg(h) + '">' + (own === h ? ic("check") : "") + "</button>")).join("") + "</div>" +
    '<p class="muted">Фото хранится на сервере почты: его видите вы и администратор. Подойдёт JPEG, PNG или WebP — страница сама уменьшит его.</p>');
  const done = (r) => { ME.prof = r.prof; const s = document.querySelector(".sbu .av"); if (s) s.outerHTML = avatar(name, a, r.prof.photo, r.prof.avc); m.close(); after(); };
  const F = m.querySelector("#avf");
  m.querySelector("#avup").onclick = () => F.click();
  F.onchange = async () => {
    const f = F.files && F.files[0]; if (!f) return;
    try {
      const img = await new Promise((ok, no) => { const i = new Image(); i.onload = () => ok(i); i.onerror = () => no(new Error("Картинка не открылась — выберите другую")); i.src = URL.createObjectURL(f); });
      const S = 256, c = document.createElement("canvas"), k = Math.min(img.naturalWidth, img.naturalHeight);
      c.width = c.height = S;
      c.getContext("2d").drawImage(img, (img.naturalWidth - k) / 2, (img.naturalHeight - k) / 2, k, k, 0, 0, S, S);
      URL.revokeObjectURL(img.src);
      let q = 0.86, url = c.toDataURL("image/jpeg", q);
      while (url.length > 120000 && q > 0.4) { q -= 0.12; url = c.toDataURL("image/jpeg", q); }
      done(await call("myphoto", { op: "set", img: url })); toast("Фото обновлено");
    } catch (y) { fail(y); }
  };
  if (m.querySelector("#avdl")) m.querySelector("#avdl").onclick = async () => { try { done(await call("myphoto", { op: "del" })); toast("Фото убрано — теперь инициалы"); } catch (y) { fail(y); } };
  if (m.querySelector("#avmx")) m.querySelector("#avmx").onclick = async () => { try { done(await call("myphoto", { op: "max" })); toast("Фото из MAX появится при следующем открытии"); } catch (y) { fail(y); } };
  m.querySelectorAll("[data-h]").forEach((b) => (b.onclick = async () => { hap("s"); try { done(await call("myphoto", { op: "color", h: b.dataset.h })); } catch (y) { fail(y); } }));
}
// Мини-шапка: появляется, когда большая уходит вверх
function pfMini(M) {
  const H = M.querySelector(".pfh"), B = M.querySelector(".pfmini");
  if (!H || !B || !window.IntersectionObserver) return;
  if (pfMini.o) pfMini.o.disconnect();
  pfMini.o = new IntersectionObserver((en) => en.forEach((x) => B.classList.toggle("on", !x.isIntersecting && x.boundingClientRect.top < 0)), { threshold: 0 });
  pfMini.o.observe(H);
  B.onclick = () => window.scrollTo({ top: 0, behavior: RMO() ? "auto" : "smooth" });
}

// Плашка под выбранной вкладкой: переезжает к нажатой; now — сразу, без движения (открытие, поворот экрана)
function pfInd(M, now) {
  const T = M.querySelector(".pftabs"), I = T && T.querySelector(".pfti"), b = T && T.querySelector("[data-pft].on");
  if (!I || !b || !b.offsetWidth) return;
  // Закреплённые вкладки — сразу под шапкой приложения (на компьютере — под полоской с именем)
  const H = document.querySelector("header"), hh = H && getComputedStyle(H).position === "sticky" ? H.offsetHeight : 0;
  T.style.setProperty("--pft", Math.max(58, hh + 4) + "px");
  if (now) I.style.transition = "none";
  I.style.width = b.offsetWidth + "px"; I.style.height = b.offsetHeight + "px";
  I.style.transform = "translate(" + b.offsetLeft + "px," + b.offsetTop + "px)";
  if (now) { void I.offsetWidth; I.style.transition = ""; }
}
// Вкладку сменили, когда панель закреплена: показать новый раздел с начала
function pfTop(M) {
  const T = M.querySelector(".pftabs"), P = M.querySelector(".pfpane.on");
  if (!T || !P) return;
  const y = P.getBoundingClientRect().top - (parseFloat(getComputedStyle(T).top) || 0) - T.offsetHeight - 10;
  if (y < 0) window.scrollBy(0, y);
}

let PFTAB = "me";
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
  const dn = pfDone(p, name), fr = dn.n / dn.it.length;
  const mc = st && st.months && st.months.length ? st.months[st.months.length - 1] : null;
  const days = p.since ? Math.max(1, Math.floor((Date.now() / 1000 - p.since) / 86400)) : 0;
  // Шапка: аватар с кольцом заполненности, пилюли-ссылки, три цифры
  let h = '<div class="pfmini"><div class="pfmb">' + avatar(name, d.a, p.photo, p.avc) + "<b>" + e(name || d.a) + "</b><span>" + e(d.a) + "</span></div></div><div class=\"pfbk\"></div>" +
    '<div class="card pfh"><button class="pfav" data-pe="photo" aria-label="Фото профиля" title="Заполнено ' + Math.round(fr * 100) + '%">' + avatar(name, d.a, p.photo, p.avc) + pfRing(fr) +
    (PREVIEW ? "" : '<span class="pfcam">' + ic("img") + "</span>") + '</button><div class="pft"><b>' + e(name || "Без имени") + '</b><div class="muted">' + e(d.a) + "</div>" +
    '<div class="pfs">' + (p.since ? ic("clock") + "С нами с " + fmtDay(p.since) : "") + "</div></div>" +
    '<button class="sec ib" data-pe="name" aria-label="Изменить имя">' + ic("pen") + "</button>" +
    '<div class="pfk"><div><b>' + (mc ? (mc.in || 0) + (mc.out || 0) : "—") + "</b><span>писем/мес</span></div><div><b>" + fmtB(d.used) + "</b><span>" + (d.q > 0 ? "из " + fmtB(d.q) : "занято") + "</span></div><div><b>" + (days || "—") + "</b><span>" + (days ? plural(days, "день", "дня", "дней") + " с нами" : "с нами") + "</span></div></div></div>";
  // Заполнить профиль: полоса и чего не хватает; можно скрыть на месяц
  const banOff = Number(sget(LS, "jsm_pfban") || 0) > Date.now();
  let ban = "";
  if (!PREVIEW && dn.n < dn.it.length && !banOff)
    ban = '<div class="card pfban" id="pfban"><div class="pbh"><span class="tic" style="--c:#ec4899">' + ic("gift") + '</span><div class="t"><b>Заполните профиль — ' + dn.n + " из " + dn.it.length + '</b><div class="pbar"><i style="width:' + Math.round(fr * 100) + '%"></i></div></div><button class="ib pbx" id="pbx" aria-label="Скрыть" title="Скрыть на месяц">' + ic("x") + "</button></div>" +
      '<div class="pbc">' + dn.it.filter((x) => !x[2]).map((x) => '<button class="sec" ' + (x[0] === "bday" ? 'id="pbb"' : 'data-pe="' + x[0] + '"') + ">" + ic("plus") + x[1] + "</button>").join("") + "</div>" +
      (p.bday ? "" : '<div class="pbf" id="pbf" hidden><div class="muted">Бот поздравит вас в этот день. Дату видите вы и администратор; год можно не указывать.</div><div class="lbl">День рождения</div>' + bdayIn("pab", "") + '<div class="lbl">Пол</div>' + sexSeg(p.sex, "pas") +
        '<div class="btns"><button id="pasv">' + ic("check") + "Сохранить</button></div></div>") + "</div>";
  // Разделы: на компьютере — вкладками, на телефоне — подряд с заголовками
  const PT = [["me", "user", "Личное", "Личное"], ["sec", "shield", "Безопасность", "Защита"], ["dev", "phone", "Устройства и входы", "Входы"], ["ntf", "bell", "Почта и уведомления", "Почта"]].concat(PREVIEW ? [] : [["look", "sun", "Вид", "Вид"]]);
  const pane = (k, a, b) => { const t = PT.find((y) => y[0] === k); return '<div class="pfpane' + (PFTAB === k ? " on" : "") + '" data-pp="' + k + '"><div class="pfgl">' + ic(t[1]) + t[2] + '</div><div class="pfgrid"><div class="pfcol">' + a + "</div>" + (b ? '<div class="pfcol">' + b + "</div>" : "") + "</div></div>"; };
  if (!PT.some((y) => y[0] === PFTAB)) PFTAB = "me";
  const Lme = ban +
    '<div class="card pfli"><div class="list">' +
    pfRow("name", "user", "Имя", name ? e(name) + " · так видят ваши письма" : null, "#6366f1", "· так видят ваши письма") +
    pfRow("photo", "img", "Фото", p.photo ? (p.phs === "own" ? "своё фото" : "из MAX") : p.phs === "none" ? "инициалы" : null, "#8b5cf6") +
    pfRow("bday", "gift", "День рождения", p.bday ? fmtBday(p.bday) : null, "#ec4899", "· бот поздравит") +
    pfRow("bday", "user", "Пол", SEXN[p.sex] || null, "#14b8a6") + "</div></div>" +
    '<div class="card pfli"><h2>' + ic("mail") + ' Связь</h2><div class="list">' +
    pfRow("rec", "mail", "Запасной адрес", p.rec ? e(p.rec) + (p.recok ? " · подтверждён" : " · не подтверждён") : null, p.recok ? "#10b981" : "var(--warn)", "· нужен, если забудете пароль") +
    pfRow("tz", "clock", "Часовой пояс", p.tz ? e(tzName(p.tz)) + " · для уведомлений и поздравлений" : null, "#0ea5e9", "· сейчас " + e(tzName(""))) + "</div></div>";
  const si = secItems(d, x, p, !PREVIEW), nbad = si.filter((i) => !i[0]).length;
  // Красное — то, что похоже на чужой доступ (пересылка наружу, много адресов); остальное — жёлтое
  const sev = si.some((i) => !i[0] && (i[4] === "fwd" || i[4] === "log")) ? "bad" : "wrn";
  const Rsec = secHtml(si);
  const Rweb = PREVIEW ? "" : '<div class="card" id="pfweb"><h2>' + ic("shield") + " Вход на сайт</h2>" + SK.rows(2) + "</div>";
  const Rlm = PREVIEW ? "" : '<div class="card" id="pflm"><h2>' + ic("globe") + " Откуда входили за месяц</h2>" + SK.rows(2) + "</div>";
  let Rdev = "", Rlog = "";
  if (x) {
    Rdev = '<div class="card" id="mydev"><h2>' + ic("phone") + " Мои устройства</h2>" + (x.apps.length ? x.apps.map((a) => '<div class="li" style="cursor:default"><span class="tic">' + ic(devIc(a.desc)) + '</span><div class="t"><div class="a">' + e(a.desc || "без названия") + '</div><div class="muted">свой пароль' + (a.ts ? " · с " + fmtD(isoTs(a.ts)) : "") + "</div></div>" +
      (a.id ? '<button class="sec" data-ad="' + e(a.id) + '" data-an="' + e(a.desc || "без названия") + '" aria-label="Удалить">' + ic("trash") + "</button>" : "") + "</div>").join("") : empty("phone", "Отдельных паролей нет", "Все устройства входят основным паролем. Свой пароль у телефона пригодится, если он потеряется.")) +
      '<div class="btns"><button class="sec" id="ma2"' + (x.apps.length >= 5 ? " disabled" : "") + ">" + ic("plus") + "Добавить устройство</button></div>" + (x.apps.length >= 5 ? '<div class="muted">Не больше 5 — удалите ненужные.</div>' : "") + "</div>";
    Rlog = '<div class="card" id="mylog"><h2>' + ic("lock") + " Входы за 3 дня</h2>" + (d.seen && d.seen.mail && d.seen.mail.ts ? '<div class="muted" style="margin:-4px 0 6px">Последний вход из почтовой программы: ' + ago(d.seen.mail.ts) + " · " + e(VIA[d.seen.mail.via] || d.seen.mail.via || "") + "</div>" : "") + (x.logins.length ? x.logins.map((l) => '<div class="li" style="cursor:default"><span class="tic">' + ic(/sub/.test(l.via) ? "send" : /http/.test(l.via) ? "globe" : /sieve/.test(l.via) ? "sliders" : "mail") + '</span><div class="t"><div class="a">' + e(VIA[l.via] || l.via) + '</div><div class="muted">' + (innerIp(l.ip) ? "внутренний адрес " : "IP ") + e(l.ip) + " · " + ago(isoTs(l.ts)) + (l.n > 1 ? " · ×" + l.n : "") + "</div></div></div>").join("") : empty("lock", "Входов не было", "За 3 дня в ящик никто не входил.")) + "</div>";
  }
  const vt = d.vac.text ? (d.vac.text.length > 40 ? d.vac.text.slice(0, 40) + "…" : d.vac.text) : "";
  const Lml = '<div class="card"><h2>' + ic("fwd") + " Ответы и подпись</h2>" +
    tgl("fwd", "Пересылка", d.fw ? e(d.fw) + ' · <a href="#" data-ed="fwd">изменить</a>' : "копии писем на другой адрес", !!d.fw, "fwd") +
    tgl("vac", "Автоответ", d.vac.on ? (vt ? "«" + e(vt) + "» · " : "включён · ") + '<a href="#" data-ed="vac">изменить</a>' : "ответ всем, кто пишет, пока вас нет", d.vac.on, "sun") + sigRow(d.sig) + "</div>" +
    '<div class="card"><h2>' + ic("sliders") + " Порядок во входящих</h2>" +
    '<div class="tg lnk" id="myrul"><span class="tl"><span class="tic">' + ic("sliders") + '</span><span class="tt">Правила для входящих<small id="myruls">сами раскладывают письма по папкам</small></span></span>' + ic("chev", "chev") + "</div>" +
    '<div class="tg lnk" id="mybook"><span class="tl"><span class="tic">' + ic("user") + '</span><span class="tt">Адресная книга<small>подсказываются первыми, когда пишете письмо</small></span></span>' + ic("chev", "chev") + "</div>" +
    '<div class="tg lnk" id="mysubs"><span class="tl"><span class="tic">' + ic("news") + '</span><span class="tt">Мои рассылки<small>отписаться или убрать в «Спам» одной кнопкой</small></span></span>' + ic("chev", "chev") + "</div>" +
    "</div>" + '<div class="card"><h2>' + ic("userp") + " Ящики и перенос</h2>" +
    '<div class="tg lnk" id="mylnk"><span class="tl"><span class="tic">' + ic("userp") + '</span><span class="tt">Мои другие ящики<small id="mylnks">войти в оба и переключаться в «Почте»</small></span></span>' + ic("chev", "chev") + "</div>" +
    '<div class="tg lnk" id="myimp"><span class="tl"><span class="tic">' + ic("down") + '</span><span class="tt">Перенести почту из старого ящика<small id="myimps">Яндекс, Mail.ru, Gmail и другие</small></span></span>' + ic("chev", "chev") + "</div></div>";
  const qt = wp.quiet ? "тихо " + wp.quiet.replace("-", "–") : "без тихих часов";
  const Lnt = '<div class="card" id="pfntf"><h2>' + ic("bell") + " Уведомления</h2>" + (ME.web && !PREVIEW
    ? tgl("bn", "В этом браузере", "уведомление о новом письме, пока сайт открыт", BN.on(), "bell") + '<div class="muted" style="margin-top:8px">А в любое время — в боте MAX: откройте его, там уведомления включаются одной кнопкой.</div><div class="btns" id="pfbot" hidden><a class="btn sec" target="_blank" rel="noopener">' + MXI("", "") + " Открыть бота в MAX</a></div>"
    : tgl("watch", "Новые письма в MAX", d.watch ? "бот пришлёт уведомление" + (wp.from ? " · только от выбранных" : "") : "уведомления выключены", d.watch, "bell") +
      tgl("sd", "Сводка спама", "раз в день в 9:00, если что-то попало в «Спам»", wp.sd !== false, "spam") +
      '<div class="tg lnk" data-ed="wp"><span class="tl"><span class="tic">' + ic("clock") + '</span><span class="tt">Тихие часы и отправители<small>' + qt + (wp.prev === false ? " · без начала письма" : "") + "</small></span></span>" + ic("chev", "chev") + "</div>" +
      '<div class="muted" style="margin-top:8px">Время — по вашему поясу: ' + e(tzName(p.tz)) + ' · <a href="#" data-pe="tz">изменить</a>. По нему же тихие часы, сводка спама, отложенные письма и поздравление с днём рождения.</div>') + "</div>";
  h += '<div class="seg ptabs pftabs" role="tablist"><b class="pfti" aria-hidden="true"></b>' + PT.map((y) => '<button role="tab" aria-selected="' + (PFTAB === y[0]) + '" data-pft="' + y[0] + '" class="' + (PFTAB === y[0] ? "on" : "") + '">' + ic(y[1]) + '<span class="ptl">' + y[2] + '</span><span class="pts">' + y[3] + "</span>" + (y[0] === "sec" && nbad ? '<i class="cnt ' + sev + '">' + nbad + "</i>" : "") + "</button>").join("") + "</div>" +
    pane("me", Lme, pfSpace(d) + statsHtml(st, d)) + pane("sec", Rsec, Rweb) + pane("dev", Rdev + Rlog, Rlm) + pane("ntf", Lml, Lnt) + (PREVIEW ? "" : pane("look", looksHtml()));
  if (ME.web && !PREVIEW) h += '<div class="pfout"><button class="sec" id="pfout">' + ic("logout") + "Выйти из почты на этом устройстве</button></div>";
  const M = $("#main");
  M.innerHTML = h;
  requestAnimationFrame(() => requestAnimationFrame(() => {
    const b = M.querySelector(".spbar i"); if (b) b.style.width = b.dataset.w;
    const r = M.querySelector(".pfrg .on"); if (r) r.setAttribute("stroke-dasharray", r.dataset.da);
  }));
  pfMini(M);
  const pfTab = (k) => { PFTAB = k; M.querySelectorAll("[data-pp]").forEach((y) => y.classList.toggle("on", y.dataset.pp === k)); M.querySelectorAll("[data-pft]").forEach((y) => { y.classList.toggle("on", y.dataset.pft === k); y.setAttribute("aria-selected", y.dataset.pft === k); }); pfInd(M); };
  M.querySelectorAll("[data-pft]").forEach((b) => (b.onclick = () => { hap("s"); pfTab(b.dataset.pft); pfTop(M); }));
  pfInd(M, true);
  if (window.ResizeObserver) {
    if (pfInd.o) pfInd.o.disconnect();
    pfInd.o = new ResizeObserver(() => pfInd(M, true));
    M.querySelectorAll(".pftabs, [data-pft]").forEach((y) => pfInd.o.observe(y));
  }
  // Вход паролем на сайте: ссылка на бота, где включаются уведомления
  if ($("#pfbot")) pre("winfo").then((r) => { const b = $("#pfbot"); if (b && r.bot) { b.querySelector("a").href = r.bot; b.hidden = false; } }).catch(() => null);
  moreRows($("#mylog"), 3);
  const again = () => (TAB === "prof" ? vProf() : null);
  // Правка «о себе»
  const edit = {
    name: () => (PREVIEW ? call("myname").catch(fail) : nameSheet(name, again)),
    photo: () => (PREVIEW ? toast(NOPV, true) : avSheet(p, name, d.a, again)),
    bday: () => (PREVIEW ? call("myprofset").catch(fail) : aboutSheet(p, again)),
    tz: () => (PREVIEW ? call("myprofset").catch(fail) : tzSheet(p, again)),
    rec: () => (PREVIEW ? call("myrec").catch(fail) : recSheet(p, again)),
  };
  M.querySelectorAll("[data-pe]").forEach((r) => (r.onclick = (ev) => { ev.preventDefault(); edit[r.dataset.pe](); }));
  if ($("#pbx")) $("#pbx").onclick = () => {
    sset(LS, "jsm_pfban", String(Date.now() + 30 * 86400000));
    const B = $("#pfban"); B.classList.add("gone"); setTimeout(() => B.remove(), 260);
    if (!p.asked) call("myprofset", { asked: true }).catch(() => null);
  };
  if ($("#pbb")) $("#pbb").onclick = () => { const f = $("#pbf"); if (!f) return edit.bday(); f.hidden = !f.hidden; $("#pbb").classList.toggle("on", !f.hidden); };
  if ($("#pasv")) {
    segPick(M, "#pas", "data-sx");
    $("#pasv").onclick = async () => {
      const b = bdayVal(M, "pab"), s = segVal(M, "#pas", "sx");
      if (!b && !s) return toast("Выберите день и месяц", true);
      try { await call("myprofset", { bday: b, sex: s, asked: true }); hap("n", "success"); toast(b ? "Спасибо! В этот день бот вас поздравит" : "Сохранено"); again(); } catch (y) { fail(y); }
    };
  }
  // Место по папкам — по нажатию
  const spOpen = () => {
    const D = $("#pfspd"); if (!D || PREVIEW) return;
    if (D.dataset.on) { D.innerHTML = ""; delete D.dataset.on; return; }
    D.dataset.on = "1"; D.innerHTML = '<div class="sk" style="height:12px;border-radius:6px;margin:10px 0"></div>';
    call("myspace").then((sp) => {
      const Ls = (sp && sp.list) || [], tot = Ls.reduce((a, y) => a + y.size, 0);
      if (!tot) { D.innerHTML = '<div class="esm">' + empty("folder", "Папки пока пустые", "Место появится, когда придут письма.", "", "empty-inbox") + "</div>"; return; }
      const col = (y, i) => (frole(y) === "trash" ? "var(--mute)" : frole(y) === "junk" ? "var(--bad)" : SPC[i % SPC.length]);
      const segs = Ls.slice(0, 5).map((y, i) => ({ s: y.size, c: col(y, i) })), rest = Ls.slice(5).reduce((a, y) => a + y.size, 0);
      if (rest) segs.push({ s: rest, c: "var(--line)" });
      const B = $("#pfspb"); if (B) B.innerHTML = donut(segs, tot, d.q > 0 ? pct(d.used, d.q) + "%" : fmtB(d.used), Ls.length + " " + plural(Ls.length, "папка", "папки", "папок"));
      D.innerHTML = spaceBar(sp, d, {});
      D.querySelectorAll("[data-fid]").forEach((r) => (r.onclick = () => mailsPage(r.dataset.fid)));
      const cl = D.querySelector("#spcl");
      if (cl) cl.onclick = async () => {
        if (!(await dangerAsk({ title: "Очистить «Корзину» и «Спам»?", text: "Письма оттуда удалятся навсегда. Вернуть их не получится." }))) return;
        cl.disabled = true;
        try { let k = 0; for (const r of ["trash", "junk"]) k += (await call("myclean", { role: r })).n || 0; doneFx("«Корзина» и «Спам» пусты", "Удалено писем: " + k); again(); } catch (y) { fail(y); cl.disabled = false; }
      };
    }).catch((y) => { D.innerHTML = ""; delete D.dataset.on; fail(y); });
  };
  if ($("#pfspb")) $("#pfspb").onclick = spOpen;
  if ($("#pfspm")) $("#pfspm").onclick = spOpen;
  if ($("#pfout")) $("#pfout").onclick = () => webLogout();
  // Безопасность
  const fix = {
    pass: () => $("#mp").click(), rec: () => edit.rec(), fwd: () => myFwd(d), log: () => { pfTab("dev"); jump($("#mylog")); }, dev: () => { pfTab("dev"); jump($("#mydev")); }, tfa: () => tfaSetup(again),
  };
  const sf = M.querySelector("#pfsec.fold .sph");
  if (sf) {
    sf.onclick = () => { hap("s"); sf.setAttribute("aria-expanded", String(sf.parentNode.classList.toggle("open"))); };
    sf.onkeydown = (ev) => { if (ev.key === "Enter" || ev.key === " ") { ev.preventDefault(); sf.click(); } };
  }
  const more = M.querySelector("#pfsec .spmore");
  if (more) more.onclick = () => { hap("s"); more.setAttribute("aria-expanded", String(more.parentNode.classList.toggle("showok"))); };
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
  if ($("#pflm")) logMap($("#pflm"));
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
  $("#mylnk").onclick = () => (PREVIEW ? toast("Это просмотр — ящики привязывает сам пользователь", true) : linkSheet());
  if (!PREVIEW) call0("mylinks").then((r) => { const el = $("#mylnks"); if (el && (r.list || []).length) el.textContent = r.list.map((x) => x.a).join(", "); }).catch(() => null);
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
    try { const r = await call("myname", { name: I.value }); ME.name = r.name; $("#sub").textContent = domsTxt(ME.mdoms) || ME.host || ""; m.close(); toast("Имя сохранено"); after(); } catch (y) { fail(y); }
  };
  setTimeout(() => I.focus(), 300);
}
function aboutSheet(p, after) {
  const m = sheet("<h3>" + ic("gift") + ' О себе</h3><p class="muted">Видите вы и администратор. В день рождения бот пришлёт поздравление. Год можно не указывать.</p>' +
    '<div class="lbl">Дата рождения</div>' + bdayIn("pbd", p.bday) + '<div class="lbl">Пол</div>' + sexSeg(p.sex, "psx") +
    '<div class="btns"><button id="pbs">Сохранить</button>' + (p.bday ? '<button class="sec" id="pbc">Убрать дату</button>' : "") + "</div>");
  segPick(m, "#psx", "data-sx");
  const save = async (b) => { try { await call("myprofset", { bday: b, sex: segVal(m, "#psx", "sx"), asked: true }); m.close(); toast("Сохранено"); after(); } catch (y) { fail(y); } };
  m.querySelector("#pbs").onclick = () => save(bdayVal(m, "pbd"));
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
// «Откуда входили за месяц»: почтовые программы и сайт по провайдерам (страна — по домену провайдера)
async function logMap(C) {
  let r; try { r = await call0("mylogmap"); } catch (x) { C.remove(); return; }
  if (!C.isConnected) return;
  if (!r.list.length) { C.innerHTML = "<h2>" + ic("globe") + " Откуда входили за месяц</h2>" + '<div class="esm">' + empty("globe", "Входов не было", "За 30 дней в ящик не входили почтовыми программами.") + "</div>"; return; }
  const mx = Math.max(...r.list.map((x) => x.n));
  C.innerHTML = '<div class="chead"><h2>' + ic("globe") + ' Откуда входили за месяц</h2><span class="muted">' + r.n + " " + plural(r.n, "адрес", "адреса", "адресов") + "</span></div>" +
    '<div class="lmap">' + r.list.map((x) => '<div class="lmr"><div class="t"><b>' + (x.org === "локальная сеть" ? ic("home") : flag(x.org)) + e(x.org || "неизвестный провайдер") + "</b><small>" + e(x.ips.join(", ")) + (x.n > x.ips.length ? " и ещё " + (x.n - x.ips.length) : "") + "</small></div>" +
      '<div class="lmb"><i style="width:' + Math.max(8, Math.round((x.n / mx) * 100)) + '%"></i></div><span class="muted">' + ago(x.last) + "</span></div>").join("") + "</div>" +
    '<div class="muted" style="margin-top:8px">Последний вход с каждого адреса: телефоны и компьютеры с почтовыми программами. Незнакомый провайдер или страна — смените пароль («Это не я» в карточке входа или «Сменить пароль» выше).</div>';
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
    // Текущий вход — зелёная точка и «это вы»
    (ss.list.length ? ss.list.map((l) => '<div class="li wsr' + (l.me ? " me" : "") + '" style="cursor:default"><span class="tic" style="--c:' + (l.me ? "#10b981" : l.live ? "var(--acc)" : "var(--mute)") + '">' + ic(l.me ? "laptop" : "globe") + (l.me ? '<i class="wsd"></i>' : "") + '</span><div class="t"><div class="a">' + e(l.org || (innerIp(l.ip) ? "внутренняя сеть" : "IP " + l.ip)) + (l.me ? ' <span class="pill ok">это вы</span>' : l.live ? ' <span class="pill">действует</span>' : l.rev ? ' <span class="pill bad">завершён</span>' : "") + '</div><div class="muted">' + e(l.ip) + " · " + ago(isoTs(l.ts)) + "</div></div>" +
      (l.live && !l.me && l.t ? '<button class="sec wsk" data-wk="' + l.t + '" title="Завершить этот вход" aria-label="Завершить этот вход">' + ic("logout") + "Выйти</button>" : "") + "</div>").join("")
      : '<div class="esm">' + empty("globe", "Входов на сайт не было", "На сайт паролем этого ящика ещё не входили.") + "</div>") +
    '<div class="muted" style="margin-top:8px">' + ttl + "</div>" +
    '<div class="btns"><button class="sec dng" id="wsout">' + ic("logout") + 'Выйти на сайте везде</button><button class="sec" id="wspv">' + ic("eye") + "Как мы храним данные</button></div>";
  moreRows(C, 3);
  C.querySelectorAll("[data-wk]").forEach((b) => (b.onclick = async () => {
    const r0 = b.closest(".wsr"), who = r0 ? r0.querySelector(".a").textContent.replace(/действует$/, "").trim() : "";
    if (!(await ask("Завершить вход " + (who ? "«" + who + "»" : "") + "? На том устройстве откроется страница входа. Пароль не меняется."))) return;
    b.disabled = true;
    try { const r = await call("mywebkill", { t: Number(b.dataset.wk) }); toast(r.message); webSec(C); } catch (y) { fail(y); b.disabled = false; }
  }));
  C.querySelector("#wspv").onclick = () => privacySheet();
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
