# ============================================================================
# Переезд на другой сервер: последний бэкап здесь → восстановление там → DNS по шагам
# ============================================================================
# Почта на время переезда не теряется: старый сервер перестаёт принимать письма (Stalwart остановлен),
# отправители держат их в своей очереди и повторяют — до нескольких дней. Когда A-запись начнёт
# указывать на новый сервер, письма придут туда.
MOVE_FILE="/root/js-mail-move.env"
MOVE_FLAG="$BASE_DIR/moving"

# Хосты, A-записи которых должны указывать на сервер
move_hosts() {
  local d h
  printf '%s\n' "$MAIL_HOSTNAME"
  [[ -z "${NC_DOMAIN:-}" ]] || printf '%s\n' "$NC_DOMAIN"
  [[ -z "${NPM_DOMAIN:-}" ]] || printf '%s\n' "$NPM_DOMAIN"
  while read -r d; do
    [[ -n "$d" ]] || continue
    for h in mta-sts autoconfig autodiscover; do printf '%s.%s\n' "$h" "$d"; done
  done < <(mail_domains 2>/dev/null)
}
# Таблица «хост → куда указывает сейчас → куда надо»; код 0 — всё уже указывает сюда
move_dns_table() { # IP
  local ip="$1" h cur miss=0
  dns_init
  printf '   %-34s %-18s %s\n' "Хост (A-запись)" "Сейчас" "Нужно"
  while read -r h; do
    [[ -n "$h" ]] || continue
    cur=$(dnsq +short A "$h" 2>/dev/null | grep -E '^[0-9.]+$' | head -n 1 || true)
    if [[ "$cur" == "$ip" ]]; then printf '   %s✔%s %-32s %-18s %s\n' "$C_G" "$C_0" "$h" "$cur" "$ip"
    else miss=1; printf '   %s✖%s %-32s %-18s %s\n' "$C_R" "$C_0" "$h" "${cur:-нет}" "$ip"; fi
  done < <(move_hosts)
  return "$miss"
}

do_move() (
  local sub="${1:-}" ip old
  case "$sub" in
    ""|start)
      require_root
      s3_configured || die "Сначала настройте бэкапы в S3: js-mail backup-setup — через них данные попадут на новый сервер."
      hdr "🚚 ПЕРЕЕЗД НА ДРУГОЙ СЕРВЕР"
      note "1) Сейчас: последний бэкап. Приём почты здесь останавливается — письма подождут у отправителей."
      note "2) На новом сервере (чистый Debian 13): одна команда восстановит всё из бэкапа."
      note "3) Затем поменяете A-записи у регистратора — js-mail move dns на новом сервере покажет какие."
      if [[ "${ASSUME_YES:-0}" != "1" ]]; then
        has_tty || die "Подтвердите: ASSUME_YES=1 js-mail move"
        confirm "Начать переезд? Почта на этом сервере перестанет приниматься до конца переезда" || { log "Отменено."; return 0; }
      fi
      notify "$(mx_msg "🚚" "Начат переезд на другой сервер" "Делаю последний бэкап. Приём почты здесь остановлен — письма подождут у отправителей.")" 2>/dev/null || true
      ( do_backup ) || die "Бэкап не получился — переезд не начат, почта работает как раньше."
      compose "$STALWART_DIR" stop >/dev/null 2>&1 || true
      date +%s >"$MOVE_FLAG"
      ( umask 077; {
        printf '# JS Mail: переезд с %s (%s). Секреты! Удалите файл после восстановления.\n' "$(hostname -s)" "$(date '+%d.%m.%Y %H:%M')"
        local v; for v in S3_ENDPOINT S3_REGION S3_BUCKET S3_PREFIX S3_ACCESS_KEY S3_SECRET_KEY BACKUP_KEY; do printf '%s=%q\n' "$v" "${!v}"; done
        printf 'RESTORE_SNAPSHOT=latest\nASSUME_YES=1\nMOVE_OLD_IP=%q\n' "$(public_ip)"
      } >"$MOVE_FILE" )
      ok "Бэкап готов, приём почты здесь остановлен."
      printf '\n%s   На новом сервере (Debian 13, под root):%s\n' "$C_B" "$C_0"
      printf '   %sscp root@%s:%s /root/%s\n' "$C_V" "$(public_ip)" "$MOVE_FILE" "$C_0"
      printf '   %scurl -fsSL %s -o install.sh && set -a && . %s && set +a && bash install.sh restore%s\n\n' "$C_V" "$DEFAULT_REPO_URL" "$MOVE_FILE" "$C_0"
      note "Потом на новом сервере: js-mail move dns — какие A-записи поменять и проверка, что они обновились."
      note "Передумали? Здесь: js-mail move cancel — почта снова начнёт приниматься."
      warn "В $MOVE_FILE ключ шифрования бэкапов и доступ к S3. Удалите его на обоих серверах после переезда." ;;
    cancel)
      require_root
      [[ -f "$MOVE_FLAG" ]] || note "Переезд не начинался."
      rm -f "$MOVE_FLAG" "$MOVE_FILE"
      compose "$STALWART_DIR" up -d >/dev/null 2>&1 || die "Не удалось запустить Stalwart."
      ok "Переезд отменён: почта снова принимается на этом сервере." ;;
    dns)
      ip=$(public_ip)
      old=""; [[ ! -r "$MOVE_FILE" ]] || old=$(sed -n 's/^MOVE_OLD_IP=//p' "$MOVE_FILE" | tr -d "'\"")
      hdr "🌐 DNS ДЛЯ ПЕРЕЕЗДА"
      [[ -z "$old" || "$old" == "$ip" ]] || note "Старый сервер: $old → новый: $ip"
      if move_dns_table "$ip"; then
        ok "Все A-записи указывают на этот сервер."
        note "Осталось: PTR (обратная запись) у хостинга — $ip → $MAIL_HOSTNAME; затем js-mail install — выпустит сертификаты."
        rm -f "$MOVE_FILE"
      else
        note "Поменяйте отмеченные ✖ A-записи у регистратора на $ip (MX, SPF и DKIM менять не нужно — они ссылаются на имена)."
        note "Записи обновляются от минут до нескольких часов. Проверить снова: js-mail move dns"
        note "PTR (обратная запись) — у хостинга нового сервера: $ip → $MAIL_HOSTNAME."
      fi ;;
    *) die "Использование: js-mail move [start] | dns | cancel" ;;
  esac
)
