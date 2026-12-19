# ---- postmaster@ для отчётов DMARC и TLS-RPT ------------------------------------
# В DNS указано rua=mailto:postmaster@домен. Stalwart сам разбирает отчёты, но адрес
# должен существовать — добавляем псевдоним к главному ящику домена (admin@ или первому).
postmaster_missing() {
  local accts d did
  accts=$(st_cli query account --fields emailAddress,aliases,domainId --json 2>/dev/null | jq -sc . 2>/dev/null) || return 0
  while read -r d; do
    [[ -n "$d" ]] || continue
    did=$(st_domain_id "$d")
    [[ -n "$did" ]] || continue
    jq -e --arg a "postmaster@$d" --arg did "$did" 'any(.[]; ((.emailAddress // "") | ascii_downcase) == $a
        or any(.aliases // {} | .[]; .name == "postmaster" and .domainId == $did))' >/dev/null 2>&1 <<<"$accts" \
      || printf '%s\n' "$d"
  done < <(mail_domains)
}

postmaster_ensure() {
  local d target
  container_running stalwart-mail && st_has_auth || return 0
  if [[ "$(st_cli get reportsettings --json 2>/dev/null | jq -r '.inboundReportForwarding // empty')" == "true" ]]; then
    # Отчёты разбирает Stalwart, js-mail присылает сводку — XML-письма в ящик не нужны
    st_cli update reportsettings --field inboundReportForwarding=false >/dev/null 2>&1 && st_reload >/dev/null 2>&1 || true
  fi
  while read -r d; do
    [[ -n "$d" ]] || continue
    target=""
    [[ -n "$(mb_resolve "admin@$d")" ]] && target="admin@$d"
    [[ -n "$target" ]] || target=$(st_cli query account --fields emailAddress --json 2>/dev/null \
      | jq -r --arg d "@$d" 'select((.emailAddress // "") | ascii_downcase | endswith($d)) | .emailAddress' 2>/dev/null \
      | grep -v "^$TEST_USER@" | head -n 1)
    [[ -n "$target" ]] || continue
    ( mb_alias "$target" add "postmaster@$d" ) >/dev/null 2>&1 && log "postmaster@$d → $target (для отчётов DMARC и TLS)"
  done < <(postmaster_missing)
  return 0
}

