# ---- Мини-приложение: письма, папки, устройства, QR-коды ящика -------------------
qr_svg() { command -v qrencode >/dev/null 2>&1 || return 1; qrencode -t SVG -m 1 -l M --rle -o - "$1" 2>/dev/null; }

# Имена вложений для строк списка: {ids: [до 25]} → {m: {письмо: [{i, n, z, t}]}}. i — номер, как в самом письме (myatt).
# Отдельным запросом: список открывается, не дожидаясь разбора вложений, а каждое письмо спрашивают один раз
web_mail_atts() { # АДРЕС ARGS
  local id r
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  r=$(jm "$(jq -c --arg i "$id" '[["Email/get", {accountId: $i, ids: ([.ids // [] | if type == "array" then .[] else empty end | tostring | select(test("^[A-Za-z0-9_-]{1,64}$"))] | unique | .[0:25]), properties: ["attachments"]}, "0"]]' <<<"$2")" 2>/dev/null) \
    || { werr "Почтовый сервер не ответил"; return; }
  jq -c '{m: ([.methodResponses[0][1].list[]? | {key: .id, value: [[.attachments[]? | select(.type != "message/delivery-status")] | to_entries[]
    | .key as $k | .value | select((.name // "") != "" and ((.disposition // "attachment") == "attachment") and ((.name | test("\\.(ics|asc|sig|p7s|p7m)$"; "i")) | not))
    | {i: $k, n: (.name | .[0:120]), z: (.size // 0), t: (.type // "")}]}] | from_entries)}' <<<"$r"
}
# Входящие постранично: АДРЕС С_КАКОГО
# Рассылка (магазины, сервисы): по заголовкам письма — для списка «от людей» и «Моего ящика»
# shellcheck disable=SC2016
JQ_BULK='def isbulk: (((.["header:List-Unsubscribe:asURLs"] // []) | length) > 0) or ((.["header:List-Id:asText"] // "") != "") or ((.["header:Precedence:asText"] // "") | ascii_downcase | test("bulk|list"));'
# Быстрый путь страницы писем: ящик и готовые параметры панели (JSON одной строкой). Код 1 — прежним способом
web_mails_rd() { # АДРЕС ARGS
  local id s='{}' r
  [[ -S "$RD_SOCK" && "$2" == \{*\} ]] && id=$(mb_resolve "$1") && [[ -n "$id" ]] || return 1
  [[ ! -s "$SNOOZE_FILE" ]] || s=$(snooze_list "$1") || return 1
  r=$(rd_call <<<"{\"op\":\"mails\",\"id\":\"$id\",\"dre\":\"$DSN_SUBJ_RE\",\"snz\":$s,\"x\":$2}") && [[ "$r" == \{*\} ]] && printf '%s\n' "$r"
}
# Быстрый путь письма: читает помощник, отметку «прочитано» и ссылки на картинки делает js-mail. Код 1 — прежним способом
web_mail_rd() { # ID_ЯЩИКА ID_ПИСЬМА
  local r n h sp="" c b t sz u tot=0 cids="" i=0 k td=""
  local -a L=() C=() C_P=()
  [[ -S "$RD_SOCK" ]] || return 1
  r=$(rd_call <<<"{\"op\":\"mail\",\"id\":\"$1\",\"e\":\"$2\",\"dre\":\"$DSN_SUBJ_RE\"}") || return 1
  n="${r:0:8}"; [[ "$n" =~ ^[0-9]{8}$ ]] || return 1
  n=$(( 10#$n )); h="${r:8:n}"; r="${r:8+n}"
  [[ "$r" == \{*\} ]] || return 1
  mapfile -t L <<<"$h"
  if [[ "${L[0]}" == 0 ]]; then
    jm "[[\"Email/set\",{\"accountId\":\"$1\",\"update\":{\"$2\":{\"keywords/\$seen\":true}}},\"0\"]]" >/dev/null 2>&1 & sp=$!
  fi
  if (( ${#L[@]} > 1 )); then
    td=$(mktemp -d) || { [[ -z "$sp" ]] || wait "$sp"; return 1; }
    for h in "${L[@]:1}"; do
      IFS=$'\t' read -r c b t sz <<<"$h"
      [[ -n "$c" && "$c" != *\"* && "$b" =~ ^[A-Za-z0-9_-]{1,128}$ && "$sz" =~ ^[0-9]+$ ]] || continue
      (( sz <= 2097152 && tot + sz <= 8388608 )) || continue
      tot=$(( tot + sz )); C[i]="$c"
      # Картинки — разом, а не по очереди
      ( mb_blob "$1" "$b" image "$t" >"$td/$i" 2>/dev/null && [[ -s "$td/$i" ]] && web_file_put image "$t" <"$td/$i" >"$td/$i.u" ) &
      C_P[i]=$!; i=$(( i + 1 ))
    done
    for (( k = 0; k < i; k++ )); do
      wait "${C_P[k]}" || continue
      read -r u <"$td/$k.u" || [[ -n "$u" ]] || continue
      cids+=",\"${C[k]}\":\"$u\""
    done
    rm -rf "$td"
  fi
  [[ -z "$sp" ]] || wait "$sp" || true
  printf '%s,"cids":{%s}}\n' "${r%\}}" "${cids#,}"
}
web_mails() { # АДРЕС ПОЗИЦИЯ [ID_ПАПКИ — по умолчанию «Входящие»] [ПОИСК — по тексту, теме и адресам] [ФИЛЬТРЫ JSON {u, a, fr, d, td, p, n, all}]
  local id inb r
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  local flt fx='{}' all kind="" ids
  # Фильтры поиска: непрочитанные (u), с вложениями (a), от кого (fr), за последние d дней, во всех папках (all),
  # сегодня (td), только от людей (p), только рассылки (n)
  if [[ -n "${5:-}" && "${5:-}" != "{}" ]]; then
    fx=$(jq -c --arg now "$(date -u +%s)" '{} + (if .u == true then {notKeyword: "$seen"} else {} end)
      + (if .a == true then {hasAttachment: true} else {} end)
      + (if (.fr // "" | tostring | gsub("[[:cntrl:]]"; "") | length) > 0 then {from: (.fr | tostring | gsub("[[:cntrl:]]"; "") | .[0:100])} else {} end)
      + (if (.d // 0 | tonumber? // 0) > 0 then {after: (($now | tonumber) - ((.d | tonumber | floor | if . > 3650 then 3650 else . end) * 86400) | todate)} else {} end)
      + (if .td == true then {after: ($t0 | tonumber | todate)} else {} end)' --arg t0 "$(date -d "$(date +%F)" +%s)" <<<"$5" 2>/dev/null) || fx='{}'
    kind=$(jq -r 'if .p == true then "p" elif .n == true then "n" else "" end' <<<"$5" 2>/dev/null || true)
    all=$(jq -r '.all == true' <<<"$5" 2>/dev/null || echo false)
  fi
  if [[ "${3:-}" == "@flagged" || "${all:-}" == true ]]; then
    inb=""
  elif [[ -n "${3:-}" ]]; then
    [[ "$3" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || { werr "Нет такой папки"; return; }
    inb="$3"
  else
    inb=$(jm_role_box "$id" inbox 2>/dev/null) || inb=""
    [[ -n "$inb" ]] || { werr "Нет папки «Входящие»"; return; }
  fi
  # «Отмеченные» и поиск во всех папках — кроме корзины и спама
  if [[ -z "$inb" ]]; then
    flt=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["role"]}, "0"]]')" 2>/dev/null \
      | jq -c --arg fl "$( [[ "${all:-}" == true ]] || echo 1)" '(if $fl == "1" then {hasKeyword: "$flagged"} else {} end) + {inMailboxOtherThan: [.methodResponses[0][1].list[]? | select(.role == "trash" or .role == "junk") | .id]}') \
      || { werr "Почтовый сервер не ответил"; return; }
  else
    flt=$(jq -cn --arg b "$inb" '{inMailbox: $b}')
  fi
  flt=$(jq -c --argjson x "$fx" '. + $x' <<<"$flt")
  if [[ -n "$kind" ]]; then
    # Люди или рассылки: заголовки последних 500 писем разбираем сами, страницу собираем по номерам
    r=$(jm "$(jq -cn --arg i "$id" --argjson f "$flt" --arg q "${4:-}" '[
        ["Email/query", {accountId: $i, filter: ($f + (if $q != "" then {text: $q} else {} end)), sort: [{property: "receivedAt", isAscending: false}], limit: 500}, "0"],
        ["Email/get", {accountId: $i, "#ids": {resultOf: "0", name: "Email/query", path: "/ids"}, properties: ["header:List-Unsubscribe:asURLs", "header:List-Id:asText", "header:Precedence:asText"]}, "1"]]')" 2>/dev/null) \
      || { werr "Почтовый сервер не ответил"; return; }
    ids=$(jq -c --arg k "$kind" "$JQ_BULK"'([.methodResponses[1][1].list[]? | select(isbulk == ($k == "n")) | {key: .id, value: 1}] | from_entries) as $ok
      | [.methodResponses[0][1].ids[]? | select($ok[.])]' <<<"$r")
    r=$(jm "$(jq -cn --arg i "$id" --argjson d "${ids:-[]}" --argjson p "${2:-0}" '[
        ["Email/get", {accountId: $i, ids: $d[$p:$p + 25], properties: ["from", "to", "subject", "receivedAt", "keywords", "preview", "hasAttachment", "threadId", "mailboxIds", "size"]}, "1"],
        ["Thread/get", {accountId: $i, "#ids": {resultOf: "1", name: "Email/get", path: "/list/*/threadId"}}, "2"]]')" 2>/dev/null) \
      || { werr "Почтовый сервер не ответил"; return; }
    r=$(jq -c --argjson d "${ids:-[]}" --argjson p "${2:-0}" '.methodResponses |= [["Email/query", {total: ($d | length), position: $p}, "0"]] + .' <<<"$r")
  else
  r=$(jm "$(jq -cn --arg i "$id" --argjson f "$flt" --argjson p "${2:-0}" --arg q "${4:-}" '[
      ["Email/query", {accountId: $i, filter: ($f + (if $q != "" then {text: $q} else {} end)), sort: [{property: "receivedAt", isAscending: false}], position: $p, limit: 25, calculateTotal: true}, "0"],
      ["Email/get", {accountId: $i, "#ids": {resultOf: "0", name: "Email/query", path: "/ids"}, properties: ["from", "to", "subject", "receivedAt", "keywords", "preview", "hasAttachment", "threadId", "mailboxIds", "size"]}, "1"],
      ["Thread/get", {accountId: $i, "#ids": {resultOf: "1", name: "Email/get", path: "/list/*/threadId"}}, "2"]]')" 2>/dev/null) \
    || { werr "Почтовый сервер не ответил"; return; }
  fi
  jq -c --arg dre "$DSN_SUBJ_RE" --argjson snz "$(snooze_list "$1")" 'def nm: (. // [])[0] // {} | if (.name // "") != "" then .name else (.email // "") end;
    ([.methodResponses[2][1].list[]? | {key: .id, value: (.emailIds | length)}] | from_entries) as $tn
    | {total: (.methodResponses[0][1].total // 0), pos: (.methodResponses[0][1].position // 0),
    list: ([.methodResponses[1][1].list[]? | {id: .id, from: (.from | nm), to: (.to | nm), fe: ((.from // [])[0].email // "" | ascii_downcase), te: ((.to // [])[0].email // "" | ascii_downcase), more: (((.to // []) | length) > 1),
      subj: (.subject // ""), ts: (.receivedAt // ""), seen: ((.keywords // {})["$seen"] // false), fl: ((.keywords // {})["$flagged"] // false), tn: ($tn[.threadId // ""] // 1), snz: ($snz[.id] // 0), prev: ((.preview // "") | .[0:140]),
      att: (.hasAttachment // false), mb: ((.mailboxIds // {}) | keys | .[0] // ""), sz: (if (.hasAttachment // false) then (.size // 0) else 0 end),
      dsn: ((((.from // [])[0].email // "") | test("^mailer-daemon@"; "i")) or ((.subject // "") | test($dre; "i")))}] | sort_by(.ts) | reverse)}' <<<"$r"
}

# Одно письмо: текст, вложения списком; заодно отмечается прочитанным. АДРЕС ID_ПИСЬМА
web_mail() {
  local id m r
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  [[ "$2" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || { werr "Нет такого письма"; return; }
  web_mail_rd "$id" "$2" && return
  r=$(jm "$(jq -cn --arg i "$id" --arg e "$2" '[["Email/get", {accountId: $i, ids: [$e],
      properties: ["from", "to", "cc", "replyTo", "subject", "receivedAt", "textBody", "htmlBody", "bodyValues", "attachments", "keywords", "mailboxIds", "threadId", "header:List-Unsubscribe:asURLs", "header:Authentication-Results:asText:all"],
      fetchTextBodyValues: true, fetchHTMLBodyValues: true, maxBodyValueBytes: 400000}, "0"],
      ["Mailbox/get", {accountId: $i, properties: ["role"]}, "1"]]')" 2>/dev/null) \
    || { werr "Почтовый сервер не ответил"; return; }
  m=$(jq -c '.methodResponses[0][1].list[0] // empty' <<<"$r")
  [[ -n "$m" ]] || { werr "Письмо не найдено — возможно, его уже удалили"; return; }
  local role dsn='null' fe sj
  role=$(jq -r '(.methodResponses[0][1].list[0].mailboxIds // {}) as $in | [.methodResponses[1][1].list[]? | select($in[.id]) | .role // empty] | .[0] // ""' <<<"$r")
  fe=$(jq -r '(.from // [])[0].email // ""' <<<"$m"); sj=$(jq -r '.subject // ""' <<<"$m")
  if dsn_is "$fe" "$sj"; then
    dsn=$(dsn_info "$1" "$sj" "$(jq -r '. as $m | [$m.textBody[]? | ($m.bodyValues // {})[.partId].value // ""] | join("\n")' <<<"$m")")
  fi
  if jq -e '((.keywords // {})["$seen"] // false) | not' >/dev/null <<<"$m"; then
    jm "$(jq -cn --arg i "$id" --arg e "$2" '[["Email/set", {accountId: $i, update: {($e): {"keywords/$seen": true}}}, "0"]]')" >/dev/null 2>&1 || true
  fi
  # Другие письма этой переписки (кроме корзины и спама) — последние 20
  local thr='[]' tr
  if jq -e '(.threadId // "") != ""' >/dev/null <<<"$m"; then
    tr=$(jm "$(jq -cn --arg i "$id" --arg t "$(jq -r .threadId <<<"$m")" '[["Thread/get", {accountId: $i, ids: [$t]}, "0"],
        ["Email/get", {accountId: $i, "#ids": {resultOf: "0", name: "Thread/get", path: "/list/*/emailIds"}, properties: ["from", "subject", "receivedAt", "keywords", "preview", "mailboxIds"]}, "1"]]')" 2>/dev/null) || tr=""
    local skip
    skip=$(jq -c '[.methodResponses[1][1].list[]? | select(.role == "trash" or .role == "junk") | .id]' <<<"$r" 2>/dev/null) || skip='[]'
    [[ -z "$tr" ]] || thr=$(jq -c --arg e "$2" --argjson skip "${skip:-[]}" '
      [.methodResponses[1][1].list[]? | select(.id != $e) | select([(.mailboxIds // {}) | keys[] | IN($skip[])] | any | not)
         | {id: .id, from: (((.from // [])[0]) // {} | if (.name // "") != "" then .name else (.email // "") end), ts: (.receivedAt // ""),
            seen: ((.keywords // {})["$seen"] // false), prev: ((.preview // "") | .[0:120])}] | sort_by(.ts) | .[-20:]' <<<"$tr" 2>/dev/null) || thr='[]'
  fi
  # Картинки внутри письма (src="cid:…": логотипы, подписи) — временными ссылками на 15 минут
  local cids='{}' cl c b t sz tf u tot=0
  if jq -e '[(.htmlBody // [])[] | select(.type == "text/html")] | length > 0' >/dev/null 2>&1 <<<"$m"; then
    cl=$(jq -r '[(.htmlBody // [])[], (.attachments // [])[] | select((.cid // "") != "" and ((.type // "") | test("^image/(png|jpe?g|gif|webp)$"; "i")))]
      | unique_by(.cid) | .[0:20][] | [(.cid | gsub("^<|>$"; "")), .blobId, (.type | ascii_downcase), (.size // 0)] | @tsv' <<<"$m" 2>/dev/null)
    while IFS=$'\t' read -r c b t sz; do
      [[ -n "$c" && "$b" =~ ^[A-Za-z0-9_-]{1,128}$ && "$sz" =~ ^[0-9]+$ ]] || continue
      (( sz <= 2097152 && tot + sz <= 8388608 )) || continue
      tf=$(mktemp)
      if mb_blob "$id" "$b" "image" "$t" >"$tf" 2>/dev/null && [[ -s "$tf" ]] && u=$(web_file_put "image" "$t" <"$tf"); then
        cids=$(jq -c --arg k "$c" --arg u "$u" '. + {($k): $u}' <<<"$cids"); tot=$(( tot + sz ))
      fi
      rm -f "$tf"
    done <<<"$cl"
  fi
  jq -c --arg role "$role" --argjson dsn "$dsn" --argjson cids "$cids" --argjson thr "${thr:-[]}" 'def who: [(. // [])[] | if (.name // "") != "" then .name + " <" + (.email // "") + ">" else (.email // "") end] | join(", ");
    . as $m | ($m.bodyValues // {}) as $bv
    | ([$m.textBody[]? | select(.type == "text/plain") | $bv[.partId].value // ""] | join("\n")) as $t
    | ([$m.htmlBody[]? | select(.type == "text/html") | $bv[.partId].value // ""] | join("\n")) as $h
    | {from: ($m.from | who), to: ($m.to | who), cc: ($m.cc | who), subj: ($m.subject // ""), ts: ($m.receivedAt // ""),
       # Текст — для ответа и пересылки, HTML — чтобы показать письмо как его сверстали (с картинками)
       text: ($t | .[0:60000]), html: $h, trunc: ([$bv[] | .isTruncated // false] | any),
       att: [$m.attachments[]? | select(.type != "message/delivery-status") | {name: (.name // (if .type == "message/rfc822" then "исходное письмо" else "без имени" end)), size: (.size // 0), type: (.type // "")}],
       fe: (($m.from // [])[0].email // ""), rt: ([($m.replyTo // [])[] | .email] | join(", ")),
       toe: [($m.to // [])[] | .email], cce: [($m.cc // [])[] | .email],
       role: $role, dsn: $dsn, cids: $cids, thr: $thr,
       # Проверка отправителя при приёме (верхний Authentication-Results — от нашего сервера): pass/fail/none/…; "" — не проверялось (письмо изнутри)
       auth: (($m["header:Authentication-Results:asText:all"] // [])[0] // "" | ascii_downcase
              | {spf: ((capture("spf=(?<v>[a-z]+)") // {}).v // ""), dkim: ((capture("dkim=(?<v>[a-z]+)") // {}).v // ""), dmarc: ((capture("dmarc=(?<v>[a-z]+)") // {}).v // ""), srv: ((capture("^\\s*(?<v>[a-z0-9.-]+)") // {}).v // "")}), fl: (($m.keywords // {})["$flagged"] // false),
       # Отписка от рассылки: ссылка https (лучше) или адрес mailto: из заголовка List-Unsubscribe
       unsub: ([($m["header:List-Unsubscribe:asURLs"] // [])[] | select(test("^https://"; "i"))][0]
               // [($m["header:List-Unsubscribe:asURLs"] // [])[] | select(test("^mailto:"; "i"))][0] // "")}' <<<"$m"
}

# Сколько весит каждая папка — для полосы «Место в ящике». По 2000 последних писем папки;
# в папке больше — размер оценивается по среднему письму (est: true). АДРЕС
web_myspace() {
  local id bx q r
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  bx=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["name", "role", "totalEmails"]}, "0"]]')" 2>/dev/null) \
    || { werr "Почтовый сервер не ответил"; return; }
  bx=$(jq -c '[.methodResponses[0][1].list[]? | select((.totalEmails // 0) > 0)] | .[:30]' <<<"$bx")
  q=$(jq -c --arg i "$id" '[to_entries[] | .key as $k
      | ["Email/query", {accountId: $i, filter: {inMailbox: .value.id}, limit: 2000}, "q\($k)"],
        ["Email/get", {accountId: $i, "#ids": {resultOf: "q\($k)", name: "Email/query", path: "/ids"}, properties: ["size"]}, "g\($k)"]]' <<<"$bx")
  r='{}'
  [[ "$q" == "[]" ]] || r=$(jm "$q" 2>/dev/null) || r='{}'
  jq -cn --argjson b "$bx" --argjson r "$r" '($r.methodResponses // []) as $m
    | {list: [$b | to_entries[] | .key as $k | .value as $x
        | ([$m[] | select(.[2] == "g\($k)")][0][1].list // []) as $l
        | ($l | map(.size // 0) | add // 0) as $s
        | {id: $x.id, name: ($x.name // ""), role: ($x.role // ""), total: ($x.totalEmails // 0),
           size: (if ($l | length) > 0 and ($x.totalEmails // 0) > ($l | length) then ($s / ($l | length) * $x.totalEmails | floor) else $s end),
           est: (($x.totalEmails // 0) > ($l | length))}] | sort_by(-.size)}'
}

# Папки с числом писем; сколько весят корзина и спам. АДРЕС
web_folders() {
  local id r bx tr jk q
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  if r=$(rd_call <<<"{\"op\":\"folders\",\"id\":\"$id\"}") && [[ "$r" == \{*\} ]]; then printf '%s,"fp":%s}\n' "${r%\}}" "$(fp_get "$1")"; return; fi
  bx=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["name", "role", "totalEmails", "unreadEmails", "sortOrder", "parentId"]}, "0"]]')" 2>/dev/null) \
    || { werr "Почтовый сервер не ответил"; return; }
  bx=$(jq -c '.methodResponses[0][1].list // []' <<<"$bx")
  tr=$(jq -r '[.[] | select(.role == "trash")][0].id // empty' <<<"$bx")
  jk=$(jq -r '[.[] | select(.role == "junk")][0].id // empty' <<<"$bx")
  q=$(jq -cn --arg i "$id" --arg t "$tr" --arg j "$jk" '[($t, $j) | select(. != "") as $b | ($b | if . == $t then "t" else "j" end) as $k
      | ["Email/query", {accountId: $i, filter: {inMailbox: $b}, limit: 2000}, "\($k)q"],
        ["Email/get", {accountId: $i, "#ids": {resultOf: "\($k)q", name: "Email/query", path: "/ids"}, properties: ["size"]}, "\($k)g"]]')
  r='{}'
  [[ "$q" == "[]" ]] || r=$(jm "$q" 2>/dev/null) || r='{}'
  jq -cn --argjson b "$bx" --argjson r "$r" --argjson fp "$(fp_get "$1")" '
    ($r.methodResponses // []) as $m
    | def sz($k): ([$m[] | select(.[2] == $k + "g")][0][1].list // []) | {n: length, size: (map(.size // 0) | add // 0)};
    {folders: [$b[] | {id: .id, name: (.name // ""), role: (.role // ""), total: (.totalEmails // 0), unread: (.unreadEmails // 0), sub: (.parentId != null), parent: (.parentId // "")}]
       | sort_by(.role as $r | (["inbox", "drafts", "sent", "archive", "junk", "trash"] | map(. == $r) | index(true)) // 50, .name),
     trash: sz("t"), junk: sz("j"), fp: $fp}'
}


# Правила для входящих: «если отправитель/тема содержит … — в папку / прочитанным / важным / в корзину».
# Это правила Stalwart (x:MailRule) с именем «js-mail: правило …», пересылка — отдельным правилом.
RULE_PFX="js-mail: правило"
web_rules() { # АДРЕС → {rules:[{id,kind,v,act,to}]}
  local id r
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  r=$(jm "$(jq -cn --arg i "$id" '[["x:MailRule/get", {accountId: $i}, "0"]]')" 2>/dev/null) || { werr "Почтовый сервер не ответил"; return; }
  jq -c --arg p "$RULE_PFX" '{rules: [.methodResponses[0][1].list[]? | select((.name // "") | startswith($p))
    | (.conditions.matchAll // {} | to_entries | .[0].value // {}) as $c
    | (.actions // {}) as $a
    | ((.name // "") | split(" ") | last) as $na
    | {id: .id, kind: (if $c["@type"] == "Subject" then "subj" else "from" end), v: (($c.values // {}) | keys | .[0] // ""),
       act: (if $na == "block" or $na == "trash" then $na elif ($a.moveTo // {}) | length > 0 then "move" elif (($a.addKeywords // {})["$seen"] // false) then "read"
             elif (($a.addKeywords // {})["$flagged"] // false) then "flag" else "other" end),
       to: (($a.moveTo // {}) | keys | .[0] // "")}]}' <<<"$r"
}
web_rule() { # АДРЕС ARGS{op:add|del, kind, v, act, to, id}
  local id op kind v act to r n cond actions fid rid
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  op=$(jq -r '.op // ""' <<<"$2")
  if [[ "$op" == del ]]; then
    rid=$(jq -r '.id // ""' <<<"$2"); [[ "$rid" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || { werr "Нет такого правила"; return; }
    # Удаляем только свои правила, не пересылку и не правила из других программ
    r=$(web_rules "$1"); jq -e --arg r "$rid" '[.rules[]?.id] | index($r) != null' >/dev/null <<<"$r" || { werr "Нет такого правила"; return; }
    jm "$(jq -cn --arg i "$id" --arg r "$rid" '[["x:MailRule/set", {accountId: $i, destroy: [$r]}, "0"]]')" >/dev/null 2>&1 || { werr "Не получилось удалить"; return; }
    jq -cn '{ok: true, message: "Правило удалено"}'; return
  fi
  [[ "$op" == add ]] || { werr "Неизвестное действие"; return; }
  kind=$(jq -r '.kind // ""' <<<"$2"); act=$(jq -r '.act // ""' <<<"$2"); to=$(jq -r '.to // ""' <<<"$2")
  v=$(jq -r '.v // "" | gsub("[[:cntrl:]]"; " ") | ltrimstr(" ") | rtrimstr(" ") | .[0:120]' <<<"$2")
  [[ "$kind" =~ ^(from|subj)$ && "$act" =~ ^(move|read|flag|trash|block)$ ]] || { werr "Неизвестное правило"; return; }
  [[ -n "${v// /}" ]] || { werr "Укажите, что искать"; return; }
  [[ "$kind" == subj ]] || v="${v,,}"
  r=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["role"]}, "0"], ["x:MailRule/get", {accountId: $i}, "1"]]')" 2>/dev/null) \
    || { werr "Почтовый сервер не ответил"; return; }
  n=$(jq --arg p "$RULE_PFX" '[.methodResponses[1][1].list[]? | select((.name // "") | startswith($p))] | length' <<<"$r")
  (( n < 30 )) || { werr "Правил уже 30 — удалите лишние"; return; }
  case "$act" in
    move) fid=$(jq -r --arg t "$to" '[.methodResponses[0][1].list[]? | select(.id == $t) | .id][0] // empty' <<<"$r")
          [[ -n "$fid" ]] || { werr "Выберите папку"; return; }
          actions=$(jq -cn --arg f "$fid" '{moveTo: {($f): true}, stopProcessing: true}') ;;
    trash) fid=$(jq -r '[.methodResponses[0][1].list[]? | select(.role == "trash") | .id][0] // empty' <<<"$r")
           [[ -n "$fid" ]] || { werr "Нет папки «Корзина»"; return; }
           actions=$(jq -cn --arg f "$fid" '{moveTo: {($f): true}, stopProcessing: true}') ;;
    block) fid=$(jq -r '[.methodResponses[0][1].list[]? | select(.role == "junk") | .id][0] // empty' <<<"$r")
           [[ -n "$fid" ]] || { werr "Нет папки «Спам»"; return; }
           [[ "$kind" == from ]] || { werr "Заблокировать можно только отправителя"; return; }
           # Уже заблокирован — второе правило не нужно
           jq -e --arg p "$RULE_PFX from block" --arg v "$v" '[.methodResponses[1][1].list[]? | select(.name == $p and (.conditions.matchAll["0"].values // {} | has($v)))] | length == 0' >/dev/null <<<"$r" \
             || { jq -cn '{ok: true, message: "Отправитель уже заблокирован"}'; return; }
           actions=$(jq -cn --arg f "$fid" '{moveTo: {($f): true}, addKeywords: {"$junk": true}, stopProcessing: true}') ;;
    read) actions='{"addKeywords":{"$seen":true}}' ;;
    flag) actions='{"addKeywords":{"$flagged":true}}' ;;
  esac
  cond=$(jq -cn --arg t "$([[ $kind == subj ]] && echo Subject || echo From)" --arg v "$v" '{matchAll: {"0": {"@type": $t, operator: "contains", values: {($v): true}}}}')
  r=$(jm "$(jq -cn --arg i "$id" --arg nm "$RULE_PFX $kind $act" --argjson c "$cond" --argjson a "$actions" \
      '[["x:MailRule/set", {accountId: $i, create: {r: {name: $nm, position: 10, conditions: $c, actions: $a}}}, "0"]]')" 2>&1) \
    || { werr "Stalwart не сохранил правило: $(sed 's/^JMAP: //' <<<"$r" | head -c 200)"; return; }
  jq -e '.methodResponses[0][1].created.r.id' >/dev/null 2>&1 <<<"$r" || { werr "Stalwart не сохранил правило"; return; }
  jq -cn --arg a "$act" '{ok: true, message: (if $a == "block" then "Отправитель заблокирован — его новые письма уйдут в «Спам»" else "Правило добавлено — сработает для новых писем" end)}'
}
