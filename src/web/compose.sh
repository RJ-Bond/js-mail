# ---- Мини-приложение: написать письмо, ответить, переслать, вложения, папки ----------
# «a@b.ru, Имя <c@d.ru>» → JSON [{email, name?}]
mail_addrs() {
  jq -cn --arg s "$1" '[$s | splits("[,;\n]+") | gsub("^\\s+|\\s+$"; "") | select(. != "")
    | if test("<[^<>]+>\\s*$") then {name: (capture("^(?<n>[^<]*)<").n | gsub("^[\\s\"]+|[\\s\"]+$"; "")), email: (capture("<(?<e>[^<>]+)>").e | gsub("\\s"; ""))}
      else {email: .} end
    | .email |= ascii_downcase | if (.name // "") == "" then del(.name) else . end]'
}

# Тело письма для Email/set из ARGS{text, html} и подписи: {bodyValues, textBody, htmlBody?}.
# Идёт в jq через stdin: длинный текст не упирается в предел длины аргумента
mail_body() { # ARGS ПОДПИСЬ [HTML-ПОДПИСЬ — с логотипом письмо уходит и в HTML]
  jq -c --arg sig "$2" --arg sh "${3:-}" '
    (.text // "" | tostring | .[0:100000]) as $t | (.html // "" | tostring | .[0:400000]) as $h0
    | ($sig | gsub("^\\s+|\\s+$"; "")) as $s
    | ($sh | test("<img ")) as $logo
    | (if ($h0 | test("\\S")) then $h0 elif $logo then ($t | @html | gsub("\n"; "<br>")) else "" end) as $h
    | {bodyValues: ({t: {value: ($t + (if $s != "" then "\n\n-- \n" + $s else "" end))}}
        + (if ($h | test("\\S")) then {h: {value: ($h + (if $logo then "<br><br>-- <br>" + $sh elif $s != "" then "<br><br>-- <br>" + ($s | @html | gsub("\n"; "<br>")) else "" end))}} else {} end)),
       textBody: [{partId: "t", type: "text/plain"}]}
    + (if ($h | test("\\S")) then {htmlBody: [{partId: "h", type: "text/html"}]} else {} end)' <<<"$1"
}

# Скачать вложение из ящика: УЧЁТКА BLOB ИМЯ ТИП → stdout
mb_blob() {
  local auth url
  if [[ -n "$STALWART_API_KEY" ]]; then auth="header = $(curl_cfg_q "Authorization: Bearer $STALWART_API_KEY")"
  else auth="user = $(curl_cfg_q "$STALWART_ADMIN_USER:$STALWART_INIT_PASS")"; fi
  url="http://stalwart-mail:8080/jmap/download/$1/$2/$(jq -rn --arg n "$3" '$n | @uri')?accept=$(jq -rn --arg t "$4" '$t | @uri')"
  printf '%s\nurl = %s\n' "$auth" "$(curl_cfg_q "$url")" | docker exec -i stalwart-mail curl -sS -f -m 180 -K -
}

# mb_mail_send — отправить письмо от имени ящика: АДРЕС ARGS(JSON: to, cc, subj, text, re, fwd, at). Ошибка — в MS_ERR.
# at (время UNIX) — отправить позже: письмо ложится в «Черновики», в срок его отправит sched_tick
# Адреса-псевдонимы учётной записи (ID), по одному в строке, строчными
mb_alias_addrs() {
  local acc doms
  acc=$(st_cli get account "$1" --json 2>/dev/null) || return 0
  doms=$(st_domains | jq -R 'split("\t") | {(.[0]): .[1]}' | jq -sc 'add // {}')
  jq -r --argjson d "$doms" '.aliases // {} | .[] | select(($d[.domainId] // "") != "") | (.name + "@" + $d[.domainId]) | ascii_downcase' <<<"$acc" 2>/dev/null
}
mb_mail_send() {
  local a="$1" args="$2" id to cc n bad subj text re fw r ident drafts sent sig sigh fname calls orig att='[]' extra='{}' at now bd ua
  MS_ERR=""; MS_SCHED=""
  now=$(date +%s)
  at=$(jq -r '.at // 0 | tonumber? // 0 | floor' <<<"$args" 2>/dev/null || echo 0)
  if (( at > 0 )); then
    (( at >= now + 60 )) || { MS_ERR="Это время уже прошло — выберите другое"; return 1; }
    (( at <= now + 31 * 86400 )) || { MS_ERR="Отложить можно не больше чем на месяц"; return 1; }
    (( $(awk -F'\t' -v a="${a,,}" '$3 == a' "$SCHED_FILE" 2>/dev/null | wc -l) < 20 )) \
      || { MS_ERR="Отложенных писем уже 20 — дождитесь отправки или отмените лишние"; return 1; }
  fi
  id=$(mb_resolve "$a"); [[ -n "$id" ]] || { MS_ERR="Ящика нет"; return 1; }
  # «От кого»: основной адрес или псевдоним этого же ящика
  local fa fr
  fa=$(jq -r '.fa // "" | tostring | ascii_downcase' <<<"$args")
  if [[ -n "$fa" && "$fa" != "${a,,}" ]]; then
    grep -qxF -- "$fa" < <(mb_alias_addrs "$id") || { MS_ERR="Адрес $fa не относится к этому ящику"; return 1; }
  else fa=""; fi
  fr="${fa:-$a}"
  to=$(mail_addrs "$(jq -r '.to // ""' <<<"$args")") && cc=$(mail_addrs "$(jq -r '.cc // ""' <<<"$args")") || { MS_ERR="Не разобрал адреса"; return 1; }
  bad=$(jq -rn --argjson t "$to" --argjson c "$cc" '[$t[], $c[] | .email | select(test("^[^@\\s<>\",;]+@[a-z0-9.-]+\\.[a-z0-9-]{2,}$") | not)] | join(", ")')
  [[ -z "$bad" ]] || { MS_ERR="Неверный адрес: $bad"; return 1; }
  n=$(jq -n --argjson t "$to" --argjson c "$cc" '($t | length) + ($c | length)')
  (( n > 0 )) || { MS_ERR="Укажите, кому отправить"; return 1; }
  (( n <= 20 )) || { MS_ERR="Не больше 20 получателей в одном письме"; return 1; }
  subj=$(jq -r '.subj // "" | gsub("[\\r\\n\\t]+"; " ") | .[0:250]' <<<"$args")
  text=$(jq -r '.text // "" | .[0:100000]' <<<"$args")
  [[ -n "${subj//[[:space:]]/}${text//[[:space:]]/}" ]] || { MS_ERR="Письмо пустое"; return 1; }
  re=$(jq -r '.re // ""' <<<"$args"); fw=$(jq -r '.fwd // ""' <<<"$args")
  [[ -z "$re" || "$re" =~ ^[A-Za-z0-9_-]{1,64}$ ]] && [[ -z "$fw" || "$fw" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || { MS_ERR="Нет такого письма"; return 1; }
  calls=$(jq -cn --arg i "$id" --arg o "${re:-$fw}" '[["Identity/get", {accountId: $i}, "0"], ["Mailbox/get", {accountId: $i, properties: ["role"]}, "1"]]
      + (if $o != "" then [["Email/get", {accountId: $i, ids: [$o], properties: ["messageId", "references", "attachments"]}, "2"]] else [] end)')
  r=$(jm "$calls" 2>&1) || { MS_ERR="Почтовый сервер не ответил"; return 1; }
  ident=$(jq -c --arg a "$fr" '(.methodResponses[0][1].list // []) | ([.[] | select(.email == $a)] + .)[0] // {}' <<<"$r")
  # Для псевдонима нужна своя «личность» отправителя: создаём один раз, имя и подпись — как у ящика
  if [[ -n "$fa" && "$(jq -r '.email // "" | ascii_downcase' <<<"$ident")" != "$fa" ]]; then
    local ni
    ni=$(jm "$(jq -cn --arg i "$id" --arg e "$fa" --arg n "$(jq -r '.name // ""' <<<"$ident")" '[["Identity/set", {accountId: $i, create: {n: {email: $e, name: $n}}}, "0"]]')" 2>/dev/null \
      | jq -r '.methodResponses[0][1].created.n.id // empty' 2>/dev/null) || ni=""
    [[ -n "$ni" ]] || { MS_ERR="Почтовый сервер не разрешил писать от $fa"; return 1; }
    ident=$(jq -c --arg ii "$ni" --arg e "$fa" '. + {id: $ii, email: $e}' <<<"$ident")
  fi
  drafts=$(jq -r '[.methodResponses[1][1].list[]? | select(.role == "drafts")][0].id // empty' <<<"$r")
  sent=$(jq -r '[.methodResponses[1][1].list[]? | select(.role == "sent")][0].id // empty' <<<"$r")
  [[ -n "$drafts$sent" ]] || { MS_ERR="В ящике нет папки «Отправленные»"; return 1; }
  sig=$(jq -r '.textSignature // ""' <<<"$ident"); sigh=$(jq -r '.htmlSignature // ""' <<<"$ident"); fname=$(jq -r '.name // ""' <<<"$ident")
  [[ -n "$fname" ]] || fname="${MS_NAME:-}"
  if [[ -n "$re$fw" ]]; then
    orig=$(jq -c '.methodResponses[2][1].list[0] // empty' <<<"$r")
    [[ -n "$orig" ]] || { MS_ERR="Исходное письмо не найдено — возможно, его удалили"; return 1; }
    if [[ -n "$re" ]]; then
      extra=$(jq -c 'if (.messageId // []) | length > 0 then {inReplyTo: .messageId, references: ((.references // []) + .messageId)} else {} end' <<<"$orig")
    else
      att=$(jq -c '[.attachments[]? | select(.type != "message/delivery-status") | {blobId, type, name, disposition: "attachment"}
        | with_entries(select(.value != null))]' <<<"$orig")
      (( $(jq '[.attachments[]?.size // 0] | add // 0' <<<"$orig") <= 26214400 )) || { MS_ERR="Вложения больше 25 МБ — перешлите из почтовой программы"; return 1; }
    fi
  fi
  # Файлы с устройства (загружены в hook заранее)
  if [[ "$(jq '.up // [] | length' <<<"$args")" != 0 ]]; then
    ua=$(up_attach "${MS_OWN:-}" "$id" "$(jq -c '.up // []' <<<"$args")") || { MS_ERR="$ua"; return 1; }
    att=$(jq -c --argjson u "$ua" '. + $u' <<<"$att")
  fi
  bd=$(mail_body "$args" "$sig" "$sigh") || { MS_ERR="Не разобрал текст письма"; return 1; }
  local box="${drafts:-$sent}" upd
  if (( at > 0 )); then
    [[ -n "$drafts" ]] || { MS_ERR="В ящике нет папки «Черновики» — отложить письмо нельзя"; return 1; }
    calls=$(jq -c --arg i "$id" --arg a "$fr" --arg fn "$fname" --argjson t "$to" --argjson c "$cc" --arg sj "$subj" \
        --arg b "$drafts" --argjson at "$att" --argjson x "$extra" --arg sa "$(date -d "@$at" +%FT%T%:z)" '. as $bd
      | [["Email/set", {accountId: $i, create: {e: ({mailboxIds: {($b): true}, keywords: {"$draft": true, "$seen": true}, sentAt: $sa,
          from: [{email: $a} + (if $fn != "" then {name: $fn} else {} end)], to: $t, subject: $sj}
          + $bd
          + (if ($c | length) > 0 then {cc: $c} else {} end) + (if ($at | length) > 0 then {attachments: $at} else {} end) + $x)}}, "0"]]' <<<"$bd")
    r=$(jm "$calls" 2>&1) || { MS_ERR="Не сохранилось: $(sed 's/^JMAP: //' <<<"$r" | head -c 300)"; return 1; }
    local eid
    eid=$(jq -r '.methodResponses[0][1].created.e.id // empty' <<<"$r")
    [[ -n "$eid" ]] || { MS_ERR="Почтовый сервер не сохранил письмо"; return 1; }
    MS_SCHED=$(head -c 4 /dev/urandom | od -An -tx1 | tr -d ' \n')
    sched_add "$MS_SCHED"$'\t'"$at"$'\t'"${a,,}"$'\t'"$eid"$'\t'"$re"$'\t'"${MS_UID:-}"$'\t'"$(jq -r '[.[].email] | join(", ") | .[0:120]' <<<"$(jq -cn --argjson t "$to" --argjson c "$cc" '$t + $c')")"$'\t'"${subj//$'\t'/ }"
    return 0
  fi
  upd=$(jq -cn --arg d "$drafts" --arg s "$sent" 'if $d != "" and $s != "" then {("mailboxIds/" + $d): null, ("mailboxIds/" + $s): true, "keywords/$draft": null}
      elif $d != "" then {"keywords/$draft": null} else {} end')
  calls=$(jq -c --arg i "$id" --arg a "$fr" --arg fn "$fname" --argjson t "$to" --argjson c "$cc" --arg sj "$subj" \
      --arg b "$box" --argjson at "$att" --argjson x "$extra" --arg ii "$(jq -r '.id // ""' <<<"$ident")" --argjson u "$upd" --arg re "$re" '. as $bd
    | [["Email/set", {accountId: $i, create: {e: ({mailboxIds: {($b): true}, keywords: {"$draft": true, "$seen": true},
        from: [{email: $a} + (if $fn != "" then {name: $fn} else {} end)], to: $t, subject: $sj}
        + $bd
        + (if ($c | length) > 0 then {cc: $c} else {} end) + (if ($at | length) > 0 then {attachments: $at} else {} end) + $x)}}, "0"],
     ["EmailSubmission/set", {accountId: $i, create: {s: ({emailId: "#e"} + (if $ii != "" then {identityId: $ii} else {} end))},
        onSuccessUpdateEmail: {"#s": $u}}, "1"]]
    + (if $re != "" then [["Email/set", {accountId: $i, update: {($re): {"keywords/$answered": true}}}, "2"]] else [] end)' <<<"$bd")
  r=$(jm "$calls" 2>&1) || {
    MS_ERR="Не отправилось: $(sed 's/^JMAP: //' <<<"$r" | head -c 300)"
    return 1; }
  return 0
}


# Черновик в папке «Черновики» (виден во всех программах). АДРЕС ARGS{to,cc,subj,text,did} → id
# did — прежний черновик этого письма: он заменяется новым. Отложенные письма не трогаем.
draft_drop() { # ID_ЯЩИКА ID_ПИСЬМА — удалить свой черновик (только с меткой $draft, не отложенный)
  [[ "$2" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || return 0
  awk -F'\t' -v e="$2" '$4 == e { f = 1 } END { exit !f }' "$SCHED_FILE" 2>/dev/null && return 0
  local r
  r=$(jm "$(jq -cn --arg i "$1" --arg e "$2" '[["Email/get", {accountId: $i, ids: [$e], properties: ["keywords"]}, "0"]]')" 2>/dev/null) || return 0
  jq -e '.methodResponses[0][1].list[0].keywords["$draft"] == true' >/dev/null 2>&1 <<<"$r" || return 0
  jm "$(jq -cn --arg i "$1" --arg e "$2" '[["Email/set", {accountId: $i, destroy: [$e]}, "0"]]')" >/dev/null 2>&1 || true
}
web_draft() {
  local a="$1" args="$2" id r drafts to cc subj text did fname eid bd att='[]' fw ua
  id=$(mb_resolve "$a"); [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  local fr fa
  fa=$(jq -r '.fa // "" | tostring | ascii_downcase' <<<"$args"); fr="$a"
  if [[ -n "$fa" && "$fa" != "${a,,}" ]] && grep -qxF -- "$fa" < <(mb_alias_addrs "$id"); then fr="$fa"; fi
  # Адреса в черновике могут быть недописаны — берём то, что разбирается
  to=$(mail_addrs "$(jq -r '.to // ""' <<<"$args")" 2>/dev/null) || to='[]'
  cc=$(mail_addrs "$(jq -r '.cc // ""' <<<"$args")" 2>/dev/null) || cc='[]'
  subj=$(jq -r '.subj // "" | gsub("[\\r\\n\\t]+"; " ") | .[0:250]' <<<"$args")
  text=$(jq -r '.text // "" | .[0:100000]' <<<"$args")
  did=$(jq -r '.did // ""' <<<"$args")
  [[ -n "${subj//[[:space:]]/}${text//[[:space:]]/}" || "$to" != "[]" || "$(jq '.up // [] | length' <<<"$args")" != 0 ]] || { werr "Черновик пустой"; return; }
  r=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["role"]}, "0"]]')" 2>/dev/null) || { werr "Почтовый сервер не ответил"; return; }
  drafts=$(jq -r '[.methodResponses[0][1].list[]? | select(.role == "drafts")][0].id // empty' <<<"$r")
  [[ -n "$drafts" ]] || { werr "В ящике нет папки «Черновики»"; return; }
  fname=$(prof_dn "$a" 2>/dev/null || true)
  bd=$(mail_body "$args" "") || { werr "Черновик не сохранился"; return; }
  # Вложения: исходного письма или прежнего черновика (fwd) и загруженные с устройства (up)
  fw=$(jq -r '.fwd // ""' <<<"$args")
  if [[ "$fw" =~ ^[A-Za-z0-9_-]{1,64}$ ]]; then
    att=$(jm "$(jq -cn --arg i "$id" --arg e "$fw" '[["Email/get", {accountId: $i, ids: [$e], properties: ["attachments"]}, "0"]]')" 2>/dev/null \
      | jq -c '[.methodResponses[0][1].list[0].attachments[]? | select(.type != "message/delivery-status") | {blobId, type, name, disposition: "attachment"} | with_entries(select(.value != null))]') || att='[]'
  fi
  if [[ "$(jq '.up // [] | length' <<<"$args")" != 0 ]]; then
    ua=$(up_attach "${MS_OWN:-}" "$id" "$(jq -c '.up // []' <<<"$args")") || { werr "$ua"; return; }
    att=$(jq -c --argjson u "$ua" '. + $u' <<<"$att")
  fi
  r=$(jm "$(jq -c --arg i "$id" --arg a "$fr" --arg fn "$fname" --argjson t "$to" --argjson c "$cc" --arg sj "$subj" --arg b "$drafts" --argjson at "$att" '. as $bd
    | [["Email/set", {accountId: $i, create: {e: ({mailboxIds: {($b): true}, keywords: {"$draft": true, "$seen": true},
        from: [{email: $a} + (if $fn != "" then {name: $fn} else {} end)], to: $t, subject: $sj}
        + $bd + (if ($c | length) > 0 then {cc: $c} else {} end) + (if ($at | length) > 0 then {attachments: $at} else {} end))}}, "0"]]' <<<"$bd")" 2>&1) \
    || { werr "Черновик не сохранился"; return; }
  eid=$(jq -r '.methodResponses[0][1].created.e.id // empty' <<<"$r")
  [[ -n "$eid" ]] || { werr "Черновик не сохранился"; return; }
  [[ -z "$did" || "$did" == "$eid" ]] || draft_drop "$id" "$did"
  jq -cn --arg i "$eid" '{ok: true, id: $i}'
}
