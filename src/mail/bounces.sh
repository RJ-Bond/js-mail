# ---- Недоставленные письма (окончательный отказ сервера получателя) ----------
BOUNCE_STATE="$BASE_DIR/bounce-since"
log_field() { sed -n "s/.*[ ,]$1 = \"\\([^\"]*\\)\".*/\\1/p" <<<"$2" | head -n 1; }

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

