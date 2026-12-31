# ---- Уведомления о новых письмах (MAX_WATCH) ------------------------------------
WATCH_STATE="$BASE_DIR/mailwatch"

# Получатели: «ключ адрес куда» — ящики из MAX_WATCH (в чаты оповещений, «-») и ящики
# пользователей MAX, включивших уведомления (в их личный чат)
mailwatch_targets() {
  local a u c w
  for a in $MAX_WATCH; do printf '%s %s -\n' "$a" "$a"; done
  [[ -s "$MU_FILE" ]] || return 0
  while IFS=$'\t' read -r u c a _ w _; do
    [[ "$w" == "1" && -n "$a" && "$c" =~ ^(-?[0-9]+|u[0-9]+)$ ]] && printf 'u%s %s %s\n' "$u" "$a" "$c"
  done <"$MU_FILE"
}

# Кнопки под уведомлением: открыть письмо в мини-приложении, в спам, удалить
mailwatch_kb() { # КЛЮЧ АДРЕС ID_ПИСЬМА ОТКРЫТЬ(ссылка или пусто) dsn|mail
  local -a r=()
  [[ -z "$4" ]] || r+=("$(kb_row "📖 Открыть письмо|$4")")
  if [[ "$1" == u* ]]; then
    if [[ "$5" == dsn ]]; then r+=("$(kb_row "🗑 Удалить|u/ml:del:$3")"); else r+=("$(kb_row "🚫 В спам|u/ml:spam:$3" "🗑 Удалить|u/ml:del:$3")"); fi
  else
    if [[ "$5" == dsn ]]; then r+=("$(kb_row "🗑 Удалить|mla:del:$3:$2")"); else r+=("$(kb_row "🚫 В спам|mla:spam:$3:$2" "🗑 Удалить|mla:del:$3:$2")"); fi
  fi
  kb "${r[@]}"
}
# Письма, пришедшие в папку после момента LAST: «время от тема начало адрес id рассылка» через \x1f, старые первыми
mailwatch_new() { # ACCOUNT_ID ПАПКА LAST
  local r
  r=$(jm "$(jq -cn --arg a "$1" --arg b "$2" --arg t "$3" '[
      ["Email/query", {accountId: $a, filter: {inMailbox: $b, after: $t}, sort: [{property: "receivedAt", isAscending: true}], limit: 10}, "0"],
      ["Email/get", {accountId: $a, "#ids": {resultOf: "0", name: "Email/query", path: "/ids"}, properties: ["id", "from", "subject", "preview", "receivedAt", "header:List-Unsubscribe:asText", "header:List-Id:asText", "header:Precedence:asText"]}, "1"]]')" 2>/dev/null) || return 1
  jq -r '.methodResponses[1][1].list[]? | [.receivedAt, ((.from // [])[0] | if . then ((.name // "") + " <" + .email + ">") else "?" end), (.subject // "" | gsub("[\u001f\n]"; " ")), ((.preview // "") | gsub("[\t\n\u001f]+"; " ")), ((.from // [])[0].email // "" | ascii_downcase), .id,
      (if ((.["header:List-Unsubscribe:asText"] // "") != "" or (.["header:List-Id:asText"] // "") != "" or ((.["header:Precedence:asText"] // "") | test("bulk|list|junk"; "i"))) then "1" else "0" end)] | join("\u001f")' <<<"$r" 2>/dev/null || true
}
mailwatch_tick() {
  local key a dest id box last now r cnt sent from subj prev rt targets t fe wq wpv wfr wpp blk mid bu="" op QTZ=""
  targets=$(mailwatch_targets)
  [[ -n "$targets" ]] || return 0
  container_running stalwart-mail && st_has_auth || return 0
  touch "$WATCH_STATE"
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  if [[ "${WEB_MAXAPP:-0}" == "1" ]] && web_on; then bu=$(bot_username); fi
  while read -r key a dest; do
    [[ -n "$key" ]] || continue
    id=""; box=""; last=""
    read -r _ id box last < <(awk -v a="$key" '$1 == a' "$WATCH_STATE") || true
    if [[ -z "$id" || -z "$box" ]]; then
      id=$(mb_resolve "$a"); [[ -n "$id" ]] || continue
      box=$(jm_role_box "$id" inbox 2>/dev/null) || continue
      [[ -n "$box" ]] || continue
      last="$now"
    fi
    r=$(mailwatch_new "$id" "$box" "$last") || continue
    # Свои настройки пользователя MAX: тихие часы, начало письма, только от
    wq=""; wpv=1; wfr=""; wpp=""; QTZ=""
    if [[ "$key" == u* ]]; then IFS=$'\x1f' read -r _ wq wpv wfr _ wpp _ < <(tsv_get "$WP_FILE" 1 "${key#u}" 2>/dev/null | tr '\t' '\037'; echo) || true; QTZ=$(prof_tz "$a"); fi
    cnt=0; sent=0
    while IFS=$'\x1f' read -r rt from subj prev fe mid blk; do
      [[ -n "$rt" ]] || continue
      cnt=$(( cnt + 1 ))
      last=$(date -u -d "$rt + 1 second" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo "$rt")
      op=""; [[ -z "$bu" || "$key" != u* ]] || op="https://max.ru/$bu?startapp=m_$mid"
      if dsn_is "$fe" "$subj"; then
        sent=$(( sent + 1 ))
        (( sent <= 5 )) || continue
        mailwatch_send "$dest" "$(mailwatch_dsn "$id" "$a" "$mid" "$subj")" "$wq" "$(mailwatch_kb "$key" "$a" "$mid" "$op" dsn)"
        continue
      fi
      wp_from_ok "$fe" "$wfr" || continue
      # «Только от людей»: рассылки и автоматические письма не присылаются
      [[ "$wpp" != "1" || "$blk" != "1" ]] || continue
      sent=$(( sent + 1 ))
      (( sent <= 5 )) || continue
      if [[ "$wpv" == "0" ]]; then t=$(mx_msg "📩" "Новое письмо · $a" "👤 $(h "$from")" "📝 <b>$(h "${subj:-без темы}")</b>")
      else t=$(mx_msg "📩" "Новое письмо · $a" "👤 $(h "$from")" "📝 <b>$(h "${subj:-без темы}")</b>" "" "<i>$(h "${prev:0:300}")</i>"); fi
      mailwatch_send "$dest" "$t" "$wq" "$(mailwatch_kb "$key" "$a" "$mid" "$op" mail)"
    done <<<"$r"
    (( sent <= 5 )) || mailwatch_send "$dest" "$(mx_msg "📩" "Ещё писем в $a: $(( sent - 5 ))")" "$wq"
    { awk -v a="$key" '$1 != a' "$WATCH_STATE"; printf '%s %s %s %s\n' "$key" "$id" "$box" "$last"; } >"$WATCH_STATE.tmp"
    mv "$WATCH_STATE.tmp" "$WATCH_STATE"
  done <<<"$targets"
}
# Сообщение о недоставке: ACCOUNT_ID АДРЕС ID_ПИСЬМА ТЕМА
mailwatch_dsn() {
  local b txt info why rc ln temp
  b=$(jm "$(jq -cn --arg i "$1" --arg e "$3" '[["Email/get", {accountId: $i, ids: [$e], properties: ["textBody", "bodyValues"], fetchTextBodyValues: true, maxBodyValueBytes: 20000}, "0"]]')" 2>/dev/null) || b='{}'
  txt=$(jq -r '.methodResponses[0][1].list[0] as $m | if $m then [$m.textBody[]? | ($m.bodyValues // {})[.partId].value // ""] | join("\n") else "" end' <<<"$b" 2>/dev/null || true)
  info=$(dsn_info "$2" "$4" "$txt")
  why=$(jq -r '.why' <<<"$info"); rc=$(jq -r '.rcpt | join(", ")' <<<"$info"); ln=$(jq -r '.line' <<<"$info"); temp=$(jq -r '.temp' <<<"$info")
  if [[ "$temp" == true ]]; then
    mx_msg "⏳" "Письмо пока не доставлено · $2" ${rc:+"📭 Кому: $(h "$rc")"} "❓ $(h "$why")"
  else
    mx_msg "⚠️" "Письмо не доставлено · $2" ${rc:+"📭 Кому: $(h "$rc")"} "❓ $(h "$why")" ${ln:+""} ${ln:+"<i>Ответ сервера: $(h "$ln")</i>"}
  fi
}
mailwatch_send() { # КУДА(- или чат) ТЕКСТ [СВОИ_ТИХИЕ_ЧАСЫ] [КНОПКИ]
  if [[ "$1" == "-" ]]; then max_info "$2" "${4:-}" >/dev/null || true
  elif quiet_now || quiet_in "${3:-}" "${QTZ:-}"; then MAX_SILENT=1 max_send_to "$1" "$2" "${4:-}" >/dev/null 2>&1 || true
  else max_send_to "$1" "$2" "${4:-}" >/dev/null 2>&1 || true; fi
}
