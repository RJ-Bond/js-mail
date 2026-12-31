# ============================================================================
# Почтовые ящики
# ============================================================================
mb_need_stalwart() {
  container_running stalwart-mail && st_has_auth || die "Stalwart недоступен — сначала js-mail install."
}

# Полный адрес: «ivan» → ivan@основной_домен
mb_addr() {
  local a="${1,,}"
  [[ "$a" == *@* ]] || a="$a@$MAIL_DOMAIN"
  printf '%s' "$a"
}

# Адрес → id учётной записи в Stalwart (пусто, если нет)
# Поиск — по списку учётных записей. Обработчик сайта (MB_RES_CACHE=1) запоминает
# найденные ящики: внутри запроса — в памяти, между запросами — на минуту в файле. Удаление и
# переименование ящика файл сбрасывают; ненайденное не запоминается.
MB_RES_FILE="$BASE_DIR/mb-resolve.cache"
declare -gA MB_RES_MEMO=()
mb_resolve() {
  local addr="$1" id
  [[ "$addr" == ?*@?* ]] || return 0
  if [[ "${MB_RES_CACHE:-0}" == "1" ]]; then
    if [[ -n "${MB_RES_MEMO[$addr]:-}" ]]; then printf '%s\n' "${MB_RES_MEMO[$addr]}"; return 0; fi
    id=$(awk -v a="$addr" -v t=$(( $(date +%s) - 60 )) '$1 == a && $3 >= t { i = $2 } END { print i }' "$MB_RES_FILE" 2>/dev/null)
    if [[ -n "$id" ]]; then MB_RES_MEMO[$addr]="$id"; printf '%s\n' "$id"; return 0; fi
  fi
  id=$(st_acc_list id,emailAddress \
    | jq -r --arg a "$addr" 'select((.emailAddress // "" | ascii_downcase) == $a) | .id' 2>/dev/null | head -n 1)
  if [[ -n "$id" && "${MB_RES_CACHE:-0}" == "1" && "$id" =~ ^[A-Za-z0-9]+$ ]]; then
    MB_RES_MEMO[$addr]="$id"
    (( $(stat -c %s "$MB_RES_FILE" 2>/dev/null || echo 0) < 65536 )) || : >"$MB_RES_FILE"
    printf '%s %s %s\n' "$addr" "$id" "$(date +%s)" >>"$MB_RES_FILE" 2>/dev/null || true
  fi
  [[ -z "$id" ]] || printf '%s\n' "$id"
}
# mb_alias_owner АДРЕС → ящик, у которого этот адрес — псевдоним (пусто — ни у кого)
mb_alias_owner() {
  local an="${1%@*}" did
  did=$(st_domain_id "${1#*@}"); [[ -n "$did" ]] || return 0
  st_acc_list emailAddress,aliases \
    | jq -r --arg n "${an,,}" --arg d "$did" 'select(any(.aliases // {} | .[]; (.name | ascii_downcase) == $n and .domainId == $d)) | .emailAddress' 2>/dev/null | head -n 1 || true
}
mb_resolve_forget() { rm -f "$MB_RES_FILE"; MB_RES_MEMO=(); }

mb_find() {
  local id
  id=$(mb_resolve "$1")
  [[ -n "$id" ]] || die "Ящика $1 нет (список: js-mail mailbox list)."
  printf '%s' "$id"
}

# mb_ask_password ПЕРЕМЕННАЯ — дважды, или сгенерировать (MB_GENERATED=1); без терминала — из MB_PASSWORD
MB_GENERATED=0
mb_ask_password() {
  local __v="$1" p1 p2
  MB_GENERATED=0
  if [[ -n "${MB_PASSWORD:-}" ]]; then printf -v "$__v" '%s' "$MB_PASSWORD"; return 0; fi
  has_tty || die "Нет терминала: передайте пароль в переменной MB_PASSWORD."
  while true; do
    read -r -s -p "Пароль ящика, от 8 символов (Enter — сгенерировать): " p1 </dev/tty || die "Ввод прерван."
    printf '\n' >/dev/tty
    if [[ -z "$p1" ]]; then
      printf -v "$__v" '%s' "$(gen_password)"
      MB_GENERATED=1
      return 0
    fi
    if (( ${#p1} < 8 )); then warn "Пароль короче 8 символов."; continue; fi
    if pass_pwned "$p1" >/dev/null; then warn "Этот пароль есть в базах утечек — придумайте другой."; continue; fi
    read -r -s -p "Повторите пароль: " p2 </dev/tty || die "Ввод прерван."
    printf '\n' >/dev/tty
    if [[ "$p1" != "$p2" ]]; then warn "Пароли не совпадают, попробуйте ещё раз."; continue; fi
    printf -v "$__v" '%s' "$p1"
    return 0
  done
}

mb_client_hint() {
  note "Почтовые программы: IMAP $MAIL_HOSTNAME:993 SSL/TLS · SMTP $MAIL_HOSTNAME:465 SSL/TLS · логин $1"
  note "Отдельный пароль для телефона или Outlook: js-mail mailbox apppass $1 add"
  if nc_ready; then
    if wm_rc; then note "Веб-почта: https://$NC_DOMAIN — вход под $1 с тем же паролем."
    else note "Веб-почта: https://$NC_DOMAIN — вход под $1 с тем же паролем, приложение «Почта»."; fi
  fi
}

# meter ЗАНЯТО ВСЕГО [ширина] — шкала ▓▓▓░░░ с цветом по заполнению
meter() {
  local used="$1" total="$2" w="${3:-10}" f pct col i on="" off=""
  (( total > 0 )) || return 0
  pct=$(( used * 100 / total ))
  f=$(( (used * w + total - 1) / total )); (( f <= w )) || f=$w
  col="$C_G"; (( pct >= 80 )) && col="$C_Y"; (( pct >= 95 )) && col="$C_R"
  for (( i = 0; i < w; i++ )); do if (( i < f )); then on+="▓"; else off+="░"; fi; done
  printf '%s%s%s%s%s' "$col" "$on" "${C_D:-}" "$off" "$C_0"
}

mb_list() {
  local doms acc a id desc used q al info fw vac junk
  local -a extra=()
  mb_need_stalwart
  hdr "📮 ПОЧТОВЫЕ ЯЩИКИ"
  doms=$(st_domains | jq -R 'split("\t") | {(.[0]): .[1]}' | jq -sc 'add // {}')
  acc=$(st_cli query account --fields id,emailAddress,description,usedDiskQuota,quotas,aliases --json 2>/dev/null) \
    || die "Stalwart не вернул список ящиков."
  if [[ -z "$acc" ]]; then note "Ящиков пока нет: js-mail mailbox add"; return 0; fi
  spin_start "читаю ящики…"
  local out=""
  while IFS=$'\x1f' read -r a id desc used q al; do
    [[ -n "$a" ]] || continue
    # Пересылка, автоответ и число писем в «Спаме» — одним JMAP-запросом
    info=$(jm "$(jq -cn --arg i "$id" --arg n "$FWD_RULE" '[
        ["x:MailRule/get", {accountId: $i}, "0"],
        ["VacationResponse/get", {accountId: $i}, "1"],
        ["Mailbox/query", {accountId: $i, filter: {role: "junk"}}, "2"],
        ["Mailbox/get", {accountId: $i, "#ids": {resultOf: "2", name: "Mailbox/query", path: "/ids"}, properties: ["totalEmails"]}, "3"]]')" 2>/dev/null || true)
    fw=""; vac=""; junk=0
    if [[ -n "$info" ]]; then
      fw=$(jq -r --arg n "$FWD_RULE" '[.methodResponses[0][1].list[]? | select(.name == $n) | .actions.redirect.addresses | keys[]] | join(", ")' <<<"$info" 2>/dev/null || true)
      vac=$(jq -r '.methodResponses[1][1].list[0] // {} | select(.isEnabled == true) | if .toDate then "до " + (.toDate | .[8:10] + "." + .[5:7]) else "включён" end' <<<"$info" 2>/dev/null || true)
      junk=$(jq -r '.methodResponses[3][1].list[0].totalEmails // 0' <<<"$info" 2>/dev/null || echo 0)
    fi
    out+=$(printf '   %s📮 %s%s%s%s\n' "" "$C_V" "$a" "$C_0" "${desc:+  ${C_D}— $desc${C_0}}")$'\n'
    if (( q > 0 )); then
      out+=$(printf '      %s %s из %s %s(%d%%)%s' "$(meter "$used" "$q")" "$(human_bytes "$used")" "$(human_bytes "$q")" "$C_D" "$(( used * 100 / q ))" "$C_0")$'\n'
    else
      out+=$(printf '      %sзанято %s · без квоты%s' "$C_D" "$(human_bytes "$used")" "$C_0")$'\n'
    fi
    extra=()
    [[ -z "$al" ]] || extra+=("🏷️  ${al}")
    [[ -z "$fw" ]] || extra+=("${C_C}↪️  → $fw${C_0}")
    [[ -z "$vac" ]] || extra+=("${C_Y}🏖️  автоответ $vac${C_0}")
    (( junk == 0 )) || extra+=("🗑️  в «Спаме»: $junk")
    if [[ ${#extra[@]} -gt 0 ]]; then
      local e line="      "
      for e in "${extra[@]}"; do line+="$e   "; done
      out+="${line%   }"$'\n'
    fi
  done < <(jq -r --argjson d "$doms" '[(.emailAddress // "?"), .id, (.description // ""), (.usedDiskQuota // 0),
      (.quotas.maxDiskQuota // 0), ([.aliases // {} | .[] | .name + "@" + ($d[.domainId] // "?")] | join(" "))] | map(tostring) | join("\u001f")' <<<"$acc" | sort)
  spin_stop
  printf '%s' "$out"
  note "Команды: js-mail mailbox add | passwd | alias | quota | forward | vacation | del <адрес>  (или пункт 1 меню)"
  note "Журнал писем: js-mail maillog <адрес> · спам: js-mail spam"
}

mb_add() {
  local addr="${1:-}" name="${2:-}" l d did pass q out
  if [[ -z "$addr" ]]; then
    has_tty || die "Укажите адрес: js-mail mailbox add ivan@$MAIL_DOMAIN"
    ask addr "Адрес нового ящика (например, ivan@$MAIL_DOMAIN)"
  fi
  addr=$(mb_addr "$addr")
  l="${addr%@*}"; d="${addr#*@}"
  [[ "$l" =~ ^[a-z0-9]([a-z0-9._-]*[a-z0-9])?$ ]] \
    || die "Недопустимое имя ящика «$l»: латиница, цифры, точка, дефис и подчёркивание."
  is_mail_domain "$d" || die "Домен $d не подключён (js-mail domain add $d)."
  mb_need_stalwart
  [[ -z "$(mb_resolve "$addr")" ]] || die "Ящик $addr уже есть."
  # Адрес занят псевдонимом другого ящика: MB_UNALIAS=1 — снять псевдоним и завести отдельный ящик
  local aown; aown=$(mb_alias_owner "$addr")
  if [[ -n "$aown" ]]; then
    [[ "${MB_UNALIAS:-0}" == "1" ]] || die "$addr — псевдоним ящика $aown: письма на этот адрес приходят туда. Чтобы завести отдельный ящик, сначала снимите псевдоним в карточке ящика $aown → «Псевдонимы»"
    ( ASSUME_YES=1 mb_alias "$aown" del "$addr" </dev/null ) >/dev/null 2>&1 || die "Не удалось снять псевдоним $addr с ящика $aown."
    log "Псевдоним $addr снят с ящика $aown."
  fi
  did=$(st_domain_id "$d")
  [[ -n "$did" ]] || die "Домена $d нет в Stalwart."
  if [[ -z "$name" ]] && has_tty; then ask name "Имя владельца (например, Иван Петров; можно пусто)" ""; fi
  mb_ask_password pass
  q="${MB_QUOTA_GB:-}"
  if [[ -z "$q" ]] && has_tty; then ask q "Квота, ГБ (Enter — без ограничения)" ""; fi
  [[ -z "$q" || "$q" =~ ^[0-9]+$ ]] || die "Квота — целое число гигабайт."
  # Размер по умолчанию и лимит домена (mail/domquota.sh)
  if [[ -z "$q" ]] && ! has_tty; then local dq; dq=$(domq_line "$d" | cut -f2); [[ "$dq" =~ ^[0-9]+$ ]] && q="$dq"; fi
  local dqm; dqm=$(domq_check "$d" "${q:-0}") || die "$dqm"
  local -a args=(create account --field '@type=User' --field name="$l" --field domainId="$did"
    --field "credentials=$(jq -cn --arg p "$pass" '{"0": {"@type": "Password", secret: $p}}')")
  [[ -n "$name" ]] && args+=(--field "description=$name")
  if [[ -n "$q" && "$q" != "0" ]]; then args+=(--field "quotas={\"maxDiskQuota\":$(( q * 1073741824 ))}"); fi
  out=$(st_cli "${args[@]}" 2>&1) || die "Stalwart не создал ящик: $(tail -n 3 <<<"$out" | tr '\n' ' ')"
  ok "Ящик $addr создан."
  pass_ts_set "$addr"
  postmaster_ensure >/dev/null 2>&1 || true
  if [[ $MB_GENERATED -eq 1 ]]; then kv "🔐" "Пароль" "$pass"; fi
  [[ "${MB_NC:-1}" == "0" ]] || nc_user_add "$addr" "$name" "$pass"
  mb_client_hint "$addr"
}

mb_passwd() {
  local addr="${1:-}" id k pass out
  if [[ -z "$addr" ]]; then has_tty || die "Укажите адрес: js-mail mailbox passwd ivan@$MAIL_DOMAIN"; ask addr "Адрес ящика"; fi
  addr=$(mb_addr "$addr")
  mb_need_stalwart
  id=$(mb_find "$addr")
  k=$(st_cli get account "$id" --json 2>/dev/null \
    | jq -r '.credentials // {} | to_entries[] | select(.value["@type"] == "Password") | .key' 2>/dev/null | head -n 1 || true)
  [[ -n "$k" ]] || die "У $addr нет входа по паролю — задайте его в админке Stalwart."
  mb_ask_password pass
  out=$(st_cli update account "$id" --field "credentials/$k/secret=$pass" 2>&1) \
    || die "Stalwart не сменил пароль: $(tail -n 3 <<<"$out" | tr '\n' ' ')"
  ok "Пароль $addr изменён."
  pass_ts_set "$addr"
  pass_must_set "$addr" 0 2>/dev/null || true
  if [[ $MB_GENERATED -eq 1 ]]; then kv "🔐" "Пароль" "$pass"; fi
  if [[ "$addr" == "${STALWART_ADMIN_USER,,}" ]]; then
    STALWART_INIT_PASS="$pass"
    save_cluster
    note "Это администратор Stalwart: новый пароль показан и в js-mail info."
  fi
  nc_user_passwd "$addr" "$pass"
  note "Обновите пароль в почтовых программах (телефон, Thunderbird, Outlook)."
}

mb_del() {
  local addr="${1:-}" id
  if [[ -z "$addr" ]]; then has_tty || die "Укажите адрес: js-mail mailbox del ivan@$MAIL_DOMAIN"; ask addr "Какой ящик удалить"; fi
  addr=$(mb_addr "$addr")
  [[ "$addr" != "${STALWART_ADMIN_USER,,}" ]] \
    || die "$addr — администратор Stalwart, через него работает автоматизация js-mail. Его удалять нельзя."
  mb_need_stalwart
  id=$(mb_find "$addr")
  if [[ "${ASSUME_YES:-0}" != "1" ]]; then
    danger "УДАЛЕНИЕ ЯЩИКА $addr" "Безвозвратно удалятся все письма, папки, календари и контакты" \
      "ящика и его псевдонимы. Восстановить можно только из бэкапа целиком."
    confirm "Удалить ящик $addr?" || { log "Отменено."; return 0; }
  fi
  mb_resolve_forget
  st_cli delete account --ids "$id" >/dev/null 2>&1 || die "Stalwart не удалил ящик."
  ok "Ящик $addr удалён."
  tsv_del "$MU_FILE" 3 "$addr"
  bl_forget "$addr" 2>/dev/null || true
  push_box_drop "$addr" 2>/dev/null || true
  big_drop "$addr" 2>/dev/null || true
  prof_del "$addr"
  nc_user_del "$addr"
}

# mb_alias АДРЕС add|del ПСЕВДОНИМ
mb_alias() {
  local addr="${1:-}" act="${2:-}" al="${3:-}" id ad did an cur new
  if [[ -z "$addr" ]]; then has_tty || die "Использование: js-mail mailbox alias <ящик> add|del <псевдоним>"; ask addr "Адрес ящика"; fi
  addr=$(mb_addr "$addr")
  mb_need_stalwart
  id=$(mb_find "$addr")
  if [[ -z "$act" ]]; then has_tty || die "Укажите add или del."; ask act "add — добавить псевдоним, del — удалить" "add"; fi
  [[ "$act" == "add" || "$act" == "del" ]] || die "Действие — add или del."
  if [[ -z "$al" ]]; then has_tty || die "Укажите псевдоним."; ask al "Псевдоним (например, info@${addr#*@})"; fi
  al="${al,,}"
  [[ "$al" == *@* ]] || al="$al@${addr#*@}"
  an="${al%@*}"; ad="${al#*@}"
  [[ "$an" =~ ^[a-z0-9]([a-z0-9._-]*[a-z0-9])?$ ]] || die "Недопустимый псевдоним: $al"
  is_mail_domain "$ad" || die "Домен $ad не подключён (js-mail domain add $ad)."
  did=$(st_domain_id "$ad")
  [[ -n "$did" ]] || die "Домена $ad нет в Stalwart."
  cur=$(st_cli get account "$id" --json 2>/dev/null \
    | jq -c '[.aliases // {} | to_entries | sort_by(.key | tonumber? // 0)[] | .value
              | {name, domainId, enable: (.enable // true), description: (.description // null)}]') \
    || die "Stalwart не вернул псевдонимы."
  if [[ "$act" == "add" ]]; then
    if jq -e --arg n "$an" --arg d "$did" 'any(.[]; .name == $n and .domainId == $d)' <<<"$cur" >/dev/null; then
      ok "Псевдоним $al уже есть у $addr."; return 0
    fi
    [[ -z "$(mb_resolve "$al")" ]] || die "$al — это отдельный ящик, псевдонимом он быть не может."
    local owner
    owner=$(mb_alias_owner "$al")
    [[ -z "$owner" ]] || die "$al уже псевдоним ящика $owner (снять: js-mail mailbox alias $owner del $al)."
    new=$(jq -c --arg n "$an" --arg d "$did" '. + [{name: $n, domainId: $d, enable: true, description: null}]' <<<"$cur")
  else
    jq -e --arg n "$an" --arg d "$did" 'any(.[]; .name == $n and .domainId == $d)' <<<"$cur" >/dev/null \
      || die "У $addr нет псевдонима $al."
    new=$(jq -c --arg n "$an" --arg d "$did" 'map(select(.name != $n or .domainId != $d))' <<<"$cur")
  fi
  new=$(jq -c '[to_entries[] | {(.key | tostring): .value}] | add // {}' <<<"$new")
  st_cli update account "$id" --field "aliases=$new" >/dev/null 2>&1 \
    || die "Stalwart не сохранил псевдонимы (возможно, $al уже занят другим ящиком)."
  if [[ "$act" == "add" ]]; then ok "Письма на $al теперь приходят в $addr."; else ok "Псевдоним $al удалён."; fi
}

# mb_quota АДРЕС ГБ (0 — без ограничения)
mb_quota() {
  local addr="${1:-}" gb="${2:-}" id val
  if [[ -z "$addr" ]]; then has_tty || die "Использование: js-mail mailbox quota <ящик> <ГБ>"; ask addr "Адрес ящика"; fi
  addr=$(mb_addr "$addr")
  mb_need_stalwart
  id=$(mb_find "$addr")
  if [[ -z "$gb" ]]; then has_tty || die "Укажите квоту в ГБ (0 — без ограничения)."; ask gb "Квота, ГБ (0 — без ограничения)" "0"; fi
  [[ "$gb" =~ ^[0-9]+$ ]] || die "Квота — целое число гигабайт."
  local dqm; dqm=$(domq_check "${addr#*@}" "$gb" "$addr") || die "$dqm"
  if (( gb == 0 )); then val='{}'; else val="{\"maxDiskQuota\":$(( gb * 1073741824 ))}"; fi
  st_cli update account "$id" --field "quotas=$val" >/dev/null 2>&1 || die "Stalwart не изменил квоту."
  if (( gb == 0 )); then ok "Квота $addr снята."; else ok "Квота $addr: $gb ГБ."; fi
}

# ----------------------------------------------------------------------------
# JMAP: пересылка, автоответ, спам. Администратор (API-ключ) работает с любым ящиком,
# передавая его accountId — это id учётной записи из stalwart-cli.
# ----------------------------------------------------------------------------
JMAP_USING='["urn:ietf:params:jmap:core","urn:ietf:params:jmap:mail","urn:ietf:params:jmap:submission","urn:ietf:params:jmap:vacationresponse","urn:stalwart:jmap"]'

# Прямой адрес Stalwart. `docker exec` на каждый запрос — это 50–60 мс, хотя сам Stalwart отвечает за доли
# миллисекунды; curl с хоста на адрес контейнера в proxy-net — около 7 мс. Адрес помним в файле
# «id контейнера, pid, IP, время» и отдаём, только пока жив именно тот процесс именно того контейнера
# (/proc/PID/cgroup): после пересоздания контейнера адрес мог достаться другому, а в запросе — ключ.
# Прямой путь проверяется настоящим запросом; не вышло (сеть закрыта, ключ не принят) — «-»: через docker exec.
ST_ADDR_FILE="$BASE_DIR/cache/st-addr"
st_addr() { # → ST_IP; код 1 — прямого пути нет
  local cid="" pid="" ip="" ts="" cg="" now="${EPOCHSECONDS:-$(date +%s)}"
  ST_IP=""
  # Только с API-ключом: пароль с адреса хоста не пробуем — за ошибки Stalwart заблокировал бы сам хост
  [[ -n "$STALWART_API_KEY" ]] || return 1
  [[ -r "$ST_ADDR_FILE" ]] && read -r cid pid ip ts _ <"$ST_ADDR_FILE" || true
  if [[ "$cid" =~ ^[0-9a-f]{64}$ && "$pid" =~ ^[0-9]+$ && "$ts" =~ ^[0-9]+$ ]] && (( now - ts < 600 && now >= ts )); then
    { IFS= read -r -d '' cg <"/proc/$pid/cgroup"; } 2>/dev/null || true
    if [[ "$cg" == *"$cid"* ]]; then
      [[ "$ip" != "-" ]] || return 1
      ST_IP="$ip"; return 0
    fi
  fi
  cid="" pid="" ip=""
  read -r cid pid ip < <(docker inspect -f '{{.Id}} {{.State.Pid}} {{with index .NetworkSettings.Networks "proxy-net"}}{{.IPAddress}}{{end}}' stalwart-mail 2>/dev/null) || true
  [[ "$cid" =~ ^[0-9a-f]{64}$ && "$pid" =~ ^[1-9][0-9]*$ ]] || return 1
  if [[ ! "$ip" =~ ^[0-9]+(\.[0-9]+){3}$ ]] || [[ "$(printf 'header = %s\nheader = "Content-Type: application/json"\n' "$(curl_cfg_q "Authorization: Bearer $STALWART_API_KEY")" \
      | curl -q -s -m 3 --connect-timeout 1 --noproxy '*' --connect-to "stalwart-mail:8080:$ip:8080" -o /dev/null -w '%{http_code}' -K - \
        --data-binary '{"using":["urn:ietf:params:jmap:core"],"methodCalls":[["Core/echo",{},"0"]]}' http://stalwart-mail:8080/jmap 2>/dev/null)" != 200 ]]; then ip="-"; fi
  ( umask 077; mkdir -p "${ST_ADDR_FILE%/*}"; printf '%s %s %s %s\n' "$cid" "$pid" "$ip" "$now" >"$ST_ADDR_FILE.$BASHPID" && mv -f "$ST_ADDR_FILE.$BASHPID" "$ST_ADDR_FILE" ) 2>/dev/null || true
  [[ "$ip" != "-" ]] || return 1
  ST_IP="$ip"
}
# curl к Stalwart: настройки (ключ, адрес, данные) — через stdin, флаги — аргументами. Напрямую, а если
# соединиться не удалось (запрос ещё не ушёл) — из контейнера
st_curl() {
  local cfg rc ST_IP
  cfg=$(cat)
  if st_addr; then
    rc=0
    curl -q --connect-timeout 5 --noproxy '*' --connect-to "stalwart-mail:8080:$ST_IP:8080" "$@" -K - <<<"$cfg" 2>/dev/null || rc=$?
    # Сообщение curl спрятано: jm читает и stderr, текст неудачной попытки попал бы в ответ запасного пути.
    # 28 — не дождались: письмо могло уже уйти, второй раз не шлём, но адрес перепроверим
    (( rc != 7 && rc != 28 )) || rm -f "$ST_ADDR_FILE"
    (( rc == 7 )) || { (( rc == 0 )) || printf 'Stalwart не ответил (curl: %s)\n' "$rc" >&2; return "$rc"; }
  fi
  docker exec -i stalwart-mail curl "$@" -K - <<<"$cfg"
}

# st_jmap ЗАПРОС — сырой JMAP-запрос, секреты только через stdin
st_jmap() {
  local auth
  if [[ -n "$STALWART_API_KEY" ]]; then
    auth="header = $(curl_cfg_q "Authorization: Bearer $STALWART_API_KEY")"
  else
    auth="user = $(curl_cfg_q "$STALWART_ADMIN_USER:$STALWART_INIT_PASS")"
  fi
  # По имени, а не 127.0.0.1: с адреса loopback Stalwart ключ не принимает
  printf '%s\nheader = "Content-Type: application/json"\ndata-binary = %s\n' "$auth" "$(curl_cfg_q "$1")" \
    | st_curl -sS -m 60 http://stalwart-mail:8080/jmap
}

# Stalwart принимает не больше 16 вызовов за запрос. Больше — jm делит сам: вызов со ссылкой на
# результат другого (#ids: {resultOf}) остаётся в одной части с ним; ответы — в исходном порядке
JM_MAX=16
jm_split_calls() { # ВЫЗОВЫ → по строке (JSON-массив вызовов) на часть
  jq -c --argjson m "${JM_MAX:-16}" '
    . as $c
    | (reduce range(0; $c | length) as $i ({};
        ($c[$i][2]) as $id
        | ([$c[$i][1] | .. | objects | select(has("resultOf")) | .resultOf | strings | select(. != $id)]) as $refs
        | . as $g | ([$refs[] | $g[.] | select(. != null)] | unique) as $gs
        | if ($gs | length) == 0 then .[$id] = $i
          else ($gs | min) as $t | with_entries(if (.value as $v | $gs | index($v)) != null then .value = $t else . end) | .[$id] = $t end)) as $G
    | [$c[] | {g: $G[.[2]], c: .}] | group_by(.g) | map(map(.c))
    | reduce .[] as $grp ([]; if length > 0 and ((.[-1] | length) + ($grp | length)) <= $m then .[-1] += $grp else . + [$grp] end)
    | .[]' <<<"$1"
}
jm_big() {
  local part out t
  t=$(mktemp) || return 1
  while IFS= read -r part; do
    out=$(jm "$part") || { rm -f "$t"; return 1; }
    jq -c '.methodResponses' <<<"$out" >>"$t"
  done < <(jm_split_calls "$1")
  { jq -c 'map(.[2])' <<<"$1"; cat "$t"; } | jq -sc '.[0] as $ids | {methodResponses: ([.[1:][][]] | sort_by(.[2] as $x | $ids | index($x)))}'
  rm -f "$t"
}
# Учётная запись Stalwart одним вызовом JMAP (около 0,15 с) вместо `st_cli get account` — тот запускает
# контейнер (около 0,6 с, на занятом сервере с подкачкой — секунды). Ответ тот же объект, что у CLI.
# Нет ответа или он другой формы — прежний путь через CLI, так что хуже не станет
st_acc_get() { # ID → JSON учётной записи
  local r a
  [[ -n "${1:-}" ]] || return 1
  r=$(jm "$(jq -cn --arg i "$1" '[["x:Account/get", {ids: [$i]}, "0"]]')" 2>/dev/null) || r=""
  a=$(jq -c '.methodResponses[0][1].list[0] // empty | select(type == "object" and has("name"))' <<<"$r" 2>/dev/null)
  if [[ -n "$a" ]]; then printf '%s\n' "$a"; return 0; fi
  st_cli get account "$1" --json 2>/dev/null
}
# Объекты Stalwart с нужными полями (через запятую): одним JMAP-запросом вместо запуска stalwart-cli
# (0,3–0,6 с). Печатает по объекту на строку, как stalwart-cli. Не получилось или пришли не все — stalwart-cli.
st_list() { # ОБЪЕКТ (Account, Domain, BlockedIp, AllowedIp, QueuedMessage) ПОЛЯ
  local o="$1" f="$2" r l
  r=$(jm "[[\"x:$o/query\", {\"calculateTotal\": true}, \"0\"], [\"x:$o/get\", {\"#ids\": {\"resultOf\": \"0\", \"name\": \"x:$o/query\", \"path\": \"/ids\"}}, \"1\"]]" 2>/dev/null) || r=""
  if [[ -n "$r" ]] && l=$(jq -c --arg f "$f" '($f | split(",")) as $k | .methodResponses as $m | $m[1][1].list as $l
      | if ($l | type) == "array" and ($m[0][1].total // -1) == ($l | length) then $l[] | with_entries(select(.key as $x | $k | index($x))) else error("не все") end' <<<"$r" 2>/dev/null); then
    [[ -z "$l" ]] || printf '%s\n' "$l"
    return 0
  fi
  st_cli query "${o,,}" --fields "$f" --json 2>/dev/null
}
st_acc_list() { st_list Account "$1"; }
# Служебные письма самого сервера — отчёты DMARC и TLS, уведомления о недоставке. Кому отчёт, решает владелец чужого домена,
# адрес бывает любым, поэтому смотрим на пометку Stalwart и отправителя, а имя получателя — только запасной признак.
# Нужны поля flags, returnPath, recipients
JQ_QAUTO='def flag($f): (.flags | if type == "object" then .[$f] == true elif type == "array" then index($f) != null else false end);
  def auto: flag("report") or flag("dsn") or ((.returnPath // "") | test("^noreply-(dmarc|tls)@"; "i")) or ((.recipients // {} | keys) as $k | ($k | length) > 0 and all($k[]; split("@")[0] | test("dmarc|rua"; "i")));'
# Сколько в очереди писем людей (без служебных); не вышло — всего
st_queue_people() {
  local r n
  r=$(st_list QueuedMessage id,flags,returnPath,recipients) || r=""
  n=$(jq -s "$JQ_QAUTO"' map(select(auto | not)) | length' <<<"$r" 2>/dev/null)
  if [[ "$n" =~ ^[0-9]+$ ]]; then printf '%s' "$n"; else st_count QueuedMessage; fi
}
# Сколько объектов (QueuedMessage, BlockedIp…) — JMAP, а если не вышло — stalwart-cli
st_count() { # ОБЪЕКТ
  local r n
  r=$(jm "$(jq -cn --arg o "x:$1/query" '[[$o, {calculateTotal: true}, "0"]]')" 2>/dev/null) || r=""
  n=$(jq -r '.methodResponses[0][1] | select(type == "object" and has("ids")) | (.total // (.ids | length))' <<<"$r" 2>/dev/null)
  if [[ "$n" =~ ^[0-9]+$ ]]; then printf '%s' "$n"; return 0; fi
  st_cli query "${1,,}" --fields id --json 2>/dev/null | grep -c . || true
}
# jm 'ВЫЗОВЫ' — methodCalls в JSON; печатает ответ, при ошибке любого вызова — код 1
# (разбор — двумя вызовами jq, а не пятью: страница делает таких запросов до десятка)
# Имя отправителя по частям в кавычках ("=?utf-8?B?…?=" "=?utf-8?B?…?=" внутри одних кавычек): Stalwart
# раскодирует его, но оставляет пробелы от переноса строк — «профессионал ьного». Длина каждой части
# известна из исходного заголовка: по ней находим эти пробелы и убираем; что-то не сошлось — имя не трогаем
JQ_FROMFIX='def wlen: .captures as $c | ($c[0].string | ascii_downcase | test("^utf-?8")) as $u | $c[2].string as $t
    | if ($c[1].string | ascii_downcase) == "b" then (if $u then ($t | try (@base64d | length) catch -1) else ($t | gsub("="; "") | length * 3 / 4 | floor) end)
      else ($t | (if $u then gsub("=[89ABab][0-9A-Fa-f]"; "") else . end) | gsub("=[0-9A-Fa-f]{2}"; "x") | length) end;
  def fixname($raw): . as $n | [$raw | match("=\\?([^?\\s]+)\\?([BbQq])\\?([^?]*)\\?=(\\s*)"; "g")] as $w
    | if ($w | length) < 2 then $n else
      (reduce range(0; ($w | length) - 1) as $i ({n: $n, p: ($raw | .[0:$w[0].offset] | ltrimstr(" ") | ltrimstr("\"") | length), ok: true};
        ($w[$i] | wlen) as $l | if $l < 0 then .ok = false else .p += $l
        | if $w[$i].captures[3].length > 0 and $w[$i].offset + $w[$i].length == $w[$i + 1].offset
          then (if .n[.p:.p + 1] == " " then .p as $p | .n = .n[0:$p] + .n[$p + 1:] else .ok = false end) else . end end))
      | if .ok then .n else $n end end;
  .methodResponses |= map(if .[0] == "Email/get" then .[1].list |= map(
    (.["header:From:asRaw"] // "") as $r
    | if ($r | test("^\\s*\"\\s*=\\?")) and ((.from // [])[0].name // "") != "" then .from[0].name |= fixname($r) else . end) else . end)'
jm() {
  local out q n x
  # Быстрый путь — без двух запусков jq (каждый по 2–4 мс, а на первый экран таких запросов десяток): вызовов заведомо
  # не больше JM_MAX, имена отправителей чинить не нужно, а ответ — обычный, без отметок об ошибках.
  # Кавычки внутри строк JSON всегда с «\», поэтому эти отметки в тексте писем встретиться не могут
  x="${1:0:4001}"
  if (( ${#x} <= 4000 )) && [[ "$x" == \[* && "$x" != *$'\n'* ]]; then
    # Имя отправителя просим ещё и как в письме (см. JQ_FROMFIX). «from» где-то ещё — обычным путём
    x="${x//\"properties\":[\"from\"/\"properties\":[\"header:From:asRaw\",\"from\"}"
    x="${x//\"properties\":[\"receivedAt\",\"from\"/\"properties\":[\"header:From:asRaw\",\"receivedAt\",\"from\"}"
    q="${x//\"header:From:asRaw\",\"from\"/}"; q="${q//\"header:From:asRaw\",\"receivedAt\",\"from\"/}"
  else q='"from"'; fi
  if [[ "$q" != *'"from"'* ]]; then
    n="${x//\],/}"
    if (( (${#x} - ${#n}) / 2 < ${JM_MAX:-16} )); then
      out=$(st_jmap "{\"using\":$JMAP_USING,\"methodCalls\":$x}" 2>&1) || { printf 'JMAP: %s\n' "$out" >&2; return 1; }
      if [[ "$out" == '{"methodResponses":['*'}' && "$out" != *'["error"'* && "$out" != *'"notCreated":{'* && "$out" != *'"notUpdated":{'* && "$out" != *'"notDestroyed":{'* ]]; then
        jm_from "$out"; return 0
      fi
      jm_answer "$out"; return
    fi
  fi
  q=$(jq -c --argjson u "$JMAP_USING" 'length, {using: $u, methodCalls: map(if .[0] == "Email/get" and ((.[1].properties // []) | index("from")) != null then .[1].properties += ["header:From:asRaw"] else . end)}' <<<"$1") || q=""
  n="${q%%$'\n'*}"
  if [[ "$n" =~ ^[0-9]+$ ]] && (( n > ${JM_MAX:-16} )); then jm_big "$1"; return; fi
  out=$(st_jmap "${q#*$'\n'}" 2>&1) || { printf 'JMAP: %s\n' "$out" >&2; return 1; }
  jm_answer "$out"
}
# Ответ Stalwart: ошибки — в stderr и код 1, иначе сам ответ (имена отправителей — исправленные)
jm_answer() {
  local out="$1" e x
  e=$(jq -r 'if type != "object" or (.methodResponses | type) != "array" then "! " + ((.detail? // .title? // .) | tostring | .[0:300])
    else [.methodResponses[] | select(.[0] == "error") | .[1] | (.type + ": " + (.description // ""))]
      + [.methodResponses[] | .[1] | (.notCreated, .notUpdated, .notDestroyed) // {} | to_entries[]
         | (.value.type + ": " + (.value.description // "") + " " + ((.value.properties // []) | join(",")))]
      | join("; ") end' <<<"$out" 2>/dev/null) || e="! ${out:0:300}"
  [[ -n "$out" ]] || e="! пустой ответ"
  if [[ -n "$e" ]]; then
    # Ответ не похож на Stalwart — следующий запрос определит адрес заново
    [[ "$e" != "! "* ]] || rm -f "$ST_ADDR_FILE"
    printf 'JMAP: %s\n' "${e#! }" >&2; return 1
  fi
  jm_from "$out"
}
# Имена отправителей, записанные с ошибкой, — исправленные; в остальном ответ как есть
jm_from() {
  local out="$1" x
  if [[ "$out" =~ \"header:From:asRaw\":\"[^=\<]*=\? ]]; then x=$(jq -c "$JQ_FROMFIX" <<<"$out" 2>/dev/null) && [[ -z "$x" ]] || out="$x"; fi
  printf '%s' "$out"
}

# Подпись ящика: хранится на сервере в «личностях» (JMAP Identity) всех адресов ящика,
# её подставляют JMAP-клиенты; в Thunderbird и на телефоне её вставляют в настройках программы
mb_signature() { # АДРЕС ТЕКСТ (пустой — убрать)
  local a="$1" t="$2" id r html set
  id=$(mb_resolve "$a"); [[ -n "$id" ]] || die "Ящика $a нет."
  r=$(jm "$(jq -cn --arg i "$id" '[["Identity/get", {accountId: $i}, "0"]]')") || die "Stalwart не ответил."
  html=$(jq -rn --arg t "$t" '$t | @html | gsub("\n"; "<br>")')
  if jq -e '(.methodResponses[0][1].list // []) | length > 0' >/dev/null <<<"$r"; then
    set=$(jq -c --arg t "$t" --arg h "$html" '{update: ([.methodResponses[0][1].list[] | {key: .id, value: {textSignature: $t, htmlSignature: $h}}] | from_entries)}' <<<"$r")
  else
    set=$(jq -cn --arg a "$a" --arg t "$t" --arg h "$html" '{create: {n: {email: $a, name: "", textSignature: $t, htmlSignature: $h}}}')
  fi
  jm "$(jq -cn --arg i "$id" --argjson s "$set" '[["Identity/set", ({accountId: $i} + $s), "0"]]')" >/dev/null || die "Подпись не сохранилась."
  if [[ -n "$t" ]]; then ok "Подпись $a сохранена."; else ok "Подпись $a убрана."; fi
}

# Ответ метода № N (по порядку в запросе)
jr() { jq -c ".methodResponses[$1][1]"; }

mb_ask_addr() {
  local __v="$1" usage="$2" cur="${!1}"
  if [[ -z "$cur" ]]; then
    has_tty || die "Использование: $usage"
    ask cur "Адрес ящика"
  fi
  printf -v "$__v" '%s' "$(mb_addr "$cur")"
}

valid_email() { [[ "$1" =~ ^[^@[:space:],\"\<\>]+@[^@[:space:],\"\<\>]+\.[^@[:space:],\"\<\>]+$ ]]; }

FWD_RULE="js-mail: пересылка"

# mb_forward АДРЕС [куда[,куда2] [copy|move] | off]
mb_forward() {
  local addr="${1:-}" to="${2:-}" mode="${3:-copy}" id rules cur keep a list='{}'
  mb_ask_addr addr "js-mail mailbox forward <ящик> <куда>|off [copy|move]"
  mb_need_stalwart
  id=$(mb_find "$addr")
  rules=$(jm "$(jq -cn --arg a "$id" '[["x:MailRule/get", {accountId: $a}, "0"]]')" | jr 0) \
    || die "Stalwart не вернул правила ящика."
  cur=$(jq -c --arg n "$FWD_RULE" '[.list[] | select(.name == $n)]' <<<"$rules")
  if [[ -z "$to" ]]; then
    if jq -e 'length > 0' >/dev/null <<<"$cur"; then
      kv "↪️ " "Пересылка" "$(jq -r '.[0].actions.redirect.addresses | keys | join(", ")' <<<"$cur")"
      if jq -e '.[0].actions.redirect.keepCopy' >/dev/null <<<"$cur"; then note "Копия остаётся в ящике $addr."
      else note "В ящике $addr письма не остаются."; fi
    else
      kv "↪️ " "Пересылка" "выключена"
    fi
    has_tty || return 0
    ask to "Куда пересылать (адреса через запятую; off — выключить; Enter — не менять)" ""
    [[ -n "$to" ]] || return 0
    if [[ "$to" != "off" ]]; then
      ask keep "Оставлять копию в ящике $addr? (y/n)" "y"
      if [[ "$keep" =~ ^[nNнН] ]]; then mode=move; else mode=copy; fi
    fi
  fi
  case "$mode" in copy) keep=true ;; move) keep=false ;; *) die "Режим — copy (с копией) или move (без копии)." ;; esac
  if [[ "$to" != "off" ]]; then
    to="${to//[[:space:]]/}"
    local -a addrs=()
    IFS=',' read -r -a addrs <<<"${to,,}"
    for a in "${addrs[@]}"; do
      [[ -n "$a" ]] || continue
      valid_email "$a" || die "Некорректный адрес: $a"
      [[ "$a" != "$addr" ]] || die "Пересылка в тот же ящик зациклит почту."
      list=$(jq -c --arg a "$a" '. + {($a): true}' <<<"$list")
    done
    [[ "$list" != "{}" ]] || die "Не указан адрес для пересылки."
  fi
  # Сначала новое правило, затем удаление старого: при ошибке прежняя пересылка остаётся
  if [[ "$list" != "{}" ]]; then
    jm "$(jq -cn --arg acc "$id" --arg n "$FWD_RULE" --argjson l "$list" --argjson k "$keep" \
        '[["x:MailRule/set", {accountId: $acc, create: {f: {name: $n, actions: {redirect: {addresses: $l, keepCopy: $k}}}}}, "0"]]')" >/dev/null \
      || die "Stalwart не сохранил пересылку (не больше 5 адресов; после обновления js-mail выполните js-mail update)."
  fi
  if jq -e 'length > 0' >/dev/null <<<"$cur"; then
    jm "$(jq -cn --arg acc "$id" --argjson old "$cur" '[["x:MailRule/set", {accountId: $acc, destroy: [$old[].id]}, "0"]]')" >/dev/null \
      || die "Stalwart не удалил прежнее правило пересылки."
  fi
  if [[ "$to" == "off" ]]; then
    ok "Пересылка с $addr выключена."
  else
    ok "Письма на $addr пересылаются: $(jq -r 'keys | join(", ")' <<<"$list")$([[ $keep == true ]] && printf ' (копия остаётся в ящике)')"
    note "Выключить: js-mail mailbox forward $addr off"
  fi
}

# mb_vacation АДРЕС on|off|status [текст] [до ГГГГ-ММ-ДД]
mb_vacation() {
  local addr="${1:-}" act="${2:-}" text="${3:-}" till="${4:-}" id v subj="${VACATION_SUBJECT:-}" upd
  mb_ask_addr addr "js-mail mailbox vacation <ящик> on \"текст\" [до ГГГГ-ММ-ДД] | off | status"
  mb_need_stalwart
  id=$(mb_find "$addr")
  v=$(jm "$(jq -cn --arg a "$id" '[["VacationResponse/get", {accountId: $a}, "0"]]')" | jr 0 | jq -c '.list[0] // {}') \
    || die "Stalwart не вернул настройки автоответа."
  if [[ -z "$act" || "$act" == "status" ]]; then
    if jq -e '.isEnabled == true' >/dev/null <<<"$v"; then
      kv "🏖️ " "Автоответ" "включён$(jq -r 'if .toDate then " до " + (.toDate | .[0:10]) else "" end' <<<"$v")"
      note "Тема: $(jq -r '.subject // "(как у письма)"' <<<"$v")"
      jq -r '.textBody // ""' <<<"$v" | sed 's/^/      /'
    else
      kv "🏖️ " "Автоответ" "выключен"
    fi
    [[ -z "$act" ]] && has_tty || return 0
    ask act "on — включить, off — выключить, Enter — не менять" ""
    [[ -n "$act" ]] || return 0
  fi
  case "$act" in
    off)
      jm "$(jq -cn --arg a "$id" '[["VacationResponse/set", {accountId: $a, update: {singleton: {isEnabled: false}}}, "0"]]')" >/dev/null \
        || die "Stalwart не выключил автоответ."
      ok "Автоответ $addr выключен." ;;
    on)
      if [[ -z "$text" ]]; then
        has_tty || die "Укажите текст автоответа."
        ask subj "Тема ответа" "${subj:-Автоответ}"
        ask text "Текст (например: Я в отпуске до 10 января, по срочным вопросам — info@$MAIL_DOMAIN)"
        ask till "Действует до (ГГГГ-ММ-ДД; Enter — пока не выключите)" ""
      fi
      [[ -n "$text" ]] || die "Пустой текст автоответа."
      local to_date=null
      if [[ -n "$till" ]]; then
        [[ "$till" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && to_date=$(date -u -d "$till 23:59:59" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null) \
          || die "Дата — в формате ГГГГ-ММ-ДД."
        (( $(date -d "$till 23:59:59" +%s) > $(date +%s) )) || die "Дата $till уже прошла."
        to_date="\"$to_date\""
      fi
      upd=$(jq -cn --arg s "${subj:-Автоответ}" --arg t "$text" --argjson d "$to_date" \
        '{isEnabled: true, fromDate: null, toDate: $d, subject: $s, textBody: $t}')
      jm "$(jq -cn --arg a "$id" --argjson u "$upd" '[["VacationResponse/set", {accountId: $a, update: {singleton: $u}}, "0"]]')" >/dev/null \
        || die "Stalwart не включил автоответ."
      ok "Автоответ $addr включён${till:+ до $till}. Одному отправителю он уходит не чаще раза в неделю."
      note "Выключить: js-mail mailbox vacation $addr off" ;;
    *) die "Действие — on, off или status." ;;
  esac
}

# ----------------------------------------------------------------------------
# Спам: что попало в «Спам», доверенные отправители
# ----------------------------------------------------------------------------
# id папки по роли (junk, inbox)
jm_role_box() {
  jm "$(jq -cn --arg a "$1" --arg r "$2" '[["Mailbox/query", {accountId: $a, filter: {role: $r}}, "0"]]')" \
    | jr 0 | jq -r '.ids[0] // empty'
}

# «адрес<TAB>id» всех ящиков или одного
spam_accounts() {
  local who="$1"
  if [[ -n "$who" && "$who" != "all" ]]; then
    who=$(mb_addr "$who")
    printf '%s\t%s\n' "$who" "$(mb_find "$who")"
  else
    st_cli query account --fields id,emailAddress --json 2>/dev/null \
      | jq -r 'select(.emailAddress != null) | [.emailAddress, .id] | @tsv' | sort
  fi
}

spam_list() {
  local who="${1:-}" hours="${2:-24}" addr id junk since out n total=0
  [[ "$hours" =~ ^[0-9]+$ && "$hours" -gt 0 ]] || die "Период — число часов."
  mb_need_stalwart
  since=$(date -u -d "-$hours hours" +%Y-%m-%dT%H:%M:%SZ)
  hdr "🗑️  СПАМ ЗА $hours Ч"
  while IFS=$'\t' read -r addr id; do
    [[ -n "$id" ]] || continue
    junk=$(jm_role_box "$id" junk) || continue
    [[ -n "$junk" ]] || continue
    out=$(jm "$(jq -cn --arg a "$id" --arg j "$junk" --arg s "$since" '[
        ["Email/query", {accountId: $a, filter: {inMailbox: $j, after: $s}, sort: [{property: "receivedAt", isAscending: false}], limit: 50}, "0"],
        ["Email/get", {accountId: $a, "#ids": {resultOf: "0", name: "Email/query", path: "/ids"}, properties: ["from", "subject", "receivedAt"]}, "1"]]')" | jr 1) \
      || { warn "$addr: не удалось прочитать папку «Спам»."; continue; }
    n=$(jq '.list | length' <<<"$out")
    (( n > 0 )) || continue
    total=$(( total + n ))
    printf '   📮 %s%s%s — %s\n' "$C_V" "$addr" "$C_0" "$n"
    jq -r '.list[] | [.receivedAt, ((.from // [])[0].email // "?"), ((.subject // "(без темы)") | .[0:60])] | @tsv' <<<"$out" \
      | while IFS=$'\t' read -r t f s; do
          printf '      %s  %-32s %s\n' "$(date -d "$t" '+%d.%m %H:%M')" "$f" "$s"
        done
  done < <(spam_accounts "$who")
  if (( total == 0 )); then ok "В папках «Спам» нет писем за $hours ч."; return 0; fi
  note "Письмо не спам? js-mail spam allow <ящик> <отправитель или @домен> — отправитель станет"
  note "доверенным, а его письма из «Спама» вернутся во «Входящие»."
}

# spam_allow ЯЩИК|all ОТПРАВИТЕЛЬ|@домен
spam_allow() {
  local who="${1:-}" snd="${2:-}" addr id cur junk inbox found moved
  if [[ -z "$who" ]]; then has_tty || die "Использование: js-mail spam allow <ящик|all> <адрес|@домен>"; ask who "Для какого ящика (all — для всех)" "all"; fi
  if [[ -z "$snd" ]]; then has_tty || die "Укажите отправителя."; ask snd "Отправитель (адрес или @домен)"; fi
  snd="${snd,,}"
  [[ "$snd" =~ ^@[^@[:space:]]+\.[^@[:space:]]+$ ]] || valid_email "$snd" || die "Укажите адрес или @домен: $snd"
  mb_need_stalwart
  while IFS=$'\t' read -r addr id; do
    [[ -n "$id" ]] || continue
    cur=$(jm "$(jq -cn --arg a "$id" '[["x:SafeSender/get", {accountId: $a}, "0"]]')" | jr 0) \
      || { warn "$addr: не удалось прочитать доверенных отправителей."; continue; }
    if ! jq -e --arg s "$snd" 'any(.list[]; (.address | ascii_downcase) == $s)' >/dev/null <<<"$cur"; then
      jm "$(jq -cn --arg a "$id" --arg s "$snd" '[["x:SafeSender/set", {accountId: $a, create: {s: {address: $s}}}, "0"]]')" >/dev/null \
        || { warn "$addr: Stalwart не добавил доверенного отправителя."; continue; }
    fi
    moved=0
    junk=$(jm_role_box "$id" junk || true)
    inbox=$(jm_role_box "$id" inbox || true)
    if [[ -n "$junk" && -n "$inbox" ]]; then
      found=$(jm "$(jq -cn --arg a "$id" --arg j "$junk" --arg s "$snd" \
          '[["Email/query", {accountId: $a, filter: {inMailbox: $j, from: $s}, limit: 500}, "0"]]')" | jr 0 | jq -c '.ids // []' || echo '[]')
      moved=$(jq 'length' <<<"$found")
      if (( moved > 0 )); then
        jm "$(jq -cn --arg a "$id" --arg i "$inbox" --argjson ids "$found" \
            '[["Email/set", {accountId: $a, update: ([$ids[] | {(.): {mailboxIds: {($i): true}}}] | add)}, "0"]]')" >/dev/null \
          || { warn "$addr: не удалось вернуть письма во «Входящие»."; moved=0; }
      fi
    fi
    if (( moved > 0 )); then
      ok "$addr: $snd — доверенный отправитель, во «Входящие» возвращено писем: $moved."
    else
      ok "$addr: $snd — доверенный отправитель."
    fi
  done < <(spam_accounts "$who")
}

spam_allowed() {
  local who="${1:-}" addr id l any=0
  mb_need_stalwart
  hdr "✅ ДОВЕРЕННЫЕ ОТПРАВИТЕЛИ"
  while IFS=$'\t' read -r addr id; do
    [[ -n "$id" ]] || continue
    l=$(jm "$(jq -cn --arg a "$id" '[["x:SafeSender/get", {accountId: $a}, "0"]]')" | jr 0 | jq -r '[.list[].address] | join(", ")' || true)
    [[ -n "$l" ]] || continue
    any=1
    printf '   📮 %s%s%s: %s\n' "$C_V" "$addr" "$C_0" "$l"
  done < <(spam_accounts "$who")
  if (( any )); then note "Убрать: js-mail spam disallow <ящик|all> <отправитель>"
  else note "Доверенных отправителей нет. Добавить: js-mail spam allow <ящик|all> <адрес|@домен>"; fi
}

spam_disallow() {
  local who="${1:-}" snd="${2,,}" addr id ids
  [[ -n "$who" && -n "$snd" ]] || die "Использование: js-mail spam disallow <ящик|all> <адрес|@домен>"
  mb_need_stalwart
  while IFS=$'\t' read -r addr id; do
    [[ -n "$id" ]] || continue
    ids=$(jm "$(jq -cn --arg a "$id" '[["x:SafeSender/get", {accountId: $a}, "0"]]')" | jr 0 \
      | jq -c --arg s "$snd" '[.list[] | select((.address | ascii_downcase) == $s) | .id]') || continue
    [[ "$ids" != "[]" ]] || continue
    jm "$(jq -cn --arg a "$id" --argjson d "$ids" '[["x:SafeSender/set", {accountId: $a, destroy: $d}, "0"]]')" >/dev/null \
      && ok "$addr: $snd больше не доверенный."
  done < <(spam_accounts "$who")
}

do_spam() (
  local sub="${1:-list}"
  [[ -n "$MAIL_DOMAIN" ]] || die "Сначала выполните установку."
  shift || true
  case "$sub" in
    list|ls)  spam_list "$@" ;;
    allow)    spam_allow "$@" ;;
    allowed)  spam_allowed "$@" ;;
    disallow) spam_disallow "$@" ;;
    help|-h)  note "js-mail spam [ящик|all] [часов] | allow <ящик|all> <адрес|@домен> | allowed | disallow <ящик|all> <адрес>" ;;
    [0-9]*)   spam_list "" "$sub" ;;
    *)        spam_list "$sub" "$@" ;;
  esac
)

# ----------------------------------------------------------------------------
# Журнал писем из логов Stalwart: принято, отклонено (и почему), спам, доставка
# ----------------------------------------------------------------------------
# maillog_parse АДРЕС|"" ФАЙЛ — читает журнал Stalwart (файл дважды), печатает «время<TAB>значок<TAB>текст»;
# с MAILLOG_Q=1 — ещё и номер письма в очереди четвёртым полем («Где письмо?» собирает по нему путь письма)
maillog_parse() {
  awk -v who="${1,,}" -v wq="${MAILLOG_Q:-}" '
    function fld(k,   r) {
      if (match(L, " " k " = \"[^\"]*\"")) { r = substr(L, RSTART, RLENGTH); sub(/^[^"]*"/, "", r); sub(/"$/, "", r); return r }
      if (match(L, " " k " = \\[[^]]*\\]")) { r = substr(L, RSTART, RLENGTH); sub(/^[^[]*\[/, "", r); sub(/\]$/, "", r); gsub(/"/, "", r); gsub(/,/, ", ", r); return r }
      if (match(L, " " k " = [^,]*")) { r = substr(L, RSTART, RLENGTH); sub(/^[^=]*= /, "", r); return r }
      return ""
    }
    function ev(   r) {
      if (match(L, /\([a-z0-9-]+\.[a-z0-9.-]+\) /)) { r = substr(L, RSTART + 1, RLENGTH - 3); return r }
      return ""
    }
    function desc(   r) { r = L; sub(/^[^ ]+ [A-Z]+ /, "", r); sub(/ \([a-z0-9-]+\.[a-z0-9.-]+\) .*$/, "", r); return r }
    function ip() { r0 = fld("remoteIp"); return (r0 == "" ? "" : " [" r0 "]") }
    { L = $0 }
    # Первый проход: сеансы и письма, где встречается адрес
    NR == FNR {
      if (who == "" || index(tolower(L), "\"" who "\"") == 0) next
      s = fld("remoteIp") ":" fld("remotePort"); if (s != ":") sess[s] = 1
      q = fld("queueId"); if (q != "") qid[q] = 1
      next
    }
    {
      e = ev(); if (e == "") next
      if (who != "") {
        s = fld("remoteIp") ":" fld("remotePort"); q = fld("queueId")
        if (!((s != ":" && s in sess) || (q != "" && q in qid))) next
      }
      t = $1; ln = fld("listenerId")
      if (e == "queue.message-queued")                 out = "📥\tпринято: " fld("from") " → " fld("to") ip()
      else if (e == "queue.authenticated-message-queued") out = "📤\tотправлено: " fld("from") " → " fld("to")
      else if (e == "queue.autogenerated-queued")      out = "↪️\tпересылка/автоответ/уведомление: " fld("from") " → " fld("to")
      else if (e == "message-ingest.ham")              out = "✅\tво «Входящие»: " fld("from") " → " fld("to")
      else if (e == "message-ingest.spam")             out = "🗑️\tв «Спам»: " fld("from") " → " fld("to")
      else if (e ~ /^message-ingest\./)                out = "⚠️\t" desc() ": " fld("from") " → " fld("to")
      else if (e == "delivery.delivered")              out = "✅\tдоставлено на " fld("hostname") ": " fld("to") " (" fld("code") ")"
      else if (e ~ /^delivery\./ && e ~ /fail|error|refus|reject|timeout|expired|unavailable|dsn/) out = "⏳\t" desc() ": " fld("to") " — " fld("details")
      else if (e == "smtp.mailbox-does-not-exist")     out = "⛔\tотклонено — нет такого ящика: " fld("to") ip()
      else if (e == "smtp.mail-from-unauthorized") {
        o = fld("address"); sub(/, .*/, "", o)
        out = "⛔\tне отправлено — программа вошла как " o ", а в поле «От» чужой адрес " fld("from") ip()
      }
      else if (e == "auth.failed" && who != "" && ln ~ /^(smtp|submission)/)
                                                       out = "⛔\tне отправлено — неверный пароль для отправки: " fld("accountName") ip()
      else if (e ~ /^smtp\./ && e !~ /^smtp\.(ehlo|mail-from|rcpt-to|(spf|dkim|dmarc|arc|iprev)[a-z-]*|starttls|connection-start|connection-end|helo|data|quit|noop|rset|auth|vrfy|expn|lhlo|request-body|raw-input|raw-output|command)$/ \
               && (ln == "smtp" || who != "") && e ~ /reject|denied|block|dnsbl|rate|greylist|not-allowed|too-many|invalid|fail|spam|limit|loop|relay|unsupported|mismatch|exceed/)
                                                       out = "⛔\t" desc() ": " fld("from") fld("to") fld("reason") ip()
      else if (e ~ /^security\./ && (ln == "smtp" || ln == "submissions" || ln == "submission")) out = "🚫\t" desc() ip()
      else next
      print t "\t" out (wq != "" ? "\t" fld("queueId") : "")
    }' "$2" "$2"
}

do_maillog() (
  local who="${1:-}" hours="${2:-}" tmp rows n
  [[ -n "$MAIL_DOMAIN" ]] || die "Сначала выполните установку."
  container_running stalwart-mail || die "Stalwart не запущен."
  if [[ "$who" =~ ^[0-9]+$ ]]; then hours="$who"; who=""; fi
  if [[ -z "$who" ]] && has_tty && [[ -z "$hours" ]]; then
    ask who "Адрес (Enter — все письма)" ""
  fi
  [[ -z "$who" ]] || who=$(mb_addr "$who")
  hours="${hours:-24}"
  [[ "$hours" =~ ^[0-9]+$ && "$hours" -gt 0 ]] || die "Период — число часов."
  tmp=$(mktemp)
  trap 'rm -f "$tmp"' EXIT
  docker logs --since "${hours}h" stalwart-mail >"$tmp" 2>&1 || true
  rows=$(maillog_parse "$who" "$tmp" | tail -n "${MAILLOG_LINES:-60}")
  hdr "📜 ЖУРНАЛ ПИСЕМ${who:+ · $who} · $hours ч"
  if [[ -z "$rows" ]]; then
    note "Событий нет${who:+ для $who}."
  else
    n=$(wc -l <<<"$rows")
    paste <(cut -f1 <<<"$rows" | date -f - '+%d.%m %H:%M:%S' 2>/dev/null) <(cut -f2- <<<"$rows") \
      | while IFS=$'\t' read -r t ic tx; do printf '   %s%s%s  %s %s\n' "$C_D" "$t" "$C_0" "$ic" "$tx"; done
    (( n < ${MAILLOG_LINES:-60} )) || note "Показаны последние ${MAILLOG_LINES:-60} событий (больше: MAILLOG_LINES=200 js-mail maillog ...)."
  fi
  note "📥 принято · ✅ доставлено · 🗑️ спам · ⛔ отклонено · ⏳ не доставлено (повтор) · ↪️ пересылка/автоответ"
  if [[ -n "$who" ]]; then
    note "Письмо не пришло, а в журнале его нет? Отправитель не дошёл до сервера: проверьте MX-запись"
    note "(js-mail dns), проброс порта 25 на роутере (js-mail ports) и попросите отправителя повторить."
  fi
)

# Письма, попавшие в «Спам»: «messageId<TAB>отправитель», копии (пересылка, несколько получателей) — один раз
spam_msgs() {
  grep -F '(message-ingest.spam)' "$1" | sed -n 's/.* from = "\([^"]*\)".* messageId = "\([^"]*\)".*/\2\t\1/p' | sort -u -t$'\t' -k1,1
}

# mail_stats ЧАСОВ — «принято<TAB>отправлено<TAB>спам<TAB>отклонено<TAB>журнал_с<TAB>топ спама»
# Журнал контейнера ограничен 30 МБ: если он короче периода, «журнал_с» — его начало.
mail_stats() {
  local tmp hours="${1:-168}" first from=""
  container_running stalwart-mail || return 1
  tmp=$(mktemp)
  docker logs --since "${hours}h" stalwart-mail >"$tmp" 2>&1 || true
  first=$(head -n 1 "$tmp" | cut -d' ' -f1)
  if [[ -n "$first" ]] && (( $(date -d "$first" +%s 2>/dev/null || date +%s) > $(date +%s) - hours * 3600 + 7200 )); then
    from=$(date -d "$first" '+%d.%m %H:%M' 2>/dev/null || true)
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$(grep -F '(queue.message-queued)' "$tmp" | grep -cF 'listenerId = "smtp"')" \
    "$(grep -cF '(queue.authenticated-message-queued)' "$tmp")" \
    "$(spam_msgs "$tmp" | wc -l)" \
    "$(maillog_parse "" "$tmp" | grep -c '⛔')" \
    "$from" \
    "$(spam_msgs "$tmp" | cut -f2 | sort | uniq -c | sort -rn | head -n 3 \
       | awk '{ printf "%s%s (%s)", (NR > 1 ? ", " : ""), $2, $1 }')"
  rm -f "$tmp"
}

# Последнее письмо, принятое на порт 25 с внешнего (не частного) адреса: «unix-время IP» или пусто
last_inbound_external() {
  docker logs --since "${1:-168}h" stalwart-mail 2>&1 \
    | grep -F '(queue.message-queued)' | grep -F 'listenerId = "smtp"' \
    | grep -vE 'remoteIp = (127\.|10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.|::1|f[cd]|fe80)' \
    | tail -n 1 | sed -nE 's/^([^ ]+) .*remoteIp = ([^,]+),.*/\1 \2/p' \
    | while read -r t a; do printf '%s %s\n' "$(date -d "$t" +%s 2>/dev/null || echo 0)" "$a"; done
}

# ----------------------------------------------------------------------------
# Пользователи Nextcloud для ящиков (веб-почта подключается по email и паролю)
# ----------------------------------------------------------------------------
# uid пользователей Nextcloud, у которых указан этот email
nc_users_by_email() {
  nc_occ user:list --info --output=json 2>/dev/null \
    | jq -r --arg e "${1,,}" 'to_entries[] | select((.value.email // "" | ascii_downcase) == $e) | .key' 2>/dev/null || true
}

nc_occ_pass() {
  local pass="$1"
  shift
  OC_PASS="$pass" docker exec -e OC_PASS --user www-data nextcloud-aio-nextcloud php occ "$@"
}

nc_user_add() {
  local addr="$1" name="$2" pass="$3" out
  nc_ready || return 0
  if [[ -n "$(nc_users_by_email "$addr")" ]] || nc_occ user:info "$addr" >/dev/null 2>&1; then
    note "Пользователь Nextcloud с адресом $addr уже есть — его не трогаю."
    return 0
  fi
  if ! out=$(nc_occ_pass "$pass" user:add --password-from-env --display-name="${name:-$addr}" "$addr" 2>&1); then
    warn "Nextcloud не создал пользователя $addr: $(tail -n 2 <<<"$out" | tr '\n' ' ')"
    note "Частая причина — политика паролей Nextcloud. Создайте пользователя в Nextcloud вручную с email $addr."
    return 0
  fi
  nc_occ user:setting "$addr" settings email "$addr" >/dev/null 2>&1 || warn "Nextcloud: не удалось указать email у $addr."
  ok "Nextcloud: пользователь $addr создан — тот же пароль, почта откроется в приложении «Почта»."
}

nc_user_passwd() {
  local addr="$1" pass="$2" u out
  nc_ready || return 0
  while read -r u; do
    [[ -n "$u" ]] || continue
    if out=$(nc_occ_pass "$pass" user:resetpassword --password-from-env "$u" 2>&1); then
      ok "Nextcloud: пароль пользователя $u тоже изменён (веб-почта продолжит работать)."
    else
      warn "Nextcloud не сменил пароль $u: $(tail -n 2 <<<"$out" | tr '\n' ' ')"
    fi
  done < <(nc_users_by_email "$addr")
}

nc_user_del() {
  local addr="$1" u
  nc_ready || return 0
  while read -r u; do
    [[ -n "$u" ]] || continue
    if [[ "${MB_DEL_NC:-}" == "1" ]] || confirm "Удалить и пользователя Nextcloud «$u» вместе с его файлами?"; then
      nc_occ user:delete "$u" >/dev/null 2>&1 && ok "Nextcloud: пользователь $u удалён." || warn "Nextcloud не удалил $u."
    else
      note "Пользователь Nextcloud «$u» оставлен (его файлы сохранены)."
    fi
  done < <(nc_users_by_email "$addr")
}

