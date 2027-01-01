// ---------- Настройка почты
// Устройства плитками: [ключ, название, пояснение, рисунок]
const PL = [["iphone", "iPhone", "и iPad", "phone"], ["android", "Android", "телефон или планшет", "phone"], ["windows", "Windows", "компьютер", "laptop"], ["mac", "Mac", "компьютер", "laptop"], ["web", "Браузер", "без установки", "web"]];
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
  outlook: ["O", "#0f6cbd"], em: ["eM", "#5b3fb8"], app: ["", "#4f46e5", "phone"], nc: ["", "#006aa3", "globe"], rc: ["", "#0b6e99", "globe"] };
// Настоящие значки программ (Simple Icons, CC0): белым на цвете программы. У остальных — буква
const CLSVG = {
  tb: "M9.948 4.444h-.005c-1.92.788-2.126 2.55-1.817 3.499v.02C9.236 7.18 10.658 6.76 12 6.76c3.26 0 5.902 2.156 5.902 4.815 0 2.66-2.643 4.816-5.902 4.816l-.083-.002c-.155-.006-.354-.013-.435.118-.096.156.116.397.238.536 1.274 1.441 3.123 1.622 3.608 1.67l.076.008c-4.281.414-9.304-2.32-9.306-7.076 0-1.12.414-2.073 1.075-2.83l-.005-.002h-.003C7.31 6.38 6.376 3.47 4.629 2.898c-.124-.04-.246.054-.262.183-.23 1.924-.727 2.59-1.264 3.31-.805 1.08-1.39 2.328-1.365 3.698a10.99 10.99 0 0 1-.705-1.91c-.024-.09-.17-.365-.333-.272-.13.072-.227.274-.296.485A12.137 12.137 0 0 0 0 11.489c0 6.536 5.475 12 12 12 6.627 0 12-5.372 12-12 0-2.526-.781-4.87-2.115-6.805l.167-.002c.518 0 1.024.045 1.51.129-.734-.816-1.724-1.475-2.877-1.904a8.54 8.54 0 0 1 2.494-.495c-1.426-1.166-3.508-1.9-5.827-1.9-3.355 0-6.648 1.29-7.404 3.93zm.682 9.166c-.87-.905-3.473-3.91-3.473-3.91l.202.01 4.075 3.042c.305.223.74.22 1.043-.004l3.996-3.034.212-.018s-2.518 2.935-3.483 3.9c-.964.968-1.703.919-2.572.014zm2.774-10.083s.055.625-.576.824c-.722.227-1.042-.38-1.042-.38s.09-.417.676-.61c.626-.206.942.166.942.166z",
  gmail: "M24 5.457v13.909c0 .904-.732 1.636-1.636 1.636h-3.819V11.73L12 16.64l-6.545-4.91v9.273H1.636A1.636 1.636 0 0 1 0 19.366V5.457c0-2.023 2.309-3.178 3.927-1.964L5.455 4.64 12 9.548l6.545-4.91 1.528-1.145C21.69 2.28 24 3.434 24 5.457z",
  outlook: "M7.88 12.04q0 .45-.11.87-.1.41-.33.74-.22.33-.58.52-.37.2-.87.2t-.85-.2q-.35-.21-.57-.55-.22-.33-.33-.75-.1-.42-.1-.86t.1-.87q.1-.43.34-.76.22-.34.59-.54.36-.2.87-.2t.86.2q.35.21.57.55.22.34.31.77.1.43.1.88zM24 12v9.38q0 .46-.33.8-.33.32-.8.32H7.13q-.46 0-.8-.33-.32-.33-.32-.8V18H1q-.41 0-.7-.3-.3-.29-.3-.7V7q0-.41.3-.7Q.58 6 1 6h6.5V2.55q0-.44.3-.75.3-.3.75-.3h12.9q.44 0 .75.3.3.3.3.75V10.85l1.24.72h.01q.1.07.18.18.07.12.07.25zm-6-8.25v3h3v-3zm0 4.5v3h3v-3zm0 4.5v1.83l3.05-1.83zm-5.25-9v3h3.75v-3zm0 4.5v3h3.75v-3zm0 4.5v2.03l2.41 1.5 1.34-.8v-2.73zM9 3.75V6h2l.13.01.12.04v-2.3zM5.98 15.98q.9 0 1.6-.3.7-.32 1.19-.86.48-.55.73-1.28.25-.74.25-1.61 0-.83-.25-1.55-.24-.71-.71-1.24t-1.15-.83q-.68-.3-1.55-.3-.92 0-1.64.3-.71.3-1.2.85-.5.54-.75 1.3-.25.74-.25 1.63 0 .85.26 1.56.26.72.74 1.23.48.52 1.17.81.69.3 1.56.3zM7.5 21h12.39L12 16.08V17q0 .41-.3.7-.29.3-.7.3H7.5zm15-.13v-7.24l-5.9 3.54Z",
  nc: "M12.018 6.537c-2.5 0-4.6 1.712-5.241 4.015-.56-1.232-1.793-2.105-3.225-2.105A3.569 3.569 0 0 0 0 12a3.569 3.569 0 0 0 3.552 3.553c1.432 0 2.664-.874 3.224-2.106.641 2.304 2.742 4.016 5.242 4.016 2.487 0 4.576-1.693 5.231-3.977.569 1.21 1.783 2.067 3.198 2.067A3.568 3.568 0 0 0 24 12a3.569 3.569 0 0 0-3.553-3.553c-1.416 0-2.63.858-3.199 2.067-.654-2.284-2.743-3.978-5.23-3.977zm0 2.085c1.878 0 3.378 1.5 3.378 3.378 0 1.878-1.5 3.378-3.378 3.378A3.362 3.362 0 0 1 8.641 12c0-1.878 1.5-3.378 3.377-3.378zm-8.466 1.91c.822 0 1.467.645 1.467 1.468s-.644 1.467-1.467 1.468A1.452 1.452 0 0 1 2.085 12c0-.823.644-1.467 1.467-1.467zm16.895 0c.823 0 1.468.645 1.468 1.468s-.645 1.468-1.468 1.468A1.452 1.452 0 0 1 18.98 12c0-.823.644-1.467 1.467-1.467z",
  rc: "M12.002.072a8.302 8.302 0 0 0-8.266 7.512L.498 9.454l4.682 2.704A7.8 7.8 0 0 1 12.002.572a7.802 7.802 0 0 1 6.824 11.582l4.676-2.7-3.236-1.87A8.302 8.302 0 0 0 12.002.072zM0 9.742v7.399l11.75 6.787v-7.399L0 9.742zm24 0l-5.777 3.338-5.248 3.031h-.002l-.108.063-.615.355v7.399L24 17.14V9.744z",
};
const CLREC = { android: "tb", iphone: "mail", windows: "tb", mac: "mail" };
// Где скачать: магазин или сайт программы (встроенным программам ссылка не нужна)
const CLDL = { "android-tb": "https://play.google.com/store/apps/details?id=net.thunderbird.android", "android-fair": "https://play.google.com/store/apps/details?id=eu.faircode.email",
  "android-gmail": "https://play.google.com/store/apps/details?id=com.google.android.gm", "iphone-canary": "https://apps.apple.com/app/id1155470386", "iphone-spark": "https://apps.apple.com/app/id997102246",
  "iphone-gmail": "https://apps.apple.com/app/id422689480", "iphone-outlook": "https://apps.apple.com/app/id951937596", "windows-tb": "https://www.thunderbird.net/ru/",
  "windows-em": "https://www.emclient.com/", "mac-tb": "https://www.thunderbird.net/ru/" };
const clIcon = (k) => { const x = CLC[k] || ["?", "var(--mute)"]; return '<i class="clic" style="--c:' + x[1] + '">' + (CLSVG[k] ? '<svg class="ico br" viewBox="0 0 24 24" aria-hidden="true"><path d="' + CLSVG[k] + '"/></svg>' : x[2] ? ic(x[2]) : e(x[0])) + "</i>"; };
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
  // «Скачать» — в первом шаге: ссылка на ту же страницу в его тексте становится обычным текстом
  if (dl) S[0] = [S[0][0], S[0][1].replace('<a href="' + dl + '" target="_blank" rel="noopener">', "").replace("</a>", "") + '<div class="stdl"><a class="btn sec" href="' + dl + '" target="_blank" rel="noopener">' + ic("down") + "Скачать</a></div>"];
  const cic = (k) => clIcon(k === "nc" && rc ? "rc" : k);
  // QR для телефона — когда страницу открыли на компьютере, а настраивают телефон
  const qr = myBox() && !isPhone() && (p === "iphone" || p === "android") ? '<button class="sec" id="hqr" title="Открыть на телефоне">' + ic("qr") + "QR для телефона</button>" : "";
  return '<div class="card" id="howc"><h2 class="howh"><span>' + ic("mail") + " Почтовая программа</span>" + qr + "</h2>" +
    (list.length > 1 ? '<div class="clis">' + list.map((x) => '<button data-cl="' + x[0] + '" class="' + (x[0] === c ? "on" : "") + '" aria-pressed="' + (x[0] === c) + '">' + cic(x[0]) + "<span class=\"t\"><b>" + x[1] + "</b><span>" + (x[0] === rec ? "★ рекомендуем" : x[2]) + "</span></span></button>").join("") + "</div>" : "") +
    // Скриншот программы — только если картинка есть (иначе блок скрывается, без пустой плашки)
    '<figure class="shot"><img src="img/' + p + "-" + (c === "nc" && rc ? "rc" : c) + '.webp" alt="' + e(cur[1]) + '" loading="lazy" data-hide></figure>' +
    '<div class="steps">' + S.map((x, i) => '<div class="step"><span class="sn">' + (i + 1) + '</span><div class="sc"><b>' + x[0] + '</b><div class="muted">' + x[1] + "</div></div></div>").join("") + "</div>" +
    (myBox() && !PREVIEW && p !== "web" ? '<div id="conn" class="conn"></div>' : "") + "</div>";
}
// Обложка: кольцо готовности, что осталось и одна главная кнопка. Пока ответа нет — общий текст
function setupCover() {
  return '<div class="card cnc" id="cnc"><div class="cncr" id="cncr" aria-hidden="true"><svg viewBox="0 0 100 100"><circle cx="50" cy="50" r="43"/><circle class="on" cx="50" cy="50" r="43" stroke-dasharray="0 271" transform="rotate(-90 50 50)"/></svg><b>' + ic("phone") + '</b></div><div class="t"><b id="stct">Почта на ваших устройствах</b><p id="stcs">Выберите телефон или компьютер — покажем настройку по шагам</p><button type="button" id="stcb">' + ic("plus") + "<span>Подключить устройство</span></button></div>" + START_ART + "</div>";
}
// Телефон и ноутбук с письмами — белым по цвету темы
const START_ART = '<svg class="cnca" viewBox="0 0 300 170" aria-hidden="true"><g fill="none" stroke="#fff" stroke-width="3" stroke-linejoin="round" stroke-linecap="round"><path d="M22 60c28-34 66-44 100-34M214 22c26 2 46 14 58 34" stroke-dasharray="2 9" opacity=".55"/><rect x="62" y="42" width="150" height="94" rx="10" fill="#fff" fill-opacity=".16"/><path d="M42 146h176" stroke-width="7"/><path d="M80 64h54M80 80h40M80 96h48M80 112h34" opacity=".6"/><rect x="150" y="60" width="46" height="34" rx="6" fill="#fff" fill-opacity=".22"/><path d="m152 63 21 16 21-16"/></g><g fill="none" stroke="#fff" stroke-width="3" stroke-linejoin="round" stroke-linecap="round"><rect x="204" y="62" width="54" height="98" rx="12" fill="var(--acc)"/><rect x="204" y="62" width="54" height="98" rx="12" fill="#fff" fill-opacity=".24"/><path d="M225 151h12"/><rect x="215" y="80" width="32" height="24" rx="5" fill="#fff" fill-opacity=".3"/><path d="m217 83 14 11 14-11M216 116h30M216 127h20" /></g><g class="cncf"><circle cx="258" cy="60" r="13" fill="#16a34a" stroke="#fff" stroke-width="3"/><path d="m252 60 4 4 8-8" fill="none" stroke="#fff" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/></g></svg>';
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
  // [значок, шаг, готово?, действие, кнопка в списке, главная кнопка обложки]
  const it = [["phone", "Почта на телефоне или компьютере", has(/imap|jmap|pop/) || !!(x && x.apps.length), "dev", "Как?", "Подключить устройство"],
    ["send", "Отправка писем из программы", has(/sub|smtp/), "dev", "Как?", "Настроить отправку"]]
    .concat(ME.nc ? [["globe", ME.wm === "rc" ? "Веб-почта в браузере" : "Веб-почта в облаке", has(/http/), "web", "Как?", "Открыть веб-почту"]] : [])
    .concat([["key", "Свой пароль для телефона", !!d.napp, "app", "Создать", "Создать пароль для телефона"], ["bell", "Новые письма в MAX", !!d.watch, "watch", "Включить", "Включить уведомления в MAX"], ["pen", "Подпись к письмам", !!(d.sig && d.sig.trim()), "sig", "Добавить", "Добавить подпись"]]);
  // Первые шаги — основное (почта работает), последние три — удобства по желанию: в «Осталось» их не считаем
  const nm = it.length - 3, main = it.slice(0, nm).filter((i) => !i[2]).length, extra = it.slice(nm).filter((i) => !i[2]).length, n = it.length - main - extra;
  if (!STOPEN && it[0][2] && !PREVIEW) setupFold(true);
  // Сначала то, что осталось; готовое — одной строкой, раскрывается
  const sp1 = (i) => '<div class="spi' + (i[2] ? " ok" : "") + '"><span class="spc">' + ic(i[2] ? "check" : i[0]) + '</span><span class="t">' + i[1] + "</span>" + (i[2] ? "" : '<button class="sec" data-sp="' + i[3] + '">' + i[4] + "</button>") + "</div>";
  const todo = it.slice(0, nm).filter((i) => !i[2]), opt = it.slice(nm).filter((i) => !i[2]), ok = it.filter((i) => i[2]);
  el.innerHTML = '<div class="card sprog showok"><h2>' + ic("check") + (todo.length || opt.length ? " Что осталось" : " Всё настроено") + "</h2>" + todo.map(sp1).join("") + (opt.length ? '<div class="sph2">по желанию</div>' + opt.map(sp1).join("") : "") +
    (ok.length ? '<details class="spok"><summary>' + ic("check") + "<span>Готово: " + ok.length + "</span>" + ic("chev", "chev") + "</summary>" + ok.map(sp1).join("") + "</details>" : "") + "</div>";
  const act = {
    dev: () => { STOPEN = true; setupFold(false); jump($("#howc")); }, web: () => { PLAT = "web"; STOPEN = true; vSetup(); jump($("#howc")); },
    app: () => (PREVIEW ? call("myapp").catch(fail) : addDevice(vSetup)),
    watch: async () => { try { await call("mywatch"); toast("Новые письма будут приходить в MAX"); vSetup(); } catch (y) { fail(y); } },
    sig: () => (PREVIEW ? call("mysig").catch(fail) : sigSheet(d.sig, ME.name, d.a, async (t, l) => { await call("mysig", { text: t, logo: l }); vSetup(); }, { logo: d.sigl, tpl: () => call("mysigtpl").then((r) => r.tpl) })),
  };
  el.querySelectorAll("[data-sp]").forEach((b) => (b.onclick = () => act[b.dataset.sp]()));
  // Обложка: главная кнопка — ближайший невыполненный шаг
  const nx = it.find((i) => !i[2]), ex = extra ? extra + " " + plural(extra, "удобство", "удобства", "удобств") + " по желанию" : "";
  $("#cncr b").innerHTML = n + "<small>/" + it.length + "</small>";
  $("#stct").textContent = !nx ? "Всё настроено" : main ? (n ? "Почта почти настроена" : "Подключите почту") : "Почта подключена";
  $("#stcs").textContent = !nx ? "Почта работает на ваших устройствах" : main ? "Осталось " + main + " " + plural(main, "шаг", "шага", "шагов") + (ex ? " и " + ex : "") : "Всё основное работает. Ещё " + ex;
  $("#stcb").innerHTML = ic(nx ? nx[0] : "plus") + "<span>" + (nx ? nx[5] : "Подключить ещё устройство") + "</span>";
  $("#stcb").onclick = () => { hap("s"); if (nx) act[nx[3]](); else jump($("#cnp")); };
  requestAnimationFrame(() => requestAnimationFrame(() => { const c = $("#cncr .on"); if (c) c.setAttribute("stroke-dasharray", ((n / it.length) * 270.2).toFixed(1) + " 271"); }));
}
// Устройство уже подключено — шаги и данные свёрнуты; открывают их плиткой устройства
let STOPEN = false;
function setupFold(on) {
  const M = $("#main"); if (!M.querySelector(".pls")) return;
  M.classList.toggle("stf", on);
  M.querySelectorAll(".pls [data-p]").forEach((b) => { const y = !on && b.dataset.p === PLAT; b.classList.toggle("on", y); b.setAttribute("aria-pressed", String(y)); });
}
// QR «Открыть на телефоне»: обычная ссылка на эту страницу — без паролей, войти всё равно нужно
let STQR = null;
async function setupQr() {
  const B = $("#stqr"); if (!B) return;
  try { STQR = STQR || await call0("myqr", { kind: "site" }); } catch (x) { return B.remove(); }
  const s = String(STQR.svg || ""), i = s.indexOf("<svg"), q = B.querySelector(".qr"); if (i < 0) return B.remove();
  if (q) q.innerHTML = s.slice(i);
}
function vSetup() {
  PLAT = PLAT || devPlat();
  const own = devPlat(), qr = myBox() && !PREVIEW && wide() && !isPhone();
  let h = setupCover() + (myBox() || PREVIEW ? "" : '<div class="card nobox"><div class="status"><span class="ic">' + ic("userp") + '</span><div><b>Подставить ваши данные</b><div class="muted">Ящик к вашему MAX не привязан, поэтому ниже вместо логина — «ваш полный адрес». Привяжите свой ящик (адрес и пароль) — и здесь, и в боте будут ваши данные, появится «Мой ящик».</div></div></div><div class="btns"><button id="slink">' + ic("userp") + "Привязать свой ящик</button></div></div>") +
    '<div class="card cnp" id="cnp"><div class="cnpl"><h2>' + ic("plus") + ' Что подключаем?</h2><div class="pls">' + PL.map((x) => '<button type="button" class="' + (x[0] === PLAT ? "on" : "") + '" data-p="' + x[0] + '" aria-pressed="' + (x[0] === PLAT) + '">' + devArt(x[3]) + "<b>" + x[1] + "</b><small>" + (x[0] === own ? "это устройство" : x[2]) + "</small></button>").join("") + "</div></div>" +
    (qr ? '<div class="cnq" id="stqr"><div class="qr"><div class="sk"></div></div><div><b>Настроить на телефоне</b><p class="muted">Наведите камеру — эта страница откроется на телефоне. Войдите там своим адресом и паролем.</p></div></div>' : "") + "</div>";
  // Компьютер: инструкция слева, данные для подключения и «Не подключается?» справа
  h += '<div class="sgrid"><div>' + howto(PLAT) + "</div><div>";
  const cp = (k, v, c) => '<div class="cp"' + (c ? ' data-c="' + e(v) + '"' : "") + '><div style="min-width:0"><div class="k">' + k + '</div><div class="v mono">' + e(v) + "</div></div>" + (c ? ic("copy") : "") + "</div>";
  const login = myBox() || "ваш полный адрес";
  // Данные для подключения: входящая и исходящая почта отдельно, всё копируется
  const row = (k, a, b) => '<tr><th scope="row">' + k + "</th><td>" + a + "</td><td>" + b + "</td></tr>";
  h += '<div class="card" id="cdata"><h2 class="howh"><span>' + ic("server") + ' Данные для подключения</span><button type="button" class="sec" id="cdall" title="Скопировать всё" aria-label="Скопировать всё">' + ic("copy") + "<span>Скопировать всё</span></button></h2>" +
    '<div class="cdl">' + cp("Сервер — для входящей и исходящей", ME.host, true) + cp("Логин", login, !!myBox()) + "</div>" +
    '<table class="cdt"><thead><tr><td></td><th scope="col">Входящая<small>IMAP</small></th><th scope="col">Исходящая<small>SMTP</small></th></tr></thead><tbody>' + row("Порт", "993", "465") + row("Защита", "SSL/TLS", "SSL/TLS") + "</tbody></table>" +
    '<div class="muted cdalt">Не отправляет? Порт 587 и STARTTLS</div>' +
    '<div class="muted cdalt">Не отправляет через VPN? Порт 2465 и SSL/TLS</div>' +
    '<div class="muted cdpw">' + ic("key") + "<span>Пароль — от ящика" + (myBox() ? " или отдельный «Свой пароль для телефона»" : "") + ". Способ входа — «Обычный пароль».</span></div></div>";
  h += troubleHtml() + "</div></div>";
  // Ниже — тоже две колонки: что настроено и приложение слева, календарь и контакты справа
  const dav = myBox() && !(ME.wm === "nc" && ME.nc) ? davHtml(cp) : "", L = myBox() ? '<div id="sprog"></div>' : "";
  h += '<div class="sgrid2"><div>' + L + (dav ? pwaHtml() : "") + "</div><div>" + (dav || pwaHtml()) + "</div></div>";
  if (!ME.box && !PREVIEW) h += looksHtml();
  // Выход — в «Профиле»; здесь он только для вошедших без ящика (у них «Профиля» нет)
  if (!INMAX() && !PREVIEW && !ME.box)
    h += '<div class="card"><div class="status"><span class="ic">' + (ME.web ? ic("globe") : MXI()) + '</span><div><b>Вы вошли на сайте</b><div class="muted">' + e(ME.name || "") + (ME.web ? " · по паролю ящика" : " · через MAX") + '</div></div></div><div class="btns"><button class="sec" id="wout">' + ic("logout") + "Выйти</button></div></div>";
  $("#main").innerHTML = h;
  const M = $("#main"); setupFold(M.classList.contains("stf") && !STOPEN);
  // Плитка ведёт к шагам: если они были свёрнуты — открываем и прокручиваем к ним
  M.querySelectorAll("[data-p]").forEach((b) => (b.onclick = () => { const f = M.classList.contains("stf") || !wide(); PLAT = b.dataset.p; STOPEN = true; hap("s"); vSetup(); if (f) jump($("#howc")); }));
  $("#stcb").onclick = () => { hap("s"); jump($("#cnp")); };
  pwaBind();
  M.querySelectorAll("[data-cl]").forEach((b) => (b.onclick = () => { PREF.cl = Object.assign({}, PREF.cl || {}, { [PLAT]: b.dataset.cl }); savePrefs(); hap("s"); vSetup(); }));
  M.querySelectorAll("[data-c]").forEach((b) => (b.onclick = () => copyText(b.dataset.c)));
  $("#cdall").onclick = () => { hap("s"); copyText([["Сервер", ME.host], ["Логин", login], ["Входящая (IMAP)", "993, SSL/TLS"], ["Исходящая (SMTP)", "465, SSL/TLS"], ["Способ входа", "Обычный пароль"]].map((x) => (LANG === "en" ? enTr(x[0]) + ": " + enTr(x[1]) : x.join(": "))).join("\n")); };
  looksBind(M, vSetup);
  if ($("#pf")) $("#pf").onclick = async () => { try { const r = await call("profile"); openLink(r.url); } catch (x) { fail(x); } };
  if ($("#wout")) $("#wout").onclick = webLogout;
  // QR для телефона: «Почта» на iPhone — профилем, остальные — сервер и логин текстом
  if ($("#hqr")) $("#hqr").onclick = () => (PLAT === "iphone" && (((PREF.cl || {}).iphone || "mail") === "mail")
    ? qrShow("profile", "iPhone: профиль почты", "Наведите камеру iPhone → откроется Safari → «Разрешить» → в «Настройках» «Профиль загружен» → «Установить». Внутри — отдельный пароль приложения. Код одноразовый, действует 15 минут.")
    : qrShow("android", "Телефон: данные для входа", "Наведите камеру — появятся сервер и логин. В программе: «Добавить учётную запись» → адрес и пароль. Пароль в код не входит."));
  troubleBind(M);
  connWatch();
  setupProg(); setupQr();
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
    ["Получает, но не отправляет", "Исходящий сервер: порт 465 и SSL/TLS, логин — тот же полный адрес, «Обычный пароль». Если сеть не пропускает 465 (бывает у мобильных операторов и в офисах) — порт 587 и STARTTLS. Включён VPN — порт 2465 и SSL/TLS: многие VPN закрывают обычные порты отправки."],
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
