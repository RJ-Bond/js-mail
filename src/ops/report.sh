# ============================================================================
# Еженедельная сводка в MAX
# ============================================================================
# Дней до окончания сертификата почтового сервера
mail_cert_days() {
  local f="$STALWART_DIR/certs/fullchain.pem" end
  [[ -f "$f" ]] || return 0
  end=$(date -d "$(openssl x509 -in "$f" -noout -enddate | cut -d= -f2)" +%s 2>/dev/null) || return 0
  printf '%s' $(( (end - $(date +%s)) / 86400 ))
}

human_bytes() {
  awk -v b="${1:-0}" 'BEGIN { split("Б КБ МБ ГБ ТБ", u, " "); i = 1
    while (b >= 1024 && i < 5) { b /= 1024; i++ } printf (i == 1 ? "%d %s" : "%.1f %s"), b, u[i] }'
}

do_report() (
  set +e
  set +o pipefail
  [[ -n "$MAIL_HOSTNAME" ]] || die "Сначала выполните установку."
  local -a L=()
  local accounts n used top disk mem q days last cts cst blocked probs np newv cu
  if container_running stalwart-mail && st_has_auth; then
    accounts=$(st_cli query account --fields emailAddress,usedDiskQuota --json 2>/dev/null)
    n=$(jq -s 'length' <<<"$accounts" 2>/dev/null)
    used=$(jq -s 'map(.usedDiskQuota // 0) | add // 0' <<<"$accounts" 2>/dev/null)
    q=$(st_cli query queuedmessage --fields id --json 2>/dev/null | grep -c . )
    blocked=$(st_cli query blockedip --fields id --json 2>/dev/null | grep -c . )
    L+=("<b>📮 Почта</b>")
    L+=("Ящиков: <b>${n:-0}</b> · занято $(human_bytes "${used:-0}")")
    top=$(jq -rs 'sort_by(-(.usedDiskQuota // 0)) | .[0:3][] | "\(.emailAddress // "?")\t\(.usedDiskQuota // 0)"' <<<"$accounts" 2>/dev/null)
    while IFS=$'\t' read -r a bb; do
      [[ -n "$a" ]] && L+=("   ▫️ $(h "$a") — $(human_bytes "$bb")")
    done <<<"$top"
    if (( ${q:-0} > 0 )); then L+=("📬 В очереди отправки: <b>$q</b>"); else L+=("📬 Очередь отправки пуста"); fi
    L+=("🛡️ Заблокировано IP: ${blocked:-0}")
    L+=("🌐 Домены: $(h "$(mail_domains | paste -sd' ' -)")")
    L+=("")
    local st_in st_out st_spam st_rej st_from st_top
    if IFS=$'\t' read -r st_in st_out st_spam st_rej st_from st_top < <(mail_stats 168); then
      L+=("<b>📈 Почта за неделю</b>$( [[ -n "$st_from" ]] && printf ' <i>(журнал с %s)</i>' "$st_from")")
      L+=("📥 Принято извне: <b>$st_in</b> · 📤 отправлено: <b>$st_out</b>")
      L+=("🗑️ В «Спам»: <b>$st_spam</b> · ⛔ отклонено: <b>$st_rej</b>")
      [[ -z "$st_top" ]] || L+=("Чаще всего в «Спам»: $(h "$st_top")")
      local sl wfrom
      wfrom=$(date -d '-6 day' +%Y-%m-%d)
      sl=$(spark_line "📥" "$wfrom" 7 in); [[ -z "$sl" ]] || L+=("$sl")
      sl=$(spark_line "📤" "$wfrom" 7 out); [[ -z "$sl" ]] || L+=("$sl")
      [[ -z "$(spark_line x "$wfrom" 7 in)$(spark_line x "$wfrom" 7 out)" ]] || L+=("<i>по дням: $(date -d "$wfrom" +%d.%m) → сегодня</i>")
      L+=("")
    fi
    # Входы и доставка за неделю: подбор паролей, входы с новых мест, окончательные отказы получателей
    local wl wfail wban wnew wbnc wbt wsince
    wl=$(docker logs --since 168h stalwart-mail 2>&1 | grep -F -e '(auth.failed)' -e '(delivery.dsn-perm-fail)' | grep -vF 'API key' || true)
    wfail=$(grep -cF '(auth.failed)' <<<"$wl" || true)
    wbnc=$(grep -F '(delivery.dsn-perm-fail)' <<<"$wl" | grep -vF "from = \"$TEST_USER@" | grep -vF 'from = "<>"' || true)
    wbt=$(sed -n 's/.*[ ,]to = "[^"@]*@\([^"]*\)".*/\1/p' <<<"$wbnc" | sort | uniq -c | sort -rn | head -n 3 | awk '{ printf "%s%s (%s)", (NR > 1 ? ", " : ""), $2, $1 }')
    wsince=$(date -d '-7 days' '+%Y-%m-%d %H:%M:%S')
    wban=$( { cat /var/log/fail2ban.log.1 /var/log/fail2ban.log 2>/dev/null; } | awk -v s="$wsince" '/ Ban / { if ($1 " " substr($2, 1, 8) >= s) n++ } END { print n + 0 }')
    wnew=$( [[ -r "$BASE_DIR/new-logins.log" ]] && awk -F'\t' -v t=$(( $(date +%s) - 604800 )) '$1 > t' "$BASE_DIR/new-logins.log" || true)
    L+=("<b>🔑 Входы и доставка за неделю</b>")
    L+=("🚫 Неудачных входов: <b>${wfail:-0}</b> · заблокировано IP: <b>${wban:-0}</b>")
    if [[ -n "$wnew" ]]; then
      L+=("📍 Входов с новых мест: <b>$(grep -c . <<<"$wnew")</b>")
      while IFS=$'\t' read -r _ x y z; do [[ -z "$x" ]] || L+=("   ▫️ $(h "$x") — $(h "${z:-$y}")"); done < <(tail -n 3 <<<"$wnew")
    else L+=("📍 Входов с новых мест не было"); fi
    if [[ -n "$wbnc" ]]; then L+=("📭 Не доставлено (отказ получателя): <b>$(grep -c . <<<"$wbnc")</b>${wbt:+ · $(h "$wbt")}")
    else L+=("📭 Отказов в доставке не было"); fi
    L+=("")
  fi
  disk=$(df -k / | awk 'NR==2{printf "%.0f из %.0f ГБ (%s)", $3/1048576, $2/1048576, $5}')
  mem=$(awk '/^MemAvailable:/{a=$2} /^MemTotal:/{t=$2} END{printf "%d%%", (t-a)*100/t}' /proc/meminfo)
  L+=("<b>🖥 Сервер</b>")
  L+=("💽 Диск: $disk")
  L+=("🧠 Память: $mem")
  L+=("⚙️ Нагрузка: $(cut -d' ' -f1-3 /proc/loadavg) (ядер: $(nproc 2>/dev/null || echo ?))")
  days=$(mail_cert_days)
  if [[ -n "$days" ]]; then
    if (( days < 14 )); then L+=("🔐 Сертификат почты: ⚠️ <b>ещё $days дн.</b>"); else L+=("🔐 Сертификат почты: ещё $days дн."); fi
  fi
  relay_configured && L+=("📤 Исходящая почта через релей $(h "$RELAY_HOST")")
  L+=("")
  L+=("<b>💾 Бэкапы</b>")
  if s3_configured; then
    last=0; [[ -r "$BASE_DIR/last-backup" ]] && last=$(<"$BASE_DIR/last-backup")
    if (( last > 0 )); then L+=("Последний: $(date -d "@$last" '+%d.%m в %H:%M')"); else L+=("⚠️ Бэкапов ещё не было"); fi
    cts=0; cst=""
    [[ -r "$BACKUP_CHECK_STATE" ]] && read -r cts cst <"$BACKUP_CHECK_STATE"
    if [[ "$cst" == "OK" ]]; then
      L+=("Проверка: ✅ $(date -d "@$cts" '+%d.%m')")
    elif [[ -n "$cst" ]]; then
      L+=("Проверка: ❌ $(h "$cst") $(date -d "@$cts" '+%d.%m')")
    fi
  else
    L+=("⚠️ Не настроены — пункт 11 меню")
  fi
  L+=("")
  HEALTH_QUIET=1 do_health >/dev/null 2>&1 || true
  probs=$(grep . "$BASE_DIR/health-problems" 2>/dev/null || true)
  if [[ -n "$probs" ]]; then
    np=$(grep -c . <<<"$probs")
    L+=("<b>⚠️ Проблемы: $np</b>")
    while IFS= read -r a; do L+=("• $(h "$a")"); done < <(head -n 10 <<<"$probs")
  else
    L+=("<b>✅ Проблем не найдено</b>")
  fi
  newv=$(newer_version)
  refresh_container_updates
  cu=$(container_updates)
  if [[ -n "$newv" || -n "$cu" ]]; then
    L+=("")
    L+=("<b>🆕 Обновления</b>")
    [[ -n "$newv" ]] && L+=("JS Mail $newv (у вас $JS_VERSION) — <code>js-mail self-update</code>")
    if [[ -n "$cu" ]]; then
      while IFS= read -r x; do [[ -z "$x" ]] || L+=("📦 $(h "$x")"); done < <(cu_lines)
      L+=("▶️ <code>js-mail update</code>")
    fi
  fi
  local text
  text=$(mx_msg "📊" "Сводка за неделю" "${L[@]}")
  sed -e 's/<[^>]*>//g' -e 's/&lt;/</g; s/&gt;/>/g; s/&amp;/\&/g' <<<"$text"
  if [[ -n "$MAX_BOT_TOKEN" && -n "$MAX_CHAT_ID" ]]; then
    if max_send "$text"; then ok "Сводка отправлена в MAX."; else warn "Не удалось отправить сводку в MAX."; fi
  fi
  return 0
)

