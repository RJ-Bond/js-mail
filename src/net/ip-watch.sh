# ============================================================================
# Контроль внешнего IP (домашний сервер)
# ============================================================================
LAST_IP_FILE="$BASE_DIR/last-ip"

# Сообщает в MAX, если внешний IP сменился; с настроенным reg.ru сам обновляет A-записи
check_ip_change() {
  local cur prev="" synced="" out
  cur=$(public_ip)
  [[ "$cur" =~ ^[0-9.]+$ ]] || return 0
  [[ -r "$LAST_IP_FILE" ]] && prev=$(<"$LAST_IP_FILE")
  if ddns_configured; then
    [[ -r "$DDNS_STATE" ]] && synced=$(<"$DDNS_STATE")
    if [[ "$synced" != "$cur" ]]; then
      if out=$(ddns_sync "$cur" "${synced:-$prev}" 2>&1); then
        printf '%s\n' "$cur" >"$DDNS_STATE"
        if [[ -n "$prev" && "$prev" != "$cur" ]]; then
          notify "$(mx_msg "🔄" "Сменился внешний IP" "🌍 <code>$prev</code> → <code>$cur</code>" "✅ A-записи в reg.ru обновлены автоматически" "" "Не забудьте:" "• PTR для нового IP — у провайдера" "• hairpin-правило на роутере — <code>js-mail ports</code>")"
        fi
      elif [[ "$prev" != "$cur" ]]; then
        # Об ошибке сообщаем один раз на каждый новый IP; повторная попытка — при следующей проверке
        notify "$(mx_msg "⚠️" "IP сменился, DNS не обновлён" "🌍 <code>${prev:-?}</code> → <code>$cur</code>" "❌ reg.ru: $(h "$(sed 's/\x1b\[[0-9;]*m//g' <<<"$out" | tail -n 3 | tr '\n' ' ')")" "🔁 Повторить: <code>js-mail ddns run</code>")"
      fi
    fi
  elif [[ -n "$prev" && "$prev" != "$cur" ]]; then
    notify "$(mx_msg "🔄" "Сменился внешний IP" "🌍 <code>$prev</code> → <code>$cur</code>" "" "Что сделать:" "• у регистратора A-записи $(h "$NC_DOMAIN"), $(h "$MAIL_HOSTNAME"), $(h "$NPM_DOMAIN") → <code>$cur</code>" "• у провайдера PTR <code>$cur</code> → $(h "$MAIL_HOSTNAME")" "" "🤖 Автоматически для reg.ru: <code>js-mail ddns setup</code>")"
  fi
  printf '%s\n' "$cur" >"$LAST_IP_FILE"
}

