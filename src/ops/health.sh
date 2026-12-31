# ============================================================================
# Диагностика
# ============================================================================
# Разделы проверки: каждый сам по себе, порядок — в do_health
hc_cont() {
  section "📦 Контейнеры и службы"
  for c in npm stalwart-mail "$(web_cont)"; do
    if container_running "$c"; then good "$c работает"; else bad "c-$c" "Контейнер $c не работает"; fi
  done
  local dnsfix
  if [[ -n "$(docker_dns_stale)" ]]; then
    dnsfix=$(docker_dns_fix)
    if [[ -n "$(docker_dns_stale)" ]]; then
      bad "c-dns" "У контейнеров нет DNS — почта не находит серверы получателей: $(docker_dns_stale | paste -sd' ' | sed 's/ /, /g')"
    else
      good "DNS в контейнерах восстановлен — перезапущены: ${dnsfix// /, }"
      quiet && notify "$(mx_msg "🛠" "DNS в контейнерах восстановлен" "Docker запустился раньше, чем сеть выдала DNS, и почта не находила серверы получателей." "Перезапущены: ${dnsfix// /, }." "Письма из очереди уйдут сами.")" 2>/dev/null
    fi
  else
    good "DNS в контейнерах работает"
    # DNS уже в порядке, а письма ждут повтора из-за прошлой ошибки DNS — отправить сейчас
    if container_running stalwart-mail && host_dns_ready && docker exec stalwart-mail getent hosts gmail.com >/dev/null 2>&1; then
      local qs; qs=$(st_queue_dns_stuck)
      if (( ${qs:-0} > 0 )); then
        st_queue_retry >/dev/null 2>&1
        good "Письма, ждавшие из-за прошлой ошибки DNS, отправлены повторно: $qs"
      fi
    fi
  fi
  if docker inspect nextcloud-aio-apache >/dev/null 2>&1; then
    if container_running nextcloud-aio-apache; then good "Nextcloud работает"; else bad c-nc "Nextcloud остановлен"; fi
  fi
  if systemctl is-active --quiet fail2ban; then good "fail2ban активен"; else bad f2b "fail2ban не работает"; fi
  if clam_on; then
    if container_running "$CLAM_NAME"; then good "Антивирус ClamAV работает"; else bad c-clamav "Антивирус ClamAV остановлен — письма принимаются без проверки (js-mail antivirus on)"; fi
  fi
  if max_configured && [[ ! -f "$BOT_OFF" ]]; then
    if bot_active; then good "Бот MAX работает"; else bad bot "Бот MAX (кнопки) не работает — js-mail bot on"; fi
    if [[ "${MAX_HOOK:-0}" == "1" ]]; then
      if [[ -f "$HOOK_DOWN" ]]; then warn "Webhook MAX не работает ($(<"$HOOK_DOWN")) — бот работает опросом"
      else good "Webhook MAX работает"; fi
    fi
  fi
  if web_on; then
    if ! web_selftest && [[ "$cron_mode" == "--cron" ]]; then web_sync >/dev/null 2>&1 || true; fi
    if web_selftest && web_svc_ok; then good "Веб-панель работает"
    else warn "Веб-панель $(web_url) не открывается — js-mail web status"; fi
  fi
}

hc_guard() {
  section "🛡️  Безопасность"
  if docker_firewall_active; then
    good "Порты Docker закрыты, кроме нужных"
  else
    bad dfw "Нет защиты портов Docker (выполните js-mail update)"
  fi
  local b11
  b11=$(aio_apache_binding)
  if [[ "$b11" == "0.0.0.0" ]]; then
    bad p11000 "Nextcloud открыт напрямую на порту 11000 (выполните js-mail install)"
  elif [[ -n "$b11" ]]; then
    good "Порт 11000 Nextcloud доступен только локально"
  fi
  if [[ -n "$STALWART_API_KEY" ]]; then good "Stalwart: API-ключ автоматизации есть"; else bad stkey "Stalwart: нет API-ключа (выполните js-mail update)"; fi
  if container_running stalwart-mail && st_has_auth; then
    local nblocked
    nblocked=$(st_cli query blockedip --fields id --json 2>/dev/null | grep -c . || true)
    good "Stalwart: заблокировано IP за подбор паролей и сканирование: ${nblocked:-0} (js-mail unban)"
  fi
  if wm_rc; then
    if fail2ban-client status js-mail-roundcube >/dev/null 2>&1; then good "Fail2ban защищает вход в Roundcube"; else bad f2brc "Нет защиты входа в Roundcube (выполните js-mail update)"; fi
  elif [[ -f "$AIO_READY_FLAG" ]]; then
    if fail2ban-client status js-mail-nextcloud >/dev/null 2>&1; then good "Fail2ban защищает вход в Nextcloud"; else bad f2bnc "Нет защиты входа в Nextcloud (выполните js-mail update)"; fi
  fi
}

hc_res() {
  section "🧠 Ресурсы"
  local disk mem
  disk=$(df --output=pcent / | tail -n 1 | tr -dc '0-9')
  if (( disk < 90 )); then good "Диск занят на ${disk}%"; else bad disk "Диск заполнен на ${disk}%"; fi
  mem=$(awk '/^MemAvailable:/{a=$2} /^MemTotal:/{t=$2} END{printf "%d", (t-a)*100/t}' /proc/meminfo)
  if (( mem < 95 )); then good "RAM занята на ${mem}%"; else bad ram "RAM занята на ${mem}%"; fi
  local dleft
  disk_history_add
  dleft=$(disk_days_left)
  if [[ -n "$dleft" ]]; then
    if (( dleft < 14 )); then bad diskfc "Диск заполнится примерно через $dleft дн. (по росту за последние дни)"
    elif (( dleft < 45 )); then warn "Диск заполнится примерно через $dleft дн."
    else good "Диска хватит надолго (по росту: ~$dleft дн.)"; fi
  fi
  local rbw
  if rbw=$(reboot_needed); then
    bad reboot "Нужна перезагрузка: $rbw — js-mail reboot (или ночью сама: js-mail autoupdate reboot on)"
  else
    good "Перезагрузка не требуется"
  fi
}

hc_dns() {
  section "🌍 DNS"
  local d res
  dns_init
  if [[ "$DNS_LIVE" == "system" ]]; then
    warn "Публичные DNS (${DNS_SERVERS// /, }) не отвечают с сервера — проверка через системный DNS."
  else
    good "DNS-проверки идут через $DNS_LIVE"
  fi
  for d in "$NC_DOMAIN" "$MAIL_HOSTNAME" "$NPM_DOMAIN"; do
    res=$(dnsq +short A "$d" || true)
    if grep -qxF "$ip" <<<"$res"; then good "A $d → $ip"; else bad "a-$d" "A-запись $d не указывает на $ip"; fi
  done
  local md dk dpol res_spf
  while read -r md; do
    res=$(dnsq +short MX "$md" || true)
    if grep -qiF "$MAIL_HOSTNAME." <<<"$res"; then good "MX $md настроен"
    elif [[ -n "$res" && "$md" != "$MAIL_DOMAIN" ]]; then
      # Почта домена у другого сервиса, а домен подключён и здесь: письма отсюда на @домен
      # не уходят наружу — Stalwart ищет ящики у себя и отвечает «нет такого ящика»
      bad "mx-$md" "Почта $md — на $(awk '{print $NF}' <<<"$res" | sed 's/\.$//' | head -n 1), а домен подключён и здесь: письма с этого сервера на @$md не дойдут. Если домен остаётся там — js-mail domain remove $md"
    else bad "mx-$md" "MX $md не указывает на $MAIL_HOSTNAME (js-mail dns)"; fi
    res=$(dnsq +short TXT "$md" || true); res_spf="$res"
    if ! grep -q 'v=spf1' <<<"$res"; then
      bad "spf-$md" "Нет SPF-записи для $md"
    elif [[ -n "$RELAY_SPF" ]] && ! grep -qF "include:$RELAY_SPF" <<<"$res"; then
      bad "spf-$md" "В SPF $md нет include:$RELAY_SPF для релея — письма через релей попадут в спам (js-mail dns)"
    else
      good "SPF $md есть"
    fi
    res=$(dnsq +short TXT "_dmarc.$md" || true)
    if grep -q 'v=DMARC1' <<<"$res"; then good "DMARC $md есть"; else bad "dmarc-$md" "Нет DMARC-записи для $md"; fi
    # Подсказки по репутации отправки (не ошибки): Gmail и Mail.ru доверяют строгой политике больше
    if grep -q 'v=DMARC1' <<<"$res" && [[ "$cron_mode" != "--cron" ]]; then
      dpol=$(grep -oiE '(^|[; "])p=[a-z]+' <<<"$res" | head -n 1 | sed 's/.*[pP]=//' | tr 'A-Z' 'a-z')
      if [[ "$dpol" == none ]]; then
        warn "DMARC $md: политика p=none — подделку домена почтовые сервисы не отсекают. Когда DMARC-отчёты неделю-две чистые, переключите на p=quarantine (в записи _dmarc)"
      fi
    fi
    if grep -qE 'v=spf1' <<<"$res_spf" 2>/dev/null && grep -qE '[[:space:]][?+]all' <<<"$res_spf" && [[ "$cron_mode" != "--cron" ]]; then
      warn "SPF $md: заканчивается на ?all или +all — это почти не защищает. Нужно -all (или хотя бы ~all)"
    fi
    # CAA — кому разрешено выпускать сертификаты домена (ищем и у родительского домена, как это делает центр сертификации).
    # Записи нет — предупреждение; есть, но без Let's Encrypt — выпуск и продление сломаются
    local cad="$md" caa=""
    while [[ "$cad" == *.* ]]; do
      caa=$(dnsq +short CAA "$cad" || true); [[ -n "$caa" ]] && break
      cad="${cad#*.}"
    done
    if [[ -z "$caa" ]]; then
      [[ "$cron_mode" == "--cron" ]] || warn "CAA $md: записи нет — сертификат может выпустить любой центр. Добавьте у регистратора: CAA 0 issue \"letsencrypt.org\""
    elif ! grep -qiw issue <<<"$caa" || grep -qiE 'issue[[:space:]]+"?[^"]*letsencrypt\.org' <<<"$caa"; then
      good "CAA $md: Let's Encrypt разрешён"
    else
      bad "caa-$md" "CAA $md не разрешает Let's Encrypt — сертификаты не выпустятся и не продлятся"
    fi
    # Каждый ключ DKIM сверяется со значением: регистраторы иногда обрезают длинную RSA-запись
    local dkn=0 dkbad="" dkv dkc
    while IFS=$'\t' read -r dk _ dkv; do
      [[ "$dk" == *._domainkey.* ]] || continue
      dkn=$((dkn + 1)); dkv=$(tr -d ' ' <<<"$dkv")
      dkc=$(dnsq +short TXT "$dk" 2>/dev/null | sed 's/" "//g; s/"//g' | tr -d ' ' | grep -i 'DKIM1' | head -n 1 || true)
      [[ "$dkc" == "$dkv" ]] && continue
      if [[ -z "$dkc" ]]; then dkbad="Нет DKIM-записи $dk"
      elif (( ${#dkc} < ${#dkv} )) && [[ "${dkv:0:${#dkc}}" == "$dkc" ]]; then dkbad="DKIM-запись $dk обрезана у регистратора (${#dkc} из ${#dkv} символов) — письма уходят в спам; добавьте её частями по 255 символов"
      else dkbad="DKIM-запись $dk не совпадает с ключом сервера"; fi
      break
    done < <(zone_records "$DNS_DIR/$md.zone" 2>/dev/null)
    if (( dkn )); then
      if [[ -z "$dkbad" ]]; then good "DKIM $md опубликован"; else bad "dkim-$md" "$dkbad (Домены и DNS)"; fi
    fi
  done < <(mail_domains)
  res=$(dnsq +short -x "$ip" || true)
  if grep -qiF "$MAIL_HOSTNAME." <<<"$res"; then
    good "PTR настроен"
  elif relay_configured; then
    good "PTR не настроен, но не нужен: письма уходят через релей $RELAY_HOST"
  else
    bad ptr "PTR для $ip не равен $MAIL_HOSTNAME (настраивается у хостера/провайдера; без PTR — js-mail relay)"
  fi
  res=$(dnsq +short AAAA "$MAIL_HOSTNAME" || true)
  if [[ -n "$res" ]]; then
    bad aaaa "У $MAIL_HOSTNAME есть AAAA-запись — удалите её: почта по IPv6 теряет IP отправителя"
  else
    good "AAAA для $MAIL_HOSTNAME нет (почта только по IPv4)"
  fi
}

hc_bl() {
  section "🚫 Спам-листы (DNSBL)"
  local rk rn rz rs ru rbl
  # Итог сохраняется для карточки «Сеть и спам-листы» в «Защите»
  rbl=$(rbl_check "$ip"); { printf '%s\n' "$rbl" >"$BASE_DIR/rbl-last.tmp" && mv -f "$BASE_DIR/rbl-last.tmp" "$BASE_DIR/rbl-last"; } 2>/dev/null || true
  while IFS=$'\t' read -r rk rn rz rs ru; do
    case "$rs" in
      bad) if [[ "$rk" == ip ]]; then bad "bl-$rz" "IP $ip в спам-листе $rn"; else bad "bl-dbl-$rz" "Домен $rz в спам-листе $rn"; fi ;;
      ok)  good "$rn: чисто$([[ "$rk" == dom ]] && echo " ($rz)")" ;;
      ref) [[ "$cron_mode" == "--cron" ]] || warn "$rn: запрос отклонён (публичный DNS-резолвер), проверьте вручную: $ru" ;;
      *)   [[ "$cron_mode" == "--cron" ]] || warn "$rn: DNS не ответил, проверка пропущена" ;;
    esac
  done <<<"$rbl"
}

hc_net() {
  section "🏠 Сеть"
  if behind_nat; then good "Сервер за роутером: внутренний IP $(local_ipv4), внешний $ip (js-mail ports)"; fi
  if ping -4 -c 1 -W 2 -s 1200 1.1.1.1 >/dev/null 2>&1; then
    if ping -4 -c 1 -W 2 -M "do" -s 1472 1.1.1.1 >/dev/null 2>&1; then
      good "MTU 1500: большие пакеты проходят"
    else
      bad mtu "Большие пакеты не проходят (MTU < 1500) — включите на роутере MSS clamping (docs/faq.md)"
    fi
  fi
  if behind_nat; then
    local hp
    hp=$(hairpin_state); printf '%s %s\n' "$hp" "$(date +%s)" >"$BASE_DIR/hairpin" 2>/dev/null || true
    if [[ "$hp" == no ]]; then
      [[ "$cron_mode" == "--cron" ]] || warn "Из локальной сети (Wi-Fi) сайты и почта по домену не работают — нет hairpin NAT на роутере; снаружи всё работает. Как настроить: js-mail ports"
    else
      good "Hairpin NAT работает: сайты открываются по домену и из локальной сети"
    fi
  fi
}

hc_queue() {
  section "📬 Почтовая очередь"
  if container_running stalwart-mail && st_has_auth; then
    local q qn qold qerr qwho qdm qdmw
    q=$(st_cli query queuedmessage --fields id,createdAt,recipients,flags,returnPath --json 2>/dev/null || true)
    # Считаем сообщения (а не строки вывода). Служебные письма сервера — отдельно: их ждёт чужой сервер, на почту людей это не влияет
    local jqs="$JQ_QAUTO"'
      def old: (now - (.createdAt | sub("\\.[0-9]+"; "") | fromdateiso8601)) > 7200;'
    qn=$(jq -s 'length' <<<"$q" 2>/dev/null || echo 0)
    qold=$(jq -rs "$jqs"' map(select(old and (auto | not))) | length' <<<"$q" 2>/dev/null || echo 0)
    qwho=$(jq -rs "$jqs"' [.[] | select(old and (auto | not)) | .recipients | keys[]] | unique | .[0:2] | join(", ")' <<<"$q" 2>/dev/null || true)
    qdm=$(jq -rs "$jqs"' map(select(old and auto)) | length' <<<"$q" 2>/dev/null || echo 0)
    qdmw=$(jq -rs "$jqs"' [.[] | select(old and auto) | .recipients | keys[]] | .[0] // ""' <<<"$q" 2>/dev/null || true)
    qerr=$(jq -r "$jqs"' select(auto | not) | .recipients | to_entries[] | select(.value.status["@type"] != "Scheduled")
        | "\(.key): \(.value.status.errorMessage // .value.status.reason // (.value.status | del(.["@type"]) | tostring))"' <<<"$q" 2>/dev/null | head -n 3 | cut -c1-160 || true)
    if (( ${qold:-0} > 0 )); then
      bad queue "Писем в очереди дольше 2 часов: $qold${qwho:+ (кому: $qwho)}${qerr:+: $(head -n 1 <<<"$qerr")}"
    elif (( ${qn:-0} > 50 )); then
      bad queue "В очереди $qn писем"
    else
      good "Очередь отправки: писем — ${qn:-0}"
      if (( ${qdm:-0} > 0 )); then
        warn "Служебное письмо сервера (отчёт DMARC или уведомление о недоставке) для ${qdmw:-получателя} не уходит: чужой сервер не отвечает. На вашу почту это не влияет — можно удалить его из очереди"
      fi
    fi
    hq="${qn:-0}"
    if [[ -n "$qerr" && "$cron_mode" != "--cron" ]]; then
      while read -r l; do note "$l"; done <<<"$qerr"
    fi
  fi
}

hc_boxes() {
  section "📮 Ящики"
  if container_running stalwart-mail && st_has_auth; then
    local qa qid qu qt qp qmax=0 qcnt=0
    while IFS=$'\t' read -r qa qid qu qt; do
      [[ -n "$qa" && "$qt" =~ ^[0-9]+$ && "$qu" =~ ^[0-9]+$ ]] || continue
      (( qt > 0 )) || continue
      qcnt=$(( qcnt + 1 )); qp=$(( qu * 100 / qt ))
      (( qp > qmax )) && qmax=$qp
      if (( qp >= QUOTA_WARN_PCT )); then
        bad "quota-$qa" "Ящик $qa заполнен на ${qp}% ($(human_bytes "$qu") из $(human_bytes "$qt")) — владельцу отправлено письмо; увеличить: js-mail mailbox quota $qa <ГБ>"
      fi
      [[ "$cron_mode" == "--cron" ]] && quota_notify_owner "$qa" "$qid" "$qu" "$qt" "$qp"
    done < <(mb_quota_usage)
    local pmiss soff
    pmiss=$(postmaster_missing | paste -sd' ' - || true)
    if [[ -n "$pmiss" ]]; then
      if [[ "$cron_mode" == "--cron" ]]; then postmaster_ensure >/dev/null 2>&1 || true; pmiss=$(postmaster_missing | paste -sd' ' - || true); fi
      [[ -z "$pmiss" ]] || warn "Нет адреса postmaster@ для: $pmiss — отчёты DMARC не приходят (создайте ящик в домене)"
    fi
    soff=$(st_cli query account --fields emailAddress,permissions --json 2>/dev/null \
      | jq -r 'select(.permissions["@type"] == "Merge" and (.permissions.disabledPermissions.emailSend // false)) | .emailAddress' 2>/dev/null | paste -sd' ' - || true)
    [[ -z "$soff" ]] || warn "Отправка запрещена: $soff — разрешить: js-mail mailbox send <ящик> on"
    if (( qcnt == 0 )); then
      good "Квоты ящиков не заданы (js-mail mailbox quota)"
    elif (( qmax < QUOTA_WARN_PCT )); then
      good "Ящиков с квотой: $qcnt, самый заполненный — на ${qmax}%"
    fi
  fi

  # Тест доставки (воскресенье 06:10, после провала — каждый день): Яндекс, Mail.ru, Gmail и записи DNS
  local dts=0 dst="" dwhy=""
  [[ -r "$BASE_DIR/deltest" ]] && read -r dts dst dwhy <"$BASE_DIR/deltest"
  if [[ "$dst" == "FAIL" ]]; then
    bad deltest "Тест доставки $(when "$dts") не пройден$( [[ -n "$dwhy" ]] && echo ": $dwhy" || echo " — js-mail test-send")"
  elif [[ "$dst" == "OK" ]]; then
    good "Тест доставки $(when "$dts"): SPF, DKIM, DMARC в порядке"
  fi
}

hc_ports() {
  section "🔌 Порты"
  local port listening
  listening=$(ss -H -ltn | awk '{print $4}')
  for port in 25 80 443 465 587 993 4190 $(wm_rc || echo 8080); do
    if grep -qE "[:.]${port}\$" <<<"$listening"; then good "порт $port слушается"; else bad "p-$port" "Порт $port не слушается"; fi
  done
  # Резервный MX (js-mail backup-mx): запись MX 20 у каждого домена и порт 25 у него
  if [[ -n "$BACKUP_MX" ]]; then
    local bd bmiss=""
    while read -r bd; do
      grep -qixF "$BACKUP_MX" <<<"$(dnsq +short MX "$bd" 2>/dev/null | awk '{print $2}' | sed 's/\.$//')" || bmiss+=" $bd"
    done < <(mail_domains)
    if [[ -n "$bmiss" ]]; then bad bmx "Нет записи MX 20 $BACKUP_MX у доменов:$bmiss — резервный MX не получит их почту"
    else good "Резервный MX $BACKUP_MX указан у всех доменов"; fi
    if nc -zw5 "$BACKUP_MX" 25 2>/dev/null; then good "Резервный MX $BACKUP_MX отвечает на порту 25"
    else [[ "$cron_mode" == "--cron" ]] || warn "Резервный MX $BACKUP_MX не отвечает на порту 25 (или исходящий порт 25 закрыт у провайдера)"; fi
  fi
  if relay_configured; then
    if nc -zw5 "$RELAY_HOST" "$RELAY_PORT" 2>/dev/null; then
      good "Исходящая почта — через релей $RELAY_HOST:$RELAY_PORT (доступен)"
    else
      bad relay "SMTP-релей $RELAY_HOST:$RELAY_PORT недоступен — письма копятся в очереди"
    fi
  else
    local p25
    p25=$(port25_status)
    case "$p25" in
      open) good "Исходящий порт 25 открыт (письма уходят напрямую)" ;;
      intercepted*) bad out25 "Исходящий порт 25 перехватывает провайдер (${p25#intercepted }) — нужен релей: js-mail relay" ;;
      *) bad out25 "Исходящий порт 25 закрыт — письма наружу не уйдут. Откройте его у провайдера или настройте релей: js-mail relay" ;;
    esac
  fi
  # Входящая почта: письмо извне на порт 25 доказывает, что MX, DNS и проброс порта работают.
  # Только подсказка, не сбой: на тихом ящике писем может не быть и при исправной настройке.
  if [[ "$cron_mode" != "--cron" ]] && container_running stalwart-mail; then
    local inb up_s started
    inb=$(last_inbound_external 168 || true)
    if [[ -n "$inb" ]]; then
      good "Входящий порт 25: последнее письмо извне $(ago "${inb%% *}") (с ${inb#* })"
    else
      started=$(docker inspect -f '{{.State.StartedAt}}' stalwart-mail 2>/dev/null || true)
      up_s=$(( $(date +%s) - $(date -d "${started:-now}" +%s 2>/dev/null || date +%s) ))
      if (( up_s > 3 * 86400 )); then
        warn "За 7 дней ни одного письма извне на порт 25 — возможно, входящая почта не доходит."
      else
        note "Писем извне на порт 25 с запуска Stalwart ещё не было."
      fi
      note "Проверить входящую: js-mail test-send port25 (ответ port25.com приходит входящим письмом) · журнал: js-mail maillog"
    fi
  fi
}

hc_ssl() {
  section "🔐 SSL-сертификаты"
  local pair host cert
  for pair in "$NC_DOMAIN:443" "$MAIL_HOSTNAME:443" "$NPM_DOMAIN:443" "$MAIL_HOSTNAME:993" "$MAIL_HOSTNAME:465"; do
    host="${pair%:*}"; port="${pair#*:}"
    cert=$(timeout 10 openssl s_client -connect "127.0.0.1:$port" -servername "$host" </dev/null 2>/dev/null \
      | openssl x509 2>/dev/null)
    if [[ -z "$cert" ]]; then
      bad "ssl-$pair" "SSL $pair: сертификат не получен"
    elif ! cert_matches "$host" <<<"$cert"; then
      bad "ssl-$pair" "SSL $pair: сертификат выдан не на это имя"
    elif [[ "$(openssl x509 -noout -subject <<<"$cert" | cut -d= -f2-)" == "$(openssl x509 -noout -issuer <<<"$cert" | cut -d= -f2-)" ]]; then
      bad "ssl-$pair" "SSL $pair: самоподписанный сертификат"
    elif ! openssl x509 -noout -checkend $((14 * 86400)) <<<"$cert" >/dev/null; then
      bad "ssl-$pair" "SSL $pair: истекает менее чем через 14 дней"
    else
      good "SSL $pair в порядке"
    fi
  done

  # MTA-STS: если запись опубликована, политика должна открываться по HTTPS и id — совпадать.
  # Автонастройка: когда DNS уже указывает сюда, а сертификата нет — выпускаем (не чаще раза в 6 часов).
  if container_running stalwart-mail && st_has_auth; then
    local md mid mwant need_certs=0 cl_try=0
    st_export_dns >/dev/null 2>&1 || true
    while read -r md; do
      [[ -n "$md" ]] || continue
      mid=$(mtasts_dns_id "$md")
      if [[ -n "$mid" ]]; then
        mwant=$(mtasts_want_id "$md")
        if ! mtasts_policy_works "$md"; then
          bad "mtasts-$md" "MTA-STS $md: политика не открывается по https://mta-sts.$md — js-mail clients certs"
          need_certs=1
        elif [[ -n "$mwant" && "$mid" != "$mwant" ]]; then
          bad "mtasts-id-$md" "MTA-STS $md: в DNS старый id — обновите TXT _mta-sts (js-mail clients)"
        else
          good "MTA-STS $md в порядке ($(mtasts_mode))"
        fi
      fi
      local an
      for an in autoconfig autodiscover; do
        if domain_points_here "$an.$md"; then
          if { [[ $an == autoconfig ]] && autoconfig_works "$md"; } || { [[ $an == autodiscover ]] && autodiscover_works "$md"; }; then
            good "Автонастройка $an.$md работает"
          else
            [[ "$cron_mode" == "--cron" ]] || warn "Автонастройка $an.$md: DNS есть, HTTPS нет — js-mail clients certs"
            need_certs=1
          fi
        fi
      done
    done < <(mail_domains)
    if (( need_certs )) && [[ "$cron_mode" == "--cron" ]]; then
      [[ -r "$BASE_DIR/clients-certs-try" ]] && cl_try=$(<"$BASE_DIR/clients-certs-try")
      if (( $(date +%s) - ${cl_try:-0} > 6 * 3600 )); then
        date +%s >"$BASE_DIR/clients-certs-try"
        if npm_authenticate >/dev/null 2>&1; then
          while read -r md; do npm_mail_domain_hosts "$md" || true; done < <(mail_domains)
        fi
      fi
    fi
  fi
}

hc_logs() {
  section "🗒️  Логи"
  local logs_b unl jsz
  logs_b=$(find /var/lib/docker/containers -name '*-json.log*' -type f -printf '%s\n' 2>/dev/null | awk '{ s += $1 } END { printf "%d", s }')
  unl=$(docker ps -q 2>/dev/null | xargs -r docker inspect -f '{{.Name}} {{.HostConfig.LogConfig.Type}} {{index .HostConfig.LogConfig.Config "max-size"}}' 2>/dev/null \
    | awk '$2 == "json-file" && $3 == "" { sub(/^\//, "", $1); print $1 }' | paste -sd' ' - || true)
  if (( ${logs_b:-0} > 2147483648 )); then
    bad logs "Логи контейнеров занимают $(human_bytes "$logs_b")"
  else
    good "Логи контейнеров: $(human_bytes "${logs_b:-0}")"
  fi
  if [[ -n "$unl" ]]; then
    [[ "$cron_mode" == "--cron" ]] || warn "Без ограничения размера лога (созданы до настройки Docker): $unl — пересоздайте их (js-mail update)."
  fi
  jsz=$(journalctl --disk-usage 2>/dev/null | grep -oE '[0-9.]+[KMGT]?B?' | head -n 1 || true)
  [[ -n "$jsz" ]] && good "Журнал systemd: $jsz (лимит 500 МБ)"
}

hc_backup() {
  section "💾 Бэкапы"
  if s3_configured; then
    local last=0 cts=0 cstatus=""
    [[ -r "$BASE_DIR/last-backup" ]] && last=$(<"$BASE_DIR/last-backup")
    if (( $(date +%s) - last < 2 * 86400 )); then good "Бэкап свежий"; else bad backup "Нет успешного бэкапа за последние 48 часов"; fi
    [[ -r "$BACKUP_CHECK_STATE" ]] && read -r cts cstatus <"$BACKUP_CHECK_STATE"
    if [[ -z "$cstatus" ]]; then
      [[ "$cron_mode" == "--cron" ]] || warn "Проверка бэкапов ещё не выполнялась (js-mail backup-check)."
    elif [[ "$cstatus" != "OK" ]]; then
      bad bcheck "Последняя проверка бэкапов не пройдена (js-mail backup-check)"
    elif (( $(date +%s) - cts > 8 * 86400 )); then
      bad bcheck "Бэкапы не проверялись больше 8 дней"
    else
      good "Проверка бэкапов пройдена $(date -d "@$cts" '+%d.%m')"
    fi
    local dts=0 dst=""
    [[ -r "$RESTORE_DRILL_STATE" ]] && read -r dts dst _ <"$RESTORE_DRILL_STATE"
    case "$dst" in
      OK)   good "Репетиция восстановления пройдена $(date -d "@$dts" '+%d.%m')" ;;
      FAIL) bad bdrill "Репетиция восстановления не пройдена (js-mail restore-drill)" ;;
    esac
  else
    [[ "$cron_mode" == "--cron" ]] || warn "Бэкапы не настроены."
  fi
}

do_health() (
  local cron_mode="${1:-}"
  local -a keys=() problems=()
  set +e
  set +o pipefail

  # На экране раздел копится и выводится целиком: если всё в порядке — одной строкой
  # (--full — все проверки). Пока раздел проверяется, крутится индикатор.
  local full=0 h_title="" h_ok=0 h_iss=0 h_gap=1
  local -a h_lines=() warns=()
  [[ "$cron_mode" == "--full" || "${HEALTH_FULL:-0}" == "1" ]] && { full=1; cron_mode=""; }
  # Идёт переезд: почта здесь остановлена нарочно — не тревожим
  if [[ "$cron_mode" == "--cron" && -f "$BASE_DIR/moving" ]]; then echo "$(date -Is) идёт переезд — проверка пропущена"; return 0; fi
  quiet() { [[ "$cron_mode" == "--cron" || "${HEALTH_QUIET:-0}" == "1" ]]; }
  hflush() {
    [[ -n "$h_title" ]] || return 0
    spin_stop
    if (( h_iss == 0 && full == 0 && h_ok > 0 )); then
      h_gap=0
      if (( h_ok == 1 )); then
        printf ' %s✔%s %s%s%s %s· %s%s\n' "$C_G" "$C_0" "$C_B" "$h_title" "$C_0" "$C_D" "${h_lines[0]#*$'\t'}" "$C_0"
      else
        printf ' %s✔%s %s%s%s %s· в порядке: %d из %d%s\n' "$C_G" "$C_0" "$C_B" "$h_title" "$C_0" "$C_D" "$h_ok" "$h_ok" "$C_0"
      fi
    else
      (( h_gap )) || printf '\n'
      printf ' %s%s%s\n' "$C_B" "$h_title" "$C_0"
      h_gap=1
      local l
      for l in "${h_lines[@]}"; do
        case "${l%%$'\t'*}" in
          ok)   printf '   %s✔%s %s\n' "$C_G" "$C_0" "${l#*$'\t'}" ;;
          bad)  printf '   %s✖%s %s\n' "$C_R" "$C_0" "${l#*$'\t'}" ;;
          warn) printf '   %s⚠%s %s\n' "$C_Y" "$C_0" "${l#*$'\t'}" ;;
          *)    printf '     %s%s%s\n' "$C_D" "${l#*$'\t'}" "$C_0" ;;
        esac
      done
      printf '\n'
    fi
    h_lines=(); h_title=""; h_ok=0; h_iss=0
  }
  good() { quiet && return 0; h_lines+=("ok"$'\t'"$*"); h_ok=$(( h_ok + 1 )); }
  bad() { # bad ключ сообщение
    keys+=("$1"); problems+=("$2")
    quiet && return 0
    h_lines+=("bad"$'\t'"$2"); h_iss=$(( h_iss + 1 ))
  }
  warn() {
    if quiet; then return 0; fi
    if [[ -z "$h_title" ]]; then printf ' %s⚠%s %s\n' "$C_Y" "$C_0" "$*" >&2; return 0; fi
    h_lines+=("warn"$'\t'"$*"); h_iss=$(( h_iss + 1 )); warns+=("$*")
  }
  note() {
    quiet && return 0
    if [[ -z "$h_title" ]]; then printf '   %s%s%s\n' "$C_D" "$*" "$C_0"; return 0; fi
    h_lines+=("note"$'\t'"$*")
  }
  section() {
    [[ -z "${HEALTH_STEP:-}" ]] || printf '%s' "$1" >"$HEALTH_STEP" 2>/dev/null || true
    quiet && return 0
    hflush
    h_title="$1"
    spin_start "проверяю: ${1#* }…"
  }
  trap 'spin_stop' EXIT
  if ! quiet; then printf '\n %s🩺 Проверка здоровья%s %s· %s%s\n\n' "$C_B" "$C_0" "$C_D" "$MAIL_HOSTNAME" "$C_0"; fi

  [[ -n "$MAIL_HOSTNAME" ]] || die "Сначала выполните установку."
  local ip c hq="-"
  ip=$(public_ip)

  # Разделы проверки — функции hc_*: пользуются good, bad, warn, note, section и ip, cron_mode, hq отсюда
  local hs
  for hs in cont guard res dns bl net queue boxes ports ssl logs backup; do "hc_$hs"; done

  printf '%s %s %s\t%s\n' "$(date +%s)" "${#problems[@]}" "$hq" "${problems[0]:-}" >"$HEALTH_LAST" 2>/dev/null || true
  os_upd_refresh 2>/dev/null || true
  printf '%s\n' "${problems[@]}" >"$BASE_DIR/health-problems" 2>/dev/null || true
  printf '%s\n' "${keys[@]}" >"$BASE_DIR/health-keys" 2>/dev/null || true
  local text
  text=$(printf '• %s\n' "${problems[@]}")
  if [[ "$cron_mode" == "--cron" ]]; then
    ( digest_flush ) >/dev/null 2>&1 || true
    monitor_ping "${#problems[@]}" "$text"
    boot_check "${#problems[@]}"
    bounce_scan
    login_scan
    ( mrule_watch ) || true
    mail_stats_scan
    ( sched_tick ) || true
    ( snooze_tick ) || true
    check_ip_change
    wm_rc || aio_post_deploy >/dev/null 2>&1 || true
    # О новой версии js-mail сообщаем один раз
    local newv told=""
    refresh_latest_version
    newv=$(newer_version)
    [[ -r "$BASE_DIR/latest-notified" ]] && told=$(<"$BASE_DIR/latest-notified")
    local cu cu_told=""
    refresh_container_updates
    cu=$(container_updates)
    [[ -r "$BASE_DIR/updates-notified" ]] && cu_told=$(<"$BASE_DIR/updates-notified")
    if [[ -n "$cu" && "$cu" != "$cu_told" ]] \
       && max_info "$(mx_msg "📦" "Доступны обновления" "$(h "$(cu_lines | sed 's/^/🆕 /')")" "" "▶️ Установить: <code>js-mail update</code> (пункт 13 меню)")" \
            "$(kb "$(kb_row "🔄 Обновить контейнеры|ask:update")")"; then
      echo "$cu" >"$BASE_DIR/updates-notified"
    elif [[ -z "$cu" ]]; then
      rm -f "$BASE_DIR/updates-notified"
    fi
    local -a whatsnew=()
    if [[ -n "$newv" && "$newv" != "$told" && -r "$LATEST_CHANGELOG" ]]; then
      mapfile -t whatsnew < <(changelog_since "$JS_VERSION" "$LATEST_CHANGELOG" | grep '^- ' | head -n 10 \
        | sed -e 's/`//g' -e 's/^- //' | while IFS= read -r l; do printf '• %s\n' "$(h "$l")"; done)
      if [[ ${#whatsnew[@]} -gt 0 ]]; then whatsnew=("" "<b>Что нового:</b>" "${whatsnew[@]}"); fi
    fi
    if [[ -n "$newv" && "$newv" != "$told" ]] \
       && max_send "$(mx_msg "🆕" "Вышла новая версия JS Mail" "🏷️ <b>$newv</b> (у вас $JS_VERSION)" "${whatsnew[@]}" "" "▶️ Обновить: <code>js-mail self-update</code> (пункт 14 меню)")" \
            "$(kb "$(kb_row "⚡ Обновить JS Mail|ask:selfupdate")")"; then
      echo "$newv" >"$BASE_DIR/latest-notified"
    fi
    # Сообщаем при изменении списка проблем и напоминаем раз в сутки
    local sig prev="" prev_ts=0 now
    now=$(date +%s)
    sig=$(printf '%s\n' "${keys[@]}" | sha256sum | cut -d' ' -f1)
    [[ -r "$HEALTH_STATE" ]] && read -r prev prev_ts <"$HEALTH_STATE"
    if [[ ${#problems[@]} -gt 0 ]]; then
      printf '%s проблем: %s\n%s\n' "$(date -Is)" "${#problems[@]}" "$text"
      if [[ "$sig" != "$prev" ]] || (( now - prev_ts >= 86400 )); then
        local -a hb=("🩺 Проверить снова|health" "🏠 Панель|menu")
        [[ " ${keys[*]} " == *" reboot "* ]] && hb=("🔁 Перезагрузить|ask:reboot" "${hb[@]}")
        [[ " ${keys[*]} " == *" deltest "* ]] && hb=("✉️ Тест доставки|job:testsend" "${hb[@]}")
        if max_send "$(mx_msg "⚠️" "Найдены проблемы: ${#problems[@]}" "$(h "$text")" "" "🩺 Подробно: <code>js-mail health</code>")" \
           "$(kb_grid "${hb[@]}")"; then echo "$sig $now" >"$HEALTH_STATE"; fi
      fi
    elif [[ -n "$prev" ]]; then
      max_info "$(mx_msg "✅" "Все проблемы устранены" "🎉 Сервер снова в полном порядке")"
      rm -f "$HEALTH_STATE"
    fi
  elif ! quiet; then
    hflush
    health_card
  fi
  [[ ${#problems[@]} -eq 0 ]]
)

# Итоговая карточка проверки здоровья: проблемы и чем их исправить
health_hint() {
  local k="$1" m="$2"
  [[ "$m" != *"js-mail "* ]] || return 0
  case "$k" in
    a-*|mx-*|spf-*|dmarc-*|dkim-*|caa-*|aaaa) echo "js-mail dns — какие записи создать у регистратора" ;;
    ssl-*)   echo "js-mail sync-certs; если не помогло — проверьте A-записи (js-mail dns)" ;;
    c-*|p-*) echo "js-mail update (перезапустит контейнеры)" ;;
    f2b*)    echo "systemctl restart fail2ban" ;;
    backup)  echo "js-mail backup" ;;
    bcheck)  echo "js-mail backup-check" ;;
    bdrill)  echo "js-mail restore-drill" ;;
    queue)   echo "js-mail maillog — почему письма не уходят" ;;
    bl-*)    echo "проверьте IP на сайте спам-листа и запросите удаление" ;;
    disk|logs) echo "освободите место: docker system df, du -sh /var/log" ;;
    ram)     echo "добавьте памяти ВМ или swap" ;;
    mtu)     echo "проверьте MTU на роутере" ;;
    *) ;;
  esac
}

health_card() {
  local i n=${#problems[@]} w=${#warns[@]} hint prev=""
  (( h_gap )) || printf '\n'
  if (( n == 0 )); then
    printf ' %s┌──────────────────────────────────────────────────────────────────┐%s\n' "$C_G" "$C_0"
    printf ' %s│%s %s🎉 Проблем не найдено%s%s\e[69G%s│%s\n' "$C_G" "$C_0" "$C_G$C_B" "$C_0" "$( (( w > 0 )) && printf ' · предупреждений: %d' "$w")" "$C_G" "$C_0"
    printf ' %s└──────────────────────────────────────────────────────────────────┘%s\n' "$C_G" "$C_0"
    return 0
  fi
  printf ' %s┌──────────────────────────────────────────────────────────────────┐%s\n' "$C_R" "$C_0"
  printf ' %s│%s %s✖ Проблем: %d%s%s\e[69G%s│%s\n' "$C_R" "$C_0" "$C_R$C_B" "$n" "$C_0" "$( (( w > 0 )) && printf '  ⚠ предупреждений: %d' "$w")" "$C_R" "$C_0"
  printf ' %s└──────────────────────────────────────────────────────────────────┘%s\n' "$C_R" "$C_0"
  for (( i = 0; i < n; i++ )); do
    printf '  %s%2d.%s %s\n' "$C_R" "$(( i + 1 ))" "$C_0" "${problems[i]}"
    hint=$(health_hint "${keys[i]}" "${problems[i]}")
    if [[ -n "$hint" && "$hint" != "$prev" ]]; then printf '      %s→ %s%s\n' "$C_C" "$hint" "$C_0"; fi
    prev="$hint"
  done
  printf '\n   %sВсе проверки подробно: js-mail health --full%s\n' "$C_D" "$C_0"
}

