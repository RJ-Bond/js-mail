# Незнакомый человек написал боту или нажал «Начать»: просим доступ у администратора
bot_request_access() {
  local chat="$1" uid="$2" nm="$3"
  [[ -f "$BASE_DIR/bot-denied-$chat" ]] && return 0
  if [[ -f "$BASE_DIR/bot-asked-$chat" ]] && (( $(date +%s) - $(stat -c %Y "$BASE_DIR/bot-asked-$chat") < 86400 )); then return 0; fi
  touch "$BASE_DIR/bot-asked-$chat"
  bot_people_set "$chat" pending "${nm:-без имени}"
  bot_send "$chat" "$(mx_msg "🔒" "Служебный бот" "Это бот сервера $(h "$MAIL_HOSTNAME"). Запрос на доступ отправлен администратору.")"
  max_send_to "$MAX_CHAT_ID" "$(mx_msg "🙋" "Запрос доступа к боту" "👤 $(h "${nm:-без имени}") · <code>$uid</code>" "" "Что разрешить?")" \
    "$(kb "$(kb_row "🔔 Оповещения|grant:chat:$chat:$uid" "👑 Админ|grant:admin:$chat:$uid")" "$(kb_row "✖ Отклонить|deny:$chat")")" >/dev/null 2>&1 || true
}

bot_handle() {
  local up="$1" type uid chat ctype text cb payload nm code
  type=$(jq -r '.update_type // empty' <<<"$up")
  case "$type" in
    message_callback)
      uid=$(jq -r '.callback.user.user_id // empty' <<<"$up")
      cb=$(jq -r '.callback.callback_id // empty' <<<"$up")
      payload=$(jq -r '.callback.payload // empty' <<<"$up")
      chat=$(jq -r '.message.recipient.chat_id // empty' <<<"$up")
      ctype=$(jq -r '.message.recipient.chat_type // empty' <<<"$up")
      [[ -n "$cb" ]] || return 0
      [[ "$ctype" != "dialog" ]] || mu_fix_chat "$uid" "$chat"
      # Подтверждение входа на сайт — любой пользователь, своей кнопкой
      BOT_LANG=$(bot_lang_of "$uid")
      if [[ "$payload" =~ ^wl(ok|no):([0-9a-f]{16})$ ]]; then
        bot_wl_answer "$cb" "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "$uid" "$(bot_name_of "$(jq -c '.callback.user // {}' <<<"$up")")"
        return 0
      fi
      if [[ "$payload" == u/* ]]; then
        BOT_MID=$(jq -r '.message.body.mid // empty' <<<"$up")
        bot_user_action "$payload" "$chat" "$cb" "$uid" "$(bot_name_of "$(jq -c '.callback.user // {}' <<<"$up")")"
        return 0
      fi
      BOT_LANG=ru
      if ! bot_is_admin "$uid" "$chat" "$ctype"; then
        # Кнопку «Присылать сюда» в группе нажимает администратор — остальные отказы
        bot_answer "$cb" "" "⛔ Только для администратора"
        return 0
      fi
      printf '%s кнопка %s от %s\n' "$(date -Is)" "$payload" "$uid"
      BOT_MID=$(jq -r '.message.body.mid // empty' <<<"$up")
      bot_action "$payload" "$chat" "$cb" ;;
    message_created)
      [[ "$(jq -r '.message.sender.is_bot // false' <<<"$up")" == "true" ]] && return 0
      uid=$(jq -r '.message.sender.user_id // empty' <<<"$up")
      chat=$(jq -r '.message.recipient.chat_id // empty' <<<"$up")
      ctype=$(jq -r '.message.recipient.chat_type // empty' <<<"$up")
      text=$(jq -r '.message.body.text // ""' <<<"$up")
      nm=$(bot_name_of "$(jq -c '.message.sender // {}' <<<"$up")")
      BOT_UMID=$(jq -r '.message.body.mid // empty' <<<"$up")
      [[ "$ctype" != "dialog" ]] || mu_fix_chat "$uid" "$chat"
      # Код из «js-mail bot claim» делает автора администратором
      if [[ "$text" =~ ^[[:space:]]*([0-9]{6})[[:space:]]*$ && -r "$BASE_DIR/bot-claim" ]]; then
        read -r code _ <"$BASE_DIR/bot-claim"
        if [[ "${BASH_REMATCH[1]}" == "$code" ]] && (( $(date +%s) - $(stat -c %Y "$BASE_DIR/bot-claim") < 900 )); then
          rm -f "$BASE_DIR/bot-claim"
          MAX_ADMINS=$(words_add "$MAX_ADMINS" "$uid"); MAX_CHATS=$(words_add "$MAX_CHATS" "$chat")
          [[ "$chat" == "$MAX_CHAT_ID" ]] && MAX_CHATS=$(words_del "$MAX_CHATS" "$chat")
          save_notify; bot_people_set "$uid" admin "${nm:-$uid}"
          bot_send "$chat" "$(mx_msg "👑" "Вы администратор сервера" "Кнопки ниже управляют сервером.")" "$(bot_menu_kb)"
          return 0
        fi
      fi
      if bot_is_admin "$uid" "$chat" "$ctype"; then
        [[ -n "$(bot_people_name "$uid")" ]] || bot_people_set "$uid" admin "${nm:-$uid}"
        if bot_user_wait "$chat" "$uid" "$nm" "$text"; then return 0; fi
        if bot_wait_handle "$chat" "$text"; then return 0; fi
        # В группах отвечаем только на «меню», в личном чате — на любое сообщение
        if [[ "$ctype" == "dialog" || "${text,,}" =~ ^/?(меню|menu|start)$ ]]; then
          bot_send_panel "$chat"
        fi
      elif [[ "$ctype" == "dialog" ]]; then
        bot_lang_auto "$uid" "$chat" "$(jq -r '.user_locale // empty' <<<"$up")"
        # /en, /ru — язык бота
        if [[ "${text,,}" =~ ^[[:space:]]*/?(en|english|eng|ru|русский|рус|lang|язык)[[:space:]]*$ ]]; then
          local lg="${BASH_REMATCH[1]}"
          case "$lg" in en|english|eng) lg=en ;; ru|русский|рус) lg=ru ;; *) [[ "$(bot_lang_of "$uid")" == en ]] && lg=ru || lg=en ;; esac
          bot_lang_set "$uid" "$chat" "$lg"
        fi
        if bot_user_wait "$chat" "$uid" "$nm" "$text"; then return 0; fi
        # Код приглашения, присланный текстом
        if [[ "$text" =~ ^[[:space:]]*(j[0-9a-f]{10})[[:space:]]*$ ]] && inv_valid "${BASH_REMATCH[1]}" >/dev/null; then
          echo "${BASH_REMATCH[1]}" >"$BASE_DIR/bot-inv-$chat"
        fi
        BU_NAME="$nm" bot_user_panel "$chat" "$uid"
      fi ;;
    bot_started)
      uid=$(jq -r '.user.user_id // empty' <<<"$up"); chat=$(jq -r '.chat_id // empty' <<<"$up")
      nm=$(bot_name_of "$(jq -c '.user // {}' <<<"$up")")
      payload=$(jq -r '.payload // empty' <<<"$up")
      if [[ "$payload" =~ ^wl([0-9a-f]{16})$ && -n "$chat" ]]; then bot_wl_ask "$chat" "${BASH_REMATCH[1]}"; return 0; fi
      if bot_is_admin "$uid" "$chat" dialog; then
        bot_send_panel "$chat"
      elif [[ -n "$chat" ]]; then
        bot_lang_auto "$uid" "$chat" "$(jq -r '.user_locale // .user.locale // empty' <<<"$up")"
        # Пришёл по ссылке-приглашению max.ru/<бот>?start=<код>
        if [[ "$payload" =~ ^j[0-9a-f]{10}$ ]] && inv_valid "$payload" >/dev/null; then echo "$payload" >"$BASE_DIR/bot-inv-$chat"; fi
        BU_NAME="$nm" bot_user_panel "$chat" "$uid"
      fi ;;
    bot_added)
      uid=$(jq -r '.user.user_id // empty' <<<"$up"); chat=$(jq -r '.chat_id // empty' <<<"$up")
      [[ -n "$chat" ]] || return 0
      bot_people_set "$chat" pending "$(jq -r '.chat.title // "группа"' <<<"$up")"
      if [[ " $MAX_ADMINS " == *" $uid "* ]]; then
        bot_send "$chat" "$(mx_msg "👋" "Бот сервера $(h "$MAIL_HOSTNAME")" "Присылать сюда оповещения? Нажать может только администратор.")" \
          "$(kb "$(kb_row "🔔 Присылать сюда|grant:chat:$chat:0")")"
      fi ;;
    bot_removed|bot_stopped)
      chat=$(jq -r '.chat_id // empty' <<<"$up")
      [[ -n "$chat" && " $MAX_CHATS " == *" $chat "* ]] || return 0
      MAX_CHATS=$(words_del "$MAX_CHATS" "$chat"); save_notify ;;
  esac
}

