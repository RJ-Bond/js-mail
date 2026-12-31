# ============================================================================
# Обновления
# ============================================================================
# Запоминаем образы работающих контейнеров, чтобы можно было откатиться
save_rollback_images() {
  local id
  id=$(docker inspect -f '{{.Image}}' npm 2>/dev/null || true)
  if [[ -n "$id" ]]; then docker tag "$id" "$ROLLBACK_NPM"; fi
  id=$(docker inspect -f '{{.Image}}' stalwart-mail 2>/dev/null || true)
  if [[ -n "$id" ]]; then docker tag "$id" "$ROLLBACK_STALWART"; fi
  date +%s >"$BASE_DIR/rollback-ts"
}

# rollback_service npm|stalwart — вернуть образ, сохранённый перед обновлением
rollback_service() {
  local svc="$1" saved image dir
  case "$svc" in
    npm)      saved="$ROLLBACK_NPM"; image="$NPM_IMAGE"; dir="$NPM_DIR" ;;
    stalwart) saved="$ROLLBACK_STALWART"; image="$STALWART_IMAGE"; dir="$STALWART_DIR" ;;
  esac
  docker image inspect "$saved" >/dev/null 2>&1 || { warn "Нет сохранённой версии $svc для отката."; return 1; }
  docker tag "$saved" "$image"
  compose "$dir" up -d --pull never --force-recreate
}

# update_service npm|stalwart — обновить, проверить и при сбое откатить
update_service() {
  local svc="$1" dir before after
  case "$svc" in
    npm) dir="$NPM_DIR" ;;
    stalwart) dir="$STALWART_DIR" ;;
  esac
  before=$(docker inspect -f '{{.Image}}' "$([[ $svc == npm ]] && echo npm || echo stalwart-mail)" 2>/dev/null || true)
  compose "$dir" pull
  compose "$dir" up -d
  after=$(docker inspect -f '{{.Image}}' "$([[ $svc == npm ]] && echo npm || echo stalwart-mail)" 2>/dev/null || true)
  if [[ "$before" == "$after" ]]; then
    ok "$svc: уже последняя версия."
    return 0
  fi
  if { [[ $svc == npm ]] && npm_wait soft; } || { [[ $svc == stalwart ]] && stalwart_wait soft; }; then
    ok "$svc обновлён."
    return 0
  fi
  err "$svc не запустился после обновления — откатываю на прежнюю версию."
  if rollback_service "$svc"; then
    notify "$(mx_msg "⚠️" "Обновление не удалось — откат выполнен" "📦 Сервис: <b>$(h "$svc")</b>" "↩️ Работает прежняя версия")"
  else
    notify "$(mx_msg "🚨" "Сервис не запускается!" "📦 $(h "$svc") не стартовал после обновления, откат тоже не удался." "🩺 Проверьте: <code>js-mail health</code>")"
  fi
  return 1
}

do_update() (
  [[ -f "$NPM_DIR/compose.yaml" && -f "$STALWART_DIR/compose.yaml" ]] || die "Сначала выполните установку."
  # Свежий бэкап перед обновлением: если что-то пойдёт не так, есть к чему вернуться
  if [[ "${1:-}" == "--no-backup" ]]; then UPDATE_NO_BACKUP=1; fi
  local nsteps=10
  if s3_configured && [[ "${UPDATE_NO_BACKUP:-0}" != "1" ]]; then nsteps=11; fi
  steps_begin "$nsteps"
  if s3_configured && [[ "${UPDATE_NO_BACKUP:-0}" != "1" ]]; then
    step "💾 Бэкап перед обновлением"
    if ! do_backup; then
      warn "Бэкап перед обновлением не выполнен."
      if has_tty && confirm "Обновлять без свежего бэкапа?"; then
        warn "Продолжаю без бэкапа."
      else
        die "Обновление отменено. Обновить без бэкапа: js-mail update --no-backup"
      fi
    fi
  elif ! s3_configured; then
    note "Бэкапы не настроены — обновление идёт без страховочной копии (настроить: js-mail backup-setup)."
  fi
  acquire_lock
  local failed=0
  install_ru_ca
  step "🛡️  Защита и настройки"
  setup_docker_firewall
  setup_journald
  # Переход на закреплённую ветку NPM 2.x и прочие изменения compose
  write_npm_compose 0
  write_stalwart_compose ""
  save_rollback_images
  step "🔀 Nginx Proxy Manager"
  update_service npm || failed=1
  step "📮 Stalwart"
  update_service stalwart || failed=1
  # Compose не пересоздаёт контейнер из-за смены псевдонимов сети — проверяем сами
  if container_running stalwart-mail && ! grep -qwF "$MAIL_HOSTNAME" < <(docker inspect stalwart-mail \
      -f '{{range .NetworkSettings.Networks}}{{range .Aliases}}{{.}} {{end}}{{end}}' 2>/dev/null); then
    compose "$STALWART_DIR" up -d --force-recreate
    stalwart_wait soft || true
  fi
  if container_running stalwart-mail && st_has_auth; then
    st_ensure_api_key || true
    st_configure || true
  fi
  step "🧰 Служебные образы"
  docker pull -q "$STALWART_CLI_IMAGE" >/dev/null || warn "Не удалось обновить stalwart-cli."
  if wm_rc; then
    step "✉️  Roundcube"
    rc_deploy pull || true
  else
  step "☁️  Nextcloud AIO"
  if aio_deployed; then
    aio_script --env AUTOMATIC_UPDATES=1 \
      || warn "AIO обновляется сам или вернул ошибку — проверьте https://$(public_ip):8080"
  elif [[ -f "$AIO_DIR/compose.yaml" ]]; then
    write_aio_compose
    compose "$AIO_DIR" pull
    compose "$AIO_DIR" up -d
  fi
  fi
  step "🔐 Сертификаты"
  npm_wait soft || true
  do_sync_certs
  step "✉️  Веб-почта и защита входа"
  if wm_rc; then
    setup_roundcube_fail2ban || true
  elif [[ -f "$AIO_READY_FLAG" ]]; then
    nc_webmail_setup || true
    setup_nextcloud_fail2ban || true
  else
    aio_post_deploy || true
  fi
  setup_cron_jobs
  step "🧹 Очистка неиспользуемых образов"
  # Метка от версий js-mail до 1.1 (теперь NPM закреплён на ветке 2.x)
  if [[ "$NPM_IMAGE" != "jc21/nginx-proxy-manager:latest" ]]; then
    docker image rm jc21/nginx-proxy-manager:latest >/dev/null 2>&1 || true
  fi
  docker image prune -f
  refresh_container_updates || true
  if [[ $failed -eq 0 ]]; then
    date +%s >"$BASE_DIR/last-update" 2>/dev/null || true
    steps_end "Обновление завершено"
    note "Откатиться можно командой: js-mail rollback"
    notify_info "$(mx_msg "🔄" "Контейнеры обновлены" "📦 Stalwart, Nginx Proxy Manager, $(if wm_rc; then echo Roundcube; else echo Nextcloud AIO; fi)" "↩️ Откатить: <code>js-mail rollback</code>")"
  else
    warn "Часть сервисов не обновилась и была возвращена на прежнюю версию."
    exit 1
  fi
)

do_rollback() (
  acquire_lock
  local ts
  [[ -r "$BASE_DIR/rollback-ts" ]] || die "Обновлений через js-mail ещё не было — откатываться не к чему."
  ts=$(<"$BASE_DIR/rollback-ts")
  warn "NPM и Stalwart будут возвращены к версиям до обновления от $(date -d "@$ts" '+%d.%m.%Y %H:%M')."
  warn "Данные не меняются; при следующем «js-mail update» версии снова обновятся."
  if [[ "${ASSUME_YES:-0}" != "1" ]]; then
    confirm "Выполнить откат?" || die "Отменено."
  fi
  rollback_service npm && npm_wait soft && ok "NPM возвращён к прежней версии."
  rollback_service stalwart && stalwart_wait soft && ok "Stalwart возвращён к прежней версии."
  notify "$(mx_msg "↩️" "Откат выполнен" "📦 NPM и Stalwart возвращены к прежним версиям")"
)

do_uninstall() (
  require_root
  local mode answer
  cat <<EOF

🗑  Удаление js-mail
  1) Удалить контейнеры и служебные файлы, СОХРАНИТЬ данные
     (почта, файлы Nextcloud, настройки остаются в /opt и томах Docker — можно установить заново)
  2) Удалить ВСЁ, включая почту, файлы Nextcloud и сертификаты (необратимо!)
  0) Отмена
EOF
  mode="${UNINSTALL_MODE:-}"
  [[ -n "$mode" ]] || ask mode "Выбор" "0"
  case "$mode" in
    1) ;;
    2) danger "ПОЛНОЕ УДАЛЕНИЕ" \
         "Безвозвратно удалятся:" \
         "• все письма, календари и контакты" \
         "• все файлы и база Nextcloud" \
         "• сертификаты, настройки и ключи DKIM" \
         "Бэкапы в S3 останутся — из них можно восстановиться."
       if [[ "${ASSUME_YES:-0}" != "1" ]]; then
         ask answer "Для подтверждения введите почтовый домен ($MAIL_DOMAIN)"
         [[ -n "$MAIL_DOMAIN" && "$answer" == "$MAIL_DOMAIN" ]] || die "Отменено."
       fi ;;
    *) die "Отменено." ;;
  esac
  acquire_lock

  step "Остановка и удаление контейнеров"
  local -a children=()
  if [[ -f "$NPM_DIR/compose.yaml" ]]; then compose "$NPM_DIR" down || true; fi
  if [[ -f "$STALWART_DIR/compose.yaml" ]]; then compose "$STALWART_DIR" down || true; fi
  if [[ -f "$AIO_DIR/compose.yaml" ]]; then compose "$AIO_DIR" down || true; fi
  if [[ -f "$RC_DIR/compose.yaml" ]]; then compose "$RC_DIR" down || true; fi
  mapfile -t children < <(docker ps -a --format '{{.Names}}' 2>/dev/null | grep '^nextcloud-aio-' || true)
  if [[ ${#children[@]} -gt 0 ]]; then docker rm -f "${children[@]}" >/dev/null; fi
  docker rm -f "$HOOK_NAME" "$RD_NAME" >/dev/null 2>&1 || true

  step "Удаление заданий и служб"
  rm -f /etc/cron.d/js-mail /etc/cron.d/js-mail-backup /etc/cron.d/js-mail-autoupdate /etc/logrotate.d/js-mail
  systemctl disable --now js-mail-docker-fw.service js-mail-bot.service js-mail-web.service js-mail-web.path >/dev/null 2>&1 || true
  rm -f "$FW_UNIT" "$FW_SCRIPT" "$BOT_UNIT" "$WEB_SVC" "$WEB_PATHU"
  systemctl daemon-reload || true

  if [[ "$mode" == "2" ]]; then
    step "Удаление данных"
    local v
    for v in $(docker volume ls -q --filter name=nextcloud_aio 2>/dev/null); do docker volume rm -f "$v" >/dev/null || true; done
    rm -rf "$NPM_DIR" "$STALWART_DIR" "$AIO_DIR" "$RC_DIR" "$RESTIC_CACHE"
    rm -f /etc/fail2ban/jail.d/js-mail-roundcube.local /etc/fail2ban/filter.d/js-mail-roundcube.conf
    docker network rm proxy-net nextcloud-aio >/dev/null 2>&1 || true
    docker rmi "$NPM_IMAGE" "$STALWART_IMAGE" "$STALWART_CLI_IMAGE" "$AIO_IMAGE" "$RC_IMAGE" "$IMAPSYNC_IMAGE" \
      "$ROLLBACK_NPM" "$ROLLBACK_STALWART" >/dev/null 2>&1 || true
    rm -rf "$BASE_DIR"
    rm -f "$LINK_PATH"
    ok "js-mail и все его данные удалены."
  else
    rm -f "$LINK_PATH"
    ok "Контейнеры удалены, данные сохранены в $NPM_DIR, $STALWART_DIR, $BASE_DIR и томах nextcloud_aio_*."
    note "Чтобы вернуть всё как было: sudo bash $SELF_PATH install"
  fi
  note "Docker, UFW, Fail2ban и системные настройки оставлены как есть."
  note "Бэкапы в S3 не тронуты."
)

# ----------------------------------------------------------------------------
# Автообновление: JS Mail — каждую ночь, контейнеры — по воскресеньям (с бэкапом)
# ----------------------------------------------------------------------------
AUTOUPDATE_FILE="$BASE_DIR/autoupdate"
AUTOUPDATE_CRON="/etc/cron.d/js-mail-autoupdate"
AUTOUPDATE_LOG="/var/log/js-mail-autoupdate.log"

# Нужна ли перезагрузка (новое ядро или флаг Debian); печатает причину
reboot_needed() {
  local run newest
  run=$(uname -r)
  newest=$(find /boot -maxdepth 1 -name 'vmlinuz-*' -printf '%f\n' 2>/dev/null | sed 's/^vmlinuz-//' | sort -V | tail -n 1)
  if [[ -n "$newest" && "$newest" != "$run" ]]; then
    printf 'новое ядро %s (работает %s)' "$newest" "$run"
    return 0
  fi
  if [[ -f /run/reboot-required ]]; then printf 'обновления системы'; return 0; fi
  return 1
}

reboot_busy() { pgrep -x restic >/dev/null 2>&1 || pgrep -f 'migrate-run' >/dev/null 2>&1; }

do_reboot() (
  local why=""
  if why=$(reboot_needed); then warn "Нужна перезагрузка: $why"; else log "Перезагрузка сейчас не требуется."; fi
  if reboot_busy; then warn "Сейчас идёт бэкап или перенос почты — лучше дождаться окончания."; fi
  if [[ "${1:-}" != "--yes" ]]; then
    has_tty || die "Подтвердите: js-mail reboot --yes"
    confirm "Перезагрузить сервер сейчас? Почта и сайты будут недоступны 1–3 минуты" || { log "Отменено."; return 0; }
  fi
  date +%s >"$BASE_DIR/reboot-planned"
  notify "$(mx_msg "🔁" "Сервер перезагружается" "🧩 $(h "${why:-по команде администратора}")")"
  log "Перезагрузка… Подключитесь снова через 1–3 минуты; когда сервер поднимется, придёт сообщение в MAX."
  sync
  systemctl reboot
)

# Ночная перезагрузка, если её требуют обновления Debian (включается: autoupdate reboot on)
autoupdate_reboot() {
  local why
  autoupdate_has reboot || return 0
  why=$(reboot_needed) || { log "Перезагрузка не требуется."; return 0; }
  if reboot_busy; then log "Перезагрузка отложена до следующей ночи: идёт бэкап или перенос почты."; return 0; fi
  log "Перезагрузка: $why"
  date +%s >"$BASE_DIR/reboot-planned"
  notify "$(mx_msg "🔁" "Плановая перезагрузка сервера" "🧩 Причина: $(h "$why")" "⏱ Почта и сайты недоступны 1–3 минуты; письма за это время отправители доставят повторно.")"
  sync
  systemctl reboot
}

# Сообщение в MAX после перезагрузки сервера: плановой или нет (питание, сбой)
BOOT_STATE="$BASE_DIR/last-boot"
boot_check() {
  local n="$1" bt prev=0 planned=0 l
  bt=$(awk '$1 == "btime" { print $2 }' /proc/stat 2>/dev/null)
  [[ "$bt" =~ ^[0-9]+$ ]] || return 0
  [[ -r "$BOOT_STATE" ]] && prev=$(<"$BOOT_STATE")
  [[ "$prev" =~ ^[0-9]+$ ]] || prev=0
  echo "$bt" >"$BOOT_STATE"
  (( prev > 0 && (bt - prev > 120 || prev - bt > 120) )) || return 0
  [[ -f "$BASE_DIR/reboot-planned" ]] && planned=1
  rm -f "$BASE_DIR/reboot-planned"
  if (( n == 0 )); then l="✅ Все службы работают"; else l="⚠️ Проблем: $n — подробно: <code>js-mail health</code>"; fi
  if (( planned )); then
    max_info "$(mx_msg "🔁" "Сервер перезагружен" "🧩 Ядро: $(h "$(uname -r)")" "$l")" || true
  else
    max_send "$(mx_msg "⚡" "Сервер был перезапущен" "🕒 Включился: $(date -d "@$bt" '+%d.%m %H:%M')" \
      "Перезапуск не через JS Mail: отключение питания, сбой или перезагрузка вручную." "$l")" || true
  fi
}

autoupdate_has() { [[ -r "$AUTOUPDATE_FILE" ]] && grep -qw "$1" "$AUTOUPDATE_FILE"; }

# Какие из слов уже включены (через пробел, с пробелом впереди)
au_keep() { local w out=""; for w in "$@"; do if autoupdate_has "$w"; then out+=" $w"; fi; done; printf '%s' "$out"; }

autoupdate_write() {
  local what="$1"
  what="${what# }"
  if [[ -z "$what" ]]; then
    rm -f "$AUTOUPDATE_FILE" "$AUTOUPDATE_CRON"
    return 0
  fi
  printf '%s\n' "$what" >"$AUTOUPDATE_FILE"
  printf '%s\n' "SHELL=/bin/bash" "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
    "30 4 * * * root $LINK_PATH autoupdate run >> $AUTOUPDATE_LOG 2>&1" >"$AUTOUPDATE_CRON"
  chmod 644 "$AUTOUPDATE_CRON"
}

autoupdate_status() {
  if autoupdate_has script; then
    ok "JS Mail обновляется автоматически каждую ночь в 04:30."
  else
    kv "🤖" "JS Mail" "обновляется вручную (пункт 14)"
  fi
  if autoupdate_has containers; then
    ok "Контейнеры обновляются по воскресеньям в 04:30: сначала бэкап, при сбое — автооткат."
  else
    kv "📦" "Контейнеры" "обновляются вручную (пункт 13)"
  fi
  if autoupdate_has reboot; then
    ok "Сервер сам перезагружается ночью, когда этого требуют обновления Debian (новое ядро)."
  else
    kv "🔁" "Перезагрузка" "вручную: js-mail reboot (когда нужна — сообщит проверка здоровья)"
  fi
  note "О каждом автообновлении приходит сообщение в MAX. Журнал: $AUTOUPDATE_LOG"
}

do_autoupdate() (
  local sub="${1:-status}" arg="${2:-}"
  case "$sub" in
    on)
      autoupdate_write "script$(au_keep containers reboot)"
      ok "Автообновление JS Mail включено: каждую ночь в 04:30, о новой версии — сообщение в MAX."
      note "Почту и данные обновление скрипта не трогает. Вернуть прежнюю версию: cp $SELF_PATH.bak $SELF_PATH" ;;
    containers)
      case "$arg" in
        on)
          s3_configured || die "Сначала настройте бэкапы в S3 (js-mail backup-setup): перед обновлением контейнеров делается бэкап."
          autoupdate_write "script containers$(au_keep reboot)"
          ok "Включено: JS Mail — каждую ночь, контейнеры — по воскресеньям в 04:30 (бэкап → обновление → автооткат при сбое)." ;;
        off)
          autoupdate_write "$(au_keep script reboot)"
          ok "Автообновление контейнеров выключено." ;;
        *) die "Использование: js-mail autoupdate containers on|off" ;;
      esac ;;
    reboot)
      case "$arg" in
        on)
          autoupdate_write "$(au_keep script containers) reboot"
          ok "Включено: если обновления Debian требуют перезагрузки, сервер перезагрузится сам в 04:30."
          note "Перед перезагрузкой и после неё придёт сообщение в MAX. Во время бэкапа или переноса почты — откладывается." ;;
        off)
          autoupdate_write "$(au_keep script containers)"
          ok "Автоперезагрузка выключена: о необходимости перезагрузки сообщит проверка здоровья." ;;
        *) die "Использование: js-mail autoupdate reboot on|off" ;;
      esac ;;
    off)
      autoupdate_write ""
      ok "Автообновление выключено: о новых версиях по-прежнему придёт сообщение в MAX." ;;
    status) hdr "🤖 АВТООБНОВЛЕНИЕ"; autoupdate_status ;;
    run) autoupdate_run; autoupdate_reboot ;;
    containers-run) autoupdate_containers; autoupdate_reboot ;;
    *) die "Использование: js-mail autoupdate on|off|status | containers on|off | reboot on|off" ;;
  esac
)

# Ночной запуск из cron
autoupdate_run() {
  local oldv="$JS_VERSION" newv tmp chl lines l
  printf '\n===== %s автообновление (JS Mail %s) =====\n' "$(date -Is)" "$oldv"
  if autoupdate_has script; then
    tmp=$(mktemp); chl=$(mktemp)
    if download_script "$tmp"; then
      newv=$(sed -n 's/^JS_VERSION="\([0-9][0-9.]*\)".*/\1/p' "$tmp" | head -n 1)
      if [[ -n "$newv" ]] && version_gt "$newv" "$oldv"; then
        lines=""
        if [[ "$DL_URL" == */install.sh ]] && curl -fsSL -m 20 "${DL_URL%/*}/CHANGELOG.md" -o "$chl" 2>/dev/null; then
          lines=$(changelog_since "$oldv" "$chl" | grep '^- ' | head -n 10 | sed -e 's/`//g' -e 's/^- //')
        fi
        if ASSUME_YES=1 do_self_update; then
          echo "$newv" >"$BASE_DIR/latest-notified"
          local -a L=("🏷️ <b>$oldv → $newv</b>")
          if [[ -n "$lines" ]]; then
            L+=("" "<b>Что нового:</b>")
            while IFS= read -r l; do L+=("• $(h "$l")"); done <<<"$lines"
          fi
          L+=("" "↩️ Вернуть прежнюю: <code>cp $SELF_PATH.bak $SELF_PATH</code>")
          notify_info "$(mx_msg "🤖" "JS Mail обновлён автоматически" "${L[@]}")" "" full
        else
          notify "$(mx_msg "⚠️" "Автообновление JS Mail не удалось" "🏷️ $oldv → $newv" "📄 <code>$AUTOUPDATE_LOG</code>")"
        fi
      else
        log "JS Mail $oldv — последняя версия."
      fi
    fi
    rm -f "$tmp" "$chl"
  fi
  # Контейнеры — по воскресеньям, уже новой версией скрипта
  if autoupdate_has containers && [[ "$(date +%u)" == "7" ]]; then
    exec "$SELF_PATH" autoupdate containers-run
  fi
}

autoupdate_containers() {
  local cu
  if ! s3_configured; then
    notify "$(mx_msg "⚠️" "Автообновление контейнеров пропущено" "💾 Бэкапы в S3 не настроены, а без бэкапа обновлять опасно." "⚙️ Настроить: <code>js-mail backup-setup</code>")"
    return 0
  fi
  refresh_container_updates || true
  cu=$(container_updates)
  if [[ -z "$cu" ]]; then log "Контейнеры: обновлений нет."; return 0; fi
  log "Контейнеры: есть обновления ($cu) — бэкап и обновление."
  # do_update сам делает бэкап, отменяется при его сбое и сообщает итог в MAX
  if ! do_update; then
    notify "$(mx_msg "⚠️" "Автообновление контейнеров не выполнено" "📦 $(h "${cu//,/, }")" "📄 <code>$AUTOUPDATE_LOG</code>" "🩺 Проверьте: <code>js-mail health</code>")"
  fi
}

autoupdate_submenu() {
  local c
  SUBMENU_BACK=0
  printf '\n🤖 Автообновление\n'
  autoupdate_status
  printf '\n  1) ✅ Обновлять JS Mail автоматически (каждую ночь)\n'
  printf '  2) 📦 Ещё и контейнеры по воскресеньям (бэкап → обновление → откат при сбое)\n'
  printf '  3) ⏸️  Контейнеры — снова вручную\n'
  printf '  4) 🔁 Перезагружать сервер ночью, когда нужно (новое ядро)\n'
  printf '  5) ⏸️  Перезагрузка — только вручную\n'
  printf '  6) 🔁 Перезагрузить сервер сейчас\n'
  printf '  7) ⛔ Выключить автообновление полностью\n  0) ↩️  Назад\n'
  read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
  case "$c" in
    1) run_action do_autoupdate on ;;
    2) run_action do_autoupdate containers on ;;
    3) run_action do_autoupdate containers off ;;
    4) run_action do_autoupdate reboot on ;;
    5) run_action do_autoupdate reboot off ;;
    6) run_action do_reboot ;;
    7) run_action do_autoupdate off ;;
    *) SUBMENU_BACK=1 ;;
  esac
}

# changelog_since ВЕРСИЯ ФАЙЛ — разделы «## X.Y.Z» CHANGELOG.md новее указанной версии
changelog_since() {
  awk -v cur="$1" '
    function newer(a, b,   x, y, i, n) {
      n = split(a, x, "."); split(b, y, ".")
      for (i = 1; i <= 3; i++) { if ((x[i] + 0) > (y[i] + 0)) return 1; if ((x[i] + 0) < (y[i] + 0)) return 0 }
      return 0
    }
    /^## / { show = newer($2, cur) }
    /^# / { next }
    show' "$2"
}

do_self_update() (
  local tmp chl newv
  tmp=$(mktemp)
  chl=$(mktemp)
  trap 'rm -f "$tmp" "$chl"' EXIT
  download_script "$tmp" || die "Обновление отменено."
  if cmp -s "$tmp" "$SELF_PATH"; then
    ok "У вас уже последняя версия ($JS_VERSION)."
    exit 0
  fi
  newv=$(sed -n 's/^JS_VERSION="\([0-9][0-9.]*\)".*/\1/p' "$tmp" | head -n 1)
  # Старая версия тоже подписана: вернуть её «обновлением» (вместе с её ошибками) нельзя — для этого есть self-rollback
  if [[ -n "$newv" ]] && version_gt "$JS_VERSION" "$newv"; then
    die "В репозитории версия $newv — старее вашей ($JS_VERSION). Обновление отменено."
  fi
  # Что нового: CHANGELOG.md из того же коммита, что и скачанный скрипт
  if [[ "$DL_URL" == */install.sh ]] && curl -fsSL -m 20 "${DL_URL%/*}/CHANGELOG.md" -o "$chl" 2>/dev/null \
      && [[ -n "$(changelog_since "$JS_VERSION" "$chl")" ]]; then
    hdr "🆕 ЧТО НОВОГО: $JS_VERSION → ${newv:-?}"
    changelog_since "$JS_VERSION" "$chl" | sed -e 's/^## \(.*\)/\n   ▶ \1/' -e '/^$/d' -e 's/`//g' -e 's/^- /     • /' -e 's/^  - /       – /'
    printf '\n'
  else
    log "Доступна версия ${newv:-?} (у вас $JS_VERSION)."
  fi
  if has_tty && [[ "${ASSUME_YES:-0}" != "1" ]]; then
    confirm "Обновить js-mail до ${newv:-новой версии}?" || { log "Отменено."; exit 0; }
  fi
  if [[ -f "$SELF_PATH" ]]; then cp -p "$SELF_PATH" "$SELF_PATH.bak"; fi
  install -m 755 "$tmp" "$SELF_PATH.new"
  mv -f "$SELF_PATH.new" "$SELF_PATH"
  ln -sfn "$SELF_PATH" "$LINK_PATH"
  if [[ -n "$newv" ]]; then printf '%s %s\n' "$(date +%s)" "$newv" >"$LATEST_STATE"; fi
  ok "js-mail обновлён до версии ${newv:-?}. Прежняя версия: $SELF_PATH.bak"
  # Новая версия донастраивает сервер (cron, служба бота) и перезапускает бота с новым кодом
  local pu
  if ! pu=$("$SELF_PATH" post-update 2>&1 </dev/null); then
    strip_ansi <<<"$pu" | grep -v '^[[:space:]]*$' | tail -n 6 | sed 's/^/    /' >&2
    warn "Часть донастройки не прошла — повторите: sudo js-mail post-update"
  fi
  if [[ -z "${INVOCATION_ID:-}" ]] && bot_active; then systemctl restart js-mail-bot 2>/dev/null || true; fi
)


# ---- Итог обновления js-mail — сообщением в MAX --------------------------------
# post-update новой версии оставляет метку, а бот (раз в минуту) через 90 секунд, когда службы поднялись,
# присылает короткий итог: что обновлено и всё ли работает. Не работает что-то — это уже тревога.
PU_MARK="$BASE_DIR/post-update-notice"   # время \t прежняя версия \t новая \t что не обновилось
post_update_mark() { # [ЧТО НЕ ОБНОВИЛОСЬ]
  local prev
  prev=$(sed -n 's/^JS_VERSION="\([0-9][0-9.]*\)".*/\1/p' "$SELF_PATH.bak" 2>/dev/null | head -n 1) || true   # .bak есть не всегда
  # «-» вместо пустого: read с IFS=табуляция склеивает пустые поля, и версия попала бы не в своё
  printf '%s\t%s\t%s\t%s\n' "$(date +%s)" "${prev:--}" "$JS_VERSION" "${1:-}" >"$PU_MARK" 2>/dev/null || true
}
post_update_notice() {
  local ts prev cur fails c n bad="" total=0 up=0 q="" msg
  local -a lines=()
  [[ -r "$PU_MARK" ]] || return 0
  IFS=$'\t' read -r ts prev cur fails <"$PU_MARK" || true
  [[ "$prev" != "-" ]] || prev=""
  if [[ "$cur" != "$JS_VERSION" || ! "$ts" =~ ^[0-9]+$ ]]; then rm -f "$PU_MARK"; return 0; fi
  (( $(date +%s) - ts >= 90 )) || return 0
  rm -f "$PU_MARK"
  for c in stalwart-mail:Почта npm:NPM; do
    n="${c#*:}"; c="${c%%:*}"; total=$((total + 1))
    if container_running "$c"; then up=$((up + 1)); else bad+="${bad:+, }$n"; fi
  done
  if systemctl is-enabled --quiet fail2ban 2>/dev/null; then
    total=$((total + 1))
    if systemctl is-active --quiet fail2ban; then up=$((up + 1)); else bad+="${bad:+, }Fail2ban"; fi
  fi
  if st_has_auth 2>/dev/null; then q=$(st_queue_people 2>/dev/null || true); fi
  lines+=("🏷️ <b>${prev:+$prev → }$cur</b>" "")
  if [[ -z "$bad" ]]; then lines+=("✅ Службы работают: $up из $total"); else lines+=("🛑 Не работают: <b>$(h "$bad")</b>"); fi
  [[ ! "$q" =~ ^[0-9]+$ ]] || lines+=("📬 Очередь отправки: $q")
  [[ -z "$fails" ]] || lines+=("⚠️ Не обновилось при донастройке: $(h "$fails")")
  lines+=("" "Полную проверку — кнопкой ниже.")
  msg=$(mx_msg "$([[ -z "$bad" && -z "$fails" ]] && echo 🔄 || echo ⚠️)" "JS Mail обновлён" "${lines[@]}")
  max_send "$msg" "$(kb "$(kb_row "🩺 Проверить|health" "🏠 Панель|menu")")" >/dev/null 2>&1 || true
}

# ----------------------------------------------------------------------------
# Обновления Debian: что ждёт установки (и сколько из них — безопасность), нужна ли перезагрузка.
# Проверка — раз в 6 часов из js-mail health (apt-get update + пробный upgrade), результат в кэше
# ----------------------------------------------------------------------------
OS_UPD_CACHE="$BASE_DIR/os-upd.json"
os_upd_check() {
  local l n s pk ua=""
  timeout 300 apt-get update -qq >/dev/null 2>&1 || true
  l=$(apt-get -s -o Debug::NoLocking=1 dist-upgrade 2>/dev/null | grep '^Inst ' || true)
  n=$(grep -c . <<<"$l" || true); s=$(grep -ci 'security' <<<"$l" || true)
  pk=$(awk '{ print $2 }' <<<"$l" | head -n 15 | paste -sd' ' -)
  [[ -r /var/log/unattended-upgrades/unattended-upgrades.log ]] && ua=$(grep -E '^[0-9]{4}-' /var/log/unattended-upgrades/unattended-upgrades.log | tail -n 1 | cut -c1-19)
  jq -cn --argjson n "${n:-0}" --argjson s "${s:-0}" --arg p "$pk" --arg ua "$ua" --arg ts "$(date +%s)" \
    --arg au "$(systemctl is-enabled unattended-upgrades 2>/dev/null)" \
    '{n: $n, sec: $s, pkgs: ($p | split(" ") | map(select(. != ""))), ts: ($ts | tonumber), auto: ($au == "enabled"),
      ua: (if $ua == "" then 0 else ($ua | sub(" "; "T") + "Z" | try fromdateiso8601 catch 0) end)}' >"$OS_UPD_CACHE.tmp" \
    && mv -f "$OS_UPD_CACHE.tmp" "$OS_UPD_CACHE"
}
os_upd_refresh() { # раз в 6 часов, в фоне
  local t; t=$(stat -c %Y "$OS_UPD_CACHE" 2>/dev/null || echo 0)
  (( $(date +%s) - t > 21600 )) || return 0
  ( os_upd_check ) </dev/null >/dev/null 2>&1 &
}
os_upd_json() {
  local why=""
  why=$(reboot_needed 2>/dev/null) || why=""
  jq -c --arg r "$why" '. + {reboot: $r}' "$OS_UPD_CACHE" 2>/dev/null || jq -cn --arg r "$why" '{n: null, reboot: $r}'
}
# Установить обновления Debian (как unattended-upgrades, но всё сразу); контейнеры не трогает
do_os_update() (
  require_root
  export DEBIAN_FRONTEND=noninteractive
  case "${1:-}" in
    --check|check)
      os_upd_check; local j; j=$(os_upd_json)
      kv "📦" "Обновлений Debian" "$(jq -r '.n // 0' <<<"$j") (безопасность: $(jq -r '.sec // 0' <<<"$j"))"
      kv "🔁" "Перезагрузка" "$(jq -r 'if .reboot != "" then "нужна — " + .reboot else "не нужна" end' <<<"$j")"
      return 0 ;;
  esac
  acquire_lock
  log "apt-get update…"
  timeout 600 apt-get update -qq || die "Не удалось обновить списки пакетов."
  log "Установка обновлений (настройки сервисов сохраняются)…"
  timeout 3600 apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold dist-upgrade || die "Обновление прервалось — повторите: js-mail os-update"
  apt-get -y autoremove --purge >/dev/null 2>&1 || true
  os_upd_check
  local why
  if why=$(reboot_needed); then warn "Нужна перезагрузка: $why — js-mail reboot"; else ok "Система обновлена, перезагрузка не нужна."; fi
)
