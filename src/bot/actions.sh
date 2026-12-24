# Нажатие кнопки администратором
bot_action() {
  local raw="$1" chat="$2" cb="$3" act edit=0 body="" arg ts out rc=0
  BOT_CHAT="$chat"
  if [[ "$raw" == e/* ]]; then edit=1; raw="${raw#e/}"; fi
  [[ "$raw" =~ ^[a-z]+(:[A-Za-z0-9@._:/+-]*)?$ ]] || { bot_answer "$cb" "" "Неизвестная кнопка"; return 0; }
  act="${raw%%:*}"; arg=""; [[ "$raw" == *:* ]] && arg="${raw#*:}"
  local BOT_ACT="$raw"
  (( edit == 0 )) || bot_loader_start e
  case "$act" in
    menu)    rm -f "$BASE_DIR/bot-wait-$chat"; body=$(bot_screen_menu) ;;
    more)    body=$(bot_screen_menu more) ;;
    hres)    body=$(scr "$(bot_health_text)" "$(kb "$(kb_row "🩺 Проверить снова|health")" "$(nav_row hres)")") ;;
    # «✅ Это я» под сообщением о входе: сообщение меняется на подтверждение, кнопки убираются
    # (место входа уже запомнено — о нём больше не напомню)
    ok|okl)
      local la="" lip=""
      if [[ "$act" == okl && "$arg" == *@*:* ]]; then la="${arg%%:*}"; lip="${arg#*:}"; fi
      bot_answer "$cb" "$(scr "$(mx_msg "✅" "Вход подтверждён" ${la:+"📮 <b>$(h "$la")</b>"} ${lip:+"🌍 IP <code>$(h "$lip")</code>"} "" \
        "Отмечено, что это вы. С этого места напоминать больше не буду.")" "$(kb "$(kb_row "🏠 Панель|menu")")")" "👍"
      return 0 ;;
    tcc)
      # «Доверять стране»: тревоги о входах почтовых программ из этой страны больше не нужны ни для одного ящика (VPN, поездки)
      if cc_trust "$arg"; then
        bot_answer "$cb" "$(scr "$(mx_msg "🌍" "Страна доверенная" "🏳️ $(cc_flag "$arg") $(h "$(cc_name "$arg")")" "" \
          "Входы почтовых программ из этой страны больше не вызывают тревогу. Список: файл trusted-countries на сервере.")" "$(kb "$(kb_row "🏠 Панель|menu")")")" "👍"
      else
        bot_answer "$cb" "" "Неизвестная страна"
      fi
      return 0 ;;
    mla)
      local mo="${arg%%:*}" mr="${arg#*:}"
      [[ "$mo" =~ ^(spam|del)$ && "${mr#*:}" == *@* ]] || { bot_answer "$cb" "" "Неизвестная кнопка"; return 0; }
      bot_answer "$cb" "$(mail_btn_done "$mo" "${mr%%:*}" "${mr#*:}" "$(kb "$(kb_row "🏠 Панель|menu")")")" ""
      return 0 ;;
    sec)     body=$(bot_screen_section "$arg") || return 0 ;;
    status)  body=$(bot_screen_status) ;;
    ssl)     body=$(bot_screen_ssl) ;;
    queue)   body=$(bot_screen_queue) ;;
    qretry)
      out=$(st_queue_retry); sleep 8
      bot_answer "$cb" "$(bot_screen_queue)" "🔁 Повторно: ${out:-0}"; return 0 ;;
    log)     body=$(MAILLOG_LINES=25 bot_screen_cmd "📜" "Журнал писем за сутки" log do_maillog "" 24) ;;
    spam)    body=$(bot_screen_cmd "🗑️" "Спам за сутки" spam do_spam) ;;
    boxes)   local bp="${arg%%:*}" bq=""; [[ "$arg" == *:* ]] && bq="${arg#*:}"
             body=$(bot_screen_boxes "$bp" "$bq") ;;
    domains) body=$(BOT_HDR=domains bot_screen_cmd "🌐" "Почтовые домены" domains do_domain list)
             body=$(jq -c --argjson k "$(kb "$(kb_row "➕ Добавить домен|e/wait:domadd")" "$(back_row domains)")" '.attachments = ([.attachments[]? | select(.type == "image")] + $k)' <<<"$body") ;;
    migrate) body=$(bot_screen_cmd "📥" "Перенос почты" migrate migrate_status) ;;
    relay)   body=$(bot_screen_cmd "📤" "SMTP-релей" relay do_relay status) ;;
    ddns)    body=$(bot_screen_cmd "🔄" "DNS в reg.ru" ddns do_ddns status) ;;
    monitor) body=$(bot_screen_cmd "🛰️" "Внешний мониторинг" monitor do_monitor status) ;;
    logins)  body=$(scr "$(mx_msg "🔐" "Входы в ящики за сутки" "$(pre "$(recent_logins || true)")" "Внутренние адреса (веб-почта Nextcloud) — это сам сервер.")" "$(kb "$(back_row logins)")") ;;
    spamlearn)
      local sp hm need
      read -r sp hm need < <(spam_learn_status || echo "? ? 30")
      body=$(scr "$(mx_msg "🧠" "Обучение спам-фильтра" "🗑️ Примеров спама: <b>$sp</b> из $need" "✅ Примеров «не спам»: <b>$hm</b> из $need" "" \
        "Фильтр учится, когда вы переносите письма в «Спам» и обратно — в любой программе или на телефоне." \
        "Когда наберётся по $need примеров, он начнёт обучаться сам (раз в 12 часов).")" "$(kb "$(back_row spamlearn)")") ;;
    updates) body=$(bot_screen_updates) ;;
    autoupd)
      case "$arg" in
        script)     if autoupdate_has script; then autoupdate_write "$(au_keep reboot)"; else autoupdate_write "script$(au_keep containers reboot)"; fi ;;
        containers) if autoupdate_has containers; then autoupdate_write "$(au_keep script reboot)"
                    elif s3_configured; then autoupdate_write "script containers$(au_keep reboot)"
                    else bot_answer "$cb" "$(bot_screen_updates)" "Сначала настройте бэкапы в S3"; return 0; fi ;;
        reboot)     if autoupdate_has reboot; then autoupdate_write "$(au_keep script containers)"; else autoupdate_write "$(au_keep script containers) reboot"; fi ;;
      esac
      body=$(bot_screen_updates) ;;
    unban)
      if [[ -n "$arg" ]]; then
        [[ "$arg" =~ ^[0-9A-Fa-f:.]+(/[0-9]+)?$ ]] || { bot_answer "$cb" "" "Неверный IP"; return 0; }
        ( do_unban "$arg" ) >/dev/null 2>&1 || true
        bot_answer "$cb" "$(bot_screen_unban)" "🔓 $arg разблокирован"
        return 0
      fi
      body=$(bot_screen_unban) ;;
    watch|mbwatch)
      if [[ -n "$arg" ]]; then
        if [[ " $MAX_WATCH " == *" $arg "* ]]; then MAX_WATCH=$(words_del "$MAX_WATCH" "$arg")
        elif grep -qxF -- "$arg" < <(bot_mail_accounts); then MAX_WATCH=$(words_add "$MAX_WATCH" "$arg"); fi
        save_notify
      fi
      if [[ "$act" == "mbwatch" ]]; then body=$(bot_screen_mb "$arg"); else body=$(bot_screen_watch); fi ;;
    quiet)
      if [[ -n "$MAX_QUIET" ]]; then MAX_QUIET=""; else MAX_QUIET="23-8"; fi
      save_notify
      body=$(bot_screen_section notify) ;;
    mb)      body=$(bot_screen_mb "$arg") ;;
    mbx)     body=$(bot_screen_mbx "$arg") ;;
    jout)
      [[ "$arg" =~ ^[0-9]+$ && -r "$BASE_DIR/bot-out/$arg" ]] || { bot_answer "$cb" "" "Подробности уже удалены"; return 0; }
      local ji jt
      IFS=$'\t' read -r ji jt _ < <(head -n 1 "$BASE_DIR/bot-out/$arg")
      body=$(scr "$(mx_msg "$ji" "$jt — подробно" "$(pre "$(tail -n +2 "$BASE_DIR/bot-out/$arg" | head -n 60)")")" "$(kb "$(kb_row "🏠 Панель|e/menu")")") ;;
    users)   body=$(bot_screen_users "$arg") ;;
    regtoggle)
      reg_load; if [[ "$REG_ON" == "1" ]]; then REG_ON=0; else REG_ON=1; fi; reg_save
      body=$(bot_screen_users) ;;
    regmode)
      reg_load; reg_mode_set "$arg" || return 0
      body=$(bot_screen_users) ;;
    regweb)
      reg_load; if [[ "$REG_WEB" == "1" ]]; then REG_WEB=0; else REG_WEB=1; fi; reg_save
      body=$(bot_screen_users) ;;
    qpick)   body=$(bot_screen_qpick "$arg") ;;
    qset|qok)
      local qa="${arg%:*}" qg="${arg##*:}"
      [[ "$qa" == *@* ]] && q_gb_ok "$qg" || { bot_answer "$cb" "" "Неизвестная кнопка"; return 0; }
      out=$(q_apply "$qa" "$qg") || rc=$?
      rm -f "$BASE_DIR/qreq-$(mu_line_addr "$qa" | cut -f1)" 2>/dev/null
      if [[ "$act" == qset ]]; then
        bot_answer "$cb" "$(bot_screen_mb "$qa")" "$( ((rc)) && echo "❌ $out" || echo "📏 $(q_label "$qg")")"
      else
        bot_answer "$cb" "$(scr "$(mx_msg "$( ((rc)) && echo "❌" || echo "✅")" "$( ((rc)) && echo "Размер не изменён" || echo "Размер ящика увеличен")" "$(h "$out")" "$( ((rc)) || echo "Владельцу ящика пришло сообщение.")")" "$(kb "$(kb_row "📮 Открыть ящик|e/mb:$qa" "🏠 Панель|menu")")")" ""
      fi
      return 0 ;;
    qno)
      [[ "$arg" == *@* ]] || { bot_answer "$cb" "" "Неизвестная кнопка"; return 0; }
      mu_tell "$arg" "$(mx_msg "💽" "Размер ящика не изменён" "Администратор пока не увеличил размер $(h "$(nolink "$arg")")." "Освободить место: «Мой ящик» → «Место в ящике» — очистите «Корзину» и «Спам», удалите старые письма с вложениями.")"
      bot_answer "$cb" "$(scr "$(mx_msg "✖" "Отказано" "📮 $(h "$(nolink "$arg")") — владельцу пришло сообщение.")" "$(kb "$(kb_row "🏠 Панель|menu")")")" ""
      return 0 ;;
    rqpick)
      reg_load
      local -a qr=()
      mapfile -t qr < <(q_rows "e/rqset" "$REG_QUOTA")
      qr+=("$(kb_row "✍️ Своё число|e/wait:regquota")" "$(nav_row rqpick)")
      body=$(scr "$(mx_msg "📏" "Размер новых ящиков" "Сейчас: <b>$(q_label "$REG_QUOTA")</b>" "Такой размер получат ящики, созданные через бота: по заявке, приглашению или открытой регистрации. При одобрении заявки можно выбрать другой.")" "$(kb "${qr[@]}")") ;;
    rqset)
      q_gb_ok "$arg" || { bot_answer "$cb" "" "Неизвестная кнопка"; return 0; }
      reg_load; REG_QUOTA="$arg"; reg_save
      bot_answer "$cb" "$(bot_screen_users)" "📏 Новым ящикам: $(q_label "$arg")"; return 0 ;;
    rqok)
      local rl2 rn2 ra2
      rl2=$(tsv_get "$REG_REQ" 1 "$arg") || { bot_answer "$cb" "$(scr "$(mx_msg "ℹ️" "Заявка уже обработана")" "$(kb "$(kb_row "🙋 Пользователи|e/users")")")" ""; return 0; }
      ra2=$(cut -f5 <<<"$rl2"); rn2=$(cut -f6 <<<"$rl2")
      reg_load
      local -a qr=()
      mapfile -t qr < <(q_rows "e/regokq:$arg" "$REG_QUOTA")
      qr+=("$(kb_row "✖ Отклонить|e/regno:$arg" "🙋 Пользователи|e/users")")
      body=$(scr "$(mx_msg "📏" "Какого размера ящик?" "👤 $(h "$rn2") · 📮 $(h "$(nolink "$ra2")")" "" "Нажмите размер — ящик создастся сразу, пароль бот пришлёт человеку сам.")" "$(kb "${qr[@]}")") ;;
    regok|regno|regokq)
      if [[ "$act" == regokq ]]; then
        q_gb_ok "${arg##*:}" || { bot_answer "$cb" "" "Неизвестная кнопка"; return 0; }
        RC_QUOTA="${arg##*:}" reg_decide "${arg%%:*}" ok >/dev/null || true
      else
        reg_decide "$arg" "${act#reg}" >/dev/null || true
      fi
      case "$RD_ST" in
        gone) bot_answer "$cb" "$(scr "$(mx_msg "ℹ️" "Заявка уже обработана")" "$(kb "$(kb_row "🙋 Пользователи|e/users")")")" "" ;;
        no)   bot_answer "$cb" "$(scr "$(mx_msg "✖" "Заявка отклонена" "👤 $(h "$RD_NAME") · 📮 $(h "$(nolink "$RD_ADDR")")")" "$(kb "$(kb_row "🙋 Пользователи|e/users")")")" "" ;;
        has)  bot_answer "$cb" "$(scr "$(mx_msg "ℹ️" "У человека уже есть ящик" "$(h "$RD_MSG")")" "$(kb "$(kb_row "🙋 Пользователи|e/users")")")" "" ;;
        fail) bot_answer "$cb" "$(scr "$(mx_msg "❌" "Ящик не создан" "$(h "$RD_MSG")")" "$(kb "$(kb_row "🙋 Пользователи|e/users")")")" "" ;;
        new)  bot_answer "$cb" "$(scr "$(mx_msg "✅" "Ящик создан" "📮 $(h "$(nolink "$RD_ADDR")") · 👤 $(h "$RD_NAME")" "💽 Размер: $(q_label "$(q_now "$RD_ADDR" | cut -d' ' -f1)")" "Логин и пароль отправлены человеку в MAX.")" "$(kb "$(kb_row "📮 Открыть ящик|e/mb:$RD_ADDR" "📏 Размер|e/qpick:$RD_ADDR")" "$(kb_row "🙋 Пользователи|e/users")")")" "" ;;
        *)    bot_answer "$cb" "$(scr "$(mx_msg "✅" "Ящик привязан" "📮 $(h "$(nolink "$RD_ADDR")") · 👤 $(h "$RD_NAME")")" "$(kb "$(kb_row "🙋 Пользователи|e/users")")")" "" ;;
      esac
      return 0 ;;
    inv)     body=$(bot_screen_inv) ;;
    invadd)
      is_mail_domain "$arg" || return 0
      local ic; ic=$(inv_new "$arg" 10 7)
      bot_answer "$cb" "$(bot_screen_inv)" "🎟 Приглашение создано"
      bot_send_invite "$chat" "$ic"
      return 0 ;;
    invshow) bot_answer "$cb" "" ""; bot_send_invite "$chat" "$arg"; return 0 ;;
    invdel)  tsv_del "$INV_FILE" 1 "$arg"; body=$(bot_screen_inv) ;;
    mbcp)    body=$(bot_screen_mbcp "$arg") ;;
    mbcpt)   body=$(bot_screen_mbcpt "$arg") ;;
    mbmv)    body=$(bot_screen_mbmv "$arg") ;;
    dmarc)   body=$(bot_screen_dmarc) ;;
    rbl)     body=$(bot_screen_rbl) ;;
    mtasts)  body=$(bot_screen_mtasts) ;;
    nc)      body=$(bot_screen_nc) ;;
    wmst)    body=$(BOT_HDR=webmail scr "$(mx_msg "✉️" "Веб-почта: $(web_label)" "🌐 $(h "https://$(nolink "$NC_DOMAIN")")" "$(wm_ready && echo "🟢 Работает" || echo "🔴 Не запущена")" "" "Вход — адрес и пароль ящика.")" "$(kb "$(kb_row "☁️ Сменить на Nextcloud|e/ask:wmnc")" "$(nav_row nc)")") ;;
    ncu)     body=$(bot_screen_ncu "$arg") ;;
    ncon)    ( nc_occ user:enable "$arg" ) >/dev/null 2>&1 || true; body=$(bot_screen_ncu "$arg") ;;
    sendon)  ( mb_send "$arg" on ) >/dev/null 2>&1 || true; body=$(bot_screen_mb "$arg") ;;
    mblog)   body=$(MAILLOG_LINES=25 bot_screen_cmd "📜" "Журнал $arg" "mblog:$arg" do_maillog "$arg" 72) ;;
    mbspam)  body=$(bot_screen_cmd "🗑️" "Спам $arg" "mbspam:$arg" do_spam "$arg" 72) ;;
    mbapp)
      local sec
      out=$(jm "$(jq -cn --arg a "$(mb_resolve "$arg")" --arg d "MAX $(date '+%d.%m %H:%M')" '[["x:AppPassword/set", {accountId: $a, create: {p: {description: $d}}}, "0"]]')" 2>&1) || rc=$?
      sec=$(jq -r '.methodResponses[0][1].created.p.secret // empty' <<<"$out" 2>/dev/null)
      if [[ -n "$sec" ]]; then
        bot_send "$chat" "$(mx_msg "🔑" "Пароль приложения" "📮 Логин: <code>$(h "$arg")</code>" "🔐 Пароль: <code>$sec</code>" "" \
          "Вставьте его в почтовую программу вместо основного пароля. Отозвать: js-mail mailbox apppass $(h "$arg") del" \
          "Удалите это сообщение, когда настроите программу.")"
        bot_answer "$cb" "$(bot_screen_mb "$arg")" "🔑 Пароль создан"
      else
        bot_answer "$cb" "" "Не удалось: у ящика уже 5 паролей приложений?"
      fi
      return 0 ;;
    mbvac)
      if [[ "$(jm "$(jq -cn --arg a "$(mb_resolve "$arg")" '[["VacationResponse/get", {accountId: $a}, "0"]]')" 2>/dev/null | jq -r '.methodResponses[0][1].list[0].isEnabled // false')" == "true" ]]; then
        ( mb_vacation "$arg" off ) >/dev/null 2>&1 || true
        bot_answer "$cb" "$(bot_screen_mb "$arg")" "🏖️ Автоответ выключен"
        return 0
      fi
      printf '%s|%s|%s\n' vac "$arg" "$(date +%s)" >"$BASE_DIR/bot-wait-$chat"
      bot_answer "$cb" "$(scr "$(mx_msg "✍️" "Текст автоответа" "$(h "$(bot_wait_prompt vac "$arg")")")" "$(kb "$(kb_row "✖ Отмена|e/mb:$arg")")")" ""
      return 0 ;;
    wait)
      local kind="${arg%%:*}" warg=""
      [[ "$arg" == *:* ]] && warg="${arg#*:}"
      bot_wait_prompt "$kind" "$warg" >/dev/null || return 0
      printf '%s|%s|%s\n' "$kind" "$warg" "$(date +%s)" >"$BASE_DIR/bot-wait-$chat"
      bot_answer "$cb" "$(scr "$(mx_msg "✍️" "Жду ответ" "$(h "$(bot_wait_prompt "$kind" "$warg")")" "" "Отправьте обычным сообщением.")" \
        "$(kb "$(kb_row "✖ Отмена|e/menu")")")" ""
      return 0 ;;
    people)  body=$(bot_screen_people) ;;
    rm)
      if [[ " $MAX_ADMINS " == *" $arg "* ]]; then
        if [[ $(wc -w <<<"$MAX_ADMINS") -gt 1 ]]; then MAX_ADMINS=$(words_del "$MAX_ADMINS" "$arg"); fi
      else
        MAX_CHATS=$(words_del "$MAX_CHATS" "$arg")
      fi
      save_notify
      body=$(bot_screen_people) ;;
    grant)   # grant:chat|admin:ЧАТ:ПОЛЬЗОВАТЕЛЬ
      local kind="${arg%%:*}" rest="${arg#*:}" gchat guid nm
      gchat="${rest%%:*}"; guid="${rest#*:}"
      [[ "$gchat" =~ ^-?[0-9]+$ && "$guid" =~ ^[0-9]+$ ]] || return 0
      nm=$(bot_people_name "$gchat"); [[ -n "$nm" ]] || nm=$(bot_people_name "$guid")
      MAX_CHATS=$(words_add "$MAX_CHATS" "$gchat")
      bot_people_set "$gchat" chat "${nm:-чат $gchat}"
      if [[ "$kind" == "admin" && "$guid" != "0" ]]; then
        MAX_ADMINS=$(words_add "$MAX_ADMINS" "$guid"); bot_people_set "$guid" admin "${nm:-$guid}"
      fi
      save_notify
      rm -f "$BASE_DIR/bot-asked-$gchat"
      if [[ "$kind" == "admin" ]]; then
        bot_send "$gchat" "$(mx_msg "👑" "Вы администратор сервера" "Сюда будут приходить оповещения, а кнопки ниже управляют сервером.")" "$(bot_menu_kb)"
      else
        bot_send "$gchat" "$(mx_msg "🔔" "Оповещения подключены" "Сюда будут приходить сообщения почтового сервера.")"
      fi
      bot_answer "$cb" "$(scr "$(mx_msg "✅" "Доступ выдан" "$(h "${nm:-$gchat}"): $( [[ $kind == admin ]] && echo "администратор" || echo "получает оповещения")")")" ""
      return 0 ;;
    deny)
      [[ "$arg" =~ ^-?[0-9]+$ ]] || return 0
      touch "$BASE_DIR/bot-denied-$arg"
      bot_answer "$cb" "$(scr "$(mx_msg "✖" "Запрос отклонён" "Повторных запросов из этого чата не будет.")")" ""
      return 0 ;;
    health)
      bot_spawn "$chat" health
      bot_answer "$cb" "" "⏳ Проверяю — ход будет виден в сообщении ниже"
      return 0 ;;
    sslrenew)
      [[ "$arg" =~ ^([0-9]{1,6}|all)$ ]] || return 0
      bot_spawn "$chat" sslrenew "$arg"
      bot_answer "$cb" "" "⏳ Продлеваю — ход будет виден в сообщении ниже"
      return 0 ;;
    job)
      case "$arg" in testsend|testru|report|monthreport|dns|clients|ports|bcheck|snapshots|synccerts|notifytest|hookon|hookoff) ;; *) return 0 ;; esac
      bot_spawn "$chat" "$arg"
      bot_answer "$cb" "" "⏳ Выполняю — ход будет виден в сообщении ниже"
      return 0 ;;
    ask)
      if (( edit )); then bot_answer "$cb" "$(bot_screen_ask "$arg")" ""
      else bot_answer "$cb" "" ""; body=$(bot_screen_ask "$arg") && bot_send "$chat" "$(jq -r .text <<<"$body")" "$(jq -c .attachments <<<"$body")"; fi
      return 0 ;;
    do)      # do:ВРЕМЯ:ДЕЙСТВИЕ[:АРГУМЕНТ]
      ts="${arg%%:*}"; arg="${arg#*:}"
      local what="${arg%%:*}" warg=""
      [[ "$arg" == *:* ]] && warg="${arg#*:}"
      if [[ ! "$ts" =~ ^[0-9]+$ ]] || (( $(date +%s) - ts > 600 )); then
        bot_answer "$cb" "$(bot_screen_menu)" "Кнопка устарела — нажмите ещё раз"; return 0
      fi
      case "$what" in
        clean)
          bot_spawn "$chat" clean
          bot_answer "$cb" "$(scr "$(mx_msg "🧹" "Очищаю чат…")")" "" ;;
        ncapps)
          bot_spawn "$chat" ncapps "" "${BOT_MID:-}"
          bot_answer "$cb" "$(scr "$(mx_msg "⏳" "Обновляю приложения Nextcloud…" "Когда закончится, это сообщение обновится.")")" "" ;;
        unlink)
          tsv_del "$MU_FILE" 1 "$warg"
          bot_answer "$cb" "$(bot_screen_users)" "Отвязан" ;;
        mbcp)
          local pf pt pm pdest="" pmode=copy job
          IFS=/ read -r pf pt pm <<<"$warg"
          case "$pm" in f) pdest="Из $pf" ;; m) ;; v) pmode=move ;; *) return 0 ;; esac
          if job=$(mb_copy_start "$pf" "$pt" "$pmode" "$pdest" 0 "$chat" "${BOT_MID:-}"); then
            bot_answer "$cb" "$(scr "$(mx_msg "⏳" "$( [[ $pmode == move ]] && echo Переношу || echo Копирую) письма…" "📤 $(h "$(nolink "$pf")") → 📮 $(h "$(nolink "$pt")")" "Когда закончится, это сообщение обновится.")")" ""
          else
            bot_answer "$cb" "$(scr "$(mx_msg "❌" "Не запущено" "$(h "$job")")")" ""
          fi ;;
        mbren)
          out=$(ASSUME_YES=1 mb_rename "${warg%%/*}" "${warg#*/}" 2>&1) || rc=$?
          bot_answer "$cb" "$(scr "$(mx_msg "$( (( rc == 0 )) && echo "🔀" || echo "❌")" "$( (( rc == 0 )) && echo "Адрес изменён" || echo "Адрес не изменён")" "$(pre "$(bot_out 6 <<<"$out")")")" \
            "$(kb "$(kb_row "📮 Открыть ящик|e/mb:$( (( rc == 0 )) && echo "${warg#*/}" || echo "${warg%%/*}")" "📋 Ящики|e/boxes")")")" "" ;;
        mtaenf|mtatest)
          out=$(ASSUME_YES=1 mtasts_set "$( [[ "$what" == mtaenf ]] && echo enforce || echo testing)" </dev/null 2>&1) || rc=$?
          bot_answer "$cb" "$(scr "$(mx_msg "$( (( rc == 0 )) && echo "🔒" || echo "❌")" "$( (( rc == 0 )) && echo "Режим MTA-STS изменён" || echo "Режим не изменён")" \
            "$(pre "$(bot_out 10 <<<"$out")")")" "$(kb "$(kb_row "🔒 MTA-STS|e/mtasts" "🌍 DNS-записи|job:dns")")")" "" ;;
        sendoff)
          out=$(mb_send "$warg" off 2>&1) || rc=$?
          bot_answer "$cb" "$(scr "$(mx_msg "$( (( rc == 0 )) && echo "⛔" || echo "❌")" "$( (( rc == 0 )) && echo "Отправка с $warg запрещена" || echo "Не удалось запретить отправку")" \
            "$( (( rc == 0 )) && echo "Смените пароль ящика, затем разрешите отправку в его карточке." || pre "$(bot_out 5 <<<"$out")")")" \
            "$(kb "$(kb_row "🔐 Новый пароль|e/ask:mbpass:$warg" "📮 Открыть ящик|e/mb:$warg")")")" "" ;;
        ncpass)
          local np; np=$(gen_password)
          out=$(NC_PASSWORD="$np" do_nextcloud passwd "$warg" 2>&1) || rc=$?
          if (( rc == 0 )); then
            bot_answer "$cb" "$(scr "$(mx_msg "🔐" "Новый пароль Nextcloud" "👤 <code>$(h "$warg")</code>" "🔐 <code>$(h "$np")</code>" "" \
              "Удалите это сообщение, когда передадите пароль.")" "$(kb "$(kb_row "👤 Открыть|e/ncu:$warg")")")" ""
          else
            bot_answer "$cb" "$(scr "$(mx_msg "❌" "Пароль не изменён" "$(pre "$(bot_out 6 <<<"$out")")")")" ""
          fi ;;
        ncoff)
          ( nc_occ user:disable "$warg" ) >/dev/null 2>&1 || true
          bot_answer "$cb" "$(bot_screen_ncu "$warg")" "⛔ Отключён" ;;
        backup|update|rollback|selfupdate|reboot|install|wmrc|wmnc)
          bot_spawn "$chat" "$what" "" "${BOT_MID:-}"
          local wn
          case "$what" in wmrc) wn="переход на Roundcube" ;; wmnc) wn="переход на Nextcloud" ;; backup) wn="бэкап" ;; update) wn="обновление контейнеров" ;; rollback) wn="откат контейнеров" ;;
            selfupdate) wn="обновление JS Mail" ;; reboot) wn="перезагрузку сервера" ;; install) wn="применение настроек" ;; esac
          bot_answer "$cb" "$(scr "$(mx_msg "⏳" "Выполняю $wn…" "Когда закончится, это сообщение обновится.")")" "" ;;
        mbpass)
          local np; np=$(gen_password)
          out=$(MB_PASSWORD="$np" mb_passwd "$warg" 2>&1) || rc=$?
          if (( rc == 0 )); then
            bot_answer "$cb" "$(scr "$(mx_msg "🔐" "Новый пароль ящика" "📮 <code>$(h "$warg")</code>" "🔐 <code>$(h "$np")</code>" "" \
              "Старый пароль больше не работает. Удалите это сообщение, когда передадите пароль.")" "$(kb "$(kb_row "📮 Открыть ящик|e/mb:$warg")")")" ""
          else
            bot_answer "$cb" "$(scr "$(mx_msg "❌" "Пароль не изменён" "$(pre "$(bot_out 8 <<<"$out")")")")" ""
          fi ;;
        mbdel)
          out=$(ASSUME_YES=1 MB_DEL_NC=0 mb_del "$warg" 2>&1) || rc=$?
          MAX_WATCH=$(words_del "$MAX_WATCH" "$warg"); save_notify
          bot_answer "$cb" "$(scr "$(mx_msg "$( (( rc == 0 )) && echo "🗑️" || echo "❌")" "Ящик $(h "$warg") $( (( rc == 0 )) && echo удалён || echo "не удалён")" \
            "$(pre "$(strip_ansi <<<"$out" | grep -v '^[[:space:]]*$' | tail -n 6)")")" "$(kb "$(kb_row "📋 Ящики|e/boxes")")")" "" ;;
        block)
          [[ "$warg" =~ ^[0-9A-Fa-f:.]+$ ]] || return 0
          out=$(st_cli create blockedip --field address="$warg" --field expiresAt="$(date -u -d '+30 days' +%Y-%m-%dT%H:%M:%SZ)" 2>&1) || rc=$?
          (( rc )) || st_bl_reload
          bot_answer "$cb" "$(scr "$(mx_msg "$( (( rc == 0 )) && echo "🚫" || echo "❌")" "IP $warg $( (( rc == 0 )) && echo "заблокирован на 30 дней" || echo "не заблокирован")" \
            "$( (( rc == 0 )) && echo "Снять блокировку: кнопка «Блокировки IP» или js-mail unban $warg" || pre "$(bot_out 5 <<<"$out")")")")" "" ;;
        *) return 0 ;;
      esac
      return 0 ;;
    *) bot_answer "$cb" "" "Неизвестная кнопка"; return 0 ;;
  esac
  if (( edit )); then
    bot_answer "$cb" "$body" ""
  else
    bot_answer "$cb" "" ""
    bot_send "$chat" "$(jq -r .text <<<"$body")" "$(jq -c .attachments <<<"$body")"
  fi
}

