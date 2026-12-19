# ---- Отложенные письма: лежат в «Черновиках», в срок их отправляет бот (sched_tick) -----
SCHED_FILE="$BASE_DIR/sched"   # id  когда  адрес  id_письма  ответ_на  uid  кому  тема
sched_add() { ( flock 7; printf '%s\n' "$1" >>"$SCHED_FILE"; chmod 600 "$SCHED_FILE" ) 7>>"$SCHED_FILE.lock"; }
# sched_take ID [АДРЕС] — забрать строку из списка (атомарно); нет такой — код 1
sched_take() {
  ( flock 7
    l=$(awk -F'\t' -v i="$1" -v a="${2:-}" '$1 == i && (a == "" || $3 == a)' "$SCHED_FILE" 2>/dev/null | head -n 1)
    [[ -n "$l" ]] || exit 1
    awk -F'\t' -v i="$1" '$1 != i' "$SCHED_FILE" >"$SCHED_FILE.tmp" && mv -f "$SCHED_FILE.tmp" "$SCHED_FILE"; chmod 600 "$SCHED_FILE"
    printf '%s' "$l" ) 7>>"$SCHED_FILE.lock"
}
sched_list() { # АДРЕС → JSON [{id, at, to, subj}]
  { [[ -s "$SCHED_FILE" ]] && awk -F'\t' -v a="${1,,}" '$3 == a' "$SCHED_FILE"; } \
    | jq -Rsc 'split("\n") | map(select(length > 0) | split("\t") | {id: .[0], at: (.[1] | tonumber), to: (.[6] // ""), subj: (.[7] // "")}) | sort_by(.at)'
}
# sched_send СТРОКА — отправить отложенное письмо; код 2 — сервер не ответил (повторить позже)
sched_send() {
  local sid at a eid re uid to subj id r drafts sent ident upd
  IFS=$'\x1f' read -r sid at a eid re uid to subj < <(tr '\t' '\037' <<<"$1"; echo) || true
  MS_ERR=""
  container_running stalwart-mail || { MS_ERR="почтовый сервер не запущен"; return 2; }
  id=$(mb_resolve "$a"); [[ -n "$id" ]] || { MS_ERR="ящика больше нет"; return 1; }
  r=$(jm "$(jq -cn --arg i "$id" --arg e "$eid" '[["Identity/get", {accountId: $i}, "0"], ["Mailbox/get", {accountId: $i, properties: ["role"]}, "1"],
      ["Email/get", {accountId: $i, ids: [$e], properties: ["mailboxIds"]}, "2"]]')" 2>/dev/null) || { MS_ERR="почтовый сервер не ответил"; return 2; }
  drafts=$(jq -r '[.methodResponses[1][1].list[]? | select(.role == "drafts")][0].id // empty' <<<"$r")
  sent=$(jq -r '[.methodResponses[1][1].list[]? | select(.role == "sent")][0].id // empty' <<<"$r")
  jq -e --arg d "$drafts" '.methodResponses[2][1].list[0].mailboxIds[$d] == true' >/dev/null 2>&1 <<<"$r" \
    || { MS_ERR="черновик удалили или изменили — письмо не отправлено"; return 1; }
  ident=$(jq -r --arg a "$a" '(.methodResponses[0][1].list // []) | ([.[] | select((.email // "" | ascii_downcase) == $a)] + .)[0].id // ""' <<<"$r")
  upd=$(jq -cn --arg d "$drafts" --arg s "$sent" 'if $s != "" then {("mailboxIds/" + $d): null, ("mailboxIds/" + $s): true, "keywords/$draft": null} else {"keywords/$draft": null} end')
  r=$(jm "$(jq -cn --arg i "$id" --arg e "$eid" --arg ii "$ident" --argjson u "$upd" --arg re "$re" '
      [["EmailSubmission/set", {accountId: $i, create: {s: ({emailId: $e} + (if $ii != "" then {identityId: $ii} else {} end))}, onSuccessUpdateEmail: {"#s": $u}}, "0"]]
      + (if $re != "" then [["Email/set", {accountId: $i, update: {($re): {"keywords/$answered": true}}}, "1"]] else [] end)')" 2>&1) \
    || { MS_ERR="$(sed 's/^JMAP: //' <<<"$r" | head -c 200)"; return 1; }
}
# Сообщение владельцу о судьбе отложенного письма
sched_tell() { # СТРОКА ok|fail ПРИЧИНА
  local uid to subj a chat
  IFS=$'\x1f' read -r _ _ a _ _ uid to subj < <(tr '\t' '\037' <<<"$1"; echo) || true
  [[ -n "$uid" ]] || return 0
  chat=$(mu_line "$uid" 2>/dev/null | cut -f2)
  [[ "$chat" =~ ^(-?[0-9]+|u[0-9]+)$ ]] || return 0
  if [[ "$2" == ok ]]; then
    MAX_SILENT=1 max_send_to "$chat" "$(mx_msg "📤" "Отложенное письмо отправлено" "✉️ Кому: $(h "$(nolink "$to")")" "📝 $(h "${subj:-без темы}")")" >/dev/null 2>&1 || true
  else
    local qq=""
    IFS=$'\x1f' read -r _ qq _ < <(tsv_get "$WP_FILE" 1 "$uid" 2>/dev/null | tr '\t' '\037'; echo) || true
    MAX_SILENT=$(quiet_in "$qq" "$(prof_tz "$a")" && echo 1) max_send_to "$chat" "$(mx_msg "⚠️" "Отложенное письмо не отправлено" "✉️ Кому: $(h "$(nolink "$to")")" "📝 $(h "${subj:-без темы}")" "❓ $(h "$3")" "" "Письмо осталось в «Черновиках» — его можно отправить из почтовой программы.")" \
      "$(kb "$(kb_row "📮 Мой ящик|u/home")")" >/dev/null 2>&1 || true
  fi
}
# Отправить всё, чему пришёл срок (раз в минуту из бота и раз в полчаса из проверки здоровья)
sched_tick() {
  local now sid at l rc
  [[ -s "$SCHED_FILE" ]] || return 0
  now=$(date +%s)
  while IFS=$'\t' read -r sid at _; do
    [[ "$sid" =~ ^[0-9a-f]+$ && "$at" =~ ^[0-9]+$ ]] && (( at <= now )) || continue
    l=$(sched_take "$sid") || continue
    rc=0; sched_send "$l" || rc=$?
    if (( rc == 0 )); then printf '%s отложенное письмо %s отправлено\n' "$(date -Is)" "$sid"; sched_tell "$l" ok
    elif (( rc == 2 )) && (( now - at < 86400 )); then sched_add "$l"
    else printf '%s отложенное письмо %s не отправлено: %s\n' "$(date -Is)" "$sid" "$MS_ERR"; sched_tell "$l" fail "$MS_ERR"; fi
  done < <(cat "$SCHED_FILE" 2>/dev/null)
}

