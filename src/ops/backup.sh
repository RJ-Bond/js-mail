# ============================================================================
# S3-бэкапы (restic: шифрование AES-256, дедупликация, только изменения)
# ============================================================================
RESTIC_CACHE="/var/cache/restic"

restic_repo() {
  local ep="${S3_ENDPOINT%/}" p="${S3_PREFIX#/}"
  p="${p%/}"
  [[ -n "$ep" ]] || ep="https://s3.amazonaws.com"
  [[ "$ep" == http://* || "$ep" == https://* ]] || ep="https://$ep"
  printf 's3:%s/%s/%srestic' "$ep" "$S3_BUCKET" "${p:+$p/}"
}

# rs аргументы... — restic с параметрами из backup.env (секреты только в окружении)
rs() {
  AWS_ACCESS_KEY_ID="$S3_ACCESS_KEY" \
  AWS_SECRET_ACCESS_KEY="$S3_SECRET_KEY" \
  AWS_DEFAULT_REGION="${S3_REGION:-us-east-1}" \
  RESTIC_REPOSITORY="$(restic_repo)" \
  RESTIC_PASSWORD="$BACKUP_KEY" \
  RESTIC_CACHE_DIR="$RESTIC_CACHE" \
  restic -o "s3.region=${S3_REGION:-us-east-1}" "$@"
}

s3_configured() { [[ -n "$S3_BUCKET" && -n "$S3_ACCESS_KEY" && -n "$S3_SECRET_KEY" && -n "$BACKUP_KEY" ]]; }

ensure_backup_tools() {
  if ! command -v restic >/dev/null; then
    apt-get update -qq
    apt_install restic cron >/dev/null
  fi
}

ask_s3_params() {
  ask S3_ENDPOINT "S3 endpoint (например https://storage.yandexcloud.net)" "${S3_ENDPOINT:-https://storage.yandexcloud.net}"
  ask S3_REGION "Регион" "${S3_REGION:-ru-central1}"
  ask S3_BUCKET "Имя бакета (должен уже существовать)" "$S3_BUCKET"
  ask S3_PREFIX "Папка внутри бакета" "$S3_PREFIX"
  ask S3_ACCESS_KEY "Access Key ID" "$S3_ACCESS_KEY"
  ask_secret S3_SECRET_KEY "Secret Access Key" "$S3_SECRET_KEY"
  [[ -n "$S3_BUCKET" && -n "$S3_ACCESS_KEY" && -n "$S3_SECRET_KEY" ]] || die "Заполнены не все параметры S3."
}

write_backup_cron() {
  local hh="${BACKUP_TIME%:*}" mm="${BACKUP_TIME#*:}"
  cat >/etc/cron.d/js-mail-backup <<EOF
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
$((10#$mm)) $((10#$hh)) * * * root /usr/local/bin/js-mail backup >> /var/log/js-mail-backup.log 2>&1
40 5 * * 0 root /usr/local/bin/js-mail backup-check >> /var/log/js-mail-backup.log 2>&1
EOF
  chmod 644 /etc/cron.d/js-mail-backup
}

# Проверяет доступ к репозиторию; при отсутствии создаёт его. 0 — готов.
restic_ensure_repo() {
  local rc=0 out
  out=$(rs cat config 2>&1 >/dev/null) || rc=$?
  case "$rc" in
    0) return 0 ;;
    10) log "Создаю репозиторий бэкапов в $(restic_repo) ..."
        rs init >/dev/null || die "Не удалось создать репозиторий restic. Проверьте права ключа на запись." ;;
    12) die "Неверный ключ шифрования: в $(restic_repo) уже есть бэкапы с другим ключом." ;;
    *)  die "Нет доступа к $(restic_repo): $(tail -n 3 <<<"$out")" ;;
  esac
}

do_backup_setup() (
  ensure_backup_tools
  if has_tty && [[ -z "${ENV_OVERRIDE[S3_BUCKET]:-}" ]]; then
    ask_s3_params
    ask BACKUP_TIME "⏰ Время ночного бэкапа (ЧЧ:ММ, время сервера)" "$BACKUP_TIME"
    ask BACKUP_KEEP "📅 Сколько ежедневных копий хранить" "$BACKUP_KEEP"
    ask BACKUP_KEEP_WEEKLY "🗓️  Сколько еженедельных копий хранить" "$BACKUP_KEEP_WEEKLY"
    ask BACKUP_KEEP_MONTHLY "📆 Сколько ежемесячных копий хранить" "$BACKUP_KEEP_MONTHLY"
  fi
  [[ "$BACKUP_TIME" =~ ^([01]?[0-9]|2[0-3]):[0-5][0-9]$ ]] || die "Время должно быть в формате ЧЧ:ММ."
  local n
  for n in "$BACKUP_KEEP" "$BACKUP_KEEP_WEEKLY" "$BACKUP_KEEP_MONTHLY"; do
    [[ "$n" =~ ^[0-9]+$ ]] || die "Количество копий должно быть числом."
  done
  [[ "$BACKUP_KEEP" -ge 1 ]] || die "Храните хотя бы одну ежедневную копию."
  local new_key=0
  if [[ -z "$BACKUP_KEY" ]]; then BACKUP_KEY=$(openssl rand -hex 32); new_key=1; fi

  log "Проверка доступа к хранилищу..."
  restic_ensure_repo
  save_backup
  write_backup_cron
  ok "S3 настроен: бэкап ежедневно в $BACKUP_TIME, проверка целостности по воскресеньям."
  ok "Храним: $BACKUP_KEEP ежедневных, $BACKUP_KEEP_WEEKLY еженедельных, $BACKUP_KEEP_MONTHLY ежемесячных копий."
  if [[ $new_key -eq 1 ]]; then
    printf '\n%s🗝️  Ключ шифрования бэкапов (запишите и храните ВНЕ сервера):%s\n%s\n' "$C_Y" "$C_0" "$BACKUP_KEY"
  fi
)

backup_paths() {
  local p v mount
  for p in "$BASE_DIR" "$NPM_DIR" "$STALWART_DIR" "$AIO_DIR" "$RC_DIR"; do
    if [[ -d "$p" ]]; then printf '%s\n' "$p"; fi
  done
  for v in $(docker volume ls -q --filter name=nextcloud_aio 2>/dev/null); do
    mount=$(docker volume inspect -f '{{.Mountpoint}}' "$v")
    if [[ -d "$mount" ]]; then printf '%s\n' "$mount"; fi
  done
}

do_backup() (
  require_root
  s3_configured || die "Сначала настройте S3: js-mail backup-setup"
  ensure_backup_tools
  acquire_lock
  restic_ensure_repo

  local stopped_aio=0 stopped_stalwart=0 stopped_npm=0 success=0 t0 pre_id="" host
  local -a paths=() aio_running=()
  host=$(hostname -s)

  restart_services() {
    local c
    if [[ $stopped_stalwart -eq 1 ]]; then compose "$STALWART_DIR" start || warn "Не запустился Stalwart!"; stopped_stalwart=0; fi
    if [[ $stopped_aio -eq 1 ]]; then
      if ! aio_script --env STOP_CONTAINERS=0 --env START_CONTAINERS=1; then
        for c in "${aio_running[@]}"; do docker start "$c" >/dev/null || warn "Не запустился $c"; done
      fi
      stopped_aio=0
    fi
    if [[ $stopped_npm -eq 1 ]]; then compose "$NPM_DIR" start || warn "Не запустился NPM!"; stopped_npm=0; fi
  }
  on_exit() {
    local rc=$?
    set +e
    restart_services
    if [[ $success -ne 1 ]]; then
      BTN_RETRY=1 notify "$(mx_msg "❌" "Бэкап НЕ выполнен" "⚠️ Код ошибки: <code>$rc</code>" "📄 Журнал: <code>/var/log/js-mail-backup.log</code>")"
    fi
  }
  trap on_exit EXIT
  trap 'exit 130' INT TERM HUP

  # Проход 1 — на работающих сервисах: в хранилище уходит почти всё, сервисы не стоят.
  # Проход 2 — после остановки: досылаются только изменения, поэтому простой короткий.
  # Снимок первого прохода может быть несогласованным и удаляется после второго.
  mapfile -t paths < <(backup_paths)
  # Внутри update бэкап — один из его шагов, поэтому свою нумерацию не ведём
  if (( STEP_TOTAL == 0 )); then steps_begin 4; fi
  step "📦 Проход 1: копирование без остановки сервисов"
  local pre rc=0
  pre=$(rs backup --json --tag js-mail-pre --host "$host" --exclude-caches \
    --exclude "$RESTIC_CACHE" "${paths[@]}" | grep '"message_type":"summary"' | tail -n 1) || rc=$?
  if [[ $rc -eq 0 || $rc -eq 3 ]]; then
    pre_id=$(jq -r '.snapshot_id // empty' <<<"$pre" 2>/dev/null || true)
  else
    warn "Проход 1 не удался (код $rc) — всё будет скопировано при остановленных сервисах."
  fi

  t0=$(date +%s)
  step "⏸️  Остановка сервисов"
  if aio_deployed; then
    mapfile -t aio_running < <(aio_child_containers)
    if [[ ${#aio_running[@]} -gt 0 ]]; then
      stopped_aio=1
      aio_script --env STOP_CONTAINERS=1 || true
      local -a left=()
      mapfile -t left < <(aio_child_containers)
      if [[ ${#left[@]} -gt 0 ]]; then docker stop -t 120 "${left[@]}" >/dev/null; fi
    fi
  fi
  if container_running stalwart-mail; then stopped_stalwart=1; compose "$STALWART_DIR" stop; fi
  if container_running npm; then stopped_npm=1; compose "$NPM_DIR" stop; fi

  mapfile -t paths < <(backup_paths)
  step "📦 Проход 2: изменения в $(restic_repo)"
  local summary
  rc=0
  summary=$(rs backup --json --tag js-mail --host "$host" --exclude-caches ${pre_id:+--parent "$pre_id"} \
    --exclude "$RESTIC_CACHE" "${paths[@]}" | grep '"message_type":"summary"' | tail -n 1) || rc=$?
  # 3 = часть файлов не прочитана (снимок создан, но неполный)
  if [[ $rc -ne 0 && $rc -ne 3 ]]; then die "restic backup завершился с кодом $rc."; fi
  if [[ $rc -eq 3 ]]; then warn "Часть файлов не удалось прочитать — снимок неполный (подробности выше)."; fi

  restart_services
  local down=$(( $(date +%s) - t0 ))
  [[ -n "$summary" ]] || die "restic не сообщил итог резервного копирования."
  success=1
  date +%s >"$BASE_DIR/last-backup"

  step "🧹 Очистка старых копий"
  local -a pres=()
  mapfile -t pres < <(rs snapshots --json --tag js-mail-pre --host "$host" 2>/dev/null | jq -r '.[].id' 2>/dev/null || true)
  if [[ ${#pres[@]} -gt 0 ]]; then rs forget "${pres[@]}" >/dev/null || warn "Не удалось удалить промежуточный снимок."; fi
  rs forget --tag js-mail --host "$host" --keep-daily "$BACKUP_KEEP" \
    --keep-weekly "$BACKUP_KEEP_WEEKLY" --keep-monthly "$BACKUP_KEEP_MONTHLY" --prune >/dev/null \
    || warn "Не удалось удалить старые копии (проверьте право на удаление в бакете)."

  block_protect || true

  local added total sid
  added=$(jq -r '.data_added // 0' <<<"$summary" | numfmt --to=iec)
  total=$(jq -r '.total_bytes_processed // 0' <<<"$summary" | numfmt --to=iec)
  sid=$(jq -r '.snapshot_id // "?" | .[0:8]' <<<"$summary")
  step_took
  ok "💾 Снимок $sid: данных ${total}B, загружено новых ${added}B, сервисы стояли ${down} с."
  notify_info "$(mx_msg "💾" "Бэкап выполнен" "📦 <b>${total}B</b>, новых <b>${added}B</b> · сервисы стояли ${down} с" "📸 Снимок: <code>$(h "$sid")</code>")"
)

# Еженедельная проверка: целостность структуры, чтение 5% данных и пробное
# восстановление файла настроек из последнего снимка
do_backup_check() (
  require_root
  s3_configured || die "Сначала настройте S3: js-mail backup-check"
  ensure_backup_tools
  local tmp age latest_ts status="FAIL" msg=""
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"; printf "%s %s\n" "$(date +%s)" "$status" >"$BACKUP_CHECK_STATE"' EXIT

  step "🔍 Проверка бэкапов"
  latest_ts=$(rs snapshots --json --tag js-mail --latest 1 2>/dev/null | jq -r '[.[].time] | max // empty' || true)
  if [[ -z "$latest_ts" ]]; then
    msg="в хранилище нет ни одного снимка"
  else
    age=$(( ( $(date +%s) - $(date -d "$latest_ts" +%s) ) / 3600 ))
    log "Последний снимок: $(date -d "$latest_ts" '+%d.%m.%Y %H:%M') ($age ч назад)"
    log "Проверка структуры и чтение 5% данных (может занять несколько минут)..."
    if ! rs check --read-data-subset=5% >"$tmp/check.log" 2>&1; then
      msg="restic check нашёл ошибки: $(tail -n 3 "$tmp/check.log" | tr '\n' ' ')"
    elif ! rs restore latest --tag js-mail --target "$tmp/r" --include "$CLUSTER_ENV" >/dev/null 2>&1 \
         || [[ ! -s "$tmp/r$CLUSTER_ENV" ]]; then
      msg="пробное восстановление файла настроек не удалось"
    elif (( age > 48 )); then
      msg="последний снимок старше 48 часов"
    else
      status="OK"
    fi
  fi
  if [[ "$status" == "OK" ]]; then
    ok "Бэкапы в порядке: структура цела, данные читаются, восстановление работает."
    notify_info "$(mx_msg "🔍" "Проверка бэкапов пройдена" "✅ Хранилище цело, данные читаются, восстановление работает")"
  else
    err "Проверка бэкапов не пройдена: $msg"
    notify "$(mx_msg "🚨" "Проверка бэкапов НЕ пройдена" "$(h "$msg")" "" "🔁 Повторить: <code>js-mail backup-check</code>")"
    exit 1
  fi
)


# Репетиция восстановления (раз в месяц): почта из последнего снимка поднимается временным Stalwart
# в отдельной сети без выхода в интернет, проверяется, что он запустился и в нём есть ящики,
# замеряется время. Живая почта не трогается. Итог — в MAX и в «Проверке».
RESTORE_DRILL_STATE="$BASE_DIR/restore-drill"   # «время OK|FAIL<TAB>итог»
do_restore_drill() (
  require_root
  local cron=0 tmp="" cn="js-mail-drill" net="js-mail-drill-net" rp t0 t1 snap sts age need free mem i up=0 n live doms status=FAIL msg="" took sz
  [[ "${1:-}" == "--cron" ]] && cron=1
  if ! s3_configured; then (( cron )) && exit 0; die "Сначала настройте S3: js-mail backup-setup"; fi
  ensure_backup_tools
  fin() {
    docker rm -f "$cn" >/dev/null 2>&1 || true
    docker network rm "$net" >/dev/null 2>&1 || true
    [[ -z "$tmp" ]] || rm -rf "$tmp"
    printf '%s %s\t%s\n' "$(date +%s)" "$status" "${msg//$'\n'/ }" >"$RESTORE_DRILL_STATE"
  }
  trap fin EXIT
  step "🧪 Репетиция восстановления"
  # Временная копия почты — место на диске и память; не хватает — пропускаем без тревоги
  need=$(du -sk "$STALWART_DIR/data" 2>/dev/null | cut -f1 || true); free=$(df -k --output=avail /var/tmp 2>/dev/null | tail -n 1 | tr -dc '0-9' || true)
  mem=$(awk '/^MemAvailable:/ { print int($2 / 1024) }' /proc/meminfo 2>/dev/null || true)
  if (( ${need:-0} * 12 / 10 > ${free:-0} )); then
    status=SKIP; msg="не хватает места на диске для временной копии (нужно ~$(( ${need:-0} * 12 / 10 / 1024 )) МБ)"
    warn "Репетиция пропущена: $msg"; exit 0
  fi
  if (( ${mem:-0} < 600 )); then
    status=SKIP; msg="мало свободной памяти (${mem:-0} МБ, нужно 600)"
    warn "Репетиция пропущена: $msg"; exit 0
  fi
  job_busy && { status=SKIP; msg="шла другая операция"; warn "Репетиция пропущена: $msg"; exit 0; }
  snap=$(rs snapshots --json --tag js-mail --latest 1 2>/dev/null | jq -r 'sort_by(.time) | last | "\(.short_id) \(.time)"' 2>/dev/null || true)
  [[ -n "$snap" && "$snap" != "null null" ]] || { msg="в хранилище нет ни одного снимка"; err "$msg"; drill_tell; exit 1; }
  sts="${snap#* }"; snap="${snap%% *}"
  age=$(( ( $(date +%s) - $(date -d "$sts" +%s) ) / 3600 ))
  log "Снимок $snap от $(date -d "$sts" '+%d.%m.%Y %H:%M') ($age ч назад)"
  t0=$(date +%s)
  tmp=$(mktemp -d /var/tmp/js-mail-drill.XXXXXX) || { msg="нет места во /var/tmp"; drill_tell; exit 1; }
  log "Скачиваю почту из снимка..."
  if ! rs restore "$snap" --target "$tmp" --include "$STALWART_DIR/etc" --include "$STALWART_DIR/data" --include "$CLUSTER_ENV" >/dev/null 2>&1; then
    msg="снимок $snap не прочитался"; err "$msg"; drill_tell; exit 1
  fi
  t1=$(date +%s)
  sz=$(du -sh "$tmp$STALWART_DIR" 2>/dev/null | cut -f1 || true)
  [[ -s "$tmp$CLUSTER_ENV" ]] || { msg="в снимке нет файла настроек js-mail"; err "$msg"; drill_tell; exit 1; }
  [[ -d "$tmp$STALWART_DIR/data" && -d "$tmp$STALWART_DIR/etc" ]] || { msg="в снимке нет данных почты"; err "$msg"; drill_tell; exit 1; }
  log "Запускаю почту из снимка (отдельная сеть без интернета)..."
  rp=$(gen_password)
  docker rm -f "$cn" >/dev/null 2>&1 || true
  docker network inspect "$net" >/dev/null 2>&1 || docker network create --internal "$net" >/dev/null || { msg="не удалось создать сеть"; drill_tell; exit 1; }
  docker run -d --name "$cn" --network "$net" --hostname "$MAIL_HOSTNAME" --memory 1g -e "STALWART_RECOVERY_ADMIN=admin:$rp" \
    -v "$tmp$STALWART_DIR/etc:/etc/stalwart" -v "$tmp$STALWART_DIR/data:/var/lib/stalwart" -v "$STALWART_DIR/certs:/etc/stalwart/certs:ro" \
    "$STALWART_IMAGE" >/dev/null 2>&1 || { msg="временный Stalwart не запустился"; err "$msg"; drill_tell; exit 1; }
  for i in $(seq 1 60); do
    if [[ "$(docker exec "$cn" curl -s -m 3 -o /dev/null -w '%{http_code}' http://127.0.0.1:8080/healthz/live 2>/dev/null)" =~ ^2 ]]; then up=1; break; fi
    container_running "$cn" || break
    sleep 3
  done
  (( up )) || { msg="почта из снимка не запустилась: $(docker logs --tail 3 "$cn" 2>&1 | tr '\n' ' ' | cut -c1-200)"; err "$msg"; drill_tell; exit 1; }
  n=$(STALWART_URL="http://$cn:8080" STALWART_USER=admin STALWART_PASSWORD="$rp" docker run --rm -i --network "$net" -e STALWART_URL -e STALWART_USER -e STALWART_PASSWORD \
      "$STALWART_CLI_IMAGE" query account --fields id --json </dev/null 2>/dev/null | jq -s 'length' 2>/dev/null || true)
  doms=$(STALWART_URL="http://$cn:8080" STALWART_USER=admin STALWART_PASSWORD="$rp" docker run --rm -i --network "$net" -e STALWART_URL -e STALWART_USER -e STALWART_PASSWORD \
      "$STALWART_CLI_IMAGE" query domain --fields name --json </dev/null 2>/dev/null | jq -s 'length' 2>/dev/null || true)
  live=$(st_cli query account --fields id --json 2>/dev/null | jq -s 'length' 2>/dev/null || true)
  took=$(( $(date +%s) - t0 ))
  if [[ -z "$n" || "$n" == 0 ]]; then msg="в почте из снимка не нашлось ни одного ящика"; err "$msg"; drill_tell; exit 1; fi
  status=OK
  msg="снимок $snap ($sz), за $(( (took + 59) / 60 )) мин: $n $(plural "$n" ящик ящика ящиков) из ${live:-?}, доменов ${doms:-?}"
  (( age <= 48 )) || msg+="; снимок старше 48 ч"
  ok "Репетиция пройдена: $msg (скачивание $(( t1 - t0 )) с)."
  drill_tell
)
drill_tell() {
  if [[ "$status" == OK ]]; then
    notify_info "$(mx_msg "🧪" "Репетиция восстановления пройдена" \
      "Почта из бэкапа поднялась за <b>$(( (took + 59) / 60 )) мин</b>" \
      "📦 Снимок <code>$(h "$snap")</code> · $(h "$sz") · $(( age )) ч назад" \
      "📮 Ящиков: <b>$n</b> из ${live:-?} сейчас · доменов: ${doms:-?}")"
  else
    notify "$(mx_msg "🚨" "Репетиция восстановления НЕ пройдена" "$(h "$msg")" "" "🔁 Повторить: <code>js-mail restore-drill</code>")"
  fi
}
