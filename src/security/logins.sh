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
  printf '=%s#%s\t%s\t%s\t\n' "${1,,}" "$2" "$(date -u +%FT%TZ)" "$2" | seen_merge
}
seen_all() { # все входы JSON-массивом [{k, ts, via, ip}]
  if [[ -r "$SEEN_FILE" ]]; then
    jq -Rsc 'split("\n") | map(select(length > 0) | split("\t") | {k: .[0], ts: (.[1] | fromdateiso8601? // 0), via: (.[2] // ""), ip: (.[3] // "")})' "$SEEN_FILE" 2>/dev/null || echo '[]'
  else echo '[]'; fi
}
# jq: последний вход для адреса — {mail: {ts, via, ip} | null, app: ts, web: ts}
JQ_SEEN='def seen($s; $a): ($a | ascii_downcase) as $x | ($x | split("@")[0]) as $n
  | {mail: ([$s[] | select(.k == $x or .k == $n)] | max_by(.ts)), app: ([$s[] | select(.k == ($x + "#app"))][0].ts // 0),
     web: ([$s[] | select(.k == ($x + "#web"))][0].ts // 0)};'

login_scan() {
  local since now lines l acct ip lst net org first=0 key email
  local -a alerts=()
  container_running stalwart-mail || return 0
  exec 7>"$LOGIN_STATE.lock"
  flock -n 7 || return 0
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  since=$(cat "$LOGIN_STATE" 2>/dev/null || true)
  echo "$now" >"$LOGIN_STATE"
  [[ -f "$KNOWN_LOGINS" ]] || { first=1; touch "$KNOWN_LOGINS"; chmod 600 "$KNOWN_LOGINS"; }
  [[ -n "$since" ]] || since=$(date -u -d '-7 days' +%Y-%m-%dT%H:%M:%SZ)
  [[ -s "$SEEN_FILE" ]] || docker logs --since 720h stalwart-mail 2>&1 | grep -F '(auth.success)' | seen_merge || true
  lines=$(docker logs --since "$since" stalwart-mail 2>&1 | grep -F '(auth.success)' || true)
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
    echo "$acct net:$net" >>"$KNOWN_LOGINS"
    if [[ -n "$org" ]]; then
      if grep -qxF -- "$acct org:$org" "$KNOWN_LOGINS"; then continue; fi
      echo "$acct org:$org" >>"$KNOWN_LOGINS"
    fi
    (( first )) && continue
    printf '%s\t%s\t%s\t%s\n' "$(date +%s)" "$acct" "$ip" "$org" >>"$BASE_DIR/new-logins.log"
    key="$acct $ip"
    [[ " ${alerts[*]} " == *"|$key|"* ]] && continue
    alerts+=("|$key|$lst|$org")
  done <<<"$lines"
  if [[ -r "$BASE_DIR/new-logins.log" ]] && (( $(wc -l <"$BASE_DIR/new-logins.log") > 500 )); then
    tail -n 200 "$BASE_DIR/new-logins.log" >"$BASE_DIR/new-logins.log.tmp" && mv -f "$BASE_DIR/new-logins.log.tmp" "$BASE_DIR/new-logins.log"
  fi
  (( ${#alerts[@]} > 0 )) || return 0
  local acc_map a
  acc_map=$(st_cli query account --fields name,emailAddress --json 2>/dev/null | jq -r '"\(.name)\t\(.emailAddress // "")"' 2>/dev/null || true)
  for a in "${alerts[@]:0:5}"; do
    IFS='|' read -r _ key lst org <<<"$a"
    acct="${key% *}"; ip="${key#* }"
    email=$(awk -F'\t' -v n="$acct" '$1 == n { print $2; exit }' <<<"$acc_map")
    max_send "$(mx_msg "🔐" "Вход в ящик с нового места" "📮 <b>$(h "${email:-$acct}")</b>" \
      "🌍 IP <code>$ip</code>${org:+ · $(h "$org")}" "🔌 $(listener_name "$lst")" "" \
      "Если это не вы или ваши программы — заблокируйте IP и смените пароль ящика.")" \
      "$(kb "$(kb_row "🚫 Заблокировать IP|ask:block:$ip" "🔐 Новый пароль|ask:mbpass:${email:-$acct}")" "$(kb_row "✅ Это я|okl:${email:-$acct}:$ip")")" >/dev/null || true
  done
}

# Последние входы (для бота): «время ящик IP протокол» за сутки
recent_logins() {
  docker logs --since 24h stalwart-mail 2>&1 | grep -F '(auth.success)' \
    | awk '{
        t = substr($1, 6, 11); sub("T", " ", t)
        a = ""; ip = ""; l = ""
        if (match($0, /accountName = "[^"]*"/)) a = substr($0, RSTART + 15, RLENGTH - 16)
        if (match($0, /remoteIp = [0-9A-Fa-f:.]+/)) ip = substr($0, RSTART + 11, RLENGTH - 11)
        if (match($0, /listenerId = "[^"]*"/)) l = substr($0, RSTART + 14, RLENGTH - 15)
        k = a " " ip; last[k] = t "  " a "  " ip "  " l; n[k]++
      } END { for (k in last) print last[k] "  ×" n[k] }' | sort -r | head -n 15
}

