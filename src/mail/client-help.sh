# ============================================================================
# Инструкции по настройке почты и профиль для iPhone/Mac
# ============================================================================
help_text() { # ПЛАТФОРМА [АДРЕС] → сообщение
  local p="$1" a="${2:-}" icon title
  local -a L=()
  local login="${a:-ваш полный адрес}" tb="https://www.thunderbird.net/ru/"
  case "$p" in
    android) icon="🤖"; title="Почта на Android"
      L=("<b>1.</b> Установите <a href=\"https://play.google.com/store/apps/details?id=net.thunderbird.android\">Thunderbird</a> из Google Play — бесплатно и без рекламы. Нет Google Play — <a href=\"https://f-droid.org/packages/net.thunderbird.android/\">F-Droid</a>."
         "<b>2.</b> «Добавить учётную запись» → адрес и пароль → «Далее». Серверы обычно подставятся сами; если программа спросит — кнопка «⚙️ Настройки серверов»."
         "" "Подойдёт и другая программа с IMAP, например Gmail: «Добавить аккаунт» → «Другой».") ;;
    iphone) icon="🍏"; title="Почта на iPhone и iPad"
      L=("<b>Быстрее всего — профилем:</b> кнопка «📲 Профиль для iPhone» → ссылку откройте в <b>Safari</b> → «Разрешить» → «Настройки» → «Профиль загружен» → «Установить». Почта настроится сама."
         "" "<b>Вручную:</b> «Настройки» → «Приложения» → «Почта» → «Учётные записи» → «Новая учётная запись» → «Другое» → «Новая учётная запись»."
         "Имя, адрес и пароль → «Далее» → IMAP. Сервер входящей и исходящей почты — <code>$(h "$MAIL_HOSTNAME")</code>, имя пользователя — <code>$(h "$login")</code>.") ;;
    windows) icon="🪟"; title="Почта на Windows"
      L=("<b>1.</b> Скачайте и установите <a href=\"$tb\">Thunderbird</a>."
         "<b>2.</b> При первом запуске: имя, адрес и пароль → «Продолжить» — серверы найдутся сами → «Готово»."
         "" "<b>Outlook:</b> «Файл» → «Добавить учётную запись» → адрес → «Дополнительные параметры» → «Настроить учётную запись вручную» → IMAP, данные — кнопка «⚙️ Настройки серверов».") ;;
    mac) icon="🍎"; title="Почта на Mac"
      L=("<b>Встроенная «Почта»:</b> «Почта» → «Добавить учётную запись» → «Другая учётная запись «Почты»» → имя, адрес и пароль → «Войти». Если спросит серверы — <code>$(h "$MAIL_HOSTNAME")</code> для входящей и исходящей почты."
         "" "Можно и профилем: кнопка «📲 Профиль для iPhone» работает и на Mac — файл откройте двойным щелчком, затем «Системные настройки» → «Профили»."
         "Или <a href=\"$tb\">Thunderbird</a> — как на Windows.") ;;
    web) icon="🌐"; title="Веб-почта"
      if nc_ready; then
        L=("Откройте <a href=\"https://$NC_DOMAIN\">$(h "$NC_DOMAIN")</a> в браузере — на компьютере или телефоне."
           "Логин — <code>$(h "$login")</code>, пароль — пароль ящика. Почта — в приложении «Почта» (значок конверта); там же файлы, календарь и контакты.")
      else
        L=("Веб-почта на этом сервере не настроена — пользуйтесь почтовой программой.")
      fi ;;
    servers) icon="⚙️"; title="Настройки серверов"
      L=("👤 Логин: <code>$(h "$login")</code> (адрес целиком)"
         "🔐 Пароль: пароль ящика или пароль приложения"
         "📥 Входящие, IMAP: <code>$(h "$MAIL_HOSTNAME")</code> · порт <b>993</b> · SSL/TLS"
         "📤 Исходящие, SMTP: <code>$(h "$MAIL_HOSTNAME")</code> · порт <b>465</b> · SSL/TLS"
         "     или порт 587 · STARTTLS; вход с тем же логином и паролем"
         "     через VPN не отправляет — порт <b>$SMTP_ALT_PORT</b> · SSL/TLS"
         "" "💡 Для каждой программы лучше завести отдельный пароль приложения («🔑 Пароль приложения» в «Мой ящик»): потеряли телефон — отключите только его пароль.") ;;
    *) return 1 ;;
  esac
  mx_msg "$icon" "$title" "${L[@]}"
}

# mobileconfig АДРЕС ПАРОЛЬ [ИМЯ] — профиль настройки почты для iPhone, iPad и Mac
mobileconfig() {
  local a="$1" p="$2" nm="${3:-$1}" u1 u2 id
  u1=$(tr 'a-z' 'A-Z' </proc/sys/kernel/random/uuid); u2=$(tr 'a-z' 'A-Z' </proc/sys/kernel/random/uuid)
  id="ru.js-mail.$(tr -c 'A-Za-z0-9.-' '-' <<<"$MAIL_HOSTNAME.${a/@/.}" | sed 's/-*$//')"
  cat <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>PayloadContent</key>
  <array>
    <dict>
      <key>EmailAccountDescription</key><string>$(h "$a")</string>
      <key>EmailAccountName</key><string>$(h "$nm")</string>
      <key>EmailAccountType</key><string>EmailTypeIMAP</string>
      <key>EmailAddress</key><string>$(h "$a")</string>
      <key>IncomingMailServerAuthentication</key><string>EmailAuthPassword</string>
      <key>IncomingMailServerHostName</key><string>$MAIL_HOSTNAME</string>
      <key>IncomingMailServerPortNumber</key><integer>993</integer>
      <key>IncomingMailServerUseSSL</key><true/>
      <key>IncomingMailServerUsername</key><string>$(h "$a")</string>
      <key>IncomingPassword</key><string>$(h "$p")</string>
      <key>OutgoingMailServerAuthentication</key><string>EmailAuthPassword</string>
      <key>OutgoingMailServerHostName</key><string>$MAIL_HOSTNAME</string>
      <key>OutgoingMailServerPortNumber</key><integer>465</integer>
      <key>OutgoingMailServerUseSSL</key><true/>
      <key>OutgoingMailServerUsername</key><string>$(h "$a")</string>
      <key>OutgoingPasswordSameAsIncomingPassword</key><true/>
      <key>PayloadDisplayName</key><string>Почта $(h "$a")</string>
      <key>PayloadIdentifier</key><string>$id.mail</string>
      <key>PayloadType</key><string>com.apple.mail.managed</string>
      <key>PayloadUUID</key><string>$u1</string>
      <key>PayloadVersion</key><integer>1</integer>
    </dict>
$(mobileconfig_dav "$a" "$p" "$id")
  </array>
  <key>PayloadDescription</key><string>Настройка почты $(h "$a") (сервер $MAIL_HOSTNAME)</string>
  <key>PayloadDisplayName</key><string>Почта $(h "$a")</string>
  <key>PayloadIdentifier</key><string>$id</string>
  <key>PayloadOrganization</key><string>$(h "$(brand_name "$MAIL_HOSTNAME")")</string>
  <key>PayloadRemovalDisallowed</key><false/>
  <key>PayloadType</key><string>Configuration</string>
  <key>PayloadUUID</key><string>$u2</string>
  <key>PayloadVersion</key><integer>1</integer>
</dict>
</plist>
EOF
}

# Календарь и контакты почтового сервера (CalDAV/CardDAV Stalwart) — в тот же профиль.
# При веб-почте Nextcloud календари живут в облаке, тогда не добавляем, чтобы не было двух.
mobileconfig_dav() { # АДРЕС ПАРОЛЬ ID
  if wm_ready 2>/dev/null && ! wm_rc; then return 0; fi
  local k t n u
  for k in cal card; do
    u=$(tr 'a-z' 'A-Z' </proc/sys/kernel/random/uuid)
    if [[ "$k" == cal ]]; then t=CalDAV; n="Календарь"; else t=CardDAV; n="Контакты"; fi
    cat <<EOF
    <dict>
      <key>${t}AccountDescription</key><string>$n $(h "$1")</string>
      <key>${t}HostName</key><string>$MAIL_HOSTNAME</string>
      <key>${t}Port</key><integer>443</integer>
      <key>${t}PrincipalURL</key><string>https://$MAIL_HOSTNAME/dav/$k/$(h "$1")/</string>
      <key>${t}UseSSL</key><true/>
      <key>${t}Username</key><string>$(h "$1")</string>
      <key>${t}Password</key><string>$(h "$2")</string>
      <key>PayloadDisplayName</key><string>$n $(h "$1")</string>
      <key>PayloadIdentifier</key><string>$3.$k</string>
      <key>PayloadType</key><string>com.apple.${t,,}.account</string>
      <key>PayloadUUID</key><string>$u</string>
      <key>PayloadVersion</key><integer>1</integer>
    </dict>
EOF
  done
}

# mb_app_create АДРЕС НАЗВАНИЕ — новый пароль приложения (печатает его)
mb_app_create() {
  local id out
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || return 1
  out=$(jm "$(jq -cn --arg a "$id" --arg d "$2" '[["x:AppPassword/set", {accountId: $a, create: {p: {description: $d}}}, "0"]]')" 2>/dev/null) || return 1
  jq -er '.methodResponses[0][1].created.p.secret // empty' <<<"$out"
}

