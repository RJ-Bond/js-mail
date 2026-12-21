# Антивирус для вложений (по желанию): ClamAV проверяет входящие письма через milter Stalwart.
# Письмо с вирусом отклоняется ещё при приёме (отправитель получит отказ). Если ClamAV не отвечает
# (запускается, обновляет базы, нехватка памяти) — письмо принимается без проверки: почта не теряется.
# Базы сигнатур занимают ~1,1 ГБ памяти, поэтому включение проверяет свободную память.
CLAM_NAME="js-mail-clamav"
CLAM_IMAGE="clamav/clamav:stable"
CLAM_VOL="js-mail-clamav-db"
CLAM_DIR="$BASE_DIR/clamav"
CLAM_STATE="$BASE_DIR/av-state"
CLAM_MIN_MB=1400     # свободной памяти перед включением
CLAM_TOTAL_MB=3000   # всего памяти на сервере

clam_milter_id() {
  st_cli query mtamilter --json 2>/dev/null | jq -r --arg h "$CLAM_NAME" 'select(.host == $h) | .id' 2>/dev/null | head -n 1
}
clam_on() { docker inspect "$CLAM_NAME" >/dev/null 2>&1; }
clam_mem() { # → «всего свободно» в МБ
  awk '/^MemTotal:/ { t = int($2 / 1024) } /^MemAvailable:/ { a = int($2 / 1024) } END { print t + 0, a + 0 }' /proc/meminfo
}
# Хватит ли памяти. Ошибка — текстом в stdout
clam_mem_ok() {
  local t a
  read -r t a <<<"$(clam_mem)"
  (( t >= CLAM_TOTAL_MB )) || { echo "На сервере ${t} МБ памяти — антивирусу нужно от ${CLAM_TOTAL_MB} МБ всего (базы сигнатур занимают ~1,1 ГБ)"; return 1; }
  (( a >= CLAM_MIN_MB )) || { echo "Свободно ${a} МБ памяти, нужно ${CLAM_MIN_MB} МБ: базы сигнатур занимают ~1,1 ГБ"; return 1; }
}
clam_state() { # СОСТОЯНИЕ ТЕКСТ
  jq -cn --arg s "$1" --arg m "$2" --arg t "$(date +%s)" '{st: $s, msg: $m, upd: ($t | tonumber)}' >"$CLAM_STATE.tmp" && mv -f "$CLAM_STATE.tmp" "$CLAM_STATE"
}

clam_write_conf() {
  mkdir -p "$CLAM_DIR"
  # Настройки clamd — из образа; базы перечитываются без второй копии в памяти (иначе пик ~2,5 ГБ)
  docker run --rm --entrypoint cat "$CLAM_IMAGE" /etc/clamav/clamd.conf 2>/dev/null \
    | sed '/^ConcurrentDatabaseReload/d' >"$CLAM_DIR/clamd.conf.tmp" || return 1
  grep -q '^LocalSocket' "$CLAM_DIR/clamd.conf.tmp" || { rm -f "$CLAM_DIR/clamd.conf.tmp"; return 1; }
  printf 'ConcurrentDatabaseReload no\n' >>"$CLAM_DIR/clamd.conf.tmp"
  mv -f "$CLAM_DIR/clamd.conf.tmp" "$CLAM_DIR/clamd.conf"
  cat >"$CLAM_DIR/clamav-milter.conf" <<EOF
# js-mail: проверка писем для Stalwart
MilterSocket inet:7357
User clamav
ClamdSocket unix:$(sed -n 's/^LocalSocket[[:space:]]*//p' "$CLAM_DIR/clamd.conf" | head -n 1)
OnClean Accept
OnInfected Reject
OnFail Accept
RejectMsg Message rejected: virus found (%v)
AddHeader Replace
LogFile /var/log/clamav/milter.log
LogTime yes
LogInfected Basic
MaxFileSize 30M
EOF
  chmod 644 "$CLAM_DIR/clamd.conf" "$CLAM_DIR/clamav-milter.conf"
}

# Включение. Ошибка — текстом в stdout
clam_enable() {
  local force="${1:-0}" e i id
  container_running stalwart-mail || { echo "Stalwart не запущен"; return 1; }
  if ! clam_on && [[ "$force" != 1 ]]; then e=$(clam_mem_ok) || { echo "$e"; return 1; }; fi
  clam_state run "Скачиваю ClamAV"
  docker pull -q "$CLAM_IMAGE" >/dev/null 2>&1 || docker image inspect "$CLAM_IMAGE" >/dev/null 2>&1 || { echo "Не удалось скачать образ $CLAM_IMAGE"; return 1; }
  clam_write_conf || { echo "Не удалось подготовить настройки ClamAV"; return 1; }
  docker rm -f "$CLAM_NAME" >/dev/null 2>&1 || true
  # Том для баз: при первом подключении Docker копирует в него базы из образа — проверка работает сразу
  docker run -d --name "$CLAM_NAME" --network proxy-net --restart unless-stopped \
    --memory 2g --log-opt max-size=5m --log-opt max-file=2 -e CLAMAV_NO_MILTERD=false \
    -v "$CLAM_VOL:/var/lib/clamav" -v "$CLAM_DIR/clamd.conf:/etc/clamav/clamd.conf:ro" \
    -v "$CLAM_DIR/clamav-milter.conf:/etc/clamav/clamav-milter.conf:ro" "$CLAM_IMAGE" >/dev/null 2>&1 \
    || { echo "Контейнер ClamAV не запустился"; return 1; }
  clam_state run "Загружаю базы сигнатур — около минуты"
  for i in $(seq 1 60); do
    docker exec "$CLAM_NAME" clamdscan --ping 1 >/dev/null 2>&1 && break
    container_running "$CLAM_NAME" || break
    sleep 5
  done
  docker exec "$CLAM_NAME" clamdscan --ping 1 >/dev/null 2>&1 \
    || { echo "ClamAV не загрузил базы: $(docker logs --tail 2 "$CLAM_NAME" 2>&1 | tr '\n' ' ' | cut -c1-160)"; docker rm -f "$CLAM_NAME" >/dev/null 2>&1; return 1; }
  clam_state run "Подключаю к почте"
  id=$(clam_milter_id)
  if [[ -z "$id" ]]; then
    st_cli create mtamilter --json "$(jq -cn --arg h "$CLAM_NAME" '{host: $h, port: 7357, enable: {else: "true"}, stages: {data: true},
        tempFailOnError: false, protocolVersion: "v6", useTls: false, allowInvalidCerts: false,
        connectTimeout: 10000, commandTimeout: 30000, dataTimeout: 120000, maxResponseSize: 52428800}')" >/dev/null 2>&1 \
      || { echo "Stalwart не принял подключение антивируса"; docker rm -f "$CLAM_NAME" >/dev/null 2>&1; return 1; }
    st_reload >/dev/null 2>&1 || true
  fi
}

clam_disable() {
  local id
  id=$(clam_milter_id)
  if [[ -n "$id" ]]; then
    st_cli delete mtamilter --ids "$id" >/dev/null 2>&1 || { echo "Stalwart не отключил антивирус"; return 1; }
    st_reload >/dev/null 2>&1 || true
  fi
  docker rm -f "$CLAM_NAME" >/dev/null 2>&1 || true
  docker volume rm "$CLAM_VOL" >/dev/null 2>&1 || true
  rm -rf "$CLAM_DIR"
}

# → JSON {on, run, mem (МБ занято), found (с включения), db (дата баз), free, total, st}
clam_status_json() {
  local on=0 run=0 mem="" found=0 db="" t a st
  read -r t a <<<"$(clam_mem)"
  if clam_on; then
    on=1
    if container_running "$CLAM_NAME"; then
      run=1
      mem=$(docker stats --no-stream --format '{{.MemUsage}}' "$CLAM_NAME" 2>/dev/null | awk '{ v = $1; u = v; gsub(/[0-9.]/, "", u); gsub(/[^0-9.]/, "", v);
        if (u ~ /^G/) v *= 1024; else if (u ~ /^K/) v /= 1024; printf "%d", v }' || true)
      found=$(docker exec "$CLAM_NAME" sh -c 'grep -ci "infected" /var/log/clamav/milter.log 2>/dev/null' 2>/dev/null || echo 0)
      db=$(docker exec "$CLAM_NAME" sh -c 'ls -t /var/lib/clamav/daily.c[lv]d 2>/dev/null | head -n 1 | xargs -r stat -c %Y' 2>/dev/null || true)
    fi
  fi
  st=$(jq -c '.' "$CLAM_STATE" 2>/dev/null || echo null)
  jq -cn --argjson on "$on" --argjson run "$run" --arg mem "$mem" --arg f "${found//[^0-9]/}" --arg db "$db" --argjson t "${t:-0}" --argjson a "${a:-0}" \
    --argjson st "$st" --argjson need "$CLAM_MIN_MB" --argjson tot "$CLAM_TOTAL_MB" \
    '{on: ($on == 1), run: ($run == 1), mem: ($mem | tonumber? // null), found: ($f | tonumber? // 0), db: ($db | tonumber? // null),
      total: $t, free: $a, need: $need, needTotal: $tot, st: $st}'
}

do_antivirus() {
  local sub="${1:-status}" r j
  case "$sub" in
    on)
      acquire_lock
      if r=$(clam_enable "$([[ "${2:-}" == --force ]] && echo 1 || echo 0)"); then
        clam_state ok "Антивирус включён"
        ok "Антивирус ClamAV включён: входящие письма с вирусами отклоняются при приёме."
        note "Базы сигнатур обновляются сами. Выключить: js-mail antivirus off"
        notify_info "$(mx_msg "🦠" "Антивирус включён" "Входящие письма проверяет ClamAV: письма с вирусами отклоняются при приёме.")" || true
      else
        clam_state fail "$r"; die "$r"
      fi ;;
    off)
      acquire_lock
      r=$(clam_disable) || die "$r"
      clam_state ok "Антивирус выключен"
      ok "Антивирус выключен, память освобождена." ;;
    status)
      j=$(clam_status_json)
      if jq -e '.on' >/dev/null <<<"$j"; then
        jq -r '"Антивирус ClamAV: " + (if .run then "работает" else "остановлен" end)
          + (if .mem then ", память \(.mem) МБ" else "" end) + ", найдено вирусов: \(.found)"
          + (if .db then ", базы от " + (.db | strftime("%d.%m.%Y")) else "" end)' <<<"$j"
      else
        jq -r '"Антивирус выключен. Памяти: всего \(.total) МБ, свободно \(.free) МБ (нужно \(.needTotal) и \(.need)). Включить: js-mail antivirus on"' <<<"$j"
      fi ;;
    *) die "Использование: js-mail antivirus [status | on [--force] | off]" ;;
  esac
}

# Мини-приложение: ARGS{op: status|on|off}
web_av() {
  local op e
  op=$(jq -r '.op // "status"' <<<"$1")
  case "$op" in
    status) ;;
    on)
      jq -e '.st == "run" and ((now - (.upd // 0)) < 900)' "$CLAM_STATE" >/dev/null 2>&1 && { werr "Антивирус уже включается"; return; }
      clam_on || { e=$(clam_mem_ok) || { werr "$e"; return; }; }
      clam_state run "Начинаю"
      if ! { command -v systemd-run >/dev/null 2>&1 && systemd-run --quiet --collect --unit "js-mail-av-$(date +%s)" \
            ${JS_MAX_API:+--setenv=JS_MAX_API="$JS_MAX_API"} "$LINK_PATH" antivirus on >/dev/null 2>&1; }; then
        setsid "$LINK_PATH" antivirus on </dev/null >/dev/null 2>&1 &
      fi ;;
    off)
      e=$(clam_disable) || { werr "$e"; return; }
      clam_state ok "Антивирус выключен" ;;
    *) werr "Неизвестное действие"; return ;;
  esac
  clam_status_json
}
