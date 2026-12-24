# ============================================================================
# Бот MAX: панель управления кнопками (только администраторам), запросы доступа,
# недоставленные письма, уведомления о новых письмах. Служба js-mail-bot.
# ============================================================================
BOT_UNIT="/etc/systemd/system/js-mail-bot.service"
BOT_OFF="$BASE_DIR/bot-off"
BOT_MARKER="$BASE_DIR/bot-marker"
BOT_PEOPLE="$BASE_DIR/max-people"
BOT_LOG="/var/log/js-mail-bot.log"

bot_active() { systemctl is-active --quiet js-mail-bot 2>/dev/null; }

bot_install() {
  max_configured || return 1
  cat >"$BOT_UNIT" <<EOF
[Unit]
Description=JS Mail: бот MAX (кнопки, недоставленные и новые письма)
After=network-online.target docker.service
Wants=network-online.target

[Service]
ExecStart=$LINK_PATH bot run
Restart=always
RestartSec=10
StandardOutput=append:$BOT_LOG
StandardError=append:$BOT_LOG

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable js-mail-bot >/dev/null 2>&1 || true
  systemctl restart js-mail-bot
}

# При установке и обновлении: бот работает, если настроен MAX и его не выключали
bot_sync() {
  if max_configured && [[ ! -f "$BOT_OFF" ]]; then bot_install >/dev/null 2>&1 || true; fi
}

bot_api() { max_api "$@" 2>/dev/null; }
strip_ansi() { sed -E $'s/\x1b\\[[0-9;?]*[A-Za-z]//g; s/\r//g'; }
# Вывод команды для сообщения: без цвета, не длиннее N символов
# Длинные строки сокращаются, кроме ключей DKIM: их копируют к регистратору целиком
bot_out() {
  strip_ansi | grep -v -e '^[[:space:]]*$' -e '^━━━' -e 'js-mail ' | sed 's/^   //' | tail -n "${1:-30}" \
    | awk '{ if (length($0) > 200 && $0 !~ /v=DKIM1|k=rsa|k=ed25519/) print substr($0, 1, 199) "…"; else print }'
}

# Имя человека для списков: «Имя Фамилия (@ник)»
bot_name_of() { jq -r '[.first_name, .last_name] | map(select(. != null and . != "")) | join(" ")' <<<"$1" 2>/dev/null; }
bot_people_set() { # ID ВИД ИМЯ
  { [[ -r "$BOT_PEOPLE" ]] && awk -F'\t' -v i="$1" '$1 != i' "$BOT_PEOPLE"; printf '%s\t%s\t%s\n' "$1" "$2" "$3"; } >"$BOT_PEOPLE.tmp"
  mv "$BOT_PEOPLE.tmp" "$BOT_PEOPLE"
}
bot_people_name() { [[ -r "$BOT_PEOPLE" ]] || return 0; awk -F'\t' -v i="$1" '$1 == i { print $3; exit }' "$BOT_PEOPLE"; }

words_add() { local l="$1" w="$2"; [[ " $l " == *" $w "* ]] && { printf '%s' "$l"; return; }; printf '%s' "${l:+$l }$w"; }
words_del() { local w out=""; for w in $1; do [[ "$w" == "$2" ]] || out="${out:+$out }$w"; done; printf '%s' "$out"; }

# Администратор ли нажал/написал. Пока администратора нет, им становится тот,
# кто пишет из основного чата-диалога (это и есть владелец, подключивший бота).
bot_is_admin() {
  local uid="$1" chat="$2" ctype="$3"
  [[ "$uid" =~ ^[0-9]+$ ]] || return 1
  [[ " $MAX_ADMINS " == *" $uid "* ]] && return 0
  if [[ -z "$MAX_ADMINS" && "$chat" == "$MAX_CHAT_ID" && "$ctype" == "dialog" ]]; then
    MAX_ADMINS="$uid"; save_notify
    return 0
  fi
  return 1
}

# bot_send ЧАТ ТЕКСТ [КНОПКИ] — ответ бота в конкретный чат
bot_send() { max_send_to "$@" >/dev/null 2>&1 || true; }

# bot_answer CALLBACK_ID [СООБЩЕНИЕ_JSON] [УВЕДОМЛЕНИЕ] — ответ на нажатие:
# заменить сообщение с кнопками и/или показать короткое уведомление
bot_answer() {
  local body m="${2:-}"
  if bot_loader_stop && [[ -z "$m" ]]; then
    # «⏳ Загружаю…» уже показано, а ответ без экрана — не оставлять сообщение пустым
    if [[ "${BOT_LKIND:-e}" == "u" ]]; then m=$(scr "$(mx_msg "✔" "Готово")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")")
    else m=$(scr "$(mx_msg "✔" "Готово")" "$(kb "$(kb_row "🏠 Панель|menu")")"); fi
  fi
  local nt="${3:-}"
  if [[ "${BOT_LANG:-}" == en ]]; then m=$(bot_tr_json "$m"); nt=$(bot_tr "$nt"); fi
  body=$(jq -cn --argjson m "${m:-null}" --arg n "$nt" \
    '(if $m then {message: $m} else {} end) + (if $n != "" then {notification: $n} else {} end)')
  local resp
  resp=$(bot_api POST "/answers?callback_id=$(jq -rn --arg c "$1" '$c | @uri')" "$body") || true
  if ! jq -e '.success == true' >/dev/null 2>&1 <<<"$resp" && bot_img_failed "$body" "$resp"; then
    body=$(jq -c 'if .message.attachments then .message.attachments |= map(select(.type != "image")) else . end' <<<"$body")
    bot_api POST "/answers?callback_id=$(jq -rn --arg c "$1" '$c | @uri')" "$body" >/dev/null || true
  fi
}

# Экран собирается дольше 1,5 секунды — сообщение с кнопками сразу меняется на «⏳ Загружаю…»
# (и повторные нажатия не уходят), потом bot_answer ставит готовый экран
bot_loader_start() { # e|u
  BOT_LOADER=""; BOT_LKIND="${1:-e}"
  [[ -n "${BOT_MID:-}" ]] || return 0
  BOT_LDONE=$(mktemp); rm -f "$BOT_LDONE"
  (
    for _ in 1 2 3 4 5; do sleep 0.3; [[ ! -e "$BOT_LDONE" ]] || exit 0; done
    : >"$BOT_LDONE.fired"
    bot_api PUT "/messages?message_id=$(jq -rn --arg m "$BOT_MID" '$m | @uri')" \
      "$(jq -cn --arg t "$(bot_tr "$(mx_msg "⏳" "Загружаю…")")" '{text: $t, format: "html", attachments: []}')" >/dev/null 2>&1 || true
  ) &
  BOT_LOADER=$!
}
# 0 — «Загружаю…» успело показаться
bot_loader_stop() {
  [[ -n "${BOT_LOADER:-}" ]] || return 1
  local fired=1
  : >"$BOT_LDONE"
  wait "$BOT_LOADER" 2>/dev/null || true
  [[ -e "$BOT_LDONE.fired" ]] && fired=0
  rm -f "$BOT_LDONE" "$BOT_LDONE.fired"; BOT_LOADER=""
  return "$fired"
}

# scr ТЕКСТ [КНОПКИ] — экран бота (тело сообщения)
# Картинки-шапки экранов бота: assets/bot/<имя>.jpg из репозитория, один раз загружаются в MAX,
# дальше к сообщению прикрепляется код картинки (токен). Нет картинки — экран без шапки.
BOT_IMG_DIR="$BASE_DIR/bot-img"
BOT_IMGS="panel status check mail guard net backup updates server notify access my boxes users domains webmail"
# Загрузить картинку в MAX → код (токен) для вложения
max_img_token() { # ФАЙЛ .jpg|.png
  local url ty=image/jpeg
  [[ "$1" != *.png ]] || ty=image/png
  url=$(bot_api POST "/uploads?type=image" | jq -r '.url // empty' 2>/dev/null)
  [[ "$url" == https://* ]] || return 0
  printf 'header = "Authorization: %s"\n' "$MAX_BOT_TOKEN" | curl -K - -sS -m 60 -F "data=@$1;type=$ty" "$url" 2>/dev/null \
    | jq -r '[.photos // {} | to_entries[] | .value.token // empty][0] // .token // empty' 2>/dev/null
}
bot_img_sync() {
  local base="${GITHUB_REPO_URL%/*}/assets/bot" n f tok
  [[ "$base" == https://* ]] || return 0
  mkdir -p "$BOT_IMG_DIR" && chmod 700 "$BOT_IMG_DIR"
  for n in $BOT_IMGS; do
    f="$BOT_IMG_DIR/$n.jpg"
    if [[ ! -s "$f" || -n "$(find "$f" -mtime +7 2>/dev/null)" ]]; then
      if curl -fsSL -m 20 --max-filesize 3145728 -o "$f.tmp" "$base/$n.jpg" 2>/dev/null && [[ "$(head -c 3 "$f.tmp" | od -An -tx1 | tr -d ' \n')" == "ffd8ff" ]]; then
        if ! cmp -s "$f.tmp" "$f"; then mv -f "$f.tmp" "$f"; rm -f "$BOT_IMG_DIR/$n.token"; else rm -f "$f.tmp"; touch "$f"; fi
      else
        rm -f "$f.tmp"; [[ -s "$f" ]] && touch "$f"
      fi
    fi
    [[ -s "$f" && ! -s "$BOT_IMG_DIR/$n.token" ]] || continue
    tok=$(max_img_token "$f")
    [[ -n "$tok" ]] && printf '%s\n' "$tok" >"$BOT_IMG_DIR/$n.token"
  done
}
# Кнопки (JSON) → кнопки и картинка-шапка экрана BOT_HDR, если она загружена
bot_hdr_att() {
  local k="${1:-[]}" t=""
  [[ -n "${BOT_HDR:-}" && -s "$BOT_IMG_DIR/$BOT_HDR.token" ]] && t=$(<"$BOT_IMG_DIR/$BOT_HDR.token")
  if [[ -n "$t" ]]; then jq -cn --arg t "$t" --argjson k "$k" '[{type: "image", payload: {token: $t}}] + $k'; else printf '%s' "$k"; fi
}
# Ответ MAX с ошибкой из-за картинки: забыть токены (bot_img_sync загрузит заново) и убрать картинку
bot_img_failed() { # ТЕЛО_ЗАПРОСА ОТВЕТ → 0, если в запросе была картинка
  grep -q '"type":"image"' <<<"$1" || return 1
  if grep -qiE 'attach|image|photo|token' <<<"$2"; then rm -f "$BOT_IMG_DIR"/*.token; fi
  return 0
}
scr() { jq -cn --arg t "${1:0:3900}" --argjson k "$(bot_hdr_att "${2:-[]}")" '{text: $t, format: "html", attachments: $k}'; }
