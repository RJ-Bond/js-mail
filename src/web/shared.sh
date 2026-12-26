# ---- Общие ящики (info@, sales@): группа Stalwart ----
# Письма на адрес группы лежат в её собственном ящике; каждый участник видит его вторым ящиком:
# в почтовой программе — папкой «Shared Folders», в мини-приложении — переключателем над письмами.
sh_groups_json() { # → [{id, a, name, used, mem: [адреса]}]
  st_acc_list 'id,emailAddress,@type,memberGroupIds,description,usedDiskQuota' | jq -sc '
    [.[] | select(."@type" == "User" and .emailAddress)] as $U
    | [.[] | select(."@type" == "Group" and .emailAddress) | . as $g
        | {id, a: (.emailAddress | ascii_downcase), name: (.description // ""), used: (.usedDiskQuota // 0),
           mem: [$U[] | select((.memberGroupIds // {})[$g.id]) | .emailAddress | ascii_downcase] | sort}] | sort_by(.a)' 2>/dev/null || echo '[]'
}
# Общие ящики, где ЯЩИК — участник
sh_member_of() { sh_groups_json | jq -c --arg a "${1,,}" '[.[] | select(.mem | index($a)) | {a, name}]'; }
sh_is_member() { # ЯЩИК ОБЩИЙ
  sh_groups_json | jq -e --arg a "${1,,}" --arg g "${2,,}" 'any(.[]; .a == $g and (.mem | index($a)))' >/dev/null
}
sh_gid() { sh_groups_json | jq -r --arg g "${1,,}" '[.[] | select(.a == $g) | .id][0] // empty'; }
sh_add() { # АДРЕС НАЗВАНИЕ
  local a="${1,,}" l d did
  l="${a%@*}"; d="${a#*@}"
  [[ "$a" == ?*@?* && "$l" =~ ^[a-z0-9]([a-z0-9._-]*[a-z0-9])?$ ]] || { echo "Адрес — латиница, цифры, точка и дефис, например info@$MAIL_DOMAIN"; return 1; }
  is_mail_domain "$d" || { echo "Домен $d не подключён к почте"; return 1; }
  ! addr_taken "$a" || { echo "Адрес $a уже занят ящиком или псевдонимом"; return 1; }
  did=$(st_domain_id "$d"); [[ -n "$did" ]] || { echo "Домен $d не найден в Stalwart"; return 1; }
  st_cli create account --field '@type=Group' --field name="$l" --field domainId="$did" --field description="${2:0:60}" >/dev/null 2>&1 \
    || { echo "Stalwart не создал общий ящик"; return 1; }
}
sh_del() { # АДРЕС — группа удаляется вместе с письмами
  local g u m
  g=$(sh_gid "$1"); [[ -n "$g" ]] || { echo "Нет такого общего ящика"; return 1; }
  # Пока в группе есть участники, Stalwart её не удалит («Linked by») — сначала исключаем их
  while IFS=$'\t' read -r u m; do
    [[ -n "$u" ]] || continue
    st_cli update account "$u" --json "$(jq -cn --argjson m "$m" '{memberGroupIds: $m}')" >/dev/null 2>&1 || true
  done < <(st_acc_list 'id,memberGroupIds' \
    | jq -r --arg g "$g" 'select((.memberGroupIds // {}) | has($g)) | [.id, (.memberGroupIds | del(.[$g]) | tojson)] | @tsv' 2>/dev/null)
  st_cli delete account --ids "$g" >/dev/null 2>&1 || { echo "Stalwart не удалил общий ящик"; return 1; }
}
sh_member() { # ОБЩИЙ УЧАСТНИК add|del
  local g u cur new
  g=$(sh_gid "$1"); [[ -n "$g" ]] || { echo "Нет такого общего ящика"; return 1; }
  u=$(mb_resolve "${2,,}"); [[ -n "$u" ]] || { echo "Ящика ${2,,} нет"; return 1; }
  cur=$(st_acc_get "$u" | jq -c '.memberGroupIds // {}') || cur='{}'
  if [[ "$3" == add ]]; then new=$(jq -c --arg g "$g" '. + {($g): true}' <<<"$cur"); else new=$(jq -c --arg g "$g" 'del(.[$g])' <<<"$cur"); fi
  st_cli update account "$u" --json "$(jq -cn --argjson m "$new" '{memberGroupIds: $m}')" >/dev/null 2>&1 || { echo "Stalwart не изменил участников"; return 1; }
  mu_tell "${2,,}" "$(mx_msg "👥" "$( [[ "$3" == add ]] && echo "Вам открыт общий ящик" || echo "Доступ к общему ящику закрыт")" "📮 $(h "$(nolink "${1,,}")")" \
    "$( [[ "$3" == add ]] && echo "Он появился в «Почте» мини-приложения и в почтовой программе (папка «Shared Folders»).")")" 2>/dev/null || true
}
# Панель: {op: list|add|del|mem_add|mem_del, addr, name, member}
web_shared() {
  local op a out
  op=$(jq -r '.op // "list"' <<<"$1"); a=$(jq -r '.addr // "" | ascii_downcase | gsub("\\s"; "")' <<<"$1")
  case "$op" in
    list) jq -cn --argjson l "$(sh_groups_json)" --argjson d "$(mail_domains | jq -Rsc 'split("\n") | map(select(length > 0))')" '{list: $l, domains: $d}'; return ;;
    add) out=$(sh_add "$a" "$(jq -r '.name // "" | gsub("[\\t\\r\\n]"; " ")' <<<"$1")") || { werr "$out"; return; }
         jq -cn --arg a "$a" '{ok: true, message: ("Общий ящик " + $a + " создан — добавьте участников")}' ;;
    del) [[ "$(jq -r '.typed // "" | ascii_downcase | gsub("\\s"; "")' <<<"$1")" == "$a" ]] || { werr "Для подтверждения впишите адрес $a"; return; }
         out=$(sh_del "$a") || { werr "$out"; return; }
         jq -cn '{ok: true, message: "Общий ящик удалён"}' ;;
    mem_add|mem_del)
      out=$(sh_member "$a" "$(jq -r '.member // ""' <<<"$1")" "${op#mem_}") || { werr "$out"; return; }
      jq -cn --arg o "$op" '{ok: true, message: (if $o == "mem_add" then "Участник добавлен" else "Участник убран" end)}' ;;
    *) werr "Неизвестное действие" ;;
  esac
}

# ---------- Свои ящики под одним входом: владелец (основной ящик) ↔ привязанный ящик
# Привязка — только с паролем привязываемого ящика. Файл: ВЛАДЕЛЕЦ<TAB>ЯЩИК<TAB>КОГДА
BOX_LINKS="$BASE_DIR/box-links"
# Основной из своих ящиков: он открывается по умолчанию на новом устройстве. Файл: владелец<TAB>ящик
BOX_MAIN="$BASE_DIR/box-main"
bm_get() { # ВЛАДЕЛЕЦ → основной привязанный ящик (пусто — ящик входа)
  local m
  m=$(tsv_get "$BOX_MAIN" 1 "${1,,}" 2>/dev/null) || return 0
  m=$(tsv_col 2 "$m")
  [[ -n "$m" ]] && bl_is "$1" "$m" && echo "$m"
  return 0
}
bm_set() { # ВЛАДЕЛЕЦ [ЯЩИК] — без ящика: основной снова ящик входа
  touch "$BOX_MAIN"; chmod 600 "$BOX_MAIN"
  awk -F'\t' -v o="${1,,}" '$1 != o' "$BOX_MAIN" >"$BOX_MAIN.tmp"
  [[ -z "${2:-}" ]] || printf '%s\t%s\n' "${1,,}" "${2,,}" >>"$BOX_MAIN.tmp"
  mv -f "$BOX_MAIN.tmp" "$BOX_MAIN"; chmod 600 "$BOX_MAIN"
}
bl_list() { # ВЛАДЕЛЕЦ → привязанные ящики, которые ещё существуют
  local x
  [[ -r "$BOX_LINKS" ]] || return 0
  while read -r x; do [[ -n "$x" && -n "$(mb_resolve "$x")" ]] && echo "$x"; done < <(awk -F'\t' -v o="${1,,}" '$1 == o {print $2}' "$BOX_LINKS")
}
bl_is() { [[ -n "${2:-}" && -r "$BOX_LINKS" ]] && awk -F'\t' -v o="${1,,}" -v b="${2,,}" '$1 == o && $2 == b {f = 1} END {exit !f}' "$BOX_LINKS"; }
bl_set() { # ВЛАДЕЛЕЦ ЯЩИК add|del
  local o="${1,,}" b="${2,,}"
  touch "$BOX_LINKS"; chmod 600 "$BOX_LINKS"
  awk -F'\t' -v o="$o" -v b="$b" '!($1 == o && $2 == b)' "$BOX_LINKS" >"$BOX_LINKS.tmp" && mv -f "$BOX_LINKS.tmp" "$BOX_LINKS"
  [[ "$3" != add ]] || printf '%s\t%s\t%s\n' "$o" "$b" "$(date +%s)" >>"$BOX_LINKS"
  chmod 600 "$BOX_LINKS"
}
bl_forget() { # ЯЩИК удалён — убрать все его привязки
  [[ -r "$BOX_LINKS" ]] || return 0
  awk -F'\t' -v b="${1,,}" '$1 != b && $2 != b' "$BOX_LINKS" >"$BOX_LINKS.tmp" && mv -f "$BOX_LINKS.tmp" "$BOX_LINKS"; chmod 600 "$BOX_LINKS" 2>/dev/null || true
  [[ ! -r "$BOX_MAIN" ]] || { awk -F'\t' -v b="${1,,}" '$1 != b && $2 != b' "$BOX_MAIN" >"$BOX_MAIN.tmp" && mv -f "$BOX_MAIN.tmp" "$BOX_MAIN"; chmod 600 "$BOX_MAIN" 2>/dev/null || true; }
}
bl_json() { # ВЛАДЕЛЕЦ → [{a, name, own: true}]
  local x
  while read -r x; do [[ -n "$x" ]] && jq -cn --arg a "$x" --arg n "$(prof_dn "$x" 2>/dev/null || true)" '{a: $a, name: $n, own: true}'; done < <(bl_list "$1") | jq -sc '.'
}
bl_suggest() { # ВЛАДЕЛЕЦ [admin] → [до 3 адресов]: ящики с тем же именем владельца, ещё ни к кому не привязанные;
  # администратору — ещё и с тем же именем до «@» на других доменах (admin@ на .pro → admin@ на .ru)
  local o="${1,,}" dn adm=false x
  dn=$(prof_dn "$o" 2>/dev/null); dn="${dn,,}"; dn="${dn#"${dn%%[![:space:]]*}"}"; dn="${dn%"${dn##*[![:space:]]}"}"
  [[ "${2:-}" != admin ]] || adm=true
  (( ${#dn} >= 3 )) || dn=""
  [[ -n "$dn" || "$adm" == true ]] || { echo '[]'; return; }
  while read -r x; do [[ -n "$x" && -z "$(sh_gid "$x")" ]] && echo "$x"; done < <(
    st_acc_list 'emailAddress,description,@type' \
      | jq -r -s --arg o "$o" --arg n "$dn" --arg l "${o%%@*}" --argjson adm "$adm" --arg sa "${STALWART_ADMIN_USER,,}" \
        --argjson have "$({ awk -F'\t' '{print $2}' "$BOX_LINKS" 2>/dev/null || true; } | jq -R . | jq -sc .)" '
        [.[] | select(."@type" == "User") | {a: (.emailAddress // "" | ascii_downcase), d: (.description // "" | ascii_downcase | gsub("^\\s+|\\s+$"; ""))}
         | select(($n != "" and .d == $n) or ($adm and (.a | split("@")[0]) == $l)) | .a
         | select(. != $o and . != "" and . != $sa and (. as $x | $have | index($x) | not))] | unique | .[0:3][]' 2>/dev/null) | jq -R . | jq -sc '.'
}
# Подсказки «у вас есть ещё ящик» — опрос всех учётных записей Stalwart (около секунды): помним 10 минут
BL_SUGC="$BASE_DIR/cache/bl-sug"
bl_suggest_c() { # ВЛАДЕЛЕЦ [admin]
  local f r
  f="$BL_SUGC/$(printf '%s %s' "${1,,}" "${2:-}" | sha1sum | cut -c1-16)"
  if [[ -s "$f" && -n "$(find "$f" -mmin -10 2>/dev/null)" ]]; then cat "$f"; return; fi
  r=$(bl_suggest "$@"); mkdir -p "$BL_SUGC"; printf '%s' "$r" >"$f"; printf '%s' "$r"
}
bl_sug_drop() { rm -rf "$BL_SUGC" 2>/dev/null || true; }
# Числа для ленты ящиков: непрочитанные во «Входящих», занято, лимит. АДРЕС → {un, used, q}
box_lite() {
  local id acc="" r inb=""
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { echo '{}'; return; }
  r=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["role", "unreadEmails"]}, "0"], ["x:Account/get", {ids: [$i]}, "1"]]')" 2>/dev/null) || r='{}'
  { IFS= read -r acc; IFS= read -r inb; } < <(jq -r '(.methodResponses // []) as $m | (($m[1][1].list // [])[0] | if type == "object" and has("name") then tojson else "" end),
    ([$m[0][1].list[]? | select(.role == "inbox")][0] // {} | tojson)' <<<"$r" 2>/dev/null) || true
  [[ -n "$acc" ]] || acc=$(st_acc_get "$id") || acc=""
  [[ -n "$acc" ]] || acc='{}'
  [[ -n "$inb" ]] || inb='{}'
  # Последние письма «Входящих» — для карточки «Другие ящики» на «Моём ящике»
  r='{}'
  [[ "$inb" == "{}" ]] || r=$(jm "$(jq -cn --arg i "$id" --argjson b "$inb" '[["Email/query", {accountId: $i, filter: {inMailbox: $b.id}, sort: [{property: "receivedAt", isAscending: false}], limit: 3}, "q"],
      ["Email/get", {accountId: $i, "#ids": {resultOf: "q", name: "Email/query", path: "/ids"}, properties: ["receivedAt", "from", "subject", "keywords"]}, "g"]]')" 2>/dev/null) || r='{}'
  jq -cn --argjson acc "$acc" --argjson b "$inb" --argjson r "${r:-{\}}" '{un: ($b.unreadEmails // 0), used: ($acc.usedDiskQuota // 0), q: ($acc.quotas.maxDiskQuota // 0),
    lms: ([($r.methodResponses // [])[1][1].list[]? | {id: .id, ts: (.receivedAt // ""), subj: (.subject // ""), seen: ((.keywords // {})["$seen"] // false),
      fe: ((.from // [])[0].email // "" | ascii_downcase), from: ((.from // [])[0] // {} | if (.name // "") != "" then .name else (.email // "") end)}] | sort_by(.ts) | reverse)}
    | .lm = (.lms[0] // null)' 2>/dev/null || echo '{}'
}
# Лента ящиков одним запросом (только чтение, идёт параллельно с другими): привязанные, основной,
# подсказки и числа по каждому ящику (считаются одновременно)
web_myboxes() { # ВЛАДЕЛЕЦ РОЛЬ
  local o="${1,,}" x t d cnt='{}'
  # Числа и имена всех ящиков — одним запросом к читателю; не вышло — по-старому, каждый отдельно
  local rb="" id bls; bls=$(bl_list "$o")
  for x in "$o" $bls; do id=$(mb_resolve "$x"); [[ -z "$id" ]] || rb+="${rb:+,}{\"a\":\"$x\",\"id\":\"$id\"}"; done
  if [[ -n "$rb" ]] && rb=$(rd_call <<<"{\"op\":\"lite\",\"boxes\":[$rb]}"); then
    t=$(bl_suggest_c "$o" "${2:-}")
    jq -cn --argjson r "$rb" --arg l "$bls" --argjson s "${t:-[]}" --argjson adm "$([[ "${2:-}" == admin ]] && echo true || echo false)" --arg m "$(bm_get "$o")" \
      '{list: [$l | split("\n")[] | select(length > 0) | {a: ., name: ($r.names[.] // ""), own: true}], sug: $s, adm: $adm, main: $m, cnt: $r.cnt}'
    return
  fi
  d=$(mktemp -d)
  for x in "$o" $(bl_list "$o"); do
    [[ -n "$x" ]] || continue
    ( box_lite "$x" >"$d/$(printf '%s' "$x" | sha1sum | cut -c1-12)" ) &
  done
  t=$(bl_suggest_c "$o" "${2:-}")
  wait
  for x in "$o" $(bl_list "$o"); do
    [[ -n "$x" ]] || continue
    cnt=$(jq -c --arg a "$x" --slurpfile v "$d/$(printf '%s' "$x" | sha1sum | cut -c1-12)" '. + {($a): ($v[0] // {})}' <<<"$cnt" 2>/dev/null || echo "$cnt")
  done
  rm -rf "$d"
  jq -cn --argjson l "$(bl_json "$o")" --argjson s "${t:-[]}" --argjson adm "$([[ "${2:-}" == admin ]] && echo true || echo false)" --arg m "$(bm_get "$o")" --argjson c "$cnt" \
    '{list: $l, sug: $s, adm: $adm, main: $m, cnt: $c}'
}
# Панель: {op: list|add|del, addr, pass}; КТО — uid или b:ящик (для счёта неверных паролей)
web_links() { # ВЛАДЕЛЕЦ ARGS КТО [РОЛЬ]
  local o="${1,,}" op a p n
  op=$(jq -r '.op // "list"' <<<"$2"); a=$(jq -r '.addr // "" | tostring | ascii_downcase | gsub("\\s"; "")' <<<"$2")
  case "$op" in
    list) jq -cn --argjson l "$(bl_json "$o")" --argjson s "$(bl_suggest_c "$o" "${4:-}")" --argjson adm "$([[ "${4:-}" == admin ]] && echo true || echo false)" --arg m "$(bm_get "$o")" '{list: $l, sug: $s, adm: $adm, main: $m}' ;;
    main)
      # Основной ящик: открывается по умолчанию; «» или свой ящик входа — основной снова он
      if [[ -z "$a" || "$a" == "$o" ]]; then bm_set "$o"; jq -cn --arg a "$o" '{ok: true, main: "", message: "Основной ящик — \($a)"}'; return; fi
      bl_is "$o" "$a" || { werr "Ящик не привязан"; return; }
      bm_set "$o" "$a"
      jq -cn --arg a "$a" '{ok: true, main: $a, message: "Основной ящик — \($a): он будет открываться первым"}' ;;
    add)
      valid_email "$a" || { werr "Это не похоже на адрес ящика"; return; }
      [[ "$a" != "$o" ]] || { werr "Это ваш основной ящик"; return; }
      ! bl_is "$o" "$a" || { werr "Ящик $a уже привязан"; return; }
      n=$(bl_list "$o" | wc -l); (( n < 5 )) || { werr "Привязать можно не больше 5 ящиков"; return; }
      (( $(link_fails "$3") < 5 && $(link_fails) < 30 )) || { werr "Слишком много неверных паролей — попробуйте через час"; return; }
      ! grep -qxF -- "$a" < <(mb_alias_addrs "$(mb_resolve "$o")") \
        || { werr "$a — второй адрес (псевдоним) вашего же ящика: письма на него уже приходят сюда, а ответить с него можно, выбрав его в «От кого»"; return; }
      [[ -n "$(mb_resolve "$a")" && -z "$(sh_gid "$a")" ]] || { link_fail_add "$3" "$a"; werr "Неверный адрес или пароль"; return; }
      p=$(jq -r '.pass // "" | tostring' <<<"$2")
      mb_pass_ok "$a" "$p" || { link_fail_add "$3" "$a"; werr "Неверный адрес или пароль"; return; }
      bl_set "$o" "$a" add; bl_sug_drop
      jq -cn --arg a "$a" --argjson l "$(bl_json "$o")" '{ok: true, message: "Ящик \($a) привязан — переключайтесь в «Почте»", list: $l}' ;;
    del)
      bl_is "$o" "$a" || { werr "Ящик не привязан"; return; }
      bl_set "$o" "$a" del; bl_sug_drop
      jq -cn --argjson l "$(bl_json "$o")" '{ok: true, message: "Ящик отвязан", list: $l}' ;;
    *) werr "Неизвестное действие" ;;
  esac
}
