// ---------- English: перевод на лету. Интерфейс пишется по-русски, а при английском языке текст,
// подсказки и кнопки переводятся по словарю, когда появляются на экране (MutationObserver).
// Числа, даты, размеры и «N мин назад» — правилами. Чего нет в словаре — остаётся по-русски.
// Язык: «Язык» в «Оформлении» или переключатель на странице входа; по умолчанию — язык браузера.
const LANGK = "jsm_lang";
const LANG = (() => { const v = sget(LS, LANGK); return v === "en" || v === "ru" ? v : /^(ru|uk|be|kk)/i.test(navigator.language || "ru") ? "ru" : "en"; })();
const EN = {
  // Навигация и общее
  "Мой ящик": "My mailbox", "Почта": "Mail", "Профиль": "Profile", "Настройка": "Setup", "Админка": "Admin", "Моя почта": "My mail", "Назад": "Back", "Закрыть": "Close",
  "Отмена": "Cancel", "Готово": "Done", "Сохранить": "Save", "Удалить": "Delete", "Изменить": "Edit", "изменить": "edit", "Создать": "Create", "Включить": "Turn on", "Выключить": "Turn off",
  "Подтвердить": "Confirm", "Далее": "Next", "Ещё": "More", "Все →": "All →", "Открыть →": "Open →", "Посмотреть": "View", "Указать": "Set", "Сменить": "Change", "Обновить": "Refresh",
  "Скопировать": "Copy", "Поделиться": "Share", "Свернуть": "Collapse", "Свернуть меню": "Collapse menu", "Помощь": "Help", "Ссылка": "Link", "Да": "Yes", "Нет": "No", "Выйти": "Sign out",
  "Скопировано": "Copied", "Сохранено": "Saved", "Нет связи с сервером": "No connection to the server", "Не сейчас": "Not now", "Заполнить": "Fill in", "по желанию": "optional", "обычно не нужно": "usually not needed",
  "Потяните, чтобы обновить": "Pull to refresh", "Потяните экран вниз или нажмите здесь": "Pull down or tap here", "Как?": "How?", "Шаблон": "Template", "готово": "done", "бесплатно": "free",
  // Мой ящик
  "Свежие письма": "Recent mail", "Ждут ответа": "Awaiting reply", "Письма от людей за две недели, на которые вы не ответили": "Mail from people in the last two weeks you haven't answered",
  "Место в ящике": "Mailbox space", "Быстрые действия": "Quick actions", "Написать": "Compose", "Написать письмо": "Write an email", "Новое письмо": "New email", "Проверка ящика": "Mailbox check",
  "Статистика": "Statistics", "пришло": "received", "ушло": "sent", "отправлено": "sent", "не доставлено": "not delivered", "Не доставлено": "Not delivered", "непрочитанных": "unread",
  "пришло в этом месяце": "received this month", "В этом месяце": "This month", "На этой неделе": "This week", "Сегодня": "Today", "Вчера": "Yesterday", "Отложено": "Snoozed",
  "Очистить корзину и спам": "Empty Trash and Spam", "Попросить больше места": "Ask for more space", "Ваш ящик": "Your mailbox", "работает на вас": "works for you", "Почта, которая": "Mail that",
  "Почта настроена на 67%": "Mail is 67% set up", "Осталось 2 шага": "2 steps left", "Открыть профиль": "Open profile", "Как видят пользователи": "As users see it", "Смотреть как пользователь": "View as user",
  // Папки
  "Входящие": "Inbox", "Отправленные": "Sent", "Черновики": "Drafts", "Спам": "Spam", "Корзина": "Trash", "Архив": "Archive", "Отмеченные": "Starred", "Все письма": "All mail", "Папка": "Folder",
  "Проекты": "Projects", "Работа": "Work", "Действия с папкой": "Folder actions", "В папку": "To folder", "В «Спам»": "To Spam", "в спам": "to spam", "Запланированные": "Scheduled",
  // Письма
  "Ответить": "Reply", "Переслать": "Forward", "Это спам": "Report spam", "Не спам": "Not spam", "Прочитано": "Read", "Непрочитанным": "Unread", "Отметить как важное": "Star",
  "Напомнить": "Remind", "Отписаться": "Unsubscribe", "Есть вложения": "Has attachments", "Выберите письмо": "Select an email", "Нажмите на письмо в списке — оно откроется здесь.": "Click an email in the list to open it here.",
  "Список писем": "Mail list", "Поиск: тема, текст, адрес": "Search: subject, text, address", "Кому": "To", "Копия": "Cc", "+ Копия": "+ Cc", "Тема": "Subject", "Текст письма": "Message",
  "О чём письмо": "What is it about", "Отправить": "Send", "Отправить позже": "Send later", "Отправить сейчас": "Send now", "Запланировать": "Schedule", "Прикрепить файлы": "Attach files",
  "ещё адреса через запятую": "more addresses, comma-separated", "адрес@почта.ру": "name@mail.com", "адрес@почта.ру, …": "name@mail.com, …", "Жирный": "Bold", "Курсив": "Italic",
  "Подчёркнутый": "Underline", "Список": "List", "Нумерованный список": "Numbered list", "Цитата": "Quote", "Убрать оформление": "Clear formatting", "Завтра утром": "Tomorrow morning",
  "Завтра днём": "Tomorrow afternoon", "Своё время": "Custom time", "Письмо полежит в «Черновиках» и уйдёт само, даже если телефон выключен. Отменить можно в «Почте» → «Запланированные».": "The email waits in Drafts and is sent automatically, even if your phone is off. Cancel it in Mail → Scheduled.",
  "Мои рассылки": "My subscriptions", "Разблокировать": "Unblock", "Адресная книга": "Address book", "Новый контакт": "New contact", "Правила для входящих": "Inbox rules",
  "Отправители писем с кнопкой отписки — по последним 400 письмам. Заблокированные сразу попадают в «Спам».": "Senders with an unsubscribe link, from your last 400 emails. Blocked ones go straight to Spam.",
  // Профиль
  "О себе": "About me", "Имя": "Name", "Дата рождения": "Date of birth", "Пол": "Gender", "Мужской": "Male", "Женский": "Female", "Не указывать": "Prefer not to say", "Часовой пояс": "Time zone",
  "Запасной адрес": "Recovery email", "не указан": "not set", "не указана": "not set", "Изменить имя": "Change name", "Имя и фамилия": "Full name", "Расскажите о себе": "Tell us about yourself",
  "Безопасность": "Security", "Новый пароль": "New password", "Выйти везде": "Sign out everywhere", "Это не я": "It wasn't me", "Мои устройства": "My devices", "Добавить устройство": "Add device",
  "Новое устройство": "New device", "Устройство": "Device", "Входы за 3 дня": "Sign-ins in 3 days", "Входы за 3 дня обычные": "Sign-ins over 3 days look normal", "Пересылка": "Forwarding",
  "Автоответ": "Auto-reply", "Подпись": "Signature", "Подпись к письмам": "Email signature", "Уведомления": "Notifications", "В этом браузере": "In this browser", "Новые письма в MAX": "New mail in MAX",
  "Оформление": "Appearance", "Авто": "Auto", "Светлая": "Light", "Тёмная": "Dark", "По времени": "By time", "Как в системе": "System", "Обычный": "Normal", "Компактный": "Compact",
  "Крупный": "Large", "Очень крупный": "Extra large", "Тоже тёмные": "Dark too", "Как прислали": "As sent", "Письма в тёмной теме": "Emails in dark theme", "Размер текста": "Text size", "Язык": "Language",
  "Пересылки наружу нет": "No forwarding outside", "Нет запасного адреса": "No recovery email", "нет запасного адреса": "no recovery email", "Время от времени пароль лучше менять.": "It's good to change your password from time to time.",
  "Без него забытый пароль восстановит только администратор.": "Without it, only the administrator can restore a forgotten password.", "Если устройства уже нет — удалите его пароль.": "If you no longer have the device, delete its password.",
  "Исправить можно прямо здесь": "You can fix it right here", "копии писем на другой адрес": "copies of emails to another address", "ответ всем, кто пишет, пока вас нет": "replies to everyone while you are away",
  "сами раскладывают письма по папкам": "sort emails into folders automatically", "подсказываются первыми, когда пишете письмо": "suggested first when you write", "отписаться или убрать в «Спам» одной кнопкой": "unsubscribe or send to Spam with one tap",
  "Перенести почту из старого ящика": "Move mail from an old mailbox", "Яндекс, Mail.ru, Gmail и другие": "Yandex, Mail.ru, Gmail and others", "уведомление о новом письме, пока сайт открыт": "new mail notifications while the site is open",
  "А в любое время — в боте MAX: откройте его, там уведомления включаются одной кнопкой.": "Any time — in the MAX bot: open it and turn on notifications with one tap.", "Открыть бота в MAX": "Open the bot in MAX",
  "старый перестанет работать в почтовых программах": "the old one stops working in mail apps", "новый пароль, пароли всех устройств удаляются": "new password, all device passwords are removed",
  "кто-то вошёл без вас: новый пароль сразу и сигнал администратору": "someone signed in without you: new password now and the administrator is alerted",
  "Пароль не меняли 8 мес.": "Password not changed for 8 months", "Свой пароль для телефона": "Separate password for your phone", "Нет отдельного пароля для телефона": "No separate password for your phone",
  "Создать пароль": "Create password", "Пароль приложения": "App password", "Пароль приложения:": "App password:", "Например: iPhone, рабочий ноутбук": "For example: iPhone, work laptop",
  "Отдельный пароль для телефона или программы. Если устройство потеряется — удалите его пароль, основной менять не придётся.": "A separate password for a phone or app. If the device is lost, delete its password — no need to change the main one.",
  "Если телефон потеряется, его можно будет отключить, не меняя основной пароль.": "If the phone is lost, you can disconnect it without changing the main password.",
  "Так вас видят получатели писем: «От кого». Меняется и в почтовых программах, которые берут имя с сервера.": "This is how recipients see you in “From”. It also changes in mail apps that take the name from the server.",
  "Так увидят ваши письма:": "Your emails will look like:", "Видите вы и администратор. В день рождения бот пришлёт поздравление.": "Visible to you and the administrator. The bot will congratulate you on your birthday.",
  "Укажите дату рождения — бот поздравит вас. Её видите вы и администратор. Можно не заполнять.": "Add your date of birth and the bot will congratulate you. Visible to you and the administrator. Optional.",
  "По нему бот считает тихие часы, присылает сводку спама и поздравление в 9 утра.": "The bot uses it for quiet hours, the spam digest and greetings at 9 a.m.",
  "Если забудете пароль, на сайте почты нажмите «Забыли пароль?» — сюда придёт код для нового. Укажите адрес на другом сервисе.": "If you forget your password, click “Forgot password?” on the mail site — a code will come here. Use an address on another service.",
  "Код из письма": "Code from the email", "Прислать код": "Send code", "Сменить пароль": "Change password", "Придумать": "Generate", "Придумать за меня": "Generate for me",
  "Пустое поле — пароль придумает сервер.": "Leave empty and the server will generate one.", "новый пароль, от 10 символов": "new password, at least 10 characters", "Показать пароль": "Show password",
  "Включён Caps Lock — пароль вводится заглавными": "Caps Lock is on", "Подпись с логотипом добавляется к письмам из мини-приложения и сайта. В Thunderbird, Outlook и почте на телефоне подпись задаётся в самой программе — скопируйте её туда: Thunderbird — «Параметры учётной записи» → «Текст подписи»; iPhone — «Настройки» → «Почта» → «Подпись»; Android — настройки учётной записи → «Подпись».": "The signature with logo is added to emails from the mini app and website. In Thunderbird, Outlook and phone mail apps set the signature in the app itself — copy it there.",
  "Логотип": "Logo", "Заменить": "Replace", "Убрать логотип": "Remove logo", "Без логотипа": "No logo", "Убрать": "Remove",
  // Второй фактор, вход на сайт
  "Вход на сайт": "Website sign-in", "Код из приложения": "Authenticator code", "Входы паролем на сайт": "Password sign-ins to the website", "Выйти на сайте везде": "Sign out of the website everywhere",
  "действует": "active", "Вы администратор — вход на сайт действует сутки.": "You are an administrator — website sign-in lasts one day.", "Вход на сайт действует 30 дней или до закрытия браузера.": "Website sign-in lasts 30 days or until the browser is closed.",
  "второй шаг после пароля: 6 цифр из Яндекс Ключа, Google Authenticator и т. п.": "second step after the password: 6 digits from Google Authenticator or similar",
  "У ящика администратора второй фактор особенно важен: по паролю открывается панель сервера.": "Two-factor is especially important for the admin mailbox: the password opens the server panel.",
  "Нет телефона? Резервный код": "No phone? Use a backup code", "Ввести код из приложения": "Enter the app code", "Резервные коды": "Backup codes", "Скопировать все": "Copy all", "Сохранил": "Saved them",
  "Открыть в приложении": "Open in app", "3. Введите 6 цифр из приложения": "3. Enter the 6 digits from the app", "2. Отсканируйте код или добавьте ключ вручную.": "2. Scan the code or add the key manually.",
  "Выключить второй фактор?": "Turn off two-factor?", "Войти": "Sign in", "Проверяем…": "Checking…", "Вход выполнен": "Signed in", "Код не подошёл": "Wrong code",
  // Вход и регистрация
  "Вход в аккаунт": "Sign in", "Войдите в свой почтовый ящик": "Sign in to your mailbox", "Адрес почты": "Email address", "Пароль": "Password", "Забыли пароль?": "Forgot password?",
  "Запомнить меня на этом устройстве": "Remember me on this device", "Снимите на чужом компьютере — выход при закрытии браузера": "Uncheck on a shared computer — you will be signed out when the browser closes",
  "Войти через MAX": "Sign in with MAX", "Войти через MAX на этом компьютере": "Sign in with MAX on this computer", "или паролем ящика": "or with your mailbox password", "Вход по QR-коду": "Sign in with a QR code",
  "Наведите камеру телефона, подтвердите вход в боте MAX — сайт откроется сам.": "Point your phone camera, confirm in the MAX bot — the site opens by itself.", "Ждём подтверждения в MAX…": "Waiting for confirmation in MAX…",
  "Уже есть ящик?": "Already have a mailbox?", "Регистрация нового": "Create a new one", "Придумайте адрес": "Choose an address", "Пароль — от 10 символов": "Password — at least 10 characters",
  "придумайте пароль": "create a password", "повторите пароль": "repeat the password", "Ещё раз": "Again", "Имя — так подписывать письма": "Name — how to sign your emails", "Создать ящик": "Create mailbox",
  "Латиница, цифры, точка и дефис. Адрес потом не поменять — выберите тот, что не стыдно дать коллегам.": "Latin letters, digits, dot and hyphen. The address can't be changed later.",
  "с вашим именем — для работы и переписки": "with your name — for work and correspondence", "уведомления о новых письмах и мини-приложение": "new mail notifications and the mini app",
  "фильтр спама и блокировка подбора паролей": "spam filter and brute-force protection", "веб-почта и облако": "webmail and cloud", "Защита": "Protection", "Письма в MAX": "Mail in MAX", "На любом устройстве": "On any device",
  "телефон, компьютер, почтовые программы": "phone, computer, mail apps", "Задать новый пароль": "Set a new password", "Если у ящика указан запасной адрес, пришлём на него код — с ним зададите новый пароль.": "If the mailbox has a recovery email, we'll send a code there to set a new password.",
  "Выполнен вход с нового устройства": "Signed in from a new device", "Вы вошли на сайте": "You are signed in on the website", "по паролю ящика": "with the mailbox password",
  // Настройка
  "Почтовая программа": "Mail app", "Данные для программы": "Settings for the app", "Сервер — входящая и исходящая почта": "Server — incoming and outgoing mail", "Логин": "Login", "или SMTP": "or SMTP",
  "Телефон по QR-коду": "Phone via QR code", "Для iPhone": "For iPhone", "Для Android": "For Android", "Браузер": "Browser", "Наведите камеру телефона на QR-код — не придётся ничего вводить.": "Point your phone camera at the QR code — nothing to type.",
  "Календарь и контакты": "Calendar and contacts", "Календари (CalDAV)": "Calendars (CalDAV)", "Контакты (CardDAV)": "Contacts (CardDAV)", "Почтовый сервер хранит и календари с контактами — одни и те же на телефоне и компьютере.": "The mail server also stores calendars and contacts — the same on your phone and computer.",
  "Почта как приложение": "Mail as an app", "Установить приложение": "Install the app", "Почта на телефоне или компьютере": "Mail on your phone or computer", "Скачайте Thunderbird": "Download Thunderbird",
  "С сайта Mozilla": "From the Mozilla website", "есть бесплатный": "has a free plan", "из Microsoft 365": "from Microsoft 365", "Установите профиль": "Install the profile", "Или вручную": "Or manually",
  "Перенести почту": "Move mail", "Начать перенос": "Start moving", "Адрес старого ящика": "Old mailbox address", "IMAP-сервер": "IMAP server", "Перенести «Корзину» и «Спам»": "Also move Trash and Spam",
  "не обычный пароль": "not the regular password", "пароль от ящика": "mailbox password",
  // Даты и разное
  "Цвет: фиолетовый": "Color: violet", "Цвет: синий": "Color: blue", "Цвет: бирюзовый": "Color: teal", "Цвет: зелёный": "Color: green", "Цвет: янтарный": "Color: amber", "Цвет: оранжевый": "Color: orange",
  "Цвет: красный": "Color: red", "Цвет: розовый": "Color: pink", "Цвет: индиго": "Color: indigo", "Цвет: графит": "Color: graphite", "фиолетовый": "violet", "синий": "blue", "бирюзовый": "teal",
  "зелёный": "green", "янтарный": "amber", "оранжевый": "orange", "красный": "red", "розовый": "pink", "индиго": "indigo", "графит": "graphite",
  "Визитка": "Card", "визитка": "card", "Другой": "Other", "Адрес": "Address", "Письмо": "Email", "Новый ящик": "New mailbox", "Отменить": "Undo", "Русский": "Russian",
  "6 цифр": "6 digits", "О себе — необязательно": "About me — optional", "Имя, адрес и пароль": "Name, address and password", "Веб-почта в браузере": "Webmail in the browser",
  "Отправка писем из программы": "Sending from a mail app", "почта на устройстве (IMAP)": "mail on the device (IMAP)", "не указан — нужен, если забудете пароль": "not set — needed if you forget your password",
  "Дата рождения — бот поздравит вас в этот день. Видите вы и администратор.": "Date of birth — the bot will congratulate you. Visible to you and the administrator.",
  "Дата рождения — и бот поздравит вас в этот день.": "Date of birth — and the bot will congratulate you on the day.",
  "1. Установите приложение-аутентификатор: Яндекс Ключ, Google Authenticator, Microsoft Authenticator или 1Password.": "1. Install an authenticator app: Google Authenticator, Microsoft Authenticator, 1Password or Yandex Key.",
  "MAX не сообщает свою тему, поэтому «Авто» — как в настройках телефона. «По времени» — тёмная с 20:00 до 7:00. Оформление запоминается на этом устройстве.": "MAX doesn't report its theme, so “Auto” follows your phone settings. “By time” is dark from 20:00 to 7:00. Appearance is saved on this device.",
  "Thunderbird: «Календарь» → «Новый календарь» → «В сети» → адрес и пароль — календари найдутся сами. Контакты: «Адресная книга» → «Новая» → «CardDAV». Логин — ваш адрес, пароль — от ящика (или отдельный пароль устройства из «Мой профиль»).": "Thunderbird: Calendar → New calendar → On the network → address and password — calendars are found automatically. Contacts: Address book → New → CardDAV. Login is your address, password is your mailbox password (or a device password from Profile).",
  "Если забудете пароль, на сайте почты нажмите «Забыли пароль?» — сюда придёт код для нового. Укажите адрес на другом сервисе: Яндекс, Mail.ru, Gmail.": "If you forget your password, click “Forgot password?” on the mail site — a code will come here. Use an address on another service: Gmail, Yandex, Mail.ru.",
  "Запасного адреса нет? Войдите через MAX — там пароль не нужен, а новый задаётся в «Профиле». Или напишите администратору.": "No recovery email? Sign in with MAX — no password needed there, and you can set a new one in Profile. Or contact the administrator.",
  "Значок на экране, отдельное окно без адресной строки, последние письма — даже без связи. Кнопка ниже или меню браузера → «Установить приложение».": "An icon on your screen, a separate window without the address bar, recent mail even offline. Use the button below or browser menu → “Install app”.",
  "Откройте панель так, как её видит пользователь ящика: «Мой ящик» и «Настройка». Это только просмотр — кнопки ничего не меняют.": "Open the panel as the mailbox user sees it: My mailbox and Setup. View only — buttons change nothing.",
  "Письма копируются в те же папки, в старом ящике ничего не удаляется. Повтор не создаёт дублей. Пароль не сохраняется.": "Emails are copied into the same folders; nothing is deleted from the old mailbox. Repeating doesn't create duplicates. The password isn't stored.",
  "Яндекс ID → «Безопасность» → «Пароли приложений» → «Почта». И в Почте: «Все настройки» → «Почтовые программы» → включите «С сервера imap.yandex.ru».": "Yandex ID → Security → App passwords → Mail. And in Mail: All settings → Email clients → enable “From imap.yandex.ru server”.",
  "Если попросит серверы: входящий (IMAP) —": "If asked for servers: incoming (IMAP) —", ", порт 993, SSL; исходящий (SMTP) —": ", port 993, SSL; outgoing (SMTP) —", ", порт 465, SSL. Логин —": ", port 465, SSL. Login —",
  ", бесплатно.": ", free.", "→ «Продолжить» — серверы найдутся сами.": "→ “Continue” — servers are found automatically.", "Яндекс": "Yandex", "Ноутбук": "Laptop",
  "Москва": "Moscow", "Калининград": "Kaliningrad", "Самара": "Samara", "Екатеринбург": "Yekaterinburg", "Омск": "Omsk", "Новосибирск": "Novosibirsk", "Красноярск": "Krasnoyarsk", "Иркутск": "Irkutsk",
  "Якутск": "Yakutsk", "Владивосток": "Vladivostok", "Магадан": "Magadan", "Камчатка": "Kamchatka",
  // Профиль: шапка, группы, фото, место, оформление
  "Личное": "Personal", "Связь": "Contact", "Почта и уведомления": "Mail & notifications", "Ящик": "Mailbox", "Вид": "Look", "Фото": "Photo", "День рождения": "Birthday", "Добавить": "Add",
  "своё фото": "own photo", "из MAX": "from MAX", "инициалы": "initials", "Фото профиля": "Profile photo", "Выбрать фото": "Choose a photo", "Другое фото": "Another photo", "Убрать фото": "Remove photo",
  "Фото из MAX": "Photo from MAX", "Цвет кружка с инициалами": "Initials circle color", "Фото обновлено": "Photo updated", "Фото убрано — теперь инициалы": "Photo removed — initials now",
  "Фото из MAX появится при следующем открытии": "Your MAX photo will appear next time you open the app", "Картинка не открылась — выберите другую": "The image didn't open — choose another one",
  "Фото хранится на сервере почты: его видите вы и администратор. Подойдёт JPEG, PNG или WebP — страница сама уменьшит его.": "The photo is stored on the mail server: you and the administrator see it. JPEG, PNG or WebP — the page resizes it for you.",
  "писем за месяц": "emails this month", "занято": "used", "без лимита": "no limit", "без ограничения": "no limit", "пояс не выбран": "time zone not set", "с нами": "with us", "Принято": "Received", "день с нами": "day with us", "дня с нами": "days with us", "дней с нами": "days with us",
  "Уровень защиты": "Protection level", "Отличная": "Excellent", "Хорошая": "Good", "Слабая": "Weak", "Второй фактор включён": "Two-factor is on", "Второй фактор выключен": "Two-factor is off",
  "Код из приложения защитит вход на сайт, даже если пароль кто-то узнает.": "An app code protects website sign-in even if someone learns your password.", "это вы": "this is you",
  "По папкам": "By folder", "Место по папкам": "Space by folder", "Папки пока пустые.": "Folders are empty for now.", "Цвет": "Color", "Цвет ·": "Color ·", "День": "Day", "Месяц": "Month", "Год": "Year", "Год — не важно": "Year — optional",
  "Бот поздравит вас в этот день. Дату видите вы и администратор; год можно не указывать.": "The bot will congratulate you on the day. You and the administrator see the date; the year is optional.",
  "Видите вы и администратор. В день рождения бот пришлёт поздравление. Год можно не указывать.": "You and the administrator see it. The bot will send greetings on your birthday. The year is optional.",
  "Выберите день и месяц": "Choose a day and month", "Выйти из почты на этом устройстве": "Sign out on this device", "Скрыть": "Hide", "Скрыть на месяц": "Hide for a month",
  "Изменить день рождения": "Change birthday", "Изменить часовой пояс": "Change time zone", "Указать запасной адрес": "Set a recovery email", "Фото профиля ": "Profile photo",
  "· так видят ваши письма": "· as your emails show it", "· бот поздравит": "· the bot will congratulate you", "· нужен, если забудете пароль": "· needed if you forget your password", "· сейчас как у сервера": "· now same as the server",
  "Анна Петрова": "Anna Peters", "Встреча в четверг": "Meeting on Thursday", "Привет! Давай перенесём на 15:00, если удобно.": "Hi! Let's move it to 3 pm if that works.",
  "Бухгалтерия": "Accounting", "Счёт за декабрь": "December invoice", "Документы во вложении, проверьте, пожалуйста.": "Documents attached, please take a look.",
  // DNS домена
  "Куда доставлять почту для домена": "Where to deliver mail for the domain", "Адрес сервера": "Server address", "Обратная запись IP — без неё письма уходят в спам": "Reverse IP record — without it emails land in spam", "Какие серверы могут отправлять письма от имени домена": "Which servers may send mail for the domain", "Что делать с поддельными письмами от имени домена": "What to do with forged mail from the domain", "Цифровая подпись писем": "Email digital signature", "Автонастройка почтовых программ": "Mail app auto-setup", "Защищённая доставка (MTA-STS)": "Secure delivery (MTA-STS)", "Отчёты о защищённой доставке": "Secure delivery reports", "Служебная запись": "Service record", "Работает": "Works", "Нужно добавить": "Add it", "Стоит другое значение": "Different value", "По желанию": "Optional", "Значение": "Value", "Приоритет": "Priority", "Вес": "Weight", "Порт": "Port", "Текст": "Text", "Проверить сейчас": "Check now", "Всё одним текстом": "All as text", "Где вписывать": "Where to add them", "Обязательные": "Required", "Домен готов к почте": "The domain is ready for mail", "Сейчас в DNS:": "Now in DNS:", "SPF на домене может быть только одна — замените её значением выше.": "A domain can have only one SPF — replace it with the value above.", "Удалите старые MX-записи (от прежней почты) и оставьте эту.": "Remove old MX records (from the previous mail) and keep this one.", "Замените на значение выше.": "Replace it with the value above.", "DNS-записи": "DNS records", "Новая запись заработала": "A new record works", "Все записи на месте": "All records are in place", "Создаю ключи подписи и настраиваю сервер — около минуты. Потом здесь появятся записи для регистратора.": "Creating signing keys and setting up the server — about a minute. Then the records for your registrar will appear here.",
  // Почта 1.36.19
  "Поиск": "Search", "Непрочитанные": "Unread", "С вложениями": "With attachments", "От кого…": "From…", "За всё время": "Any time", "За неделю": "Past week", "За месяц": "Past month", "За год": "Past year", "Во всех папках": "All folders", "Сбросить": "Reset", "От кого": "From", "Имя, адрес или домен отправителя": "Sender name, address or domain", "Найти": "Find", "Ящики": "Mailboxes", "Папки": "Folders", "Новая папка": "New folder", "Долгое нажатие на папку — переименовать, цвет, порядок": "Long-press a folder to rename, recolor or reorder", "Вид почты": "Mail layout", "Вид списка и письма": "List and reading layout", "Письмо справа": "Reading pane on the right", "Список и письмо рядом": "List and email side by side", "Письмо на месте списка": "Email replaces the list", "Письмо открывается крупно, назад — стрелкой или Esc": "The email opens full size; go back with the arrow or Esc", "Компактный список": "Compact list", "Одна строка на письмо, больше писем на экране": "One line per email, more on screen", "Всё прочитано": "All caught up", "Выберите письмо в списке — оно откроется здесь.": "Pick an email in the list — it opens here.", "Открыть «Входящие»": "Open Inbox", "Клавиши": "Shortcuts", "поиск": "search", "следующее и предыдущее письмо": "next and previous email", "новое письмо": "new email", "ответить": "reply", "+ щелчок — выбрать несколько": "+ click — select several", "закрыть письмо, снять выбор": "close the email, clear selection", "Предыдущее письмо": "Previous email", "Следующее письмо": "Next email", "К списку писем": "Back to list", "Это последнее письмо в списке": "This is the last email in the list", "Это первое письмо в списке": "This is the first email in the list", "Картинки из интернета скрыты — так отправитель не узнает, что вы открыли письмо": "Remote images are hidden so the sender can't tell you opened the email", "Показать": "Show", "Всегда от отправителя": "Always from this sender", "Скачать все": "Download all", "Ваше письмо не доставлено": "Your email wasn't delivered", "Письмо пока не доставлено": "Not delivered yet", "Исправить адрес и отправить снова": "Fix the address and resend", "Отправить снова": "Send again", "Делать ничего не нужно — сервер сам попробует ещё раз.": "Nothing to do — the server will try again by itself.", "Ответ сервера получателя": "Recipient server response", "Проверьте адрес и нажмите «Отправить»": "Check the address and press Send", "Исходное письмо не нашлось — допишите текст": "Couldn't find the original email — please retype the text", "Развернуть": "Expand", "Оформление, копия и файлы": "Formatting, Cc and files", "Ваш ответ…": "Your reply…", "Ваш ответ": "Your reply", "Напишите ответ": "Write a reply", "Ответ уходит…": "Sending reply…", "Ответ отправлен": "Reply sent", "Ответ уже отправлен": "Reply already sent", "Насовсем": "Forever", "добавить подпись": "add signature", "Большое вложение": "Large attachment", "Непрочитанные в других ящиках": "Unread in other mailboxes", "мне": "me", "Кому:": "To:", "Дата": "Date", "Отправить без вложения?": "Send without the attachment?", "В письме говорится о файле, но он не прикреплён.": "The email mentions a file, but none is attached.",
  "Удалить ящик навсегда?": "Delete the mailbox forever?", "Чтобы подтвердить, впишите": "To confirm, type", "Письма удалятся.": "Emails will be deleted.",
};
const ENW = ["Воскресенье", "Понедельник", "Вторник", "Среда", "Четверг", "Пятница", "Суббота"], ENWE = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
const ENM = { "января": "January", "февраля": "February", "марта": "March", "апреля": "April", "мая": "May", "июня": "June", "июля": "July", "августа": "August", "сентября": "September", "октября": "October", "ноября": "November", "декабря": "December",
  "янв": "Jan", "фев": "Feb", "мар": "Mar", "апр": "Apr", "май": "May", "июн": "Jun", "июл": "Jul", "авг": "Aug", "сен": "Sep", "окт": "Oct", "ноя": "Nov", "дек": "Dec" };
Object.assign(EN, { "новое": "new", "новых": "new", "писем сегодня": "emails today", "занято · без лимита": "used · no limit", "Открыть почту": "Open mail", "Скрыть до следующей новости": "Hide until the next news", "Скрыть новость": "Hide news",
  "Скорость панели": "Panel speed", "· сутки": "· 24 h", "обычный ответ": "typical response", "95 из 100 быстрее": "95 of 100 are faster", "Справа — время, быстрее которого отвечают 95 запросов из 100. Больше 3 секунд — повод проверить нагрузку сервера («Процессор», «Память» выше).": "On the right: the time 95 of 100 requests beat. Over 3 seconds — check the server load (CPU, Memory above).",
  "Запросов за сутки ещё не было — данные появятся, когда панелью попользуются.": "No requests in the last 24 hours yet — data appears once the panel is used." });
const ENU = { "ГБ": "GB", "МБ": "MB", "КБ": "KB", "Б": "B", "ТБ": "TB" };
Object.assign(EN, { "новых от людей": "new from people", "новых · люди": "new · people", "новое от людей": "new from people", "новое · люди": "new · people", "Прочитать все": "Mark all read", "Отметить прочитанными все письма во «Входящих»": "Mark all Inbox emails as read", "завершён": "ended", "Завершить этот вход": "End this sign-in",
  "Осторожно: возможно, письмо поддельное": "Careful: this email may be fake", "Не переходите по ссылкам, не открывайте вложения и не вводите пароль. Сомневаетесь — свяжитесь с отправителем другим способом.": "Don't follow links, open attachments or enter your password. In doubt — contact the sender another way." });
Object.assign(EN, { "Сеть и спам-листы": "Network and blocklists", "есть что исправить": "needs fixing", "в порядке": "all good", "чисто": "clean", "в списке": "listed", "не проверено": "not checked",
  "Удалить из списка": "Request removal", "Проверить": "Check", "Проверяю…": "Checking…", "Скопировать команды": "Copy commands", "Команды скопированы": "Commands copied",
  "Из домашней сети всё открывается": "Everything opens from the home network", "Из домашней сети сайты и почта по домену не открываются": "Sites and mail by domain don't open from the home network", "Hairpin NAT ещё не проверялся": "Hairpin NAT not checked yet",
  "Домены (ссылки в письмах)": "Domains (links in emails)", "Журнал отправки": "Send log", "Фильтр: адрес или домен": "Filter: address or domain", "Писем нет": "No emails",
  "Письма, которые отправили ящики сервера: кому, когда и дошли ли. Текст писем не показывается.": "Emails sent by this server's mailboxes: to whom, when and whether they arrived. Email text is not shown.",
  "доставлено": "delivered", "ждёт повтора": "will retry", "за сутки": "for a day", "за 3 дня": "for 3 days", "за неделю": "for a week",
  "Как мы храним данные": "How we store data", "Где письма": "Where emails are", "Резервные копии": "Backups", "Что видит администратор": "What the admin sees", "Что уходит наружу": "What leaves the server", "Удаление": "Deletion", "Нашли уязвимость?": "Found a vulnerability?",
  "Этот пароль есть в базах утечек — его подбирают первым. Придумайте другой": "This password is in breach databases — it gets guessed first. Choose another one",
  "Нет связи с сервером — показано сохранённое на этом устройстве": "No connection to the server — showing what is saved on this device" });
Object.assign(EN, { "ждут": "waiting", "ждут отправки": "waiting to be sent", "Поиск: ящик, человек, раздел…": "Search: mailbox, person, section…", "Ничего не нашлось": "Nothing found", "раздел": "section", "ящик": "mailbox", "журнал": "log", "Запустить": "Run", "Общий ящик": "Shared mailbox", "один адрес на нескольких человек": "one address for several people", "Новость": "News", "в мини-приложении, на сайте и в MAX": "in the mini app, on the site and in MAX", "Откуда входили за месяц": "Where you signed in from this month", "Входов не было": "No sign-ins", "локальная сеть": "local network", "неизвестный провайдер": "unknown provider", "Только письма от людей": "Only emails from people", "без рассылок, магазинов и автоматических писем": "no newsletters, shops or automated emails", "адрес выберете при создании": "you choose the address when creating", "Обновления": "Updates" });
const ENR = [
  [/^(\d+) мин назад$/, "$1 min ago"], [/^(\d+) ч назад$/, "$1 h ago"], [/^(\d+) дн\. назад$/, (m, n) => n + (n === "1" ? " day ago" : " days ago")], [/^только что$/, "just now"],
  [/^(\d+(?:[.,]\d+)?) ?(ГБ|МБ|КБ|Б)$/, (m, n, u) => n + " " + { "ГБ": "GB", "МБ": "MB", "КБ": "KB", "Б": "B" }[u]], [/^≈(.+)$/, (m, x) => "≈" + enTr(x)],
  [/^из (.+)$/, (m, x) => "of " + enTr(x)], [/^свободно (.+)$/, (m, x) => enTr(x) + " free"], [/^Обновлено в (\d+:\d+)$/, "Updated at $1"], [/^завтра в (\d+:\d+)$/, "tomorrow at $1"],
  [/^сегодня (\d+:\d+)$/, "today $1"], [/^новых (\d+)$/, "$1 new"], [/^(.+) · без ограничения$/, (m, x) => enTr(x) + " · no limit"], [/^(\d+) (непрочитанное|непрочитанных)$/, "$1 unread"], [/^Вложения: (\d+)$/, "Attachments: $1"], [/^Рассылки: (\d+)$/, "Subscriptions: $1"], [/^(\d+) (проблема|проблемы|проблем) — ниже$/, (m, n) => n + (n === "1" ? " problem" : " problems") + " — below"], [/^Где письмо: (.+)$/, "Where is the email: $1"], [/^(\d+) доставлено$/, "$1 delivered"], [/^(\d+) ждут повтора$/, "$1 will retry"], [/^(\d+) не доставлено$/, "$1 not delivered"], [/^Проверено (.+) · повторяется каждые полчаса, при попадании в список придёт сообщение в MAX$/, (m, x) => "Checked " + enTr(x) + " · repeats every 30 minutes, you will get a MAX message if listed"], [/^Рассылки: (\d+) (новая|новые|новых)$/, "Subscriptions: $1 new"], [/^Нет связи с сервером — показано сохранённое на этом устройстве(.*)$/, "No connection to the server — showing what is saved on this device$1"], [/^Есть что проверить: (\d+)$/, "To check: $1"],
  [/^Безопасность: есть что проверить — (\d+)$/, "Security: $1 to check"], [/^Безопасность в порядке$/, "Security is fine"], [/^С нами с (\d+) (\S+) (\d{4})$/, (m, d, mo, y) => "With us since " + (ENM[mo] || mo) + " " + d + ", " + y],
  [/^(Воскресенье|Понедельник|Вторник|Среда|Четверг|Пятница|Суббота), (\d+) (\S+)$/, (m, w, d, mo) => ENWE[ENW.indexOf(w)] + ", " + (ENM[mo] || mo) + " " + d],
  [/^(Доброе утро|Добрый день|Добрый вечер|Доброй ночи)(, (.+))?!$/, (m, g, x, n) => ({ "Доброе утро": "Good morning", "Добрый день": "Good afternoon", "Добрый вечер": "Good evening", "Доброй ночи": "Good night" }[g]) + (n ? ", " + n : "") + "!"],
  [/^(янв|фев|мар|апр|май|июн|июл|авг|сен|окт|ноя|дек)$/, (m, x) => ENM[x]], [/^(\S+): пришло (\d+), ушло (\d+), спам (\d+)$/, (m, mo, a, b, c) => (ENM[mo] || mo) + ": received " + a + ", sent " + b + ", spam " + c],
  [/^Ящик занимает (.+) · за месяц (.+)$/, (m, a, b) => "Mailbox uses " + enTr(a) + " · " + enTr(b) + " this month"], [/^Размер ящика — (.+)$/, (m, x) => "Mailbox size — " + enTr(x)],
  [/^Ящик @(.+)$/, "Mailbox @$1"], [/^Почта (.+)$/, (m, x) => (/[а-яё]/i.test(x) ? m : "Mail " + x)], [/^Паролям устройств больше года: (\d+)$/, "Device passwords older than a year: $1"],
  [/^Входящие: (\d+)$/, "Inbox: $1"], [/^Очистить корзину и спам · (.+)$/, (m, x) => "Empty Trash and Spam · " + enTr(x)], [/^Обед|^Ужин/, (m) => m],
  [/^([А-ЯЁ][а-яё]+), МСК([+−-]\d+)?$/, (m, c, o) => (EN[c] || c) + ", MSK" + (o || "")], [/^Как на этом устройстве: (.+)$/, (m, x) => "As on this device: " + enTr(x)],
  [/^(.+) · так видят ваши письма$/, "$1 · as your emails show it"], [/^(.+) · для уведомлений и поздравлений$/, (m, x) => enTr(x) + " · for notifications and greetings"],
  [/^(\d+(?:[.,]\d+)?) ?(ГБ|МБ|КБ|Б) из (\d+(?:[.,]\d+)?) ?(ГБ|МБ|КБ|Б) \((\d+)%\)$/, (m, a, u, b, v, p) => a + " " + ENU[u] + " of " + b + " " + ENU[v] + " (" + p + "%)"],
  [/^\+(\d+(?:[.,]\d+)?) ?(ГБ|МБ|КБ|Б)\.?$/, (m, a, u) => "+" + a + " " + ENU[u]], [/^(\d+) совет(а|ов)?$/, (m, n) => n + (n === "1" ? " tip" : " tips")],
  [/^(.+) · нажмите, чтобы скачать$/, "$1 · tap to download"], [/^письмо (.+)$/, (m, x) => "email " + enTr(x)],
  [/^(.+) · старый пароль перестанет работать во всех программах\.$/, "$1 · the old password will stop working in all apps."], [/^свой пароль · с (.+)$/, "own password · since $1"],
  [/^(?:(.+) · )?(\d+) пис(ьмо|ьма|ем) · последнее (.+?)( · заблокирован)?$/, (m, a, n, x, t, b) => (a ? a + " · " : "") + n + (n === "1" ? " email" : " emails") + " · last " + enTr(t) + (b ? " · blocked" : "")],
  [/^имя@(.+)$/, "name@$1"], [/^От: (\S+) · подпись (.+) ·$/, "From: $1 · signature $2 ·"],
  [/^внутренний адрес (.+)$/, (m, x) => "internal address " + enTr(x)],
  [/^Заполните профиль — (\d+) из (\d+)$/, "Complete your profile — $1 of $2"], [/^Заполнено (\d+)%$/, "$1% complete"], [/^(\d+) (день|дня|дней) с нами$/, (m, n) => n + (n === "1" ? " day" : " days") + " with us"],
  [/^Есть что проверить: (\d+) · исправить можно прямо здесь$/, "To check: $1 · you can fix it right here"], [/^(\d+) пап(ка|ки|ок)$/, (m, n) => n + (n === "1" ? " folder" : " folders")],
  [/^из (.+) · свободно (.+)$/, (m, a, b) => "of " + enTr(a) + " · " + enTr(b) + " free"], [/^Цвет: (.+)$/, (m, x) => "Color: " + enTr(x)],
  [/^Откройте приложение-аутентификатор \(.+\) и введите 6 цифр для (.+)\.$/, "Open your authenticator app and enter the 6 digits for $1."],
  [/^Админ$/, "Admin"], [/^Админ · (.+)$/, "Admin · $1"], [/^Новый ящик, приглашение, проверка, тест доставки, бэкап$/, "New mailbox, invite, check, delivery test, backup"],
  [/^(пн|вт|ср|чт|пт|сб|вс), (\d+\.\d+) в (\d+:\d+)$/, (m, w, d, t) => ({ "пн": "Mon", "вт": "Tue", "ср": "Wed", "чт": "Thu", "пт": "Fri", "сб": "Sat", "вс": "Sun" }[w]) + ", " + d + " at " + t],
  [/^Ответить: (.+)…$/, "Reply to $1…"], [/^Ответ: (.+)$/, "Reply: $1"], [/^Найдено во всех папках: (\d+)$/, "Found in all folders: $1"], [/^Найдено в «(.+)»: (\d+)$/, (m, f, n) => "Found in “" + enTr(f) + "”: " + n],
  [/^(\d+) непрочитанн(ое|ых)( во «Входящих»)?$/, (m, n, x, i) => n + " unread" + (i ? " in Inbox" : "")], [/^Скачать все · (.+)$/, (m, x) => "Download all · " + enTr(x)], [/^Скачано файлов: (\d+)$/, "Files downloaded: $1"],
  [/^Картинки от (.+) будут показываться сразу$/, "Images from $1 will show right away"], [/^От: (.+)$/, (m, x) => "From: " + enTr(x)], [/^ещё (\d+)$/, "$1 more"], [/^и ещё (\d+)$/, "and $1 more"], [/^(.+) и ещё (\d+)$/, (m, a, n) => enTr(a) + " and " + n + " more"],
  [/^Готово (\d+) из (\d+) записей$/, "$1 of $2 records ready"], [/^Подключаю (.+)$/, "Connecting $1"], [/^Не хватает записей: (\d+)$/, "Records missing: $1"], [/^Проверено (.+)$/, (m, x) => "Checked " + (x === "только что" ? "just now" : x.replace(/ с назад/, " s ago").replace(/ мин назад/, " min ago")) ],
  [/^DNS-серверы зоны: (.+)$/, "Zone name servers: $1"], [/^По желанию: автонастройка программ и защита доставки · (\d+) из (\d+)$/, "Optional: app auto-setup and delivery security · $1 of $2"],
  [/^Общий ящик (.+)$/, "Shared mailbox $1"],

];
// Перевод строки: словарь, правила, «метка: значение», части через « · »
function enTr(s) {
  if (!s || !/[а-яё]/i.test(s)) return s;
  const m0 = /^(\s*)([\s\S]*?)(\s*)$/.exec(s), t = m0[2];
  if (EN[t] !== undefined) return m0[1] + EN[t] + m0[3];
  for (const [re, to] of ENR) if (re.test(t)) { const r = t.replace(re, to); if (r !== t) return m0[1] + r + m0[3]; }
  if (t.includes(" · ")) { const p = t.split(" · ").map(enTr); if (p.join(" · ") !== t) return m0[1] + p.join(" · ") + m0[3]; }
  const c = /^([^:]{2,40}): (.+)$/.exec(t);
  if (c && EN[c[1]] !== undefined) return m0[1] + EN[c[1]] + ": " + enTr(c[2]) + m0[3];
  return s;
}
const ENA = ["placeholder", "title", "aria-label", "data-ph"];
// Письма и то, что вводит человек, не трогаем: тело письма, поля ввода, [data-noen]
const ENSKIP = "[data-noen], .mbody, iframe, script, style", ENTXT = ENSKIP + ", textarea, [contenteditable]";
function enAttr(el) { for (const a of ENA) { const v = el.getAttribute(a); if (v) { const r = enTr(v); if (r !== v) el.setAttribute(a, r); } } }
function enNode(n) {
  if (n.nodeType === 3) { if (!n.parentElement || !n.parentElement.closest(ENTXT)) { const v = n.nodeValue, r = enTr(v); if (r !== v) n.nodeValue = r; } return; }
  if (n.nodeType !== 1 || n.closest(ENSKIP)) return;
  enAttr(n);
  if (n.closest(ENTXT)) return;
  const w = document.createTreeWalker(n, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT, { acceptNode: (x) => (x.nodeType === 1 && x.matches(ENSKIP) ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT) });
  let x;
  while ((x = w.nextNode())) {
    if (x.nodeType === 1) enAttr(x);
    else if (!x.parentElement.closest(ENTXT)) { const v = x.nodeValue, r = enTr(v); if (r !== v) x.nodeValue = r; }
  }
}
if (LANG === "en") {
  document.documentElement.lang = "en";
  const go = () => {
    enNode(document.body);
    new MutationObserver((ms) => { for (const m of ms) { if (m.type === "characterData") enNode(m.target); else if (m.type === "attributes") enNode(m.target); else m.addedNodes.forEach(enNode); } })
      .observe(document.body, { childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: ENA });
  };
  if (document.body) go(); else document.addEventListener("DOMContentLoaded", go);
}
function setLang(v) { sset(LS, LANGK, v); location.reload(); }
// Флажки — картинкой: на Windows эмодзи флагов показываются буквами
const FLAG = {
  ru: '<svg class="flg" viewBox="0 0 30 20" aria-hidden="true"><rect width="30" height="20" fill="#fff"/><rect y="6.67" width="30" height="6.67" fill="#1c57a7"/><rect y="13.33" width="30" height="6.67" fill="#d52b1e"/></svg>',
  en: '<svg class="flg" viewBox="0 0 60 40" aria-hidden="true"><rect width="60" height="40" fill="#012169"/><path d="M0 0l60 40M60 0L0 40" stroke="#fff" stroke-width="8"/><path d="M0 0l60 40M60 0L0 40" stroke="#c8102e" stroke-width="3"/><path d="M30 0v40M0 20h60" stroke="#fff" stroke-width="12"/><path d="M30 0v40M0 20h60" stroke="#c8102e" stroke-width="7"/></svg>',
};
const langSeg = () => '<div class="lbl" data-noen>Язык · Language</div><div class="seg fit lgseg" data-noen>' + [["ru", "Русский"], ["en", "English"]].map(([k, t]) => '<button class="' + (LANG === k ? "on" : "") + '" data-lang="' + k + '">' + FLAG[k] + t + "</button>").join("") + "</div>";
const langBind = (M) => M.querySelectorAll("[data-lang]").forEach((b) => (b.onclick = () => { if (b.dataset.lang !== LANG) setLang(b.dataset.lang); }));
Object.assign(EN, { "Люди": "People", "Рассылки": "Newsletters", "свернуть": "collapse", "Всё прочитано": "All read", "Писем от людей нет": "No mail from people", "Рассылок нет": "No newsletters", "Остальные письма — на вкладке «Все».": "Other mail is on the “All” tab.",
  "Сегодня": "Today", "занято": "used", "Другой ящик": "Other mailbox", "Другие ящики": "Other mailboxes", "писем пока нет": "no mail yet", "Плановые работы": "Scheduled maintenance", "Идут работы на сервере": "Maintenance in progress",
  "Придумайте новый пароль": "Choose a new password", "Место по папкам": "Space by folder", "Потяните, чтобы изменить ширину; двойное нажатие — как было": "Drag to resize; double-click to reset",
  "Сменить пароль при входе": "Require password change", "на сайте попросим придумать новый": "the site will ask for a new one", "ждём: на сайте откроется только смена пароля": "waiting: only password change is available on the site",
  "Рост за месяц": "Growth this month", "без изменений": "no change", "нет данных": "no data", "сейчас": "now", "Запланировать": "Schedule", "Отменить план": "Cancel plan", "Идут работы сейчас": "Maintenance now", "Сообщить всем в MAX и в новостях": "Notify everyone in MAX and news" });
