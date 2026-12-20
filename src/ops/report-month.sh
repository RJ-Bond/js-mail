# ---- Отчёт за месяц -----------------------------------------------------------
# stats_sum МЕСЯЦ КЛЮЧ — сумма счётчика; stats_top МЕСЯЦ ПРЕФИКС N — «адрес n» по убыванию
stats_sum() { awk -v k="$2" '$1 == k { s += $2 } END { printf "%d", s }' "$STATS_DIR/$1" 2>/dev/null || echo 0; }
stats_top() {
  awk -v p="$2:" 'index($1, p) == 1 { s[substr($1, length(p) + 1)] += $2 } END { for (k in s) print s[k], k }' "$STATS_DIR/$1" 2>/dev/null \
    | sort -rn | head -n "$3"
}

# day_vals С_ДАТЫ ДНЕЙ ВИД — счётчики писем по дням (in, out, spam) через пробел
day_vals() {
  local from="$1" n="$2" kind="$3" i d m files=() seen=" "
  for (( i = 0; i < n; i++ )); do
    m=$(date -d "$from +$i day" +%Y-%m)
    [[ "$seen" == *" $m "* ]] && continue
    seen+="$m "
    [[ -r "$STATS_DIR/$m" ]] && files+=("$STATS_DIR/$m")
  done
  { for d in "${files[@]}"; do awk -v m="${d##*/}" -v k="$kind" '$1 ~ /^day:/ { split($1, a, ":"); if (a[3] == k) s[m "-" a[2]] += $2 } END { for (x in s) print x, s[x] }' "$d"; done; } \
    | awk -v from="$from" -v n="$n" 'BEGIN { for (i = 0; i < n; i++) { cmd = "date -d \"" from " +" i " day\" +%Y-%m-%d"; cmd | getline d; close(cmd); o[i] = d } }
        { v[$1] = $2 } END { for (i = 0; i < n; i++) printf "%s%d", (i ? " " : ""), v[o[i]] + 0; print "" }'
}

# spark ЧИСЛА… — «▁▂▃▅▇»: высота столбика по доле от максимума (ноль — «▁»)
spark() {
  local -a b=(▁ ▂ ▃ ▄ ▅ ▆ ▇ █)
  local v max=0 out=""
  for v in "$@"; do (( v > max )) && max=$v; done
  for v in "$@"; do
    if (( max == 0 || v == 0 )); then out+="▁"; else out+="${b[$(( (v * 7 + max - 1) / max ))]}"; fi
  done
  printf '%s' "$out"
}

# spark_line ПОДПИСЬ С_ДАТЫ ДНЕЙ ВИД — «📥 ▁▂▅▇▃ макс. 41» (пусто, если писем не было)
spark_line() {
  local -a v
  read -ra v <<<"$(day_vals "$2" "$3" "$4")"
  local x max=0 sum=0
  for x in "${v[@]}"; do sum=$(( sum + x )); (( x > max )) && max=$x; done
  (( sum > 0 )) || return 0
  printf '%s <code>%s</code> <i>макс. %s в день</i>' "$1" "$(spark "${v[@]}")" "$max"
}

report_month() (
  set +e
  set +o pipefail
  local m="${1:-}" nxt mname inn spam out rcpt bans f2b started disk0 disk1 a u0 u1 n
  [[ -n "$m" ]] || m=$(date -d "$(date +%Y-%m-15) -1 month" +%Y-%m)
  [[ "$m" =~ ^[0-9]{4}-[0-9]{2}$ ]] || die "Использование: js-mail report month [ГГГГ-ММ]"
  nxt=$(date -d "$m-15 +1 month" +%Y-%m)
  mname=$(LC_ALL=C date -d "$m-01" +%m.%Y)
  local -a L=()
  inn=$(stats_sum "$m" in); spam=$(stats_sum "$m" spam); out=$(stats_sum "$m" out); rcpt=$(stats_sum "$m" rcpt)
  started=$(cat "$STATS_DIR/started" 2>/dev/null || echo 0)
  if [[ ! -s "$STATS_DIR/$m" ]]; then
    L+=("📭 Статистики писем за этот месяц нет (она собирается с $(date -d "@${started:-0}" +%d.%m.%Y 2>/dev/null || echo "версии 1.15"))")
  else
    (( started > $(date -d "$m-01" +%s) )) && L+=("<i>Статистика собирается с $(date -d "@$started" +%d.%m.%Y) — месяц неполный</i>")
    L+=("<b>📨 Письма</b>")
    L+=("📥 Принято: <b>$inn</b>$( (( inn + spam > 0 )) && printf ' · 🗑️ в «Спам»: %d (%d%%)' "$spam" $(( spam * 100 / (inn + spam) )))")
    L+=("📤 Отправлено: <b>$out</b> (получателей: $rcpt)")
    local sl ndays
    ndays=$(date -d "$nxt-01 -1 day" +%d); ndays=$(( 10#$ndays ))
    sl=$(spark_line "📥" "$m-01" "$ndays" in); [[ -z "$sl" ]] || L+=("$sl")
    sl=$(spark_line "📤" "$m-01" "$ndays" out); [[ -z "$sl" ]] || L+=("$sl")
    [[ -z "$(spark_line x "$m-01" "$ndays" in)$(spark_line x "$m-01" "$ndays" out)" ]] || L+=("<i>по дням: 1 → $ndays число</i>")
    while read -r n a; do [[ -n "$a" ]] && L+=("   ▫️ $(h "$a") — отправил $n"); done < <(stats_top "$m" out 3)
    while read -r n a; do [[ -n "$a" ]] && L+=("   ▫️ $(h "$a") — получил $n"); done < <(stats_top "$m" in 3)
  fi
  # Рост ящиков: снимок на начало месяца → снимок на начало следующего (или сейчас)
  if [[ -s "$STATS_DIR/boxes-$m" ]]; then
    local cur
    if [[ -s "$STATS_DIR/boxes-$nxt" ]]; then cur=$(<"$STATS_DIR/boxes-$nxt")
    else cur=$(st_cli query account --fields emailAddress,usedDiskQuota --json 2>/dev/null | jq -r 'select(.emailAddress) | "\(.emailAddress)\t\(.usedDiskQuota // 0)"'); fi
    L+=("" "<b>📮 Ящики</b>")
    u0=$(awk -F'\t' '{ s += $2 } END { printf "%d", s }' "$STATS_DIR/boxes-$m")
    u1=$(awk -F'\t' '{ s += $2 } END { printf "%d", s }' <<<"$cur")
    L+=("💽 Всего: $(human_bytes "$u1") ($( (( u1 >= u0 )) && echo "+$(human_bytes $(( u1 - u0 )))" || echo "−$(human_bytes $(( u0 - u1 )))") за месяц)")
    while IFS=$'\t' read -r a n; do
      [[ -n "$a" ]] && (( n > 0 )) && L+=("   ▫️ $(h "$a") +$(human_bytes "$n")")
    done < <(awk -F'\t' 'NR == FNR { s[$1] = $2; next } { print $1 "\t" ($2 - s[$1]) }' "$STATS_DIR/boxes-$m" <(printf '%s\n' "$cur") | sort -t$'\t' -k2 -rn | head -n 3)
  fi
  # Диск: по истории занятого места
  if [[ -r "$DISK_HISTORY" ]]; then
    disk0=$(awk -v t="$(date -d "$m-01" +%s)" '$1 >= t { print $2; exit }' "$DISK_HISTORY")
    disk1=$(tail -n 1 "$DISK_HISTORY" | cut -d' ' -f2)
    [[ -n "$disk0" && -n "$disk1" ]] && L+=("" "💽 Диск сервера: $(human_bytes $(( disk1 * 1024 ))) ($( (( disk1 >= disk0 )) && echo "+$(human_bytes $(( (disk1 - disk0) * 1024 )))" || echo "−$(human_bytes $(( (disk0 - disk1) * 1024 )))"))")
  fi
  # Атаки: блокировки Fail2ban и Stalwart за месяц
  f2b=$( { cat /var/log/fail2ban.log /var/log/fail2ban.log.1 2>/dev/null; zcat /var/log/fail2ban.log.*.gz 2>/dev/null; } | grep -c "^$m.* Ban ")
  bans=$(stats_sum "$m" ban)
  L+=("" "🛡️ Заблокировано атак: <b>$(( f2b + bans ))</b> (Fail2ban: $f2b, Stalwart: $bans)")
  # Люди, бэкапы, проверка, действия администратора
  local t0 t1 nu na lb hn
  t0=$(date -d "$m-01" +%s); t1=$(date -d "$nxt-01" +%s)
  nu=$(awk -F'\t' -v a="$t0" -v b="$t1" '$6 >= a && $6 < b' "$MU_FILE" 2>/dev/null | wc -l)
  (( nu == 0 )) || L+=("👤 Новых пользователей в MAX: <b>$nu</b>")
  na=$(awk -F'\t' -v a="$t0" -v b="$t1" '$1 >= a && $1 < b' "$BASE_DIR/admin-actions.log" 2>/dev/null | wc -l)
  (( na == 0 )) || L+=("🧑‍💼 Действий администратора в панели: $na")
  if [[ -r "$BASE_DIR/last-backup" ]]; then
    lb=$(<"$BASE_DIR/last-backup")
    L+=("💾 Последний бэкап: $(date -d "@$lb" +%d.%m.%Y 2>/dev/null)$( (( $(date +%s) - lb > 3 * 86400 )) && echo " — <b>давно, проверьте бэкапы</b>")")
  else
    L+=("💾 <b>Бэкапы не настроены</b> — если с сервером что-то случится, почту не вернуть (sudo js-mail → «Бэкапы»)")
  fi
  if [[ -r "$HEALTH_LAST" ]]; then
    read -r _ hn _ <"$HEALTH_LAST" || hn=""
    if [[ "$hn" == "0" ]]; then L+=("🩺 Проверка сейчас: всё в порядке"); elif [[ -n "$hn" ]]; then L+=("🩺 Проверка сейчас: <b>$hn $(plural "$hn" проблема проблемы проблем)</b> — откройте «Проверку»"); fi
  fi
  # Nextcloud
  if nc_ready 2>/dev/null; then
    n=$(nc_occ user:list --output=json 2>/dev/null | jq 'length' 2>/dev/null)
    [[ -n "$n" ]] && L+=("☁️ Nextcloud: пользователей $n")
  fi
  local text
  text=$(mx_msg "📅" "Отчёт за $mname" "${L[@]}")
  # Для мини-приложения: только текст, без отправки в MAX
  if [[ "${REPORT_TEXT:-0}" == "1" ]]; then printf '%s' "$text"; return 0; fi
  if [[ "${REPORT_QUIET:-0}" != "1" ]]; then
    hdr "📅 ОТЧЁТ ЗА $mname"
    sed -e '1,2d' -e 's/<[^>]*>//g' -e 's/&lt;/</g; s/&gt;/>/g; s/&amp;/\&/g' -e 's/^/   /' <<<"$text"
  fi
  if max_configured; then
    max_send "$text" "$(kb "$(kb_row "🏠 Панель|menu")")" >/dev/null \
      && { [[ "${REPORT_QUIET:-0}" == "1" ]] || ok "Отчёт отправлен в MAX."; }
  fi
)

