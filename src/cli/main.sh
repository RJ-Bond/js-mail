delivery_submenu() {
  local c
  SUBMENU_BACK=0
  printf '\n📡 Доставка и сеть\n'
  printf '  1) 📤 SMTP-релей: настроить (порт 25 закрыт / нет PTR)\n'
  printf '  2) 📤 SMTP-релей: состояние и проверка входа\n'
  printf '  3) 📤 SMTP-релей: отключить\n'
  printf '  4) 🔄 Автообновление DNS в reg.ru: настроить\n'
  printf '  5) 🔄 Автообновление DNS: обновить сейчас / отключить\n'
  printf '  6) 🛰️  Внешний мониторинг (healthchecks.io / Uptime Kuma)\n'
  printf '  7) 🧰 Порты и проброс на роутере\n'
  printf '  8) 🪄 Автонастройка почтовых программ и MTA-STS\n'
  printf '  0) ↩️  Назад\n'
  read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
  case "$c" in
    1) run_action do_relay setup ;;
    2) run_action do_relay status; if relay_configured; then run_action do_relay test; fi ;;
    3) run_action do_relay off ;;
    4) run_action do_ddns setup ;;
    5) run_action do_ddns status
       if ddns_configured; then
         read -r -p "r — обновить сейчас, off — отключить, Enter — назад: " c </dev/tty || c=""
         case "$c" in r|R) run_action do_ddns run ;; off) run_action do_ddns off ;; esac
       fi ;;
    6) run_action do_monitor setup ;;
    7) run_action do_ports ;;
    8) run_action do_clients status ;;
    *) SUBMENU_BACK=1 ;;
  esac
}

menu() {
  has_tty || die "Меню требует терминала. Команды: js-mail help"
  local choice
  while true; do
    draw_dashboard
    read -r -p "Выберите пункт: " choice </dev/tty || exit 0
    case "$choice" in
      1|m|M) mailbox_submenu; if [[ $SUBMENU_BACK -eq 1 ]]; then continue; fi ;;
      2) domain_submenu; if [[ $SUBMENU_BACK -eq 1 ]]; then continue; fi ;;
      3) run_action do_migrate ;;
      4) run_action do_test_send ;;
      5|h|H) run_action do_health ;;
      6|i|I) run_action do_info ;;
      7) run_action do_unban ;;
      8) reports_submenu; if [[ $SUBMENU_BACK -eq 1 ]]; then continue; fi ;;
      18|n|N) if wm_rc; then roundcube_submenu; else nextcloud_submenu; fi; if [[ $SUBMENU_BACK -eq 1 ]]; then continue; fi ;;
      9) delivery_submenu; if [[ $SUBMENU_BACK -eq 1 ]]; then continue; fi ;;
      10) notify_submenu; if [[ $SUBMENU_BACK -eq 1 ]]; then continue; fi ;;
      11) backup_submenu; if [[ $SUBMENU_BACK -eq 1 ]]; then continue; fi ;;
      12) run_action do_restore ;;
      13|u|U) run_action do_update ;;
      14|s|S) run_action do_self_update
          if [[ $ACTION_RC -eq 0 ]]; then pause; plain_filter_off; exec "$SELF_PATH"; fi ;;
      15) run_action do_rollback ;;
      17) autoupdate_submenu; if [[ $SUBMENU_BACK -eq 1 ]]; then continue; fi ;;
      16) run_action do_install ;;
      99) run_action do_uninstall
          if [[ ! -e "$LINK_PATH" ]]; then exit 0; fi ;;
      0|q|Q) printf 'До встречи!\n'; exit 0 ;;
      "") continue ;;
      *) warn "Нет такого пункта." ;;
    esac
    pause
  done
}

do_theme() (
  case "${1:-}" in
    auto|plain|color)
      printf '%s\n' "$1" >"$BASE_DIR/theme"
      case "$1" in
        auto)  ok "Оформление: авто — в текстовой консоли (TERM=linux) без эмодзи, иначе цветное." ;;
        plain) ok "Оформление: простое, без эмодзи." ;;
        color) ok "Оформление: цветное с эмодзи." ;;
      esac ;;
    "") note "Сейчас: $(cat "$BASE_DIR/theme" 2>/dev/null || echo auto) (TERM=${TERM:-?}). Сменить: js-mail theme auto|plain|color" ;;
    *) die "Использование: js-mail theme auto|plain|color" ;;
  esac
)

usage() {
  cat <<EOF
js-mail $JS_VERSION — управление почтой и облаком

Использование: sudo js-mail [команда]
  (без команды)    интерактивное меню
  install          полная установка
  info             адреса, пароли, DNS-записи
  dns              только таблица DNS-записей с проверкой
  ports [mikrotik] какие порты (TCP/UDP) открыть на роутере; mikrotik — готовые команды (hairpin NAT)
  domain list|add|remove <домен>   почтовые домены
  webmail [status]   настроить веб-почту (Nextcloud — приложение «Почта», или Roundcube)
  webmail roundcube|nextcloud [домен]   сменить веб-почту: лёгкий Roundcube или Nextcloud (с бэкапом)
  report           сводка (ящики, диск, бэкапы, SSL, проблемы) — в MAX и на экран
  report month [ГГГГ-ММ]   отчёт за месяц: письма, спам, рост ящиков и диска, атаки
  dmarc [дней]     отчёты DMARC: кто отправлял письма от имени ваших доменов
  send-limit [N|off]   порог «подозрительной рассылки»: писем в час с одного ящика (по умолчанию 100)
  send-limit auto on|off   автостоп: сразу запрещать отправку с ящика, превысившего порог (по умолчанию вкл.)
  blacklist        проверить IP сервера и домены по спам-листам (со ссылками на удаление)
  nextcloud [status | passwd|disable|enable <польз.> | apps [update]]   пользователи и приложения Nextcloud
  unban [IP]       снять блокировку IP (Stalwart и Fail2ban)
  mailbox list|add|passwd|alias|quota|forward|vacation|apppass|send|del ...   почтовые ящики
                   (alias <ящик> add|del <псевдоним>, quota <ящик> <ГБ>,
                    copy <откуда> <куда> [--move] [--merge] | status, rename <ящик> <новый адрес|@домен>,
                    forward <ящик> <куда>|off [copy|move], vacation <ящик> on "текст" [ГГГГ-ММ-ДД]|off)
  maillog [ящик] [часов]   журнал писем: принято, отклонено и почему, спам, доставка
  spam [ящик] [часов]      что попало в «Спам» (по умолчанию за сутки, все ящики)
  spam allow <ящик|all> <адрес|@домен>   не спам: доверять отправителю, вернуть его письма
  test-send [адрес [домен]]  тест доставки: без адреса — Яндекс, Mail.ru и Gmail (письмо не отправляется), с адресом — тестовое письмо с каждого домена (или с указанного);
                     port25 — письмо в port25.com с отчётом SPF/DKIM
  test-ru [домен]    доставка в Яндекс, Mail.ru и Gmail: разговор с их серверами без отправки письма, PTR, SPF, DKIM, DMARC
  relay setup|status|test|off   SMTP-релей для исходящей почты (порт 25 закрыт / нет PTR)
  backup-mx [ИМЯ|off]  резервный MX (приоритет 20): записи DNS и проверка; без аргумента — состояние
  ddns setup|run|status|off     автообновление A-записей в reg.ru при смене IP
  monitor setup|<URL>|test|off  внешний мониторинг (healthchecks.io, Uptime Kuma)
  notify-setup [токен]  настройка оповещений MAX
  notify-test      пример оформленного сообщения в MAX
  backup-setup     настройка S3 и расписания
  backup           бэкап в S3 прямо сейчас
  backup-check     проверка целостности бэкапов и пробное восстановление
  antivirus [on|off|status]   проверка вложений ClamAV (по желанию; нужно от 3 ГБ памяти)
  backup-lock      защита копий от удаления: on ДНЕЙ, off, recover ДАТА (вернуть стёртое)
  restore-drill    репетиция: почта из последнего снимка поднимается временно, отчёт в MAX (cron — 3-го числа)
  restore          восстановление из S3
  migrate [status|stop]   перенос писем (imapsync) в фоне; ход переноса; остановить
  update [--no-backup]  бэкап, затем обновление контейнеров и сертификатов (с автооткатом)
  rollback         вернуть NPM и Stalwart к версиям до последнего update
  self-update      обновление самого js-mail
  self-rollback    вернуть предыдущую версию js-mail (после неудачного обновления)
  box-restore АДРЕС СНИМОК  письма ящика из бэкапа — в папку «Восстановлено ДД.ММ.ГГГГ»
  autoupdate on|off|status | containers on|off | reboot on|off   автообновление: JS Mail ночью, контейнеры по воскресеньям, перезагрузка
  notify-width [N]        ширина сообщений MAX: длина линии под заголовком (0 — без линии)
  notify-quiet [23-8|off] тихие часы: несрочные сообщения MAX без звука
  notify-mail list|add|del <ящик>   сообщать в MAX о новых письмах ящика
  bot on|off|status|claim|remove <id>   бот MAX с кнопками (только администраторам)
  selfreg open|on|off|status | quota <ГБ> | domains <домены>   ящики через бота MAX: сразу / по заявке / закрыто
  invite [list] | add [домен[,домен]|all] [человек] [дней] | del <код>   приглашения: ящик через бота сразу
  users [list] | requests | approve|reject <id> | unlink <адрес|id>   пользователи MAX, заявки на ящики
  web on|off|status|link|maxapp on|off   веб-панель и мини-приложение MAX
  web 2fa АДРЕС [off]       второй фактор входа на сайт: состояние или сброс
  reboot [--yes]          перезагрузить сервер (с сообщением в MAX до и после)
  move [dns|cancel]       переезд на другой сервер: последний бэкап, команда для нового сервера, DNS по шагам
  data [check|list|migrate]   файлы данных JS Mail: проверка формата и прав, миграции между версиями
  os-update [--check]     обновить пакеты Debian (или только проверить, что ждёт и нужна ли перезагрузка)
  status-page [maint ТЕКСТ|done|off|on]  публичная страница состояния: «идут работы», скрыть, показать
  clients [certs | mta-sts enforce|testing]   автонастройка почтовых программ и MTA-STS: проверка и записи DNS
  sync-certs       передать SSL-сертификат из NPM в Stalwart
  mail-autoclean   удалить старые письма из «Корзины» и «Спама» в ящиках, где включена автоочистка (cron — ночью)
  security         проверка безопасности сервера; security fix КЛЮЧ — исправить пункт
  sys-watch        сторож сервера: новые пользователи, ключи SSH, задания, входы — в MAX (cron)
  web-watch        сторож панели: проверить её адреса, починить пути в NPM, при сбое — сообщение в MAX (cron — раз в 5 минут)
  dkim [status | new|activate|cancel <домен>]   смена ключей подписи DKIM в два шага: новые ключи → записи в DNS → переключение
  ssl [renew [домен]]  сертификаты Let's Encrypt: сроки; продлить сейчас
  npm-login        js-mail не входит в NPM (пароль меняли в NPM) — запомнить новый
  health [--full|--cron]  диагностика (--full — все проверки, а не только итоги разделов)
  theme auto|plain|color   оформление: plain — без эмодзи (для текстовой консоли)
  uninstall        удаление js-mail (с сохранением данных или полностью)
EOF
}

main() {
  local cmd="${1:-menu}"
  case "$cmd" in
    help|-h|--help) usage; return 0 ;;
  esac
  require_root
  bootstrap_deps
  load_env
  ensure_self_installed "$@"
  post_update_check "$cmd"
  theme_detect
  plain_filter_on
  case "$cmd" in
    menu)         menu ;;
    install)      do_install ;;
    info)         do_info ;;
    dns)          do_dns ;;
    ports)        do_ports "${2:-}" ;;
    domain)       do_domain "${2:-list}" "${3:-}" ;;
    webmail)      shift; do_webmail "$@" ;;
    report)       if [[ "${2:-}" == "month" ]]; then report_month "${3:-}"; else do_report; fi ;;
    dmarc)        do_dmarc "${2:-7}" ;;
    send-limit)   do_send_limit "${2:-}" "${3:-}" ;;
    blacklist|rbl) do_rbl ;;
    nextcloud|nc) shift; do_nextcloud "$@" ;;
    unban)        do_unban "${2:-}" ;;
    notify-setup) do_notify_setup "${2:-}" ;;
    notify-test)  do_notify_test ;;
    notify-width) do_notify_width "${2:-}" ;;
    notify-quiet) do_notify_quiet "${2:-}" ;;
    notify-mail)  do_notify_mail "${2:-list}" "${3:-}" ;;
    bot)          shift; do_bot "$@" ;;
    selfreg)      shift; do_selfreg "$@" ;;
    invite)       shift; do_invite "$@" ;;
    users)        shift; do_users "$@" ;;
    web)          shift; do_web "$@" ;;
    copy-run)     mb_copy_run "${2:-}" ;;
    mailbox|mb)   shift; do_mailbox "$@" ;;
    test-send)    if [[ "${2:-}" == "--auto" ]]; then delivery_autotest; else do_test_send "${2:-}" "${3:-}"; fi ;;
    test-ru)      do_test_ru "${2:-}" ;;
    maillog|log)  do_maillog "${2:-}" "${3:-}" ;;
    spam)         shift; do_spam "$@" ;;
    relay)        do_relay "${2:-status}" ;;
    backup-mx)    do_backup_mx "${2:-status}" ;;
    ddns)         do_ddns "${2:-status}" ;;
    monitor)      do_monitor "${2:-status}" ;;
    backup-setup) do_backup_setup ;;
    backup)       do_backup ;;
    backup-check) do_backup_check ;;
    restore-drill) do_restore_drill "${2:-}" ;;
    backup-lock)  do_backup_lock "${2:-status}" "${3:-}" ;;
    antivirus)    require_root; do_antivirus "${2:-status}" "${3:-}" ;;
    restore)      do_restore ;;
    move)         do_move "${2:-}" ;;
    data)         do_data "${2:-}" "${3:-}" ;;
    migrate)      case "${2:-}" in
                    status) migrate_status ;;
                    stop)   migrate_stop ;;
                    *)      do_migrate ;;
                  esac ;;
    migrate-run)  do_migrate_run "${2:-}" ;;
    update)       do_update "${2:-}" ;;
    rollback)     do_rollback ;;
    uninstall)    do_uninstall ;;
    self-update)  do_self_update ;;
    self-rollback) do_self_rollback ;;
    box-restore)  require_root; [[ -n "${2:-}" && -n "${3:-}" ]] || die "Использование: js-mail box-restore АДРЕС СНИМОК"
                  box_restore_run "$2" "$3" || { cat "$BOX_RESTORE_STATE" 2>/dev/null | jq -r '.msg // empty' >&2; exit 1; }
                  jq -r '.msg // empty' "$BOX_RESTORE_STATE" ;;
    post-update)  do_post_update ;;
    sync-certs)   cmd_sync_certs ;;
    mail-autoclean) require_root; do_mail_autoclean ;;
    web-watch)    require_root; web_watch ;;
    sys-watch)    require_root; do_sys_watch ;;
    security)     shift; do_security "$@" ;;
    dkim)         require_root; do_dkim "${2:-status}" "${3:-}" "${4:-}" ;;
    ssl)          cmd_ssl "${2:-list}" "${3:-}" ;;
    theme)        do_theme "${2:-}" ;;
    autoupdate)   do_autoupdate "${2:-status}" "${3:-}" ;;
    reboot)       do_reboot "${2:-}" ;;
    os-update)    do_os_update "${2:-}" ;;
    status-page)  shift; do_status_page "$@" ;;
    clients)      do_clients "${2:-status}" "${3:-}" ;;
    health)       do_health "${2:-}" ;;
    npm-login)    acquire_lock; do_npm_login ;;
    *)            usage; return 1 ;;
  esac
}

main "$@" </dev/null
exit $?
}
