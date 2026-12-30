# ============================================================================
# Веб-панель и мини-приложение MAX: https://MAIL_HOSTNAME/js-mail-app/
# Страницу и проверку входа обслуживает контейнер js-mail-hook (тот же, что принимает
# webhook), а запросы выполняет js-mail: постоянная служба js-mail-web ждёт файлы в папке запросов.
# ============================================================================
WEB_SVC="/etc/systemd/system/js-mail-web.service"
WEB_PATHU="/etc/systemd/system/js-mail-web.path"
WEB_LOG="/var/log/js-mail-web.log"
web_on() { [[ "${WEB_ON:-0}" == "1" ]]; }
# Адрес панели для людей: свой (js-mail web host mail.example.ru) или путь на почтовом сервере.
# web_app_url работает всегда: им проверяем панель и его указываем в настройках мини-приложения MAX
web_app_url() { printf 'https://%s/js-mail-app/' "$MAIL_HOSTNAME"; }
web_url() { if [[ -n "${WEB_HOST:-}" ]]; then printf 'https://%s/' "$WEB_HOST"; else web_app_url; fi; }
web_wanted() { [[ "${MAX_HOOK:-0}" == "1" ]] || web_on; }

web_write_app() {
  mkdir -p "$HOOK_DIR/app"
  cat >"$HOOK_DIR/app/index.html.tmp" <<'APPEOF'
@@include ../app/index.html
APPEOF
  # Превью ссылки в мессенджерах (og:…): адрес сайта и домен почты
  local hh="$MAIL_HOSTNAME" dd="${MAIL_DOMAIN:-$MAIL_HOSTNAME}"
  [[ "$hh" =~ ^[A-Za-z0-9.-]+$ ]] || hh=""; [[ "$dd" =~ ^[A-Za-z0-9.-]+$ ]] || dd="$hh"
  # Строки, где только комментарий, браузеру не нужны: страница легче на десятую часть (tests/ui/run.mjs убирает их так же)
  sed -i -e '/^[[:space:]]*\/\/ /d' -e '/^[[:space:]]*\/\*[^*]*\*\/[[:space:]]*$/d' \
    -e "s/__JSM_HOST__/$hh/g" -e "s/__JSM_DOM__/$dd/g" "$HOOK_DIR/app/index.html.tmp"
  mv "$HOOK_DIR/app/index.html.tmp" "$HOOK_DIR/app/index.html"
  # https://почта/.well-known/security.txt (RFC 9116): куда сообщить об уязвимости. Срок (Expires)
  # приёмник дописывает сам при каждом запросе — файл не «протухает» без обновлений
  [[ -z "$hh" ]] || printf '%s\n' "Contact: mailto:postmaster@$dd" "Preferred-Languages: ru, en" \
    "Canonical: https://$hh/.well-known/security.txt" "Policy: https://$hh/js-mail-app/?v=privacy" >"$HOOK_DIR/app/security.txt"
  web_client_imgs || true
}

# Картинки почтовых программ для «Настройки»: assets/clients/*.webp из репозитория, обновляются раз в неделю.
# Нет картинки — в приложении вместо неё заглушка.
# Картинки самого приложения (assets/app): пустые экраны, «всё в порядке», шапка профиля, превью ссылки.
WEB_IMGS="android-tb android-gmail android-fair iphone-mail iphone-canary iphone-spark iphone-gmail iphone-outlook windows-tb windows-outlook windows-em mac-mail mac-tb mac-outlook web-app web-nc"
WEB_UI_IMGS="empty-inbox.webp empty-trash.webp empty-search.webp empty-rules.webp empty-news.webp empty-boxes.webp empty-backup.webp empty-notif.webp empty-stats.webp offline.webp all-ok.webp prof.webp og.jpg icon-192.png icon-512.png icon-mask.png icon-apple.png font-nunito-cyr.woff2 font-nunito-lat.woff2 font-literata-cyr.woff2 font-literata-lat.woff2 mail-hero.jpg mail-code.jpg mail-welcome.jpg mail-bday.jpg"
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
        *.woff2) [[ "$(head -c 4 "$f.tmp")" == "wOF2" ]] && ok=1 ;;
        *.png) [[ "$(head -c 4 "$f.tmp" | od -An -tx1 | tr -d ' \n')" == "89504e47" ]] && ok=1 ;;
      esac
    fi
    if (( ok )); then mv -f "$f.tmp" "$f"; else rm -f "$f.tmp"; fi
  done
}

web_units() {
  # Раньше: служба на каждый пакет запросов по сигналу .path (запуск js-mail — 0,3–0,8 с на пакет).
  # Теперь служба работает всё время и отвечает сразу; обновление js-mail её перезапускает.
  systemctl disable --now js-mail-web.path >/dev/null 2>&1 || true
  rm -f "$WEB_PATHU"
  cat >"$WEB_SVC" <<EOF
[Unit]
Description=JS Mail: запросы веб-панели и мини-приложения MAX
After=network-online.target docker.service
StartLimitIntervalSec=0

[Service]
Type=simple
ExecStart=$LINK_PATH web serve
Restart=always
RestartSec=1
Nice=-2
StandardOutput=append:$WEB_LOG
StandardError=append:$WEB_LOG

[Install]
WantedBy=multi-user.target
EOF
  mkdir -p "$HOOK_DIR/req" "$HOOK_DIR/resp"
  systemctl daemon-reload
  systemctl enable js-mail-web.service >/dev/null 2>&1 || true
  systemctl restart js-mail-web.service
}
web_svc_ok() { systemctl is-active --quiet js-mail-web.service; }

web_selftest() {
  local kopt=()
  [[ "${JS_HOOK_INSECURE:-0}" == "1" ]] && kopt=(-k)
  [[ "$(curl -sS -m 10 "${kopt[@]}" -o /dev/null -w '%{http_code}' --resolve "$MAIL_HOSTNAME:443:127.0.0.1" "$(web_app_url)" 2>/dev/null)" == "200" ]]
}

# ---- Сторож панели (cron, раз в 5 минут): оба адреса открываются и отвечают; пропали пути в NPM
# (так было, когда NPM перезагружался после выпуска сертификата) — дописываем и проверяем снова.
# Не починилось — одно сообщение в MAX, следующее не раньше чем через 6 часов; починилось — сообщаем.
WEB_WATCH_STATE="$BASE_DIR/web-watch"
web_watch_ok() { web_selftest && { [[ -z "${WEB_HOST:-}" ]] || web_host_test "$WEB_HOST"; }; }
web_watch() {
  web_on || return 0
  # Обработчик запросов: не работает или запрос лежит дольше 20 секунд (завис) — перезапуск
  if ! web_svc_ok || [[ -n "$(find "$HOOK_DIR/req" -name '*.json' -mmin -60 ! -newermt '-20 seconds' 2>/dev/null | head -n 1)" ]]; then
    printf '%s панель: обработчик запросов перезапущен\n' "$(date -Is)"
    if [[ -f "$WEB_SVC" ]] && grep -q 'web serve' "$WEB_SVC"; then systemctl restart js-mail-web.service >/dev/null 2>&1 || true; else web_units >/dev/null 2>&1 || true; fi
  fi
  container_running npm || return 0
  # Быстрый читатель почты: пропал или не читает — поднимаем заново (без него панель работает, но медленнее)
  if rd_on && ! rd_ping; then rd_container >/dev/null 2>&1 && printf '%s панель: быстрый читатель почты запущен\n' "$(date -Is)"; fi
  hook_load
  local was="" why=""
  [[ -s "$WEB_WATCH_STATE" ]] && was=$(cut -d' ' -f1 "$WEB_WATCH_STATE")
  if web_watch_ok; then
    if [[ -n "$was" ]]; then rm -f "$WEB_WATCH_STATE"; notify_info "$(mx_msg "✅" "Панель снова открывается" "$(web_url)")"; printf '%s панель: снова работает\n' "$(date -Is)"; fi
    return 0
  fi
  # Самопочинка: приёмник и пути в NPM
  hook_container >/dev/null 2>&1 || true
  npm_hook_location on >/dev/null 2>&1 || true
  sleep 3
  if web_watch_ok; then printf '%s панель: пути в NPM восстановлены\n' "$(date -Is)"; [[ -z "$was" ]] || rm -f "$WEB_WATCH_STATE"; return 0; fi
  web_selftest || why="$(web_app_url) не отвечает"
  [[ -z "${WEB_HOST:-}" ]] || web_host_test "$WEB_HOST" || why="${why:+$why; }https://$WEB_HOST/ не отвечает"
  printf '%s панель: %s\n' "$(date -Is)" "$why"
  if [[ -z "$was" ]] || (( $(date +%s) - was >= 21600 )); then
    printf '%s %s\n' "$(date +%s)" "$why" >"$WEB_WATCH_STATE"
    notify "$(mx_msg "⚠️" "Панель не открывается" "$why" "Пути в NPM переписаны заново, не помогло. Проверьте: sudo js-mail web status")"
  fi
}

# ---- Свой адрес панели: отдельный сайт в NPM, панель открывается с корня (https://mail.example.ru)
# Корень отдаёт ту же страницу, что /js-mail-app/ (приёмник добавляет <base>), остальные пути сайта — 404
web_host_adv() {
  printf '%s\n' "location = / {" "    resolver 127.0.0.11 valid=10s;" "    set \$jsmail_hook $HOOK_NAME;" \
    "    proxy_set_header X-Real-IP \$remote_addr;" "    proxy_set_header X-JSM-Root 1;" \
    "    proxy_pass http://\$jsmail_hook:8099/js-mail-app/\$is_args\$args;" "}" \
    "location / { return 404; }"
}
web_host_test() { # ХОСТ — открывается ли панель с корня
  local kopt=() b
  [[ "${JS_HOOK_INSECURE:-0}" == "1" ]] && kopt=(-k)
  b=$(curl -sS -m 10 "${kopt[@]}" --compressed --resolve "$1:443:127.0.0.1" "https://$1/" 2>/dev/null) || return 1
  grep -q '<base href="/js-mail-app/">' <<<"$b" || return 1
  # И сами запросы панели: без блока путей в NPM корень открывается, а вход и данные — нет
  [[ "$(curl -sS -m 10 "${kopt[@]}" -o /dev/null -w '%{http_code}' --resolve "$1:443:127.0.0.1" "https://$1/js-mail-app/" 2>/dev/null)" == "200" ]]
}
WEB_HOST_STATE="$BASE_DIR/webhost.json"
web_host_state() { jq -cn --arg st "$1" --arg h "$2" --arg m "${3:-}" '{st: $st, h: $h, msg: $m, ts: now | floor}' >"$WEB_HOST_STATE" 2>/dev/null || true; }
# Проверка адреса до выпуска сертификата. Ошибка — в stdout
web_host_check() {
  local h="$1" x hosts
  [[ "$h" =~ ^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$ && ${#h} -le 200 ]] || { echo "Это не похоже на адрес сайта: $h"; return 1; }
  for x in "$MAIL_HOSTNAME" "${NC_DOMAIN:-}" "${NPM_DOMAIN:-}"; do
    [[ -z "$x" || "$h" != "${x,,}" ]] || { echo "$h уже занят самим JS Mail — выберите другой поддомен"; return 1; }
  done
  ! is_mail_domain "$h" || { echo "$h — почтовый домен целиком; возьмите поддомен, например mail.$h"; return 1; }
  [[ ! "$h" =~ ^(mta-sts|autoconfig|autodiscover|ua-auto-config)\. ]] || { echo "Этот поддомен нужен для автонастройки почты — выберите другой"; return 1; }
  hosts=$(npm_api GET /nginx/proxy-hosts 2>/dev/null) || { echo "NPM не отвечает"; return 1; }
  x=$(jq -r --arg d "$h" '[.[] | select(.domain_names | index($d))][0].forward_host // empty' <<<"$hosts")
  [[ -z "$x" || "$x" == "$HOOK_NAME" ]] || { echo "В NPM уже есть сайт $h (ведёт в $x) — JS Mail его не трогает. Выберите другой поддомен или удалите сайт в NPM"; return 1; }
  domain_points_here "$h" || { echo "DNS: $h пока не указывает на этот сервер. Добавьте у регистратора A-запись $h → $(public_ip) (или CNAME → $MAIL_HOSTNAME) и повторите через 5–30 минут"; return 1; }
}
# ДОМЕН|off — подключить или убрать свой адрес. Ошибка — в stdout
web_host_set() {
  local h="${1,,}" hosts id i
  web_on || { echo "Сначала включите панель: js-mail web on"; return 1; }
  container_running npm && npm_authenticate >/dev/null 2>&1 || { echo "NPM не отвечает — js-mail npm-login"; return 1; }
  if [[ "$h" == off ]]; then
    if [[ -n "${WEB_HOST:-}" ]]; then
      hosts=$(npm_api GET /nginx/proxy-hosts 2>/dev/null) || hosts='[]'
      id=$(jq -r --arg d "$WEB_HOST" --arg f "$HOOK_NAME" '[.[] | select((.domain_names | index($d)) and .forward_host == $f)][0].id // empty' <<<"$hosts")
      [[ -z "$id" ]] || npm_api DELETE "/nginx/proxy-hosts/$id" >/dev/null 2>&1 || true
    fi
    WEB_HOST=""; save_notify
    npm_hook_location on >/dev/null || true
    return 0
  fi
  web_host_check "$h" || return 1
  npm_ensure_host "$h" "$HOOK_NAME" 8099 "$(web_host_adv)" >/dev/null 2>&1 || true
  hosts=$(npm_api GET /nginx/proxy-hosts 2>/dev/null) || hosts='[]'
  [[ "$(jq -r --arg d "$h" '[.[] | select(.domain_names | index($d))][0].certificate_id // 0' <<<"$hosts")" != "0" ]] \
    || { echo "Не удалось выпустить сертификат Let's Encrypt для $h. Проверьте, что DNS-запись уже видна и порт 80 открыт, и повторите"; return 1; }
  # NPM после выпуска сертификата ещё пару раз перезагружает nginx — блок путей пишем после этого
  sleep 5
  WEB_HOST="$h"; save_notify
  npm_hook_location on || { echo "nginx не принял настройки — адрес не подключён"; WEB_HOST=""; save_notify; npm_hook_location on >/dev/null 2>&1 || true; return 1; }
  # Оба адреса должны работать: и новый, и старый …/js-mail-app/. Пропал блок путей — дописываем заново
  for i in 1 2 3 4 5 6 7 8 9 10; do
    web_host_test "$h" && web_selftest && return 0
    [[ -s "$NPM_CUSTOM" ]] || npm_hook_location on >/dev/null 2>&1 || true
    sleep 2
  done
  echo "Сайт $h создан, но панель с него пока не открывается — js-mail web status"; return 1
}
# Панель, «Доступ» → «Адрес панели»: ARGS{op: get|set|off, h}
web_adm_host() {
  local op h ip pts=false cur="" st='{}' sug=""
  op=$(jq -r '.op // "get"' <<<"$1"); h=$(jq -r '.h // "" | ascii_downcase | gsub("^\\s+|\\s+$"; "") | sub("^https?://"; "") | sub("/.*$"; "")' <<<"$1")
  case "$op" in
    get)
      ip=$(public_ip 2>/dev/null || true)
      if [[ -n "$h" ]]; then
        [[ "$h" =~ ^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$ ]] || { werr "Это не похоже на адрес сайта"; return; }
        cur=$(dnsq +short A "$h" 2>/dev/null | grep -E '^[0-9.]+$' | paste -sd' ' -)
        domain_points_here "$h" && pts=true
      fi
      [[ -s "$WEB_HOST_STATE" ]] && st=$(jq -c '.' "$WEB_HOST_STATE" 2>/dev/null || echo '{}')
      sug=$(mail_domains | awk -v m="${MAIL_DOMAIN,,}" '$0 != m {print "mail." $0; exit}')
      [[ -n "$sug" ]] || sug="panel.${MAIL_DOMAIN,,}"
      jq -cn --arg host "${WEB_HOST:-}" --arg url "$(web_url)" --arg app "$(web_app_url)" --arg ip "$ip" --arg mh "$MAIL_HOSTNAME" --arg q "$h" --argjson pts "$pts" \
        --arg cur "$cur" --argjson st "$st" --arg sug "$sug" \
        '{host: $host, url: $url, app: $app, ip: $ip, mh: $mh, sug: $sug, st: $st} + (if $q != "" then {q: $q, dns: {ok: $pts, cur: $cur}} else {} end)' ;;
    set)
      [[ "$h" =~ ^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$ ]] || { werr "Впишите адрес, например mail.example.ru"; return; }
      [[ "$h" != "${WEB_HOST:-}" ]] || { werr "Этот адрес уже подключён"; return; }
      [[ -n "$MAX_CHAT_ID" ]] || { werr "Нет чата администратора MAX"; return; }
      web_host_state run "$h"
      bot_spawn "$MAX_CHAT_ID" webhost "$h"
      jq -cn --arg h "$h" '{ok: true, message: "Подключаю \($h): сертификат выпускается до минуты"}' ;;
    off)
      [[ -n "${WEB_HOST:-}" ]] || { werr "Свой адрес не подключён"; return; }
      web_host_state run off
      bot_spawn "$MAX_CHAT_ID" webhost off
      jq -cn '{ok: true, message: "Убираю свой адрес — панель останется на почтовом сервере"}' ;;
    *) werr "Неизвестное действие" ;;
  esac
}
# Фоновая задача из панели или бота: состояние — для экрана «Доступ»
web_host_job() {
  local h="${1,,}" out rc=0
  web_host_state run "$h"
  out=$(web_host_set "$h" 2>&1) || rc=$?
  if (( rc == 0 )); then
    web_host_state ok "$h"
    if [[ "$h" == off ]]; then echo "Свой адрес панели убран. Панель: $(web_url)"
    else echo "Панель открывается по адресу https://$h — старый адрес $(web_app_url) тоже работает"; fi
  else web_host_state fail "$h" "$out"; echo "$out"; fi
  return "$rc"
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
  rd_container >/dev/null 2>&1 || true
  for i in 1 2 3 4 5 6 7 8 9 10; do web_selftest && break; sleep 2; done
  web_selftest || { echo "$(web_url) не открывается: нужен действующий сертификат Let's Encrypt для $MAIL_HOSTNAME"; return 1; }
}

web_disable() {
  WEB_ON=0
  rd_remove
  systemctl disable --now js-mail-web.service js-mail-web.path >/dev/null 2>&1 || true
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
  rd_container >/dev/null 2>&1 || true
  # Блок путей в NPM — всегда по текущей версии (меняется только при отличии, с проверкой nginx -t)
  npm_hook_location on >/dev/null 2>&1 || true
  web_selftest || { sleep 3; npm_hook_location on >/dev/null 2>&1 || true; }
  # Служба старого вида (по сигналу .path) — переводим на постоянную; иначе перезапуск: новый код после обновления
  if [[ -f "$WEB_PATHU" ]] || ! grep -q 'web serve' "$WEB_SVC" 2>/dev/null; then web_units
  else systemctl restart js-mail-web.service >/dev/null 2>&1 || true; fi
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

