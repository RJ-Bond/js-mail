# ---- Веб-панель: проверка по разделам, лента событий, действия с ящиком -----------
# health_cat КЛЮЧ → раздел проверки (как в health_cats)
health_cat() {
  case "$1" in
    a-*|mx-*|spf-*|dmarc-*|dkim-*|caa-*|ptr|aaaa|mtasts*) echo dns ;;
    ssl-*) echo ssl ;;
    queue|relay|deltest|out|bl-*|mtu) echo mail ;;
    backup|bcheck|bdrill) echo backup ;;
    disk|diskfc|ram|logs) echo res ;;
    quota-*) echo boxes ;;
    c|c-*|p|p-*|f|bot|stkey|dfw|reboot|web*) echo svc ;;
    *) echo other ;;
  esac
}

# zone_rec ДОМЕН ФИЛЬТР_AWK → JSON-массив записей {name, type, val} из файла зоны (имя — относительно домена)
zone_rec() {
  zone_records "$DNS_DIR/$1.zone" | awk -F'\t' "$2" \
    | jq -Rsc --arg d "$1" 'split("\n") | map(select(length > 0) | split("\t")
        | {name: (if .[0] == $d then "@" else (.[0] | sub("\\." + ($d | gsub("\\."; "\\.")) + "$"; "")) end), type: .[1], val: .[2]})'
}

# health_fix КЛЮЧ → JSON {fix, rec, job, box}: как исправить, запись DNS, кнопка
health_fix() {
  local k="$1" d fix="" rec="[]" job="" box="" url=""
  case "$k" in
    a-*)
      d="${k#a-}"
      fix="У регистратора домена создайте A-запись $d → $(public_ip). Сертификат выпустится сам через несколько минут после этого."
      rec=$(jq -cn --arg n "$d" --arg v "$(public_ip)" '[{name: $n, type: "A", val: $v}]') ;;
    mx-*)    d="${k#mx-}"; fix="У регистратора $d добавьте MX-запись — без неё письма на $d не приходят."
             rec=$(zone_rec "$d" '$2 == "MX"') ;;
    spf-*)   d="${k#spf-}"; fix="Добавьте TXT-запись SPF для $d: она говорит почтовым серверам, что письма от $d отправляет этот сервер."
             rec=$(zone_rec "$d" '$2 == "TXT" && $3 ~ /^v=spf1/') ;;
    dmarc-*) d="${k#dmarc-}"; fix="Добавьте TXT-запись _dmarc для $d — без неё Gmail и Mail.ru чаще отправляют письма в спам."
             rec=$(zone_rec "$d" '$1 ~ /^_dmarc\./') ;;
    caa-*)   d="${k#caa-}"; fix="В DNS домена есть CAA-запись, которая не пускает Let's Encrypt, — сертификаты не выпустятся и не продлятся. Добавьте запись, разрешающую Let's Encrypt (или удалите CAA совсем)."
             rec=$(jq -cn --arg n "$d" '[{name: "@", type: "CAA", val: "0 issue \"letsencrypt.org\""}]') ;;
    dkim-*)  d="${k#dkim-}"; fix="Добавьте DKIM-запись (подпись писем) для $d. Значение длинное — скопируйте его целиком."
             rec=$(zone_rec "$d" '$1 ~ /\._domainkey\./') ;;
    mtasts*) d="${k##*-}"; fix="Обновите TXT-запись _mta-sts для $d (новый id политики)."
             rec=$(zone_rec "$d" '$1 ~ /^_mta-sts\./') ;;
    ptr)     fix="Обратную запись (PTR) делает интернет-провайдер или хостер, не регистратор: попросите для IP $(public_ip) имя $MAIL_HOSTNAME. Если не делают — отправляйте почту через SMTP-релей (js-mail relay)." ;;
    aaaa)    fix="Удалите у регистратора AAAA-запись $MAIL_HOSTNAME: почта по IPv6 теряет адрес отправителя." ;;
    ssl-*)   fix="Сертификат Let's Encrypt выпускается, когда A-запись указывает на сервер и открыт порт 80. Когда он появится, передайте его в почту кнопкой ниже."; job=synccerts ;;
    queue)   fix="Письма не уходят. Частая причина — провайдер закрыл порт 25: подключите SMTP-релей (js-mail relay). Тест доставки покажет, что именно не так."; job=testsend ;;
    bmx)     fix="У регистратора добавьте доменам запись MX с приоритетом 20 на $BACKUP_MX — иначе резервный MX не примет почту, пока этот сервер недоступен. Убрать резервный MX: js-mail backup-mx off." ;;
    relay)   fix="SMTP-релей не отвечает: проверьте логин и пароль у сервиса релея (js-mail relay)." ;;
    bl-dbl-*) fix="Домен ${k#bl-dbl-} в спам-листе Spamhaus DBL: письма со ссылками на него отклоняются. Найдите причину (взломанный ящик, сайт с вирусом), затем подайте заявку: $RBL_DBL_URL"; url="$RBL_DBL_URL" ;;
    bl-*)    url=$(rbl_url "${k#bl-}")
             fix="IP сервера в спам-листе ${k#bl-}. Найдите причину (взломанный ящик — смотрите «Подозрительную рассылку»), затем подайте заявку на удаление${url:+: $url}. Пока IP в списке, отправляйте через SMTP-релей (js-mail relay)." ;;
    mtu)     fix="Большие пакеты теряются: включите на роутере MSS clamping (в MikroTik — правило change-mss в mangle)." ;;
    deltest) fix="Почта Яндекса или Mail.ru не готова принимать письма с сервера или не настроены SPF/DKIM. Сбой бывает временным: сервер сам повторяет тест каждый день, пока он не пройдёт. Можно запустить сейчас — подробности придут в MAX."; job=testsend ;;
    quota-*) fix="Ящик почти заполнен: увеличьте квоту или попросите владельца удалить старые письма."; box="${k#quota-}" ;;
    backup)  fix="Бэкап давно не выполнялся. Запустите его вручную и проверьте настройки S3."; job=backup ;;
    bcheck)  fix="Проверка бэкапов не пройдена или давно не выполнялась: js-mail backup-check." ;;
    bdrill)  fix="Почта из последнего снимка не поднялась — бэкап может не восстановиться. Подробности: js-mail restore-drill." ;;
    disk|diskfc) fix="Мало места на диске: удалите старые снимки и логи, увеличьте диск. Что занимает место: js-mail health --full." ;;
    logs)    fix="Логи контейнеров разрослись: js-mail install ограничит их размер." ;;
    ram)     fix="Мало памяти: добавьте RAM или файл подкачки." ;;
    reboot)  fix="Нужна перезагрузка после обновления системы: js-mail reboot (или включите ночную перезагрузку в «Обновлениях»)." ;;
    c-dns)   fix="Контейнеры остались без DNS (Docker запустился раньше сети). Перезапустите их: js-mail health — он делает это сам." ;;
    c-*|c)   fix="Контейнер не работает. Перезапуск со всеми настройками: js-mail install (пункт 16 меню)." ;;
    dfw)     fix="Защита портов Docker не работает: js-mail update." ;;
    *)       fix="Подробности: js-mail health --full на сервере." ;;
  esac
  jq -cn --arg f "$fix" --argjson r "${rec:-[]}" --arg j "$job" --arg b "$box" --arg u "$url" '{fix: $f, rec: $r, job: $j, box: $b} + (if $u != "" then {url: $u} else {} end)'
}

web_health() {
  local hts=0 hn="" stale=false items="" k t i=0
  local -a keys=() probs=()
  [[ -r "$HEALTH_LAST" ]] && IFS=$' \t' read -r hts hn _ _ <"$HEALTH_LAST"
  if [[ -n "$hn" ]] && health_before_boot "$hts"; then stale=true; fi
  [[ -r "$BASE_DIR/health-keys" ]] && mapfile -t keys <"$BASE_DIR/health-keys"
  [[ -r "$BASE_DIR/health-problems" ]] && mapfile -t probs <"$BASE_DIR/health-problems"
  for k in "${keys[@]}"; do
    t="${probs[$i]:-}"; i=$(( i + 1 ))
    [[ -n "$k" && -n "$t" ]] || continue
    items+=$(jq -cn --arg c "$(health_cat "$k")" --arg t "$t" --argjson f "$(health_fix "$k")" '{cat: $c, text: $t} + $f')$'\n'
  done
  jq -n --arg hts "$hts" --arg hn "$hn" --argjson st "$stale" --argjson it "$(printf '%s' "$items" | jq -sc .)" '
    [["dns", "🌍", "DNS"], ["ssl", "🔐", "SSL-сертификаты"], ["mail", "📬", "Доставка писем"], ["svc", "🧩", "Службы"],
     ["backup", "💾", "Бэкапы"], ["res", "💽", "Диск и память"], ["boxes", "📮", "Ящики"], ["other", "🛠", "Прочее"]] as $c
    | {ts: ($hts | tonumber? // 0), n: ($hn | tonumber? // null), stale: $st,
       sections: [$c[] as [$id, $ic, $nm] | {id: $id, icon: $ic, name: $nm, items: [$it[] | select(.cat == $id)]}
                  | select((.items | length > 0) or (.id | IN("dns", "ssl", "mail", "svc", "backup")))]}'
}

# Провайдер IP по обратной записи — с запоминанием на неделю (пустой ответ тоже запоминается)
IP_ORG_CACHE="$BASE_DIR/ip-org"
ip_org_get() { [[ -r "$IP_ORG_CACHE" ]] && awk -F'\t' -v ip="$1" '$1 == ip { o = $2 } END { printf "%s", o }' "$IP_ORG_CACHE"; }
ip_org_fill() { # IP… — узнать недостающие параллельно, не дольше ~5 с
  local ip t now k pids=(); now=$(date +%s); t=$(mktemp) || return 0
  local -a org_todo=(); local org_geo=""
  for ip in "$@"; do
    [[ "$ip" =~ ^[0-9A-Fa-f:.]+$ ]] && ! ip_private "$ip" || continue
    [[ -r "$IP_ORG_CACHE" ]] && awk -F'\t' -v ip="$ip" -v t=$(( now - 7 * 86400 )) '$1 == ip && $3 >= t { f = 1 } END { exit !f }' "$IP_ORG_CACHE" && continue
    org_todo+=("$ip")
  done
  # Сначала своя база одним вызовом, остальное — по обратному DNS
  if (( ${#org_todo[@]} )); then
    org_geo=$(geo_lookup "${org_todo[@]}" | awk -F'\t' -v OFS='\t' -v n="$now" '$5 != "-" { print $1, $5, n }')
    [[ -z "$org_geo" ]] || printf '%s\n' "$org_geo" >>"$t"
  fi
  for ip in "${org_todo[@]}"; do
    ! grep -qF -- "$ip"$'\t' <<<"$org_geo" || continue
    ( o=$(ip_org "$ip" 2>/dev/null); printf '%s\t%s\t%s\n' "$ip" "${o//$'\t'/ }" "$now" >>"$t" ) </dev/null >/dev/null 2>&1 &
    pids+=("$!")
  done
  if (( ${#pids[@]} )); then
    ( sleep 5; kill "${pids[@]}" ) </dev/null >/dev/null 2>&1 & k=$!
    wait "${pids[@]}" 2>/dev/null; kill "$k" 2>/dev/null; wait "$k" 2>/dev/null
  fi
  if [[ -s "$t" ]]; then
    { [[ -r "$IP_ORG_CACHE" ]] && tail -n 400 "$IP_ORG_CACHE"; cat "$t"; } >"$IP_ORG_CACHE.tmp" && mv -f "$IP_ORG_CACHE.tmp" "$IP_ORG_CACHE"
  fi
  rm -f "$t"
}

# Лента событий за 3 дня: время, значок, заголовок, подробности, переход
web_events() {
  local since now ev="" ts l a b c d e n i yr
  now=$(date +%s); since=$(( now - 3 * 86400 ))
  # Строка на событие через \037, весь JSON — одним jq в конце: по jq на событие — это треть секунды
  ev_add() {
    (( ${1:-0} >= since )) || return 0
    local x l; printf -v l '%s\037%s\037%s\037%s\037%s\037%s\037%s' "$1" "$2" "$3" "${4:-}" "${5:-}" "${6:-}" "${7:-}"
    x="${l//$'\n'/ }"; ev+="$x"$'\n'
  }
  if [[ -r "$HEALTH_LAST" ]]; then
    IFS=$' \t' read -r ts n _ _ <"$HEALTH_LAST" || true
    if [[ "$n" == "0" ]]; then ev_add "$ts" "🩺" "Проверка: всё в порядке" "" "" ok
    elif [[ -n "$n" ]]; then ev_add "$ts" "🩺" "Проверка: $n $(plural "$n" проблема проблемы проблем)" "$(health_cats)" dash bad; fi
  fi
  if [[ -r "$BASE_DIR/last-backup" ]]; then ts=$(<"$BASE_DIR/last-backup"); ev_add "$ts" "💾" "Бэкап выполнен" "" "" ok; fi
  if [[ -r "$BACKUP_CHECK_STATE" ]]; then read -r ts a <"$BACKUP_CHECK_STATE" || true
    if [[ "$a" == "OK" ]]; then ev_add "$ts" "🔍" "Проверка бэкапов пройдена" "" "" ok; else ev_add "$ts" "🔍" "Проверка бэкапов не пройдена" "js-mail backup-check" "" bad; fi; fi
  if [[ -r "$RESTORE_DRILL_STATE" ]]; then IFS=$' \t' read -r ts a b <"$RESTORE_DRILL_STATE" || true
    case "$a" in
      OK)   ev_add "$ts" "🧪" "Репетиция восстановления пройдена" "${b:0:120}" "" ok ;;
      FAIL) ev_add "$ts" "🧪" "Репетиция восстановления не пройдена" "${b:0:120}" "" bad ;;
    esac; fi
  if [[ -r "$BASE_DIR/deltest" ]]; then read -r ts a b <"$BASE_DIR/deltest" || true
    if [[ "$a" == "OK" ]]; then ev_add "$ts" "✉️" "Тест доставки пройден" "SPF, DKIM, DMARC в порядке" "" ok; else ev_add "$ts" "✉️" "Тест доставки не пройден" "${b:0:160}" "" bad; fi; fi
  if [[ -s "$REG_REQ" ]]; then
    while IFS=$'\t' read -r _ a _ _ d e ts; do
      [[ -n "$ts" ]] && ev_add "$ts" "🙋" "Заявка: $e → $d" "$( [[ "$a" == link ]] && echo "привязать свой ящик" || echo "новый ящик") · ждёт решения" people info
    done <"$REG_REQ"
  fi
  if [[ -s "$MU_FILE" ]]; then
    while IFS=$'\t' read -r _ _ a b _ ts; do [[ -n "$ts" ]] && ev_add "$ts" "👤" "${b/#-/Без имени} — ящик в MAX" "$a" "" ok; done <"$MU_FILE"
  fi
  # Блокировки Fail2ban
  # Время всех строк — одним запуском date: по программе на строку список собирался вдвое дольше
  local -a bl=() bt=()
  mapfile -t bl < <( { cat /var/log/fail2ban.log.1 /var/log/fail2ban.log 2>/dev/null; } \
    | awk '/ Ban / && $1 ~ /^[0-9]+-[0-9][0-9]-[0-9][0-9]$/ && $2 ~ /^[0-9][0-9]:[0-9][0-9]:[0-9][0-9]/ && $NF ~ /^[0-9A-Fa-f:.\/]+$/ {
        j = ""; if (match($0, /\[[a-z0-9_-]+\] Ban/)) j = substr($0, RSTART + 1, RLENGTH - 6); print $1 " " substr($2, 1, 8) "\t" j "\t" $NF }' | tail -n 15)
  (( ${#bl[@]} == 0 )) || mapfile -t bt < <(printf '%s\n' "${bl[@]%%$'\t'*}" | command date -f - +%s 2>/dev/null)
  if (( ${#bl[@]} == ${#bt[@]} )); then
    for i in "${!bl[@]}"; do
      IFS=$'\t' read -r _ a <<<"${bl[i]}"; b="${a##*$'\t'}"; a="${a%$'\t'*}"
      ev_add "${bt[i]}" "🛡" "Заблокирован IP $b" "Fail2ban · $a" "" bad "{\"ip\":\"$b\"}"
    done
  fi
  # Баны за «сканирование» у почтовых программ: снятые сами и те, где решает администратор
  if [[ -r "$SCAN_BANS" ]]; then
    while IFS=$'\t' read -r ts b a c d; do
      case "$a" in
        auto)  ev_add "$ts" "🛡" "Снята блокировка своего IP $b" "почтовая программа подбирала настройки · вход в ${c:-ящик}" "" ok "$(jq -cn --arg ip "$b" '{ip: $ip}')" ;;
        probe) ev_add "$ts" "🛡" "Заблокирован IP $b" "возможно, почтовая программа подбирала настройки · порт ${d:-?}" "c_guard" warn "$(jq -cn --arg ip "$b" '{ip: $ip}')" ;;
      esac
    done < <(tail -n 20 "$SCAN_BANS")
  fi
  # Входы в ящики за сутки (последний вход с каждого адреса): провайдер по обратной записи IP
  # (без внешних служб) и отметка «новое место» — если вход попал в журнал новых мест
  local rl nlip o
  rl=$(recent_logins 2>/dev/null | head -n 10)
  nlip=$( { [[ -r "$BASE_DIR/new-logins.log" ]] && awk -F'\t' -v t="$since" '$1 >= t { print $2 "\t" $3 "\t" $1 }' "$BASE_DIR/new-logins.log"; } || true)
  local pl nts
  local -a rlip=()
  mapfile -t rlip < <(awk '{ print $4 }' <<<"$rl")
  ip_org_fill "${rlip[@]}"
  printf -v yr '%(%Y)T' -1
  while read -r d e a b c n; do
    [[ -n "$a" && "$a" != admin ]] || continue
    ! ip_private "$b" || continue
    ts=$(date -d "$yr-$d $e" +%s 2>/dev/null) || continue
    (( ts <= now + 300 )) || ts=$(date -d "$(( yr - 1 ))-$d $e" +%s)
    c=$(listener_name "$c")
    o=$(ip_org_get "$b")
    # Место для этого ящика: new — первый вход с него был за последние сутки, known — отсюда или через этого провайдера уже входили,
    # wait — проверка новых мест до этого входа ещё не дошла
    nts=$(awk -F'\t' -v a="$a" -v ip="$b" '$1 == a && $2 == ip { t = $3 } END { print t + 0 }' <<<"$nlip")
    if (( nts >= now - 86400 )); then pl="new"
    elif grep -qxF -- "$a net:$(ip_net "$b")" "$KNOWN_LOGINS" 2>/dev/null; then pl="known"; else pl="wait"; fi
    [[ "$n" != "×1" ]] || n=""
    ev_add "$ts" "🔐" "Вход в $a" "IP $b${o:+ · $o} · $c${n:+ · $n}" "" info \
      "$(jq -cn --arg ip "$b" --arg o "$o" --arg v "$c" --arg n "${n#×}" --arg pl "$pl" --argjson nts "$nts" '{ip: $ip, org: $o, nw: ($pl == "new"), pl: $pl, via: $v, n: ($n | tonumber? // 1)} + (if $nts > 0 then {nts: $nts} else {} end)')"
  done <<<"$rl"
  # Обновления
  l=$(newer_version 2>/dev/null || true)
  [[ -z "$l" ]] || { read -r ts _ <"$LATEST_STATE" 2>/dev/null || ts=$now; ev_add "${ts:-$now}" "⚡" "Вышла JS Mail $l" "у вас $JS_VERSION · js-mail self-update" "" warn; }
  if [[ -s "$UPDATES_VERS" && -r "$UPDATES_STATE" ]]; then
    read -r ts _ <"$UPDATES_STATE" || true
    while IFS= read -r l; do [[ -z "$l" ]] || ev_add "$ts" "📦" "$l" "доступно обновление" "" warn; done < <(cu_lines)
  fi
  # Копирование писем
  local f
  for f in "$COPY_DIR"/*.done; do
    [[ -r "$f" ]] || continue
    IFS=$'\t' read -r ts a b c e <"$f" || continue
    IFS=$'\t' read -r _ d n _ <"${f%.done}.info" 2>/dev/null || continue
    ev_add "$ts" "📦" "Письма скопированы: $b" "$d → $n$( (( a == 0 )) || echo " · ошибок: $e")" "" "$( (( a == 0 )) && echo ok || echo bad)"
  done
  # Действия администратора из панели
  if [[ -r "$ADM_LOG" ]]; then
    while IFS=$'\t' read -r ts a b c; do
      [[ "$ts" =~ ^[0-9]+$ ]] && ev_add "$ts" "🧑‍💼" "$a: $(adm_log_text "$b")" "$c" "" adm
    done < <(tail -n 40 "$ADM_LOG")
  fi
  # Перезагрузка
  ts=$(( now - $(cut -d. -f1 /proc/uptime) ))
  ev_add "$ts" "🔄" "Сервер запущен" "после перезагрузки" "" info
  # Страна, провайдер и «VPN или дата-центр» — по базе на сервере, одним запросом на все адреса; базы нет — страна из запомненных
  local geo=""
  mapfile -t rlip < <(grep -oE '"ip":"[0-9A-Fa-f:.]+"' <<<"$ev" | cut -d'"' -f4 | sort -u | head -n 80)
  if (( ${#rlip[@]} )); then
    geo=$(geo_lookup "${rlip[@]}")
    if [[ -z "$geo" && -r "$IP_CC_CACHE" ]]; then
      for b in "${rlip[@]}"; do
        c=$(awk -F'\t' -v n="$(ip_net "$b")" '$1 == n { c = $2 } END { print c }' "$IP_CC_CACHE") || c=""
        [[ -z "$c" ]] || geo+="$b"$'\t'"$c"$'\t-\t-\t-\n'
      done
    fi
  fi
  printf '%s' "$ev" | jq -Rnc --arg g "$geo" '[inputs | split("\u001f") | {ts: (.[0] | tonumber), icon: .[1], title: .[2], sub: .[3], go: .[4], kind: .[5]} + ((.[6] // "") | if . == "" then {} else (try fromjson catch {}) end)]
    | ($g | split("\n") | map(split("\t") | select(length > 4) | map(if . == "-" then "" else . end) | {key: .[0], value: {cc: .[1], k: .[3], org: .[4]}}) | from_entries) as $G
    | map($G[.ip // ""] as $x | if $x == null then . else . + ({cc: $x.cc, k: $x.k, org: (if (.org // "") != "" then .org else $x.org end)} | with_entries(select(.value != ""))) end)
    | sort_by(-.ts) | .[:60] | {events: .}'
}

# Действия с ящиком из панели: adm_mb {addr, op, …}
web_mb() {
  local args="$1" a op out rc=0 id x
  a=$(jq -r '.addr // ""' <<<"$args"); a="${a,,}"; op=$(jq -r '.op // ""' <<<"$args")
  valid_email "$a" && id=$(mb_resolve "$a") && [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  case "$op" in
    alias_add|alias_del)
      x=$(jq -r '.alias // ""' <<<"$args"); x="${x,,}"
      [[ -n "$x" ]] || { werr "Укажите псевдоним"; return; }
      out=$(ASSUME_YES=1 mb_alias "$a" "${op#alias_}" "$x" </dev/null 2>&1) || rc=$? ;;
    fwd)
      x=$(jq -r '.to // ""' <<<"$args"); x="${x:0:500}"
      if [[ "${x,,}" == "off" || -z "$x" ]]; then out=$(mb_forward "$a" off </dev/null 2>&1) || rc=$?
      else out=$(mb_forward "$a" "$x" copy </dev/null 2>&1) || rc=$?; fi ;;
    vac)
      if [[ "$(jq -r '.on // false' <<<"$args")" == "true" ]]; then
        x=$(jq -r '.text // ""' <<<"$args"); x="${x:0:2000}"
        [[ -n "${x//[[:space:]]/}" ]] || { werr "Напишите текст автоответа"; return; }
        out=$(mb_vacation "$a" on "$x" </dev/null 2>&1) || rc=$?
      else out=$(mb_vacation "$a" off </dev/null 2>&1) || rc=$?; fi ;;
    vac_get)
      x=$(jm "$(jq -cn --arg i "$id" '[["VacationResponse/get", {accountId: $i}, "0"]]')" 2>/dev/null | jq -c '.methodResponses[0][1].list[0] // {}')
      [[ -n "$x" ]] || x='{}'
      jq -cn --argjson v "$x" '{on: ($v.isEnabled // false), text: ($v.textBody // "")}'; return ;;
    folders) web_folders "$a"; return ;;
    slim)
      x=$(jq -r '.n // "" | tostring' <<<"$args")
      [[ -z "$x" || "$x" =~ ^[0-9]{1,5}$ ]] || { werr "Порог — число писем в час (пусто — общий)"; return; }
      send_limit_set "$a" "$x"
      jq -cn --arg x "$x" --arg g "$(send_limit)" '{ok: true, message: (if $x == "" then "Общий порог: " + $g + " писем в час" elif $x == "0" then "Без порога для этого ящика" else "Порог ящика: " + $x + " писем в час" end)}'; return ;;
    tfa_off)
      totp_on "$a" || { werr "Второй фактор у ящика не включён"; return; }
      totp_off "$a"; web_epoch_set "$a"
      mu_tell "$a" "$(mx_msg "🔓" "Второй фактор выключен администратором" "📮 $(h "$(nolink "$a")")" "Включите его снова в «Мой профиль» → «Безопасность».")" 2>/dev/null || true
      jq -cn '{ok: true, message: "Второй фактор выключен, входы на сайте завершены"}'; return ;;
    pmust)
      # «Сменить пароль при следующем входе»
      [[ -z "${WEB_SELF:-}" || "$a" != "${WEB_SELF,,}" ]] || { werr "Свой пароль смените в «Профиле»"; return; }
      if [[ "$(jq -r '.on // false' <<<"$args")" == "true" ]]; then
        pass_must_set "$a" 1
        mu_tell "$a" "$(mx_msg "🔐" "Смените пароль ящика" "📮 $(h "$(nolink "$a")")" "Администратор просит придумать новый пароль. На сайте почты смена откроется сама при входе, здесь — кнопка «Новый пароль» в меню.")" 2>/dev/null || true
        jq -cn '{ok: true, message: "При следующем входе на сайт попросим новый пароль"}'
      else pass_must_set "$a" 0; jq -cn '{ok: true, message: "Требование снято"}'; fi
      return ;;
    sig)
      x=$(jq -r '.text // ""' <<<"$args"); x="${x:0:2000}"
      out=$(sig_save "$a" "$x" "$(jq -r '.logo // "keep"' <<<"$args")" 2>&1) || rc=$? ;;
    quota)
      x=$(jq -r '.gb // "" | tostring' <<<"$args")
      q_gb_ok "$x" || { werr "Квота — целое число ГБ (0 — без ограничения)"; return; }
      out=$(q_apply "$a" "$x") || rc=$? ;;
    log)
      out=$(MAILLOG_LINES=40 do_maillog "$a" 72 </dev/null 2>&1) || true
      jq -cn --arg t "$(strip_ansi <<<"$out" | grep -v -e '^[[:space:]]*$' -e '^━━━' | tail -n 45 | cut -c1-160)" '{text: $t}'; return ;;
    apps)
      x=$(ap_list_json "$id" 2>/dev/null) || x='[]'
      jq -c '{apps: [to_entries[] | {n: (.key + 1), desc: (.value.description // ""), at: (.value.createdAt // "")}]}' <<<"$x"; return ;;
    app_add)
      x=$(jq -r '.desc // ""' <<<"$args"); x="${x:0:60}"; [[ -n "$x" ]] || x="Панель $(date '+%d.%m %H:%M')"
      x=$(mb_app_create "$a" "$x") || { werr "Не удалось: у ящика уже 5 паролей приложений?"; return; }
      jq -cn --arg p "$x" '{ok: true, password: $p}'; return ;;
    app_del)
      x=$(jq -r '.n // "" | tostring' <<<"$args")
      [[ "$x" =~ ^[0-9]+$ ]] || { werr "Нет такого пароля"; return; }
      out=$(mb_apppass "$a" del "$x" </dev/null 2>&1) || rc=$? ;;
    copy)
      x=$(jq -r '.to // ""' <<<"$args"); x="${x,,}"
      valid_email "$x" && [[ -n "$(mb_resolve "$x")" && "$x" != "$a" ]] || { werr "Выберите другой ящик"; return; }
      local mode dest=""
      mode=$(jq -r 'if .move then "move" else "copy" end' <<<"$args")
      [[ "$mode" == move ]] || dest="Из $a"
      out=$(mb_copy_start "$a" "$x" "$mode" "$dest" 0 2>&1) || { werr "$out"; return; }
      jq -cn --arg m "$( [[ "$mode" == move ]] && echo "Перенос" || echo "Копирование") началось — итог придёт в MAX" '{ok: true, message: $m}'; return ;;
    del)
      # Ящик удаляется со всеми письмами, папками, календарями и контактами — подтверждение адресом
      web_typed_ok mbdel "$a" "$(jq -r '.typed // "" | tostring | gsub("\\s"; "")' <<<"$args")" || { werr "Для подтверждения впишите адрес $a"; return; }
      [[ "$a" != "${STALWART_ADMIN_USER,,}" ]] || { werr "$a — служебный ящик администратора Stalwart, его удалять нельзя"; return; }
      [[ -z "$(sh_gid "$a")" ]] || { werr "$a — общий ящик: удалите его в разделе «Общие ящики»"; return; }
      out=$(ASSUME_YES=1 mb_del "$a" </dev/null 2>&1) || { werr "$(bot_out 3 <<<"$out" | tr '\n' ' ')"; return; }
      web_epoch_set "$a" 2>/dev/null || true
      jq -cn --arg a "$a" '{ok: true, message: "Ящик \($a) удалён"}'; return ;;
    *) werr "Неизвестное действие"; return ;;
  esac
  if (( rc == 0 )); then
    out=$(strip_ansi <<<"$out")
    x=$(grep -m 1 '✔' <<<"$out" || grep -v '^[[:space:]]*$' <<<"$out" | tail -n 1)
    jq -cn --arg m "$(sed 's/^[[:space:]]*[✔›]*[[:space:]]*//' <<<"$x")" '{ok: true, message: $m}'
  else werr "$(bot_out 3 <<<"$out" | tr '\n' ' ')"; fi
}


# «Защита → Сеть и спам-листы»: hairpin NAT (сервер за роутером) и спам-листы.
# status — итог последней проверки (health по cron, каждые полчаса); check — проверить сейчас.
web_net() { # ARGS{op: status|check}
  local op nat=false hp="" hts=0 rts=0 rbl="" mt="" ip t
  op=$(jq -r '.op // "status" | tostring' <<<"$1")
  ip=$(public_ip)
  behind_nat && nat=true
  if [[ "$op" == check ]]; then
    t=$(mktemp) || { werr "Нет места на сервере"; return; }
    if [[ "$nat" == true ]]; then hairpin_state >"$t" & fi
    rbl=$(rbl_check "$ip"); wait
    hp=$(cat "$t" 2>/dev/null); rm -f "$t"
    [[ "$nat" != true || -z "$hp" ]] || printf '%s %s\n' "$hp" "$(date +%s)" >"$BASE_DIR/hairpin"
    [[ -z "$rbl" ]] || printf '%s\n' "$rbl" >"$BASE_DIR/rbl-last"
  fi
  [[ -r "$BASE_DIR/hairpin" ]] && read -r hp hts _ <"$BASE_DIR/hairpin"
  [[ "$hts" =~ ^[0-9]+$ ]] || hts=0
  if [[ -s "$BASE_DIR/rbl-last" ]]; then rbl=$(cat "$BASE_DIR/rbl-last"); rts=$(stat -c %Y "$BASE_DIR/rbl-last" 2>/dev/null || echo 0); fi
  [[ "$nat" == true ]] && mt=$(mikrotik_hairpin)
  jq -cn --argjson nat "$nat" --arg hp "$([[ "$nat" == true ]] && echo "$hp")" --argjson hts "$hts" --argjson rts "${rts:-0}" \
    --arg ip "$ip" --arg lip "$(local_ipv4)" --arg mt "$mt" --arg r "$rbl" \
    '{nat: $nat, hp: $hp, hts: $hts, rts: $rts, ip: $ip, lip: $lip, mt: $mt,
      rbl: ($r | split("\n") | map(select(length > 0) | split("\t") | {k: .[0], n: .[1], z: .[2], st: .[3], u: (.[4] // "")}))}'
}
