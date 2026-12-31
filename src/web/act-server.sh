# ---- Действия панели — админка: сервер, домены, защита, отчёты ----
# Вызывается из web_api и берёт оттуда act, args, box, own, role, uid, nm, wbox, nwho, q (переменные вызывающей функции).
# Новое действие: ветка здесь и строка в actions.sh — их сверяет tests/web-acts.sh
# shellcheck disable=SC2128  # args — строка JSON из web_api; массив с тем же именем есть в другой функции
web_act_server() {
  case "$act" in
    dash) web_dash ;;
    adm_news) web_news "$args" "$(if [[ -n "$wbox" ]]; then echo "b:$wbox"; else echo "$uid"; fi)" ;;
    adm_queue) web_queue "$args" ;;
    adm_big) web_adm_big "$args" ;;
    adm_trace) web_trace "$args" ;;
    adm_sendlog) web_sendlog "$args" ;;
    adm_ips) web_ips "$args" ;;
    adm_net) web_net "$args" ;;
    adm_restore) web_restore "$args" ;;
    adm_sec) web_sec "$args" ;;
    adm_logins) web_logins "$args" ;;
    adm_mua) web_mua "$args" ;;
    adm_whatsnew) web_whatsnew ;;
    adm_stats) web_stats "$args" ;;
    adm_slow) web_slow ;;
    adm_audit) web_audit "$args" ;;
    adm_notif) web_notif "$args" "$uid" "$( [[ -n "$wbox" ]] && echo "$wiat" || echo 0)" ;;
    adm_jobst) jq -cn --argjson j "$(web_jobst)" '{job: $j}' ;;
    adm_restart)
      # Только свои контейнеры JS Mail: чужие контейнеры на сервере панель не трогает
      a=$(jq -r '.cont // "" | tostring' <<<"$args")
      jsm_own_cont "$a" && [[ "$a" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]*$ ]] || { werr "Этот контейнер не относится к JS Mail — перезапустите его сами"; return; }
      rc=0; jsm_restart_cont "$a" || rc=$?
      case "$rc" in
        0) jq -cn --arg n "$a" '{ok: true, message: "Контейнер \($n) запущен"}' ;;
        3) werr "Контейнера $a нет на сервере" ;;
        *) werr "Контейнер $a не запустился — посмотрите журнал: docker logs $a" ;;
      esac ;;
    adm_job)
      a=$(jq -r '.job // ""' <<<"$args")
      if job_busy; then werr "Уже выполняется другая операция — дождитесь её окончания"; return; fi
      case "$a" in
        wmrc|wmnc)
          web_typed_ok "$a" "" "$(jq -r '.typed // ""' <<<"$args")" || { werr "Для подтверждения впишите: $(web_typed_word "$a" "")"; return; }
          if [[ "$a" == wmrc ]] && wm_rc && [[ -f "$RC_DIR/compose.yaml" ]]; then werr "Веб-почта уже Roundcube"; return; fi
          if [[ "$a" == wmnc ]] && ! wm_rc && [[ -f "$AIO_DIR/compose.yaml" ]]; then werr "Веб-почта уже Nextcloud"; return; fi
          container_running npm && npm_authenticate || { werr "$(npm_auth_hint)"; return; }
          jq -cn --arg a "$a" --arg t "$(date +%s)" '{act: $a, t0: ($t | tonumber), state: "queued"}' >"$BASE_DIR/job-state" 2>/dev/null || true
          : >"$BASE_DIR/job-step" 2>/dev/null || true
          bot_spawn "$MAX_CHAT_ID" "$a"
          jq -cn --arg a "$a" '{message: (if $a == "wmrc" then "Перехожу на Roundcube — итог придёт и в MAX" else "Перехожу на Nextcloud — итог придёт и в MAX" end), track: true}' ;;
        selfrollback)
          [[ -s "$SELF_PATH.bak" ]] || { werr "Прежней версии нет"; return; }
          jq -cn --arg t "$(date +%s)" '{act: "selfrollback", t0: ($t | tonumber), state: "queued"}' >"$BASE_DIR/job-state" 2>/dev/null || true
          : >"$BASE_DIR/job-step" 2>/dev/null || true
          bot_spawn "$MAX_CHAT_ID" selfrollback
          jq -cn '{message: "Возвращаю прежнюю версию JS Mail", track: true}' ;;
        update|selfupdate)
          jq -cn --arg a "$a" --arg t "$(date +%s)" '{act: $a, t0: ($t | tonumber), state: "queued"}' >"$BASE_DIR/job-state" 2>/dev/null || true
          : >"$BASE_DIR/job-step" 2>/dev/null || true
          bot_spawn "$MAX_CHAT_ID" "$a"
          jq -cn --arg a "$a" '{message: (if $a == "update" then "Обновление запущено" else "Обновляю JS Mail" end), track: true}' ;;
        osupd)
          jq -cn --arg t "$(date +%s)" '{act: "osupd", t0: ($t | tonumber), state: "queued"}' >"$BASE_DIR/job-state" 2>/dev/null || true
          : >"$BASE_DIR/job-step" 2>/dev/null || true
          bot_spawn "$MAX_CHAT_ID" osupd
          jq -cn '{message: "Обновляю Debian — почта не останавливается", track: true}' ;;
        reboot)
          web_typed_ok reboot "" "$(jq -r '.typed // ""' <<<"$args")" || { werr "Для подтверждения впишите: ПЕРЕЗАГРУЗКА"; return; }
          bot_spawn "$MAX_CHAT_ID" reboot
          jq -cn '{message: "Сервер перезагружается — вернётся через 1–3 минуты"}' ;;
        health)   bot_spawn "$MAX_CHAT_ID" health; jq -cn '{message: "Проверка запущена — итог придёт в MAX через минуту"}' ;;
        testsend) bot_spawn "$MAX_CHAT_ID" testsend; jq -cn '{message: "Проверяю доставку в Яндекс, Mail.ru и Gmail — итог придёт в MAX"}' ;;
        sendto)
          local bd
          x=$(jq -r '.to // "" | ascii_downcase' <<<"$args"); bd=$(jq -r '.dom // "" | ascii_downcase' <<<"$args")
          valid_email "$x" || { werr "Это не похоже на адрес"; return; }
          [[ -z "$bd" || "$bd" == all ]] || is_mail_domain "$bd" || { werr "Нет такого домена"; return; }
          [[ "$bd" == all ]] && bd=""
          bot_spawn "$MAX_CHAT_ID" sendto "$x${bd:+ $bd}"
          jq -cn --arg t "$x" --arg d "$bd" --arg n "$(mail_domains | wc -l)" '{message: ("Отправляю на \($t) " + (if $d != "" then "с \($d)" elif ($n | tonumber) > 1 then "с каждого домена" else "" end) + " — итог придёт в MAX")}' ;;
        testru)   bot_spawn "$MAX_CHAT_ID" testru; jq -cn '{message: "Проверяю Яндекс, Mail.ru и Gmail — итог придёт в MAX"}' ;;
        synccerts) bot_spawn "$MAX_CHAT_ID" synccerts; jq -cn '{message: "Передаю сертификаты в почту — итог придёт в MAX"}' ;;
        backup)   s3_configured || { werr "Бэкапы не настроены"; return; }
                  bot_spawn "$MAX_CHAT_ID" backup; jq -cn '{message: "Бэкап запущен — итог придёт в MAX"}' ;;
        *) werr "Неизвестное действие" ;;
      esac ;;
    adm_health) web_health ;;
    adm_events) web_events ;;
    adm_report)
      a=$(jq -r '.m // ""' <<<"$args"); [[ -z "$a" || "$a" =~ ^[0-9]{4}-[0-9]{2}$ ]] || { werr "Неверный месяц"; return; }
      [[ -n "$a" ]] || a=$(date -d "$(date +%Y-%m-15) -1 month" +%Y-%m)
      jq -cn --arg t "$(REPORT_TEXT=1 report_month "$a" 2>/dev/null)" --arg m "$a" --arg c "$(date +%Y-%m)" '{text: $t, m: $m, cur: $c}' ;;
    adm_webhost) web_adm_host "$args" ;;
    adm_bot) web_bot "$args" ;;
    adm_brand) web_brand "$args" "$(if [[ -n "$wbox" ]]; then echo "b:${wbox,,}"; else echo "$uid"; fi)" ;;
    adm_monitor) web_monitor "$args" ;;
    adm_status) web_status "$args" ;;
    adm_dkim) web_dkim "$args" ;;
    adm_av) web_av "$args" ;;
    adm_bimi) web_bimi "$args" ;;
    adm_domdns) web_domdns "$args" ;;
    adm_botwait) web_botwait "$args" ;;
  esac
}
