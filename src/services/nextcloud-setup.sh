# ============================================================================
# Nextcloud: веб-почта и действия после первого запуска
# ============================================================================
nc_occ() { docker exec --user www-data nextcloud-aio-nextcloud php occ "$@"; }

# Nextcloud развёрнут через мастер AIO и установлен
nc_ready() {
  command -v docker >/dev/null 2>&1 && container_running nextcloud-aio-nextcloud || return 1
  nc_occ status --output=json 2>/dev/null | jq -e '.installed == true' >/dev/null 2>&1
}

# Приложение «Почта» и автоподключение ящиков: пользователь Nextcloud с email
# name@домен видит свой ящик, если пароль в Nextcloud совпадает с паролем ящика.
nc_webmail_setup() {
  if ! nc_ready; then
    log "Nextcloud ещё не запущен — веб-почта подключится автоматически после его запуска."
    return 0
  fi
  local list d id args
  if ! nc_occ app:list --output=json 2>/dev/null | jq -e '.enabled.mail' >/dev/null 2>&1; then
    if nc_occ app:install mail >/dev/null 2>&1 || nc_occ app:enable mail >/dev/null 2>&1; then
      ok "Nextcloud: установлено приложение «Почта»."
    else
      warn "Nextcloud: не удалось установить приложение «Почта» (нет доступа к магазину приложений?)."
      return 1
    fi
  fi
  list=$(nc_occ mail:provisioning:list --json 2>/dev/null || true)
  jq -e 'type == "array"' >/dev/null 2>&1 <<<"$list" || list='[]'
  while read -r d; do
    [[ -n "$d" ]] || continue
    args=(--email-template='%EMAIL%'
      --imap-user='%EMAIL%' --imap-host="$MAIL_HOSTNAME" --imap-port=993 --imap-ssl-mode=ssl
      --smtp-user='%EMAIL%' --smtp-host="$MAIL_HOSTNAME" --smtp-port=465 --smtp-ssl-mode=ssl
      --sieve-user='%EMAIL%' --sieve-host="$MAIL_HOSTNAME" --sieve-port=4190 --sieve-ssl-mode=tls
      --no-master-password)
    id=$(jq -r --arg d "$d" '.[] | select(.provisioningDomain == $d) | .id' <<<"$list" | head -n 1)
    if [[ -z "$id" ]]; then
      if nc_occ mail:provisioning:create --provisioning-domain="$d" "${args[@]}" >/dev/null 2>&1; then
        ok "Nextcloud: веб-почта для @$d подключена."
      else
        warn "Nextcloud: не удалось настроить веб-почту для @$d."
      fi
    else
      nc_occ mail:provisioning:update "$id" "${args[@]}" >/dev/null 2>&1 || true
    fi
  done < <(mail_domains)
  # Настройки для доменов, которых больше нет
  while read -r id; do
    [[ -n "$id" ]] && nc_occ mail:provisioning:delete "$id" --force >/dev/null 2>&1 || true
  done < <(jq -r --arg l " $(mail_domains | tr '\n' ' ') " \
    '.[] | .provisioningDomain as $p | select(($l | contains(" " + $p + " ")) | not) | .id' <<<"$list" 2>/dev/null)
}

do_webmail() (
  [[ -n "$MAIL_DOMAIN" ]] || die "Сначала выполните установку."
  case "${1:-}" in
    roundcube|rc) require_root; webmail_switch roundcube "${2:-}"; return ;;
    nextcloud|nc) require_root; webmail_switch nextcloud "${2:-}"; return ;;
    status) webmail_status; return ;;
    ""|setup) ;;
    *) die "Использование: js-mail webmail [status | roundcube | nextcloud] [домен]" ;;
  esac
  if wm_rc; then
    rc_deploy && webmail_status
    return
  fi
  nc_webmail_setup
  if nc_ready; then
    note "Как пользоваться: пользователю Nextcloud укажите email вида имя@${MAIL_DOMAIN}"
    note "(«Пользователи» → email) и тот же пароль, что у почтового ящика. Ящик появится"
    note "в приложении «Почта» при следующем входе в Nextcloud."
  fi
)

AIO_READY_FLAG="$BASE_DIR/aio-ready"

# Порты, открытые снаружи к контейнерам: после запуска Nextcloud мастер AIO (8080)
# доступен только из локальной сети и через SSH-туннель
public_tcp_ports() {
  local p out=""
  for p in $PUBLIC_CONTAINER_PORTS; do
    if [[ "$p" == "8080" ]] && { wm_rc || [[ -f "$AIO_READY_FLAG" ]]; }; then continue; fi
    if [[ "$p" == "3478" ]] && wm_rc; then continue; fi
    out+="$p "
  done
  printf '%s' "${out% }"
}

# Однократно после того, как Nextcloud запущен в мастере AIO
aio_post_deploy() {
  [[ -f "$AIO_READY_FLAG" ]] && return 0
  nc_ready || return 0
  log "Nextcloud запущен — завершаю настройку."
  nc_webmail_setup || true
  touch "$AIO_READY_FLAG"
  setup_nextcloud_fail2ban || true
  ufw delete allow 8080/tcp >/dev/null 2>&1 || true
  setup_docker_firewall >/dev/null 2>&1 || warn "Не удалось обновить правила портов Docker."
  ok "Мастер AIO (порт 8080) закрыт из интернета; он доступен из локальной сети и через SSH-туннель."
  notify_info "$(mx_msg "☁️" "Nextcloud запущен" "🌐 $(h "https://$NC_DOMAIN")" "✉️ Веб-почта подключена" "🔒 Мастер AIO закрыт из интернета")" "" full
}

