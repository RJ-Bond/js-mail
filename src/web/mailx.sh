# ---- Почта в мини-приложении: много писем сразу, папки, «Напомнить позже», вложения, адресная книга, рассылки ----

# Email/set по частям: Stalwart принимает не больше 500 изменений за раз. УЧЁТКА JSON{update?, destroy?}
jm_set_chunks() {
  local id="$1" all="$2" i n part
  n=$(jq '[(.update // {} | length), (.destroy // [] | length)] | max' <<<"$all")
  for (( i = 0; i < n; i += 400 )); do
    part=$(jq -c --argjson i "$i" '{update: (.update // {} | to_entries | .[$i:$i + 400] | from_entries), destroy: (.destroy // [] | .[$i:$i + 400])}
      | with_entries(select(.value | length > 0))' <<<"$all")
    [[ "$part" == "{}" ]] && continue
    jm "$(jq -cn --arg a "$id" --argjson p "$part" '[["Email/set", ({accountId: $a} + $p), "0"]]')" >/dev/null || return 1
  done
}

# Действие над несколькими письмами: АДРЕС ARGS{ids:[…], op, to}
web_bulk() {
  local id ids op to r upd n
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  ids=$(jq -c '[.ids // [] | .[]? | strings | select(test("^[A-Za-z0-9_-]{1,64}$"))] | unique | .[0:500]' <<<"$2")
  n=$(jq 'length' <<<"$ids"); (( n > 0 )) || { werr "Не выбрано ни одного письма"; return; }
  op=$(jq -r '.op // ""' <<<"$2"); to=$(jq -r '.to // ""' <<<"$2")
  [[ "$op" =~ ^(read|unread|flag|unflag|move|del|spam|notspam|restore)$ ]] || { werr "Неизвестное действие"; return; }
  r=$(jm "$(jq -cn --arg i "$id" --argjson l "$ids" '[["Email/get", {accountId: $i, ids: $l, properties: ["mailboxIds"]}, "0"],
      ["Mailbox/get", {accountId: $i, properties: ["role"]}, "1"]]')" 2>/dev/null) || { werr "Почтовый сервер не ответил"; return; }
  if [[ "$op" == move ]]; then
    jq -e --arg t "$to" '[.methodResponses[1][1].list[]? | select(.id == $t)] | length == 1' >/dev/null <<<"$r" || { werr "Нет такой папки"; return; }
  fi
  upd=$(jq -c --arg op "$op" --arg to "$to" '
    ([.methodResponses[1][1].list[]? | {key: .id, value: (.role // "")}] | from_entries) as $R
    | ([.methodResponses[1][1].list[]? | select((.role // "") != "") | {key: .role, value: .id}] | from_entries) as $B
    | [.methodResponses[0][1].list[]?] as $L
    | def bin: .mailboxIds | keys | any($R[.] == "trash" or $R[.] == "junk");
      def box($r): if $B[$r] then {mailboxIds: {($B[$r]): true}} else error("нет папки " + $r) end;
    if $op == "del" then {destroy: [$L[] | select(bin) | .id], update: ([$L[] | select(bin | not) | {key: .id, value: box("trash")}] | from_entries)}
    else {update: ([$L[] | {key: .id, value: (
      if $op == "read" then {"keywords/$seen": true} elif $op == "unread" then {"keywords/$seen": null}
      elif $op == "flag" then {"keywords/$flagged": true} elif $op == "unflag" then {"keywords/$flagged": null}
      elif $op == "move" then {mailboxIds: {($to): true}}
      elif $op == "spam" then box("junk") + {"keywords/$junk": true, "keywords/$notjunk": null}
      elif $op == "notspam" then box("inbox") + {"keywords/$notjunk": true, "keywords/$junk": null}
      else box("inbox") end)}] | from_entries)} end' <<<"$r" 2>/dev/null) || { werr "В ящике нет нужной папки"; return; }
  n=$(jq '(.update // {} | length) + (.destroy // [] | length)' <<<"$upd")
  (( n > 0 )) || { werr "Письма не найдены — возможно, их уже удалили"; return; }
  jm_set_chunks "$id" "$upd" || { werr "Не получилось — попробуйте ещё раз"; return; }
  [[ "$op" != spam && "$op" != notspam ]] || spam_train "$id" "$( [[ "$op" == spam ]] && echo true || echo false)" "$(jq -c '.update // {} | keys' <<<"$upd")"
  jq -cn --arg op "$op" --argjson n "$n" --argjson d "$(jq '.destroy // [] | length' <<<"$upd")" '
    {ok: true, n: $n, gone: ($op | IN("move", "del", "spam", "notspam", "restore")),
     message: (({read: "Прочитано", unread: "Непрочитанными", flag: "Отмечено важным", unflag: "Отметка снята", move: "Перенесено в папку",
       del: (if $d == $n then "Удалено насовсем" else "В «Корзину»" end), spam: "В «Спам»", notspam: "Во «Входящие»", restore: "Во «Входящие»"}[$op]) + ": \($n)")}'
}

# Папка целиком: прочитать всё или очистить (в «Корзину»; из «Корзины» и «Спама» — насовсем). АДРЕС ОП ID_ПАПКИ
web_folder_bulk() {
  local id r role filt ids n upd
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  r=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["role"]}, "0"]]')" 2>/dev/null) || { werr "Почтовый сервер не ответил"; return; }
  if [[ "$3" == "@flagged" && "$2" == read ]]; then
    filt='{"hasKeyword":"$flagged","notKeyword":"$seen"}'
  else
    role=$(jq -r --arg x "$3" '[.methodResponses[0][1].list[]? | select(.id == $x) | .role // ""][0] // "-"' <<<"$r")
    [[ "$role" != "-" ]] || { werr "Папка не найдена"; return; }
    filt=$(jq -cn --arg x "$3" --arg op "$2" '{inMailbox: $x} + (if $op == "read" then {notKeyword: "$seen"} else {} end)')
  fi
  ids=$(jm "$(jq -cn --arg i "$id" --argjson f "$filt" '[["Email/query", {accountId: $i, filter: $f, limit: 5000}, "0"]]')" 2>/dev/null \
    | jq -c '.methodResponses[0][1].ids // []') || { werr "Почтовый сервер не ответил"; return; }
  n=$(jq 'length' <<<"$ids")
  (( n > 0 )) || { jq -cn --arg op "$2" '{ok: true, n: 0, message: (if $op == "read" then "Непрочитанных нет" else "Папка уже пустая" end)}'; return; }
  case "$2" in
    read) upd=$(jq -c '{update: (map({key: ., value: {"keywords/$seen": true}}) | from_entries)}' <<<"$ids") ;;
    clear)
      if [[ "$role" == trash || "$role" == junk ]]; then upd=$(jq -c '{destroy: .}' <<<"$ids")
      else
        local tr; tr=$(jq -r '[.methodResponses[0][1].list[]? | select(.role == "trash") | .id][0] // empty' <<<"$r")
        [[ -n "$tr" ]] || { werr "Нет папки «Корзина»"; return; }
        upd=$(jq -c --arg t "$tr" '{update: (map({key: ., value: {mailboxIds: {($t): true}}}) | from_entries)}' <<<"$ids")
      fi ;;
    *) werr "Неизвестное действие"; return ;;
  esac
  jm_set_chunks "$id" "$upd" || { werr "Получилось не до конца — попробуйте ещё раз"; return; }
  # Перенесённые в «Корзину» — их номера, чтобы «Вернуть» положило письма обратно
  jq -cn --arg op "$2" --argjson n "$n" --arg r "${role:-}" --argjson ids "$ids" '{ok: true, n: $n, message: (if $op == "read" then "Прочитано: \($n)"
    elif $r == "trash" or $r == "junk" then "Удалено насовсем: \($n)" else "В «Корзину»: \($n)" end)}
    + (if $op == "clear" and $r != "trash" and $r != "junk" and $n <= 2000 then {back: $ids} else {} end)'
}

# Папка перед удалением или очисткой: сколько писем и места, самое старое, последние письма, подпапки,
# у «Корзины» и «Спама» — автоочистка. АДРЕС ID_ПАПКИ
web_folder_info() {
  local id r
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  [[ "$2" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || { werr "Папка не найдена"; return; }
  # Сначала — есть ли такая папка: с чужой папкой в фильтре сервер отклоняет весь запрос
  r=$(jm "$(jq -cn --arg i "$id" --arg f "$2" '[["Mailbox/get", {accountId: $i, ids: [$f], properties: ["id"]}, "0"]]')" 2>/dev/null) || { werr "Почтовый сервер не ответил"; return; }
  jq -e '(.methodResponses[0][1].list // []) | length == 1' >/dev/null <<<"$r" || { werr "Папка не найдена"; return; }
  r=$(jm "$(jq -cn --arg i "$id" --arg f "$2" '[
      ["Mailbox/get", {accountId: $i, properties: ["totalEmails", "parentId", "role"]}, "b"],
      ["Email/query", {accountId: $i, filter: {inMailbox: $f}, limit: 2000}, "q"],
      ["Email/get", {accountId: $i, "#ids": {resultOf: "q", name: "Email/query", path: "/ids"}, properties: ["size"]}, "s"],
      ["Email/query", {accountId: $i, filter: {inMailbox: $f}, sort: [{property: "receivedAt", isAscending: false}], limit: 4}, "l"],
      ["Email/get", {accountId: $i, "#ids": {resultOf: "l", name: "Email/query", path: "/ids"}, properties: ["from", "subject", "receivedAt"]}, "lg"],
      ["Email/query", {accountId: $i, filter: {inMailbox: $f}, sort: [{property: "receivedAt", isAscending: true}], limit: 1}, "o"],
      ["Email/get", {accountId: $i, "#ids": {resultOf: "o", name: "Email/query", path: "/ids"}, properties: ["receivedAt"]}, "og"]]')" 2>/dev/null) \
    || { werr "Почтовый сервер не ответил"; return; }
  r=$(jq -c --arg f "$2" --arg ac "$(ac_get "$1")" '.methodResponses as $m | def R($t): ([$m[] | select(.[2] == $t)][0][1] // {});
    ([R("b").list[]? | select(.id == $f)][0]) as $b
    | if $b == null then {error: "Папка не найдена"} else
      (R("s").list // []) as $s | ($b.totalEmails // 0) as $n | ($s | map(.size // 0) | add // 0) as $z
      | {n: $n, size: (if ($s | length) > 0 and $n > ($s | length) then ($z / ($s | length) * $n | floor) else $z end), est: ($n > ($s | length)),
         old: (R("og").list[0].receivedAt // ""), kids: ([R("b").list[]? | select(.parentId == $f)] | length),
         list: ([R("lg").list[]? | {from: ((.from // [])[0] // {} | if (.name // "") != "" then .name else (.email // "") end), subj: (.subject // ""), ts: (.receivedAt // "")}] | sort_by(.ts) | reverse)}
        + (if ($b.role // "") == "trash" or ($b.role // "") == "junk" then {auto: ($ac | tonumber? // 0)} else {} end) end' <<<"$r")
  if jq -e '.error' >/dev/null <<<"$r"; then werr "$(jq -r '.error' <<<"$r")"; return; fi
  printf '%s\n' "$r"
}

# «Вернуть» после «Очистить — всё в «Корзину»»: письма из «Корзины» — обратно в папку. АДРЕС ARGS{id, ids}
web_folder_back() {
  local id f ids r upd n
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  f=$(jq -r '.id // ""' <<<"$2"); [[ "$f" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || { werr "Папка не найдена"; return; }
  ids=$(jq -c '[.ids // [] | .[]? | strings | select(test("^[A-Za-z0-9_-]{1,64}$"))] | unique | .[0:2000]' <<<"$2")
  [[ "$(jq 'length' <<<"$ids")" -gt 0 ]] || { werr "Нечего возвращать"; return; }
  r=$(jm "$(jq -cn --arg i "$id" --argjson l "$ids" '[["Mailbox/get", {accountId: $i, properties: ["role"]}, "0"],
      ["Email/get", {accountId: $i, ids: $l, properties: ["mailboxIds"]}, "1"]]')" 2>/dev/null) || { werr "Почтовый сервер не ответил"; return; }
  jq -e --arg f "$f" '[.methodResponses[0][1].list[]? | select(.id == $f)] | length == 1' >/dev/null <<<"$r" || { werr "Папки больше нет"; return; }
  upd=$(jq -c --arg f "$f" '([.methodResponses[0][1].list[]? | select(.role == "trash") | .id][0] // "") as $t
    | {update: ([.methodResponses[1][1].list[]? | select(.mailboxIds[$t]) | {key: .id, value: {mailboxIds: {($f): true}}}] | from_entries)}' <<<"$r")
  n=$(jq '.update | length' <<<"$upd")
  (( n > 0 )) || { werr "Письма уже не в «Корзине»"; return; }
  jm_set_chunks "$id" "$upd" || { werr "Получилось не до конца — попробуйте ещё раз"; return; }
  jq -cn --argjson n "$n" '{ok: true, n: $n, message: "Вернулось писем: \($n)"}'
}

# Автоочистка «Корзины» и «Спама»: письма старше N дней удаляются ночью. Файл: адрес<TAB>дней
ac_get() { awk -F'\t' -v a="${1,,}" '$1 == a {print $2; exit}' "$BASE_DIR/autoclean" 2>/dev/null || true; }
ac_set() { # АДРЕС ДНЕЙ (0 — выключить)
  local f="$BASE_DIR/autoclean"
  touch "$f"; chmod 600 "$f"
  awk -F'\t' -v a="${1,,}" '$1 != a' "$f" >"$f.t"
  (( $2 > 0 )) && printf '%s\t%s\n' "${1,,}" "$2" >>"$f.t"
  mv -f "$f.t" "$f"; chmod 600 "$f"
}
do_mail_autoclean() {
  local f="$BASE_DIR/autoclean" a d id r bx ids n tot=0 boxes=0 before
  [[ -s "$f" ]] || { echo "Автоочистка не включена ни в одном ящике"; return 0; }
  while IFS=$'\t' read -r a d <&3; do
    [[ -n "$a" && "$d" =~ ^[0-9]+$ ]] && (( d > 0 )) || continue
    id=$(mb_resolve "$a"); [[ -n "$id" ]] || continue
    before=$(date -u -d "-$d days" +%Y-%m-%dT%H:%M:%SZ)
    r=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["role"]}, "0"]]')" 2>/dev/null) || continue
    boxes=$(( boxes + 1 ))
    while read -r bx; do
      [[ -n "$bx" ]] || continue
      ids=$(jm "$(jq -cn --arg i "$id" --arg b "$bx" --arg t "$before" '[["Email/query", {accountId: $i, filter: {inMailbox: $b, before: $t}, limit: 5000}, "0"]]')" 2>/dev/null \
        | jq -c '.methodResponses[0][1].ids // []') || continue
      n=$(jq 'length' <<<"$ids"); (( n > 0 )) || continue
      jm_set_chunks "$id" "$(jq -c '{destroy: .}' <<<"$ids")" </dev/null && tot=$(( tot + n ))
    done < <(jq -r '.methodResponses[0][1].list[]? | select(.role == "trash" or .role == "junk") | .id' <<<"$r")
  done 3<"$f"
  echo "$(date -Is) автоочистка: ящиков $boxes, удалено писем $tot"
}

# Вид папок (цвет, значок, порядок, скрытые) — на сервере, одинаковый на всех устройствах
fp_file() { printf '%s/fprefs/%s' "$BASE_DIR" "$(printf '%s' "${1,,}" | sha256sum | cut -c1-16)"; }
fp_get() { local f; [[ -d "$BASE_DIR/fprefs" ]] || { echo "{}"; return; }; f=$(fp_file "$1"); { [[ -s "$f" ]] && jq -c 'if type == "object" then . else {} end' "$f" 2>/dev/null; } || echo '{}'; }
web_fpref() { # АДРЕС ARGS{op:set|order|hide, id, c, i, o, on}
  local f cur
  f=$(fp_file "$1")
  cur=$(jq -c --argjson a "$2" '
    def okid: type == "string" and test("^[A-Za-z0-9_@-]{1,64}$");
    ($a.id // "") as $id
    | if $a.op == "set" and ($id | okid) then
        .c = ((.c // {}) + {($id): ($a.c // "" | tostring | .[0:12])} | with_entries(select(.value | test("^[a-z]{1,12}$"))))
        | .i = ((.i // {}) + {($id): ($a.i // "" | tostring | .[0:12])} | with_entries(select(.value | test("^[a-z]{1,12}$"))))
      elif $a.op == "order" then .o = [$a.o // [] | .[]? | select(okid)][0:200]
      elif $a.op == "hide" and ($id | okid) then .h = ((.h // []) - [$id] + (if $a.on then [$id] else [] end))
      else error("bad") end' <<<"$(fp_get "$1")" 2>/dev/null) || { werr "Неизвестное действие"; return; }
  mkdir -p "$BASE_DIR/fprefs"; chmod 700 "$BASE_DIR/fprefs"
  printf '%s' "$cur" >"$f.tmp" && mv -f "$f.tmp" "$f"
  jq -cn --argjson p "$cur" '{ok: true, fp: $p}'
}

# Подпапка: создать внутри другой папки. АДРЕС ID_РОДИТЕЛЯ ИМЯ
web_subfolder() {
  local id r name
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  name=$(jq -rn --arg n "$3" '$n | gsub("[\\r\\n\\t/]+"; " ") | gsub("^\\s+|\\s+$"; "") | .[0:60]')
  [[ -n "$name" ]] || { werr "Введите название папки"; return; }
  r=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["name", "role", "parentId"]}, "0"]]')" 2>/dev/null) || { werr "Почтовый сервер не ответил"; return; }
  jq -e --arg p "$2" '[.methodResponses[0][1].list[]? | select(.id == $p and (.role // "") != "trash" and (.role // "") != "junk")] | length == 1' >/dev/null <<<"$r" \
    || { werr "Папка не найдена"; return; }
  jq -e --arg p "$2" --arg n "$name" '[.methodResponses[0][1].list[]? | select(.parentId == $p and ((.name // "") | ascii_downcase) == ($n | ascii_downcase))] | length == 0' >/dev/null <<<"$r" \
    || { werr "Папка «$name» здесь уже есть"; return; }
  jm "$(jq -cn --arg i "$id" --arg n "$name" --arg p "$2" '[["Mailbox/set", {accountId: $i, create: {m: {name: $n, parentId: $p}}}, "0"]]')" >/dev/null 2>&1 \
    || { werr "Папка не создалась"; return; }
  jq -cn '{ok: true, message: "Папка создана"}'
}

# ---- «Напомнить позже»: письмо уходит в папку «Отложено» и в срок возвращается во «Входящие» непрочитанным
SNOOZE_FILE="$BASE_DIR/snooze"   # когда  адрес  id_письма  id_папки_«Отложено»
SNOOZE_NAME="Отложено"
web_snooze() { # АДРЕС ARGS{ids:[…], at}
  local id ids at now r sid n tmp
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  ids=$(jq -c '[.ids // [] | .[]? | strings | select(test("^[A-Za-z0-9_-]{1,64}$"))] | unique | .[0:100]' <<<"$2")
  n=$(jq 'length' <<<"$ids"); (( n > 0 )) || { werr "Не выбрано ни одного письма"; return; }
  at=$(jq -r '.at // 0 | tonumber? // 0 | floor' <<<"$2"); now=$(date +%s)
  (( at >= now + 60 )) || { werr "Это время уже прошло — выберите другое"; return; }
  (( at <= now + 92 * 86400 )) || { werr "Не дальше чем через три месяца"; return; }
  (( $(awk -F'\t' -v a="${1,,}" '$2 == a' "$SNOOZE_FILE" 2>/dev/null | wc -l) + n <= 300 )) || { werr "Отложено уже слишком много писем"; return; }
  r=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["name", "role", "parentId"]}, "0"]]')" 2>/dev/null) || { werr "Почтовый сервер не ответил"; return; }
  sid=$(jq -r --arg n "$SNOOZE_NAME" '[.methodResponses[0][1].list[]? | select(.parentId == null and .name == $n) | .id][0] // empty' <<<"$r")
  if [[ -z "$sid" ]]; then
    r=$(jm "$(jq -cn --arg i "$id" --arg n "$SNOOZE_NAME" '[["Mailbox/set", {accountId: $i, create: {s: {name: $n, parentId: null}}}, "0"]]')" 2>/dev/null) || { werr "Не создалась папка «$SNOOZE_NAME»"; return; }
    sid=$(jq -r '.methodResponses[0][1].created.s.id // empty' <<<"$r"); [[ -n "$sid" ]] || { werr "Не создалась папка «$SNOOZE_NAME»"; return; }
  fi
  jm_set_chunks "$id" "$(jq -c --arg s "$sid" '{update: (map({key: ., value: {mailboxIds: {($s): true}, "keywords/$seen": true}}) | from_entries)}' <<<"$ids")" \
    || { werr "Не получилось отложить"; return; }
  tmp=$(jq -r --arg at "$at" --arg a "${1,,}" --arg s "$sid" '.[] | [$at, $a, ., $s] | @tsv' <<<"$ids")
  ( flock 7; awk -F'\t' -v a="${1,,}" -v l="$(jq -r 'join(" ")' <<<"$ids")" 'BEGIN { split(l, x, " "); for (k in x) d[x[k]] = 1 } !($2 == a && ($3 in d))' "$SNOOZE_FILE" 2>/dev/null >"$SNOOZE_FILE.tmp"
    printf '%s\n' "$tmp" >>"$SNOOZE_FILE.tmp"; mv -f "$SNOOZE_FILE.tmp" "$SNOOZE_FILE"; chmod 600 "$SNOOZE_FILE" ) 7>>"$SNOOZE_FILE.lock"
  jq -cn --argjson n "$n" '{ok: true, gone: true, message: (if $n == 1 then "Письмо вернётся во «Входящие» в срок" else "Письма вернутся во «Входящие» в срок" end)}'
}
snooze_list() { # АДРЕС → {id: когда}
  { [[ -s "$SNOOZE_FILE" ]] && awk -F'\t' -v a="${1,,}" '$2 == a' "$SNOOZE_FILE"; } | jq -Rsc 'split("\n") | map(select(length > 0) | split("\t") | {key: .[2], value: (.[0] | tonumber)}) | from_entries'
}
# Раз в минуту из бота: вернуть письма, которым пришёл срок
snooze_tick() {
  local now due a e s id r ib subj from
  [[ -s "$SNOOZE_FILE" ]] || return 0
  now=$(date +%s)
  due=$( ( flock 7; awk -F'\t' -v n="$now" '$1 <= n' "$SNOOZE_FILE"
    awk -F'\t' -v n="$now" '$1 > n' "$SNOOZE_FILE" >"$SNOOZE_FILE.tmp" && mv -f "$SNOOZE_FILE.tmp" "$SNOOZE_FILE"; chmod 600 "$SNOOZE_FILE" ) 7>>"$SNOOZE_FILE.lock")
  [[ -n "$due" ]] || return 0
  container_running stalwart-mail || { printf '%s\n' "$due" >>"$SNOOZE_FILE"; return 0; }
  while IFS=$'\t' read -r _ a e s; do
    [[ "$e" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || continue
    id=$(mb_resolve "$a"); [[ -n "$id" ]] || continue
    r=$(jm "$(jq -cn --arg i "$id" --arg e "$e" '[["Email/get", {accountId: $i, ids: [$e], properties: ["mailboxIds", "subject", "from"]}, "0"],
        ["Mailbox/get", {accountId: $i, properties: ["role"]}, "1"]]')" 2>/dev/null) || continue
    # Письмо уже переложили сами — не трогаем
    jq -e --arg s "$s" '.methodResponses[0][1].list[0].mailboxIds[$s] == true' >/dev/null 2>&1 <<<"$r" || continue
    ib=$(jq -r '[.methodResponses[1][1].list[]? | select(.role == "inbox") | .id][0] // empty' <<<"$r"); [[ -n "$ib" ]] || continue
    jm "$(jq -cn --arg i "$id" --arg e "$e" --arg b "$ib" '[["Email/set", {accountId: $i, update: {($e): {mailboxIds: {($b): true}, "keywords/$seen": null}}}, "0"]]')" >/dev/null 2>&1 || continue
    subj=$(jq -r '.methodResponses[0][1].list[0].subject // "" | .[0:120]' <<<"$r")
    from=$(jq -r '.methodResponses[0][1].list[0].from[0] | (.name // .email // "") | .[0:60]' <<<"$r" 2>/dev/null)
    printf '%s отложенное письмо вернулось: %s\n' "$(date -Is)" "$a"
    quota_max_owner "$a" "$(mx_msg "⏰" "Напоминание о письме" "👤 $(h "$(nolink "${from:-без отправителя}")")" "📝 $(h "${subj:-без темы}")" "<i>Оно снова во «Входящих».</i>")" || true
  done <<<"$due"
}

# ---- Вложения с устройства: файл приходит в hook (/up), здесь уходит в Stalwart. УЧЁТКА ФАЙЛ ТИП → blobId
mb_upload() {
  local auth rc ST_IP tmp="/tmp/jsm-up-$$-$RANDOM"
  if [[ -n "$STALWART_API_KEY" ]]; then auth="header = $(curl_cfg_q "Authorization: Bearer $STALWART_API_KEY")"
  else auth="user = $(curl_cfg_q "$STALWART_ADMIN_USER:$STALWART_INIT_PASS")"; fi
  if st_addr; then
    # Файл лежит на хосте — отправляем сразу, без копии в контейнер
    rc=0
    auth=$(printf '%s\nheader = %s\n' "$auth" "$(curl_cfg_q "Content-Type: $3")" | curl -q -sS -f -m 300 --connect-timeout 3 --noproxy '*' --connect-to "stalwart-mail:8080:$ST_IP:8080" \
      -K - --data-binary "@$2" "http://stalwart-mail:8080/jmap/upload/$1/") || rc=$?
    (( rc != 0 )) || jq -r '.blobId // empty' <<<"$auth"
    return "$rc"
  fi
  docker exec -i stalwart-mail sh -c "cat > $tmp" <"$2" || return 1
  printf '%s\nheader = %s\ndata-binary = "@%s"\nurl = %s\n' "$auth" "$(curl_cfg_q "Content-Type: $3")" "$tmp" "$(curl_cfg_q "http://stalwart-mail:8080/jmap/upload/$1/")" \
    | docker exec -i stalwart-mail sh -c "curl -sS -f -m 300 -K -; rc=\$?; rm -f $tmp; exit \$rc" | jq -r '.blobId // empty'
}
# Загруженные файлы письма → JSON для attachments. ВЛАДЕЛЕЦ УЧЁТКА СПИСОК[{f}]; ошибка — текстом и код 1
up_attach() {
  local own="$1" acc="$2" f meta nm ty sz tot=0 out='[]' b
  while read -r f; do
    [[ "$f" =~ ^[a-f0-9]{32}$ ]] || { echo "Вложение не найдено — прикрепите файл ещё раз"; return 1; }
    [[ -s "$HOOK_DIR/up/$f" && -r "$HOOK_DIR/up/$f.meta" ]] || { echo "Вложение устарело — прикрепите файл ещё раз"; return 1; }
    meta=$(cat "$HOOK_DIR/up/$f.meta")
    [[ "$(jq -r '.o // ""' <<<"$meta")" == "$own" ]] || { echo "Вложение не найдено — прикрепите файл ещё раз"; return 1; }
    nm=$(jq -r '.n // "файл" | gsub("[/\\\\\\r\\n]"; "_") | .[0:120]' <<<"$meta")
    ty=$(jq -r '.t // ""' <<<"$meta"); [[ "$ty" =~ ^[A-Za-z0-9.+-]{1,60}/[A-Za-z0-9.+-]{1,80}$ ]] || ty="application/octet-stream"
    sz=$(stat -c %s "$HOOK_DIR/up/$f"); tot=$(( tot + sz ))
    (( tot <= 26214400 )) || { echo "Вложения больше 25 МБ — отправьте часть файлов отдельным письмом"; return 1; }
    b=$(mb_upload "$acc" "$HOOK_DIR/up/$f" "$ty") && [[ -n "$b" ]] || { echo "Файл «$nm» не загрузился на почтовый сервер"; return 1; }
    out=$(jq -c --arg b "$b" --arg n "$nm" --arg t "$ty" '. + [{blobId: $b, name: $n, type: $t, disposition: "attachment"}]' <<<"$out")
  done < <(jq -r '.[]?.f // empty' <<<"$3" | head -n 10)
  printf '%s' "$out"
}

# ---- Адресная книга: свои контакты, кроме тех, что собираются из переписки
book_file() { printf '%s/contacts/%s.book' "$BASE_DIR" "$(printf '%s' "${1,,}" | sha256sum | cut -c1-16)"; }
book_get() { local f; f=$(book_file "$1"); { [[ -s "$f" ]] && jq -c 'if type == "array" then . else [] end' "$f" 2>/dev/null; } || echo '[]'; }
web_book() { # АДРЕС ARGS{op:list|add|del, e, n}
  local f cur op e n
  f=$(book_file "$1"); cur=$(book_get "$1"); op=$(jq -r '.op // "list"' <<<"$2")
  case "$op" in
    list) jq -cn --argjson l "$cur" '{list: ($l | sort_by(.n // .e | ascii_downcase))}'; return ;;
    add)
      e=$(jq -r '.e // "" | ascii_downcase | gsub("\\s"; "")' <<<"$2"); n=$(jq -r '.n // "" | gsub("[[:cntrl:]<>\",;]"; " ") | gsub("^\\s+|\\s+$"; "") | .[0:80]' <<<"$2")
      [[ "$e" =~ ^[^@[:space:]\<\>\",\;]+@[a-z0-9.-]+\.[a-z0-9-]{2,}$ ]] || { werr "Неверный адрес"; return; }
      (( $(jq 'length' <<<"$cur") < 1000 )) || { werr "В книге уже 1000 адресов"; return; }
      cur=$(jq -c --arg e "$e" --arg n "$n" '[.[] | select(.e != $e)] + [{e: $e, n: $n}]' <<<"$cur") ;;
    del)
      e=$(jq -r '.e // "" | ascii_downcase' <<<"$2")
      cur=$(jq -c --arg e "$e" '[.[] | select(.e != $e)]' <<<"$cur") ;;
    # Импорт из файла (vCard, CSV Gmail/Яндекса/Outlook разбирает страница): новые добавляются,
    # у известных адресов пустое имя дополняется; всего не больше 1000
    import)
      local res
      # книга до 1000 адресов — через файл, не аргументом (предел длины аргумента)
      res=$(jq -c --slurpfile cur <(printf '%s' "$cur") '
        ([.list // [] | .[0:3000][] | {e: (.e // "" | tostring | ascii_downcase | gsub("\\s"; "")), n: (.n // "" | tostring | gsub("[[:cntrl:]<>\",;]"; " ") | gsub("\\s+"; " ") | gsub("^ | $"; "") | .[0:80])}
          | select(.e | test("^[^@\\s<>\",;]+@[a-z0-9.-]+\\.[a-z0-9-]{2,}$"))] | unique_by(.e)) as $in
        | ($cur[0] | map({(.e): .}) | add // {}) as $m
        | reduce $in[] as $c ({m: $m, add: 0, upd: 0, skip: 0, n: ($cur[0] | length)};
            if .m[$c.e] then (if (.m[$c.e].n // "") == "" and $c.n != "" then .m[$c.e].n = $c.n | .upd += 1 else .skip += 1 end)
            elif .n >= 1000 then .skip += 1
            else .m[$c.e] = $c | .add += 1 | .n += 1 end)
        | {list: [.m[]], add, upd, skip, total: ($in | length)}' <<<"$2") || { werr "Не удалось разобрать список"; return; }
      [[ "$(jq '.total' <<<"$res")" != 0 ]] || { werr "В файле не нашлось адресов почты"; return; }
      cur=$(jq -c '.list' <<<"$res") ;;
    *) werr "Неизвестное действие"; return ;;
  esac
  mkdir -p "$BASE_DIR/contacts"; chmod 700 "$BASE_DIR/contacts"
  printf '%s' "$cur" >"$f.tmp" && mv -f "$f.tmp" "$f"
  rm -f "${f%.book}"   # подсказки адресов пересоберутся с книгой
  if [[ "$op" == import ]]; then
    jq -c '{ok: true, add, upd, skip, message: ("Добавлено: " + (.add | tostring) + (if .upd > 0 then ", дополнено имён: " + (.upd | tostring) else "" end) + (if .skip > 0 then ", уже были или не поместились: " + (.skip | tostring) else "" end))}' <<<"$res"
    return
  fi
  jq -cn --arg op "$op" '{ok: true, message: (if $op == "add" then "Сохранено в адресной книге" else "Удалено из адресной книги" end)}'
}

# ---- Мои рассылки: отправители писем с «List-Unsubscribe» за последнее время
web_subs() { # АДРЕС
  local id r tr
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  r=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["role"]}, "0"], ["x:MailRule/get", {accountId: $i}, "1"]]')" 2>/dev/null) \
    || { werr "Почтовый сервер не ответил"; return; }
  tr=$(jq -c '[.methodResponses[0][1].list[]? | select(.role == "trash") | .id]' <<<"$r")
  # Фильтр по заголовку Stalwart не умеет — смотрим последние 400 писем (кроме «Корзины»)
  r=$(jq -c '.methodResponses[1]' <<<"$r")
  r=$(jm "$(jq -cn --arg i "$id" --argjson t "$tr" '[["Email/query", {accountId: $i, filter: {inMailboxOtherThan: $t}, sort: [{property: "receivedAt", isAscending: false}], limit: 400}, "0"],
      ["Email/get", {accountId: $i, "#ids": {resultOf: "0", name: "Email/query", path: "/ids"}, properties: ["from", "receivedAt", "header:List-Unsubscribe:asURLs"]}, "1"]]')" 2>/dev/null \
    | jq -c --argjson rl "$r" '. + {rules: $rl}') || { werr "Почтовый сервер не ответил"; return; }
  jq -c --arg p "$RULE_PFX" '
    [.rules[1].list[]? | select((.name // "") == $p + " from block") | .conditions.matchAll["0"].values // {} | keys[]] as $blk
    | {list: ([.methodResponses[1][1].list[]? | select((."header:List-Unsubscribe:asURLs" // []) | length > 0)
        | {e: (.from[0].email // "" | ascii_downcase), n: (.from[0].name // ""), ts: .receivedAt,
           u: ((."header:List-Unsubscribe:asURLs" // []) | (map(select(test("^https:"; "i"))) + map(select(test("^mailto:"; "i"))))[0] // "")}
        | select(.e != "")]
      | group_by(.e) | map({e: .[0].e, n: ([.[].n | select(. != "")][0] // ""), c: length, ts: (map(.ts) | max), u: ([.[].u | select(. != "")][0] // "")}
        | .b = (.e as $e | any($blk[]; . as $x | $e | contains($x))))
      | sort_by(-.c) | .[0:100])}' <<<"$r"
}
