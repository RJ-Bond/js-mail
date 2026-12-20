# ============================================================================
# Веб-панель и мини-приложение MAX: https://MAIL_HOSTNAME/js-mail-app/
# Страницу и проверку входа обслуживает контейнер js-mail-hook (тот же, что принимает
# webhook), а запросы выполняет js-mail: systemd следит за папкой запросов.
# ============================================================================
WEB_SVC="/etc/systemd/system/js-mail-web.service"
WEB_PATHU="/etc/systemd/system/js-mail-web.path"
WEB_LOG="/var/log/js-mail-web.log"
web_on() { [[ "${WEB_ON:-0}" == "1" ]]; }
web_url() { printf 'https://%s/js-mail-app/' "$MAIL_HOSTNAME"; }
web_wanted() { [[ "${MAX_HOOK:-0}" == "1" ]] || web_on; }

web_write_app() {
  mkdir -p "$HOOK_DIR/app"
  cat >"$HOOK_DIR/app/index.html.tmp" <<'APPEOF'
@@include ../app/index.html
APPEOF
  # Превью ссылки в мессенджерах (og:…): адрес сайта и домен почты
  local hh="$MAIL_HOSTNAME" dd="${MAIL_DOMAIN:-$MAIL_HOSTNAME}"
  [[ "$hh" =~ ^[A-Za-z0-9.-]+$ ]] || hh=""; [[ "$dd" =~ ^[A-Za-z0-9.-]+$ ]] || dd="$hh"
  sed -i -e "s/__JSM_HOST__/$hh/g" -e "s/__JSM_DOM__/$dd/g" "$HOOK_DIR/app/index.html.tmp"
  mv "$HOOK_DIR/app/index.html.tmp" "$HOOK_DIR/app/index.html"
  web_client_imgs || true
}

# Картинки почтовых программ для «Настройки»: assets/clients/*.webp из репозитория, обновляются раз в неделю.
# Нет картинки — в приложении вместо неё заглушка.
# Картинки самого приложения (assets/app): пустые экраны, «всё в порядке», шапка профиля, превью ссылки.
WEB_IMGS="android-tb android-gmail android-fair iphone-mail iphone-gmail iphone-outlook windows-tb windows-outlook windows-em mac-mail mac-tb mac-outlook web-app web-nc"
WEB_UI_IMGS="empty-inbox.webp empty-trash.webp empty-search.webp offline.webp all-ok.webp prof.webp og.jpg icon-192.png icon-512.png icon-mask.png icon-apple.png mail-hero.jpg mail-code.jpg mail-welcome.jpg mail-bday.jpg"
web_client_imgs() {
  local base="${GITHUB_REPO_URL%/*}/assets" n f ok
  [[ "$base" == https://* ]] || return 0
  mkdir -p "$HOOK_DIR/app/img"
  for n in $(printf 'clients/%s.webp ' $WEB_IMGS) $(printf 'app/%s ' $WEB_UI_IMGS); do
    f="$HOOK_DIR/app/img/${n##*/}"
    [[ -s "$f" && -z "$(find "$f" -mtime +7 2>/dev/null)" ]] && continue
    ok=0
    if curl -fsSL -m 20 --max-filesize 1048576 -o "$f.tmp" "$base/$n" 2>/dev/null; then
      case "$n" in
        *.webp) [[ "$(head -c 12 "$f.tmp" | tail -c 4)" == "WEBP" ]] && ok=1 ;;
        *.jpg) [[ "$(head -c 3 "$f.tmp" | od -An -tx1 | tr -d ' \n')" == "ffd8ff" ]] && ok=1 ;;
        *.png) [[ "$(head -c 4 "$f.tmp" | od -An -tx1 | tr -d ' \n')" == "89504e47" ]] && ok=1 ;;
      esac
    fi
    if (( ok )); then mv -f "$f.tmp" "$f"; else rm -f "$f.tmp"; fi
  done
}

web_units() {
  cat >"$WEB_SVC" <<EOF
[Unit]
Description=JS Mail: запросы веб-панели и мини-приложения MAX
StartLimitIntervalSec=0

[Service]
Type=oneshot
ExecStart=$LINK_PATH web handle
StandardOutput=append:$WEB_LOG
StandardError=append:$WEB_LOG
EOF
  cat >"$WEB_PATHU" <<EOF
[Unit]
Description=JS Mail: ожидание запросов веб-панели

[Path]
PathExistsGlob=$HOOK_DIR/req/*.json
TriggerLimitIntervalSec=1s
TriggerLimitBurst=100

[Install]
WantedBy=multi-user.target
EOF
  mkdir -p "$HOOK_DIR/req" "$HOOK_DIR/resp"
  systemctl daemon-reload
  systemctl enable js-mail-web.path >/dev/null 2>&1 || true
  systemctl restart js-mail-web.path
}

web_selftest() {
  local kopt=()
  [[ "${JS_HOOK_INSECURE:-0}" == "1" ]] && kopt=(-k)
  [[ "$(curl -sS -m 10 "${kopt[@]}" -o /dev/null -w '%{http_code}' --resolve "$MAIL_HOSTNAME:443:127.0.0.1" "$(web_url)" 2>/dev/null)" == "200" ]]
}

# Включение: страница, контейнер, путь в NPM, служба запросов, самопроверка. Ошибка — в stdout
web_enable() {
  local i
  max_configured || { echo "сначала подключите MAX: js-mail notify-setup"; return 1; }
  hook_load
  WEB_ON=1
  web_write_app
  hook_container || { echo "не запустился контейнер $HOOK_NAME (нет образа $NPM_IMAGE?)"; return 1; }
  local e; e=$(npm_hook_location on) || { echo "${e:-не удалось добавить путь в NPM для $MAIL_HOSTNAME}"; return 1; }
  web_units
  for i in 1 2 3 4 5 6 7 8 9 10; do web_selftest && break; sleep 2; done
  web_selftest || { echo "$(web_url) не открывается: нужен действующий сертификат Let's Encrypt для $MAIL_HOSTNAME"; return 1; }
}

web_disable() {
  WEB_ON=0
  systemctl disable --now js-mail-web.path >/dev/null 2>&1 || true
  rm -f "$WEB_SVC" "$WEB_PATHU"; systemctl daemon-reload 2>/dev/null || true
  hook_load
  if [[ "${MAX_HOOK:-0}" == "1" ]]; then
    hook_container >/dev/null 2>&1 || true
  else
    docker rm -f "$HOOK_NAME" >/dev/null 2>&1 || true
    npm_hook_location off >/dev/null 2>&1 || true
  fi
}

# После обновления js-mail и из проверки: свежая страница, контейнер, путь, служба
web_sync() {
  web_on || return 0
  hook_load
  web_write_app
  hook_container >/dev/null 2>&1 || true
  # Блок путей в NPM — всегда по текущей версии (меняется только при отличии, с проверкой nginx -t)
  npm_hook_location on >/dev/null 2>&1 || true
  web_selftest || { sleep 3; npm_hook_location on >/dev/null 2>&1 || true; }
  [[ -f "$WEB_PATHU" ]] || web_units
}

# Панель включается сама один раз, если всё для неё есть (MAX и сертификат)
web_autoenable() {
  [[ -z "${WEB_ON:-}" ]] && max_configured && mail_cert_ok || return 0
  if web_enable >/dev/null 2>&1; then WEB_ON=1; else web_disable; WEB_ON=""; fi
  save_notify
}

# Одноразовая ссылка входа в панель для человека из MAX (10 минут)
web_login_link() {
  local t
  web_on || return 1
  t=$(openssl rand -hex 16)
  mkdir -p "$HOOK_DIR/tokens"
  printf '%s %s\n' "$1" "$(( $(date +%s) + 600 ))" >"$HOOK_DIR/tokens/$t.tmp" && mv "$HOOK_DIR/tokens/$t.tmp" "$HOOK_DIR/tokens/$t"
  printf '%s#t=%s' "$(web_url)" "$t"
}

# web_file_put ИМЯ ТИП (содержимое — stdin) → ссылка на одноразовый файл (15 минут)
web_file_put() {
  local t
  web_on || return 1
  t=$(openssl rand -hex 16)
  mkdir -p "$HOOK_DIR/files"
  cat >"$HOOK_DIR/files/$t.tmp"
  printf '%s\n%s\n' "$2" "$1" >"$HOOK_DIR/files/$t.meta"
  mv "$HOOK_DIR/files/$t.tmp" "$HOOK_DIR/files/$t"
  printf 'https://%s/js-mail-app/f/%s' "$MAIL_HOSTNAME" "$t"
}

# Ссылка на профиль для iPhone/Mac: с новым паролем приложения
profile_link() { # АДРЕС [ИМЯ]
  local sec
  web_on || return 1
  sec=$(mb_app_create "$1" "iPhone/Mac (профиль) $(date '+%d.%m %H:%M')") || return 2
  mobileconfig "$1" "$sec" "${2:-}" | web_file_put "mail-${1%@*}.mobileconfig" "application/x-apple-aspen-config"
}

# Кнопка «Панель»: мини-приложение (если подключено в business.max.ru) или ссылка в браузер
web_button() { # UID → «текст|действие» для kb_row
  web_on || return 1
  if [[ "${WEB_MAXAPP:-0}" == "1" && -n "$(bot_username)" ]]; then printf '📊 Панель|@app'
  else printf '📊 Панель|u/web'; fi
}

