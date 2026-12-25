// ---------- Настройка почты
const PL = [["android", "Android"], ["iphone", "iPhone"], ["windows", "Windows"], ["mac", "Mac"], ["web", "Браузер"]];
// Почтовые программы для каждой платформы: [ключ, название, пояснение]
const CLI = {
  android: [["tb", "Thunderbird", "бесплатно, без рекламы"], ["gmail", "Gmail", "уже есть на телефоне"], ["fair", "FairEmail", "простая и приватная"]],
  iphone: [["mail", "Почта", "встроенная · настроится сама"], ["canary", "Canary Mail", "из App Store"], ["spark", "Spark", "из App Store"], ["gmail", "Gmail", "из App Store"], ["outlook", "Outlook", "из App Store"]],
  windows: [["tb", "Thunderbird", "бесплатно"], ["outlook", "Outlook", "Microsoft 365"], ["em", "eM Client", "бесплатно"]],
  mac: [["mail", "Почта", "встроенная"], ["tb", "Thunderbird", "бесплатно"], ["outlook", "Outlook", "из App Store"]],
  web: [["app", "Здесь", "в этом приложении"], ["nc", "Облако", "веб-почта Nextcloud"]],
};
// Значок программы: буква на её цвете (белый текст читается) или значок; рекомендуемая для платформы
const CLC = { tb: ["T", "#1a5fb4"], gmail: ["G", "#c5221f"], fair: ["F", "#2f5f9e"], mail: ["", "#1468d8", "mail"], canary: ["C", "#a35400"], spark: ["S", "#1d4ed8"],
  outlook: ["O", "#0f6cbd"], em: ["eM", "#5b3fb8"], app: ["", "#4f46e5", "phone"], nc: ["", "#006aa3", "globe"] };
const CLREC = { android: "tb", iphone: "mail", windows: "tb", mac: "mail" };
// Где скачать: магазин или сайт программы (встроенным программам ссылка не нужна)
const CLDL = { "android-tb": "https://play.google.com/store/apps/details?id=net.thunderbird.android", "android-fair": "https://play.google.com/store/apps/details?id=eu.faircode.email",
  "android-gmail": "https://play.google.com/store/apps/details?id=com.google.android.gm", "iphone-canary": "https://apps.apple.com/app/id1155470386", "iphone-spark": "https://apps.apple.com/app/id997102246",
  "iphone-gmail": "https://apps.apple.com/app/id422689480", "iphone-outlook": "https://apps.apple.com/app/id951937596", "windows-tb": "https://www.thunderbird.net/ru/",
  "windows-em": "https://www.emclient.com/", "mac-tb": "https://www.thunderbird.net/ru/" };
const clIcon = (k) => { const x = CLC[k] || ["?", "var(--mute)"]; return '<i class="clic" style="--c:' + x[1] + '">' + (x[2] ? ic(x[2]) : e(x[0])) + "</i>"; };
// Платформа этого устройства — по браузеру
const devPlat = () => (/iPhone|iPad/.test(navigator.userAgent) ? "iphone" : /Android/.test(navigator.userAgent) ? "android" : /Mac/.test(navigator.userAgent) ? "mac" : "windows");
const isPhone = () => /iPhone|iPad|Android/.test(navigator.userAgent);
function howto(p) {
  const host = e(ME.host), login = e(myBox() || "ваш полный адрес"), tb = "https://www.thunderbird.net/ru/";
  const A = (u, t) => '<a href="' + u + '" target="_blank" rel="noopener">' + t + "</a>";
  const prof = myBox() ? '<button id="pf" class="wide">' + ic("phone") + "Установить профиль</button>" : "";
  const passHint = "отдельный «Свой пароль для телефона» (так основной пароль не хранится в чужой программе)";
  // Серверы, порты и логин — в карточке «Данные для подключения» (рядом на компьютере, ниже на телефоне)
  const man = "Серверы, порты и логин — в карточке «Данные для подключения»" + (wide() ? " справа" : " ниже") + ": всё копируется одним нажатием.";
  const rc = ME.wm === "rc", list = (CLI[p] || []).filter((x) => x[0] !== "nc" || ME.nc).map((x) => (x[0] === "nc" && rc ? ["nc", "Веб-почта", "Roundcube в браузере"] : x));
  let c = (PREF.cl && PREF.cl[p]) || "";
  if (!list.some((x) => x[0] === c)) c = (list[0] || [""])[0];
  const S = {
    "android-tb": [["Установите Thunderbird", "Из " + A("https://play.google.com/store/apps/details?id=net.thunderbird.android", "Google Play") + ", а без него — из " + A("https://f-droid.org/packages/net.thunderbird.android/", "F-Droid") + "."],
      ["«Добавить учётную запись»", "Введите адрес и пароль — серверы подставятся сами."], ["Готово", "Письма появятся через минуту. " + man]],
    "android-gmail": [["Откройте Gmail", "Нажмите на фото профиля → «Добавить аккаунт» → «Другой»."], ["Адрес и тип", "Введите <code>" + login + "</code> → «Вручную» → «Личный (IMAP)» → пароль."], ["Серверы", man]],
    "android-fair": [["Установите FairEmail", A("https://play.google.com/store/apps/details?id=eu.faircode.email", "Google Play") + " или " + A("https://f-droid.org/packages/eu.faircode.email/", "F-Droid") + "."],
      ["Мастер настройки", "«Другой провайдер» → имя, адрес и пароль → «Проверить» — серверы найдутся сами."], ["Готово", "«Перейти к входящим». " + man]],
    "iphone-mail": myBox()
      ? [["Установите профиль", "Нажмите кнопку и откройте ссылку в Safari → «Разрешить». Ссылка одноразовая, действует 15 минут." + prof],
        ["Подтвердите в «Настройках»", "«Профиль загружен» → «Установить». Отдельный пароль приложения уже внутри."],
        ["Или вручную", "«Настройки» → «Приложения» → «Почта» → «Учётные записи» → «Новая учётная запись» → «Другое». Сервер — <code>" + host + "</code>, логин — <code>" + login + "</code>."]]
      : [["Откройте «Настройки»", "«Приложения» → «Почта» → «Учётные записи» → «Новая учётная запись» → «Другое»."], ["Укажите сервер", "Входящей и исходящей почты — <code>" + host + "</code>, логин — <code>" + login + "</code>."]],
    // Сторонние программы на iPhone не умеют загружать профиль — только «Почта» настраивается одним нажатием
    "iphone-canary": [["Установите Canary Mail", A("https://apps.apple.com/app/id1155470386", "Из App Store") + ", бесплатно. Самая простая настройка — у встроенной «Почты»: она загружает профиль из этого приложения одним нажатием."],
      ["Добавьте ящик", "При первом запуске (или «Настройки» → «Аккаунты» → «+») выберите <b>IMAP</b> — не Gmail и не iCloud. Введите имя, <code>" + login + "</code> и пароль."],
      ["Если серверы не нашлись", "Включите ручную настройку. " + man + " Пароль — от ящика или " + passHint + "."]],
    "iphone-spark": [["Установите Spark", A("https://apps.apple.com/app/id997102246", "Из App Store") + ", бесплатно."],
      ["Добавьте ящик", "Введите <code>" + login + "</code> на первом экране (или «Настройки» → «Почтовые аккаунты» → «Добавить аккаунт» → «Другой»), затем пароль."],
      ["Если серверы не нашлись", "Нажмите «Дополнительные настройки» / «Настроить вручную». " + man + " Пароль — от ящика или " + passHint + "."]],
    "iphone-gmail": [["Установите Gmail", A("https://apps.apple.com/app/id422689480", "Из App Store") + "."], ["Добавьте аккаунт", "Фото профиля → «Добавить аккаунт» → «Другой (IMAP)» → адрес и пароль."], ["Серверы", man]],
    "iphone-outlook": [["Установите Outlook", A("https://apps.apple.com/app/id951937596", "Из App Store") + "."], ["Добавьте аккаунт", "«Добавить аккаунт» → адрес → «Настроить вручную» → «IMAP»."], ["Серверы", man]],
    "windows-tb": [["Скачайте Thunderbird", A(tb, "С сайта Mozilla") + ", бесплатно."], ["Имя, адрес и пароль", "→ «Продолжить» — серверы найдутся сами."], ["Готово", man]],
    "windows-outlook": [["Откройте Outlook", "«Файл» → «Добавить учётную запись»."], ["Адрес", "Введите адрес → «Дополнительно» → «Настроить учётную запись вручную» → «IMAP»."], ["Серверы", man]],
    "windows-em": [["Скачайте eM Client", A("https://www.emclient.com/", "С сайта разработчика") + " — бесплатен для двух ящиков."],
      ["Добавьте ящик", "«Меню» → «Учётные записи» → «Добавить» → «Почта» → адрес → «Далее» — серверы найдутся сами."], ["Пароль", "Введите пароль ящика → «Готово». " + man]],
    "mac-mail": [["Откройте «Почту»", "«Добавить учётную запись» → «Другая учётная запись «Почты»»."], ["Имя, адрес, пароль", "Если спросит серверы — <code>" + host + "</code>."]]
      .concat(myBox() ? [["Или профилем", "Настроит всё сам, с отдельным паролем." + prof]] : []).concat([["Или Thunderbird", A(tb, "Скачать с сайта Mozilla") + "."]]),
    "mac-tb": [["Скачайте Thunderbird", A(tb, "С сайта Mozilla") + ", бесплатно."], ["Имя, адрес, пароль", "→ «Продолжить» — серверы найдутся сами."], ["Готово", man]],
    "mac-outlook": [["Откройте Outlook", "«Outlook» → «Настройки» → «Учётные записи» → «+» → «Новая учётная запись»."], ["Адрес и тип", "Введите адрес → выберите «IMAP/POP»."], ["Серверы", man]],
    "web-app": [["Пишите прямо здесь", "«Мой ящик» → «Написать» — новое письмо; «Почта» — папки, ответы, пересылка и вложения."],
      ["С компьютера", "Откройте " + A(location.origin + location.pathname, e(location.host + location.pathname)) + " в браузере и войдите адресом и паролем ящика — или через MAX."]],
    "web-nc": ME.nc && rc ? [["Откройте веб-почту", A(e(ME.nc), e(ME.nc.replace("https://", ""))) + "."], ["Войдите", "Логин — <code>" + login + "</code>, пароль — пароль ящика."], ["Фильтры и автоответ", "«Настройки» → «Фильтры» и «Автоответ»."]] : ME.nc ? [["Откройте облако", A(e(ME.nc), e(ME.nc.replace("https://", ""))) + "."], ["Войдите", "Логин — <code>" + login + "</code>, пароль — пароль ящика."], ["Почта", "Приложение «Почта» в верхнем меню."]] : null,
  }[p + "-" + c];
  if (!S) return '<div class="card">' + empty("globe", "Нет инструкции", "Выберите другую платформу.") + "</div>";
  const cur = list.find((x) => x[0] === c) || ["", ""], rec = CLREC[p], dl = CLDL[p + "-" + c];
  // QR для телефона — когда страницу открыли на компьютере, а настраивают телефон
  const qr = myBox() && !isPhone() && (p === "iphone" || p === "android") ? '<button class="sec" id="hqr" title="Открыть на телефоне">' + ic("qr") + "QR для телефона</button>" : "";
  return '<div class="card" id="howc"><h2>' + ic("mail") + " Почтовая программа</h2>" +
    (list.length > 1 ? '<div class="clis">' + list.map((x) => '<button data-cl="' + x[0] + '" class="' + (x[0] === c ? "on" : "") + '">' + clIcon(x[0]) + "<span class=\"t\"><b>" + x[1] + "</b><span>" + (x[0] === rec ? "★ рекомендуем" : x[2]) + "</span></span></button>").join("") + "</div>" : "") +
    '<div class="clhd">' + clIcon(c) + '<div class="t"><b>' + e(cur[1]) + (c === rec ? ' <span class="pill ok">рекомендуем</span>' : "") + '</b><span class="muted">' + e(cur[2]) + "</span></div>" +
    '<div class="clhb">' + (dl ? '<a class="btn sec" href="' + dl + '" target="_blank" rel="noopener">' + ic("down") + "Скачать</a>" : "") + qr + "</div></div>" +
    // Скриншот программы — только если картинка есть (иначе блок скрывается, без пустой плашки)
    '<figure class="shot"><img src="img/' + p + "-" + (c === "nc" && rc ? "rc" : c) + '.webp" alt="' + e(cur[1]) + '" loading="lazy" data-hide></figure>' +
    '<div class="steps">' + S.map((x, i) => '<div class="step"><span class="sn">' + (i + 1) + '</span><div class="sc"><b>' + x[0] + '</b><div class="muted">' + x[1] + "</div></div></div>").join("") + "</div>" +
    (myBox() && !PREVIEW && p !== "web" ? '<div id="conn" class="conn"></div>' : "") + "</div>";
}
// Насколько почта настроена: по входам с устройств и настройкам ящика
async function setupProg() {
  if (!$("#sprog")) return;
  let d, x;
  try {
    [d, x] = await Promise.all([PREVIEW ? call("box", { addr: PREVIEW.a }).then((r) => r.box) : call("my").then((r) => r.box),
      (PREVIEW ? call("box_more", { addr: PREVIEW.a }) : call("my_more")).catch(() => null)]);
  } catch (y) { if ($("#sprog")) $("#sprog").remove(); return; }
  const el = $("#sprog"); if (!el) return;
  const lg = (x && x.logins) || [], has = (re) => lg.some((l) => re.test(l.via || ""));
  const it = [["phone", "Почта на телефоне или компьютере", has(/imap|jmap|pop/) || !!(x && x.apps.length), "dev", "Как?"],
    ["send", "Отправка писем из программы", has(/sub|smtp/), "dev", "Как?"]]
    .concat(ME.nc ? [["globe", ME.wm === "rc" ? "Веб-почта в браузере" : "Веб-почта в облаке", has(/http/), "web", "Как?"]] : [])
    .concat([["key", "Свой пароль для телефона", !!d.napp, "app", "Создать"], ["bell", "Новые письма в MAX", !!d.watch, "watch", "Включить"], ["pen", "Подпись к письмам", !!(d.sig && d.sig.trim()), "sig", "Добавить"]]);
  // Первые шаги — основное (почта работает), последние три — удобства по желанию
  const nm = it.length - 3, mainOk = it.slice(0, nm).every((i) => i[2]), left = it.filter((i) => !i[2]).length;
  const n = it.length - left, all = !left, pc = Math.round((n * 100) / it.length);
  el.innerHTML = '<div class="card sprog"><div class="sph"><div class="spn">' + n + "<span>/" + it.length + "</span></div><div><b>" + (all ? "Всё настроено" : mainOk ? "Основное готово" : "Почта настроена на " + pc + "%") +
    '</b><div class="muted">' + (all ? "Пользуйтесь на всех устройствах" : mainOk ? "Ещё " + left + " " + plural(left, "удобство", "удобства", "удобств") + " по желанию" : "Осталось " + left + " " + plural(left, "шаг", "шага", "шагов")) + '</div></div></div><div class="spbar"><i style="width:0" data-w="' + pc + '%"></i></div>' +
    it.map((i, k) => (k === nm ? '<div class="sph2">по желанию</div>' : "") + '<div class="spi' + (i[2] ? " ok" : "") + '"><span class="spc">' + ic(i[2] ? "check" : i[0]) + '</span><span class="t">' + i[1] + "</span>" + (i[2] ? '<span class="muted">готово</span>' : '<button class="sec" data-sp="' + i[3] + '">' + i[4] + "</button>") + "</div>").join("") + "</div>";
  requestAnimationFrame(() => requestAnimationFrame(() => { const b = el.querySelector(".spbar i"); if (b) b.style.width = b.dataset.w; }));
  const act = {
    dev: () => jump(document.querySelector(".steps")), web: () => { PLAT = "web"; vSetup(); },
    app: () => (PREVIEW ? call("myapp").catch(fail) : addDevice(vSetup)),
    watch: async () => { try { await call("mywatch"); toast("Новые письма будут приходить в MAX"); vSetup(); } catch (y) { fail(y); } },
    sig: () => (PREVIEW ? call("mysig").catch(fail) : sigSheet(d.sig, ME.name, d.a, async (t, l) => { await call("mysig", { text: t, logo: l }); vSetup(); }, { logo: d.sigl, tpl: () => call("mysigtpl").then((r) => r.tpl) })),
  };
  el.querySelectorAll("[data-sp]").forEach((b) => (b.onclick = () => act[b.dataset.sp]()));
}
function vSetup() {
  PLAT = PLAT || devPlat();
  const PLI = { android: "phone", iphone: "phone", windows: "laptop", mac: "laptop", web: "globe" };
  let h = (myBox() ? '<div id="sprog"></div>' : PREVIEW ? "" : '<div class="card nobox"><div class="status"><span class="ic">' + ic("userp") + '</span><div><b>Подставить ваши данные</b><div class="muted">Ящик к вашему MAX не привязан, поэтому ниже вместо логина — «ваш полный адрес». Привяжите свой ящик (адрес и пароль) — и здесь, и в боте будут ваши данные, появится «Мой ящик».</div></div></div><div class="btns"><button id="slink">' + ic("userp") + "Привязать свой ящик</button></div></div>") + '<div class="seg pls">' + PL.map(([k, t]) => '<button class="' + (k === PLAT ? "on" : "") + '" data-p="' + k + '"' + (k === devPlat() ? ' title="Это устройство"' : "") + ">" + ic(PLI[k]) + "<span>" + t + "</span>" + (k === devPlat() ? '<i class="pme" aria-label="это устройство"></i>' : "") + "</button>").join("") + "</div>";
  // Компьютер: инструкция слева, данные для подключения и «Не подключается?» справа
  h += '<div class="sgrid"><div>' + howto(PLAT) + "</div><div>";
  const cp = (k, v, c) => '<div class="cp"' + (c ? ' data-c="' + e(v) + '"' : "") + '><div style="min-width:0"><div class="k">' + k + '</div><div class="v mono">' + e(v) + "</div></div>" + (c ? ic("copy") : "") + "</div>";
  const login = myBox() || "ваш полный адрес";
  // Данные для подключения: входящая и исходящая почта отдельно, всё копируется
  const blk = (icn, t, port, sec, alt) => '<div class="cdb"><div class="cdh">' + ic(icn) + "<b>" + t + "</b></div>" + cp("Сервер", ME.host, true) +
    '<div class="cdp"><span>Порт <b>' + port + "</b></span><span>Защита <b>" + sec + "</b></span></div>" + (alt ? '<div class="muted cdalt">' + alt + "</div>" : "") + "</div>";
  h += '<div class="card" id="cdata"><h2>' + ic("server") + " Данные для подключения</h2>" +
    '<div class="cdg">' + blk("down", "Входящая · IMAP", 993, "SSL/TLS") + blk("send", "Исходящая · SMTP", 465, "SSL/TLS", "Не отправляет? Порт 587 и STARTTLS") + "</div>" +
    cp("Логин — и для входящей, и для исходящей", login, !!myBox()) +
    '<div class="muted cdpw">' + ic("key") + "<span>Пароль — от ящика" + (myBox() ? " или отдельный «Свой пароль для телефона»" : "") + ". Способ входа — «Обычный пароль».</span></div></div>";
  h += troubleHtml() + "</div></div>";
  if (myBox() && !(ME.wm === "nc" && ME.nc)) h += davHtml(cp);
  if (!ME.box && !PREVIEW) h += looksHtml();
  h += pwaHtml();
  if (!INMAX() && !PREVIEW)
    h += '<div class="card"><div class="status"><span class="ic">' + (ME.web ? ic("globe") : MXI()) + '</span><div><b>Вы вошли на сайте</b><div class="muted">' + e(ME.box || ME.name || "") + (ME.web ? " · по паролю ящика" : " · через MAX") + '</div></div></div><div class="btns"><button class="sec" id="wout">' + ic("logout") + "Выйти</button></div></div>";
  if (ME.role === "admin" && !PREVIEW)
    h += '<div class="card"><h2>Как видят пользователи</h2><div class="muted">Откройте панель так, как её видит пользователь ящика: «Мой ящик» и «Настройка». Это только просмотр — кнопки ничего не меняют.</div><div class="btns"><button id="pvs">' + ic("eye") + 'Смотреть как пользователь</button><button class="sec" id="pvr">' + ic("userp") + "Регистрация нового</button></div></div>";
  // Несколько своих адресов — привязать второй ящик и переключаться без выхода
  if (ME.box && !PREVIEW) h += '<div class="card cfgl" id="stlnk"><span class="tic">' + ic("userp") + '</span><div class="t"><b>Несколько ящиков</b><span class="muted">Рабочий и личный адрес на разных доменах — под одним входом, переключение в «Почте»</span></div><button class="sec" id="stlnb">' + ic("plus") + "Добавить ящик</button></div>";
  $("#main").innerHTML = h;
  if ($("#stlnb")) $("#stlnb").onclick = () => linkSheet();
  const M = $("#main");
  M.querySelectorAll("[data-p]").forEach((b) => (b.onclick = () => { PLAT = b.dataset.p; hap("s"); vSetup(); }));
  pwaBind();
  M.querySelectorAll("[data-cl]").forEach((b) => (b.onclick = () => { PREF.cl = Object.assign({}, PREF.cl || {}, { [PLAT]: b.dataset.cl }); savePrefs(); hap("s"); vSetup(); }));
  M.querySelectorAll("[data-c]").forEach((b) => (b.onclick = () => copyText(b.dataset.c)));
  looksBind(M, vSetup);
  if ($("#pf")) $("#pf").onclick = async () => { try { const r = await call("profile"); openLink(r.url); } catch (x) { fail(x); } };
  if ($("#pvs")) $("#pvs").onclick = pickPreview;
  if ($("#pvr")) $("#pvr").onclick = previewReg;
  if ($("#wout")) $("#wout").onclick = webLogout;
  // QR для телефона: «Почта» на iPhone — профилем, остальные — сервер и логин текстом
  if ($("#hqr")) $("#hqr").onclick = () => (PLAT === "iphone" && (((PREF.cl || {}).iphone || "mail") === "mail")
    ? qrShow("profile", "iPhone: профиль почты", "Наведите камеру iPhone → откроется Safari → «Разрешить» → в «Настройках» «Профиль загружен» → «Установить». Внутри — отдельный пароль приложения. Код одноразовый, действует 15 минут.")
    : qrShow("android", "Телефон: данные для входа", "Наведите камеру — появятся сервер и логин. В программе: «Добавить учётную запись» → адрес и пароль. Пароль в код не входит."));
  troubleBind(M);
  connWatch();
  setupProg();
  if ($("#slink")) $("#slink").onclick = () => regLink();
}

const ICO = {
  dash: '<rect x="3" y="3" width="7" height="9" rx="2"/><rect x="14" y="3" width="7" height="5" rx="2"/><rect x="14" y="12" width="7" height="9" rx="2"/><rect x="3" y="16" width="7" height="5" rx="2"/>',
  events: '<path d="M3 12h4l3-8 4 16 3-8h4"/>',
  logins: '<path d="M14 3h5a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2h-5"/><path d="m9 8 4 4-4 4M13 12H3"/>',
  boxes: '<path d="M22 12h-6l-2 3h-4l-2-3H2"/><path d="M5.5 5.1 2 12v6a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-6l-3.5-6.9A2 2 0 0 0 16.7 4H7.3a2 2 0 0 0-1.8 1.1z"/>',
  people: '<circle cx="9" cy="8" r="4"/><path d="M2 21v-1a5 5 0 0 1 5-5h4a5 5 0 0 1 5 5v1"/><path d="M16 3.5a4 4 0 0 1 0 8"/><path d="M22 21v-1a5 5 0 0 0-3.5-4.8"/>',
  my: '<rect x="2.5" y="4.5" width="19" height="15" rx="3"/><path d="m3.5 7 8.5 6.2L20.5 7"/>',
  setup: '<rect x="6" y="2.5" width="12" height="19" rx="3"/><path d="M11 18.5h2"/>',
  prof: '<circle cx="12" cy="8" r="4"/><path d="M4 21v-1a6 6 0 0 1 6-6h4a6 6 0 0 1 6 6v1"/>',
  adm: '<path d="M12 3 4 6v6c0 5 3.5 8 8 9 4.5-1 8-4 8-9V6z"/><path d="m9 12 2 2 4-4"/>',
  mine: '<rect x="2.5" y="4.5" width="19" height="15" rx="3"/><path d="m3.5 7 8.5 6.2L20.5 7"/>',
  mail: '<path d="M22 12h-6l-2 3h-4l-2-3H2"/><path d="M5.5 5.1 2 12v6a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-6l-3.5-6.9A2 2 0 0 0 16.7 4H7.3a2 2 0 0 0-1.8 1.1z"/>',
};
// «Не подключается?»: частые причины по шагам; свой IP можно проверить и разблокировать отсюда
function troubleHtml() {
  const it = [
    ["«connection closed», «не удаётся связаться с сервером»", "Чаще всего адрес заблокирован: после нескольких неверных паролей или когда программа сама подбирала настройки. Если с этого адреса уже входили в ящик, блокировка снимается сама за минуту." +
      (myBox() && !PREVIEW ? '<div class="ipst" id="ipst"></div><div class="btns"><button class="sec" id="ipck">' + ic("shield") + "Проверить мой IP</button></div>" : " Если нет — попросите администратора снять её в «Защите».")],
    ["Неверный пароль", "Проверьте раскладку и Caps Lock. Если программа не принимает пароль ящика — создайте отдельный «Свой пароль для телефона» и введите его."],
    ["Программа не нашла серверы сама", "Выберите ручную настройку, тип — <b>IMAP</b> (не POP и не Exchange), и введите данные из карточки «Данные для подключения»."],
    ["Получает, но не отправляет", "Исходящий сервер: порт 465 и SSL/TLS, логин — тот же полный адрес, «Обычный пароль». Если сеть не пропускает 465 (бывает у мобильных операторов и в офисах) — порт 587 и STARTTLS."],
    ["Не работает только дома или в офисе", "Если почтовый сервер стоит в той же сети, что и телефон, роутер может не пропускать соединение на внешний адрес. Выключите Wi-Fi и попробуйте через мобильный интернет. Администратору — добавить в роутере DNS-запись имени сервера на его локальный адрес."],
  ];
  return '<div class="card trb" id="trb"><h2>' + ic("help") + " Не подключается?</h2>" + it.map((x) => "<details><summary>" + x[0] + '</summary><div class="muted">' + x[1] + "</div></details>").join("") + "</div>";
}
function troubleBind(M) {
  const b = M.querySelector("#ipck"); if (!b) return;
  const show = (r) => {
    const el = M.querySelector("#ipst"); if (!el) return;
    el.innerHTML = r.local ? ic("check") + "<span>Вы в локальной сети сервера (" + e(r.ip) + ") — такие адреса не блокируются.</span>"
      : r.blocked ? ic("ban") + "<span>Адрес <b>" + e(r.ip) + '</b> заблокирован.</span><button id="ipub">' + ic("refresh") + "Снять блокировку</button>"
      : r.ip ? ic("check") + "<span>Адрес <b>" + e(r.ip) + "</b> не заблокирован. Если программа на другом устройстве или в другой сети — проверьте с него.</span>" : "<span>Не удалось определить адрес.</span>";
    el.className = "ipst on " + (r.blocked ? "bad" : "ok");
    const u = el.querySelector("#ipub");
    if (u) u.onclick = async () => { u.disabled = true; try { const x = await call("myconn", { op: "unblock" }); toast(x.message || "Готово"); show(x); } catch (y) { u.disabled = false; fail(y); } };
  };
  b.onclick = async () => { b.disabled = true; try { show(await call("myconn", { op: "ip" })); } catch (y) { fail(y); } b.disabled = false; };
}
// «Ждём подключения»: раз в 8 секунд смотрим входы ящика за 20 минут — как только программа вошла, зелёная отметка
function connWatch() {
  const el = $("#conn"); if (!el) return;
  const t0 = Date.now(), via = (v) => (/imap|pop/.test(v) ? "in" : /sub|smtp/.test(v) ? "out" : "");
  const priv = (ip) => /^(10\.|127\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|::1|f[cd])/i.test(ip || "");
  const draw = (L) => {
    const got = L.filter((l) => via(l.via) && !priv(l.ip)), inn = got.find((l) => via(l.via) === "in"), out = got.find((l) => via(l.via) === "out");
    const tm = (l) => new Date(l.ts).toLocaleTimeString("ru-RU", { hour: "2-digit", minute: "2-digit" });
    el.className = "conn" + (inn || out ? " ok" : "");
    el.innerHTML = inn || out
      ? '<span class="cnd"></span><div><b>Программа подключилась</b><div class="muted">' + [inn ? "входящая почта — " + tm(inn) : "", out ? "отправка — " + tm(out) : "отправка отметится при первом отправленном письме"].filter(Boolean).join(" · ") + "</div></div>"
      : '<span class="cnd"></span><div><b>Ждём подключения программы…</b><div class="muted">Как только она войдёт в ящик, здесь появится зелёная отметка.</div></div>';
    return !!(inn && out);
  };
  draw([]);
  const tick = async () => {
    if (!el.isConnected || Date.now() - t0 > 15 * 60e3) return;
    let r = null; try { r = await call("myconn", { op: "poll" }); } catch (y) { /* сеть: попробуем позже */ }
    if (r && draw(r.logins || [])) return;
    setTimeout(tick, 8000);
  };
  tick();
}
// Календарь и контакты почтового сервера (CalDAV/CardDAV): адреса и как подключить
function davHtml(cp) {
  const b = myBox(), base = "https://" + ME.host;
  const how = {
    iphone: "Профиль из «Почтовой программы» выше подключает и календарь, и контакты. Вручную: «Настройки» → «Приложения» → «Календарь» → «Учётные записи» → «Другое» → «CalDAV», сервер — <code>" + e(ME.host) + "</code>.",
    mac: "Профиль подключает всё сразу. Вручную: «Системные настройки» → «Интернет-аккаунты» → «Добавить другую» → «CalDAV» / «CardDAV», сервер — <code>" + e(ME.host) + "</code>.",
    android: 'Установите <a href="https://play.google.com/store/apps/details?id=at.bitfire.davdroid" target="_blank" rel="noopener">DAVx⁵</a> (или из <a href="https://f-droid.org/packages/at.bitfire.davdroid/" target="_blank" rel="noopener">F-Droid</a>) → «Вход с URL и именем пользователя» → адрес <code>' + e(base) + "</code>, логин и пароль ящика. Календарь и контакты появятся в обычных приложениях.",
    windows: "Thunderbird: «Календарь» → «Новый календарь» → «В сети» → адрес и пароль — календари найдутся сами. Контакты: «Адресная книга» → «Новая» → «CardDAV».",
  }[PLAT] || "Подходит любая программа с CalDAV и CardDAV: Thunderbird, DAVx⁵, встроенные календари iPhone и Mac.";
  return '<div class="card" id="davc"><h2>' + ic("clock") + " Календарь и контакты</h2>" +
    '<div class="muted" style="margin-bottom:8px">Почтовый сервер хранит и календари с контактами — одни и те же на телефоне и компьютере.</div>' +
    cp("Календари (CalDAV)", base + "/dav/cal/" + b + "/", true) + cp("Контакты (CardDAV)", base + "/dav/card/" + b + "/", true) +
    '<div class="muted" style="margin-top:8px">' + how + " Логин — ваш адрес, пароль — от ящика (или отдельный пароль устройства из «Мой профиль»).</div></div>";
}
