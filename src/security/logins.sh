# ---- Входы в ящики с нового места -------------------------------------------
LOGIN_STATE="$BASE_DIR/login-since"
KNOWN_LOGINS="$BASE_DIR/known-logins"
ip_private() {
  case "$1" in
    10.*|127.*|192.168.*|169.254.*|172.1[6-9].*|172.2[0-9].*|172.3[01].*|::1|[fF][cCdD]*|[fF][eE]80:*) return 0 ;;
    100.*) local o2="${1#100.}"; o2="${o2%%.*}"; (( o2 >= 64 && o2 <= 127 )) ;;
    *) return 1 ;;
  esac
}
# Сеть адреса: IPv4 /24, IPv6 /64
ip_net() { if [[ "$1" == *:* ]]; then cut -d: -f1-4 <<<"$1"; else cut -d. -f1-3 <<<"$1"; fi; }
# Провайдер по обратной записи: host-1-2.dynamic.mts.ru → mts.ru
ip_org() {
  local ptr
  ptr=$(dnsq +short -x "$1" 2>/dev/null | head -n 1)
  ptr="${ptr%.}"
  [[ -n "$ptr" && "$ptr" == *.* ]] || return 0
  zone_guess "${ptr,,}"
}
listener_name() {
  case "$1" in
    imap*) echo "почтовая программа (IMAP)" ;; submission*|smtp*) echo "отправка писем (SMTP)" ;;
    pop3*) echo "почтовая программа (POP3)" ;; http*|jmap*) echo "веб / JMAP" ;; sieve*) echo "фильтры (Sieve)" ;;
    *) echo "${1:-?}" ;;
  esac
}

# Последний вход в ящик. Строка: имя входа (адрес или часть до @; «адрес#app» — мини-приложение,
# «адрес#web» — сайт) \t время UTC \t протокол \t IP. Хранится только самый поздний вход каждого имени.
SEEN_FILE="$BASE_DIR/last-seen"
seen_merge() { # на stdin строки журнала Stalwart; строки «=ключ\tвремя\tпротокол\tIP» добавляются как есть
  {
    flock -w 5 8 || return 0
    { [[ -r "$SEEN_FILE" ]] && cat "$SEEN_FILE"
      awk '/^=/ { print substr($0, 2); next }
        /\(auth\.success\)/ {
          if (index($0, "API key")) next
          an = ""; ip = ""; l = ""
          if (match($0, /accountName = "[^"]*"/)) an = tolower(substr($0, RSTART + 15, RLENGTH - 16))
          if (an == "" || an == "admin") next
          if (match($0, /remoteIp = [0-9A-Fa-f:.]+/)) ip = substr($0, RSTART + 11, RLENGTH - 11)
          if (match($0, /listenerId = "[^"]*"/)) l = substr($0, RSTART + 14, RLENGTH - 15)
          print an "\t" substr($1, 1, 19) "Z\t" l "\t" ip
        }'
    } | awk -F'\t' 'NF >= 2 && $2 ~ /^[0-9]{4}-/ && $2 > T[$1] { T[$1] = $2; R[$1] = $0 } END { for (k in R) print R[k] }' >"$SEEN_FILE.tmp" \
      && mv -f "$SEEN_FILE.tmp" "$SEEN_FILE"
  } 8>"$SEEN_FILE.lock"
}
seen_mark() { # АДРЕС app|web — вход в мини-приложение или на сайт
  [[ -n "$1" ]] || return 0
  # Не чаще раза в минуту: отметка переписывает весь список
  local mf="$BASE_DIR/cache/seen-${1//[^a-zA-Z0-9@._-]/_}-$2" mt=0
  [[ -r "$mf" ]] && read -r mt <"$mf"
  [[ "$mt" =~ ^[0-9]+$ ]] && (( EPOCHSECONDS - mt < 60 && EPOCHSECONDS >= mt )) && return 0
  { mkdir -p "${mf%/*}" && printf '%s\n' "$EPOCHSECONDS" >"$mf"; } 2>/dev/null || true
  printf '=%s#%s\t%s\t%s\t\n' "${1,,}" "$2" "$(date -u +%FT%TZ)" "$2" | seen_merge
}
JQ_SEENS='def seens: split("\n") | map(select(length > 0) | split("\t") | {k: .[0], ts: (.[1] | fromdateiso8601? // 0), via: (.[2] // ""), ip: (.[3] // "")});'
seen_all() { # все входы JSON-массивом [{k, ts, via, ip}]
  if [[ -r "$SEEN_FILE" ]]; then
    jq -Rsc "$JQ_SEENS"' seens' "$SEEN_FILE" 2>/dev/null || echo '[]'
  else echo '[]'; fi
}
# jq: последний вход для адреса — {mail: {ts, via, ip} | null, app: ts, web: ts}
JQ_SEEN='def seen($s; $a): ($a | ascii_downcase) as $x | ($x | split("@")[0]) as $n
  | {mail: ([$s[] | select(.k == $x or .k == $n)] | max_by(.ts)), app: ([$s[] | select(.k == ($x + "#app"))][0].ts // 0),
     web: ([$s[] | select(.k == ($x + "#web"))][0].ts // 0)};'

# ---- Почтовая программа подбирала настройки -----------------------------------
# Thunderbird и другие программы при автоподборе стучатся на 587/465 «не тем» способом (TLS вместо
# STARTTLS и наоборот). Stalwart видит неверную команду и банит IP как сканер портов — после этого
# программа не может ни отправить, ни получить почту. Если с этого IP недавно (30 дней) был успешный
# вход в ящик — бан снимается сам; если входов не было, но бан — на портах почтовых программ,
# в «Защите» он подписан понятно, а в MAX приходит кнопка «Разблокировать».
AUTH_IPS="$BASE_DIR/auth-ips"   # IP \t время входа (ISO, UTC) \t ящик — последний вход с каждого IP
SCAN_BANS="$BASE_DIR/scan-bans" # время (epoch) \t IP \t auto|probe|scan \t ящик \t порт — разобранные баны
auth_ips_merge() { # stdin: строки журнала Stalwart
  local cut
  cut=$(date -u -d '-30 days' +%FT%TZ)
  {
    flock -w 5 8 || return 0
    { [[ -r "$AUTH_IPS" ]] && cat "$AUTH_IPS"
      awk '/\(auth\.success\)/ {
          if (index($0, "API key")) next
          an = ""; ip = ""
          if (match($0, /accountName = "[^"]*"/)) an = tolower(substr($0, RSTART + 15, RLENGTH - 16))
          if (an == "" || an == "admin") next
          if (match($0, /remoteIp = [0-9A-Fa-f:.]+/)) ip = substr($0, RSTART + 11, RLENGTH - 11)
          if (ip != "") print ip "\t" substr($1, 1, 19) "Z\t" an
        }'
    } | awk -F'\t' -v c="$cut" 'NF >= 2 && $2 >= c && $2 > T[$1] { T[$1] = $2; R[$1] = $0 } END { for (k in R) print R[k] }' >"$AUTH_IPS.tmp" \
      && chmod 600 "$AUTH_IPS.tmp" && mv -f "$AUTH_IPS.tmp" "$AUTH_IPS"
  } 8>"$AUTH_IPS.lock"
}
# Порт почтовой программы: отправка (587/465) и получение (993/995/143/110), но не 25 — туда ходят серверы
scan_port_client() { case "$1" in submission|submissions|imap|imaps|pop3|pop3s) return 0 ;; *) return 1 ;; esac; }
scan_unban() { # $1 — свежие строки security.scan-ban из журнала (пусто — проверить только при первом запуске)
  local new="$1" bans id ip cut acct lst port k cls nprobe=0 today
  if ! st_has_auth; then return 0; fi
  # Первый запуск: разобрать баны за неделю, чтобы снять и те, что случились до обновления
  [[ -f "$SCAN_BANS" ]] || { new=$(docker logs --since 168h stalwart-mail 2>&1 | grep -F '(security.scan-ban)' || true); : >"$SCAN_BANS"; chmod 600 "$SCAN_BANS"; }
  [[ -n "$new" ]] || return 0
  bans=$(st_cli query blockedip --fields id,address,reason --json 2>/dev/null \
    | jq -r 'select(.reason == "portScanning" and (.address // "" | contains("/") | not)) | "\(.id)\t\(.address)"' 2>/dev/null) || return 0
  [[ -n "$bans" ]] || return 0
  cut=$(date -u -d '-30 days' +%FT%TZ); today=$(date +%s)
  nprobe=$(awk -F'\t' -v t="$(( today - 86400 ))" '$1 >= t && $3 == "probe"' "$SCAN_BANS" | wc -l)
  while IFS=$'\t' read -r id ip; do
    [[ -n "$ip" ]] || continue
    # Строка бана этого IP: на каком порту и за что
    k=$(grep -E "remoteIp = ${ip//./\\.}([, ]|\$)" <<<"$new" | tail -n 1)
    [[ -n "$k" ]] || continue
    lst=$(log_field listenerId "$k"); port=$(sed -n 's/.*localPort = \([0-9]*\).*/\1/p' <<<"$k" | head -n 1)
    # Уже разбирали этот бан — не повторять
    awk -F'\t' -v i="$ip" -v t="$(( today - 7 * 86400 ))" '$2 == i && $1 >= t { f = 1 } END { exit !f }' "$SCAN_BANS" && continue
    acct=$(awk -F'\t' -v i="$ip" -v c="$cut" '$1 == i && $2 >= c { print $3; exit }' "$AUTH_IPS" 2>/dev/null)
    if [[ -n "$acct" ]]; then
      st_cli delete blockedip --ids "$id" >/dev/null 2>&1 || continue
      st_bl_reload
      cls=auto
      max_send "$(mx_msg "🛡" "Снята блокировка своего IP" "🌍 IP <code>$ip</code> · порт ${port:-?}" \
        "Почтовая программа подбирала настройки, и Stalwart принял её за сканер портов." \
        "С этого IP недавно входили в ящик <b>$(h "$acct")</b> — значит, это свои. Почта с него снова работает.")" \
        "$(kb "$(kb_row "🚫 Заблокировать снова|ask:block:$ip")")" >/dev/null 2>&1 || true
    elif scan_port_client "$lst"; then
      cls=probe
      # Входов не было: решает администратор. Не больше трёх сообщений в сутки — сканеров много
      if (( nprobe < 3 )); then
        nprobe=$(( nprobe + 1 ))
        max_send "$(mx_msg "🛡" "Заблокирован IP — возможно, почтовая программа" "🌍 IP <code>$ip</code> · порт ${port:-?} ($(listener_name "$lst"))" \
          "Так бывает, когда Thunderbird или другая программа подбирает настройки: Stalwart принимает это за сканирование портов." \
          "Если это вы или ваш пользователь — разблокируйте. Иначе ничего делать не нужно: блокировка снимется сама через неделю.")" \
          "$(kb "$(kb_row "🔓 Разблокировать|e/unban:$ip")")" >/dev/null 2>&1 || true
      fi
    else cls=scan
    fi
    printf '%s\t%s\t%s\t%s\t%s\n' "$today" "$ip" "$cls" "${acct:-}" "${port:-}" >>"$SCAN_BANS"
  done <<<"$bans"
  # Храним месяц
  if (( $(wc -l <"$SCAN_BANS") > 300 )); then
    awk -F'\t' -v t="$(( today - 30 * 86400 ))" '$1 >= t' "$SCAN_BANS" >"$SCAN_BANS.tmp" && mv -f "$SCAN_BANS.tmp" "$SCAN_BANS"
  fi
  return 0
}

# ---- Страна входа ------------------------------------------------------------------
# Страна по IP — из базы на сервере (security/geo.sh). Пока её нет — из DNS-сервиса Team Cymru (без ключей и внешних API) и запоминается на месяц по сети /24 (IPv6 — по префиксу).
# Наружу уходит только сеть (IPv4 — /24, IPv6 — /48), а не полный адрес человека.
# Почтовая программа (IMAP, POP3, SMTP) с нового места не тревожит, а вот с новой СТРАНЫ — да: утёкший пароль чаще всего всплывает именно так.
# Тревога один раз на страну для ящика; общий список «доверенных стран» (VPN, поездки) — файл trusted-countries, кнопка «Доверять» в тревоге.
IP_CC_CACHE="$BASE_DIR/ip-cc"
TRUSTED_CC="$BASE_DIR/trusted-countries"
ip_country() { # IP → код страны (пусто, если не узнали)
  local ip="$1" net cc q r now
  cc=$(geo_lookup "$ip" | cut -f2)
  if [[ "$cc" =~ ^[A-Z]{2}$ ]]; then printf '%s' "$cc"; return 0; fi
  now=$(date +%s); net=$(ip_net "$ip")
  cc=$(awk -F'\t' -v n="$net" -v t="$(( now - 30 * 86400 ))" '$1 == n && $3 >= t { c = $2 } END { print c }' "$IP_CC_CACHE" 2>/dev/null || true)
  if [[ "$cc" =~ ^[A-Z]{2}$ ]]; then printf '%s' "$cc"; return 0; fi
  if [[ "$ip" == *:* ]]; then
    command -v python3 >/dev/null 2>&1 || return 0
    q=$(python3 -c 'import ipaddress,sys; print(".".join(reversed(ipaddress.ip_address(sys.argv[1]).exploded.replace(":","")[:12])))' "$ip" 2>/dev/null) || return 0
    q="$q.origin6.asn.cymru.com"
  else
    [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 0
    q="$(awk -F. '{ print "0." $3 "." $2 "." $1 }' <<<"$ip").origin.asn.cymru.com"
  fi
  r=$(dnsq +short TXT "$q" 2>/dev/null | head -n 1 || true)
  cc=$(awk -F'|' '{ gsub(/[" \t]/, "", $3); print $3 }' <<<"$r")
  [[ "$cc" =~ ^[A-Z]{2}$ ]] || return 0
  printf '%s\t%s\t%s\n' "$net" "$cc" "$now" >>"$IP_CC_CACHE" 2>/dev/null && chmod 600 "$IP_CC_CACHE" 2>/dev/null || true
  if [[ -r "$IP_CC_CACHE" ]] && (( $(wc -l <"$IP_CC_CACHE") > 2000 )); then
    awk -F'\t' -v t="$(( now - 30 * 86400 ))" '$3 >= t' "$IP_CC_CACHE" >"$IP_CC_CACHE.tmp" && mv -f "$IP_CC_CACHE.tmp" "$IP_CC_CACHE"
  fi
  printf '%s' "$cc"
}
cc_flag() { # RU → флаг-эмодзи (если локаль не позволяет — пусто)
  local a b ha hb out
  [[ "$1" =~ ^[A-Z]{2}$ ]] || return 0
  a=$(printf '%d' "'${1:0:1}"); b=$(printf '%d' "'${1:1:1}")
  printf -v ha '%08x' $(( 0x1F1E6 + a - 65 )); printf -v hb '%08x' $(( 0x1F1E6 + b - 65 ))
  out=$(LC_ALL=C.UTF-8 printf "\\U$ha\\U$hb" 2>/dev/null) || return 0
  [[ "$out" != *'\U'* ]] && printf '%s' "$out"
  return 0
}
cc_name() { # RU → Россия
  case "$1" in
    RU) echo "Россия" ;; UA) echo "Украина" ;; BY) echo "Беларусь" ;; KZ) echo "Казахстан" ;; US) echo "США" ;; DE) echo "Германия" ;;
    NL) echo "Нидерланды" ;; FR) echo "Франция" ;; GB) echo "Великобритания" ;; FI) echo "Финляндия" ;; PL) echo "Польша" ;; TR) echo "Турция" ;;
    CN) echo "Китай" ;; HK) echo "Гонконг" ;; SG) echo "Сингапур" ;; JP) echo "Япония" ;; IN) echo "Индия" ;; BR) echo "Бразилия" ;;
    AM) echo "Армения" ;; GE) echo "Грузия" ;; AZ) echo "Азербайджан" ;; UZ) echo "Узбекистан" ;; AE) echo "ОАЭ" ;; SE) echo "Швеция" ;;
    CH) echo "Швейцария" ;; AT) echo "Австрия" ;; CZ) echo "Чехия" ;; LT) echo "Литва" ;; LV) echo "Латвия" ;; EE) echo "Эстония" ;;
    IT) echo "Италия" ;; ES) echo "Испания" ;; CA) echo "Канада" ;; RO) echo "Румыния" ;; BG) echo "Болгария" ;; MD) echo "Молдова" ;;
    SA) echo "Саудовская Аравия" ;; IL) echo "Израиль" ;; EG) echo "Египет" ;; TH) echo "Таиланд" ;; VN) echo "Вьетнам" ;; ID) echo "Индонезия" ;;
    KR) echo "Южная Корея" ;; TW) echo "Тайвань" ;; IR) echo "Иран" ;; KG) echo "Киргизия" ;; TJ) echo "Таджикистан" ;; TM) echo "Туркмения" ;;
    RS) echo "Сербия" ;; ME) echo "Черногория" ;; CY) echo "Кипр" ;; GR) echo "Греция" ;; PT) echo "Португалия" ;; BE) echo "Бельгия" ;;
    LU) echo "Люксембург" ;; IE) echo "Ирландия" ;; DK) echo "Дания" ;; NO) echo "Норвегия" ;; IS) echo "Исландия" ;; HU) echo "Венгрия" ;;
    SK) echo "Словакия" ;; SI) echo "Словения" ;; HR) echo "Хорватия" ;; MX) echo "Мексика" ;; AR) echo "Аргентина" ;; AU) echo "Австралия" ;;
    NZ) echo "Новая Зеландия" ;; ZA) echo "ЮАР" ;; MN) echo "Монголия" ;; MY) echo "Малайзия" ;; PH) echo "Филиппины" ;; PK) echo "Пакистан" ;;
    *) echo "$1" ;;
  esac
}
cc_trusted() { [[ -r "$TRUSTED_CC" ]] && grep -qxF -- "$1" "$TRUSTED_CC"; }
cc_trust() { # КОД — доверять стране для всех ящиков
  [[ "$1" =~ ^[A-Z]{2}$ ]] || return 1
  cc_trusted "$1" && return 0
  printf '%s\n' "$1" >>"$TRUSTED_CC"; chmod 600 "$TRUSTED_CC"
}
# ЯЩИК IP → код страны, если это новая страна для ящика, у которого уже есть известные; иначе пусто.
# У ящика без списка стран сначала собирается список по сетям, откуда в него уже входили (до этого входа).
cc_new_for() {
  local acct="$1" ip="$2" cc n c
  cc=$(ip_country "$ip"); [[ -n "$cc" ]] || return 0
  grep -qxF -- "$acct cc:$cc" "$KNOWN_LOGINS" && return 0
  _cc_has() { awk -v p="$acct cc:" 'index($0, p) == 1 { f = 1 } END { exit !f }' "$KNOWN_LOGINS"; }
  if ! _cc_has; then
    while read -r n; do
      [[ "$n" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || continue
      c=$(ip_country "$n.1") || true
      [[ -n "$c" ]] && ! grep -qxF -- "$acct cc:$c" "$KNOWN_LOGINS" && echo "$acct cc:$c" >>"$KNOWN_LOGINS" || true
    done < <(awk -v p="$acct net:" 'index($0, p) == 1 { print substr($0, length(p) + 1) }' "$KNOWN_LOGINS" | head -n 12)
    grep -qxF -- "$acct cc:$cc" "$KNOWN_LOGINS" && return 0
    if ! _cc_has; then echo "$acct cc:$cc" >>"$KNOWN_LOGINS"; return 0; fi   # начальный список не собрался — запомнить эту страну без тревоги
  fi
  echo "$acct cc:$cc" >>"$KNOWN_LOGINS"
  cc_trusted "$cc" && return 0
  printf '%s' "$cc"
}

# ---- Ступенчатые баны за подбор паролей ---------------------------------------
# Stalwart банит IP за неверные пароли на фиксированный срок, а здесь срок растёт с повторами (за 30 дней):
#   чужой IP:  1-й бан 30 минут, 2-й — сутки, 3-й и дальше — неделя
#   знакомый IP (с него за 30 дней входили в ящик: телефон, почтовая программа): 15 минут, сутки — лишь с 4-го бана
# Случайная опечатка стоит недорого, а настойчивый адрес быстро получает длинный срок.
AUTH_BANS="$BASE_DIR/auth-bans"   # время (epoch) \t IP \t срок (сек) \t бан до (epoch) — разобранные баны
BAN_BASE=1800                      # срок бана, который выдаёт сам Stalwart
ban_tiers_apply() { # порог Stalwart: 5 ошибок за 10 минут → бан на 30 минут (один раз на сервер)
  local st="$BASE_DIR/ban-tiers-v"
  [[ "$(cat "$st" 2>/dev/null)" == 1 ]] && return 0
  if st_cli update security --field 'authBanRate={"count":5,"period":600000}' --field authBanPeriod=$(( BAN_BASE * 1000 )) >/dev/null 2>&1; then
    echo 1 >"$st"
  fi
  return 0
}
auth_ban_tiers() {
  local rows id ip exp now n known dur until stamp="$BASE_DIR/ban-tiers-run" cut
  st_has_auth || return 0
  now=$(date +%s)
  # Не чаще раза в две минуты: каждый запрос к Stalwart — это запуск контейнера
  [[ -f "$stamp" && $(( now - $(stat -c %Y "$stamp" 2>/dev/null || echo 0) )) -lt 120 ]] && return 0
  touch "$stamp"
  ban_tiers_apply
  rows=$(st_cli query blockedip --fields id,address,reason,expiresAt --json 2>/dev/null \
    | jq -r 'select(.reason == "authFailure" and (.address // "" | contains("/") | not) and .expiresAt)
        | "\(.id)\t\(.address)\t\(.expiresAt | fromdateiso8601)"' 2>/dev/null) || return 0
  [[ -n "$rows" ]] || return 0
  touch "$AUTH_BANS"; chmod 600 "$AUTH_BANS"
  cut=$(date -u -d '-30 days' +%FT%TZ)
  while IFS=$'\t' read -r id ip exp; do
    [[ -n "$id" && -n "$ip" && "$exp" =~ ^[0-9]+$ ]] || continue
    # Этот бан уже разобран (или мы сами его продлили)
    awk -F'\t' -v i="$ip" -v e="$exp" '$2 == i && $4 >= e - 90 { f = 1 } END { exit !f }' "$AUTH_BANS" && continue
    n=$(awk -F'\t' -v i="$ip" -v t="$(( now - 30 * 86400 ))" '$2 == i && $1 >= t' "$AUTH_BANS" | wc -l)
    known=$(awk -F'\t' -v i="$ip" -v c="$cut" '$1 == i && $2 >= c { print 1; exit }' "$AUTH_IPS" 2>/dev/null)
    if [[ -n "$known" ]]; then
      if (( n >= 3 )); then dur=86400; else dur=900; fi
    elif (( n == 0 )); then dur=$BAN_BASE
    elif (( n == 1 )); then dur=86400
    else dur=604800
    fi
    until=$(( exp - BAN_BASE + dur ))
    if (( until != exp )); then
      st_cli delete blockedip --ids "$id" >/dev/null 2>&1 || continue
      if (( until > now )); then
        if ! st_cli create blockedip --field address="$ip" --field reason=authFailure \
            --field expiresAt="$(date -u -d "@$until" +%Y-%m-%dT%H:%M:%SZ)" >/dev/null 2>&1; then
          # Не вышло — вернуть бан как был
          st_cli create blockedip --field address="$ip" --field reason=authFailure \
            --field expiresAt="$(date -u -d "@$exp" +%Y-%m-%dT%H:%M:%SZ)" >/dev/null 2>&1 || true
          until=$exp
        fi
      fi
      st_bl_reload
    fi
    printf '%s\t%s\t%s\t%s\n' "$now" "$ip" "$dur" "$until" >>"$AUTH_BANS"
  done <<<"$rows"
  if (( $(wc -l <"$AUTH_BANS") > 500 )); then
    awk -F'\t' -v t="$(( now - 30 * 86400 ))" '$1 >= t' "$AUTH_BANS" >"$AUTH_BANS.tmp" && mv -f "$AUTH_BANS.tmp" "$AUTH_BANS"
  fi
  return 0
}

# Неудачные входы и отказ «чужой адрес в поле «От»» Stalwart по умолчанию в журнал не пишет — включаем запись этих двух
# событий (адреса и имя входа, без пароля).
# Один раз на сервер; не вышло — повтор через час
st_log_failed() {
  local st="$BASE_DIR/log-failed-v" now have e evnew=0; now=$(date +%s)
  [[ "$(cat "$st" 2>/dev/null)" != 2 ]] || return 0
  (( now - $(stat -c %Y "$st" 2>/dev/null || echo 0) >= 3600 )) || return 0
  st_has_auth || return 0
  echo 0 >"$st"
  have=$(st_cli query eventtracinglevel --json 2>/dev/null | jq -r '.event // empty' 2>/dev/null) || have=""
  for e in auth.failed smtp.mail-from-unauthorized; do
    ! grep -qxF "$e" <<<"$have" || continue
    st_cli create eventtracinglevel --field event="$e" --field level=info >/dev/null 2>&1 || return 0
    evnew=1
  done
  (( ! evnew )) || st_reload || return 0
  echo 2 >"$st"
}
login_scan() {
  local since now lines l acct ip lst net org first=0 key email ccnew cc
  local -a alerts=()
  container_running stalwart-mail || return 0
  ( geo_update; st_log_failed ) </dev/null >/dev/null 2>&1 &
  exec 7>"$LOGIN_STATE.lock"
  flock -n 7 || return 0
  geo_rebase || true
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  since=$(cat "$LOGIN_STATE" 2>/dev/null || true)
  echo "$now" >"$LOGIN_STATE"
  [[ -f "$KNOWN_LOGINS" ]] || { first=1; touch "$KNOWN_LOGINS"; chmod 600 "$KNOWN_LOGINS"; }
  [[ -n "$since" ]] || since=$(date -u -d '-7 days' +%Y-%m-%dT%H:%M:%SZ)
  [[ -s "$SEEN_FILE" ]] || docker logs --since 720h stalwart-mail 2>&1 | grep -F '(auth.success)' | seen_merge || true
  lines=$(docker logs --since "$since" stalwart-mail 2>&1 | grep -F -e '(auth.success)' -e '(security.scan-ban)' || true)
  # Бан за «сканирование» у своей почтовой программы — снять (входы учитываются раньше бана)
  [[ -s "$AUTH_IPS" ]] || docker logs --since 720h stalwart-mail 2>&1 | grep -F '(auth.success)' | auth_ips_merge || true
  auth_ips_merge <<<"$lines" || true
  ( scan_unban "$(grep -F '(security.scan-ban)' <<<"$lines")" ) || true
  ( auth_ban_tiers ) || true
  ( f2b_tiers_apply ) || true
  lines=$(grep -F '(auth.success)' <<<"$lines" || true)
  [[ -n "$lines" ]] || return 0
  seen_merge <<<"$lines" || true
  while IFS= read -r l; do
    acct=$(log_field accountName "$l")
    ip=$(sed -n 's/.*[ ,]remoteIp = \([0-9A-Fa-f:.]*\).*/\1/p' <<<"$l" | head -n 1)
    lst=$(log_field listenerId "$l")
    [[ -n "$acct" && -n "$ip" ]] || continue
    ip_private "$ip" && continue
    net=$(ip_net "$ip")
    grep -qxF -- "$acct net:$net" "$KNOWN_LOGINS" && continue
    org=$(ip_org "$ip")
    # Почтовая программа с НОВОЙ СТРАНЫ — тревога (по новой сети и провайдеру — нет): страна проверяется до записи сети
    ccnew=""
    if scan_port_client "$lst" && (( ! first )); then ccnew=$(cc_new_for "$acct" "$ip") || ccnew=""; fi
    echo "$acct net:$net" >>"$KNOWN_LOGINS"
    if [[ -n "$org" ]]; then
      if grep -qxF -- "$acct org:$org" "$KNOWN_LOGINS"; then [[ -n "$ccnew" ]] || continue
      else echo "$acct org:$org" >>"$KNOWN_LOGINS"; fi
    fi
    (( first )) && continue
    printf '%s\t%s\t%s\t%s\n' "$(date +%s)" "$acct" "$ip" "$org" >>"$BASE_DIR/new-logins.log"
    # Почтовая программа (IMAP, POP3, SMTP) с верным паролем из знакомой страны — не тревога: в журнал и панель попадает, а в бот и на почту — нет
    if scan_port_client "$lst"; then [[ -n "$ccnew" ]] || continue; fi
    key="$acct $ip"
    [[ " ${alerts[*]} " == *"|$key|"* ]] && continue
    alerts+=("|$key|$lst|$org|$ccnew")
  done <<<"$lines"
  if [[ -r "$BASE_DIR/new-logins.log" ]] && (( $(wc -l <"$BASE_DIR/new-logins.log") > 500 )); then
    tail -n 200 "$BASE_DIR/new-logins.log" >"$BASE_DIR/new-logins.log.tmp" && mv -f "$BASE_DIR/new-logins.log.tmp" "$BASE_DIR/new-logins.log"
  fi
  (( ${#alerts[@]} > 0 )) || return 0
  local acc_map a
  acc_map=$(st_cli query account --fields name,emailAddress --json 2>/dev/null | jq -r '"\(.name)\t\(.emailAddress // "")"' 2>/dev/null || true)
  for a in "${alerts[@]:0:5}"; do
    IFS='|' read -r _ key lst org cc <<<"$a"
    acct="${key% *}"; ip="${key#* }"
    email=$(awk -F'\t' -v n="$acct" '$1 == n { print $2; exit }' <<<"$acc_map")
    if [[ -n "$cc" ]]; then
      max_send "$(mx_msg "🌍" "Вход из новой страны" "📮 <b>$(h "${email:-$acct}")</b>" \
        "🏳️ $(cc_flag "$cc") $(h "$(cc_name "$cc")")  ·  IP <code>$ip</code>${org:+ · $(h "$org")}" "🔌 $(listener_name "$lst")" "$(geo_hint "$ip")" "" \
        "С этим ящиком из этой страны ещё не входили. Едете или сидите через VPN — нажмите «Это я», больше напоминать не буду." \
        "Если это не вы — заблокируйте IP и смените пароль ящика.")" \
        "$(kb "$(kb_row "🚫 Заблокировать IP|ask:block:$ip" "🔐 Новый пароль|ask:mbpass:${email:-$acct}")" "$(kb_row "✅ Это я|okl:${email:-$acct}:$ip" "🌍 Доверять стране|tcc:$cc")")" >/dev/null || true
    else
    max_send "$(mx_msg "🔐" "Вход в ящик с нового места" "📮 <b>$(h "${email:-$acct}")</b>" \
      "🌍 IP <code>$ip</code>${org:+ · $(h "$org")}" "🔌 $(listener_name "$lst")" "" \
      "Если это не вы или ваши программы — заблокируйте IP и смените пароль ящика.")" \
      "$(kb "$(kb_row "🚫 Заблокировать IP|ask:block:$ip" "🔐 Новый пароль|ask:mbpass:${email:-$acct}")" "$(kb_row "✅ Это я|okl:${email:-$acct}:$ip")")" >/dev/null || true
    fi
    # Владельцу — письмом во «Входящие» и копией на подтверждённый запасной адрес: работает и без MAX
    [[ -n "$email" ]] && ( lc_notify "$email" "$ip" "$org" "$lst" ) >/dev/null 2>&1
  done
  return 0
}

# ---------- «Это вы?» после входа с нового места — для владельца ящика, без MAX
# Файл: КОД<TAB>КОГДА<TAB>ЯЩИК<TAB>IP<TAB>ОРГАНИЗАЦИЯ<TAB>ПРОГРАММА<TAB>new|ok|no; код живёт 14 дней
LC_FILE="$BASE_DIR/login-confirm"
lc_new() { # ЯЩИК IP ОРГ ПРОГРАММА → код
  local c t; t=$(date +%s)
  c=$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')
  touch "$LC_FILE"; chmod 600 "$LC_FILE"
  { awk -F'\t' -v t=$(( t - 14 * 86400 )) '$2 >= t' "$LC_FILE"
    printf '%s\t%s\t%s\t%s\t%s\t%s\tnew\n' "$c" "$t" "${1,,}" "$2" "${3//$'\t'/ }" "${4//$'\t'/ }"; } >"$LC_FILE.tmp" && mv -f "$LC_FILE.tmp" "$LC_FILE"
  chmod 600 "$LC_FILE"
  echo "$c"
}
lc_line() { [[ "$1" =~ ^[0-9a-f]{24}$ && -r "$LC_FILE" ]] && awk -F'\t' -v c="$1" -v t=$(( $(date +%s) - 14 * 86400 )) '$1 == c && $2 >= t' "$LC_FILE" | head -n 1 | grep .; }
lc_set() { # КОД СОСТОЯНИЕ
  awk -F'\t' -v OFS='\t' -v c="$1" -v s="$2" '$1 == c { $7 = s } { print }' "$LC_FILE" >"$LC_FILE.tmp" && mv -f "$LC_FILE.tmp" "$LC_FILE"; chmod 600 "$LC_FILE"
}
lc_json() { # СТРОКА → {c, ts, a, ip, org, ln — откуда вошли, st}
  jq -cn --arg l "$1" --arg ln "$(listener_name "$(cut -f6 <<<"$1")")" '$l | split("\t") | {c: .[0], ts: (.[1] | tonumber? // 0), a: .[2], ip: .[3], org: .[4], ln: $ln, st: .[6]}'
}
lc_pending() { # ЯЩИК → [неподтверждённые входы за 14 дней]
  [[ -r "$LC_FILE" ]] || { echo '[]'; return; }
  awk -F'\t' -v a="${1,,}" -v t=$(( $(date +%s) - 14 * 86400 )) '$3 == a && $2 >= t && $7 == "new"' "$LC_FILE" | tail -n 5 \
    | while IFS= read -r l; do lc_json "$l"; done | jq -sc 'reverse'
}
lc_notify() { # ЯЩИК IP ОРГ ПРОГРАММА
  local a="${1,,}" ip="$2" org="$3" lst="$4" id c ok="" no="" text subj ad
  id=$(mb_resolve "$a"); [[ -n "$id" ]] || return 0
  c=$(lc_new "$a" "$ip" "$org" "$lst")
  if web_on 2>/dev/null; then ok="$(web_url)?lc=$c&v=ok"; no="$(web_url)?lc=$c&v=no"; fi
  subj="🔐 Вход в ящик с нового места"
  text="Здравствуйте!

В ящик $a вошли с нового места:
- IP $ip${org:+ · $org}
- $(listener_name "$lst")
- $(date '+%d.%m.%Y %H:%M')

Если это вы или ваши программы на телефоне и компьютере — всё в порядке${ok:+, нажмите «Это я»}.

Если это не вы — ${no:+нажмите «Это не я»: адрес будет заблокирован, входы на сайте завершатся. Затем }сразу смените пароль ящика${no:-: напишите администратору почты}."
  mail_to_inbox "$id" "$a" "$subj" "$text" login "${ok:+✅ Это я}" "$ok" "${no:+🚫 Это не я}" "$no" || true
  # Копия на запасной адрес: если ящик уже в чужих руках, письмо во «Входящих» могут удалить
  if [[ "$(prof_f "$a" 6)" == "1" ]]; then
    ad=$(prof_f "$a" 5)
    [[ -n "$ad" && "${ad,,}" != "$a" ]] && rec_mail "$a" "$ad" "$subj" "$text" login "${ok:+✅ Это я}" "$ok" "${no:+🚫 Это не я}" "$no" || true
  fi
}
# «Это я» / «Это не я». КОД ok|no ЯЩИК(пусто — по ссылке без входа) IP_НАЖАВШЕГО → JSON
lc_answer() {
  local c="$1" v="$2" own="${3,,}" rip="${4:-}" l a ip st out rc=0
  l=$(lc_line "$c") || { werr "Ссылка устарела — она действует 14 дней"; return; }
  IFS=$'\t' read -r _ _ a ip _ _ st <<<"$l"
  [[ -z "$own" || "$own" == "$a" ]] || { werr "Это не ваш вход"; return; }
  if [[ "$v" == get ]]; then lc_json "$l"; return; fi
  [[ "$st" == new ]] || { jq -cn --argjson x "$(lc_json "$l")" '$x + {ok: true, done: true}'; return; }
  if [[ "$v" == ok ]]; then
    lc_set "$c" ok
    jq -cn --argjson x "$(lc_json "$l")" '$x + {ok: true, st: "ok", message: "Спасибо! Отмечено, что это вы"}'; return
  fi
  [[ "$v" == no ]] || { werr "Неизвестное действие"; return; }
  [[ "$ip" != "$rip" ]] || { werr "Это ваш текущий адрес — блокировать его нельзя. Если вход всё же не ваш, смените пароль"; return; }
  [[ "$ip" =~ ^[0-9A-Fa-f:.]+$ ]] || { werr "Неверный адрес"; return; }
  out=$(st_cli create blockedip --field address="$ip" --field expiresAt="$(date -u -d '+30 days' +%Y-%m-%dT%H:%M:%SZ)" 2>&1) || rc=$?
  (( rc )) || st_bl_reload
  web_epoch_set "$a"
  lc_set "$c" no
  max_send "$(mx_msg "🚨" "Вход не свой" "📮 <b>$(h "$a")</b>" "🌍 IP <code>$(h "$ip")</code> $( (( rc == 0 )) && echo "заблокирован на 30 дней" || echo "не заблокирован: $(h "$(head -c 120 <<<"$out")")")" \
    "Владелец ящика отметил вход как чужой. Входы на сайте завершены — проследите, чтобы пароль сменили.")" \
    "$(kb "$(kb_row "🔐 Новый пароль|ask:mbpass:$a")")" >/dev/null 2>&1 || true
  jq -cn --argjson x "$(lc_json "$l")" --argjson b "$( (( rc == 0 )) && echo true || echo false)" \
    '$x + {ok: true, st: "no", blocked: $b, message: (if $b then "Адрес заблокирован, входы на сайте завершены. Теперь смените пароль" else "Входы на сайте завершены. Смените пароль — адрес заблокировать не удалось" end)}'
}

# Последние входы (для бота): «время ящик IP протокол» за сутки
recent_logins() {
  local t r
  docker logs --since 24h stalwart-mail 2>&1 | grep -F '(auth.success)' \
    | awk '{
        t = substr($1, 1, 19) "Z"
        a = ""; ip = ""; l = ""
        if (match($0, /accountName = "[^"]*"/)) a = substr($0, RSTART + 15, RLENGTH - 16)
        if (match($0, /remoteIp = [0-9A-Fa-f:.]+/)) ip = substr($0, RSTART + 11, RLENGTH - 11)
        if (match($0, /listenerId = "[^"]*"/)) l = substr($0, RSTART + 14, RLENGTH - 15)
        k = a " " ip; last[k] = t " " a "  " ip "  " l; n[k]++
      } END { for (k in last) print last[k] "  ×" n[k] }' | sort -r | head -n 15 \
    | while read -r t r; do # журнал Stalwart — в UTC, показываем по часам сервера
        printf '%s  %s\n' "$(date -d "$t" '+%m-%d %H:%M' 2>/dev/null || echo "$t -")" "$r"
      done
}
recent_logins_msg() { # то же для сообщения бота: строка на вход, входы самого сервера — одной строкой
  local d t a ip l n in=0 k=0
  while read -r d t a ip l n; do
    [[ -n "$a" && -n "$ip" ]] || continue
    if [[ "$a" == admin ]] && ip_private "$ip"; then in=$(( in + ${n#×} )); continue; fi
    k=$(( k + 1 ))
    printf '%s <b>%s</b> · %s\n<code>%s</code> · %s · %s\n' "$(case "$l" in http*|jmap*) echo "☁️" ;; submission*|smtp*) echo "📤" ;; *) echo "📱" ;; esac)" \
      "$(h "$a")" "${d#*-}.${d%-*} $t" "$(h "$ip")" "$(ip_private "$ip" && echo "веб-почта на сервере" || listener_name "$l")" "$n"
  done < <(recent_logins || true)
  (( k )) || echo "За сутки никто не входил."
  (( in == 0 )) || printf '⚙️ Сам сервер (панель и проверки) — ×%s\n' "$in"
}

