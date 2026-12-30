# ============================================================================
# Тест доставки: письмо с временного ящика, слежение за очередью, отчёт SPF/DKIM/DMARC
# ============================================================================
TEST_VERIFIER="check-auth@verifier.port25.com"
TEST_USER="js-mail-test"

# mail_curl URL ЛОГИН ПАРОЛЬ [аргументы curl] — к своему Stalwart через 127.0.0.1
# (сертификат выписан на имя сервера, поэтому --resolve; -k — если сертификат ещё самоподписанный)
mail_curl() {
  local url="$1" user="$2" pass="$3" port
  shift 3
  port="${url#*://*:}"; port="${port%%/*}"
  curl -sS -k -m 60 --resolve "$MAIL_HOSTNAME:$port:127.0.0.1" --url "$url" \
    -K <(printf 'user = %s\n' "$(curl_cfg_q "$user:$pass")") "$@"
}

# UID писем во «Входящих»
mail_uids() {
  mail_curl "imaps://$MAIL_HOSTNAME:993/INBOX" "$1" "$2" -X 'UID SEARCH ALL' 2>/dev/null \
    | tr -d '\r' | sed -n 's/^\* SEARCH//p' | tr -s ' ' '\n' | grep -E '^[0-9]+$' || true
}

# ---- Проверка доставки в Россию: Яндекс, Mail.ru и Gmail ----------------------------
# Сервер разговаривает с их почтовыми серверами до DATA (письмо не отправляется) и
# проверяет записи DNS, на которые они смотрят: PTR, SPF, DKIM, DMARC.
smtp_read() { # FD → «код текст» (многострочный ответ склеивается)
  local fd="$1" line="" all=""
  while IFS= read -r -t 20 line <&"$fd"; do
    line="${line%$'\r'}"; all+="${line:4} "
    [[ "${line:3:1}" == "-" ]] || break
  done
  if [[ "$line" =~ ^[0-9]{3} ]]; then printf '%s %s\n' "${line:0:3}" "${all% }"; else echo "000 нет ответа"; fi
}
smtp_probe() { # MX HELO ОТ КОМУ → строки «шаг код текст»; код 0 — сервер готов принять письмо
  local fd r step rc=0
  timeout 12 bash -c ': <>"/dev/tcp/$1/25"' _ "$1" 2>/dev/null || { echo "conn 000 порт 25 не отвечает"; return 1; }
  { exec {fd}<>"/dev/tcp/$1/25"; } 2>/dev/null || { echo "conn 000 не удалось подключиться к порту 25"; return 1; }
  r=$(smtp_read "$fd"); echo "conn $r"
  if [[ "$r" == 220* ]]; then
    for step in "EHLO $2" "MAIL FROM:<$3>" "RCPT TO:<$4>"; do
      printf '%s\r\n' "$step" >&"$fd"
      r=$(smtp_read "$fd"); echo "${step%% *} $r"
      [[ "$r" == 2* ]] || { rc=1; break; }
    done
    { printf 'QUIT\r\n' >&"$fd"; } 2>/dev/null; smtp_read "$fd" >/dev/null
  else rc=1; fi
  exec {fd}>&-
  return "$rc"
}
# Ошибка теста: предупреждение на экран, bad вызывающего и — если задан TEST_WHY — причина в файл для проверки здоровья
test_bad() { # ТЕКСТ [ЧТО — почта или домен, для причины]
  bad=1; warn "$1"
  [[ -z "${TEST_WHY:-}" ]] || printf '%s\n' "${2:+$2: }$1" >>"$TEST_WHY"
}
# test_dns_dom ДОМЕН — SPF, DKIM (все ключи, сверка значения), DMARC; поднимает bad/soft вызывающего
test_dns_dom() {
  local dom="$1" res p n t v exp cur kt nk=0
  res=$(dnsq +short TXT "$dom" 2>/dev/null | sed 's/" "//g; s/"//g' | grep -i 'v=spf1' | head -n 1)
  if [[ -z "$res" ]]; then test_bad "SPF для $dom нет — письма попадут в спам"
  elif [[ "$res" == *"+all"* ]]; then test_bad "SPF $dom разрешает отправку всем (+all) — замените на -all"
  else ok "SPF: $res"; fi
  [[ -s "$DNS_DIR/$dom.zone" ]] || st_export_dns >/dev/null 2>&1 || true
  while IFS=$'\t' read -r n t v; do
    [[ "$t" == TXT && "$n" == *._domainkey.* ]] || continue
    nk=$((nk + 1))
    if [[ "$v" == *ed25519* ]]; then kt="Ed25519"; else kt="RSA"; fi
    exp=$(tr -d ' ' <<<"$v")
    cur=$(dnsq +short TXT "$n" 2>/dev/null | sed 's/" "//g; s/"//g' | tr -d ' ' | grep -i 'DKIM1' | head -n 1 || true)
    if [[ "$cur" == "$exp" ]]; then ok "DKIM $kt: $n"
    elif [[ -z "$cur" ]]; then test_bad "DKIM $kt: нет записи $n — без подписи письма уходят в спам"
    elif (( ${#cur} < ${#exp} )) && [[ "${exp:0:${#cur}}" == "$cur" ]]; then
      test_bad "DKIM $kt: запись $n обрезана — в DNS ${#cur} символов из ${#exp}."
      note "   Регистратор сократил длинное значение, подпись не сходится — Gmail кладёт письма в спам."
      note "   Добавьте запись заново частями по 255 символов: мини-приложение → «Домены и DNS» → «DNS» → «Частями»."
    else test_bad "DKIM $kt: в DNS другой ключ ($n) — замените значением из «Домены и DNS»"; fi
    [[ "$kt" == RSA && "$cur" != "$exp" ]] && note "   Gmail проверяет именно RSA-подпись: пока она не сходится, письма в Gmail попадают в спам."
  done < <(zone_records "$DNS_DIR/$dom.zone" 2>/dev/null)
  (( nk )) || note "DKIM: не знаю ключей домена — записи покажет «Домены и DNS»"
  res=$(dnsq +short TXT "_dmarc.$dom" 2>/dev/null | sed 's/" "//g; s/"//g' | grep -i 'v=DMARC1' | head -n 1)
  if [[ -z "$res" ]]; then warn "DMARC для $dom нет — Gmail и Mail.ru без него чаще кладут письма в спам"; soft=1
  else
    p=$(sed -n 's/.*[; ]p=\([a-z]*\).*/\1/p' <<<" $res")
    ok "DMARC: p=${p:-?}"
  fi
  return 0
}

# test_doms [ДОМЕН|all] → домены для проверки, по одному в строке
test_doms() {
  if [[ -n "${1:-}" && "$1" != all ]]; then
    is_mail_domain "${1,,}" || die "Домен $1 не подключён к почте. Подключённые: $(mail_domains | paste -sd' ' -)"
    printf '%s\n' "${1,,}"
  else mail_domains; fi
}

# Проверка всех доменов запоминает итог, откуда бы её ни запустили: из MAX, панели или командой (свой TEST_WHY — итог запомнит вызвавший)
do_test_ru() { # [ДОМЕН|all]
  local rc=0 wf
  if [[ -n "${TEST_WHY:-}" || ( -n "${1:-}" && "${1:-}" != all ) ]]; then test_ru_run "$@"; return $?; fi
  wf=$(mktemp)
  TEST_WHY="$wf" test_ru_run "$@" || rc=$?
  deltest_save "$rc" "$wf"; rm -f "$wf"
  return "$rc"
}
test_ru_run() {
  local ip ptr bad=0 soft=0 name mxd rcpt out step="" code="" txt="" d doms=() mxs=() who prc=0 c25=0 tmp
  dns_init
  mapfile -t doms < <(test_doms "${1:-}")
  (( ${#doms[@]} )) || die "Нет почтовых доменов"
  ip=$(public_ip)
  hdr "🇷🇺 ДОСТАВКА В ЯНДЕКС И MAIL.RU"
  echo " Сервер $MAIL_HOSTNAME · IP $ip · $(if (( ${#doms[@]} > 1 )); then echo "домены ${doms[*]}"; else echo "домен ${doms[0]}"; fi)"
  echo
  echo " Сервер:"
  ptr=$(dnsq +short -x "$ip" 2>/dev/null | head -n 1 | sed 's/\.$//')
  if relay_configured; then ok "PTR не важен: письма уходят через релей $RELAY_HOST"
  elif [[ "${ptr,,}" == "${MAIL_HOSTNAME,,}" ]]; then ok "PTR: $ip → $ptr"
  elif [[ -n "$ptr" ]]; then warn "PTR: $ip → $ptr, а нужно $MAIL_HOSTNAME — попросите провайдера поменять"; soft=1
  else warn "PTR для $ip нет — Mail.ru и Яндекс часто кладут такие письма в спам; PTR настраивает провайдер"; soft=1; fi
  if ! relay_configured && ! grep -qxF "$ip" <<<"$(dnsq +short A "$MAIL_HOSTNAME" 2>/dev/null)"; then
    warn "$MAIL_HOSTNAME не указывает на $ip — имя в приветствии (EHLO) не совпадёт с IP"; soft=1
  else ok "$MAIL_HOSTNAME → $ip"; fi
  for d in "${doms[@]}"; do
    echo
    echo " Домен $d — записи, которые проверяют Яндекс, Mail.ru и Gmail:"
    test_dns_dom "$d"
  done
  echo
  if relay_configured; then
    note "Письма уходят через релей $RELAY_HOST — Яндекс, Mail.ru и Gmail видят его IP, а не этот сервер."
    note "Прямой разговор с их серверами пропускаю."
  else
    for name in yandex.ru mail.ru gmail.com; do
      mapfile -t mxs < <(dnsq +short MX "$name" 2>/dev/null | sort -n | awk '{print $2}' | sed 's/\.$//' | grep . | head -n 2)
      (( ${#mxs[@]} )) || case "$name" in yandex.ru) mxs=(mx.yandex.ru) ;; mail.ru) mxs=(mxs.mail.ru) ;; *) mxs=(gmail-smtp-in.l.google.com) ;; esac
      rcpt="postmaster@$name"
      who=$(case "$name" in yandex.ru) echo Яндекс ;; mail.ru) echo Mail.ru ;; *) echo Gmail ;; esac)
      echo " $who (${mxs[0]}):"
      for d in "${doms[@]}"; do
        # Не ответил или отказал временно (4xx) — пробуем запасной сервер той же почты, как это делает сама отправка
        for mxd in "${mxs[@]}"; do
          prc=0; out=$(smtp_probe "$mxd" "$MAIL_HOSTNAME" "postmaster@$d" "$rcpt") || prc=1
          read -r step code txt < <(tail -n 1 <<<"$out")
          [[ "$step:$code" == conn:000 ]] || c25=1
          (( prc )) && [[ "$code" == 000 || "$code" == 4* ]] || break
        done
        if (( ! prc )); then
          ok "$d: сервер готов принять письмо (EHLO, MAIL FROM, RCPT — 250)"
        else
          tmp=""; [[ "$code" != 4* ]] || tmp="временно "
          case "$step:$code" in
            conn:000) test_bad "нет соединения с портом 25" "$who"; break ;;
            conn:*)   test_bad "сервер ${tmp}отказал сразу при подключении ($code): ${txt:0:220}" "$who"; break ;;
            EHLO:*)   test_bad "${tmp}не принял приветствие $MAIL_HOSTNAME ($code): ${txt:0:220}" "$who"; break ;;
            MAIL:4*)  test_bad "$d: временно отказал отправителю ($code): ${txt:0:220}" "$who" ;;
            MAIL:*)   test_bad "$d: отказал отправителю — вероятно, IP или домен в чёрном списке ($code): ${txt:0:220}" "$who" ;;
            RCPT:*)   if [[ "$txt" =~ [Ss]pam|[Bb]lock|[Rr]eject|[Pp]olicy|blacklist ]]; then test_bad "$d: ${tmp}отказал получателю ($code): ${txt:0:220}" "$who"
                      else ok "$d: отправителя принял; получатель $rcpt отклонён ($code) — для проверки это не важно"; fi ;;
            *)        test_bad "$d: ошибка ($code): ${txt:0:220}" "$who" ;;
          esac
        fi
      done
    done
    (( c25 )) || note "Порт 25 не ответил ни у кого — похоже, провайдер закрыл его для исходящих; подключите SMTP-релей (js-mail relay)."
  fi
  echo
  if (( bad )); then warn "Письма могут не доходить или попадать в спам — исправьте то, что отмечено выше."; return 1; fi
  if (( soft )); then ok "Яндекс, Mail.ru и Gmail готовы принимать письма; замечания выше влияют на попадание в спам."; return 0; fi
  ok "Яндекс, Mail.ru и Gmail готовы принимать письма с этого сервера."
}

# do_test_send [АДРЕС [ДОМЕН|all]] — без адреса проверка Яндекса, Mail.ru и Gmail; с адресом — тестовое письмо
# с каждого подключённого домена (или с одного указанного)
do_test_send() (
  local to="${1:-}" sel="${2:-}" verifier=0 d rc=0 doms=() res=()
  [[ -n "$MAIL_HOSTNAME" ]] || die "Сначала выполните установку."
  mb_need_stalwart
  if [[ -z "$to" ]] && has_tty; then
    note "Enter — автопроверка: сервер поговорит с почтой Яндекса, Mail.ru и Gmail (письмо не отправляется)"
    note "и проверит PTR, SPF, DKIM, DMARC всех доменов. Или укажите свой адрес — придёт настоящее"
    note "тестовое письмо с каждого домена (с временного ящика $TEST_USER@…, он удалится после проверки)."
    ask to "Адрес получателя (Enter — Яндекс, Mail.ru и Gmail)" ""
  fi
  if [[ -z "$to" ]]; then do_test_ru "$sel"; return $?; fi
  if [[ "$to" == port25 ]]; then to="$TEST_VERIFIER"; verifier=1; [[ -n "$sel" ]] || sel="$MAIL_DOMAIN"; fi
  [[ "$to" =~ ^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$ ]] || die "Некорректный адрес: $to"
  # Домен получателя подключён на этом сервере: письмо не уйдёт наружу, а ящика здесь нет
  if is_mail_domain "${to#*@}" && [[ -z "$(mb_resolve "${to,,}")" ]]; then
    local mx; mx=$(dns_init >/dev/null 2>&1; dnsq +short MX "${to#*@}" 2>/dev/null | awk '{print $NF}' | sed 's/\.$//' | head -n 1)
    if [[ -n "$mx" && "$mx" != "$MAIL_HOSTNAME" ]]; then
      die "Домен ${to#*@} подключён на этом сервере, но его почта — на $mx. Сервер считает адреса @${to#*@} своими и не отправляет их туда, а ящика ${to,,} здесь нет. Если почта домена остаётся на $mx — удалите домен отсюда: js-mail domain remove ${to#*@}"
    fi
    die "Ящика ${to,,} на этом сервере нет (домен ${to#*@} — здешний). Проверьте адрес или создайте ящик."
  fi
  mapfile -t doms < <(test_doms "$sel")
  (( ${#doms[@]} )) || die "Нет почтовых доменов"
  (( ${#doms[@]} == 1 )) || note "Письма уйдут с каждого домена: ${doms[*]}"
  for d in "${doms[@]}"; do
    (( ${#doms[@]} == 1 )) || hdr "📨 С ДОМЕНА $d"
    if test_send_one "$to" "$d" "$verifier"; then res+=("✅ $d — письмо принято"); else rc=1; res+=("❌ $d — см. выше"); fi
  done
  if (( ${#doms[@]} > 1 )); then
    echo
    echo " Итог по доменам:"
    printf '   %s\n' "${res[@]}"
    (( verifier )) || note "Сравните письма в ящике $to: в «Показать оригинал» у каждого SPF, DKIM и DMARC — PASS."
  fi
  return "$rc"
)

# test_mime ОТ КОМУ ДОМЕН → письмо (текст + HTML), строки через CRLF
test_mime() {
  local from="$1" to="$2" dom="$3" lb tx bnd when
  when=$(date '+%d.%m.%Y %H:%M %Z')
  tx="Здравствуйте!

Это тестовое письмо с вашего почтового сервера. Раз вы его видите — отправка с адресов @$dom работает.

Отправитель: $from
Сервер: $MAIL_HOSTNAME
Отправлено: $when
Версия: JS Mail $JS_VERSION

Письмо попало в «Спам»? Отметьте «Не спам» и посмотрите, прошли ли проверки подписи:

1. Gmail: «⋮» → «Показать оригинал» — SPF, DKIM и DMARC должны быть PASS
2. Яндекс: «⋯» → «Свойства письма» — spf=pass, dkim=pass, dmarc=pass
3. Mail.ru: «Ещё» → «Служебные заголовки» — строка Authentication-Results

Если DKIM не PASS, откройте в мини-приложении «Домены и DNS» → $dom: там видно, какая запись не совпадает или обрезана."
  lb=$(MAIL_DOMAIN="$dom" letter_body test "Проверка доставки: $dom" "$tx")
  bnd="jsm-$(date +%s)-$RANDOM"
  {
    printf 'Date: %s\n' "$(LC_ALL=C date -R)"
    printf 'From: =?UTF-8?B?%s?= <%s>\n' "$(printf '%s' 'Почта' | base64 -w0)" "$from"
    printf 'To: <%s>\n' "$to"
    printf 'Subject: =?UTF-8?B?%s?=\n' "$(printf '%s' "Проверка доставки: $dom ($MAIL_HOSTNAME)" | base64 -w0)"
    printf 'Message-ID: <js-mail-test.%s.%s@%s>\n' "$(date +%s)" "$RANDOM" "$MAIL_HOSTNAME"
    printf 'MIME-Version: 1.0\nContent-Type: multipart/alternative; boundary="%s"\n\n' "$bnd"
    printf -- '--%s\nContent-Type: text/plain; charset=utf-8\nContent-Transfer-Encoding: base64\n\n' "$bnd"
    jq -r '.bodyValues.t.value' <<<"$lb" | base64 -w76
    printf -- '--%s\nContent-Type: text/html; charset=utf-8\nContent-Transfer-Encoding: base64\n\n' "$bnd"
    jq -r '.bodyValues.h.value' <<<"$lb" | base64 -w76
    printf -- '--%s--\n' "$bnd"
  } | sed 's/$/\r/'
}

# test_send_one АДРЕС ДОМЕН VERIFIER — письмо с временного ящика js-mail-test@ДОМЕН, слежение за очередью
test_send_one() (
  local to="$1" dom="$2" verifier="$3" addr did old id="" pass tmp out q st last="" i gone=0 uid body
  addr="$TEST_USER@$dom"
  did=$(st_domain_id "$dom")
  [[ -n "$did" ]] || die "Домена $dom нет в Stalwart."
  old=$(mb_resolve "$addr")
  if [[ -n "$old" ]]; then st_cli delete account --ids "$old" >/dev/null 2>&1 || true; fi
  pass=$(gen_password)
  tmp=$(mktemp)
  trap 'rm -f "$tmp"; if [[ -n "$id" ]]; then st_cli delete account --ids "$id" >/dev/null 2>&1 || true; fi' EXIT
  st_cli create account --field '@type=User' --field name="$TEST_USER" --field domainId="$did" \
    --field 'description=js-mail: тест доставки (удаляется автоматически)' \
    --field "credentials=$(jq -cn --arg p "$pass" '{"0": {"@type": "Password", secret: $p}}')" >/dev/null 2>&1 \
    || die "Не удалось создать временный ящик $addr."
  id=$(mb_resolve "$addr")
  [[ -n "$id" ]] || die "Временный ящик не найден после создания."
  test_mime "$addr" "$to" "$dom" >"$tmp"

  # Пробные письма прошлых тестов, застрявшие в очереди, мешают следить за новым — убираем их
  for i in $(st_cli query queuedmessage --where returnPath="$addr" --fields id --json 2>/dev/null | jq -r '.id // empty' 2>/dev/null); do
    [[ "$i" =~ ^[A-Za-z0-9]+$ ]] && st_cli delete queuedmessage --ids "$i" >/dev/null 2>&1
  done
  step "✉️  Отправка: $addr → $to"
  out=$(mail_curl "smtps://$MAIL_HOSTNAME:465" "$addr" "$pass" --mail-from "$addr" --mail-rcpt "$to" --upload-file "$tmp" 2>&1) \
    || die "Сервер не принял письмо: $out"
  ok "Stalwart принял письмо (вход по паролю и порт 465 работают)."
  if relay_configured; then log "Отправка идёт через релей $RELAY_HOST:$RELAY_PORT."; fi

  log "Слежу за очередью отправки (до 3 минут)..."
  for i in $(seq 1 36); do
    q=$(st_cli query queuedmessage --where returnPath="$addr" --fields id,recipients --json 2>/dev/null || true)
    if [[ -z "$q" ]]; then gone=1; break; fi
    st=$(jq -r '.recipients | to_entries[0].value.status | "\(.["@type"] // "?")\t\(.errorMessage // .responseMessage // .reason // "")"' <<<"$q" 2>/dev/null | head -n 1)
    if [[ "$st" != "$last" && "${st%%$'\t'*}" != "Scheduled" ]]; then
      if [[ "${st#*$'\t'}" =~ [Cc]ertificate|TLS ]]; then
        note "У сервера получателя неисправный сертификат TLS — Stalwart повторит отправку без его проверки."
      else
        warn "Попытка не удалась: ${st#*$'\t'}"
      fi
      last="$st"
    fi
    sleep 5
  done
  if [[ $gone -eq 0 ]]; then
    err "За 3 минуты письмо не ушло — оно остаётся в очереди, Stalwart будет повторять попытки."
    [[ -n "$last" ]] && err "Последняя ошибка: ${last#*$'\t'}"
    if [[ "$last" =~ DNS\ resolution|lookup\ error ]] && [[ -n "$(docker_dns_stale)" ]]; then
      note "У почты нет DNS: Docker запустился раньше, чем сеть выдала DNS. Исправление: js-mail health"
      note "(перезапустит контейнеры), затем письмо из очереди уйдёт само."
    elif [[ "$last" =~ DNS\ resolution|lookup\ error ]]; then
      note "Почта не смогла найти сервер получателя в DNS. Проверьте домен получателя и DNS сервера: js-mail health."
    elif relay_configured; then
      note "Проверьте релей: js-mail relay test, и что домен $dom подтверждён в сервисе релея."
    else
      note "Частые причины: провайдер закрыл исходящий порт 25 (js-mail health, раздел «Порты»)"
      note "или получатель отклоняет письма без PTR. Решение — SMTP-релей: js-mail relay setup"
    fi
    exit 1
  fi
  ok "Письмо ушло из очереди."

  # Отказ (bounce) приходит во «Входящие» временного ящика почти сразу
  sleep 5
  uid=$(mail_uids "$addr" "$pass" | head -n 1)
  if [[ -n "$uid" && $verifier -eq 0 ]]; then
    body=$(mail_curl "imaps://$MAIL_HOSTNAME:993/INBOX/;UID=$uid" "$addr" "$pass" 2>/dev/null || true)
    err "Сервер получателя вернул письмо (отказ):"
    grep -aiE '^(Subject:|Diagnostic-Code:|Status:)|[45][0-9][0-9][ -][0-9]\.[0-9]' <<<"$body" | head -n 8 | sed 's/^/   /'
    exit 1
  fi
  if [[ $verifier -eq 0 ]]; then
    ok "Сервер получателя принял письмо. Проверьте ящик $to (и папку «Спам»)."
    note "В заголовках письма SPF, DKIM и DMARC должны быть PASS."
    return 0
  fi

  log "Жду отчёт от port25.com (до 3 минут)..."
  for i in $(seq 1 18); do
    uid=$(mail_uids "$addr" "$pass" | tail -n 1)
    [[ -n "$uid" ]] && break
    sleep 10
  done
  if [[ -z "$uid" ]]; then
    warn "Отчёт не пришёл. Письмо ушло, но проверьте приём почты (порт 25 из интернета, MX — js-mail dns)"
    warn "или отправьте тест на свой адрес: js-mail test-send ваш@gmail.com"
    exit 1
  fi
  body=$(mail_curl "imaps://$MAIL_HOSTNAME:993/INBOX/;UID=$uid" "$addr" "$pass" 2>/dev/null || true)
  hdr "📋 ОТЧЁТ PORT25.COM"
  local line res name icon fails=0
  while IFS= read -r line; do
    line="${line%$'\r'}"
    name="${line%%check:*}"; name="${name//\"/}"; name="${name%"${name##*[![:space:]]}"}"
    res="${line##*check:}"; res="${res//[[:space:]]/}"
    case "$res" in
      pass|ham|none|neutral) icon="✅" ;;
      *) icon="❌"; fails=$((fails + 1)) ;;
    esac
    printf '   %s %-14s %s\n' "$icon" "$name" "$res"
  done < <(grep -aE '^[A-Za-z"]+[A-Za-z" ]* check: +[a-z]+' <<<"$body" | head -n 8)
  ok "Ответ пришёл — значит, и приём почты из интернета работает."
  if (( fails > 0 )); then
    warn "Есть непройденные проверки:"
    note "  SPF fail — нет/неверная SPF-запись (js-mail dns); при релее — нет include сервиса."
    note "  DKIM fail — нет DKIM-записи (js-mail dns). iprev fail — нет PTR (провайдер) → релей."
    note "  SpamAssassin spam — подробности в отчёте; обычно из-за PTR или домена без истории."
    exit 1
  fi
  ok "Все проверки пройдены 🎉"
)

