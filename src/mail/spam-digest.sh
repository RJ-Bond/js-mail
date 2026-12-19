# ---- Сводка спама: раз в день, в SPAM_DIGEST_HOUR по времени человека, тем, у кого ящик привязан к MAX ---------
SPAM_DIGEST_HOUR="${SPAM_DIGEST_HOUR:-9}"
spam_digest_on() { # UID — сводка включена (по умолчанию да)
  local sd=""
  IFS=$'\x1f' read -r _ _ _ _ sd _ < <(tsv_get "$WP_FILE" 1 "$1" 2>/dev/null | tr '\t' '\037'; echo) || true
  [[ "$sd" != "0" ]]
}
spam_digest_tick() {
  local today since now u c a id jb r n bu="" t q hr sf sd="$BASE_DIR/spam-digest.d"
  [[ -s "$MU_FILE" ]] || return 0
  container_running stalwart-mail && st_has_auth || return 0
  now=$(date +%s)
  mkdir -p "$sd"; chmod 700 "$sd"
  if [[ "${WEB_MAXAPP:-0}" == "1" ]] && web_on; then bu=$(bot_username); fi
  while IFS=$'\t' read -r u c a _; do
    [[ -n "$a" && "$c" =~ ^(-?[0-9]+|u[0-9]+)$ && "$u" =~ ^[0-9]+$ ]] || continue
    read -r today hr < <(tz_date "$(prof_tz "$a")" '+%F %H')
    (( 10#$hr == SPAM_DIGEST_HOUR )) || continue
    sf="$sd/$u"
    [[ "$(cut -d' ' -f1 "$sf" 2>/dev/null)" != "$today" ]] || continue
    since=$(cut -d' ' -f2 "$sf" 2>/dev/null); [[ "$since" =~ ^[0-9]+$ ]] && (( now - since < 3 * 86400 )) || since=$(( now - 86400 ))
    echo "$today $now" >"$sf"
    spam_digest_on "$u" || continue
    id=$(mb_resolve "$a"); [[ -n "$id" ]] || continue
    jb=$(jm_role_box "$id" junk 2>/dev/null) || continue
    [[ -n "$jb" ]] || continue
    r=$(jm "$(jq -cn --arg i "$id" --arg b "$jb" --arg t "$(date -u -d "@$since" +%FT%TZ)" '[
        ["Email/query", {accountId: $i, filter: {inMailbox: $b, after: $t}, sort: [{property: "receivedAt", isAscending: false}], limit: 5, calculateTotal: true}, "0"],
        ["Email/get", {accountId: $i, "#ids": {resultOf: "0", name: "Email/query", path: "/ids"}, properties: ["id", "from", "subject"]}, "1"]]')" 2>/dev/null) || continue
    n=$(jq -r '.methodResponses[0][1].total // 0' <<<"$r")
    (( n > 0 )) || continue
    local -a L=("В «Спам» попало <b>$n</b> $(plural_ru "$n" письмо письма писем). Проверьте, нет ли среди них нужных:" "") B=()
    local i=0 mid fr sj
    while IFS=$'\x1f' read -r mid fr sj; do
      [[ -n "$mid" ]] || continue
      i=$(( i + 1 ))
      L+=("$i. 👤 $(h "$(nolink "$fr")")" "    📝 $(h "${sj:-без темы}")")
      (( i > 3 )) || B+=("$(kb_row "✅ $i — не спам|u/ml:notspam:$mid")")
    done < <(jq -r '.methodResponses[1][1].list[]? | [.id, ((.from // [])[0] | if . then (if (.name // "") != "" then .name else .email end) else "?" end), (.subject // "" | gsub("[\u001f\n]"; " "))] | join("\u001f")' <<<"$r")
    (( n <= 5 )) || L+=("…и ещё $(( n - 5 ))")
    L+=("" "<i>Спам сам удаляется через 30 дней.</i>")
    q=""; [[ -z "$bu" ]] || q="https://max.ru/$bu?startapp=f_junk"
    t=$(mx_msg "🗑️" "Спам за сутки · $(nolink "$a")" "${L[@]}")
    MAX_SILENT=1 max_send_to "$c" "$t" "$(kb "${B[@]}" "$(kb_row ${q:+"📂 Открыть «Спам»|$q"} "🔕 Не присылать|u/sdoff")")" >/dev/null 2>&1 || true
    printf '%s сводка спама: %s — %s\n' "$(date -Is)" "$a" "$n"
  done <"$MU_FILE"
}
plural_ru() { # ЧИСЛО ОДНО ДВА МНОГО
  local n=$(( $1 % 100 )) m=$(( $1 % 10 ))
  if (( n >= 11 && n <= 14 )); then printf '%s' "$4"; elif (( m == 1 )); then printf '%s' "$2"; elif (( m >= 2 && m <= 4 )); then printf '%s' "$3"; else printf '%s' "$4"; fi
}

# Нажали «В спам» или «Удалить» под уведомлением: сообщение становится отметкой
mail_btn_done() { # ДЕЙСТВИЕ ID АДРЕС КНОПКИ_ПОСЛЕ → экран
  local out
  if out=$(mb_mail_act "$3" "$2" "$1" 2>&1); then
    scr "$(mx_msg "$(case "$1" in spam) echo "🚫" ;; notspam) echo "✅" ;; *) echo "🗑" ;; esac)" "$out" "📮 $(h "$(nolink "$3")")")" "$4"
  else
    scr "$(mx_msg "❌" "Не получилось" "$(h "$(bot_out 1 <<<"$out" | sed 's/^[[:space:]]*✖[[:space:]]*//')")")" "$4"
  fi
}

# Главный цикл бота (служба js-mail-bot)

