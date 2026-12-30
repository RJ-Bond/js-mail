# Состояние последнего задания для мини-приложения: что, когда, чем кончилось, какой шаг
# Вызывается при выходе процесса задания: КОД_ВЫХОДА
job_finish() {
  [[ -n "${JOB_ACT:-}" && -r "$BASE_DIR/job-state" ]] || return 0
  if [[ -z "${JOB_RC:-}" && "${1:-0}" != "0" ]]; then JOB_RC="$1"; JOB_MSG="Задание оборвалось с ошибкой (код $1) — подробности в журнале сервера"; fi
  jq -c --arg r "${JOB_RC:-}" --arg e "$(date +%s)" --arg m "${JOB_MSG:-}" \
    '.state = (if $r == "" then "done" elif $r == "0" then "ok" else "fail" end) | .end = ($e | tonumber) | .msg = $m' \
    "$BASE_DIR/job-state" >"$BASE_DIR/job-state.tmp" 2>/dev/null && mv -f "$BASE_DIR/job-state.tmp" "$BASE_DIR/job-state"
}
job_busy() { ! { flock -n 9; } 9>>"$BASE_DIR/bot-job.lock"; }
# JSON задания или null
web_jobst() {
  local st n="" tot="" sn="" now
  now=$(date +%s)
  st=$(jq -c 'select(type == "object")' "$BASE_DIR/job-state" 2>/dev/null) || st=""
  [[ -n "$st" ]] || { echo null; return; }
  [[ -r "$BASE_DIR/job-step" ]] && IFS=$'\t' read -r n tot sn <"$BASE_DIR/job-step" || true
  # Задание пропало (перезагрузка, сбой) — не держим панель в ожидании вечно
  if jq -e --arg now "$now" '(.state == "run") or (.state == "queued" and ($now | tonumber) - .t0 > 90)' >/dev/null <<<"$st" && ! job_busy; then
    st=$(jq -c --arg now "$now" 'if .state == "run" or (($now | tonumber) - .t0 > 90) then .state = "fail" | .msg = "Задание прервалось — подробности в MAX и в журнале сервера" else . end' <<<"$st")
  fi
  jq -c --arg n "$n" --arg t "$tot" --arg s "$sn" --arg now "$now" \
    '. + {n: ($n | tonumber? // 0), total: ($t | tonumber? // 0), step: $s, now: ($now | tonumber)}' <<<"$st"
}
# Доступные обновления контейнеров: [{n, cur, new, bd, ncv}]
web_updates() {
  local cu name l cur new bd ncv out=""
  cu=$(container_updates)
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    l=$(awk -F'\t' -v n="$name" '$1 == n' "$UPDATES_VERS" 2>/dev/null | head -n 1)
    cur=""; new=""; bd=""; ncv=""
    [[ -z "$l" ]] || IFS=$'\t' read -r _ cur new bd ncv <<<"$l"
    out+=$(jq -cn --arg n "$name" --arg c "$cur" --arg w "$new" --arg b "$bd" --arg v "$ncv" \
      '{n: $n} + ({cur: $c, new: $w, bd: $b, ncv: $v} | with_entries(select(.value != "-" and .value != "")))')$'\n'
  done < <(tr ',' '\n' <<<"$cu")
  jq -sc . <<<"$out"
}

# Долгие действия — отдельным заданием systemd: бот продолжает отвечать,
# а перезапуск бота (например, после самообновления) не прерывает задание
bot_spawn() {
  if command -v systemd-run >/dev/null 2>&1; then
    systemd-run --quiet --collect --unit "js-mail-job-$(date +%s%N)" ${JS_MAX_API:+--setenv=JS_MAX_API="$JS_MAX_API"} ${JS_HOOK_INSECURE:+--setenv=JS_HOOK_INSECURE="$JS_HOOK_INSECURE"} \
      "$LINK_PATH" bot job "$@" >/dev/null 2>&1 && return 0
  fi
  setsid "$LINK_PATH" bot job "$@" >>"$BOT_LOG" 2>&1 </dev/null &
}

bot_health_text() {
  local hts=0 hn="" hq="" t
  [[ -r "$HEALTH_LAST" ]] && IFS=$' \t' read -r hts hn hq _ <"$HEALTH_LAST"
  if [[ "$hn" == "0" ]]; then
    mx_msg "✅" "Проблем нет" "🩺 Все проверки пройдены"
  else
    t=$(sed 's/^/• /' "$BASE_DIR/health-problems" 2>/dev/null | head -n 15)
    mx_msg "⚠️" "Проблем: ${hn:-?}" "$(h "$t")"
  fi
}

# Отправить в чат вывод команды: ЗНАЧОК ЗАГОЛОВОК КОД_ВОЗВРАТА ВЫВОД [строк]
# Отправить в чат итог команды: ЗНАЧОК ЗАГОЛОВОК КОД_ВОЗВРАТА ВЫВОД [строк]
# Коротко: время, счёт ✔/⚠/✖ и строки с замечаниями; весь вывод — по кнопке «📄 Подробности»
BOT_OUT_DIR="$BASE_DIR/bot-out"
bot_out_clean() {
  strip_ansi | grep -v -e '^[[:space:]]*$' -e '^━━━' | awk '{ if (length($0) > 170 && $0 !~ /v=DKIM1|k=rsa|k=ed25519/) print substr($0, 1, 170); else print }' \
    | sed -E 's/([A-Za-z0-9-])\.([A-Za-z][A-Za-z0-9-]*)/\1․\2/g; s/([A-Za-z0-9-])\.([A-Za-z][A-Za-z0-9-]*)/\1․\2/g'
}
# Ключи DKIM — отдельными сообщениями: в общей таблице длинные строки сокращаются,
# а регистратору значение нужно целиком (иначе подпись не сойдётся и письма уйдут в спам)
bot_dkim_keys() {
  local chat="$1" d z n t v rel kt parts
  while read -r d; do
    z=$(dns_zone_of "$d")
    while IFS=$'\t' read -r n t v; do
      [[ "$t" == TXT && "$n" == *._domainkey.* ]] || continue
      if [[ "$v" == *ed25519* ]]; then kt="Ed25519"; else kt="RSA"; fi
      if [[ "$n" == "$z" ]]; then rel="@"; else rel="${n%".$z"}"; fi
      parts=""
      (( ${#v} <= 255 )) || parts=$(printf '%s' "$v" | fold -w 250 | sed 's/.*/"&"/' | paste -sd' ' -)
      bot_send "$chat" "$(mx_msg "🔑" "DKIM $kt · $(nolink "$d")" "Тип: TXT" "Имя: <code>$(h "$rel")</code>" "Значение (${#v} символов):" "<code>$(h "$v")</code>" \
        ${parts:+"" "Если регистратор не принимает длинную строку — вставьте так, с кавычками:" "<code>$(h "$parts")</code>"})"
    done < <(zone_records "$DNS_DIR/$d.zone" 2>/dev/null)
  done < <(mail_domains)
}
bot_send_out() {
  local icon="$1" title="$2" rc="$3" out="$4" n="${5:-25}" body id nok nwarn nbad el="" sum
  body=$(bot_out_clean <<<"$out")
  (( rc == 0 )) || icon="❌"
  [[ -z "${BOT_PT0:-}" ]] || el=$(dur $(( $(date +%s) - BOT_PT0 )))
  bot_progress_end
  nok=$(grep -c -e '✔' -e '✅' <<<"$body" || true)
  nwarn=$(grep -c -e '⚠' <<<"$body" || true)
  nbad=$(grep -c -e '✖' -e '❌' <<<"$body" || true)
  local -a L=()
  L+=("$( (( rc == 0 )) && echo "🟢 Готово" || echo "🔴 Ошибка")${el:+ за $el}$( (( nok + nwarn + nbad > 0 )) && echo " · ✔ $nok · ⚠ $nwarn · ✖ $nbad")")
  if (( nwarn + nbad > 0 )); then
    sum=$(grep -e '⚠' -e '✖' -e '❌' <<<"$body" | head -n 6)
  elif (( nok > 0 )); then
    sum=$(tail -n 3 <<<"$body")
  else
    sum=$(head -n 8 <<<"$body")
  fi
  [[ -z "$sum" ]] || L+=("$(pre "$sum")")
  local -a rows=()
  local nb ns
  nb=$(grep -c . <<<"$body" || true); ns=$(grep -c . <<<"$sum" || true)
  if (( ${nb:-0} > ${ns:-0} )); then
    mkdir -p "$BOT_OUT_DIR"; chmod 700 "$BOT_OUT_DIR"
    id="$(date +%s)$(( RANDOM % 1000 ))"
    { printf '%s\t%s\t%s\n' "$icon" "$title" "$rc"; head -n 120 <<<"$body"; } >"$BOT_OUT_DIR/$id"
    find "$BOT_OUT_DIR" -type f -mtime +7 -delete 2>/dev/null || true
    rows+=("$(kb_row "📄 Подробности|e/jout:$id" "🏠 Панель|menu")")
  else
    rows+=("$(kb_row "🏠 Панель|menu")")
  fi
  : "$n"
  bot_done "$BOT_CHAT" "${BOT_PMID:-}" "$(mx_msg "$icon" "$title" "${L[@]}")" "$(kb "${rows[@]}")"
}

# Долгие кнопки: сразу сообщение «⏳ … обычно ~1 мин 30 с», раз в 10 секунд — сколько прошло
# и что сейчас проверяется; итог потом заменяет это сообщение (BOT_PMID)
bot_progress_begin() { # ЧАТ ДЕЙСТВИЕ ЗАГОЛОВОК
  local chat="$1" act="$2" title="$3" exp=60 resp
  BOT_PACT="$act"; BOT_PT0=$(date +%s); BOT_PMID=""; BOT_TICK=""
  case "$act" in health) exp=90 ;; testsend|sendto) exp=120 ;; webhost) exp=240 ;; report) exp=60 ;; dns|ports) exp=20 ;; *) exp=30 ;; esac
  [[ -r "$BASE_DIR/bot-dur-$act" ]] && exp=$(<"$BASE_DIR/bot-dur-$act")
  [[ "$exp" =~ ^[0-9]+$ ]] && (( exp >= 5 )) || exp=30
  resp=$(bot_api POST "/messages?chat_id=$chat&disable_link_preview=true" \
    "$(jq -cn --arg t "$(bot_progress_text "$title" 0 "$exp" "")" '{text: $t, format: "html"}')" 2>/dev/null) || resp=""
  BOT_PMID=$(jq -r '.message.body.mid // empty' <<<"$resp" 2>/dev/null)
  [[ -n "$BOT_PMID" ]] || return 0
  BOT_PSTOP=$(mktemp); rm -f "$BOT_PSTOP"
  HEALTH_STEP=$(mktemp); export HEALTH_STEP
  (
    local last now el step
    last=$BOT_PT0
    while [[ ! -e "$BOT_PSTOP" ]]; do
      sleep 2
      now=$(date +%s)
      (( now - last >= 10 )) || continue
      [[ ! -e "$BOT_PSTOP" ]] || break
      last=$now; el=$(( now - BOT_PT0 )); step=$(cat "$HEALTH_STEP" 2>/dev/null)
      bot_api PUT "/messages?message_id=$(jq -rn --arg m "$BOT_PMID" '$m | @uri')" \
        "$(jq -cn --arg t "$(bot_progress_text "$title" "$el" "$exp" "$step")" '{text: $t, format: "html", attachments: []}')" >/dev/null 2>&1 || true
    done
  ) &
  BOT_TICK=$!
}
bot_progress_text() { # ЗАГОЛОВОК ПРОШЛО ОБЫЧНО [ШАГ]
  local -a L=()
  if (( $2 == 0 )); then L+=("⏱ Обычно занимает ~$(dur "$3")")
  elif (( $2 <= $3 )); then L+=("$(tbar "$2" "$3" 10 p) $(dur "$2") из ~$(dur "$3")")
  else L+=("$(tbar 1 1 10 p) $(dur "$2") — дольше обычного, ещё немного…"); fi
  [[ -z "${4:-}" ]] || L+=("🔎 Сейчас: $(h "${4#* }")")
  L+=("Результат появится в этом сообщении — можно закрыть чат.")
  mx_msg "⏳" "$1…" "${L[@]}"
}
# Остановить обновление «⏳» (до итога, чтобы не перезаписать его) и запомнить, сколько заняло
bot_progress_end() {
  [[ -n "${BOT_PACT:-}" ]] || return 0
  if [[ -n "${BOT_TICK:-}" ]]; then : >"$BOT_PSTOP"; wait "$BOT_TICK" 2>/dev/null || true; rm -f "$BOT_PSTOP"; fi
  rm -f "${HEALTH_STEP:-}"; unset HEALTH_STEP
  echo $(( $(date +%s) - BOT_PT0 )) >"$BASE_DIR/bot-dur-$BOT_PACT" 2>/dev/null || true
  BOT_PACT=""; BOT_TICK=""
}
# Убрать «⏳», если итог приходит отдельным сообщением (сводка, отчёт)
bot_progress_drop() {
  bot_progress_end
  [[ -z "${BOT_PMID:-}" ]] || bot_api DELETE "/messages?message_id=$(jq -rn --arg m "$BOT_PMID" '$m | @uri')" >/dev/null 2>&1 || true
  BOT_PMID=""
}

# Задание бота: ЧАТ ДЕЙСТВИЕ [АРГУМЕНТ]
# bot_clean ЧАТ — удалить сообщения бота в чате (до 1000 последних); выводит «удалено не_удалось»
bot_clean() {
  local chat="$1" resp me to="" m page n=0 fail=0 cnt
  me=$(bot_api GET /me | jq -r '.user_id // empty' 2>/dev/null)
  for page in 1 2 3 4 5 6 7 8 9 10; do
    resp=$(bot_api GET "/messages?chat_id=$chat&count=100${to:+&to=$to}")
    cnt=$(jq '.messages | length' <<<"$resp" 2>/dev/null || echo 0)
    (( ${cnt:-0} > 0 )) || break
    while IFS= read -r m; do
      [[ -n "$m" ]] || continue
      if bot_api DELETE "/messages?message_id=$(jq -rn --arg m "$m" '$m | @uri')" | jq -e '.success == true' >/dev/null 2>&1; then
        n=$(( n + 1 ))
      else
        fail=$(( fail + 1 ))
      fi
    done < <(jq -r --arg me "${me:-0}" '.messages[] | select(.sender.is_bot == true or ((.sender.user_id // 0) | tostring) == $me) | .body.mid // empty' <<<"$resp")
    (( cnt < 100 )) && break
    to=$(jq -r '[.messages[].timestamp // empty] | min // empty | . - 1' <<<"$resp" 2>/dev/null)
    [[ -n "$to" ]] || break
    : "$page"
  done
  printf '%s %s' "$n" "$fail"
}

# bot_done ЧАТ MID ТЕКСТ [КНОПКИ] — итог долгого действия: заменяет «⏳ Выполняю…»,
# если его не удалось изменить (или MID нет) — новым сообщением
bot_done() {
  local body
  if [[ -n "$2" ]]; then
    local resp
    body=$(jq -cn --arg t "${3:0:3900}" --argjson k "$(bot_hdr_att "${4:-[]}")" '{text: $t, format: "html", attachments: $k}')
    resp=$(bot_api PUT "/messages?message_id=$(jq -rn --arg m "$2" '$m | @uri')" "$body")
    jq -e '.success == true' >/dev/null 2>&1 <<<"$resp" && return 0
    if bot_img_failed "$body" "$resp"; then
      body=$(jq -c '.attachments |= map(select(.type != "image"))' <<<"$body")
      bot_api PUT "/messages?message_id=$(jq -rn --arg m "$2" '$m | @uri')" "$body" | jq -e '.success == true' >/dev/null 2>&1 && return 0
    fi
  fi
  bot_send "$1" "$3" "${4:-}"
}

bot_job() {
  local chat="$1" act="$2" arg="${3:-}" mid="${4:-}" title out rc=0 t0 a1 a2
  BOT_CHAT="$chat"
  exec 9>"$BASE_DIR/bot-job.lock"
  if ! flock -n 9; then bot_send "$chat" "$(mx_msg "⏳" "Уже выполняется другая операция" "Дождитесь её окончания.")"; return 0; fi
  t0=$(date +%s)
  JOB_ACT="$act"; JOB_RC=""; JOB_MSG=""
  jq -cn --arg a "$act" --arg t "$t0" '{act: $a, t0: ($t | tonumber), state: "run"}' >"$BASE_DIR/job-state" 2>/dev/null || true
  : >"$BASE_DIR/job-step" 2>/dev/null || true
  export JS_JOB_STEP="$BASE_DIR/job-step"
  export ASSUME_YES=1
  local pt=""
  case "$act" in
    health) pt="Проверяю сервер" ;; testsend) pt="Проверяю Яндекс, Mail.ru и Gmail" ;; testru) pt="Проверяю Яндекс, Mail.ru и Gmail" ;; sendto) pt="Тест доставки на ${arg%% *}" ;;
    report) pt="Готовлю сводку" ;; monthreport) pt="Готовлю отчёт за месяц" ;; dns) pt="Проверяю DNS-записи" ;;
    clients) pt="Проверяю автонастройку" ;; ports) pt="Проверяю порты" ;; bcheck) pt="Проверяю бэкапы" ;;
    snapshots) pt="Читаю список снимков" ;; synccerts) pt="Передаю сертификаты" ;; sslrenew) pt="Продлеваю SSL-сертификат" ;; webhost) pt="Подключаю адрес панели" ;; domadd) pt="Добавляю домен $arg" ;;
  esac
  [[ -z "$pt" ]] || bot_progress_begin "$chat" "$act" "$pt"
  case "$act" in
    health)
      HEALTH_QUIET=1 do_health >/dev/null 2>&1 || true
      bot_progress_end
      BOT_HDR=check bot_done "$chat" "${BOT_PMID:-}" "$(bot_health_text)" "$(kb "$(kb_row "🩺 Ещё раз|health" "🏠 Панель|menu")" "$(! grep -q '^Тест доставки' "$BASE_DIR/health-problems" 2>/dev/null || kb_row "✉️ Повторить тест доставки|job:testsend")")"
      return 0 ;;
    testsend|sendto)
      read -r a1 a2 _ <<<"$arg"
      out=$(do_test_send "${a1:-}" "${a2:-}" 2>&1) || rc=$?
      # Письмо на адрес ушло, а проблема «Тест доставки» ещё висит — перепроверяем заодно
      if [[ -n "$arg" ]] && (( rc == 0 )) && grep -q ' FAIL' "$BASE_DIR/deltest" 2>/dev/null; then do_test_send >/dev/null 2>&1 || true; fi
      bot_send_out "✉️" "Тест доставки${arg:+ на ${arg%% *}}" "$rc" "$(grep -v -e 'Слежу' -e 'Отправка идёт' <<<"$out")" 45
      return 0 ;;
    report)     out=$(do_report 2>&1) || rc=$?; if (( rc == 0 )); then bot_progress_drop; else bot_send_out "📈" "Сводка" "$rc" "$out"; fi; return 0 ;;
    monthreport) out=$(REPORT_QUIET=1 report_month 2>&1) || rc=$?; if (( rc == 0 )); then bot_progress_drop; else bot_send_out "📅" "Отчёт за месяц" "$rc" "$out"; fi; return 0 ;;
    dns)        out=$(do_dns 2>&1) || rc=$?; bot_send_out "🌍" "DNS-записи" "$rc" "$out" 45; bot_dkim_keys "$chat"; return 0 ;;
    clients)    out=$(clients_status 2>&1) || rc=$?; bot_send_out "🪄" "Автонастройка и MTA-STS" "$rc" "$out" 45; return 0 ;;
    ports)      out=$(do_ports 2>&1) || rc=$?; bot_send_out "🧰" "Порты" "$rc" "$out" 40; return 0 ;;
    testru)     out=$(do_test_ru 2>&1) || rc=$?; bot_send_out "🇷🇺" "Доставка в Яндекс, Mail.ru и Gmail" "$rc" "$out" 45; return 0 ;;
    bcheck)     out=$(do_backup_check 2>&1) || rc=$?; if (( rc == 0 )); then bot_progress_drop; else bot_send_out "🔍" "Проверка бэкапов" "$rc" "$out"; fi; return 0 ;;
    snapshots)
      out=$(rs snapshots --json --tag js-mail 2>&1 | jq -r 'sort_by(.time) | reverse | .[:12][] | "\(.time[0:16] | sub("T"; " "))  \(.short_id)"' 2>&1) || rc=$?
      s3_configured || { out="Бэкапы не настроены: js-mail backup-setup"; rc=1; }
      bot_send_out "📋" "Снимки бэкапа (новые сверху)" "$rc" "$out"; return 0 ;;
    synccerts)  out=$(cmd_sync_certs 2>&1) || rc=$?; bot_send_out "🔐" "Сертификаты" "$rc" "$out"; return 0 ;;
    sslrenew)   out=$(acquire_lock; do_ssl_renew "$arg" 2>&1) || rc=$?; bot_send_out "🔐" "Продление SSL" "$rc" "$out" 40; return 0 ;;
    notifytest) do_notify_test >/dev/null 2>&1; return 0 ;;
    webhost)    out=$(acquire_lock; web_host_job "$arg" 2>&1) || rc=$?; bot_send_out "🌐" "Адрес панели" "$rc" "$out"; return 0 ;;
    clean)
      local cl dn fl
      cl=$(bot_clean "$chat"); dn="${cl% *}"; fl="${cl#* }"
      rm -f "$BASE_DIR/bot-panel-$chat"
      local -a cm=()
      (( fl == 0 )) || cm=("Не удалось удалить $fl — MAX не даёт удалять старые сообщения.")
      bot_send "$chat" "$(mx_msg "🧹" "Чат очищен: удалено $dn $(plural "$dn" сообщение сообщения сообщений)" "${cm[@]}")" "$(kb "$(kb_row "🏠 Панель|menu")")"
      return 0 ;;
    hookon|hookoff)
      out=$(do_bot_webhook "${act#hook}" 2>&1) || rc=$?
      bot_send_out "⚡" "Webhook" "$rc" "$out"; return 0 ;;
    domadd)     out=$(do_domain add "$arg" 2>&1) || rc=$?; bot_send_out "🌐" "Домен $arg" "$rc" "$out" 40; return 0 ;;
    backup)     title="Бэкап";                  out=$(do_backup 2>&1) || rc=$? ;;
    ncapps)     title="Обновление приложений Nextcloud"; out=$(do_nextcloud apps update 2>&1) || rc=$? ;;
    update)     title="Обновление контейнеров"; out=$(do_update 2>&1) || rc=$? ;;
    rollback)   title="Откат контейнеров";      out=$(do_rollback 2>&1) || rc=$? ;;
    selfupdate) title="Обновление JS Mail";     out=$(do_self_update 2>&1) || rc=$? ;;
    selfrollback) title="Возврат прежней версии JS Mail"; out=$(ASSUME_YES=1 do_self_rollback 2>&1) || rc=$? ;;
    install)    title="Применение настроек";    out=$(do_install 2>&1) || rc=$? ;;
    # Смена веб-почты: без вопросов (домен по умолчанию, данные Nextcloud сохраняются для возврата)
    wmrc)       title="Переход на Roundcube";   out=$(webmail_switch roundcube </dev/null 2>&1) || rc=$? ;;
    wmnc)       title="Переход на Nextcloud";   out=$(webmail_switch nextcloud </dev/null 2>&1) || rc=$? ;;
    osupd)      title="Обновление Debian";      out=$(do_os_update 2>&1) || rc=$? ;;
    reboot)     do_reboot --yes >/dev/null 2>&1; return 0 ;;
    *) return 1 ;;
  esac
  JOB_RC=$rc
  (( rc == 0 )) || JOB_MSG=$(strip_ansi <<<"$out" | grep -v '^[[:space:]]*$' | tail -n 3 | cut -c1-200)
  if (( rc == 0 )); then
    local took=$(( $(date +%s) - t0 )) info=""
    if [[ "$act" == "selfupdate" ]]; then
      info=$(sed -n 's/^JS_VERSION="\([0-9][0-9.]*\)".*/\1/p' "$SELF_PATH" 2>/dev/null | head -n 1)
      if [[ "$info" == "$JS_VERSION" ]]; then info="🏷️ Уже последняя версия: $JS_VERSION"; else info="🏷️ Версия: $JS_VERSION → <b>${info:-?}</b>"; fi
    fi
    (( took < 2 )) || info+="${info:+$'\n'}⏱ Заняло $(dur "$took")"
    bot_done "$chat" "$mid" "$(mx_msg "✅" "$title — готово" "${info:-✔ Выполнено}")" "$(kb "$(kb_row "🏠 Панель|menu")")"
    if [[ "$act" == "selfupdate" || "$act" == "selfrollback" ]]; then systemctl try-restart js-mail-bot 2>/dev/null || true; fi
  else
    bot_done "$chat" "$mid" "$(mx_msg "❌" "$title — ошибка" "$(pre "$(strip_ansi <<<"$out" | grep -v '^[[:space:]]*$' | tail -n 12 | cut -c1-200)")")" "$(kb "$(kb_row "🏠 Панель|menu")")"
  fi
}

# Ожидание ответа текстом: ЧАТ ВИД [АРГУМЕНТ]
bot_wait_prompt() {
  case "$1" in
    mbadd)  echo "Пришлите адрес нового ящика, можно с именем владельца: ivan@$MAIL_DOMAIN Иван Петров" ;;
    boxq)   echo "Пришлите часть адреса или имени владельца — покажу подходящие ящики." ;;
    ureply)
      [[ "$2" =~ ^([0-9]+|w[0-9a-f]{12})$ ]] || return 1
      local wn="" wb=""
      [[ -r "$ASK_DIR/$2.who" ]] && IFS=$'\t' read -r wb wn <"$ASK_DIR/$2.who"
      if [[ "$2" =~ ^[0-9]+$ ]] && mu_line "$2" >/dev/null; then wb=$(mu_line "$2" | cut -f3); wn=$(mu_line "$2" | cut -f4 | sed 's/^-$//'); fi
      [[ -n "$wb" ]] || return 1
      if [[ "$2" == w* ]]; then echo "Напишите ответ для ${wn:-пользователя} ($wb) — он увидит его на сайте и получит письмом в ящик."
      else echo "Напишите ответ для ${wn:-пользователя} ($wb) — бот перешлёт его в MAX, ответ будет виден и в мини-приложении."; fi ;;
    sendto)
      if (( $(mail_domains | wc -l) > 1 )); then
        echo "Пришлите адрес, на который отправить тестовое письмо (ваш Gmail, Яндекс…). Письмо придёт с каждого домена: $(mail_domains | paste -sd' ' - | sed 's/ /, /g'). Только с одного — напишите его через пробел: адрес домен."
      else echo "Пришлите адрес, на который отправить тестовое письмо (ваш Gmail, Яндекс…)."; fi ;;
    quota)  echo "Пришлите размер ящика $2 в ГБ (0 — без ограничения)." ;;
    fwd)    echo "Пришлите адреса через запятую, куда пересылать письма ящика $2 (копия остаётся в ящике). off — выключить пересылку." ;;
    vac)    echo "Пришлите текст автоответа для $2. Пример: Я в отпуске до 10 января, по срочным вопросам — info@…" ;;
    domadd) echo "Пришлите почтовый домен, например example.org." ;;
    regquota) echo "Пришлите размер новых ящиков из бота в ГБ (0 — без ограничения)." ;;
    news)   echo "Пришлите новость: первая строка — заголовок, дальше — текст. Её получат все, у кого ящик привязан к MAX, и увидят в мини-приложении." ;;
    regdom) echo "Пришлите домены через пробел, в которых люди могут получить ящик через бота: $(mail_domains | tr '\n' ' ')" ;;
    mbren)  echo "Пришлите новый адрес для $2 (например, ${2%@*}@другой-домен или новое-имя@${2#*@})." ;;
    *) return 1 ;;
  esac
}

# Ответ текстом на вопрос бота; 0 — сообщение обработано
bot_wait_handle() {
  local chat="$1" text="$2" f="$BASE_DIR/bot-wait-$1" kind arg ts out rc=0 pass addr name a1 a2 n
  [[ -r "$f" ]] || return 1
  IFS='|' read -r kind arg ts <"$f"
  rm -f "$f"
  (( $(date +%s) - ${ts:-0} < 900 )) || return 1
  text="${text#"${text%%[![:space:]]*}"}"; text="${text%"${text##*[![:space:]]}"}"
  if [[ "${text,,}" =~ ^/?(отмена|cancel|меню|menu)$ ]]; then return 1; fi
  BOT_CHAT="$chat"
  case "$kind" in
    boxq)
      text=$(tr -cd 'A-Za-z0-9@._+-' <<<"${text,,}" | cut -c1-40)
      local BOT_ACT="boxes" bb
      bb=$(bot_screen_boxes 1 "$text")
      bot_send "$chat" "$(jq -r .text <<<"$bb")" "$(jq -c .attachments <<<"$bb")" ;;
    mbadd)
      addr="${text%%[[:space:]]*}"; name="${text#"$addr"}"; name="${name#"${name%%[![:space:]]*}"}"
      pass=$(gen_password)
      out=$(MB_PASSWORD="$pass" MB_QUOTA_GB="" mb_add "$addr" "$name" 2>&1) || rc=$?
      if (( rc == 0 )); then
        addr=$(mb_addr "$addr")
        bot_send "$chat" "$(mx_msg "✅" "Ящик создан" "📮 Логин: <code>$(h "$addr")</code>" "🔐 Пароль: <code>$(h "$pass")</code>" "" \
          "IMAP $MAIL_HOSTNAME:993 SSL · SMTP $MAIL_HOSTNAME:465 SSL" "Удалите это сообщение, когда передадите пароль.")" \
          "$(kb "$(kb_row "📮 Открыть ящик|e/mb:$addr" "📏 Размер ящика|e/qpick:$addr")" "$(kb_row "📋 Ящики|e/boxes")")"
      else bot_send_out "📮" "Ящик не создан" 1 "$out"; fi ;;
    sendto)
      read -r a1 a2 _ <<<"$text"
      valid_email "${a1:-}" || { bot_send "$chat" "$(mx_msg "❌" "Это не похоже на адрес" "$(h "$text")")"; return 0; }
      a2="${a2,,}"
      if [[ -n "$a2" ]] && ! is_mail_domain "$a2"; then bot_send "$chat" "$(mx_msg "❌" "Домен $(h "$a2") не подключён" "Подключены: $(h "$(mail_domains | paste -sd' ' -)")")"; return 0; fi
      bot_spawn "$chat" sendto "$a1${a2:+ $a2}"
      bot_send "$chat" "$(mx_msg "⏳" "Отправляю тестовое письмо" "📮 $(h "$a1") · $(if [[ -n "$a2" ]]; then echo "с домена $(h "$a2")"; else n=$(mail_domains | wc -l); if (( n > 1 )); then echo "с каждого из $n доменов"; else echo "с $(h "$MAIL_DOMAIN")"; fi; fi) · результат придёт через 1–3 минуты")" ;;
    quota)
      [[ "$text" =~ ^[0-9]+$ ]] || { bot_send "$chat" "$(mx_msg "❌" "Нужно целое число гигабайт")"; return 0; }
      out=$(q_apply "$arg" "$text") || rc=$?
      bot_send_out "📏" "Размер ящика $arg" "$rc" "$out" ;;
    fwd)
      out=$(mb_forward "$arg" "$text" copy 2>&1) || rc=$?
      bot_send_out "↪️" "Пересылка $arg" "$rc" "$out" ;;
    vac)
      out=$(mb_vacation "$arg" on "$text" 2>&1) || rc=$?
      bot_send_out "🏖️" "Автоответ $arg" "$rc" "$out" ;;
    domadd)
      [[ "$text" =~ ^[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] || { bot_send "$chat" "$(mx_msg "❌" "Это не похоже на домен" "$(h "$text")")"; return 0; }
      bot_spawn "$chat" domadd "${text,,}"
      bot_send "$chat" "$(mx_msg "⏳" "Добавляю домен $(h "${text,,}")" "Результат и DNS-записи придут сообщением.")" ;;
    news)
      local nt nb nid
      nt="${text%%$'\n'*}"; nb="${text#"$nt"}"; nb="${nb#$'\n'}"
      [[ -n "${nb//[[:space:]]/}" ]] || { nb="$nt"; nt="Новости"; }
      nid=$(news_add "${nt:0:120}" "${nb:0:3000}")
      news_spawn "$nid"
      bot_send "$chat" "$(mx_msg "📣" "Новость опубликована" "📨 Рассылаю всем пользователям MAX: $(awk -F'\t' '$2 ~ /^(-?[0-9]+|u[0-9]+)$/' "$MU_FILE" 2>/dev/null | wc -l)" "📱 Видна в мини-приложении на «Мой ящик»")" ;;
    regquota)
      out=$(do_selfreg quota "$text" 2>&1) || rc=$?
      bot_send_out "📏" "Квота новых ящиков" "$rc" "$out" ;;
    regdom)
      # shellcheck disable=SC2086
      out=$(do_selfreg domains $text 2>&1) || rc=$?
      bot_send_out "🌐" "Домены для регистрации" "$rc" "$out" ;;
    mbren)
      out=$(ASSUME_YES=1 mb_rename "$arg" "$text" 2>&1) || rc=$?
      bot_send_out "🔀" "Смена адреса" "$rc" "$out" ;;
    ureply)
      local uc="" un="" uad="" l where=()
      [[ "$arg" =~ ^([0-9]+|w[0-9a-f]{12})$ ]] || return 1
      [[ -r "$ASK_DIR/$arg.who" ]] && IFS=$'\t' read -r uad un <"$ASK_DIR/$arg.who"
      if [[ "$arg" =~ ^[0-9]+$ ]] && l=$(mu_line "$arg" 2>/dev/null); then
        uc=$(cut -f2 <<<"$l"); uad=$(cut -f3 <<<"$l"); un=$(cut -f4 <<<"$l" | sed 's/^-$//')
      fi
      [[ -n "$uad" ]] || { bot_send "$chat" "$(mx_msg "❌" "Человек больше не привязан к ящику")"; return 0; }
      text="${text:0:3000}"
      ask_log "$arg" a "$text" || true
      where+=("мини-приложение")
      if [[ "$uc" =~ ^(-?[0-9]+|u[0-9]+)$ ]] && bot_send "$uc" "$(mx_msg "💬" "Ответ администратора" "$(h "$text")" "" "Ответ сохранён и в мини-приложении. Ещё вопрос — «Мой ящик» → «Админу».")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")" >/dev/null 2>&1; then
        where=("MAX" "${where[@]}")
      elif [[ "$arg" == w* ]] && mb_note "$uad" "Ответ администратора" "$text

—
Ответ также виден на сайте почты: «Мой ящик» → «Админу»."; then
        where+=("письмо в ящик")
      fi
      bot_send "$chat" "$(mx_msg "✅" "Ответ отправлен" "👤 $(h "${un:-$uad}") · 📮 $(h "$(nolink "$uad")")" "📬 $(IFS=,; sed 's/,/, /g' <<<"${where[*]}")" \
        "$( [[ "$arg" == w* || " ${where[*]} " == *" MAX "* ]] || echo "⚠️ В MAX не доставлено — возможно, человек остановил бота. Ответ он увидит в мини-приложении.")")" ;;
    *) return 1 ;;
  esac
  return 0
}

