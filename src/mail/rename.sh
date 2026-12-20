# ============================================================================
# Смена адреса ящика (имя и/или домен): письма, папки и пароль остаются
# ============================================================================
# mb_rename АДРЕС НОВЫЙ_АДРЕС|@домен [--no-alias]
mb_rename() {
  local addr="${1:-}" new="${2:-}" keep=1 id nl nd did odid cur out u
  [[ "${3:-}" == "--no-alias" ]] && keep=0
  mb_ask_addr addr "js-mail mailbox rename <ящик> <новый адрес | @домен> [--no-alias]"
  if [[ -z "$new" ]]; then
    has_tty || die "Укажите новый адрес: js-mail mailbox rename $addr <новый адрес | @домен>"
    ask new "Новый адрес (или только @новый-домен)"
  fi
  new="${new,,}"
  [[ "$new" == @* ]] && new="${addr%@*}$new"
  [[ "$new" == *@* ]] || new="$new@${addr#*@}"
  [[ "$new" != "$addr" ]] || die "Это тот же адрес."
  [[ "$addr" != "${STALWART_ADMIN_USER,,}" ]] || die "$addr — администратор Stalwart, через него работает js-mail. Его адрес менять нельзя."
  nl="${new%@*}"; nd="${new#*@}"
  [[ "$nl" =~ ^[a-z0-9]([a-z0-9._-]*[a-z0-9])?$ ]] || die "Недопустимое имя ящика «$nl»."
  is_mail_domain "$nd" || die "Домен $nd не подключён (js-mail domain add $nd)."
  mb_need_stalwart
  id=$(mb_find "$addr")
  [[ -z "$(mb_resolve "$new")" ]] || die "Ящик $new уже есть. Объединить письма: js-mail mailbox copy $addr $new --move"
  did=$(st_domain_id "$nd"); odid=$(st_domain_id "${addr#*@}")
  [[ -n "$did" && -n "$odid" ]] || die "Stalwart не знает домен $nd."
  cur=$(st_cli get account "$id" --json 2>/dev/null \
    | jq -c '[.aliases // {} | to_entries | sort_by(.key | tonumber? // 0)[] | .value
              | {name, domainId, enable: (.enable // true), description: (.description // null)}]') \
    || die "Stalwart не вернул данные ящика."
  # Новый адрес — псевдоним этого же ящика: просто меняем их местами
  if ! jq -e --arg n "$nl" --arg d "$did" 'any(.[]; .name == $n and .domainId == $d)' <<<"$cur" >/dev/null && addr_taken "$new"; then
    die "$new уже занят: это псевдоним другого ящика."
  fi
  cur=$(jq -c --arg n "$nl" --arg d "$did" 'map(select(.name != $n or .domainId != $d))' <<<"$cur")
  if (( keep )); then
    cur=$(jq -c --arg n "${addr%@*}" --arg d "$odid" '. + [{name: $n, domainId: $d, enable: true, description: null}]' <<<"$cur")
  fi
  cur=$(jq -c '[to_entries[] | {(.key | tostring): .value}] | add // {}' <<<"$cur")
  if [[ "${ASSUME_YES:-0}" != "1" ]] && has_tty; then
    note "Письма, папки, пароль и пароли приложений останутся. $( ((keep)) && echo "Старый адрес станет псевдонимом: письма на него будут приходить сюда же.")"
    confirm "Сменить адрес $addr → $new?" || { log "Отменено."; return 0; }
  fi
  mb_resolve_forget
  out=$(st_cli update account "$id" --field name="$nl" --field domainId="$did" --field "aliases=$cur" 2>&1) \
    || die "Stalwart не сменил адрес: $(tail -n 3 <<<"$out" | tr '\n' ' ')"
  [[ "$(mb_resolve "$new")" == "$id" ]] || die "Stalwart принял изменения, но ящик $new не найден — проверьте в админке."
  # Всё, что было завязано на старый адрес
  if [[ " $MAX_WATCH " == *" $addr "* ]]; then MAX_WATCH=$(words_add "$(words_del "$MAX_WATCH" "$addr")" "$new"); save_notify; fi
  mu_readdr "$addr" "$new"
  prof_readdr "$addr" "$new"
  [[ -r "$WATCH_STATE" ]] && { awk -v a="$addr" '$1 != a' "$WATCH_STATE" >"$WATCH_STATE.tmp" && mv "$WATCH_STATE.tmp" "$WATCH_STATE"; }
  [[ -r "$QUOTA_STATE" ]] && { awk -v a="$addr" '$1 != a' "$QUOTA_STATE" >"$QUOTA_STATE.tmp" && mv "$QUOTA_STATE.tmp" "$QUOTA_STATE"; }
  if nc_ready; then
    while read -r u; do
      [[ -n "$u" ]] && nc_occ user:setting "$u" settings email "$new" >/dev/null 2>&1 \
        && ok "Nextcloud: у пользователя $u теперь email $new (веб-почта подхватит новый адрес)."
    done < <(nc_users_by_email "$addr")
  fi
  ok "Ящик $addr теперь называется $new — письма, папки и пароль остались."
  if (( keep )); then note "Старый адрес $addr стал псевдонимом: письма на него приходят сюда же, войти можно и под ним."
  else note "Старый адрес $addr больше не работает."; fi
  note "В почтовых программах лучше сменить логин на $new."
  mu_tell "$new" "$(mx_msg "🔀" "Адрес вашего ящика изменён" "📮 Новый адрес: <code>$(h "$new")</code>" \
    "$( ((keep)) && echo "Письма на $(h "$addr") по-прежнему приходят к вам." )" "Пароль прежний. В почтовых программах смените логин на новый адрес.")"
}

