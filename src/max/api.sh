# ============================================================================
# Мессенджер MAX
# ============================================================================
# max_api МЕТОД путь [JSON]
max_api() {
  local method="$1" path="$2" body="${3:-}" args=()
  args=(-sS -m 100 -X "$method")
  if [[ -n "$body" ]]; then args+=(-H 'Content-Type: application/json' --data "$body"); fi
  printf 'header = "Authorization: %s"\n' "$MAX_BOT_TOKEN" | curl -K - "${args[@]}" "$MAX_API$path"
}

# max_post ЧАТ JSON — 0, если MAX принял сообщение (превью ссылок отключено: иначе под
# каждым сообщением появлялась бы карточка сайта)
max_post() {
  local code
  code=$(printf 'header = "Authorization: %s"\n' "$MAX_BOT_TOKEN" \
    | curl -K - -sS -m 20 -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' \
      --data "$2" "$MAX_API/messages?$(max_dest "$1")&disable_link_preview=true" 2>/dev/null || true)
  [[ "$code" == "200" ]]
}

# Куда писать: номер чата или «u<user_id>» — человек, чей чат с ботом ещё не известен
# (ящик зарегистрирован в мини-приложении); при первом его сообщении боту номер подставится
max_dest() { if [[ "$1" =~ ^u([0-9]+)$ ]]; then printf 'user_id=%s' "${BASH_REMATCH[1]}"; else printf 'chat_id=%s' "$1"; fi; }
mu_fix_chat() { # UID ЧАТ
  [[ -s "$MU_FILE" && "$2" =~ ^-?[0-9]+$ ]] || return 0
  awk -F'\t' -v u="$1" '$1 == u && $2 == "u" u { f = 1 } END { exit !f }' "$MU_FILE" || return 0
  awk -F'\t' -v OFS='\t' -v u="$1" -v c="$2" '$1 == u && $2 == "u" u { $2 = c } 1' "$MU_FILE" >"$MU_FILE.tmp" && mv "$MU_FILE.tmp" "$MU_FILE"
  chmod 600 "$MU_FILE"
}

# Все получатели оповещений: основной чат и добавленные (люди, группы)
max_chats() { printf '%s\n' $MAX_CHAT_ID $MAX_CHATS | awk 'NF && !seen[$0]++'; }

# max_send_to ЧАТ ТЕКСТ [КНОПКИ] — одно сообщение в один чат; если MAX не примет
# разметку, уходит простым текстом. MAX_SILENT=1 — без звука.
max_send_to() {
  local chat="$1" text="${2:0:3900}" kbd="${3:-}" plain n=true BOT_LANG=ru
  [[ "${MAX_SILENT:-0}" == "1" ]] && n=false
  [[ -n "$kbd" ]] || kbd=null
  # Человек выбрал английский — сообщение переводится (bot/i18n.sh)
  if declare -F bot_lang_chat >/dev/null && bot_lang_chat "$chat"; then BOT_LANG=en; text=$(bot_tr "$text"); kbd=$(bot_tr_json "$kbd"); fi
  max_post "$chat" "$(jq -cn --arg t "$text" --argjson k "$kbd" --argjson n "$n" \
    '{text: $t, format: "html", notify: $n} + (if $k then {attachments: $k} else {} end)')" && return 0
  if [[ "$kbd" != null ]] && grep -q '"type":"image"' <<<"$kbd"; then
    rm -f "$BOT_IMG_DIR"/*.token 2>/dev/null
    max_post "$chat" "$(jq -cn --arg t "$text" --argjson k "$(jq -c 'map(select(.type != "image"))' <<<"$kbd")" --argjson n "$n" \
      '{text: $t, format: "html", notify: $n, attachments: $k}')" && return 0
  fi
  plain=$(sed -e 's/<[^>]*>//g' -e 's/&lt;/</g; s/&gt;/>/g; s/&quot;/"/g; s/&amp;/\&/g' <<<"$text")
  max_post "$chat" "$(jq -cn --arg t "$plain" --argjson n "$n" '{text: $t, notify: $n}')"
}

# max_send ТЕКСТ [КНОПКИ] — во все чаты оповещений; текст в HTML-разметке MAX
# (<b>, <i>, <code>…). Кнопки прикрепляются, только если работает бот (js-mail bot).
max_send() {
  local text="$1" kbd="${2:-}" c rc=1
  [[ -n "$MAX_BOT_TOKEN" && -n "$MAX_CHAT_ID" ]] || return 1
  if [[ -n "$kbd" ]] && ! bot_active; then kbd=""; fi
  while read -r c; do
    if max_send_to "$c" "$text" "$kbd"; then rc=0; fi
  done < <(max_chats)
  return $rc
}

# Тихие часы (MAX_QUIET="23-8"): несрочные сообщения приходят без звука
quiet_now() { quiet_in "$MAX_QUIET"; }
# date в часовом поясе человека: tz_date ПОЯС ФОРМАТ (пустой пояс — время сервера)
tz_date() { if [[ -n "${1:-}" ]]; then TZ="$1" date "$2"; else date "$2"; fi; }
# quiet_in «23-8» — сейчас внутри промежутка часов?
# Второй аргумент — часовой пояс человека (пусто — время сервера)
quiet_in() {
  [[ "${1:-}" =~ ^([0-9]{1,2})-([0-9]{1,2})$ ]] || return 1
  local f=$(( 10#${BASH_REMATCH[1]} )) t=$(( 10#${BASH_REMATCH[2]} )) hr
  hr=$(( 10#$(tz_date "${2:-}" +%H) ))
  if (( f > t )); then (( hr >= f || hr < t )); else (( hr >= f && hr < t )); fi
}

# max_info ТЕКСТ [КНОПКИ] — несрочное сообщение: в тихие часы без звука
max_info() { if quiet_now; then MAX_SILENT=1 max_send "$@"; else max_send "$@"; fi; }

# kb_row "Текст|действие" ... — строка кнопок; kb СТРОКА... — клавиатура для сообщения
# Действие «https://…» — кнопка-ссылка, «@app» — мини-приложение бота
kb_row() {
  local b t p
  for b in "$@"; do
    t="${b%%|*}"; p="${b#*|}"
    case "$p" in
      https://*) jq -cn --arg t "$t" --arg u "$p" '{type: "link", text: $t, url: $u}' ;;
      @app)      jq -cn --arg t "$t" --arg w "$(bot_username)" '{type: "open_app", text: $t, web_app: $w}' ;;
      *)         jq -cn --arg t "$t" --arg p "$p" '{type: "callback", text: $t, payload: $p}' ;;
    esac
  done | jq -sc .
}
kb() { printf '%s\n' "$@" | jq -sc '[{type: "inline_keyboard", payload: {buttons: .}}]'; }
# kb_grid "Текст|payload"… — кнопки по две в ряд (три в ряд MAX обрезает)
kb_grid() {
  local -a rows=()
  while (( $# > 0 )); do
    if (( $# >= 2 )); then rows+=("$(kb_row "$1" "$2")"); shift 2; else rows+=("$(kb_row "$1")"); shift; fi
  done
  kb "${rows[@]}"
}

# Экранирование для HTML-разметки MAX
h() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

# mx_msg ЭМОДЗИ ЗАГОЛОВОК [строка...] — оформленное сообщение:
#   ✅ Заголовок (жирный)
#   🖥 JS Mail · сервер (курсив)
#   (пустая строка, затем строки текста — уже в HTML, данные экранируйте через h)
# Имя сервера без ссылки: MAX делает из mail.example.com ссылку и карточку сайта под
# сообщением; точка-заменитель «․» (U+2024) выглядит так же, но ссылкой не становится
nolink() { printf '%s' "${1//./․}"; }

# Почтовые домены для линии: «example․com · example․org» (больше двух — «+N»), без ссылок
mx_doms() {
  local ds s
  mapfile -t ds < <(mail_domains)
  if (( ${#ds[@]} )); then
    s="${ds[0]}"
    (( ${#ds[@]} < 2 )) || s+=" · ${ds[1]}"
    (( ${#ds[@]} < 3 )) || s+=" +$(( ${#ds[@]} - 2 ))"
  else
    s="${MAIL_HOSTNAME:-$(hostname)}"
  fi
  nolink "$s"
}

# Линия с почтовыми доменами посередине: ━━━ example․com ━━━ (длина — js-mail notify-width)
mx_rule() {
  local host="$1" n="$2" l r
  l=$(( (n - ${#host} - 2) / 2 )); (( l >= 2 )) || l=2
  r=$(( n - ${#host} - 2 - l )); (( r >= 2 )) || r=2
  printf '%s <i>%s</i> %s' "$(printf '━%.0s' $(seq 1 "$l"))" "$(h "$host")" "$(printf '━%.0s' $(seq 1 "$r"))"
}

# mx_msg ЗНАЧОК ЗАГОЛОВОК [СТРОКА…] — сообщение MAX. Две строки шапки: заголовок и линия
# с именем сервера; линия одной длины делает сообщения одинаковой ширины (MAX подбирает
# ширину по самой длинной строке). Короткое сообщение (одна строка текста) — без линии.
mx_msg() {
  local icon="$1" title="$2" out l n=0 host rule="${MAX_RULE:-24}"
  shift 2
  host=$(mx_doms)
  [[ "$rule" =~ ^[0-9]+$ ]] || rule=24
  for l in "$@"; do
    [[ -z "$l" ]] || n=$(( n + 1 ))
    [[ "$l" != *$'\n'* ]] || n=$(( n + 1 ))
  done
  if (( n <= 1 || rule == 0 )); then
    out="$icon <b>$(h "$title")</b> · <i>$(h "$host")</i>"
  else
    out="$icon <b>$(h "$title")</b>"$'\n'"$(mx_rule "$host" "$rule")"
  fi
  if [[ -n "${BOT_ACT:-}" ]]; then
    local cr; cr=$(nav_crumb "$BOT_ACT")
    [[ -z "$cr" ]] || out="<i>$(h "$(nolink "$cr")") ›</i>"$'\n'"$out"
  fi
  for l in "$@"; do out+=$'\n'"$l"; done
  printf '%s' "$out"
}

# plural N один два пять — «1 событие», «2 события», «5 событий»
plural() {
  local n=$(( $1 % 100 ))
  if (( n >= 11 && n <= 14 )); then printf '%s' "$4"
  elif (( n % 10 == 1 )); then printf '%s' "$2"
  elif (( n % 10 >= 2 && n % 10 <= 4 )); then printf '%s' "$3"
  else printf '%s' "$4"; fi
}

# Заголовок и первая строка текста из готового сообщения (для коротких и ночной сводки)
mx_head() { sed -n '1{s| · <i>[^<]*</i>$||;p;q}' <<<"$1"; }
mx_first() { sed -n '2,${/^━/d;/^[[:space:]]*$/d;p;q}' <<<"$1"; }

# Метка важности в начале оповещения: ошибка — 🔴, предупреждение — 🟡, успех — 🟢
mx_level() {
  local first="${1%%$'\n'*}" rest="" ic
  [[ "$1" == *$'\n'* ]] && rest="${1#*$'\n'}"
  ic="${first%% *}"
  case "$ic" in
    "❌"|"⛔"|"🚨"|"🔥"|"💥"|"🆘") first="🔴 ${first#* }" ;;
    "⚠️"|"⚠") first="🟡 ${first#* }" ;;
    "✅"|"🎉") first="🟢 ${first#* }" ;;
  esac
  printf '%s%s' "$first" "${rest:+$'\n'$rest}"
}
# Кнопка под оповещением по его смыслу (новым сообщением, оповещение остаётся в чате)
notify_kb() {
  # Заглавные буквы перечислены явно: в cron бывает локаль C, и ${t,,} кириллицу не понизит
  local t="${1%%$'\n'*}" p="🏠 Панель|menu"
  case "$t" in
    *[Бб]экап*|*[Сс]нимок*|*[Вв]осстановл*) p="💾 Бэкапы|sec:backup" ;;
    *SSL*|*[Сс]ертификат*) p="🔐 SSL-сертификаты|ssl" ;;
    *[Оо]черед*) p="📬 Очередь|queue" ;;
    *[Зз]аблокир*|*[Пп]одбор*|*[Аа]так*) p="🔓 Блокировки IP|unban" ;;
    *[Оо]бновлен*|*[Вв]ерси*) p="🔄 Обновления|updates" ;;
    *[Дд]иск*|*[Пп]амят*|*RAM*|*[Пп]роцессор*|*[Нн]агрузк*|*[Пп]ерезагру*) p="📊 Состояние|status" ;;
    *DNS*|*[Дд]омен*|*IP\ сервера*) p="📡 Сеть и DNS|sec:net" ;;
    *[Зз]аявк*) p="🙋 Заявки|users" ;;
    *[Яя]щик*|*[Рр]азмер*) p="📋 Ящики|boxes" ;;
    *[Пп]роблем*|*[Пп]ровер*|*не\ работает*|*[Оо]становлен*|*не\ запуст*) p="🩺 Проблемы|hres" ;;
  esac
  kb "$(kb_row "$p")"
}

# Уведомление, которое никогда не прерывает основную операцию: notify — важное (со звуком),
# notify_info — несрочное (в тихие часы без звука). Второй аргумент — кнопки.
notify() {
  local k="${2:-}"
  notif_add "$1"
  if [[ -z "$k" && "${BTN_RETRY:-0}" == "1" ]]; then k=$(kb "$(kb_row "💾 Повторить бэкап|ask:backup")"); fi
  if [[ -n "${MAX_BOT_TOKEN:-}" && -n "${MAX_CHAT_ID:-}" ]]; then
    [[ -n "$k" ]] || k=$(notify_kb "$1")
    max_send "$(mx_level "$1")" "$k" || warn "Не удалось отправить сообщение в MAX."
  fi
}
# notify_info ТЕКСТ [КНОПКИ] [full] — об удачном: заголовок и главная строка, без звука
# (full — целиком). В тихие часы не отправляется сразу, а копится в утреннюю сводку.
DIGEST_FILE="$BASE_DIR/max-digest"
notify_info() {
  notif_add "$1" info
  [[ -n "${MAX_BOT_TOKEN:-}" && -n "${MAX_CHAT_ID:-}" ]] || return 0
  local t="$1" hd f1
  hd=$(mx_head "$t"); f1=$(mx_first "$t")
  if quiet_now; then
    { printf '%s\n' "$hd"; [[ -z "$f1" ]] || printf '      %s\n' "$f1"; printf '%s\n' "$(date +%H:%M)"; } \
      | jq -Rsc 'split("\n") | {h: .[0], t: (.[1:-2] | join("\n")), at: .[-2]}' >>"$DIGEST_FILE" 2>/dev/null && return 0
  fi
  [[ "${3:-}" == "full" ]] || t="$hd · <i>$(h "$(nolink "${MAIL_HOSTNAME:-$(hostname)}")")</i>${f1:+$'\n'$f1}"
  MAX_SILENT=1 max_send "$(mx_level "$t")" "${2:-$(notify_kb "$t")}" || warn "Не удалось отправить сообщение в MAX."
}

# Утренняя сводка: всё несрочное за тихие часы — одним сообщением (из cron и бота)
digest_flush() {
  [[ -s "$DIGEST_FILE" ]] || return 0
  quiet_now && return 0
  local tmp="$DIGEST_FILE.$$" n l
  mv -f "$DIGEST_FILE" "$tmp" 2>/dev/null || return 0
  local -a L=()
  while IFS= read -r l; do L+=("$l"); done < <(jq -r '"\(.h) <i>\(.at)</i>" + (if .t != "" then "\n" + .t else "" end)' "$tmp" 2>/dev/null)
  n=$(grep -c . "$tmp")
  if (( ${#L[@]} > 0 )) && max_send "$(mx_msg "🌅" "За ночь: $n $(plural "$n" событие события событий)" "${L[@]}")"; then
    rm -f "$tmp"
  else
    cat "$tmp" >>"$DIGEST_FILE"; rm -f "$tmp"
  fi
}

# Длина линии под заголовком сообщений MAX (от неё зависит ширина коротких сообщений)
do_notify_width() (
  local n="${1:-}"
  max_configured || die "MAX не настроен: js-mail notify-setup"
  if [[ -z "$n" ]]; then
    kv "📏" "Линия" "$MAX_RULE символов"
    has_tty || return 0
    note "Больше — сообщения шире; если линия переносится на вторую строку, уменьшите. 0 — без линии."
    ask n "Длина линии (12–40)" "$MAX_RULE"
  fi
  [[ "$n" =~ ^[0-9]+$ ]] && (( n == 0 || (n >= 8 && n <= 60) )) || die "Длина — число от 8 до 60 или 0."
  MAX_RULE="$n"
  save_notify
  max_send "$(mx_msg "📏" "Пример ширины" "Линия: $n символов." "Так выглядят все сообщения JS Mail.")" \
    && ok "Сохранено: $n. Пример отправлен в MAX." || warn "Сохранено: $n, но MAX не принял сообщение."
)

