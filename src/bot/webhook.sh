# ---- Webhook MAX ---------------------------------------------------------------
# MAX присылает события POST-запросом на https://MAIL_HOSTNAME/js-mail-max/<секрет>.
# NPM передаёт их контейнеру js-mail-hook (node из образа NPM, без лишних загрузок),
# тот проверяет заголовок X-Max-Bot-Api-Secret и кладёт событие файлом в $HOOK_DIR/in,
# откуда его забирает бот. Если webhook перестал работать — бот переходит на опрос.
HOOK_ENV="$BASE_DIR/hook.env"
HOOK_DIR="$BASE_DIR/hook"
HOOK_NAME="js-mail-hook"
HOOK_DOWN="$BASE_DIR/hook-down"
HOOK_BAD="$BASE_DIR/hook-bad"     # сколько проверок подряд не прошло
HOOK_TYPES='["message_created","message_callback","bot_started","bot_added","bot_removed","bot_stopped"]'

hook_load() {
  HOOK_PATH=""; HOOK_SECRET=""
  # shellcheck disable=SC1090
  [[ -r "$HOOK_ENV" ]] && source "$HOOK_ENV"
  if [[ -z "$HOOK_PATH" || -z "$HOOK_SECRET" ]]; then
    HOOK_PATH=$(openssl rand -hex 16); HOOK_SECRET=$(gen_password)$(gen_password)
    umask 077; printf 'HOOK_PATH=%s\nHOOK_SECRET=%s\n' "$HOOK_PATH" "$HOOK_SECRET" >"$HOOK_ENV"; umask 022
  fi
}
hook_url() { printf 'https://%s/js-mail-max/%s' "$MAIL_HOSTNAME" "$HOOK_PATH"; }

hook_write_js() {
  mkdir -p "$HOOK_DIR/in" "$HOOK_DIR/req" "$HOOK_DIR/resp" "$HOOK_DIR/files" "$HOOK_DIR/tokens" "$HOOK_DIR/app"; chmod 700 "$HOOK_DIR"
  cat >"$HOOK_DIR/hook.js" <<'EOF'
@@include ../hook/hook.js
EOF
}

# Контейнер (webhook и веб-панель): запущен на текущем образе NPM и с текущими настройками —
# иначе пересоздаётся (после обновления образа, js-mail или смены токена бота)
hook_container() {
  local want have cfg
  hook_write_js
  want=$(docker image inspect -f '{{.Id}}' "$NPM_IMAGE" 2>/dev/null) || return 1
  have=$(docker inspect -f '{{.Image}}' "$HOOK_NAME" 2>/dev/null || true)
  cfg=$( { printf '%s\n' "$HOOK_PATH" "$HOOK_SECRET" "${WEB_ON:-0}" "$MAX_BOT_TOKEN"; cat "$HOOK_DIR/hook.js"; } | sha256sum | cut -c1-16)
  if [[ "$have" == "$want" && "$(docker inspect -f '{{index .Config.Labels "js.cfg"}}' "$HOOK_NAME" 2>/dev/null)" == "$cfg" ]] \
     && container_running "$HOOK_NAME"; then return 0; fi
  docker rm -f "$HOOK_NAME" >/dev/null 2>&1 || true
  HOOK_PATH="$HOOK_PATH" HOOK_SECRET="$HOOK_SECRET" WEB_ON="$([[ "${WEB_ON:-0}" == 1 ]] && echo 1 || echo 0)" MAX_BOT_TOKEN="$MAX_BOT_TOKEN" \
    docker run -d --name "$HOOK_NAME" --network proxy-net --restart unless-stopped \
    --memory 128m --log-opt max-size=1m --log-opt max-file=2 --label "js.cfg=$cfg" \
    -e HOOK_PATH -e HOOK_SECRET -e WEB_ON -e MAX_BOT_TOKEN \
    -v "$HOOK_DIR:/spool" --entrypoint node "$NPM_IMAGE" /spool/hook.js >/dev/null
}


# Пути /js-mail-max/<секрет> (webhook) и /js-mail-app/ (панель) на сайте MAIL_HOSTNAME.
# Пишутся в data/nginx/custom/server_proxy.conf — NPM подключает этот файл к каждому
# прокси-хосту, поэтому вход в NPM не нужен; на других сайтах пути отвечают 404.
# Имя контейнера через переменную: если его нет, NPM всё равно запустится.
# X-Real-IP обязателен: без него приёмник видит адрес контейнера NPM, и счётчик неудачных
# входов становится общим на всех — пять ошибок одного закрывают вход всем на час.
NPM_CUSTOM="$NPM_DIR/data/nginx/custom/server_proxy.conf"
# Вложения и картинки (/js-mail-app/up) — до 25 МБ; большие файлы (big — приём, d/ — скачивание) идут потоком, без
# промежуточной копии в nginx; остальные запросы — до 512 КБ (письмо с оформлением, фото профиля).
npm_hook_block() {
  printf '%s\n' "# js-mail-hook begin" \
    "location = /js-mail-max/$HOOK_PATH {" \
    "    if (\$host != \"$MAIL_HOSTNAME\") { return 404; }" \
    "    resolver 127.0.0.11 valid=10s;" "    set \$jsmail_hook $HOOK_NAME;" "    client_max_body_size 1m;" \
    "    proxy_set_header X-Real-IP \$remote_addr;" "    proxy_pass http://\$jsmail_hook:8099;" "}" \
    "location ^~ /js-mail-app/ {" \
    "    if (\$host !~* \"^($(sed 's/\./\\./g' <<<"$MAIL_HOSTNAME")${WEB_HOST:+|$(sed 's/\./\\./g' <<<"$WEB_HOST")})\$\") { return 404; }" \
    "    resolver 127.0.0.11 valid=10s;" "    set \$jsmail_hook $HOOK_NAME;" "    client_max_body_size 512k;" \
    "    proxy_read_timeout 70s;" "    proxy_set_header X-Real-IP \$remote_addr;" "    proxy_set_header X-JSM-Host \$host;" "    proxy_pass http://\$jsmail_hook:8099;" "}" \
    "location = /js-mail-app/up {" \
    "    if (\$host !~* \"^($(sed 's/\./\\./g' <<<"$MAIL_HOSTNAME")${WEB_HOST:+|$(sed 's/\./\\./g' <<<"$WEB_HOST")})\$\") { return 404; }" \
    "    resolver 127.0.0.11 valid=10s;" "    set \$jsmail_hook $HOOK_NAME;" "    client_max_body_size 26m;" \
    "    proxy_read_timeout 300s;" "    proxy_set_header X-Real-IP \$remote_addr;" "    proxy_set_header X-JSM-Host \$host;" "    proxy_pass http://\$jsmail_hook:8099;" "}" \
    "location = /js-mail-app/big {" \
    "    if (\$host !~* \"^($(sed 's/\./\\./g' <<<"$MAIL_HOSTNAME")${WEB_HOST:+|$(sed 's/\./\\./g' <<<"$WEB_HOST")})\$\") { return 404; }" \
    "    resolver 127.0.0.11 valid=10s;" "    set \$jsmail_hook $HOOK_NAME;" "    client_max_body_size 2100m;" "    proxy_request_buffering off;" "    proxy_http_version 1.1;" \
    "    proxy_read_timeout 7200s;" "    proxy_send_timeout 7200s;" "    proxy_set_header X-Real-IP \$remote_addr;" "    proxy_set_header X-JSM-Host \$host;" "    proxy_pass http://\$jsmail_hook:8099;" "}" \
    "location ^~ /js-mail-app/d/ {" \
    "    if (\$host !~* \"^($(sed 's/\./\\./g' <<<"$MAIL_HOSTNAME")${WEB_HOST:+|$(sed 's/\./\\./g' <<<"$WEB_HOST")})\$\") { return 404; }" \
    "    resolver 127.0.0.11 valid=10s;" "    set \$jsmail_hook $HOOK_NAME;" "    proxy_buffering off;" \
    "    proxy_read_timeout 600s;" "    proxy_set_header X-Real-IP \$remote_addr;" "    proxy_pass http://\$jsmail_hook:8099;" "}" \
    "location = /.well-known/security.txt {" \
    "    if (\$host !~* \"^($(sed 's/\./\\./g' <<<"$MAIL_HOSTNAME")${WEB_HOST:+|$(sed 's/\./\\./g' <<<"$WEB_HOST")})\$\") { return 404; }" \
    "    resolver 127.0.0.11 valid=10s;" "    set \$jsmail_hook $HOOK_NAME;" "    proxy_pass http://\$jsmail_hook:8099/js-mail-app/security.txt;" "}" \
    "# js-mail-hook end"
}
# Старые версии (1.12–1.16 до этой правки) писали блок в «Advanced» прокси-хоста через API NPM
npm_hook_legacy_off() {
  local hosts id adv new
  container_running npm && npm_authenticate >/dev/null 2>&1 || return 0
  hosts=$(npm_api GET /nginx/proxy-hosts) || return 0
  id=$(jq -r --arg d "$MAIL_HOSTNAME" '[.[] | select(.domain_names | index($d))][0].id // empty' <<<"$hosts" 2>/dev/null)
  [[ -n "$id" ]] || return 0
  adv=$(jq -r --argjson i "$id" '.[] | select(.id == $i) | .advanced_config // ""' <<<"$hosts")
  grep -q '^# js-mail-hook begin' <<<"$adv" || return 0
  new=$(awk '/^# js-mail-hook begin/{skip=1} !skip{print} /^# js-mail-hook end/{skip=0}' <<<"$adv" | sed -e '/./,$!d')
  npm_api PUT "/nginx/proxy-hosts/$id" "$(jq -n --arg a "$new" '{advanced_config:$a}')" >/dev/null 2>&1 || true
}
npm_hook_location() { # on|off — ошибка текстом в stdout
  local mode="$1" old="" new
  container_running npm || { echo "контейнер npm не запущен"; return 1; }
  if ! grep -lqs "server_name[^;]*[[:space:]]${MAIL_HOSTNAME//./\\.}[[:space:];]" "$NPM_DIR"/data/nginx/proxy_host/*.conf; then
    [[ "$mode" == "off" ]] && return 0
    echo "в NPM нет сайта $MAIL_HOSTNAME (прокси-хоста) — выполните js-mail install"; return 1
  fi
  npm_hook_legacy_off
  mkdir -p "${NPM_CUSTOM%/*}"
  [[ -f "$NPM_CUSTOM" ]] && old=$(<"$NPM_CUSTOM")
  new=$(awk '/^# js-mail-hook begin/{skip=1} !skip{print} /^# js-mail-hook end/{skip=0}' <<<"$old")
  [[ "$mode" == "on" ]] && new+=$'\n'"$(npm_hook_block)"
  new=$(sed -e '/./,$!d' <<<"$new")
  [[ "$new" == "$old" ]] && return 0
  # Атомарно: nginx (и NPM при своих перезагрузках) не увидит файл наполовину записанным
  if [[ -n "${new//[[:space:]]/}" ]]; then printf '%s\n' "$new" >"$NPM_CUSTOM.jsm" && mv -f "$NPM_CUSTOM.jsm" "$NPM_CUSTOM"
  else rm -f "$NPM_CUSTOM"; fi
  local t
  if ! t=$(docker exec npm nginx -t 2>&1); then
    if [[ -n "$old" ]]; then printf '%s\n' "$old" >"$NPM_CUSTOM.jsm" && mv -f "$NPM_CUSTOM.jsm" "$NPM_CUSTOM"; else rm -f "$NPM_CUSTOM"; fi
    echo "nginx в NPM не принял настройки: $(grep -m1 emerg <<<"$t" || echo "см. docker exec npm nginx -t")"
    return 1
  fi
  docker exec npm nginx -s reload >/dev/null 2>&1 || { echo "nginx в NPM не перезагрузился"; return 1; }
}

# Проверка изнутри: HTTPS (сертификат), NPM и приёмник отвечают на тестовое событие
HOOK_WHY=""   # почему не прошла: простыми словами, для сообщения администратору
hook_selftest() {
  local code rc=0 kopt=()
  [[ "${JS_HOOK_INSECURE:-0}" == "1" ]] && kopt=(-k)
  code=$(printf 'header = "X-Max-Bot-Api-Secret: %s"\n' "$HOOK_SECRET" \
    | curl -K - -sS -m 10 "${kopt[@]}" -o /dev/null -w '%{http_code}' --resolve "$MAIL_HOSTNAME:443:127.0.0.1" \
      -H 'Content-Type: application/json' --data '{"update_type":"js_ping"}' "$(hook_url)" 2>/dev/null) || rc=$?
  HOOK_WHY=""
  [[ "$code" == "200" ]] && return 0
  case "$rc:$code" in
    60:*|51:*|35:*) HOOK_WHY="сертификат $MAIL_HOSTNAME недействителен или не выпущен" ;;
    7:*)            HOOK_WHY="NPM не отвечает на порту 443" ;;
    28:*)           HOOK_WHY="сервер не ответил за 10 секунд" ;;
    0:404)          HOOK_WHY="в NPM нет пути для webhook" ;;
    0:502|0:503|0:504) HOOK_WHY="приёмник $HOOK_NAME не отвечает" ;;
    *)              HOOK_WHY="не отвечает https://$MAIL_HOSTNAME/js-mail-max/… (код ${code:-нет}, curl $rc)" ;;
  esac
  return 1
}

hook_subs() { bot_api GET /subscriptions | jq -r '.subscriptions[]?.url // empty' 2>/dev/null; }
# Подписан ли бот: 0 — да, 1 — точно нет, 2 — MAX не ответил. Сбой запроса — не повод считать, что подписку сняли
hook_sub_state() {
  local r i
  for i in 1 2; do
    r=$(bot_api GET /subscriptions) || r=""
    if jq -e '.subscriptions | type == "array"' >/dev/null 2>&1 <<<"$r"; then
      jq -e --arg u "$(hook_url)" 'any(.subscriptions[]; .url == $u)' >/dev/null 2>&1 <<<"$r"; return
    fi
    (( i == 2 )) || sleep 2
  done
  return 2
}
hook_subscribe() {
  bot_api POST /subscriptions "$(jq -cn --arg u "$(hook_url)" --arg s "$HOOK_SECRET" --argjson t "$HOOK_TYPES" \
    '{url:$u, secret:$s, update_types:$t}')" | jq -e '.success == true' >/dev/null 2>&1
}
# Снять все подписки бота (иначе MAX не отдаёт события опросом)
hook_unsubscribe_all() {
  local u
  while IFS= read -r u; do
    [[ -n "$u" ]] && bot_api DELETE "/subscriptions?url=$(jq -rn --arg u "$u" '$u | @uri')" >/dev/null
  done < <(hook_subs)
  return 0
}

# Включение: приёмник, путь в NPM, самопроверка, подписка. Ошибка — текстом в stdout
hook_enable() {
  local i
  hook_load
  hook_container || { echo "не запустился контейнер $HOOK_NAME (нет образа $NPM_IMAGE?)"; return 1; }
  local e; e=$(npm_hook_location on) || { echo "${e:-не удалось добавить путь в NPM для $MAIL_HOSTNAME}"; return 1; }
  for i in 1 2 3 4 5 6 7 8 9 10; do hook_selftest && break; sleep 2; done
  hook_selftest || { echo "https://$MAIL_HOSTNAME/js-mail-max/… не отвечает: нужен действующий сертификат Let's Encrypt для $MAIL_HOSTNAME"; return 1; }
  hook_subscribe || { echo "MAX не принял адрес $(hook_url | sed 's|/js-mail-max/.*|/js-mail-max/…|'): нужен порт 443, открытый из интернета, и действующий сертификат"; return 1; }
}
hook_disable() {
  hook_load
  hook_unsubscribe_all
  if ! web_on; then
    docker rm -f "$HOOK_NAME" >/dev/null 2>&1 || true
    npm_hook_location off >/dev/null 2>&1 || true
  fi
  rm -f "$HOOK_DOWN"
}

# Раз в 5 минут из цикла бота: 0 — работаем через webhook, 1 — опросом
hook_watch() {
  local why="" sst=0 nb=0
  if [[ "${MAX_HOOK:-0}" != "1" ]]; then
    [[ -z "$(hook_subs)" ]] || hook_unsubscribe_all
    return 1
  fi
  hook_load
  if [[ -f "$HOOK_DOWN" ]] && grep -q '^MAX снял' "$HOOK_DOWN" \
     && (( $(date +%s) - $(stat -c %Y "$HOOK_DOWN") < 6 * 3600 )); then
    return 1
  fi
  if ! hook_container; then why="контейнер $HOOK_NAME не запускается"
  elif ! hook_selftest; then
    npm_hook_location on >/dev/null 2>&1 || true; sleep 3
    hook_selftest || why="$HOOK_WHY"
  fi
  hook_sub_state; sst=$?
  # MAX не ответил на вопрос о подписке — оставляем как было, спросим через минуту
  if [[ -z "$why" ]] && (( sst == 2 )); then
    printf '%s webhook: MAX не ответил на проверку подписки\n' "$(date -Is)"
    [[ ! -f "$HOOK_DOWN" ]]; return
  fi
  if [[ -z "$why" ]] && (( sst == 1 )); then
    if [[ -f "$HOOK_DOWN" ]] || ! [[ -f "$BASE_DIR/hook-sub" ]]; then
      hook_subscribe || why="MAX не принимает адрес webhook"
    elif [[ -f "$BASE_DIR/hook-resub" ]] && (( $(date +%s) - $(stat -c %Y "$BASE_DIR/hook-resub") < 6 * 3600 )); then
      # Переподписались недавно, а MAX снова снял подписку: до нас правда не достучаться
      why="MAX снова снял подписку: сервер не отвечал ему по https (порт 443 закрыт снаружи или сервер отвечал слишком медленно)"
    else
      # MAX снимает подписку, когда сервер недолго недоступен (перезагрузка, обновление) — подписываемся заново
      touch "$BASE_DIR/hook-resub"
      printf '%s webhook: MAX снял подписку (сервер был недоступен) — подписываюсь заново\n' "$(date -Is)"
      hook_subscribe || why="MAX не принимает адрес webhook"
    fi
  fi
  if [[ -z "$why" ]]; then
    touch "$BASE_DIR/hook-sub"; rm -f "$HOOK_BAD"
    if [[ -f "$HOOK_DOWN" ]]; then
      rm -f "$HOOK_DOWN"
      ( notify_info "$(mx_msg "⚡" "Webhook снова работает" "Бот получает нажатия мгновенно.")" ) >/dev/null 2>&1
    fi
    return 0
  fi
  # Короткий сбой (обновление, перезапуск NPM, бэкап) проходит сам: тревога — только с третьей проверки подряд.
  # Без подписки события пока забираем опросом
  if [[ ! -f "$HOOK_DOWN" && "$why" != "MAX снова снял"* ]]; then
    [[ -r "$HOOK_BAD" ]] && nb=$(<"$HOOK_BAD"); [[ "$nb" =~ ^[0-9]+$ ]] || nb=0
    nb=$(( nb + 1 )); echo "$nb" >"$HOOK_BAD"
    if (( nb < 3 )); then
      printf '%s webhook: сбой %s из 3 — %s\n' "$(date -Is)" "$nb" "$why"
      (( sst != 1 )); return
    fi
  fi
  rm -f "$HOOK_BAD"
  hook_unsubscribe_all
  rm -f "$BASE_DIR/hook-sub"
  if [[ ! -f "$HOOK_DOWN" ]]; then
    echo "$why" >"$HOOK_DOWN"
    printf '%s webhook не работает: %s — перехожу на опрос\n' "$(date -Is)" "$why"
    ( notify "$(mx_msg "⚠️" "Webhook бота не работает" "$(h "$why")." "Бот перешёл на опрос: кнопки работают, но с задержкой до пары секунд." "Когда причина исчезнет, webhook включится сам.")" ) >/dev/null 2>&1
  fi
  return 1
}

# События, пришедшие через webhook
hook_drain() {
  local f up
  [[ -d "$HOOK_DIR/in" ]] || return 0
  while IFS= read -r f; do
    up=$(<"$f"); rm -f "$f"
    [[ "$(jq -r '.update_type // empty' <<<"$up" 2>/dev/null)" == "js_ping" ]] && continue
    ( bot_handle "$up" )
  done < <(find "$HOOK_DIR/in" -maxdepth 1 -name '*.json' -type f 2>/dev/null | sort)
}

do_bot_webhook() {
  local sub="${1:-status}" err
  max_configured || die "Сначала подключите MAX: js-mail notify-setup"
  case "$sub" in
    on)
      [[ ! -f "$BOT_OFF" ]] || die "Бот выключен: js-mail bot on"
      log "Включаю webhook: https://$MAIL_HOSTNAME/js-mail-max/…"
      if ! err=$(hook_enable); then
        hook_disable
        die "Webhook не включён: $err. Бот продолжает работать опросом."
      fi
      MAX_HOOK=1; save_notify; rm -f "$HOOK_DOWN"; touch "$BASE_DIR/hook-sub"
      systemctl restart js-mail-bot 2>/dev/null || true
      ok "Webhook включён: MAX присылает события на сервер, кнопки срабатывают сразу."
      note "Если webhook перестанет работать (сертификат, порт 443), бот сам перейдёт на опрос и сообщит в MAX." ;;
    off)
      hook_disable; rm -f "$BASE_DIR/hook-sub"
      MAX_HOOK=0; save_notify
      systemctl try-restart js-mail-bot 2>/dev/null || true
      ok "Webhook выключен: бот получает события опросом (long polling)." ;;
    status)
      hook_load
      if [[ "${MAX_HOOK:-0}" != "1" ]]; then kv "📡" "События" "опрос (long polling) · webhook: js-mail bot webhook on"
      elif [[ -f "$HOOK_DOWN" ]]; then kv "⚠️ " "Webhook" "не работает: $(<"$HOOK_DOWN") — бот работает опросом"
      else kv "⚡" "Webhook" "$(hook_url | sed 's|/js-mail-max/.*|/js-mail-max/…|')$(container_running "$HOOK_NAME" && echo " · приёмник работает" || echo " · приёмник не запущен")"; fi
      # Последние сбои — из журнала бота
      sub=$(grep -aE ' webhook(:| не работает)' "$BOT_LOG" 2>/dev/null | tail -n 5 | cut -c1-200)
      [[ -z "$sub" ]] || { note "Последние сбои:"; while IFS= read -r err; do note "  $err"; done <<<"$sub"; } ;;
    *) die "Использование: js-mail bot webhook on|off|status" ;;
  esac
}

bot_run() {
  local marker="" resp newm up tick=0 htick=0 hook=1
  set +e +o pipefail
  max_configured || { echo "MAX не настроен"; sleep 60; exit 1; }
  [[ -r "$BOT_MARKER" ]] && marker=$(<"$BOT_MARKER")
  printf '%s бот запущен (JS Mail %s)\n' "$(date -Is)" "$JS_VERSION"
  while true; do
    load_env
    if (( $(date +%s) - htick >= 300 )); then
      htick=$(date +%s); hook=0
      sys_history_add 2>/dev/null || true
      ( bot_img_sync ) >/dev/null 2>&1 &
      hook_watch && hook=1
      # Не прошло — перепроверим через минуту, а не через пять
      [[ ! -f "$HOOK_BAD" ]] || htick=$(( htick - 240 ))
      printf '%s события: %s\n' "$(date -Is)" "$( (( hook )) && echo webhook || echo опрос)" >"$BASE_DIR/bot-mode"
    fi
    hook_drain
    if (( hook )); then
      sleep 1
    else
      resp=$(bot_api GET "/updates?timeout=25&types=message_created,message_callback,bot_started,bot_added,bot_removed,bot_stopped${marker:+&marker=$marker}")
      if jq -e '.updates | type == "array"' >/dev/null 2>&1 <<<"$resp"; then
        while IFS= read -r up; do
          [[ -n "$up" ]] && ( bot_handle "$up" )
        done < <(jq -c '.updates[]' <<<"$resp")
        newm=$(jq -r '.marker // empty' <<<"$resp")
        if [[ -n "$newm" && "$newm" != "$marker" ]]; then marker="$newm"; echo "$marker" >"$BOT_MARKER"; fi
      else
        sleep 5
      fi
    fi
    if (( $(date +%s) - tick >= 60 )); then
      tick=$(date +%s)
      ( bounce_scan ) >/dev/null 2>&1
      ( mail_stats_scan ) >>"$BOT_LOG" 2>&1
      ( digest_flush ) >/dev/null 2>&1
      ( login_scan ) >/dev/null 2>&1
      ( post_update_notice ) >/dev/null 2>&1
      ( mailwatch_tick ) >/dev/null 2>&1
      ( sched_tick ) >>"$BOT_LOG" 2>&1
      ( snooze_tick ) >>"$BOT_LOG" 2>&1
      ( spam_digest_tick ) >>"$BOT_LOG" 2>&1
      ( bday_tick ) >>"$BOT_LOG" 2>&1
      ( news_later_tick ) >>"$BOT_LOG" 2>&1
      ( svc_tick ) >>"$BOT_LOG" 2>&1
      ( cpu_pct ) >/dev/null 2>&1
    fi
  done
}

do_bot() (
  local sub="${1:-status}" arg="${2:-}" id nm code
  case "$sub" in
    run) bot_run ;;
    job) shift; trap 'job_finish $?' EXIT; bot_job "$@" ;;
    news) [[ "$arg" =~ ^[0-9a-f]{12}$ ]] || die "Нужен код новости"; news_send "$arg" ;;
    webhook) do_bot_webhook "$arg" ;;
    on)
      max_configured || die "Сначала подключите MAX: js-mail notify-setup"
      rm -f "$BOT_OFF"
      [[ "${MAX_HOOK:-0}" != "1" ]] || rm -f "$BASE_DIR/hook-sub"
      bot_install || die "Не удалось запустить службу js-mail-bot."
      ok "Бот запущен: напишите ему в MAX «меню» — появится панель с кнопками."
      [[ -n "$MAX_ADMINS" ]] || note "Администратором станет тот, кто первым напишет боту из основного чата (или: js-mail bot claim)." ;;
    off)
      touch "$BOT_OFF"
      systemctl disable --now js-mail-bot >/dev/null 2>&1 || true
      [[ "${MAX_HOOK:-0}" != "1" ]] || { hook_disable; rm -f "$BASE_DIR/hook-sub"; }
      rm -f "$BOT_UNIT"; systemctl daemon-reload 2>/dev/null || true
      ok "Бот выключен: оповещения приходят, но без кнопок; уведомлений о новых и недоставленных письмах нет." ;;
    claim)
      max_configured || die "Сначала подключите MAX: js-mail notify-setup"
      code=$(( RANDOM % 900000 + 100000 ))
      echo "$code" >"$BASE_DIR/bot-claim"; chmod 600 "$BASE_DIR/bot-claim"
      ok "Отправьте боту в MAX код $code в течение 15 минут — вы станете администратором." ;;
    remove)
      [[ -n "$arg" ]] || die "Использование: js-mail bot remove <id>"
      MAX_ADMINS=$(words_del "$MAX_ADMINS" "$arg"); MAX_CHATS=$(words_del "$MAX_CHATS" "$arg")
      save_notify; ok "Удалён: $arg" ;;
    status|people)
      hdr "🤖 БОТ MAX"
      if bot_active; then ok "Служба js-mail-bot работает (журнал: $BOT_LOG)."
      elif [[ -f "$BOT_OFF" ]]; then kv "⏸️ " "Бот" "выключен (js-mail bot on)"
      else warn "Служба js-mail-bot не запущена: js-mail bot on"; fi
      for id in $MAX_ADMINS; do nm=$(bot_people_name "$id"); kv "👑" "Админ" "${nm:-?} ($id)"; done
      [[ -n "$MAX_ADMINS" ]] || kv "👑" "Админ" "ещё нет — напишите боту из основного чата или js-mail bot claim"
      kv "🔔" "Оповещения" "основной чат $MAX_CHAT_ID$(for id in $MAX_CHATS; do printf ', %s (%s)' "$(bot_people_name "$id")" "$id"; done)"
      kv "🌙" "Тихие часы" "${MAX_QUIET:-выключены}"
      kv "📩" "Новые письма" "${MAX_WATCH:-ни из одного ящика}"
      do_bot_webhook status ;;
    *) die "Использование: js-mail bot on|off|status|claim|remove <id>|webhook on|off" ;;
  esac
)

do_notify_quiet() (
  local v="${1:-}"
  if [[ -z "$v" ]]; then
    kv "🌙" "Тихие часы" "${MAX_QUIET:-выключены}"
    has_tty || return 0
    note "В это время несрочные сообщения (бэкап, обновления, новые письма) приходят без звука; аварии — со звуком."
    ask v "Часы, например 23-8 (off — выключить)" "${MAX_QUIET:-23-8}"
  fi
  case "$v" in
    off|0|no) MAX_QUIET="" ;;
    *) [[ "$v" =~ ^([0-9]{1,2})-([0-9]{1,2})$ ]] && (( 10#${BASH_REMATCH[1]} < 24 && 10#${BASH_REMATCH[2]} < 24 )) \
         || die "Формат: 23-8 (с 23:00 до 8:00) или off."
       MAX_QUIET="$v" ;;
  esac
  save_notify
  ok "Тихие часы: ${MAX_QUIET:-выключены}."
)

do_notify_mail() (
  local sub="${1:-list}" a="${2:-}"
  case "$sub" in
    list) kv "📩" "Новые письма в MAX" "${MAX_WATCH:-ни из одного ящика}"; note "Включить: js-mail notify-mail add <ящик>" ;;
    add|del)
      [[ -n "$a" ]] || die "Использование: js-mail notify-mail add|del <ящик>"
      a=$(mb_addr "$a")
      if [[ "$sub" == add ]]; then
        mb_need_stalwart; mb_find "$a" >/dev/null
        MAX_WATCH=$(words_add "$MAX_WATCH" "$a")
      else
        MAX_WATCH=$(words_del "$MAX_WATCH" "$a")
      fi
      save_notify
      ok "Новые письма в MAX: ${MAX_WATCH:-ни из одного ящика}."
      bot_active || warn "Сообщения о письмах присылает бот — включите его: js-mail bot on" ;;
    *) die "Использование: js-mail notify-mail list|add|del <ящик>" ;;
  esac
)

do_notify_setup() (
  command -v jq >/dev/null || { apt-get update && apt_install jq curl ca-certificates; }
  if [[ ! -f /usr/local/share/ca-certificates/russian_trusted_root_ca.crt ]]; then install_ru_ca; fi

  local tok="${1:-}"
  if [[ -n "$tok" ]]; then
    MAX_BOT_TOKEN="$tok"
  elif [[ -z "${ENV_OVERRIDE[MAX_BOT_TOKEN]:-}" ]]; then
    # Ввод видимый: так сразу понятно, вставился ли токен (консоль Proxmox/noVNC вставку не поддерживает)
    note "Вставьте токен: правая кнопка мыши, Shift+Insert или Ctrl+Shift+V, затем Enter."
    note "Не вставляется? Консоль Proxmox (noVNC) не умеет вставлять текст — подключитесь по SSH"
    note "(Windows Terminal, PuTTY) или передайте токен командой: js-mail notify-setup ТОКЕН"
    ask tok "Токен бота MAX" "${MAX_BOT_TOKEN:+оставить прежний}"
    [[ "$tok" == "оставить прежний" ]] || MAX_BOT_TOKEN="$tok"
  fi
  MAX_BOT_TOKEN="${MAX_BOT_TOKEN//[[:space:]]/}"
  [[ "$MAX_BOT_TOKEN" =~ ^[A-Za-z0-9._=+/-]+$ ]] || die "Токен пустой или содержит недопустимые символы."

  local me name marker="" resp found="" i q owner="" bot_was=0
  # Бот (js-mail bot) читает те же обновления — на время настройки останавливаем
  if bot_active; then bot_was=1; systemctl stop js-mail-bot 2>/dev/null || true; fi
  me=$(max_api GET /me) || die "Нет связи с $MAX_API (проверьте сертификаты Минцифры)."
  name=$(jq -r '.username // .first_name // .name // empty' <<<"$me" 2>/dev/null || true)
  [[ -n "$name" ]] || die "MAX отклонил токен: $me"
  ok "Бот найден: $name"
  hook_unsubscribe_all; rm -f "$BASE_DIR/hook-sub"

  if [[ -n "${ENV_OVERRIDE[MAX_CHAT_ID]:-}" ]]; then
    found="$MAX_CHAT_ID"
  else
    log "Откройте бота в MAX, нажмите «Начать» или отправьте ему любое сообщение. Жду до 3 минут..."
    for i in $(seq 1 6); do
      q="/updates?timeout=30&types=message_created,bot_started"
      if [[ -n "$marker" ]]; then q+="&marker=$marker"; fi
      resp=$(max_api GET "$q" || true)
      found=$(jq -r '[.updates[]? | (.chat_id // .message.recipient.chat_id // empty)] | last // empty' <<<"$resp" 2>/dev/null || true)
      owner=$(jq -r '[.updates[]? | (.user.user_id // .message.sender.user_id // empty)] | last // empty' <<<"$resp" 2>/dev/null || true)
      [[ -z "$found" ]] || break
      marker=$(jq -r '.marker // empty' <<<"$resp" 2>/dev/null || true)
      printf '.'
    done
    printf '\n'
    if [[ -z "$found" ]]; then
      warn "chat_id не определён автоматически."
      ask found "Введите chat_id вручную (пусто — отмена)" "$MAX_CHAT_ID"
    fi
  fi
  [[ "$found" =~ ^-?[0-9]+$ ]] || die "chat_id не задан."
  MAX_CHAT_ID="$found"
  if [[ "$owner" =~ ^[0-9]+$ && " $MAX_ADMINS " != *" $owner "* ]]; then MAX_ADMINS="${MAX_ADMINS:+$MAX_ADMINS }$owner"; fi
  save_notify
  ok "chat_id: $MAX_CHAT_ID${owner:+ · администратор бота: $owner}"
  if [[ ! -f "$BOT_OFF" ]]; then bot_install && ok "Бот с кнопками запущен: напишите ему «меню»."; elif (( bot_was )); then systemctl start js-mail-bot 2>/dev/null || true; fi
  max_send "$(mx_msg "🔔" "Оповещения подключены" "Сюда будут приходить:" "🩺 проблемы на сервере и их устранение" "💾 результаты бэкапов и их проверки" "🔄 обновления, откаты и смена IP" "📊 сводка по понедельникам в 9:00")" \
    && ok "Тестовое сообщение отправлено." \
    || die "Настройки сохранены, но тестовое сообщение не отправилось."
)

do_notify_test() (
  max_configured || die "MAX не настроен: js-mail notify-setup"
  if max_send "$(mx_msg "🧪" "Проверка оформления" "<b>Жирный</b>, <i>курсив</i>, <code>команда</code>" "" "Каждая строка — с новой строки:" "✅ строка 1" "✅ строка 2" "" "Превью ссылок отключено: $(h "https://$NC_DOMAIN")")" \
     "$(kb "$(kb_row "📋 Панель управления|menu")")"; then
    ok "Сообщение отправлено — посмотрите, как оно выглядит в MAX."
  else
    die "MAX не принял сообщение."
  fi
)

