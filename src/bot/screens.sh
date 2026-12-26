# Навигация бота: у каждого экрана есть родитель. Из него строятся «крошки» над заголовком
# (Панель › Почта › Ящики) и нижний ряд «↩️ Назад · 🏠 Панель».
nav_parent() { # ЭКРАН[:АРГУМЕНТ] → родительский экран (пусто — верхний уровень)
  local a="${1%%:*}" x=""
  [[ "$1" == *:* ]] && x="${1#*:}"
  case "$a" in
    menu|more) ;;
    sec|status|updates|people|hres) echo menu ;;
    boxes|domains|queue|log|spam|users|migrate) echo sec:mail ;;
    inv|rqpick) echo users ;;
    unban|logins|spamlearn|dmarc) echo sec:guard ;;
    relay|ddns|monitor|rbl|mtasts) echo sec:net ;;
    ssl|nc) echo sec:server ;;
    watch) echo sec:notify ;;
    mb|mbwatch) echo boxes ;;
    qpick|mbcp|mbmv|mbapp|mblog|mbspam|mbx) echo "mb:${x%%/*}" ;;
    mbcpt) echo "mbcp:${x%%/*}" ;;
    ncu) echo nc ;;
  esac
}
nav_name() {
  case "$1" in
    menu) echo "Панель" ;; status) echo "Состояние" ;; updates) echo "Обновления" ;; people) echo "Доступ" ;;
    sec:mail) echo "Почта" ;; sec:guard) echo "Защита" ;; sec:net) echo "Сеть и DNS" ;;
    sec:backup) echo "Бэкапы" ;; sec:server) echo "Сервер" ;; sec:notify) echo "Оповещения" ;;
    boxes) echo "Ящики" ;; users) echo "Пользователи" ;; nc) echo "Nextcloud" ;;
    mb:*) echo "${1#mb:}" ;; mbcp:*) echo "Копирование" ;;
  esac
}
# «Панель › Почта › Ящики» для экрана (без него самого)
nav_crumb() {
  local p="$1" out="" n=0
  while p=$(nav_parent "$p") && [[ -n "$p" ]] && (( n < 6 )); do
    out="$(nav_name "$p")${out:+ › $out}"; n=$(( n + 1 ))
  done
  printf '%s' "$out"
}
# nav_row ЭКРАН [r] — нижний ряд кнопок; r — с «🔄 Обновить». Может вернуть две строки
# клавиатуры: kb склеивает их сам.
nav_row() {
  local p; p=$(nav_parent "$1")
  if [[ -z "$p" || "$p" == menu ]]; then
    if [[ -n "${2:-}" ]]; then kb_row "🏠 Панель|e/menu" "🔄 Обновить|e/$1"; else kb_row "🏠 Панель|e/menu"; fi
  else
    [[ -z "${2:-}" ]] || kb_row "🔄 Обновить|e/$1"
    kb_row "↩️ $(nav_name "$p")|e/$p" "🏠 Панель|e/menu"
  fi
}
back_row() { nav_row "$1" r; }
pre() { printf '<code>%s</code>' "$(h "$1")"; }

bot_menu_kb() { # [ЧИСЛО_ЗАЯВОК] [ЧИСЛО_ПРОБЛЕМ] [more]
  local wb
  local -a rq=()
  if (( ${2:-0} > 0 )); then rq+=("$(kb_row "🔴 Проблемы: $2 — посмотреть|e/hres")"); fi
  if (( ${1:-0} > 0 )); then rq+=("$(kb_row "🙋 Заявки ($1) — решить|e/users")"); fi
  if wb=$(web_button 0); then rq+=("$(kb_row "$wb")"); fi
  rq+=("$(kb_row "📋 Ящики|e/boxes" "🩺 Проверка|health")"
       "$(kb_row "📊 Состояние|e/status" "📮 Почта|e/sec:mail")"
       "$(kb_row "🛡️ Защита|e/sec:guard" "💾 Бэкапы|e/sec:backup")"
       "$(kb_row "📡 Сеть и DNS|e/sec:net" "🔄 Обновления|e/updates")")
  if [[ "${3:-}" == more ]]; then
    rq+=("$(kb_row "🖥 Сервер|e/sec:server" "🔔 Оповещения|e/sec:notify")"
         "$(kb_row "👥 Доступ|e/people" "👤 Мой ящик|u/home")"
         "$(kb_row "🧹 Очистить чат|e/ask:clean" "▴ Свернуть|e/menu")")
  else
    rq+=("$(kb_row "⋯ Ещё: сервер, оповещения, доступ|e/more")")
  fi
  kb "${rq[@]}"
}

bot_screen_section() {
  local t="" d="" BOT_HDR="$1"
  local -a rows=()
  case "$1" in
    mail) t="📮 Почта"; d="Ящики, домены, журнал, спам, тест доставки."
      rows=("$(kb_row "📋 Ящики|e/boxes" "➕ Новый ящик|e/wait:mbadd")"
            "$(kb_row "🌐 Домены|e/domains" "📬 Очередь|e/queue")"
            "$(kb_row "📜 Журнал|e/log" "🗑️ Спам|e/spam")"
            "$(kb_row "✉️ Тест доставки|job:testsend" "✉️ Тест на адрес|e/wait:sendto")"
            "$(kb_row "🙋 Пользователи и заявки|e/users" "🎟 Приглашения|e/inv")"
            "$(kb_row "📥 Перенос почты|e/migrate" "📲 Инструкции|u/help")") ;;
    guard) t="🛡️ Защита и сводка"; d="Блокировки, входы в ящики, спам-фильтр, сводка."
      rows=("$(kb_row "🔓 Блокировки IP|e/unban" "🔐 Входы за сутки|e/logins")"
            "$(kb_row "🧠 Спам-фильтр|e/spamlearn" "📊 DMARC-отчёты|e/dmarc")"
            "$(kb_row "📈 Сводка в MAX|job:report" "📅 Отчёт за месяц|job:monthreport")") ;;
    net) t="📡 Сеть и DNS"; d="Релей, DNS-записи, reg.ru, мониторинг, автонастройка программ, порты."
      rows=("$(kb_row "📤 Релей|e/relay" "🌍 DNS-записи|job:dns")"
            "$(kb_row "🔄 DNS reg.ru|e/ddns" "🛰️ Мониторинг|e/monitor")"
            "$(kb_row "🪄 Автонастройка|job:clients" "🧰 Порты|job:ports")"
            "$(kb_row "🚫 Спам-листы|e/rbl" "🔒 MTA-STS|e/mtasts")") ;;
    backup) t="💾 Бэкапы"; d="Восстановление из бэкапа — только в консоли сервера (js-mail restore)."
      rows=("$(kb_row "💾 Бэкап сейчас|e/ask:backup" "🔍 Проверить бэкапы|job:bcheck")"
            "$(kb_row "📋 Снимки|job:snapshots")") ;;
    server) t="🖥 Сервер"; d="Удаление JS Mail — только в консоли сервера."
      rows=("$(kb_row "🔐 SSL-сертификаты|e/ssl" "$(if wm_rc; then echo "✉️ Roundcube|e/wmst"; else echo "☁️ Nextcloud|e/nc"; fi)")"
            "$(kb_row "🚀 Применить настройки|e/ask:install" "⚠️ Перезагрузка|e/ask:reboot")") ;;
    notify) t="🔔 Оповещения"
      d="🌙 Тихие часы: ${MAX_QUIET:-выключены} · 📩 письма в MAX: ${MAX_WATCH:-нет}"
      if [[ "${MAX_HOOK:-0}" == "1" ]]; then d+=$'\n'"⚡ События: webhook$([[ -f "$HOOK_DOWN" ]] && echo " не работает, сейчас опрос: $(h "$(<"$HOOK_DOWN")")")"
      else d+=$'\n'"📡 События: опрос (long polling)"; fi
      rows=("$(kb_row "📩 Письма в MAX|e/watch" "🌙 Тихие часы|e/quiet")"
            "$(kb_row "🧪 Пример сообщения|job:notifytest" "$([[ "${MAX_HOOK:-0}" == "1" ]] && echo "📡 Webhook: выключить|job:hookoff" || echo "⚡ Webhook: включить|job:hookon")")") ;;
    *) return 1 ;;
  esac
  rows+=("$(nav_row "sec:$1")")
  scr "$(mx_msg "${t%% *}" "${t#* }" "$(h "$d")")" "$(kb "${rows[@]}")"
}

# Экран ящиков: кнопка на каждый ящик
# Экран ящиков: по 8 на страницу, поиск по части адреса или имени
# bot_screen_boxes [СТРАНИЦА] [ПОИСК]
bot_screen_boxes() {
  local BOT_HDR="boxes" BOT_ACT="boxes" pg="${1:-1}" q="${2:-}" acc a used q2 d line n=0 per=8 pages i=0
  local -a L=() rows=() all=()
  [[ "$pg" =~ ^[0-9]+$ ]] && (( pg >= 1 )) || pg=1
  acc=$(st_cli query account --fields emailAddress,usedDiskQuota,quotas,description --json 2>/dev/null | \
    jq -r '[(.emailAddress // ""), (.usedDiskQuota // 0), (.quotas.maxDiskQuota // 0), (.description // "")] | map(tostring) | join("\t")' 2>/dev/null | sort)
  while IFS=$'\t' read -r a used q2 d; do
    [[ -n "$a" ]] || continue
    if [[ -n "$q" && "${a,,}" != *"${q,,}"* && "${d,,}" != *"${q,,}"* ]]; then continue; fi
    all+=("$a"$'\t'"$used"$'\t'"$q2"$'\t'"$d")
  done <<<"$acc"
  n=${#all[@]}
  pages=$(( (n + per - 1) / per )); (( pages >= 1 )) || pages=1
  (( pg <= pages )) || pg=$pages
  for line in "${all[@]:$(( (pg - 1) * per )):$per}"; do
    IFS=$'\t' read -r a used q2 d <<<"$line"
    i=$(( i + 1 ))
    if (( q2 > 0 )); then L+=("📮 <b>$(h "$(nolink "$a")")</b>${d:+ · $(h "$d")}" "      $(tbar "$used" "$q2" 10) $(( used * 100 / q2 ))% · $(human_bytes "$used") из $(human_bytes "$q2")")
    else L+=("📮 <b>$(h "$(nolink "$a")")</b>${d:+ · $(h "$d")}" "      💽 $(human_bytes "$used") · без ограничения"); fi
    rows+=("$(kb_row "📮 $a|e/mb:$a")")
  done
  (( n > 0 )) || L+=("$( [[ -n "$q" ]] && echo "Ничего не нашлось по «$(h "$q")»." || echo "Ящиков пока нет.")")
  if (( pages > 1 )); then
    local -a pn=()
    (( pg > 1 )) && pn+=("‹ $(( pg - 1 ))|e/boxes:$(( pg - 1 ))${q:+:$q}")
    pn+=("$pg из $pages|e/boxes:$pg${q:+:$q}")
    (( pg < pages )) && pn+=("$(( pg + 1 )) ›|e/boxes:$(( pg + 1 ))${q:+:$q}")
    rows+=("$(kb_row "${pn[@]}")")
  fi
  if [[ -n "$q" ]]; then rows+=("$(kb_row "🔎 Другой поиск|e/wait:boxq" "✖ Сбросить|e/boxes")")
  else rows+=("$(kb_row "🔎 Найти|e/wait:boxq" "➕ Новый ящик|e/wait:mbadd")"); fi
  rows+=("$(nav_row boxes)")
  scr "$(mx_msg "📋" "Ящики: $n${q:+ · «$q»}" "${L[@]}")" "$(kb "${rows[@]}")"
}

# Экран одного ящика
# Карточка ящика: адрес, шкала места, последний вход, что включено; действия по две в ряд,
# редкие — в «⋯ Ещё», опасные — последним рядом
bot_screen_mb() {
  local BOT_HDR="" BOT_ACT="mb:$1"
  local a="$1" id info acc used q d fw vac napp w
  id=$(mb_resolve "$a")
  [[ -n "$id" ]] || { scr "$(mx_msg "❓" "Ящика $(h "$a") нет")" "$(kb "$(nav_row "mb:$a")")"; return 0; }
  acc=$(st_cli get account "$id" --json 2>/dev/null)
  used=$(jq -r '.usedDiskQuota // 0' <<<"$acc"); q=$(jq -r '.quotas.maxDiskQuota // 0' <<<"$acc"); d=$(jq -r '.description // ""' <<<"$acc")
  info=$(jm "$(jq -cn --arg i "$id" --arg n "$FWD_RULE" '[
      ["x:MailRule/get", {accountId: $i}, "0"], ["VacationResponse/get", {accountId: $i}, "1"],
      ["x:AppPassword/query", {accountId: $i}, "2"]]')" 2>/dev/null || true)
  fw=$(jq -r --arg n "$FWD_RULE" '[.methodResponses[0][1].list[]? | select(.name == $n) | .actions.redirect.addresses | keys[]] | join(", ")' <<<"$info" 2>/dev/null)
  vac=$(jq -r '.methodResponses[1][1].list[0].isEnabled // false' <<<"$info" 2>/dev/null)
  napp=$(jq -r '.methodResponses[2][1].ids | length' <<<"$info" 2>/dev/null)
  w="выкл"; [[ " $MAX_WATCH " == *" $a "* ]] && w="вкл"
  local snd; snd=$(jq -r 'if (.permissions["@type"] == "Merge" and (.permissions.disabledPermissions.emailSend // false)) then "off" else "on" end' <<<"$acc" 2>/dev/null)
  local lts=0 lvia="" lapp=0 lweb=0 lt via=""
  read -r lts lvia lapp lweb < <(seen_all | jq -r --arg a "$a" "$JQ_SEEN"' seen(.; $a) | [(.mail.ts // 0), (if (.mail.via // "") == "" then "-" else .mail.via end), .app, .web] | map(tostring) | join(" ")' 2>/dev/null || echo "0 - 0 0")
  lt=${lts:-0}; via="${lvia:--}"
  (( ${lapp:-0} > lt )) && { lt=$lapp; via="мини-приложение"; }
  (( ${lweb:-0} > lt )) && { lt=$lweb; via="сайт"; }
  [[ "$via" != "-" ]] || via=""
  local -a L=()
  [[ -n "$d" ]] && L+=("👤 $(h "$d")")
  if (( q > 0 )); then L+=("$(tbar "$used" "$q" 10) <b>$(( used * 100 / q ))%</b>" "💽 $(human_bytes "$used") из $(human_bytes "$q")")
  else L+=("💽 $(human_bytes "$used") · без ограничения размера"); fi
  if (( lt > 0 )); then L+=("🕐 Вход: $(ago "$lt")${via:+ · $(h "$via")}"); else L+=("🕐 Входов ещё не было"); fi
  L+=("" "↪️ Пересылка $( [[ -n "$fw" ]] && echo "✅ → $(h "$(nolink "$fw")")" || echo "➖")"
      "🏖️ Автоответ $( [[ $vac == true ]] && echo ✅ || echo ➖) · 📩 В MAX $( [[ $w == вкл ]] && echo ✅ || echo ➖) · 🔑 Паролей: ${napp:-0}")
  [[ "$snd" != off ]] || L+=("⛔ <b>Отправка запрещена</b>")
  local ul; if ul=$(mu_line_addr "$a"); then L+=("👤 В MAX: $(h "$(cut -f4 <<<"$ul")")"); fi
  scr "$(mx_msg "📮" "$a" "${L[@]}")" "$(kb \
    "$(kb_row "🔐 Новый пароль|e/ask:mbpass:$a" "🔑 Пароль приложения|e/mbapp:$a")" \
    "$(kb_row "🏖️ Автоответ: $( [[ $vac == true ]] && echo выкл. || echo вкл.)|e/mbvac:$a" "↪️ Пересылка|e/wait:fwd:$a")" \
    "$(kb_row "📏 Размер ящика|e/qpick:$a" "📩 В MAX: $( [[ $w == вкл ]] && echo выкл. || echo вкл.)|e/mbwatch:$a")" \
    "$(kb_row "⋯ Ещё: журнал, спам, копия, адрес|e/mbx:$a")" \
    "$(kb_row "$( [[ "$snd" == off ]] && echo "✉️ Разрешить отправку|e/sendon:$a" || echo "⚠️ Запретить отправку|e/ask:sendoff:$a")" "⚠️ Удалить ящик|e/ask:mbdel:$a")" \
    "$(nav_row "mb:$a")")"
}

# Редкие действия с ящиком
bot_screen_mbx() {
  local BOT_HDR="" BOT_ACT="mbx:$1" a="$1"
  scr "$(mx_msg "⋯" "Ещё: $a" "📜 Журнал — письма ящика за 3 дня" "🗑️ Спам — что отсеял фильтр" "📦 Скопировать письма в другой ящик" "🔀 Сменить адрес или домен")" "$(kb \
    "$(kb_row "📜 Журнал|e/mblog:$a" "🗑️ Спам|e/mbspam:$a")" \
    "$(kb_row "📦 Скопировать письма|e/mbcp:$a" "🔀 Сменить адрес|e/mbmv:$a")" \
    "$(nav_row "mbx:$a")")"
}

# Итог проверки сделан до последней загрузки сервера — он устарел (например, «нужна перезагрузка»)
health_before_boot() { (( ${1:-0} < $(date +%s) - $(cut -d. -f1 /proc/uptime) )); }

# Писем за сегодня: «принято отправлено спам» из статистики
mail_today() {
  local f
  f="$STATS_DIR/$(date +%Y-%m)"
  [[ -r "$f" ]] || { echo "0 0 0"; return; }
  awk -v k="day:$(date +%d):" 'index($1, k) == 1 { split($1, a, ":"); s[a[3]] += $2 } END { printf "%d %d %d\n", s["in"], s["out"], s["spam"] }' "$f"
}

bot_screen_menu() { # [more]
  local BOT_HDR="panel" BOT_ACT=""
  local hts=0 hn="" hq="" hfirst="" l
  [[ -r "$HEALTH_LAST" ]] && IFS=$' \t' read -r hts hn hq hfirst <"$HEALTH_LAST"
  if [[ -z "$hn" ]]; then l="⚪ Проверка ещё не выполнялась"
  elif health_before_boot "$hts"; then l="⚪ После перезагрузки ещё не проверялось"
  elif (( hn == 0 )); then l="🟢 <b>Всё в порядке</b> · проверка $(ago "$hts")"
  else
    local hc; hc=$(health_cats)
    l="🔴 <b>Проблем: $hn</b> — $(h "$(nolink "${hc:-$hfirst}")")"
  fi
  local disk mem last=0 newv b rql="" mi mo ms nb
  disk=$(df --output=pcent / | tail -n 1 | tr -dc '0-9')
  mem=$(awk '/^MemAvailable:/{a=$2} /^MemTotal:/{t=$2} END{printf "%d", (t-a)*100/t}' /proc/meminfo)
  if s3_configured; then
    [[ -r "$BASE_DIR/last-backup" ]] && last=$(<"$BASE_DIR/last-backup")
    if (( last > 0 )); then b="💾 Бэкап $(ago "$last")"; else b="💾 Бэкапов ещё не было"; fi
  else b="💾 Бэкапы не настроены"; fi
  read -r mi mo ms < <(mail_today)
  nb=$(bot_mail_count)
  newv=$(newer_version 2>/dev/null || true)
  local nrq; nrq=$(req_count)
  if (( nrq > 0 )); then rql="🙋 <b>Ждут решения: $nrq $(plural "$nrq" заявка заявки заявок)</b>"; fi
  local pr=0
  [[ -n "$hn" ]] && ! health_before_boot "$hts" && pr=$hn
  scr "$(mx_msg "🎛" "Панель управления" "$l" ${rql:+"$rql"} \
    "📬 Сегодня: принято <b>${mi:-0}</b> · отправлено <b>${mo:-0}</b>$( (( ${ms:-0} > 0 )) && echo " · спам $ms")" \
    "📮 Ящиков: ${nb:-?} · $b" \
    "💽 Диск ${disk:-?}% · 🧠 RAM ${mem:-?}% · 🏷️ $JS_VERSION${newv:+ → ⚡ $newv}")" "$(bot_menu_kb "$nrq" "$pr" "${1:-}")"
}

# Число ящиков (кэш на 10 минут, чтобы панель открывалась быстро)
bot_mail_count() {
  local f="$BASE_DIR/.boxcount" n
  if [[ -r "$f" ]] && (( $(date +%s) - $(stat -c %Y "$f") < 600 )); then cat "$f"; return; fi
  n=$(st_cli query account --fields emailAddress --json 2>/dev/null | jq -r '.emailAddress // empty' 2>/dev/null | grep -c @ || true)
  echo "${n:-0}" | tee "$f" 2>/dev/null
}

# Панель новым сообщением; прежняя панель в этом чате удаляется, чтобы не копились
bot_send_panel() {
  local chat="$1" body resp mid prev f="$BASE_DIR/bot-panel-$1"
  body=$(bot_screen_menu)
  resp=$(bot_api POST "/messages?chat_id=$chat&disable_link_preview=true" "$(jq -c '. + {notify: true}' <<<"$body")")
  mid=$(jq -r '.message.body.mid // empty' <<<"$resp" 2>/dev/null)
  if [[ -z "$mid" ]]; then bot_send "$chat" "$(jq -r .text <<<"$body")" "$(jq -c .attachments <<<"$body")"; return 0; fi
  [[ -r "$f" ]] && prev=$(<"$f")
  [[ -z "${prev:-}" ]] || bot_api DELETE "/messages?message_id=$(jq -rn --arg m "$prev" '$m | @uri')" >/dev/null
  echo "$mid" >"$f"
}

bot_screen_status() {
  local BOT_HDR="status"
  local d mem disk days last=0 newv cu up hts=0 hn="" hq="" c
  for c in npm stalwart-mail "$(web_cont)"; do
    if container_running "$c"; then d+="🟢"; else d+="🔴"; fi
    case "$c" in npm) d+=" NPM  " ;; stalwart-mail) d+=" Stalwart  " ;; *) d+=" $(web_label)  " ;; esac
  done
  if systemctl is-active --quiet fail2ban; then d+="🟢 Fail2ban"; else d+="🔴 Fail2ban"; fi
  mem=$(awk '/^MemAvailable:/{a=$2} /^MemTotal:/{t=$2} END{printf "%.1f / %.1f ГБ", (t-a)/1048576, t/1048576}' /proc/meminfo)
  disk=$(df -k / | awk 'NR==2{printf "%.0f / %.0f ГБ (%s)", $3/1048576, $2/1048576, $5}')
  days=$(mail_cert_days)
  [[ -r "$BASE_DIR/last-backup" ]] && last=$(<"$BASE_DIR/last-backup")
  [[ -r "$HEALTH_LAST" ]] && IFS=$' \t' read -r hts hn hq _ <"$HEALTH_LAST"
  newv=$(newer_version); cu=$(container_updates)
  up=$(awk '{ s = int($1); d = int(s / 86400); hr = int(s % 86400 / 3600); m = int(s % 3600 / 60)
    if (d > 0) printf "%d дн. %d ч", d, hr; else if (hr > 0) printf "%d ч %d мин", hr, m; else printf "%d мин", m }' /proc/uptime)
  local cpu l1 l5 l15 tp sw sp
  cpu=$(cpu_pct); read -r l1 l5 l15 _ </proc/loadavg; tp=$(cpu_temp)
  sw=$(awk '/^SwapTotal:/{t=$2} /^SwapFree:/{f=$2} END{ if (t > 0) printf "%.1f / %.1f ГБ", (t-f)/1048576, t/1048576 }' /proc/meminfo)
  local -a L=("$d" "⚙️ Процессор: <b>${cpu}%</b> · нагрузка $l1 $l5 $l15 · ядер: $(nproc 2>/dev/null || echo ?)${tp:+ · 🌡 ${tp}°C}"
    "🧠 RAM: $mem ($(mem_pct)%)${sw:+ · swap $sw} · 💽 $disk")
  sp=$(sys_spark 2); [[ -z "$sp" ]] || L+=("📈 Процессор за сутки: $sp")
  sp=$(sys_spark 3); [[ -z "$sp" ]] || L+=("📈 Память за сутки: $sp")
  L+=("🐳 Контейнеры: $(docker ps -q 2>/dev/null | grep -c . || true) из $(docker ps -aq 2>/dev/null | grep -c . || true) работают")
  L+=("🩺 Проблем: ${hn:-?}$( [[ -n "$hn" ]] && printf ' (проверка %s)' "$(ago "$hts")")")
  L+=("📬 Очередь: ${hq:-?} · 🔐 SSL: ${days:-?} дн.")
  if s3_configured; then
    if (( last > 0 )); then L+=("💾 Бэкап: $(when "$last")"); else L+=("💾 Бэкапов ещё не было"); fi
  else L+=("💾 Бэкапы не настроены"); fi
  L+=("🏷️ JS Mail $JS_VERSION${newv:+ → есть $newv}")
  [[ -z "$cu" ]] || L+=("📦 Обновления: $(h "$(cu_lines short | paste -sd',' - | sed 's/,/, /g')")")
  local dl; dl=$(disk_days_left)
  [[ -z "$dl" ]] || L+=("📈 Диска хватит примерно на $dl дн.")
  L+=("⏱ Сервер работает: $(h "${up:-?}")")
  scr "$(mx_msg "📊" "Состояние" "${L[@]}")" "$(kb "$(back_row status)")"
}

bot_screen_queue() {
  local q n lines au
  q=$(st_cli query queuedmessage --fields id,createdAt,recipients,flags,returnPath --json 2>/dev/null || true)
  au=$(jq -s "$JQ_QAUTO"' map(select(auto)) | length' <<<"$q" 2>/dev/null || echo 0)
  q=$(jq -c "$JQ_QAUTO"' select(auto | not)' <<<"$q" 2>/dev/null || true)
  n=$(grep -c . <<<"$q" || true)
  [[ "${au:-0}" == 0 ]] && au="" || au="⚙️ Служебных отчётов: $au — ждут чужой сервер, на вашу почту не влияют."
  lines=$(jq -r '.recipients | to_entries[] | "• \(.key) — \(.value.status["@type"] // "?")\(if .value.status.errorMessage then ": " + .value.status.errorMessage else "" end)"' <<<"$q" 2>/dev/null | head -n 10 | cut -c1-160)
  if (( ${n:-0} > 0 )); then
    scr "$(mx_msg "📬" "Очередь отправки: ${n:-0}" "$(h "$lines")" "$au" "" "Stalwart повторяет отправку сам, но после нескольких неудач — всё реже, до суток. Если причина устранена, отправьте сейчас.")" \
      "$(kb "$(kb_row "🔁 Отправить сейчас|e/qretry")" "$(back_row queue)")"
  else
    scr "$(mx_msg "📬" "Очередь отправки: 0" "Пусто — все письма ушли." "$au")" "$(kb "$(back_row queue)")"
  fi
}

bot_screen_ssl() {
  local l id dn d mark
  local -a L=() rows=()
  if ! l=$(ssl_list 2>/dev/null); then
    scr "$(mx_msg "🔐" "SSL-сертификаты" "Nginx Proxy Manager не ответил — попробуйте через минуту.")" "$(kb "$(back_row ssl)")"; return 0
  fi
  while IFS=$'\t' read -r id dn d; do
    [[ -n "$id" ]] || continue
    if [[ -z "$d" ]]; then mark="▫️"; elif (( d < 0 )); then mark="⛔"; elif (( d < 14 )); then mark="⚠️"; else mark="✅"; fi
    L+=("$mark $(h "$dn") — $( [[ -z "$d" ]] && echo "срок неизвестен" || { (( d < 0 )) && echo "<b>истёк</b>" || echo "ещё $d дн."; })")
    (( ${#rows[@]} < 8 )) && rows+=("$(kb_row "🔄 Продлить ${dn%% *}|sslrenew:$id")")
  done <<<"$l"
  (( ${#L[@]} )) || L=("Сертификатов Let's Encrypt пока нет — они выпускаются при установке.")
  (( ${#rows[@]} < 2 )) || rows+=("$(kb_row "🔄 Продлить все|sslrenew:all")")
  rows+=("$(kb_row "📮 Передать в почту|job:synccerts")" "$(back_row ssl)")
  scr "$(mx_msg "🔐" "SSL-сертификаты" "$(printf '%s\n' "${L[@]}")" "" "<i>Продлеваются сами за 30 дней до конца. Кнопка — если автопродление не прошло. Не чаще 5 раз в неделю на сертификат.</i>")" \
    "$(kb "${rows[@]}")"
}

bot_screen_cmd() { # ЗНАЧОК ЗАГОЛОВОК ДЕЙСТВИЕ КОМАНДА...
  local icon="$1" title="$2" act="$3" out
  shift 3
  out=$("$@" 2>&1 | bot_out 30)
  scr "$(mx_msg "$icon" "$title" "$(pre "${out:-нет данных}")")" "$(kb "$(back_row "$act")")"
}

bot_screen_updates() {
  local BOT_HDR="updates"
  local newv cu x
  refresh_latest_version >/dev/null 2>&1 || true
  newv=$(newer_version); cu=$(container_updates)
  local -a L=() rows=()
  if [[ -n "$newv" ]]; then L+=("⚡ JS Mail: <b>$newv</b> (у вас $JS_VERSION)"); rows+=("$(kb_row "⚡ Обновить JS Mail|e/ask:selfupdate")")
  else L+=("✅ JS Mail $JS_VERSION — последняя версия"); fi
  if [[ -n "$cu" ]]; then
    L+=("📦 <b>Обновления контейнеров:</b>")
    while IFS= read -r x; do [[ -z "$x" ]] || L+=("   ▫️ $(h "$x")"); done < <(cu_lines)
    rows+=("$(kb_row "🔄 Обновить контейнеры|e/ask:update")")
  else L+=("✅ Контейнеры обновлять не нужно"); fi
  local w
  for w in script containers reboot; do
    if autoupdate_has "$w"; then x="✅"; else x="⬜"; fi
    case "$w" in
      script) rows+=("$(kb_row "$x Авто: JS Mail ночью|e/autoupd:$w")") ;;
      containers) rows+=("$(kb_row "$x Авто: контейнеры по вс.|e/autoupd:$w")") ;;
      reboot) rows+=("$(kb_row "$x Авто: перезагрузка|e/autoupd:$w")") ;;
    esac
  done
  rows+=("$(kb_row "⚠️ Откатить контейнеры|e/ask:rollback")" "$(back_row updates)")
  scr "$(mx_msg "🔄" "Обновления" "${L[@]}")" "$(kb "${rows[@]}")"
}

bot_blocked_ips() {
  local jail
  if container_running stalwart-mail && st_has_auth; then
    st_cli query blockedip --fields address --json 2>/dev/null | jq -r '.address // empty' 2>/dev/null
  fi
  for jail in $(fail2ban-client status 2>/dev/null | sed -n 's/.*Jail list:[[:space:]]*//p' | tr ',' ' '); do
    fail2ban-client status "$jail" 2>/dev/null | sed -n 's/.*Banned IP list:[[:space:]]*//p' | tr ' ' '\n'
  done
}

bot_screen_unban() {
  local ips n ip
  local -a rows=() pair=()
  ips=$(bot_blocked_ips | sed 's#/32$##' | awk 'NF && !s[$0]++')
  n=$(grep -c . <<<"$ips" || true)
  while read -r ip; do
    [[ -n "$ip" ]] || continue
    pair+=("🔓 $ip|e/unban:$ip")
    if (( ${#pair[@]} == 2 )); then rows+=("$(kb_row "${pair[@]}")"); pair=(); fi
    (( ${#rows[@]} < 8 )) || break
  done <<<"$ips"
  (( ${#pair[@]} == 0 )) || rows+=("$(kb_row "${pair[@]}")")
  rows+=("$(back_row unban)")
  scr "$(mx_msg "🔓" "Заблокированные IP: ${n:-0}" \
    "$( (( ${n:-0} > 0 )) && echo "Нажмите на IP, чтобы снять блокировку (Stalwart и Fail2ban)." || echo "Никто не заблокирован.")")" "$(kb "${rows[@]}")"
}

bot_mail_accounts() {
  st_cli query account --fields emailAddress --json 2>/dev/null | jq -r '.emailAddress // empty' 2>/dev/null | sort | head -n 20
}

bot_screen_watch() {
  local a
  local -a rows=()
  while read -r a; do
    [[ -n "$a" ]] || continue
    if [[ " $MAX_WATCH " == *" $a "* ]]; then rows+=("$(kb_row "🔔 $a|e/watch:$a")"); else rows+=("$(kb_row "🔕 $a|e/watch:$a")"); fi
  done < <(bot_mail_accounts)
  rows+=("$(back_row watch)")
  scr "$(mx_msg "📩" "Новые письма в MAX" "О каждом новом письме во «Входящих» отмеченных ящиков (🔔) бот пришлёт сообщение: от кого, тема и начало текста." "Нажмите на ящик, чтобы включить или выключить.")" "$(kb "${rows[@]}")"
}

bot_screen_people() {
  local BOT_HDR="access"
  local id nm
  local -a L=() rows=()
  for id in $MAX_ADMINS; do
    nm=$(bot_people_name "$id"); L+=("👑 $(h "${nm:-администратор}") · <code>$id</code>")
    [[ $(wc -w <<<"$MAX_ADMINS") -gt 1 ]] && rows+=("$(kb_row "✖ Убрать админа ${nm:-$id}|e/rm:$id")")
  done
  L+=("" "🔔 Получают оповещения:")
  L+=("• основной чат <code>$MAX_CHAT_ID</code>")
  for id in $MAX_CHATS; do
    nm=$(bot_people_name "$id"); L+=("• $(h "${nm:-чат}") · <code>$id</code>")
    rows+=("$(kb_row "✖ Не присылать: ${nm:-$id}|e/rm:$id")")
  done
  L+=("" "Добавить человека: пусть он найдёт бота в MAX и нажмёт «Начать» — вам придёт запрос с кнопками." \
      "Группа: добавьте бота в чат администратором и нажмите в нём «Присылать сюда».")
  rows+=("$(back_row people)")
  scr "$(mx_msg "👥" "Доступ к боту" "${L[@]}")" "$(kb "${rows[@]}")"
}

bot_screen_ask() {
  local what="${1%%:*}" arg="" t="" ttl="Подтвердите" yes="✅ Да" back="e/menu" ic="❓"
  local -a L=()
  [[ "$1" == *:* ]] && arg="${1#*:}"
  case "$what" in
    backup)     ttl="Сделать бэкап сейчас?"; ic="💾"; yes="💾 Сделать бэкап"; back="e/sec:backup"
                L=("⏱ Займёт несколько минут" "📮 Почта остановится примерно на минуту") ;;
    update)     ttl="Обновить контейнеры?"; ic="🔄"; yes="🔄 Обновить"; back="e/updates"
                L=("💾 Сначала — бэкап" "↩️ При сбое — автоматический откат" "⏱ Почта и сайты недоступны пару минут") ;;
    rollback)   ttl="Откатить контейнеры?"; ic="⚠️"; yes="⚠️ Откатить"; back="e/updates"
                L=("NPM и Stalwart вернутся к версиям до последнего обновления.") ;;
    selfupdate) ttl="Обновить JS Mail?"; ic="⚡"; yes="⚡ Обновить"; back="e/updates"
                L=("Будет установлена новая версия $(newer_version 2>/dev/null)." "Почта не останавливается.") ;;
    reboot)     ttl="Перезагрузить сервер?"; ic="⚠️"; yes="🔁 Перезагрузить"; back="e/sec:server"
                L=("⏱ Почта и сайты будут недоступны 1–3 минуты" "📩 Бот напишет до и после перезагрузки") ;;
    install)    ttl="Применить настройки?"; ic="🚀"; yes="🚀 Применить"; back="e/sec:server"
                L=("Повторная установка (js-mail install) ничего не удаляет." "⏱ Займёт несколько минут") ;;
    mbpass)     ttl="Новый пароль для ящика?"; ic="🔐"; yes="🔐 Сменить пароль"; back="e/mb:$arg"
                L=("📮 $(h "$(nolink "$arg")")" "Старый пароль перестанет работать — на телефонах и в программах его нужно будет ввести заново.") ;;
    mbdel)      ttl="Удалить ящик?"; ic="🔴"; yes="🗑 Удалить навсегда"; back="e/mb:$arg"
                local id acc used al
                id=$(mb_resolve "$arg"); acc=$(st_cli get account "$id" --json 2>/dev/null)
                used=$(jq -r '.usedDiskQuota // 0' <<<"$acc" 2>/dev/null); al=$(jq -r '[.emailAddress[]?] | length' <<<"$acc" 2>/dev/null)
                [[ "$al" =~ ^[0-9]+$ ]] || al=1; [[ "$used" =~ ^[0-9]+$ ]] || used=0
                L=("📮 $(h "$(nolink "$arg")")" "" "<b>Удалится:</b>" "• все письма и папки — $(human_bytes "${used:-0}")"
                   "• пароль и пароли приложений")
                (( ${al:-1} > 1 )) && L+=("• псевдонимы: $(( al - 1 ))")
                mu_line_addr "$arg" >/dev/null 2>&1 && L+=("• привязка к MAX")
                L+=("" "⛔ Это необратимо.") ;;
    block)      ttl="Заблокировать IP?"; ic="🚫"; yes="🚫 Заблокировать"; back="e/unban"
                L=("🌐 $(h "$arg")" "С него нельзя будет войти в почту 30 дней.") ;;
    sendoff)    ttl="Запретить отправку?"; ic="⚠️"; yes="⛔ Запретить"; back="e/mb:$arg"
                L=("📮 $(h "$(nolink "$arg")")" "Входить и читать почту можно будет, отправлять — нет." "Пригодится, если ящик взломан и с него идёт рассылка.") ;;
    ncpass)     ttl="Новый пароль в Nextcloud?"; ic="🔐"; yes="🔐 Сменить"; back="e/ncu:$arg"
                L=("👤 $(h "$arg")" "Пароль почтового ящика не изменится.") ;;
    ncoff)      ttl="Отключить пользователя Nextcloud?"; ic="⚠️"; yes="⛔ Отключить"; back="e/ncu:$arg"
                L=("👤 $(h "$arg")" "Войти он не сможет, файлы сохранятся.") ;;
    wmrc)       ttl="Перейти на Roundcube?"; ic="✉️"; yes="✉️ Перейти"; back="e/nc"
                L=("Roundcube — только веб-почта, около 100 МБ памяти." "☁️ Nextcloud остановится: файлы, календари и контакты станут недоступны, но его данные сохранятся — можно вернуться."
                   "" "🌐 Адрес: <b>$(h "$(nolink "webmail.$MAIL_DOMAIN")")</b> — нужна A-запись на этот сервер" "💾 Сначала — бэкап (если настроен)" "📮 Почта не останавливается" "⏱ Займёт несколько минут") ;;
    wmnc)       ttl="Перейти на Nextcloud?"; ic="☁️"; yes="☁️ Перейти"; back="e/wmst"
                L=("Nextcloud — облако: файлы, календари, контакты и почта. Нужно от 4 ГБ памяти." "✉️ Roundcube остановится."
                   "" "🌐 Адрес: <b>$(h "$(nolink "cloud.$MAIL_DOMAIN")")</b> — нужна A-запись на этот сервер" "💾 Сначала — бэкап (если настроен)" "📮 Почта не останавливается"
                   "🧭 Новый Nextcloud потом настраивается в мастере AIO (адрес пришлёт бот)") ;;
    ncapps)     ttl="Обновить приложения Nextcloud?"; ic="🧩"; yes="🧩 Обновить"; back="e/nc"; L=("⏱ Займёт пару минут") ;;
    clean)      ttl="Очистить чат?"; ic="🧹"; yes="🧹 Очистить"; back="e/menu"
                L=("Удалятся все сообщения бота в этом чате." "Ваши сообщения останутся. Самые старые MAX может не дать удалить.") ;;
    unlink)     ttl="Отвязать от ящика?"; ic="⚠️"; yes="✖ Отвязать"; back="e/users"
                L=("👤 $(h "$(bot_people_name "$arg")$(mu_line "$arg" 2>/dev/null | cut -f4)")" "📮 $(h "$(nolink "$(mu_addr "$arg" 2>/dev/null)")")" "" "Ящик и письма не тронутся — человек просто не сможет управлять им из MAX.") ;;
    mbcp)       local cf cr cm; IFS=/ read -r cf cr cm <<<"$arg"; back="e/mbcp:$cf"; ic="📦"
                case "$cm" in f) ttl="Скопировать письма?"; yes="📦 Скопировать"; L=("$(h "$cf") → $(h "$cr")" "В папку «Из $(h "$cf")».") ;;
                  m) ttl="Скопировать письма?"; yes="📦 Скопировать"; L=("$(h "$cf") → $(h "$cr")" "В те же папки.") ;;
                  v) ttl="Перенести письма?"; ic="⚠️"; yes="📦 Перенести"; L=("$(h "$cf") → $(h "$cr")" "Из $(h "$cf") письма будут удалены.") ;; *) return 1 ;; esac ;;
    mtaenf)     ttl="Включить строгий MTA-STS?"; ic="🔒"; yes="🔒 Включить"; back="e/mtasts"
                L=("Серверы Gmail, Mail.ru и др. перестанут передавать вам почту без шифрования." "⚠️ Если сертификат $(h "$(nolink "$MAIL_HOSTNAME")") истечёт, почта перестанет приходить — проверка здоровья предупреждает за 14 дней." "" "После включения обновите у регистратора TXT-запись _mta-sts — я покажу значение.") ;;
    mtatest)    ttl="Вернуть режим проверки?"; ic="🧪"; yes="🧪 Вернуть"; back="e/mtasts"
                L=("Почта снова будет доставляться и без шифрования, ошибки — только в отчётах." "Потом обновите у регистратора TXT-запись _mta-sts.") ;;
    mbren)      ttl="Сменить адрес?"; ic="🔀"; yes="🔀 Сменить"; back="e/mb:${arg%%/*}"
                L=("$(h "${arg%%/*}") → <b>$(h "${arg#*/}")</b>" "Письма, папки и пароль останутся; старый адрес станет псевдонимом.") ;;
    *) return 1 ;;
  esac
  scr "$(mx_msg "$ic" "$ttl" "${L[@]}")" "$(kb "$(kb_row "$yes|e/do:$(date +%s):$1" "✖ Отмена|$back")")"
}

