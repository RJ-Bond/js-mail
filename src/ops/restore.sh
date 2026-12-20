# ============================================================================
# Восстановление из S3
# ============================================================================
do_restore() (
  require_debian13
  export DEBIAN_FRONTEND=noninteractive
  ensure_backup_tools
  # Параметры можно передать окружением (S3_*, BACKUP_KEY) — тогда вопросов не будет
  if ! s3_configured && has_tty; then
    ask_s3_params
    ask_secret BACKUP_KEY "Ключ шифрования бэкапов" "$BACKUP_KEY"
  fi
  s3_configured || die "Укажите S3_ENDPOINT, S3_BUCKET, S3_ACCESS_KEY, S3_SECRET_KEY и BACKUP_KEY."

  local snaps
  if ! snaps=$(rs snapshots --json --tag js-mail 2>&1); then
    die "Не удалось прочитать бэкапы — неверный ключ шифрования или параметры S3. ($(jq -r '.message // empty' <<<"$snaps" 2>/dev/null | head -n 1 || true))"
  fi
  local -a ids=()
  mapfile -t ids < <(jq -r 'sort_by(.time) | reverse | .[] | "\(.short_id)\t\(.time)\t\(.hostname)"' <<<"$snaps")
  [[ ${#ids[@]} -gt 0 ]] || die "В $(restic_repo) нет снимков js-mail."

  local choice="${RESTORE_SNAPSHOT:-}" i num sid stime shost
  if [[ -z "$choice" ]]; then
    printf '\n📚 Доступные снимки (сначала новые):\n'
    for i in "${!ids[@]}"; do
      if (( i >= 20 )); then break; fi
      IFS=$'\t' read -r sid stime shost <<<"${ids[$i]}"
      printf '  %2d) %s  %s  %s\n' "$((i + 1))" "$sid" "$(date -d "$stime" '+%d.%m.%Y %H:%M')" "$shost"
    done
    ask num "Номер снимка" "1"
    [[ "$num" =~ ^[1-9][0-9]*$ && $num -le ${#ids[@]} ]] || die "Неверный номер."
    choice=$(cut -f1 <<<"${ids[$((num - 1))]}")
  fi

  log "Проверка целостности хранилища (без изменений на диске)..."
  rs check >/dev/null 2>&1 || die "Хранилище повреждено (restic check). Ничего не изменено."
  local -a vols=()
  mapfile -t vols < <(rs ls "$choice" /var/lib/docker/volumes 2>/dev/null \
    | sed -n 's#^/var/lib/docker/volumes/\([^/]*\)$#\1#p' | sort -u)

  danger "ВОССТАНОВЛЕНИЕ ИЗ СНИМКА $choice" \
    "Будут ЗАМЕНЕНЫ данными из снимка:" \
    "• почта Stalwart — письма, пришедшие после снимка, пропадут" \
    "• настройки и сертификаты Nginx Proxy Manager" \
    "• файлы и база Nextcloud" \
    "Сервисы на время восстановления остановятся."
  if [[ "${ASSUME_YES:-0}" != "1" ]]; then
    local answer
    ask answer "Для продолжения введите ДА"
    [[ "$answer" == "ДА" ]] || die "Отменено."
  fi

  prepare_packages_for_restore
  acquire_lock
  setup_docker
  setup_firewall
  ensure_networks

  log "Остановка сервисов..."
  local -a children=()
  if [[ -f "$NPM_DIR/compose.yaml" ]]; then compose "$NPM_DIR" down || true; fi
  if [[ -f "$STALWART_DIR/compose.yaml" ]]; then compose "$STALWART_DIR" down || true; fi
  if [[ -f "$AIO_DIR/compose.yaml" ]]; then compose "$AIO_DIR" down || true; fi
  if [[ -f "$RC_DIR/compose.yaml" ]]; then compose "$RC_DIR" down || true; fi
  mapfile -t children < <(docker ps -a --format '{{.Names}}' | grep '^nextcloud-aio-' || true)
  if [[ ${#children[@]} -gt 0 ]]; then docker rm -f "${children[@]}" >/dev/null; fi

  local ts d v
  ts=$(date +%Y%m%d-%H%M%S)
  for d in "$NPM_DIR" "$STALWART_DIR" "$AIO_DIR" "$RC_DIR"; do
    if [[ -d "$d" ]]; then mv "$d" "$d.pre-restore-$ts"; fi
  done
  for v in "${vols[@]}"; do
    if docker volume inspect "$v" >/dev/null 2>&1; then docker volume rm -f "$v" >/dev/null; fi
    docker volume create "$v" >/dev/null
  done

  log "📥 Восстановление файлов..."
  rs restore "$choice" --target / --exclude "$SELF_PATH" --exclude "$BACKUP_ENV" \
    || die "restic restore завершился с ошибкой. Прежние каталоги: *.pre-restore-$ts"

  # Настройки берём из восстановленных файлов
  local keep_endpoint="$S3_ENDPOINT" keep_region="$S3_REGION" keep_bucket="$S3_BUCKET" keep_prefix="$S3_PREFIX"
  local keep_ak="$S3_ACCESS_KEY" keep_sk="$S3_SECRET_KEY" keep_key="$BACKUP_KEY"
  load_env
  S3_ENDPOINT="$keep_endpoint"; S3_REGION="$keep_region"; S3_BUCKET="$keep_bucket"; S3_PREFIX="$keep_prefix"
  S3_ACCESS_KEY="$keep_ak"; S3_SECRET_KEY="$keep_sk"; BACKUP_KEY="$keep_key"
  save_backup
  [[ -n "$MAIL_HOSTNAME" ]] || die "В снимке нет $CLUSTER_ENV."
  prepare_system
  write_backup_cron

  log "Запуск сервисов..."
  compose "$STALWART_DIR" up -d
  compose "$NPM_DIR" up -d
  if [[ -f "$RC_DIR/compose.yaml" ]]; then compose "$RC_DIR" up -d || true; fi
  if [[ -f "$AIO_DIR/compose.yaml" ]]; then compose "$AIO_DIR" up -d; fi
  if stalwart_wait soft && st_has_auth; then
    st_ensure_api_key || true
    st_configure || true
  fi
  if [[ -f "$AIO_DIR/compose.yaml" ]]; then
  log "Жду готовности Nextcloud AIO..."
  local started=0
  for i in $(seq 1 12); do
    sleep 10
    if aio_script --env STOP_CONTAINERS=0 --env START_CONTAINERS=1; then started=1; break; fi
  done
  if [[ $started -ne 1 ]]; then
    warn "Контейнеры Nextcloud не запущены автоматически: откройте https://$(public_ip):8080 и нажмите «Start containers»."
  fi
  fi

  ok "♻️  Восстановление завершено. Прежние каталоги сохранены с суффиксом .pre-restore-$ts."
  warn "Если IP сервера сменился — обновите A-записи и PTR: js-mail move dns покажет, какие именно."
  notify "$(mx_msg "♻️" "Сервер восстановлен из бэкапа" "📸 Снимок: <code>$(h "$choice")</code>" "🌐 Если IP сменился — обновите A-записи и PTR")"
)

prepare_packages_for_restore() {
  apt-get update
  apt_install curl ca-certificates gnupg ufw jq openssl restic tar zstd util-linux iptables
}

