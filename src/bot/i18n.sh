# ---- Английский в боте для пользователей ---------------------------------------
# Язык — у каждого человека свой: /en, /ru или кнопка на «Мой ящик»; при первом сообщении —
# по языку MAX (user_locale). Экраны пишутся по-русски, а при отправке в чат с английским языком
# фразы заменяются по словарю BOT_EN (длинные первыми). Не трогается то, что внутри <i>…</i>
# и <code>…</code>: текст писем, пароли, адреса. Экраны администратора остаются русскими.
BOT_LANG_FILE="$BASE_DIR/bot-lang"
BOT_LANG=""
bot_lang_of() { # UID → ru|en
  [[ -r "$BOT_LANG_FILE" ]] || { echo ru; return; }
  awk -F'\t' -v u="$1" '$1 == u { l = $3 } END { print (l == "en" ? "en" : "ru") }' "$BOT_LANG_FILE"
}
bot_lang_chat() { # ЧАТ → en, если в этом чате выбран английский
  [[ -r "$BOT_LANG_FILE" && -n "${1:-}" ]] || return 1
  awk -F'\t' -v c="$1" '$2 == c && $3 == "en" { f = 1 } END { exit !f }' "$BOT_LANG_FILE"
}
bot_lang_known() { [[ -r "$BOT_LANG_FILE" ]] && awk -F'\t' -v u="$1" '$1 == u { f = 1 } END { exit !f }' "$BOT_LANG_FILE"; }
bot_lang_set() { # UID ЧАТ ru|en
  [[ "$1" =~ ^[0-9]+$ && "$3" =~ ^(ru|en)$ ]] || return 1
  tsv_set "$BOT_LANG_FILE" "$1"$'\t'"$2"$'\t'"$3"
  chmod 600 "$BOT_LANG_FILE" 2>/dev/null || true
}
# Первое сообщение человека: язык из настроек MAX (всё, кроме русского и соседних, — английский)
bot_lang_auto() { # UID ЧАТ LOCALE
  [[ -n "${3:-}" ]] && ! bot_lang_known "$1" || return 0
  if [[ "${3,,}" =~ ^(ru|uk|be|kk) ]]; then bot_lang_set "$1" "$2" ru; else bot_lang_set "$1" "$2" en; fi
}

BOT_EN=$(cat <<'BOTEN'
Здравствуйте	Hello
Это почта	This is mail
Здесь можно получить ящик, настроить почту на телефоне и компьютере, сменить пароль.	Here you can get a mailbox, set up mail on your phone and computer, and change your password.
ждёт решения администратора.	is waiting for the administrator's decision.
Ваша заявка на	Your request for
У вас приглашение: ящик	You have an invite: mailbox
создаётся сразу, без ожидания.	is created right away, no waiting.
Новые ящики выдаются по приглашению — попросите ссылку у администратора.	New mailboxes are by invitation only — ask the administrator for a link.
📮 Создать ящик	📮 Create mailbox
📮 Получить ящик	📮 Get a mailbox
🔗 У меня уже есть ящик	🔗 I already have a mailbox
📲 Как настроить почту	📲 How to set up mail
🛠 Я администратор	🛠 I'm the administrator
💽 Занято	💽 Used
Непрочитанных	Unread
всего во «Входящих»	total in Inbox
Всё прочитано · во «Входящих»	All read · in Inbox
Последнее письмо	Last email
↪️ Пересылка: выключена	↪️ Forwarding: off
↪️ Пересылка	↪️ Forwarding
🏖️ Автоответ: включён	🏖️ Auto-reply: on
🏖️ Автоответ: выключен	🏖️ Auto-reply: off
📩 Новые письма в MAX: включены	📩 New mail in MAX: on
📩 Новые письма в MAX: выключены	📩 New mail in MAX: off
📩 Новые письма в MAX	📩 New mail in MAX
💽 Попросить больше места	💽 Ask for more space
🔐 Новый пароль	🔐 New password
🔑 Пароль для телефона	🔑 Password for phone
🏖️ Выключить автоответ	🏖️ Turn off auto-reply
🏖️ Автоответ	🏖️ Auto-reply
🔕 Не присылать письма	🔕 Stop sending mail
📩 Письма в MAX	📩 Mail in MAX
📲 Настроить почту	📲 Set up mail
🔄 Обновить	🔄 Refresh
📊 Панель	📊 Panel
📊 Открыть панель	📊 Open panel
📊 Открыть приложение	📊 Open the app
Мой ящик	My mailbox
↩️ Назад	↩️ Back
↩️ Устройства	↩️ Devices
🌐 Веб-почта	🌐 Webmail
⚙️ Настройки серверов	⚙️ Server settings
📲 Профиль для iPhone и Mac	📲 Profile for iPhone and Mac
Как настроить почту	How to set up mail
Выберите устройство — пришлю инструкцию: где скачать программу и что нажать.	Choose a device and I'll send instructions: where to get the app and what to tap.
Ваш логин	Your login
Заявка отклонена	Request declined
Если это ошибка — свяжитесь с администратором.	If this is a mistake, contact the administrator.
не создан.	was not created.
не привязан.	was not linked.
Ящик не создан	Mailbox not created
недоступен — попробуйте другое имя.	is not available — try another name.
уже зарегистрирован за другим пользователем.	is already registered to another user.
Ящик не привязан	Mailbox not linked
Ящик привязан	Mailbox linked
Теперь здесь можно сменить пароль, включить автоответ и пересылку, получать уведомления о письмах.	Now you can change your password, turn on auto-reply and forwarding, and get mail notifications here.
Теперь здесь можно читать письма, менять пароль, включить автоответ и уведомления о письмах.	Now you can read mail, change your password, turn on auto-reply and mail notifications here.
У вас уже есть ящик	You already have a mailbox
Такое имя не подойдёт	This name won't work
Пришлите другое имя — или выберите из предложенных выше.	Send another name or pick one of the suggestions above.
✖ Отмена	✖ Cancel
Не получилось	Something went wrong
✍️ Другой адрес	✍️ Another address
Шаг 2 из 2 · пароль	Step 2 of 2 · password
Пришлите пароль от этого ящика — так видно, что он ваш. Сообщение с паролем я сразу удалю.	Send the password of this mailbox to prove it's yours. I'll delete the message with the password right away.
🙋 Не помню пароль — спросить администратора	🙋 Forgot the password — ask the administrator
🙋 Спросить администратора	🙋 Ask the administrator
⚠️ Удалите сообщение с паролем из чата — у меня не получилось.	⚠️ Delete the message with the password from the chat — I couldn't.
⚠️ Удалите сообщение с паролем из чата.	⚠️ Delete the message with the password from the chat.
Пришлите пароль ещё раз.	Send the password again.
Пароль не подошёл. Осталось	Wrong password. Attempts left:
Автоответ не включён	Auto-reply not turned on
Автоответ включён	Auto-reply is on
Отправители получат ваш текст (не чаще раза в несколько дней каждому).	Senders will get your text (no more than once every few days each).
Пересылка	Forwarding
Неизвестная кнопка	Unknown button
Запрос отправлен администратору	Request sent to the administrator
уже ждёт решения	is already waiting for a decision
Заявка на	Request for
Регистрация только по приглашению	Registration is by invitation only
Выберите домен	Choose a domain
В каком домене нужен ящик?	Which domain do you need a mailbox in?
Шаг 1 из 2 · Имя ящика	Step 1 of 2 · Mailbox name
Выберите готовый адрес или пришлите своё имя латиницей.	Pick a suggested address or send your own name in Latin letters.
Пришлите имя ящика латиницей.	Send the mailbox name in Latin letters.
Пример	Example
Можно: латинские буквы, цифры, точка, дефис.	Allowed: Latin letters, digits, dot, hyphen.
Подпись в письмах — как в MAX. Чтобы другая, пришлите через пробел	Your name in emails is taken from MAX. For a different one, send it after a space
Выбор устарел — начните заново	This choice has expired — start again
Заявка отправлена	Request sent
Администратор уже получил её. Как только одобрит — пришлю сюда логин и пароль.	The administrator has it. Once approved, I'll send the login and password here.
А пока можно посмотреть, как настроить почту.	Meanwhile you can see how to set up mail.
✍️ Другое имя	✍️ Another name
✏️ Другое имя	✏️ Another name
Ящик уже привязан	Mailbox already linked
Привязать свой ящик · шаг 1 из 2	Link your mailbox · step 1 of 2
Пришлите адрес ящика на этом сервере.	Send the address of your mailbox on this server.
Затем я попрошу пароль от него — так видно, что ящик ваш. Один ящик можно привязать только к одному человеку.	Then I'll ask for its password to prove it's yours. A mailbox can be linked to one person only.
Сначала получите ящик	Get a mailbox first
У ящика нет ограничения	The mailbox has no limit
Запрос уже отправлен	Request already sent
Администратор получил его. Повторить можно через	The administrator has it. You can repeat in
Больше места	More space
Сейчас	Now
занято	used
Сколько нужно? Администратор получит запрос и решит.	How much do you need? The administrator will get the request and decide.
Выберите размер больше нынешнего	Choose a size larger than the current one
Просите	Requested
Когда администратор решит, я напишу сюда. А пока можно освободить место — очистить «Корзину» и «Спам».	I'll write here when the administrator decides. Meanwhile you can free up space by emptying Trash and Spam.
Не получилось отправить	Couldn't send
Попробуйте позже.	Try again later.
Администратор проверит, что	The administrator will check that
— ваш ящик. Ответ придёт сюда.	is your mailbox. The answer will come here.
📮 Главная	📮 Home
Сначала получите или привяжите ящик	Get or link a mailbox first
Сводка спама выключена	Spam digest turned off
Включить снова: мини-приложение → «Мой ящик» → «Сводка спама».	To turn it back on: mini app → My mailbox → Spam digest.
Новый пароль ящика?	New mailbox password?
Старый пароль перестанет работать во всех программах и на телефоне — там нужно будет ввести новый.	The old password will stop working in all apps and on your phone — you'll need to enter the new one there.
Забыли пароль? Это и есть восстановление.	Forgot your password? This is how you reset it.
✅ Да, новый пароль	✅ Yes, new password
Кнопка устарела	The button has expired
Новый пароль	New password
Введите его в почтовых программах. Сохраните пароль и удалите это сообщение.	Enter it in your mail apps. Save the password and delete this message.
Пароль не изменён	Password not changed
Пароль приложения	App password
Логин	Login
Пароль	Password
Вставьте его в почтовую программу вместо основного пароля. Отдельный пароль для каждого устройства: потеряли телефон — администратор отключит только его.	Use it in your mail app instead of the main password. One password per device: if you lose your phone, the administrator disables only that one.
Удалите это сообщение, когда настроите программу.	Delete this message once the app is set up.
🔑 Пароль создан	🔑 Password created
Не удалось: у ящика уже 5 паролей приложений	Failed: the mailbox already has 5 app passwords
У ящика уже 5 паролей приложений	The mailbox already has 5 app passwords
🏖️ Автоответ выключен	🏖️ Auto-reply turned off
Текст автоответа	Auto-reply text
Пришлите текст. Пример: Я в отпуске до 10 января, по срочным вопросам —	Send the text. Example: I'm on vacation until January 10; for urgent matters —
Пришлите адреса через запятую — куда пересылать письма (копия останется в ящике).	Send addresses separated by commas — where to forward mail (a copy stays in the mailbox).
— выключить пересылку.	— turn off forwarding.
Профиль почты для iPhone и Mac	Mail profile for iPhone and Mac
Нажмите кнопку и откройте ссылку в	Tap the button and open the link in
(на Mac — в любом браузере).	(on a Mac — in any browser).
iPhone: «Разрешить» → «Настройки» → «Профиль загружен» → «Установить».	iPhone: Allow → Settings → Profile Downloaded → Install.
Mac: откройте скачанный файл → «Системные настройки» → «Профили».	Mac: open the downloaded file → System Settings → Profiles.
Ссылка одноразовая и действует 15 минут. В профиле — отдельный пароль приложения.	The link is single-use and valid for 15 minutes. The profile contains a separate app password.
📲 Установить профиль	📲 Install profile
Ссылка отправлена	Link sent
Панель на сервере выключена — настройте вручную	The panel is off on the server — set up manually
Веб-панель выключена	The web panel is off
Панель	Panel
Ссылка одноразовая и действует 10 минут.	The link is single-use and valid for 10 minutes.
Ваш почтовый ящик готов	Your mailbox is ready
Что дальше	What's next
— пошагово для телефона и компьютера	— step by step for phone and computer
— новые письма будут приходить сюда	— new mail will arrive here
🔒 Сохраните пароль в надёжном месте и удалите это сообщение.	🔒 Save the password somewhere safe and delete this message.
Шаг 2 из 2 · Всё верно?	Step 2 of 2 · Is everything right?
— так будут подписаны письма	— this is how your emails will be signed
без имени	no name
⚡ Ящик создастся сразу — логин и пароль придут сюда.	⚡ The mailbox will be created right away — login and password will come here.
⏳ Заявку подтвердит администратор — логин и пароль придут сюда.	⏳ The administrator will approve the request — login and password will come here.
✅ Создать ящик	✅ Create mailbox
📨 Отправить заявку	📨 Send request
💽 Размер ящика	💽 Mailbox size
Новое письмо	New email
без темы	no subject
Ещё писем в	More emails in
Письмо пока не доставлено	Email not delivered yet
Письмо не доставлено	Email not delivered
Кому	To
Ответ сервера	Server response
📖 Открыть письмо	📖 Open email
🚫 В спам	🚫 To spam
🗑 Удалить	🗑 Delete
Перенесено в «Спам»	Moved to Spam
Перенесено во «Входящие»	Moved to Inbox
Перенесено в «Корзину»	Moved to Trash
Удалено насовсем	Deleted permanently
Ссылка для входа устарела	The sign-in link has expired
Откройте сайт и нажмите «Войти через MAX» ещё раз.	Open the website and click “Sign in with MAX” again.
Начните вход на сайте заново.	Start signing in on the website again.
Вход на сайт почты	Signing in to the mail website
Кто-то — возможно, вы — входит на	Someone (maybe you) is signing in to
через MAX.	with MAX.
Подтвердите, только если это вы сейчас на сайте.	Confirm only if it's you on the website right now.
✅ Да, войти	✅ Yes, sign in
Вход подтверждён	Sign-in confirmed
Вернитесь на сайт — он откроется сам.	Go back to the website — it will open by itself.
Вход отклонён	Sign-in declined
Без вашего подтверждения войти через MAX нельзя — можно ничего не делать.	Nobody can sign in with MAX without your confirmation — no action needed.
⏳ Загружаю…	⏳ Loading…
Загружаю…	Loading…
Готово	Done
✖ Это не я	✖ It wasn't me
из	of
ГБ	GB
МБ	MB
КБ	KB
мин назад	min ago
ч назад	h ago
дн. назад	days ago
только что	just now
— от	— from
BOTEN
)
BOT_TR_JQ='def rxq: gsub("(?<c>[\\\\^$.|?*+()\\[\\]{}])"; "\\\(.c)");
def tr0($D): reduce $D[] as $p (.; if contains($p[0]) then gsub("(?<![А-Яа-яЁёA-Za-z])" + ($p[0] | rxq) + "(?![А-Яа-яЁёA-Za-z])"; $p[1]) else . end);
def trs($D): if type == "string" and test("[А-Яа-яЁё]") then [scan("<(?:i|code)>[\\s\\S]*?</(?:i|code)>|(?:(?!<(?:i|code)>)[\\s\\S])+")] | map(if test("^<(i|code)>") then . else tr0($D) end) | join("") else . end;
([$d | split("\n")[] | split("\t") | select(length == 2)] | sort_by(-(.[0] | length))) as $D | '
# bot_tr СТРОКА — перевод строки (короткие ответы на нажатие)
bot_tr() {
  [[ "$BOT_LANG" == en ]] || { printf '%s' "$1"; return; }
  jq -rn --arg s "$1" --arg d "$BOT_EN" "$BOT_TR_JQ"'$s | trs($D)' 2>/dev/null || printf '%s' "$1"
}
# bot_tr_json JSON — перевод сообщения или кнопок: все поля text и notification
bot_tr_json() {
  [[ "$BOT_LANG" == en && -n "$1" && "$1" != null ]] || { printf '%s' "$1"; return; }
  jq -c --arg d "$BOT_EN" "$BOT_TR_JQ"'walk(if type == "object" then (if (.text | type) == "string" then .text |= trs($D) else . end) | (if (.notification | type) == "string" then .notification |= trs($D) else . end) else . end)' <<<"$1" 2>/dev/null || printf '%s' "$1"
}
# Кнопка смены языка на главном экране пользователя: подпись всегда на другом языке
bot_lang_btn() { if [[ "$(bot_lang_of "$1")" == en ]]; then printf '🌐 Русский|u/lang:ru'; else printf '🌐 English|u/lang:en'; fi; }
bot_lang_row() { kb_row "$(bot_lang_btn "$1")"; }
