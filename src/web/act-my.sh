# ---- Действия панели — свой ящик: сводка, профиль, привязанные ящики, настройки, новости ----
# Вызывается из web_api и берёт оттуда act, args, box, own, role, uid, nm, wbox, nwho, q (переменные вызывающей функции).
# Новое действие: ветка здесь и строка в actions.sh — их сверяет tests/web-acts.sh
# shellcheck disable=SC2128  # args — строка JSON из web_api; массив с тем же именем есть в другой функции
web_act_my() {
  case "$act" in
    news) news_feed "$nwho" "$own" | jq -c '{news: .}' ;;
    newsact) web_newsact "$nwho" "$own" "$args" ;;
    my) jq -cn --argjson b "$(web_box "$box")" --argjson wp "$(wp_json "$uid")" --argjson ask "$(ask_unread "$uid")" --argjson nw "$(news_feed "$nwho" "$own" top)" '{box: ($b + {wp: $wp, ask: $ask, news: $nw.n, newsun: $nw.un})}' ;;
    myspace) web_myspace "$box" ;;
    my2fa|mywebsess|mywebout|mywebkill) web_secure "$act" "$box" "$args" ;;
    mylc)
      if [[ "$(jq -r '.op // "list"' <<<"$args")" == list ]]; then jq -cn --argjson l "$(lc_pending "$box")" '{list: $l}'
      else lc_answer "$(jq -r '.c // "" | tostring' <<<"$args")" "$(jq -r '.op | tostring' <<<"$args")" "$box" "$(jq -r '.ip // ""' <<<"$q")"; fi ;;
    myboxes) web_myboxes "$box" "$role" ;;
    mydevs) wc_get "$box" devs 120 || web_devs "$box" | wc_put "$box" devs ;;
    mylogmap) wc_get "$box" logmap 600 || web_logmap "$box" | wc_put "$box" logmap ;;
    mylinks) web_links "$box" "$args" "$(jq -r 'if (.wbox // "") != "" then "b:" + (.wbox | ascii_downcase) else (.uid // "" | tostring) end' <<<"$q")" "$role" ;;
    myshared) wc_get "$box" shared 60 || jq -cn --argjson l "$(jq -cn --argjson s "$(sh_member_of "$box")" --argjson o "$(bl_json "$box")" '$o + $s')" --argjson al "$(mb_alias_addrs "$(mb_resolve "$box")" | jq -R . | jq -sc .)" '{list: $l, al: $al}' | wc_put "$box" shared ;;
    mylogoutall)
      local aid apps
      aid=$(mb_resolve "$box")
      np=$(gen_password)
      out=$(MB_PASSWORD="$np" mb_passwd "$box" 2>&1) || { werr "Пароль не изменён: $(bot_out 2 <<<"$out" | tr '\n' ' ')"; return; }
      apps=$(jm "$(jq -cn --arg i "$aid" '[["x:AppPassword/query", {accountId: $i}, "0"]]')" 2>/dev/null | jq -c '.methodResponses[0][1].ids // []') || apps='[]'
      [[ "$apps" == "[]" ]] || jm "$(jq -cn --arg i "$aid" --argjson l "$apps" '[["x:AppPassword/set", {accountId: $i, destroy: $l}, "0"]]')" >/dev/null 2>&1 || true
      jq -cn --arg p "$np" --argjson n "$(jq 'length' <<<"$apps")" --arg b "$box" --arg w "$WEB_WBOX" '{ok: true, password: $p, apps: $n} + (if $w == $b then {wl: {b: $b}} else {} end)' ;;
    mywelcome)
      mb_welcome "$box" "$nm"; x=$?
      (( x == 0 )) || { werr "$( (( x == 2 )) && echo "Во «Входящих» уже есть письма" || echo "Не получилось — попробуйте позже")"; return; }
      jq -cn '{ok: true}' ;;
    myappdel)
      a=$(jq -r '.id // ""' <<<"$args")
      [[ "$a" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || { werr "Нет такого пароля"; return; }
      jm "$(jq -cn --arg i "$(mb_resolve "$box")" --arg p "$a" '[["x:AppPassword/set", {accountId: $i, destroy: [$p]}, "0"]]')" >/dev/null 2>&1 \
        || { werr "Пароль не удалён"; return; }
      jq -cn '{ok: true}' ;;
    mynotme)
      local ip
      ip=$(jq -r '.ip // ""' <<<"$args"); [[ "$ip" =~ ^[0-9A-Fa-f:.]{2,45}$ ]] || ip=""
      np=$(gen_password)
      out=$(MB_PASSWORD="$np" mb_passwd "$box" 2>&1) || { werr "Пароль не изменён: $(bot_out 2 <<<"$out" | tr '\n' ' ')"; return; }
      max_send "$(mx_msg "⚠️" "Пользователь сообщил о чужом входе" "👤 $(h "${nm:-$uid}") · 📮 $(h "$(nolink "$box")")" "${ip:+🌐 IP: <code>$ip</code>}" "" \
        "Пароль ящика уже сменён из мини-приложения. Старые пароли приложений продолжают работать — при сомнении удалите их." \
        "Проверить: <code>js-mail maillog $box</code>")" \
        "$( [[ -n "$ip" ]] && kb "$(kb_row "🚫 Заблокировать IP|ask:block:$ip" "📮 Ящик|e/mb:$box")" || kb "$(kb_row "📮 Ящик|e/mb:$box")")" >/dev/null 2>&1 || true
      jq -cn --arg p "$np" '{ok: true, password: $p}' ;;
    myask)
      local af="$BASE_DIR/ask-$uid" now
      a=$(jq -r '.text // ""' <<<"$args"); a="${a:0:1500}"
      [[ -n "${a//[[:space:]]/}" ]] || { werr "Напишите, что случилось"; return; }
      now=$(date +%s)
      if [[ -r "$af" ]] && (( $(awk -v t=$(( now - 3600 )) '$1 > t' "$af" | wc -l) >= 5 )); then werr "Слишком много сообщений за час — дождитесь ответа"; return; fi
      { [[ -r "$af" ]] && awk -v t=$(( now - 3600 )) '$1 > t' "$af"; echo "$now"; } >"$af.tmp" && mv -f "$af.tmp" "$af"
      max_send "$(mx_msg "💬" "Вопрос от пользователя" "👤 $(h "${nm:-без имени}") · 📮 $(h "$(nolink "$box")")" "${wbox:+🌐 С сайта, без MAX — ответ придёт ему на сайт и письмом в ящик}" "" "$(h "$a")")" \
        "$(kb "$(kb_row "✍️ Ответить|wait:ureply:$uid" "📮 Ящик|e/mb:$box")")" >/dev/null 2>&1 || { werr "Не удалось отправить — попробуйте позже"; return; }
      ask_log "$uid" u "$a" "$box" "${nm:-}" || true
      jq -cn '{ok: true}' ;;
    myonb)
      grep -qxF -- "$uid" "$BASE_DIR/onboarded" 2>/dev/null || echo "$uid" >>"$BASE_DIR/onboarded"
      jq -cn '{ok: true}' ;;
    mychat)
      local cf="$ASK_DIR/$uid"
      if [[ -r "$cf" ]]; then
        date +%s >"$cf.seen"
        jq -cs '{msgs: .}' "$cf" 2>/dev/null || jq -cn '{msgs: []}'
      else jq -cn '{msgs: []}'; fi ;;
    myquotareq)
      x=$(jq -r '.gb // "" | tostring' <<<"$args")
      q_gb_ok "$x" || { werr "Выберите размер"; return; }
      local qw qc
      read -r qc _ < <(q_now "$box")
      (( qc > 0 )) || { werr "У ящика нет ограничения по размеру"; return; }
      (( x == 0 || x > qc )) || { werr "Выберите размер больше нынешнего ($qc ГБ)"; return; }
      qw=$(q_req_wait "$uid")
      (( qw == 0 )) || { werr "Запрос уже отправлен — повторить можно через $(( (qw + 3599) / 3600 )) ч"; return; }
      q_req_send "$uid" "$box" "$x" "$nm" >/dev/null 2>&1 || { werr "Не удалось отправить — попробуйте позже"; return; }
      touch "$BASE_DIR/qreq-$uid"
      jq -cn '{ok: true}' ;;
    mywprefs)
      local wq wf wp w
      wq=$(jq -r '.quiet // ""' <<<"$args")
      if [[ -n "$wq" ]]; then
        [[ "$wq" =~ ^([0-9]{1,2})-([0-9]{1,2})$ ]] && (( 10#${BASH_REMATCH[1]} < 24 && 10#${BASH_REMATCH[2]} < 24 )) || { werr "Тихие часы — например 23-8"; return; }
      fi
      wp=$(jq -r 'if .prev == false then "0" else "1" end' <<<"$args")
      wf=""
      for w in $(jq -r '.from // ""' <<<"$args" | tr ',;\n' '   ' | tr 'A-Z' 'a-z'); do
        [[ "$w" =~ ^@?[a-z0-9._%+-]*@?[a-z0-9.-]+\.[a-z]{2,}$ ]] || { werr "Не похоже на адрес или домен: $w"; return; }
        wf+="${wf:+, }$w"
      done
      (( $(wc -w <<<"${wf//,/ }") <= 30 )) || { werr "Не больше 30 адресов"; return; }
      local wsd="" wpp=""
      IFS=$'\x1f' read -r _ _ _ _ wsd wpp _ < <(tsv_get "$WP_FILE" 1 "$uid" 2>/dev/null | tr '\t' '\037'; echo) || true
      wsd=$(jq -r --arg o "$wsd" 'if has("sd") then (if .sd then "1" else "0" end) else $o end' <<<"$args")
      # Только письма от людей: без рассылок и автоматических писем (List-Unsubscribe, List-Id, Precedence)
      wpp=$(jq -r --arg o "$wpp" 'if has("ppl") then (if .ppl then "1" else "0" end) else $o end' <<<"$args")
      tsv_set "$WP_FILE" "$uid"$'\t'"$wq"$'\t'"$wp"$'\t'"$wf"$'\t'"$wsd"$'\t'"$wpp"
      jq -cn '{ok: true}' ;;
    myqr)
      local t u=""
      command -v qrencode >/dev/null 2>&1 || { werr "Нет программы qrencode — попросите администратора обновить сервер"; return; }
      case "$(jq -r '.kind // ""' <<<"$args")" in
        profile)
          u=$(profile_link "$box" "$nm") || { werr "Не удалось создать профиль: у ящика уже 5 паролей приложений?"; return; }
          t="$u" ;;
        android)
          t=$(printf 'Почта %s\nСервер: %s\nЛогин: %s\nIMAP: 993, SSL/TLS\nSMTP: 465, SSL/TLS' "$box" "$MAIL_HOSTNAME" "$box") ;;
        site)
          # «Подключение» на телефоне: обычная ссылка на панель, без паролей и ключей — войти всё равно нужно
          u="$(web_url)?go=setup"; t="$u" ;;
        vcard)
          local fn="${nm:-${box%@*}}"; fn="${fn//\\/}"; fn="${fn//;/\\;}"; fn="${fn//,/\\,}"
          t=$(printf 'BEGIN:VCARD\nVERSION:3.0\nFN:%s\nEMAIL;TYPE=INTERNET:%s\nEND:VCARD' "$fn" "$box") ;;
        *) werr "Неизвестный QR-код"; return ;;
      esac
      jq -cn --arg s "$(qr_svg "$t")" --arg u "$u" '{svg: $s, url: $u}' ;;
    my_more) web_box_more "$box" own ;;
    myconn) web_myconn "$box" "$args" ;;
    myapp)
      a=$(jq -r '.desc // "" | gsub("[\\r\\n\\t]"; " ")' <<<"$args"); a="${a:0:60}"
      np=$(mb_app_create "$box" "${a:-Панель $(date '+%d.%m %H:%M')}") || { werr "Не удалось: у ящика уже 5 паролей приложений?"; return; }
      jq -cn --arg p "$np" '{ok: true, password: $p}' ;;
    myvac)
      if [[ "$(jq -r '.on // false' <<<"$args")" == "true" ]]; then
        a=$(jq -r '.text // ""' <<<"$args"); a="${a:0:2000}"
        [[ -n "${a//[[:space:]]/}" ]] || { werr "Напишите текст автоответа"; return; }
        out=$(mb_vacation "$box" on "$a" 2>&1) || rc=$?
      else
        out=$(mb_vacation "$box" off 2>&1) || rc=$?
      fi
      (( rc == 0 )) && jq -cn '{ok: true}' || werr "$(bot_out 3 <<<"$out" | tr '\n' ' ')" ;;
    myfwd)
      a=$(jq -r '.to // ""' <<<"$args"); a="${a:0:500}"
      if [[ "${a,,}" == "off" ]]; then out=$(mb_forward "$box" off 2>&1) || rc=$?
      else out=$(mb_forward "$box" "$a" copy 2>&1) || rc=$?; fi
      (( rc == 0 )) && jq -cn '{ok: true}' || werr "$(bot_out 3 <<<"$out" | tr '\n' ' ')" ;;
    mysig)
      a=$(jq -r '.text // ""' <<<"$args"); a="${a:0:2000}"
      out=$(sig_save "$box" "$a" "$(jq -r '.logo // "keep"' <<<"$args")") || { werr "$out"; return; }
      jq -cn '{ok: true}' ;;
    mysigtpl) jq -cn --argjson t "$(sig_tpl_for "$box" "$nm")" '{tpl: $t}' ;;
    mypush)
      if [[ "$(jq -r '.op // ""' <<<"$args")" == vapid ]]; then
        a=$(vapid_pub) && [[ -n "$a" ]] || { werr "Не удалось подготовить уведомления"; return; }
        jq -cn --arg k "$a" '{key: $k}'
      else push_sub "$args" box "$uid" "$own" "$( [[ -n "$wbox" ]] && echo "$wiat" || echo 0)"; fi ;;
    mywatch)
      a=$(mu_line "$uid" | cut -f5)
      mu_field_set "$uid" 5 "$([[ "$a" == "1" ]] && echo 0 || echo 1)"
      jq -cn '{ok: true}' ;;
    myprof|myprofset|myname|myrec|myphoto|mystats) web_profile "$act" "$box" "$uid" "$nm" "$args" ;;
    profile)
      a=$(profile_link "$box" "$nm") || { werr "Не удалось создать профиль: у ящика уже 5 паролей приложений?"; return; }
      jq -cn --arg u "$a" '{url: $u}' ;;
  esac
}
