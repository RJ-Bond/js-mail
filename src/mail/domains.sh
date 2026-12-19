# ============================================================================
# Почтовые домены
# ============================================================================
domain_list() {
  local d id n role
  hdr "🌐 ПОЧТОВЫЕ ДОМЕНЫ"
  while read -r d; do
    role="дополнительный"; [[ "$d" == "$MAIL_DOMAIN" ]] && role="основной"
    n="?"
    if container_running stalwart-mail && st_has_auth; then
      id=$(st_domain_id "$d")
      if [[ -n "$id" ]]; then n=$(st_domain_accounts "$id" | grep -c . || true); else n="нет в Stalwart"; fi
    fi
    kv "📮" "$d" "$role · ящиков: $n"
  done < <(mail_domains)
  note "Добавить: js-mail domain add example.org   Удалить: js-mail domain remove example.org"
}

domain_add() {
  local d="${1:-}"
  if [[ -z "$d" ]]; then has_tty || die "Укажите домен: js-mail domain add example.org"; ask d "Новый почтовый домен (то, что после @)"; fi
  d="${d,,}"
  valid_domain "$d" || die "Некорректный домен: $d"
  if is_mail_domain "$d"; then ok "Домен $d уже подключён."; return 0; fi
  container_running stalwart-mail && st_has_auth || die "Stalwart недоступен — сначала js-mail install."
  st_ensure_domain "$d" >/dev/null || die "Не удалось добавить домен в Stalwart."
  EXTRA_DOMAINS="${EXTRA_DOMAINS:+$EXTRA_DOMAINS }$d"
  save_cluster
  if container_running npm && npm_authenticate; then npm_mail_domain_hosts "$d"; fi
  nc_webmail_setup || true
  st_export_dns
  ok "Домен $d добавлен. Внесите DNS-записи из таблицы ниже у регистратора домена $d."
  print_dns_table
}

domain_remove() {
  local d="${1:-}" id acc
  if [[ -z "$d" ]]; then has_tty || die "Укажите домен: js-mail domain remove example.org"; ask d "Какой домен удалить"; fi
  d="${d,,}"
  [[ "$d" != "$MAIL_DOMAIN" ]] || die "$d — основной домен. Он меняется через «js-mail install»."
  is_mail_domain "$d" || die "Домен $d не подключён."
  container_running stalwart-mail && st_has_auth || die "Stalwart недоступен."
  id=$(st_domain_id "$d")
  if [[ -n "$id" ]]; then
    acc=$(st_domain_accounts "$id" | cut -f2 | paste -sd' ' - || true)
    [[ -z "$acc" ]] || die "В домене есть ящики: $acc. Удалите их в админке Stalwart и повторите."
    if [[ "${ASSUME_YES:-0}" != "1" ]]; then
      danger "УДАЛЕНИЕ ДОМЕНА $d" "Удалятся домен и его ключи DKIM: письма с @$d перестанут" \
        "приниматься и подписываться. При повторном добавлении DKIM-записи придётся" "заново внести у регистратора."
      confirm "Удалить домен $d?" || return 0
    fi
    st_delete_domain "$id" || die "Stalwart не удалил домен $d. ${ST_DEL_ERR:-}"
  fi
  EXTRA_DOMAINS=$(for x in $EXTRA_DOMAINS; do [[ "$x" != "$d" ]] && printf '%s ' "$x"; done || true)
  EXTRA_DOMAINS="${EXTRA_DOMAINS% }"
  save_cluster
  if container_running npm && npm_authenticate; then npm_cleanup_domain "$d"; fi
  nc_webmail_setup || true
  rm -f "$DNS_DIR/$d.zone"
  ok "Домен $d удалён. DNS-записи у регистратора можно удалить."
}

do_domain() (
  local sub="${1:-list}"
  case "$sub" in
    list|ls) domain_list ;;
    add)     acquire_lock; domain_add "${2:-}" ;;
    remove|rm|del) acquire_lock; domain_remove "${2:-}" ;;
    *) die "Использование: js-mail domain list | add <домен> | remove <домен>" ;;
  esac
)

domain_submenu() {
  local c d
  SUBMENU_BACK=0
  printf '\n🌐 Почтовые домены\n'
  printf '  1) 📋 Список доменов\n  2) ➕ Добавить домен\n  3) ➖ Удалить домен\n  0) ↩️  Назад\n'
  read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
  case "$c" in
    1) run_action do_domain list ;;
    2) ask d "Новый почтовый домен"; run_action do_domain add "$d" ;;
    3) ask d "Какой домен удалить"; run_action do_domain remove "$d" ;;
    *) SUBMENU_BACK=1 ;;
  esac
}

