# ---- Статистика почты: отправлено, принято, спам (из журнала Stalwart) ---------
# Считает и cron (раз в 30 минут), и бот (раз в минуту) — кто первый, тот и считает.
STATS_DIR="$BASE_DIR/stats"
SEND_LIMIT_FILE="$BASE_DIR/send-limit"

# Порог «подозрительной рассылки»: писем на внешние адреса за час с одного ящика (0 — выкл)
SEND_AUTO_FILE="$BASE_DIR/send-autostop"
# Останавливать отправку с ящика сразу, не дожидаясь администратора (по умолчанию — да)
send_auto() { [[ "$(cat "$SEND_AUTO_FILE" 2>/dev/null || echo 1)" != "0" ]]; }
# Ящик, которому администратор вручную вернул отправку, сутки не останавливаем повторно
send_auto_exempt() { # АДРЕС
  local t
  t=$(awk -v a="${1,,}" '$1 == a { print $2 }' "$STATS_DIR/send-exempt" 2>/dev/null | tail -n 1)
  [[ -n "$t" ]] && (( $(date +%s) - t < 86400 ))
}
send_limit() {
  local v=""
  [[ -r "$SEND_LIMIT_FILE" ]] && read -r v <"$SEND_LIMIT_FILE" || true
  if [[ "$v" =~ ^[0-9]+$ ]]; then printf '%s' "$v"; else printf '100'; fi
}
# Свой порог у ящика (рассылки отдела продаж — больше, у стажёра — меньше): «адрес писем_в_час»
SEND_LIMITS="$BASE_DIR/send-limits"
send_limit_box() { [[ -s "$SEND_LIMITS" ]] || return 0; awk -v a="${1,,}" '$1 == a { v = $2 } END { if (v != "") print v }' "$SEND_LIMITS" 2>/dev/null; }
send_limit_for() { local v; v=$(send_limit_box "$1"); [[ "$v" =~ ^[0-9]+$ ]] && printf '%s' "$v" || send_limit; }
send_limit_set() { # АДРЕС ЧИСЛО|"" (пусто — общий порог)
  { [[ -r "$SEND_LIMITS" ]] && awk -v a="${1,,}" '$1 != a' "$SEND_LIMITS"; [[ -z "$2" ]] || printf '%s %s\n' "${1,,}" "$2"; } >"$SEND_LIMITS.tmp"
  mv -f "$SEND_LIMITS.tmp" "$SEND_LIMITS"; chmod 600 "$SEND_LIMITS"
}

# log_list ПОЛЕ СТРОКА — значения поля-списка из строки журнала: to = ["a", "b"]
log_list() {
  local v
  v=$(sed -n "s/.*[ ,]$1 = \\[\\([^]]*\\)\\].*/\\1/p" <<<"$2" | head -n 1)
  if [[ -n "$v" ]]; then tr ',' '\n' <<<"$v" | tr -d '" ' | sed '/^$/d'
  else log_field "$1" "$2"; fi
}

# Снимок размеров ящиков на начало месяца (для отчёта за месяц)
stats_boxes_snapshot() {
  local f
  f="$STATS_DIR/boxes-$(date +%Y-%m)"
  [[ -s "$f" ]] && return 0
  st_cli query account --fields emailAddress,usedDiskQuota --json 2>/dev/null \
    | jq -r 'select(.emailAddress) | "\(.emailAddress)\t\(.usedDiskQuota // 0)"' >"$f.tmp" 2>/dev/null \
    && [[ -s "$f.tmp" ]] && mv "$f.tmp" "$f"
  rm -f "$f.tmp"
}

# Размеры ящиков на начало каждого из последних шести месяцев: {адрес: [["ГГГГ-ММ", байт], …]}
boxes_hist_json() {
  local f; local -a L=()
  for f in "$STATS_DIR"/boxes-[0-9][0-9][0-9][0-9]-[0-9][0-9]; do [[ -s "$f" ]] && L+=("$f"); done
  (( ${#L[@]} )) || { echo '{}'; return; }
  (( ${#L[@]} <= 6 )) || L=("${L[@]: -6}")
  awk -F'\t' '$2 ~ /^[0-9]+$/ { m = FILENAME; sub(/.*boxes-/, "", m); print tolower($1) "\t" m "\t" $2 }' "${L[@]}" \
    | jq -Rnc 'reduce (inputs | split("\t")) as $x ({}; .[$x[0]] += [[$x[1], ($x[2] | tonumber)]])' 2>/dev/null || echo '{}'
}

mail_stats_scan() {
  local since now l mon dd from t d n ext first kind nowe doms add="" recent="" hh="" hp="" ho=""
  container_running stalwart-mail || return 0
  mkdir -p "$STATS_DIR"; chmod 700 "$STATS_DIR"
  exec 6>"$STATS_DIR/.lock"
  flock -n 6 || return 0
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ); nowe=$(date +%s)
  since=$(cat "$STATS_DIR/since" 2>/dev/null || true)
  echo "$now" >"$STATS_DIR/since"
  [[ -s "$STATS_DIR/started" ]] || date +%s >"$STATS_DIR/started"
  # С этого дня письма считаются и по дням каждого ящика (график в «Профиле»)
  [[ -s "$STATS_DIR/bdstart" ]] || date +%F >"$STATS_DIR/bdstart"
  stats_boxes_snapshot
  [[ -n "$since" ]] || return 0
  doms=" $(mail_domains | tr '\n' ' ' | tr '[:upper:]' '[:lower:]') "
  while IFS= read -r l; do
    # Время в журнале — UTC, а дни и часы считаем по времени сервера; date вызываем раз на каждый новый час
    hp="${l:0:13}"
    if [[ "$hp" != "$ho" || -z "$hh" ]]; then
      ho="$hp"; read -r mon dd hh < <([[ "$hp" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}$ ]] && date -d "${hp/T/ }:00 UTC" '+%Y-%m %d %H' 2>/dev/null || date '+%Y-%m %d %H')
    fi
    case "$l" in
      *"(queue.authenticated-message-queued)"*)
        from=$(log_field from "$l"); from="${from,,}"
        [[ -n "$from" && "$from" != "$TEST_USER@"* ]] || continue
        n=0; ext=0; first=""
        while IFS= read -r t; do
          [[ -n "$t" ]] || continue
          n=$(( n + 1 )); d="${t##*@}"
          if [[ "$doms" != *" ${d,,} "* ]]; then ext=$(( ext + 1 )); [[ -n "$first" ]] || first="$t"; fi
        done < <(log_list to "$l")
        add+="$mon out 1"$'\n'"$mon rcpt $n"$'\n'"$mon out:$from 1"$'\n'"$mon bd:$dd:out:$from 1"$'\n'"$mon day:$dd:out 1"$'\n'"$mon hr:$dd:$hh:out 1"$'\n'
        (( ext == 0 )) || recent+="$nowe $from $ext $first"$'\n' ;;
      *"(message-ingest.ham)"*|*"(message-ingest.spam)"*)
        kind=in; [[ "$l" == *"(message-ingest.spam)"* ]] && kind=spam
        while IFS= read -r t; do
          [[ -n "$t" ]] || continue
          add+="$mon $kind 1"$'\n'"$mon $kind:${t,,} 1"$'\n'"$mon bd:$dd:$kind:${t,,} 1"$'\n'"$mon day:$dd:$kind 1"$'\n'"$mon hr:$dd:$hh:$kind 1"$'\n'
        done < <(log_list to "$l") ;;
      *"(security."*)
        add+="$mon ban 1"$'\n'"$mon day:$dd:ban 1"$'\n' ;;
    esac
  done < <(docker logs --since "$since" stalwart-mail 2>&1 \
    | grep -E '\((queue\.authenticated-message-queued|message-ingest\.(ham|spam)|security\.[a-z-]*(ban|block)[a-z-]*)\)' || true)
  if [[ -n "$add" ]]; then
    while read -r mon; do
      grep "^$mon " <<<"$add" | cut -d' ' -f2- >>"$STATS_DIR/$mon"
      # Сжимаем: одна строка на ключ
      if (( $(wc -l <"$STATS_DIR/$mon") > 8000 )); then
        awk '{ s[$1] += $2 } END { for (k in s) print k, s[k] }' "$STATS_DIR/$mon" >"$STATS_DIR/$mon.tmp" && mv "$STATS_DIR/$mon.tmp" "$STATS_DIR/$mon"
      fi
    done < <(cut -d' ' -f1 <<<"$add" | sort -u | grep -E '^[0-9]{4}-[0-9]{2}$')
  fi
  # Отправка на внешние адреса за последний час — признак взломанного ящика
  { [[ -r "$STATS_DIR/out-recent" ]] && awk -v t=$(( nowe - 7200 )) '$1 >= t' "$STATS_DIR/out-recent"; printf '%s' "$recent"; } \
    >"$STATS_DIR/out-recent.tmp" 2>/dev/null && mv "$STATS_DIR/out-recent.tmp" "$STATS_DIR/out-recent"
  [[ -n "$recent" ]] && send_alert_check
  return 0
}

send_alert_check() {
  local lim from cnt first last=0 nowe
  (( $(send_limit) > 0 )) || [[ -s "$SEND_LIMITS" ]] || return 0
  nowe=$(date +%s)
  while read -r from cnt first; do
    [[ -n "$from" ]] || continue
    lim=$(send_limit_for "$from"); (( lim > 0 )) || continue
    # Близко к порогу (80%) — заранее сказать владельцу, раз в 6 часов
    if (( cnt <= lim )); then
      (( cnt * 5 >= lim * 4 )) || continue
      last=$(awk -v f="$from" '$1 == f { print $2 }' "$STATS_DIR/send-near" 2>/dev/null | tail -n 1)
      (( nowe - ${last:-0} > 6 * 3600 )) || continue
      { grep -v "^$from " "$STATS_DIR/send-near" 2>/dev/null; echo "$from $nowe"; } >"$STATS_DIR/send-near.tmp" && mv "$STATS_DIR/send-near.tmp" "$STATS_DIR/send-near"
      send_owner_near "$from" "$cnt" "$lim"
      continue
    fi
    last=$(awk -v f="$from" '$1 == f { print $2 }' "$STATS_DIR/send-alerted" 2>/dev/null | tail -n 1)
    (( nowe - ${last:-0} > 6 * 3600 )) || continue
    { grep -v "^$from " "$STATS_DIR/send-alerted" 2>/dev/null; echo "$from $nowe"; } >"$STATS_DIR/send-alerted.tmp"
    mv "$STATS_DIR/send-alerted.tmp" "$STATS_DIR/send-alerted"
    printf '%s подозрительная рассылка: %s — %s писем за час\n' "$(date -Is)" "$from" "$cnt"
    if send_auto && ! send_auto_exempt "$from" && [[ "$(mb_send_state "$(mb_resolve "$from")")" != off ]] \
       && ( ASSUME_YES=1 mb_send "$from" off ) >/dev/null 2>&1; then
      echo "${from,,} $nowe" >>"$STATS_DIR/send-blocked"
      printf '%s отправка с %s остановлена автоматически\n' "$(date -Is)" "$from"
      notify "$(mx_msg "⛔" "Отправка с ящика остановлена" \
        "📮 <b>$(h "$from")</b> за час отправил <b>$cnt</b> писем на внешние адреса (порог $lim)." \
        "✉️ Например: $(h "$first")" "" \
        "Похоже на взлом: с ящика шёл спам. Я запретил отправку, чтобы домен не попал в спам-листы. Читать почту можно." \
        "Что сделать: смените пароль ящика, проверьте очередь и верните отправку." \
        "Если рассылка была настоящей — просто разрешите отправку: сутки я его не трону.")" \
        "$(kb_grid "🔐 Новый пароль|ask:mbpass:$from" "✉️ Разрешить отправку|sendon:$from" "📬 Очередь|queue" "📮 Ящик|mb:$from")"
      send_owner_warn "$from" "$cnt"
      continue
    fi
    notify "$(mx_msg "🚨" "Подозрительная рассылка" \
      "📮 <b>$(h "$from")</b> за час отправил <b>$cnt</b> писем на внешние адреса (порог $lim)." \
      "✉️ Например: $(h "$first")" "" \
      "Если это не он — пароль, скорее всего, украли и с ящика идёт спам. Тогда домен могут внести в спам-листы.")" \
      "$(kb_grid "⛔ Запретить отправку|ask:sendoff:$from" "🔐 Новый пароль|ask:mbpass:$from" "📬 Очередь|queue" "✅ Это нормально|ok")"
  done < <(awk -v t=$(( nowe - 3600 )) '$1 >= t { c[$2] += $3; if (!($2 in f)) f[$2] = $4 } END { for (k in c) print k, c[k], f[k] }' "$STATS_DIR/out-recent" 2>/dev/null)
}

# Владельцу ящика в MAX: близко к порогу отправки
send_owner_near() { # АДРЕС ЧИСЛО ПОРОГ
  local l chat
  l=$(mu_line_addr "$1" 2>/dev/null) || return 0
  chat=$(cut -f2 <<<"$l")
  [[ "$chat" =~ ^(-?[0-9]+|u[0-9]+)$ ]] || return 0
  max_send_to "$chat" "$(mx_msg "📨" "Много писем за час" "📮 $(h "$(nolink "$1")")" "" \
    "За последний час с ящика ушло <b>$2</b> писем на внешние адреса — порог <b>$3</b>." \
    "Если отправите больше, администратор получит сигнал$(send_auto && echo ", а отправка с ящика остановится до его проверки")." "" \
    "Делаете рассылку — разбейте её на части или попросите администратора поднять порог. Не вы — смените пароль.")" \
    "$(kb "$(kb_row "🔐 Новый пароль|u/pass")")" >/dev/null 2>&1 || true
}
# Владельцу ящика в MAX: с его ящика шла рассылка, отправка остановлена
send_owner_warn() { # АДРЕС ЧИСЛО
  local l chat
  l=$(mu_line_addr "$1" 2>/dev/null) || return 0
  chat=$(cut -f2 <<<"$l")
  [[ "$chat" =~ ^(-?[0-9]+|u[0-9]+)$ ]] || return 0
  max_send_to "$chat" "$(mx_msg "⚠️" "Отправка писем приостановлена" "📮 $(h "$(nolink "$1")")" "" \
    "За час с вашего ящика ушло <b>$2</b> писем на чужие адреса. Обычно так бывает, когда пароль украли и через ящик рассылают спам." \
    "Отправку временно запретил, читать почту можно." "" \
    "Если это были не вы — смените пароль кнопкой ниже. Если вы — напишите администратору, он вернёт отправку.")" \
    "$(kb "$(kb_row "🔐 Новый пароль|u/pass")" "$(kb_row "📮 Мой ящик|u/home")")" >/dev/null 2>&1 || true
}

