# ---- Недоставленные письма (окончательный отказ сервера получателя) ----------
BOUNCE_STATE="$BASE_DIR/bounce-since"
log_field() { sed -n "s/.*[ ,]$1 = \"\\([^\"]*\\)\".*/\\1/p" <<<"$2" | head -n 1; }

# IP сервера в списке Proofpoint: через него получают почту многие компании, и письма к ним не дойдут, пока IP не уберут.
# Сообщаем отдельно и не чаще раза в 30 дней
bounce_proofpoint() { # ОТВЕТ СЕРВЕРА ПОЛУЧАТЕЛЬ
  local ip f="$BASE_DIR/bounce-proofpoint"
  [[ "$1" =~ ipcheck\.proofpoint\.com/\?ip=([0-9A-Fa-f.:]+) ]] || return 0
  ip="${BASH_REMATCH[1]%.}"
  (( $(date +%s) - $(cat "$f" 2>/dev/null || echo 0) >= 2592000 )) || return 0
  date +%s >"$f"
  max_info "$(mx_msg "🛡" "IP сервера заблокирован у Proofpoint" "🌐 IP <code>$(h "$ip")</code> · отказ пришёл от <b>$(h "${2#*@}")</b>" "" \
    "Proofpoint защищает почту многих компаний — письма к ним не дойдут, пока IP в списке. У Яндекса, Mail.ru и Gmail списки свои." \
    "Проверить IP и подать заявку на разблокировку: https://ipcheck.proofpoint.com/?ip=$ip" "Не помогло — отправляйте через SMTP-релей: <code>js-mail relay</code>.")" \
    "$(kb "$(kb_row "🔎 Проверить и подать заявку|https://ipcheck.proofpoint.com/?ip=$ip")")" >/dev/null || true
}

bounce_scan() {
  local since now lines l from to host det key n=0
  local -a L=()
  container_running stalwart-mail || return 0
  max_configured || return 0
  exec 8>"$BOUNCE_STATE.lock"
  flock -n 8 || return 0
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  since=$(cat "$BOUNCE_STATE" 2>/dev/null || true)
  echo "$now" >"$BOUNCE_STATE"
  [[ -n "$since" ]] || return 0
  lines=$(docker logs --since "$since" stalwart-mail 2>&1 | grep -F '(delivery.dsn-perm-fail)' || true)
  [[ -n "$lines" ]] || return 0
  while IFS= read -r l; do
    from=$(log_field from "$l"); to=$(log_field to "$l"); host=$(log_field hostname "$l"); det=$(log_field details "$l")
    [[ -n "$to" && "$from" != "<>" && "$from" != "$TEST_USER@"* ]] || continue
    key="$(log_field queueId "$l" || true)$to"
    [[ -z "$key" ]] || ! grep -qxF -- "$key" "$BASE_DIR/bounce-seen" 2>/dev/null || continue
    echo "$key" >>"$BASE_DIR/bounce-seen"
    bounce_proofpoint "$det" "$to"
    # Отчёты DMARC и TLS сервер шлёт сам: не принял получатель отчёт — пользователям это не важно
    [[ ! "${from,,}" =~ ^noreply-(dmarc|tls)@ ]] || continue
    det=$(sed 's/^Unexpected response.*Code: \([0-9]*\),.*Message: /\1: /' <<<"$det")
    n=$(( n + 1 ))
    if (( n <= 5 )); then
      L+=("" "📤 $(h "$from") → 📮 <b>$(h "$to")</b>" "❗ $(h "${det:-отказ}")${host:+ <i>($(h "$host"))</i>}")
    fi
  done <<<"$lines"
  tail -n 300 "$BASE_DIR/bounce-seen" >"$BASE_DIR/bounce-seen.tmp" 2>/dev/null && mv "$BASE_DIR/bounce-seen.tmp" "$BASE_DIR/bounce-seen"
  (( n > 0 )) || return 0
  (( n <= 5 )) || L+=("" "…и ещё $(( n - 5 ))")
  max_info "$(mx_msg "📭" "Письмо не доставлено$( (( n > 1 )) && printf ': %d' "$n")" "Сервер получателя окончательно отказал; отправитель получил уведомление о недоставке." "${L[@]}")" \
    "$(kb "$(kb_row "📜 Журнал писем|log")")" >/dev/null || true
}

