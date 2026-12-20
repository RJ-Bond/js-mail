// ---------- Настройка почты
const PL = [["android", "Android"], ["iphone", "iPhone"], ["windows", "Windows"], ["mac", "Mac"], ["web", "Браузер"]];
// Почтовые программы для каждой платформы: [ключ, название, пояснение]
const CLI = {
  android: [["tb", "Thunderbird", "бесплатно, без рекламы"], ["gmail", "Gmail", "уже есть на телефоне"], ["fair", "FairEmail", "простая и приватная"]],
  iphone: [["mail", "Почта", "встроенная"], ["gmail", "Gmail", "из App Store"], ["outlook", "Outlook", "из App Store"]],
  windows: [["tb", "Thunderbird", "бесплатно"], ["outlook", "Outlook", "Microsoft 365"], ["em", "eM Client", "бесплатно"]],
  mac: [["mail", "Почта", "встроенная"], ["tb", "Thunderbird", "бесплатно"], ["outlook", "Outlook", "из App Store"]],
  web: [["app", "Здесь", "в этом приложении"], ["nc", "Облако", "веб-почта Nextcloud"]],
};
function howto(p) {
  const host = e(ME.host), login = e(myBox() || "ваш полный адрес"), tb = "https://www.thunderbird.net/ru/";
  const A = (u, t) => '<a href="' + u + '" target="_blank" rel="noopener">' + t + "</a>";
  const prof = myBox() ? '<button id="pf" class="wide">' + ic("phone") + "Установить профиль</button>" : "";
  const man = "Если попросит серверы: входящий (IMAP) — <code>" + host + "</code>, порт 993, SSL; исходящий (SMTP) — <code>" + host + "</code>, порт 465, SSL. Логин — <code>" + login + "</code>.";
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
  const cur = list.find((x) => x[0] === c) || ["", ""];
  return '<div class="card"><h2>Почтовая программа</h2>' +
    (list.length > 1 ? '<div class="clis">' + list.map((x) => '<button data-cl="' + x[0] + '" class="' + (x[0] === c ? "on" : "") + '"><b>' + x[1] + "</b><span>" + x[2] + "</span></button>").join("") + "</div>" : "") +
    '<figure class="shot"><img src="img/' + p + "-" + (c === "nc" && rc ? "rc" : c) + '.webp" alt="' + e(cur[1]) + '" loading="lazy" onerror="this.parentNode.classList.add(\'none\')"><div class="ph">' + ic(p === "android" || p === "iphone" ? "phone" : p === "web" ? "globe" : "laptop") + "<b>" + e(cur[1]) + "</b><span>" + e(cur[2]) + "</span></div></figure>" +
    '<div class="steps">' + S.map((x, i) => '<div class="step"><span class="sn">' + (i + 1) + '</span><div class="sc"><b>' + x[0] + '</b><div class="muted">' + x[1] + "</div></div></div>").join("") + "</div></div>";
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
  PLAT = PLAT || (/iPhone|iPad/.test(navigator.userAgent) ? "iphone" : /Android/.test(navigator.userAgent) ? "android" : /Mac/.test(navigator.userAgent) ? "mac" : "windows");
  const PLI = { android: "phone", iphone: "phone", windows: "laptop", mac: "laptop", web: "globe" };
  let h = (myBox() ? '<div id="sprog"></div>' : PREVIEW ? "" : '<div class="card nobox"><div class="status"><span class="ic">' + ic("userp") + '</span><div><b>Подставить ваши данные</b><div class="muted">Ящик к вашему MAX не привязан, поэтому ниже вместо логина — «ваш полный адрес». Привяжите свой ящик (адрес и пароль) — и здесь, и в боте будут ваши данные, появится «Мой ящик».</div></div></div><div class="btns"><button id="slink">' + ic("userp") + "Привязать свой ящик</button></div></div>") + '<div class="seg">' + PL.map(([k, t]) => '<button class="' + (k === PLAT ? "on" : "") + '" data-p="' + k + '">' + ic(PLI[k]) + t + "</button>").join("") + "</div>";
  h += howto(PLAT);
  const cp = (k, v, c) => '<div class="cp"' + (c ? ' data-c="' + e(v) + '"' : "") + '><div style="min-width:0"><div class="k">' + k + '</div><div class="v mono">' + e(v) + "</div></div>" + (c ? ic("copy") : "") + "</div>";
  if (myBox()) {
    const phone = /iPhone|iPad|Android/.test(navigator.userAgent);
    h += '<div class="card"><h2>' + ic("qr") + " Телефон по QR-коду</h2>" +
      '<div class="muted">' + (phone ? "Откройте эту вкладку на компьютере и наведите камеру телефона на QR-код — не придётся ничего вводить." : "Наведите камеру телефона на QR-код — не придётся ничего вводить.") + "</div>" +
      '<div class="btns"><button id="qi">' + ic("phone") + 'Для iPhone</button><button class="sec" id="qa">' + ic("phone") + "Для Android</button></div></div>";
  }
  h += '<div class="card"><h2>Данные для программы</h2>' + cp("Сервер — входящая и исходящая почта", ME.host, true) + cp("Логин", myBox() || "ваш полный адрес", !!myBox()) +
    '<div class="ports"><div><b>IMAP</b><span>993 · SSL/TLS</span></div><div><b>SMTP</b><span>465 · SSL/TLS</span></div><div><b>или SMTP</b><span>587 · STARTTLS</span></div></div></div>';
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
  if ($("#qi")) $("#qi").onclick = () => qrShow("profile", "iPhone: профиль почты", "Наведите камеру iPhone → откроется Safari → «Разрешить» → в «Настройках» «Профиль загружен» → «Установить». Внутри — отдельный пароль приложения. Код одноразовый, действует 15 минут.");
  setupProg();
  if ($("#slink")) $("#slink").onclick = () => regLink();
  if ($("#qa")) $("#qa").onclick = () => qrShow("android", "Android: данные для входа", "Наведите камеру — появятся сервер и логин. В Thunderbird или «Почте»: «Добавить учётную запись» → адрес и пароль. Пароль в код не входит.");
}

const ICO = {
  dash: '<rect x="3" y="3" width="7" height="9" rx="2"/><rect x="14" y="3" width="7" height="5" rx="2"/><rect x="14" y="12" width="7" height="9" rx="2"/><rect x="3" y="16" width="7" height="5" rx="2"/>',
  events: '<path d="M3 12h4l3-8 4 16 3-8h4"/>',
  boxes: '<path d="M22 12h-6l-2 3h-4l-2-3H2"/><path d="M5.5 5.1 2 12v6a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-6l-3.5-6.9A2 2 0 0 0 16.7 4H7.3a2 2 0 0 0-1.8 1.1z"/>',
  people: '<circle cx="9" cy="8" r="4"/><path d="M2 21v-1a5 5 0 0 1 5-5h4a5 5 0 0 1 5 5v1"/><path d="M16 3.5a4 4 0 0 1 0 8"/><path d="M22 21v-1a5 5 0 0 0-3.5-4.8"/>',
  my: '<rect x="2.5" y="4.5" width="19" height="15" rx="3"/><path d="m3.5 7 8.5 6.2L20.5 7"/>',
  setup: '<rect x="6" y="2.5" width="12" height="19" rx="3"/><path d="M11 18.5h2"/>',
  prof: '<circle cx="12" cy="8" r="4"/><path d="M4 21v-1a6 6 0 0 1 6-6h4a6 6 0 0 1 6 6v1"/>',
  adm: '<path d="M12 3 4 6v6c0 5 3.5 8 8 9 4.5-1 8-4 8-9V6z"/><path d="m9 12 2 2 4-4"/>',
  mine: '<rect x="2.5" y="4.5" width="19" height="15" rx="3"/><path d="m3.5 7 8.5 6.2L20.5 7"/>',
  mail: '<path d="M22 12h-6l-2 3h-4l-2-3H2"/><path d="M5.5 5.1 2 12v6a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-6l-3.5-6.9A2 2 0 0 0 16.7 4H7.3a2 2 0 0 0-1.8 1.1z"/>',
};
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
