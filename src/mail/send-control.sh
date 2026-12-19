# ---- Запрет отправки для ящика (право emailSend в Stalwart) -------------------
# mb_send_state ID — on (может отправлять) | off (запрещено)
mb_send_state() {
  st_cli get account "$1" --json 2>/dev/null \
    | jq -r 'if (.permissions["@type"] == "Merge" and (.permissions.disabledPermissions.emailSend // false)) then "off" else "on" end' 2>/dev/null
}

mb_send() {
  local addr="${1:-}" act="${2:-}" id cur perms r
  if [[ -z "$addr" ]]; then has_tty || die "Использование: js-mail mailbox send <ящик> on|off"; ask addr "Адрес ящика"; fi
  addr=$(mb_addr "$addr")
  mb_need_stalwart
  id=$(mb_find "$addr")
  if [[ -z "$act" ]]; then
    kv "✉️ " "Отправка с $addr" "$( [[ "$(mb_send_state "$id")" == off ]] && echo "запрещена" || echo "разрешена")"
    has_tty || return 0
    ask act "off — запретить отправку, on — разрешить" "off"
  fi
  cur=$(st_cli get account "$id" --json 2>/dev/null | jq -c '.permissions // {"@type": "Inherit"}') || die "Stalwart не ответил."
  [[ "$(jq -r '.["@type"]' <<<"$cur")" != "Replace" ]] || die "У $addr права заданы вручную (Replace) — измените их в админке Stalwart."
  case "$act" in
    off) perms=$(jq -c 'if .["@type"] == "Merge" then .disabledPermissions.emailSend = true
                        else {"@type": "Merge", disabledPermissions: {emailSend: true}, enabledPermissions: {}} end' <<<"$cur") ;;
    on)  perms=$(jq -c 'if .["@type"] == "Merge" then (del(.disabledPermissions.emailSend)
                        | if ((.disabledPermissions // {}) | length) == 0 and ((.enabledPermissions // {}) | length) == 0
                          then {"@type": "Inherit"} else . end) else . end' <<<"$cur") ;;
    *) die "Действие — on или off." ;;
  esac
  r=$(jm "$(jq -cn --arg i "$id" --argjson p "$perms" '[["x:Account/set", {update: {($i): {permissions: $p}}}, "0"]]')" 2>/dev/null)
  jq -e --arg i "$id" '.methodResponses[0][1].updated | has($i)' >/dev/null 2>&1 <<<"$r" \
    || die "Stalwart не изменил права: $(jq -c '.methodResponses[0][1].notUpdated // .' <<<"$r" 2>/dev/null)"
  if [[ "$act" == on ]] && grep -q "^${addr,,} " "$STATS_DIR/send-blocked" 2>/dev/null; then
    { grep -v "^${addr,,} " "$STATS_DIR/send-blocked" || true; } >"$STATS_DIR/send-blocked.tmp" 2>/dev/null; mv -f "$STATS_DIR/send-blocked.tmp" "$STATS_DIR/send-blocked"
    echo "${addr,,} $(date +%s)" >>"$STATS_DIR/send-exempt"
    tail -n 200 "$STATS_DIR/send-exempt" >"$STATS_DIR/send-exempt.tmp" && mv -f "$STATS_DIR/send-exempt.tmp" "$STATS_DIR/send-exempt"
  fi
  if [[ "$act" == off ]]; then
    ok "Отправка с $addr запрещена: войти можно, письма читаются, но отправить нельзя."
    note "Смените пароль (js-mail mailbox passwd $addr), потом разрешите отправку: js-mail mailbox send $addr on"
  else
    ok "Отправка с $addr снова разрешена."
  fi
}

do_send_limit() (
  local v="${1:-}" a="${2:-}"
  if [[ "$v" == auto ]]; then
    case "$a" in
      on)  echo 1 >"$SEND_AUTO_FILE"; ok "Автостоп включён: при превышении порога отправка с ящика запрещается сразу." ;;
      off) echo 0 >"$SEND_AUTO_FILE"; ok "Автостоп выключен: при превышении порога придёт только предупреждение." ;;
      *)   die "Использование: js-mail send-limit auto on|off" ;;
    esac
    return 0
  fi
  if [[ -z "$v" ]]; then
    kv "🚨" "Порог рассылки" "$( (( $(send_limit) > 0 )) && echo "$(send_limit) писем на внешние адреса в час с одного ящика" || echo "выключен")"
    kv "⛔" "Автостоп" "$(send_auto && echo "включён — отправка с ящика запрещается сразу" || echo "выключен — только предупреждение в MAX")"
    has_tty || return 0
    note "Если ящик отправит больше — придёт сообщение в MAX; с автостопом отправка с него сразу запрещается."
    ask v "Писем в час (off — не следить)" "$(send_limit)"
    if [[ "$v" != off && "$v" != 0 ]]; then
      if confirm "Сразу запрещать отправку с такого ящика (автостоп)?"; then echo 1 >"$SEND_AUTO_FILE"; else echo 0 >"$SEND_AUTO_FILE"; fi
    fi
  fi
  case "$v" in off|0) v=0 ;; esac
  [[ "$v" =~ ^[0-9]+$ ]] || die "Число писем в час или off."
  echo "$v" >"$SEND_LIMIT_FILE"
  if (( v > 0 )); then ok "Порог рассылки: $v писем на внешние адреса в час$(send_auto && echo ", автостоп включён")."; else ok "Слежение за рассылкой выключено."; fi
)

