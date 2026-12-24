# Новости: строки JSON {id, ts, t — заголовок, b — текст}; итог рассылки — NEWS_ST: id, доставлено, ошибок, всего, готово
NEWS_FILE="$BASE_DIR/news"
NEWS_ST="$BASE_DIR/news-sent"
news_json() { # [N] — последние новости, новые первыми, с итогом рассылки
  local st='{}'
  [[ -s "$NEWS_FILE" ]] || { echo '[]'; return; }
  [[ -r "$NEWS_ST" ]] && st=$(jq -Rn '[inputs | split("\t") | {(.[0]): {ok: (.[1] | tonumber? // 0), bad: (.[2] | tonumber? // 0), tot: (.[3] | tonumber? // 0), done: (.[4] == "1")}}] | add // {}' "$NEWS_ST" 2>/dev/null || echo '{}')
  tail -n "${1:-20}" "$NEWS_FILE" | jq -sc --argjson st "$st" 'reverse | map(. + {sent: ($st[.id] // null)})' 2>/dev/null || echo '[]'
}
news_add() { # ЗАГОЛОВОК ТЕКСТ → id
  local id
  id=$(head -c 6 /dev/urandom | od -An -tx1 | tr -d ' \n')
  touch "$NEWS_FILE"; chmod 600 "$NEWS_FILE"
  { tail -n 99 "$NEWS_FILE"; jq -cn --arg id "$id" --arg t "$1" --arg b "$2" --argjson ts "$(date +%s)" '{id: $id, ts: $ts, t: $t, b: $b}'; } >"$NEWS_FILE.tmp" \
    && mv -f "$NEWS_FILE.tmp" "$NEWS_FILE" && chmod 600 "$NEWS_FILE"
  echo "$id"
}
news_edit() { # ID ЗАГОЛОВОК ТЕКСТ — дата и итог рассылки остаются
  [[ -s "$NEWS_FILE" ]] || return 1
  jq -c --arg id "$1" --arg t "$2" --arg b "$3" 'if .id == $id then .t = $t | .b = $b | .ed = (now | floor) else . end' "$NEWS_FILE" >"$NEWS_FILE.tmp" \
    && mv -f "$NEWS_FILE.tmp" "$NEWS_FILE" && chmod 600 "$NEWS_FILE"
}
# Разметка новости → HTML MAX: **жирный**, __курсив__, ~~зачёркнутый~~, `код`, [текст](https://…), «- » в начале строки — пункт списка.
# Сначала экранируем, потом расставляем только свои теги — чужой HTML из текста не пройдёт
news_html() {
  h "$1" | sed -E -e 's#\[([^]]+)\]\((https://[^) "]+)\)#<a href="\2">\1</a>#g' \
    -e 's#\*\*([^*]+)\*\*#<b>\1</b>#g' -e 's#__([^_]+)__#<i>\1</i>#g' -e 's#~~([^~]+)~~#<s>\1</s>#g' -e 's#`([^`]+)`#<code>\1</code>#g' \
    -e 's#^[-*] #• #'
}
news_msg() { # ЗАГОЛОВОК ТЕКСТ — сообщение MAX
  mx_msg "📣" "$1" "$(news_html "$2")" "" "<i>Все новости — в мини-приложении, «Мой ящик».</i>"
}
# Новость к назначенному времени: одна, {t, b, ts, silent}; отправляет цикл бота
NEWS_LATER="$BASE_DIR/news-later"
news_later_json() { if [[ -s "$NEWS_LATER" ]]; then jq -c . "$NEWS_LATER" 2>/dev/null || echo null; else echo null; fi; }
news_later_tick() {
  [[ -s "$NEWS_LATER" ]] || return 0
  local l ts id
  l=$(cat "$NEWS_LATER"); ts=$(jq -r '.ts // 0' <<<"$l" 2>/dev/null); [[ "$ts" =~ ^[0-9]+$ ]] || ts=0
  (( ts <= $(date +%s) )) || return 0
  max_configured || return 0
  # Сначала убираем: сбой посередине не должен разослать дважды
  rm -f "$NEWS_LATER"
  if (( $(date +%s) - ts > 43200 )); then
    notify_info "$(mx_msg "📣" "Новость не разослана" "Сервер был выключен в назначенное время: $(h "$(jq -r '.t' <<<"$l")")" "" "Отправить её можно вручную: «Настройки» → «Обновления» → «Новости».")"
    return 0
  fi
  id=$(news_add "$(jq -r '.t' <<<"$l")" "$(jq -r '.b' <<<"$l")")
  news_spawn "$id" "$(jq -r 'if .silent then 1 else 0 end' <<<"$l")"
  printf '%s новость по расписанию: %s\n' "$(date -Is)" "$id"
}
news_del() { # ID
  [[ -s "$NEWS_FILE" ]] || return 1
  jq -c --arg id "$1" 'select(.id != $id)' "$NEWS_FILE" >"$NEWS_FILE.tmp" && mv -f "$NEWS_FILE.tmp" "$NEWS_FILE" && chmod 600 "$NEWS_FILE"
  [[ -r "$NEWS_ST" ]] && tsv_del "$NEWS_ST" 1 "$1"
  return 0
}
news_spawn() { # ID [1 — без звука] — рассылка в фоне, не мешает другим операциям бота
  tsv_set "$NEWS_ST" "$1"$'\t'0$'\t'0$'\t'"$( { [[ -r "$MU_FILE" ]] && awk -F'\t' '$2 ~ /^(-?[0-9]+|u[0-9]+)$/ { print $2 }' "$MU_FILE"; } | sort -u | wc -l)"$'\t'0
  if command -v systemd-run >/dev/null 2>&1; then
    systemd-run --quiet --collect --unit "js-mail-news-$(date +%s%N)" ${JS_MAX_API:+--setenv=JS_MAX_API="$JS_MAX_API"} \
      --setenv=MAX_SILENT="${2:-0}" "$LINK_PATH" bot news "$1" >/dev/null 2>&1 && return 0
  fi
  MAX_SILENT="${2:-0}" setsid "$LINK_PATH" bot news "$1" >>"$BOT_LOG" 2>&1 </dev/null &
}
news_send() { # ID — разослать новость всем, у кого ящик привязан к MAX
  local id="$1" l t b msg chat ok=0 bad=0 tot
  [[ -s "$NEWS_FILE" ]] || return 1
  l=$(jq -c --arg id "$id" 'select(.id == $id)' "$NEWS_FILE" 2>/dev/null | tail -n 1); [[ -n "$l" ]] || return 1
  t=$(jq -r '.t' <<<"$l"); b=$(jq -r '.b' <<<"$l")
  msg=$(news_msg "$t" "$b")
  local -a chats=()
  mapfile -t chats < <( { [[ -r "$MU_FILE" ]] && awk -F'\t' '$2 ~ /^(-?[0-9]+|u[0-9]+)$/ { print $2 }' "$MU_FILE"; } | sort -u)
  tot=${#chats[@]}
  tsv_set "$NEWS_ST" "$id"$'\t'0$'\t'0$'\t'"$tot"$'\t'0
  for chat in "${chats[@]}"; do
    if max_send_to "$chat" "$msg" "$(kb "$(kb_row "📮 Мой ящик|u/home")")" >/dev/null 2>&1; then ok=$(( ok + 1 )); else bad=$(( bad + 1 )); fi
    (( (ok + bad) % 10 )) || tsv_set "$NEWS_ST" "$id"$'\t'"$ok"$'\t'"$bad"$'\t'"$tot"$'\t'0
    sleep 0.3
  done
  tsv_set "$NEWS_ST" "$id"$'\t'"$ok"$'\t'"$bad"$'\t'"$tot"$'\t'1
  printf '%s новость %s разослана: %s из %s, ошибок %s\n' "$(date -Is)" "$id" "$ok" "$tot" "$bad"
}

# Переписка пользователя с администратором: строки JSON {ts, f: u — пользователь | a — админ, t}
ASK_DIR="$BASE_DIR/asks"
ask_log() { # UID u|a ТЕКСТ [ЯЩИК ИМЯ]
  [[ "$1" =~ ^([0-9]+|w[0-9a-f]{12})$ ]] || return 1
  local f="$ASK_DIR/$1"
  mkdir -p "$ASK_DIR" && chmod 700 "$ASK_DIR"
  [[ -z "${4:-}" ]] || printf '%s\t%s\n' "$4" "${5:-}" >"$f.who"
  { [[ -r "$f" ]] && tail -n 49 "$f"; jq -cn --arg f "$2" --arg t "$3" --argjson ts "$(date +%s)" '{ts: $ts, f: $f, t: $t}'; } >"$f.tmp" && mv -f "$f.tmp" "$f"
}
ask_unread() { # UID → {n, t}: ответы админа, которые пользователь ещё не видел
  local f="$ASK_DIR/$1" seen=0
  [[ -r "$f" ]] || { echo '{"n":0,"t":null}'; return; }
  [[ -r "$f.seen" ]] && read -r seen <"$f.seen"
  jq -cs --argjson s "${seen:-0}" '[.[] | select(.f == "a" and .ts > $s)] | {n: length, t: (last.t // null)}' "$f" 2>/dev/null || echo '{"n":0,"t":null}'
}
# Письмо от postmaster во «Входящие»: АДРЕС ТЕМА ТЕКСТ
mb_note() {
  local id r inb
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || return 1
  r=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["role"]}, "0"]]')" 2>/dev/null) || return 1
  inb=$(jq -r '[.methodResponses[0][1].list[] | select(.role == "inbox")][0].id // empty' <<<"$r")
  [[ -n "$inb" ]] || return 1
  r=$(jm "$(jq -cn --arg i "$id" --arg b "$inb" --arg a "$1" --arg d "${1#*@}" --arg s "$2" --arg ts "$(date -u +%FT%TZ)" --argjson lb "$(letter_body note "$2" "$3")" '
    [["Email/set", {accountId: $i, create: {n: ({mailboxIds: {($b): true}, keywords: {}, receivedAt: $ts,
       from: [{name: "Администратор \($d)", email: ("postmaster@" + $d)}], to: [{email: $a}], subject: $s} + $lb)}}, "0"]]')" 2>/dev/null) || return 1
  jq -e '.methodResponses[0][1].created.n' >/dev/null <<<"$r"
}

