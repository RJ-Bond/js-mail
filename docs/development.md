# Как устроен код JS Mail

Пользователь ставит один файл — `install.sh`: его скачивают `curl … | bash` и `js-mail self-update`.
Править его напрямую не нужно: он **собирается** из модулей в `src/` командой `./build.sh`.

```bash
./build.sh            # собрать install.sh из src/
./build.sh --check    # install.sh совпадает со сборкой? (CI проверяет то же самое)
./tests/check.sh      # сборка, синтаксис bash и JS, LF, повторы функций, ShellCheck
```

Порядок работы: правите файлы в `src/` → `./build.sh` → `./tests/check.sh` → коммит вместе с `install.sh`.

## Структура репозитория

```text
js-mail/
├── install.sh            ← готовый скрипт (собирается, в git — чтобы работал curl | bash)
├── build.sh              ← сборка install.sh из src/
├── src/
│   ├── js-mail.sh        ← порядок модулей: список строк «@@include …»
│   ├── core/             основа: шапка, константы, вывод, общие функции, самоустановка
│   ├── system/           Debian, Docker и UFW, память
│   ├── services/         контейнеры: NPM, Stalwart, Nextcloud AIO, Roundcube
│   ├── install/          установка, параметры, сведения о сервере
│   ├── max/              API мессенджера MAX, пользователи и заявки
│   ├── mail/             ящики, домены, отправка, спам, DMARC, перенос и копирование почты
│   ├── bot/              бот MAX: экраны, кнопки, задания, webhook
│   ├── web/              API мини-приложения и сайта, проверка здоровья для панели
│   ├── app/              мини-приложение: index.html, app.css, app.js (+ части кода в js/)
│   ├── hook/             hook.js — приёмник webhook и веб-запросов (Node в контейнере NPM)
│   ├── net/              релей, DNS reg.ru, смена IP, автонастройка программ и MTA-STS
│   ├── ops/              бэкапы, восстановление, обновления, диагностика, сводки
│   ├── security/         Fail2ban, входы с нового места
│   └── cli/              меню в консоли, регистрация, справка, main
├── tests/check.sh        ← быстрые проверки без сервера
├── tests/web-api.sh      ← API веб-панели на установленном сервере (запускает CI)
├── assets/
│   ├── bot/              картинки-шапки экранов бота (скачиваются сервером из репозитория)
│   ├── clients/          скриншоты почтовых программ для инструкций
│   └── logo.png
├── docs/development.md   ← этот файл
├── .github/workflows/    CI: проверки и полная установка в Debian 13
├── README.md             документация для администратора
└── CHANGELOG.md
```

## Модули

| Папка | Файл | Что внутри |
|---|---|---|
| `core` | `header.sh` | `#!/usr/bin/env bash`, маркер JS-MAIL-SCRIPT, открывающая `{` (скрипт читается целиком до запуска) |
| | `constants.sh` | версия `JS_VERSION`, пути, образы контейнеров, ключи настроек |
| | `ui.sh` | цвета, `log`/`ok`/`warn`/`die`, шаги установки, вопросы `ask`/`confirm` |
| | `common.sh` | загрузка и сохранение настроек, блокировки, общие помощники |
| | `self-install.sh` | копия в `/opt/js-mail`, команда `js-mail`, адрес обновлений |
| `system` | `debian.sh` | пакеты, sysctl, Fail2ban, logrotate, cron |
| | `docker.sh` | Docker, DNS контейнеров, UFW и защита портов Docker |
| | `memory.sh` | проверка памяти и swap |
| `services` | `npm.sh` | Nginx Proxy Manager: контейнер, API, прокси-хосты и сертификаты |
| | `stalwart.sh` | Stalwart: контейнер, настройки, API, DKIM, сертификаты |
| | `nextcloud-aio.sh` | Nextcloud All-in-One: мастер-контейнер |
| | `webmail.sh` | веб-почта: Roundcube или Nextcloud, переключение |
| | `nextcloud-setup.sh` | Nextcloud после первого запуска: приложение «Почта» |
| | `nextcloud-users.sh` | пользователи, место и пароли Nextcloud |
| `install` | `install.sh` | сбор параметров, `do_install`, `js-mail info`, DNS-шпаргалка |
| `max` | `api.sh` | отправка в MAX, тихие часы, кнопки `kb`/`kb_row`, разметка `mx_msg` |
| | `users.sh` | пользователи MAX: свой ящик через бота, заявки, приглашения |
| `mail` | `mailbox.sh` | `js-mail mailbox …`: создать, пароль, псевдонимы, квота, пересылка, автоответ |
| | `app-passwords.sh`, `quota.sh` | пароли приложений; заполнение ящиков и письма владельцам |
| | `domains.sh`, `postmaster.sh` | почтовые домены; адрес postmaster@ для отчётов |
| | `send-control.sh`, `stats.sh` | запрет отправки, автостоп рассылки; статистика писем |
| | `scheduled.sh`, `contacts.sh`, `folders.sh` | отложенные письма; подсказки адресов; папки и приветственное письмо |
| | `watch.sh`, `bounces.sh`, `spam-digest.sh` | уведомления о новых письмах, недоставки, сводка спама |
| | `spam-learn.sh`, `dmarc.sh`, `blacklists.sh` | обучение спам-фильтра, отчёты DMARC, спам-листы |
| | `test-send.sh`, `weekly-test.sh` | тест доставки (port25, Яндекс, Mail.ru) |
| | `copy.sh`, `rename.sh`, `migrate.sh` | копирование между ящиками, смена адреса, перенос из другой почты (imapsync) |
| | `client-help.sh` | инструкции для почтовых программ, профиль iPhone/Mac |
| `bot` | `core.sh` | служба бота, ответы на нажатия, картинки-шапки |
| | `screens.sh`, `screens-nc.sh` | навигация («Панель › Почта › Ящики») и экраны администратора |
| | `jobs.sh` | долгие действия отдельными заданиями, ход «⏳», итоги |
| | `actions.sh` | обработка кнопок администратора (`bot_action`) |
| | `handle.sh` | входящие события: сообщения, новые люди |
| | `user.sh`, `admin-users.sh` | кнопки пользователей (`u/…`); экраны пользователей и приглашений |
| | `webhook.sh` | приёмник webhook (контейнер `js-mail-hook`, включает `hook/hook.js`) и главный цикл бота `bot_run` |
| `web` | `panel.sh` | запись мини-приложения (включает `app/index.html`), службы веб-панели |
| | `api.sh` | обработка запросов панели: что можно администратору и пользователю |
| | `mail.sh`, `compose.sh`, `news.sh` | письма и папки; отправка писем; новости |
| | `site.sh` | сайт без MAX: вход паролем ящика и через MAX |
| | `profile.sh` | профиль: дата рождения, часовой пояс, запасной адрес и «Забыли пароль?», фото из MAX, статистика, дни рождения |
| | `health.sh` | проверка по разделам, лента событий, как исправить |
| `app` | `index.html` | разметка; вставляет `app.css` и `app.js` |
| | `app.css` | стили мини-приложения |
| | `app.js` | список частей кода по порядку (`@@include js/…`) |
| | `js/NN-*.js` | код по разделам: основа, шторки, значки, «Обзор», «Мой ящик», профиль, меню, вход… Части склеиваются в одну область видимости; порядок задают номера в `app.js`, синтаксис `tests/check.sh` проверяет по склеенному |
| `hook` | `hook.js` | проверка подписи MAX, одноразовые ссылки, очередь запросов |
| `net` | `relay.sh`, `ddns-regru.sh`, `ip-watch.sh` | SMTP-релей; DNS в reg.ru; смена внешнего IP |
| | `mtasts.sh` | автонастройка программ, MTA-STS и отчёты TLS |
| `ops` | `health.sh` | `js-mail health`: все проверки и оповещения |
| | `backup.sh`, `restore.sh`, `updates.sh` | бэкапы restic, восстановление, обновления и откат |
| | `report.sh`, `report-month.sh`, `monitor.sh` | сводки в MAX; внешний мониторинг |
| | `load.sh`, `disk-forecast.sh` | загрузка сервера, прогноз диска |
| `security` | `fail2ban.sh`, `logins.sh` | Fail2ban для Nextcloud; входы в ящики с нового места |
| `cli` | `menu.sh` | экран состояния и подменю консоли |
| | `registration.sh` | `js-mail selfreg`, `invite`, `users` |
| | `main.sh` | главное меню, `usage`, `main` и закрывающая `}` |

## Правила

- **Порядок** в `src/js-mail.sh` важен для команд верхнего уровня (переменные, `main "$@"` в конце). Функцию можно положить в любой модуль: bash видит все функции до запуска `main`.
- **`@@include путь`** — строка целиком, путь от папки текущего файла. Так в `web/panel.sh` встраивается `app/index.html`, а в него — `app.css` и `app.js`, а в `app.js` — части из `app/js/`.
- **Имена функций** не должны повторяться — иначе последняя молча заменит первую (`tests/check.sh` следит).
- **Окончания строк** — только LF; `CHANGELOG.md` — CRLF.
- **Версия** — `JS_VERSION` в `src/core/constants.sh`; раздел `## X.Y.Z` в `CHANGELOG.md` обязателен (CI проверяет).
- **Шапки бота** — `assets/bot/<экран>.jpg`, 1200×400; список экранов — `BOT_IMGS`.
