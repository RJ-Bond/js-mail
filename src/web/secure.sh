# ---- Вход на сайт: второй фактор (код из приложения), «Выйти на сайте везде», сессии администратора ----
# Второй фактор — стандартный TOTP (RFC 6238): Google Authenticator, Яндекс Ключ, 1Password и др.
# Файл на ящик (имя — хеш адреса): «секрет состояние последний_шаг резервные_коды».
# Состояние new — секрет выдан, ждёт подтверждения кодом; on — включён. Резервные коды — sha256 через запятую.
TOTP_DIR="$BASE_DIR/totp"
WEB_EPOCH="$BASE_DIR/web-epoch"   # ящик → время «Выйти на сайте везде»: входы до него недействительны
WEB_REVOKED="$BASE_DIR/web-revoked"   # ящик<TAB>время входа: один завершённый вход (кнопка «Выйти» у входа в профиле)
ADM_WEB_TTL=86400                 # вход администратора паролем на сайте — на сутки
totp_file() { printf '%s/%s' "$TOTP_DIR" "$(printf '%s' "${1,,}" | sha256sum | cut -c1-24)"; }
totp_line() { local f; f=$(totp_file "$1"); [[ -r "$f" ]] && head -n1 "$f"; }
totp_on() { [[ -d "$TOTP_DIR" ]] && compgen -G "$TOTP_DIR/*" >/dev/null || return 1; [[ "$(totp_line "$1" | cut -f2)" == on ]]; }
totp_save() { # ЯЩИК СТРОКА
  mkdir -p "$TOTP_DIR"; chmod 700 "$TOTP_DIR"
  local f; f=$(totp_file "$1")
  printf '%s\n' "$2" >"$f.tmp" && chmod 600 "$f.tmp" && mv -f "$f.tmp" "$f"
}
# Код для шага времени: HMAC-SHA1 секрета (base32) и номера шага, динамическое усечение до 6 цифр
totp_at() { # СЕКРЕТ ШАГ
  local key h o
  key=$(printf '%s' "$1" | base32 -d 2>/dev/null | od -An -tx1 -v | tr -d ' \n')
  [[ -n "$key" ]] || return 1
  # shellcheck disable=SC2059  # формат — байты шага \xNN
  h=$(printf "$(printf '%016x' "$2" | sed 's/../\\x&/g')" | openssl dgst -sha1 -mac HMAC -macopt "hexkey:$key" 2>/dev/null | awk '{print $NF}')
  [[ ${#h} -eq 40 ]] || return 1
  o=$(( 16#${h:39:1} ))
  printf '%06d\n' $(( (16#${h:o*2:8} & 0x7fffffff) % 1000000 ))
}
# Подходит ли код (шаг ±1, то есть ±30 с). Печатает шаг; уже использованный шаг второй раз не принимается
totp_match() { # СЕКРЕТ КОД ПОСЛЕДНИЙ_ШАГ
  local t d s
  [[ "$2" =~ ^[0-9]{6}$ ]] || return 1
  t=$(( $(date +%s) / 30 ))
  for d in 0 -1 1; do
    s=$(( t + d ))
    (( s > ${3:-0} )) || continue
    [[ "$(totp_at "$1" "$s")" == "$2" ]] && { echo "$s"; return 0; }
  done
  return 1
}
# Проверка при входе: код из приложения или резервный (одноразовый). 0 — подошёл
totp_verify() { # ЯЩИК КОД
  local l sec st last bk c s h
  l=$(totp_line "$1") || return 1
  IFS=$'\t' read -r sec st last bk <<<"$l"
  [[ "$st" == on ]] || return 1
  c=$(tr -d ' -' <<<"$2" | tr '[:upper:]' '[:lower:]')
  if s=$(totp_match "$sec" "$c" "${last:-0}"); then
    totp_save "$1" "$sec"$'\t'on$'\t'"$s"$'\t'"$bk"; return 0
  fi
  [[ "$c" =~ ^[a-z0-9]{8,12}$ && -n "$bk" ]] || return 1
  h=$(printf '%s' "$c" | sha256sum | cut -c1-64)
  [[ ",$bk," == *",$h,"* ]] || return 1
  bk=$(tr ',' '\n' <<<"$bk" | grep -vxF "$h" | paste -sd, -)
  totp_save "$1" "$sec"$'\t'on$'\t'"${last:-0}"$'\t'"$bk"
  printf '%s резервный код второго фактора: %s\n' "$(date -Is)" "${1,,}" >>"$BASE_DIR/web-logins.log"
}
# ---- Код из приложения перед опасным действием ----
# Открытую панель мог занять чужой человек: украденный вход, незаблокированный компьютер. Поэтому удаление, чужие пароли,
# отключение защиты и откат просят код ещё раз. Верный код действует 10 минут и только для этого входа.
STEP2_FILE="$BASE_DIR/step2-ok"   # отпечаток входа \t до какого времени
step2_need() { # ДЕЙСТВИЕ АРГУМЕНТЫ
  local op
  case "$1" in
    adm_pass|adm_userdel) return 0 ;;
    adm_mb|adm_bulk|adm_shared|adm_dadm|adm_restore|adm_sec)
      op=$(jq -r '.op // "" | tostring' <<<"$2")
      [[ " adm_mb:del adm_mb:tfa_off adm_mb:app_add adm_mb:fwd adm_bulk:del adm_shared:del adm_dadm:set adm_restore:start adm_sec:lock_off " == *" $1:$op "* ]] ;;
    adm_job) [[ "$(jq -r '.job // "" | tostring' <<<"$2")" =~ ^(selfrollback|rollback|reboot|wmrc|wmnc)$ ]] ;;
    adm_bot) [[ "$(jq -r '.p // "" | tostring' <<<"$2")" =~ ^(e/)?do:[0-9]+:(mbdel|mbren|mbpass|ncpass|rollback|selfrollback|reboot|wmrc|wmnc|restore)(:|$) ]] ;;
    adm_botwait) [[ "$(jq -r '.kind // "" | tostring' <<<"$2")" =~ ^(fwd|mbren)$ ]] ;;
    *) return 1 ;;
  esac
}
step2_ok() { # ЯЩИК ВХОД КОД — 0: можно; иначе ответ панели уже напечатан
  local k now
  # Второго фактора нет — спросить нечего (об этом говорит «Проверка безопасности»)
  [[ -n "$1" ]] && totp_on "$1" || return 0
  k=$(printf '%s' "$2" | sha256sum | cut -c1-24); now=$(date +%s)
  if [[ -r "$STEP2_FILE" ]] && awk -F'\t' -v k="$k" -v t="$now" '$1 == k && $2 > t { f = 1 } END { exit !f }' "$STEP2_FILE"; then return 0; fi
  if [[ -z "$3" ]]; then jq -cn '{error: "Подтвердите действие кодом из приложения", code2: true}'; return 1; fi
  if (( $(link_fails "s2:${1,,}") >= 5 )); then werr "Слишком много неверных кодов — попробуйте через час"; return 1; fi
  if ! totp_verify "$1" "${3:0:20}"; then
    link_fail_add "s2:${1,,}" "$1"
    (( $(link_fails "s2:${1,,}") < 5 )) || notify "$(mx_msg "🚨" "Пять неверных кодов в панели" "📮 $(h "$1")" "Кто-то открыл панель и пытается выполнить опасное действие. Если это не вы — смените пароль администратора и нажмите «Выйти везде» в «Профиле».")" >/dev/null 2>&1 || true
    jq -cn '{error: "Код не подошёл — введите свежий", code2: true, bad: true}'; return 1
  fi
  ( umask 077; { awk -F'\t' -v t="$now" '$2 > t' "$STEP2_FILE" 2>/dev/null; printf '%s\t%s\n' "$k" "$(( now + 600 ))"; } >"$STEP2_FILE.tmp" ) && mv -f "$STEP2_FILE.tmp" "$STEP2_FILE"
}
totp_left() { totp_line "$1" | cut -f4 | tr ',' '\n' | grep -c . || true; }
totp_off() { rm -f "$(totp_file "$1")"; }
# Ящик администратора (привязан в MAX к uid из MAX_ADMINS)
box_is_admin() { local x; x=$(mu_line_addr "$1" 2>/dev/null | cut -f1); [[ "$x" =~ ^[0-9]+$ && " $MAX_ADMINS " == *" $x "* ]]; }
web_epoch_get() { tsv_get "$WEB_EPOCH" 1 "${1,,}" 2>/dev/null | cut -f2; }
# Все входы ящика на сайте сброшены — уведомления о его письмах на прежних устройствах тоже
web_epoch_set() { tsv_set "$WEB_EPOCH" "${1,,}"$'\t'"$(date +%s)" 2>/dev/null || true; push_box_drop "${1:-}" 2>/dev/null || true; }
# Вход паролем на сайте ещё действует? (пароль не меняли, «выйти везде» не нажимали, у администратора — не старше суток)
web_sess_ok() { # ЯЩИК IAT
  web_sess_live "$1" "$2" || return 1
  ! box_is_admin "$1" || (( $(date +%s) - $2 <= ADM_WEB_TTL ))
}
# То же без суточного срока администратора — для уведомлений о письмах
web_sess_live() { # ЯЩИК IAT
  local pt ep
  pt=$(pass_ts_get "$1"); [[ "$pt" =~ ^[0-9]+$ ]] || pt=0
  ep=$(web_epoch_get "$1"); [[ "$ep" =~ ^[0-9]+$ ]] || ep=0
  (( pt <= $2 && ep <= $2 )) || return 1
  ! web_revoked "$1" "$2"
}
# Этот вход завершён отдельно? Время входа в журнале и в подписи входа может разойтись на секунду-две
web_revoked() { # ЯЩИК IAT
  [[ -s "$WEB_REVOKED" ]] || return 1
  awk -F'\t' -v a="${1,,}" -v t="$2" '$1 == a { d = $2 - t; if (d < 0) d = -d; if (d <= 3) f = 1 } END { exit !f }' "$WEB_REVOKED"
}
# Последние входы на сайт паролем этого ящика: из web-logins.log («время ip адрес»)
web_sess_list() { # ЯЩИК
  local ep a="${1,,}" ips
  ep=$(web_epoch_get "$a"); [[ "$ep" =~ ^[0-9]+$ ]] || ep=0
  ips=$(awk -v a="$a" 'NF == 3 && $3 == a { print $2 }' "$BASE_DIR/web-logins.log" 2>/dev/null | tail -n 10 | sort -u)
  # shellcheck disable=SC2086  # список IP — словами
  [[ -z "$ips" ]] || ip_org_fill $ips >/dev/null 2>&1 || true
  awk -v a="$a" 'NF == 3 && $3 == a { print $1 "\t" $2 }' "$BASE_DIR/web-logins.log" 2>/dev/null | tail -n 10 | tac \
    | while IFS=$'\t' read -r t i; do printf '%s\t%s\t%s\n' "$t" "$i" "$(ip_org_get "$i" 2>/dev/null)"; done \
    | jq -R -s --argjson ep "$ep" --argjson ttl "$(if box_is_admin "$a"; then echo "$ADM_WEB_TTL"; else echo 2592000; fi)" '
      [split("\n")[] | select(. != "") | split("\t") | {ts: .[0], ip: .[1], org: (.[2] // ""),
        ep: (.[0] | sub("[+-][0-9:]+$"; "Z") | try fromdateiso8601 catch 0)}
       | .live = (.ep >= $ep and (now - .ep) < $ttl) | .t = .ep | del(.ep)]' \
    | jq -c --argjson rv "$(awk -F'\t' -v a="$a" '$1 == a { print $2 }' "$WEB_REVOKED" 2>/dev/null | jq -s -c '.' 2>/dev/null || echo '[]')" \
      'map(. as $s | if $s.live and any($rv[]; (. - $s.t) | (if . < 0 then -. else . end) <= 3) then .live = false | .rev = true else . end)'
}
# Действия профиля: второй фактор и входы на сайт
web_secure() { # ДЕЙСТВИЕ ЯЩИК ARGS
  local act="$1" box="${2,,}" args="$3" op sec st c l bk codes i k
  [[ -n "$box" ]] || { werr "Нет ящика"; return; }
  case "$act" in
    my2fa)
      op=$(jq -r '.op // "st"' <<<"$args")
      l=$(totp_line "$box"); IFS=$'\t' read -r sec st _ bk <<<"$l"
      case "$op" in
        st) jq -cn --arg s "${st:-}" --argjson n "$(totp_left "$box")" --argjson a "$(box_is_admin "$box" && echo true || echo false)" \
              '{on: ($s == "on"), left: $n, admin: $a}' ;;
        new)
          [[ "$st" != on ]] || { werr "Второй фактор уже включён"; return; }
          sec=$(openssl rand 20 | base32 | tr -d '=\n')
          totp_save "$box" "$sec"$'\t'new$'\t'0$'\t'
          k="otpauth://totp/$(jq -rn --arg a "$MAIL_HOSTNAME:$box" '$a | @uri')?secret=$sec&issuer=$(jq -rn --arg a "$(brand_name "JS Mail $MAIL_DOMAIN")" '$a | @uri')&digits=6&period=30"
          jq -cn --arg s "$sec" --arg u "$k" --arg q "$(qr_svg "$k")" '{secret: $s, uri: $u, svg: $q}' ;;
        on)
          [[ "$st" == new && -n "$sec" ]] || { werr "Начните заново — секрет устарел"; return; }
          c=$(jq -r '.code // "" | gsub("\\s"; "")' <<<"$args")
          i=$(totp_match "$sec" "$c" 0) || { werr "Код не подошёл — проверьте время на телефоне и введите свежий"; return; }
          codes=""; bk=""
          for _ in 1 2 3 4 5 6 7 8; do
            k=$(openssl rand -hex 5)
            codes+="$k "; bk+="$(printf '%s' "$k" | sha256sum | cut -c1-64),"
          done
          totp_save "$box" "$sec"$'\t'on$'\t'"$i"$'\t'"${bk%,}"
          printf '%s второй фактор включён: %s\n' "$(date -Is)" "$box" >>"$BASE_DIR/web-logins.log"
          jq -cn --arg c "$codes" '{ok: true, codes: ($c | split(" ") | map(select(. != ""))), message: "Второй фактор включён"}' ;;
        off)
          [[ "$st" == on ]] || { totp_off "$box"; jq -cn '{ok: true}'; return; }
          c=$(jq -r '.code // ""' <<<"$args")
          totp_verify "$box" "$c" || { werr "Код не подошёл"; return; }
          totp_off "$box"
          printf '%s второй фактор выключен: %s\n' "$(date -Is)" "$box" >>"$BASE_DIR/web-logins.log"
          notify_info "$(mx_msg "🔓" "Второй фактор выключен" "📮 $(h "$(nolink "$box")")")" 2>/dev/null || true
          jq -cn '{ok: true, message: "Второй фактор выключен"}' ;;
        *) werr "Неизвестное действие" ;;
      esac ;;
    mywebsess)
      # «Это вы»: самый свежий действующий вход с адреса, откуда пришёл запрос
      jq -cn --argjson l "$(web_sess_list "$box")" --argjson a "$(box_is_admin "$box" && echo true || echo false)" --argjson t "$ADM_WEB_TTL" --arg rip "${WEB_RIP:-}" \
        '{list: ([$l | to_entries[] | .value + {me: ($rip != "" and .value.live and .value.ip == $rip
            and ([$l[:.key][] | select(.live and .ip == $rip)] | length) == 0)}]), admin: $a, ttl: (if $a then $t else 2592000 end)}' ;;
    mywebkill)
      # Завершить один вход на сайте (не этот браузер — для него есть «Выйти»)
      local t
      t=$(jq -r '.t // 0 | floor' <<<"$args" 2>/dev/null); [[ "$t" =~ ^[0-9]+$ ]] && (( t > 0 )) || { werr "Не указан вход"; return; }
      printf '%s\t%s\n' "${box,,}" "$t" >>"$WEB_REVOKED"
      # Старше 31 дня — уже недействительны сами, список не растёт
      awk -F'\t' -v n="$(( $(date +%s) - 2678400 ))" '$2 >= n' "$WEB_REVOKED" >"$WEB_REVOKED.tmp" 2>/dev/null && mv -f "$WEB_REVOKED.tmp" "$WEB_REVOKED"
      printf '%s выход на сайте (один вход %s): %s\n' "$(date -Is)" "$t" "$box" >>"$BASE_DIR/web-logins.log"
      jq -cn '{ok: true, message: "Вход завершён — на том устройстве нужно будет войти снова"}' ;;
    mywebout)
      # Все входы на сайте паролем — недействительны; этому браузеру hook.js выдаст новый вход (поле wl)
      web_epoch_set "$box"
      printf '%s выход на сайте везде: %s\n' "$(date -Is)" "$box" >>"$BASE_DIR/web-logins.log"
      jq -cn --arg b "$box" --arg w "${WEB_WBOX:-}" '{ok: true, message: "Все входы на сайте завершены"} + (if $w == $b then {wl: {b: $b}} else {} end)' ;;
    *) werr "Неизвестное действие" ;;
  esac
}

# «Мои устройства»: последний вход по каждому паролю устройства (журнал за 3 дня) и какими программами пишут.
# В журнале Stalwart номер ящика и номер пароля — числа, в JMAP — те же номера буквами (stid)
web_devs() { # ЯЩИК
  local id rows="" ip cc o geo info="" mu
  local -a dip=()
  id=$(mb_resolve "$1")
  [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  auth72_load
  rows=$(awk 'index($0, "\"Authenticated with app password\"") {
        l = ""; ip = ""; u = ""; p = ""
        if (match($0, /listenerId = "[^"]*"/)) l = substr($0, RSTART + 14, RLENGTH - 15)
        q = $0; gsub(/"([^"\\]|\\.)*"/, "\"\"", q)
        if (match(q, /remoteIp = [0-9A-Fa-f:.]+/)) ip = substr(q, RSTART + 11, RLENGTH - 11)
        if (match(q, /accountId = [0-9]+/)) u = substr(q, RSTART + 12, RLENGTH - 12)
        if (match(q, /, id = [0-9]+/)) p = substr(q, RSTART + 7, RLENGTH - 7)
        if (u == "" || p == "") next
        k = u "\t" p; if ($1 > T[k]) { T[k] = $1; R[k] = ip "\t" l }
      } END { for (k in T) print substr(T[k], 1, 19) "Z\t" k "\t" R[k] }' "$BASE_DIR/auth72.cache" 2>/dev/null \
    | jq -rRn --arg id "$id" "$JQ_STID"' inputs | split("\t") | select((.[1] | tonumber | stid) == $id) | .[2] |= (tonumber | stid) | [.[0], .[2], .[3], .[4]] | @tsv' 2>/dev/null) || rows=""
  mapfile -t dip < <(cut -f3 <<<"$rows" | awk 'NF && !s[$0]++' | while read -r ip; do ip_private "$ip" || echo "$ip"; done | head -n 12)
  if (( ${#dip[@]} )); then
    geo=$(geo_lookup "${dip[@]}"); ip_org_fill "${dip[@]}" || true
    for ip in "${dip[@]}"; do
      cc=""; o=""
      IFS=$'\t' read -r _ cc _ _ o < <(awk -F'\t' -v ip="$ip" '$1 == ip { print; exit }' <<<"$geo") || true
      [[ "$cc" != - ]] || cc=""; [[ -n "$o" && "$o" != - ]] || o=$(ip_org_get "$ip" || true)
      info+="$ip"$'\t'"$cc"$'\t'"$o"$'\n'
    done
  fi
  mu=$(mua_load "$1" 2>/dev/null) || mu='{}'
  jq -cn --arg r "$rows" --arg i "$info" --arg a "${1,,}" --argjson m "${mu:-{\}}" '
    def tab: split("\n") | map(select(length > 0) | split("\t"));
    ($i | tab | map({key: .[0], value: {cc: .[1], org: .[2]}}) | from_entries) as $I
    | {apps: ($r | tab | map({key: .[1], value: ({ts: (.[0] | fromdateiso8601? // 0), ip: .[2], via: (.[3] // "")} + ($I[.[2]] // {}))}) | from_entries),
       mua: [($m[$a].l // [])[] | select(.k != "web")]}'
}
# «Откуда входили за месяц» для владельца ящика: почтовые программы и сайт, по провайдерам.
# Источник — последний вход с каждого IP за 30 дней ($AUTH_IPS); провайдер — по обратной записи IP.
web_logmap() { # ЯЩИК
  local nm ip t org lmr="" tmp i=0
  nm=$(st_acc_list name,emailAddress | jq -r --arg a "${1,,}" 'select((.emailAddress // "" | ascii_downcase) == $a) | .name // empty' | head -n 1 | tr 'A-Z' 'a-z')
  [[ -n "$nm" && -r "$AUTH_IPS" ]] || { jq -cn '{list: [], n: 0}'; return; }
  tmp=$(mktemp -d) || { werr "Нет места на сервере"; return; }
  # Обратные записи — параллельно: до 40 адресов не ждут друг друга
  while IFS=$'\t' read -r ip t _; do
    [[ -n "$ip" ]] || continue
    i=$(( i + 1 )); printf '%s\t%s\n' "$ip" "$t" >"$tmp/$i.r"
    if ip_private "$ip"; then echo "локальная сеть" >"$tmp/$i.o"; else ( ip_org "$ip" >"$tmp/$i.o" 2>/dev/null ) & fi
  done < <(awk -F'\t' -v n="$nm" 'tolower($3) == n' "$AUTH_IPS" | sort -t$'\t' -k2,2r | head -n 40)
  wait
  for (( t = 1; t <= i; t++ )); do
    IFS=$'\t' read -r ip org <"$tmp/$t.r"
    lmr+="$ip"$'\t'"$(date -d "$org" +%s 2>/dev/null || echo 0)"$'\t'"$(head -n 1 "$tmp/$t.o" 2>/dev/null)"$'\n'
  done
  rm -rf "$tmp"
  jq -Rsc 'split("\n") | map(select(length > 0) | split("\t") | {ip: .[0], ts: (.[1] | tonumber? // 0), org: (.[2] // "")})
    | group_by(.org) | map({org: .[0].org, n: length, last: (map(.ts) | max), ips: (sort_by(-.ts) | map(.ip))}) | sort_by(-.last) | {list: ., n: (map(.n) | add // 0)}' <<<"$lmr"
}
