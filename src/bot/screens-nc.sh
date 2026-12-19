# ---- Экраны бота: Nextcloud, DMARC ----------------------------------------------
bot_screen_nc() {
  local BOT_HDR="webmail"
  local v upd u p e w l
  local -a L=() rows=()
  if ! container_running nextcloud-aio-nextcloud || ! nc_ready; then
    scr "$(mx_msg "☁️" "Nextcloud не запущен" "Запустите его в мастере AIO или перейдите на лёгкий Roundcube.")" "$(kb "$(kb_row "✉️ Сменить на Roundcube|e/ask:wmrc")" "$(nav_row nc)")"; return 0
  fi
  v=$(nc_occ status --output=json 2>/dev/null | jq -r '.versionstring // "?"')
  upd=$(nc_app_updates | grep -c . || true)
  L+=("🏷️ Версия $(h "$v") · 🧩 $( (( upd > 0 )) && echo "обновлений приложений: $upd" || echo "приложения обновлены")" "")
  while IFS=$'\x1f' read -r u p e w l; do
    [[ -n "$u" ]] || continue
    L+=("$( [[ $w == on ]] && echo "👤" || echo "⛔") $(h "$u")$( [[ "$p" != "$u" ]] && printf ' · %s' "$(h "$p")") · вход: ${l:-никогда}")
    (( ${#rows[@]} < 12 )) && rows+=("$(kb_row "👤 $u|e/ncu:$u")")
  done < <(nc_user_rows)
  (( upd > 0 )) && rows+=("$(kb_row "🧩 Обновить приложения|e/ask:ncapps")")
  rows+=("$(kb_row "✉️ Сменить на Roundcube|e/ask:wmrc")")
  rows+=("$(back_row nc)")
  scr "$(mx_msg "☁️" "Nextcloud" "${L[@]}")" "$(kb "${rows[@]}")"
}

bot_screen_ncu() {
  local u="$1" j
  j=$(nc_occ user:info "$u" --output=json 2>/dev/null) || { scr "$(mx_msg "❓" "Пользователя $(h "$u") нет")" "$(kb "$(nav_row "ncu:$u")")"; return 0; }
  local en; en=$(jq -r '.enabled' <<<"$j")
  scr "$(mx_msg "👤" "$u" "📛 $(h "$(jq -r '.display_name // ""' <<<"$j")")" \
    "📧 $(h "$(jq -r '.email // "—"' <<<"$j")")" \
    "💽 Занято $(human_bytes "$(jq -r '.storage.used // 0' <<<"$j")") · квота $(h "$(jq -r '.quota // "none"' <<<"$j" | sed 's/^none$/нет/')")" \
    "🕐 Последний вход: $(jq -r '(.last_seen // "")[0:16] | sub("T"; " ")' <<<"$j")" \
    "$( [[ $en == true ]] && echo "✅ Включён" || echo "⛔ Отключён")")" \
    "$(kb "$(kb_row "🔐 Новый пароль|e/ask:ncpass:$u" "$( [[ $en == true ]] && echo "⛔ Отключить|e/ask:ncoff:$u" || echo "✅ Включить|e/ncon:$u")")" \
       "$(nav_row "ncu:$u")")"
}

bot_screen_dmarc() {
  local out
  out=$(dmarc_lines 7)
  scr "$(mx_msg "📊" "DMARC за 7 дней" "${out:-Stalwart не вернул отчёты}")" "$(kb "$(back_row dmarc)")"
}

