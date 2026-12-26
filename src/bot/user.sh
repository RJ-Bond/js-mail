# ---- Бот для пользователей (кнопки u/…): свой ящик, заявки, инструкции ----------

bot_user_welcome() { # UID ЧАТ (имя — в BU_NAME)
  local uid="$1" chat="$2" inv="" l dom first="${BU_NAME:-}" title="Почта" doms=""
  local -a L=() rows=()
  reg_load
  local idoms=""
  if inv=$(bot_inv_code "$chat"); then idoms=$(inv_doms "$inv") || inv=""; else inv=""; fi
  # Пришёл по ссылке до обновления: приглашение записано только за чатом
  [[ -z "$inv" || ! "$uid" =~ ^[0-9]+$ || "$(cat "$BASE_DIR/bot-inv-u$uid" 2>/dev/null)" == "$inv" ]] || cp -p "$BASE_DIR/bot-inv-$chat" "$BASE_DIR/bot-inv-u$uid"
  first="${first%% *}"
  [[ -n "$first" ]] && title="Здравствуйте, ${first:0:30}!"
  for dom in ${idoms:-${REG_DOMAINS:-$MAIL_DOMAIN}}; do doms+="${doms:+, }<a href=\"https://$(h "$dom")\">@$(h "$dom")</a>"; done
  L=("Это почта <b>$doms</b>." "Здесь можно получить ящик, настроить почту на телефоне и компьютере, сменить пароль.")
  if l=$(req_of_uid "$uid"); then
    L+=("" "⏳ Ваша заявка на <b>$(h "$(cut -f5 <<<"$l")")</b> ждёт решения администратора.")
  elif [[ -n "$inv" ]]; then
    L+=("" "🎟 У вас приглашение: ящик <b>$(h "$(nolink "$(inv_doms_txt "$idoms")")")</b> создаётся сразу, без ожидания.")
    rows+=("$(kb_row "📮 Создать ящик|u/reg")")
  elif [[ "$REG_ON" == "1" ]]; then
    rows+=("$(kb_row "📮 Получить ящик|u/reg")")
  else
    L+=("" "Новые ящики выдаются по приглашению — попросите ссылку у администратора.")
  fi
  local wb
  if wb=$(web_button "$uid"); then rows+=("$(kb_row "✨ ${wb#* }")"); fi
  rows+=("$(kb_row "🔗 У меня уже есть ящик|u/link")" "$(kb_row "📲 Как настроить почту|u/help" "🛠 Я администратор|u/admreq")" "$(bot_lang_row "$uid")")
  scr "$(mx_msg "👋" "$title" "${L[@]}")" "$(kb "${rows[@]}")"
}

# tbar ЗАНЯТО ВСЕГО [ШИРИНА] [p] — шкала из эмодзи для MAX: «🟩🟩🟩⬜⬜⬜⬜⬜»; цвет по заполнению
# (🟩 до 70%, 🟨 до 90%, 🟥 дальше), с «p» — синяя шкала хода операции. Не шире 10 клеток.
tbar() {
  local w="${3:-10}" f=0 i out="" on="🟩"
  (( w > 10 )) && w=10
  (( ${2:-0} > 0 )) && f=$(( $1 * w / $2 ))
  (( $1 > 0 && f == 0 )) && f=1
  (( f > w )) && f=$w
  if [[ "${4:-}" == p ]]; then on="🟦"
  elif (( ${2:-0} > 0 )); then
    if (( $1 * 100 / $2 >= 90 )); then on="🟥"; elif (( $1 * 100 / $2 >= 70 )); then on="🟨"; fi
  fi
  for (( i = 0; i < w; i++ )); do if (( i < f )); then out+="$on"; else out+="⬜"; fi; done
  printf '%s' "$out"
}
# tbar_txt — то же для консоли: «▓▓▓░░░░░░░»
tbar_txt() {
  local w="${3:-10}" f=0 i out=""
  (( ${2:-0} > 0 )) && f=$(( $1 * w / $2 ))
  (( $1 > 0 && f == 0 )) && f=1
  (( f > w )) && f=$w
  for (( i = 0; i < w; i++ )); do if (( i < f )); then out+="▓"; else out+="░"; fi; done
  printf '%s' "$out"
}

# box_stats ID — непрочитанные и всего во «Входящих», когда и от кого последнее письмо:
# «UNREAD<TAB>TOTAL<TAB>UNIX<TAB>ОТ» (пусто, если почта недоступна)
box_stats() {
  local id="$1" r inbox
  r=$(jm "[[\"Mailbox/get\",{\"accountId\":\"$id\",\"properties\":[\"role\",\"unreadEmails\",\"totalEmails\"]},\"0\"]]" 2>/dev/null) || return 0
  inbox=$(jq -r '[.methodResponses[0][1].list[] | select(.role == "inbox")][0] // empty | [.id, .unreadEmails, .totalEmails] | @tsv' <<<"$r" 2>/dev/null)
  [[ -n "$inbox" ]] || return 0
  local mid un tot last="" ts=0 from=""
  IFS=$'\t' read -r mid un tot <<<"$inbox"
  last=$(jm "$(jq -cn --arg i "$id" --arg m "$mid" '[["Email/query", {accountId: $i, filter: {inMailbox: $m}, sort: [{property: "receivedAt", isAscending: false}], limit: 1}, "q"],
      ["Email/get", {accountId: $i, "#ids": {resultOf: "q", name: "Email/query", path: "/ids"}, properties: ["receivedAt", "from"]}, "g"]]')" 2>/dev/null \
    | jq -r '.methodResponses[1][1].list[0] // empty | [.receivedAt, ((.from // [])[0] | (.name // "") as $n | if $n != "" then $n else (.email // "") end)] | @tsv' 2>/dev/null) || last=""
  if [[ -n "$last" ]]; then
    ts=$(date -d "${last%%$'\t'*}" +%s 2>/dev/null || echo 0); from="${last#*$'\t'}"
  fi
  printf '%s\t%s\t%s\t%s\n' "${un:-0}" "${tot:-0}" "$ts" "$from"
}

bot_user_box() { # UID АДРЕС
  local BOT_HDR="my"
  local uid="$1" a="$2" id acc used q info fw vac w wb
  local -a L=() rows=()
  id=$(mb_resolve "$a")
  acc=$(st_acc_get "$id" || echo '{}')
  used=$(jq -r '.usedDiskQuota // 0' <<<"$acc"); q=$(jq -r '.quotas.maxDiskQuota // 0' <<<"$acc")
  info=$(jm "$(jq -cn --arg i "$id" '[["x:MailRule/get", {accountId: $i}, "0"], ["VacationResponse/get", {accountId: $i}, "1"]]')" 2>/dev/null || true)
  fw=$(jq -r --arg n "$FWD_RULE" '[.methodResponses[0][1].list[]? | select(.name == $n) | .actions.redirect.addresses | keys[]] | join(", ")' <<<"$info" 2>/dev/null)
  vac=$(jq -r '.methodResponses[1][1].list[0].isEnabled // false' <<<"$info" 2>/dev/null)
  w=$(mu_line "$uid" | cut -f5)
  local un tot lts lfrom
  IFS=$'\t' read -r un tot lts lfrom < <(box_stats "$id"; echo) || true
  L=("📮 <b>$(h "$(nolink "$a")")</b>")
  if (( q > 0 )); then L+=("💽 $(tbar "$used" "$q") $(( used * 100 / q ))% · $(human_bytes "$used") из $(human_bytes "$q")"); else L+=("💽 Занято $(human_bytes "$used")"); fi
  if [[ -n "$un" ]]; then
    if (( un > 0 )); then L+=("📥 <b>Непрочитанных: $un</b> · всего во «Входящих»: $tot"); else L+=("📥 Всё прочитано · во «Входящих»: $tot"); fi
    (( ${lts:-0} > 0 )) && L+=("🕓 Последнее письмо: $(ago "$lts")${lfrom:+ — от $(h "$(nolink "${lfrom:0:40}")")}")
  fi
  L+=("" "↪️ Пересылка: $(h "$(nolink "${fw:-выключена}")")" "🏖️ Автоответ: $( [[ $vac == true ]] && echo включён || echo выключен)"
      "📩 Новые письма в MAX: $( [[ $w == 1 ]] && echo включены || echo выключены)")
  rows=()
  if wb=$(web_button "$uid"); then rows+=("$(kb_row "$wb")"); fi
  (( q > 0 )) && rows+=("$(kb_row "💽 Попросить больше места|u/qreq")")
  rows+=("$(kb_row "🔐 Новый пароль|u/pass" "🔑 Пароль для телефона|u/app")"
        "$(kb_row "$( [[ $vac == true ]] && echo "🏖️ Выключить автоответ" || echo "🏖️ Автоответ")|u/vac" "↪️ Пересылка|u/fwd")"
        "$(kb_row "$( [[ $w == 1 ]] && echo "🔕 Не присылать письма" || echo "📩 Письма в MAX")|u/watch" "📲 Настроить почту|u/help")"
        "$(kb_row "🔄 Обновить|u/home" "$(bot_lang_btn "$uid")")")
  local nm="${BU_NAME:-}"
  [[ -n "$nm" ]] || nm=$(mu_line "$uid" | cut -f4)
  [[ "$nm" == "-" ]] && nm=""
  scr "$(mx_msg "👤" "Мой ящик${nm:+ · ${nm%% *}}" "${L[@]}")" "$(kb "${rows[@]}")"
}

bot_user_home() { # UID ЧАТ
  local a
  a=$(mu_addr "$1" 2>/dev/null || true)
  if [[ -n "$a" && -z "$(mb_resolve "$a")" ]]; then tsv_del "$MU_FILE" 1 "$1"; a=""; fi
  if [[ -n "$a" ]]; then bot_user_box "$1" "$a"; else bot_user_welcome "$1" "$2"; fi
}

bot_user_panel() { # ЧАТ UID — новым сообщением
  local body
  body=$(bot_user_home "$2" "$1")
  bot_send "$1" "$(jq -r .text <<<"$body")" "$(jq -c .attachments <<<"$body")"
}

bot_help_menu() { # [АДРЕС]
  local -a rows=()
  rows=("$(kb_row "🤖 Android|u/help:android" "🍏 iPhone, iPad|u/help:iphone")"
        "$(kb_row "🪟 Windows|u/help:windows" "🍎 Mac|u/help:mac")"
        "$(kb_row "🌐 Веб-почта|u/help:web" "⚙️ Настройки серверов|u/help:servers")")
  [[ -n "${1:-}" ]] && web_on && rows+=("$(kb_row "📲 Профиль для iPhone и Mac|u/prof")")
  rows+=("$(kb_row "↩️ Назад|u/home")")
  scr "$(mx_msg "📲" "Как настроить почту" "Выберите устройство — пришлю инструкцию: где скачать программу и что нажать." \
    "${1:+Ваш логин: <code>$(h "$1")</code>}")" "$(kb "${rows[@]}")"
}

# Заявка администраторам: новый ящик или привязка существующего
reg_notify_admins() { # ID ВИД АДРЕС ИМЯ UID
  local t
  reg_load
  if [[ "$2" == "new" ]]; then t="🙋 Заявка на почтовый ящик"; else t="🔗 Привязать ящик к MAX"; fi
  max_send "$(mx_msg "${t%% *}" "${t#* }" "👤 $(h "$4") · <code>$5</code>" "📮 $(h "$(nolink "$3")")" "" \
    "$( [[ "$2" == "new" ]] && echo "Создать ящик? Пароль бот пришлёт человеку сам." || echo "Человек сможет менять пароль ящика, автоответ и пересылку.")")" \
    "$(if [[ "$2" == "new" ]]; then kb "$(kb_row "✅ Создать · $(q_label "${REG_QUOTA:-0}")|regok:$1")" "$(kb_row "📏 Другой размер|e/rqok:$1" "✖ Отклонить|regno:$1")"
       else kb "$(kb_row "✅ Привязать|regok:$1" "✖ Отклонить|regno:$1")"; fi)" >/dev/null 2>&1 || true
}

# --- Размер ящика (квота) кнопками ---------------------------------------------
QUOTA_STEPS="1 2 5 10 20 50 100"
q_label() { if (( ${1:-0} > 0 )); then echo "$1 ГБ"; else echo "без ограничения"; fi; }
# q_rows ПРЕФИКС ТЕКУЩАЯ_ГБ [ТОЛЬКО_БОЛЬШЕ] → строки кнопок (по одной на строку вывода): ПРЕФИКС:ГБ
q_rows() {
  local p="$1" cur="${2:-}" up="${3:-}" g
  local -a b=()
  for g in $QUOTA_STEPS; do
    [[ -z "$up" ]] || (( g > up )) || continue
    b+=("$( [[ "$g" == "$cur" ]] && echo "✅ ")$g ГБ|$p:$g")
  done
  (( ${#b[@]} == 0 )) || kb_row "${b[@]:0:4}"
  (( ${#b[@]} <= 4 )) || kb_row "${b[@]:4}"
  kb_row "$( [[ "$cur" == "0" ]] && echo "✅ ")♾ Без ограничения|$p:0"
}
q_gb_ok() { [[ "$1" =~ ^[0-9]+$ ]] && (( $1 <= 10000 )); }
# Размер ящика в ГБ сейчас (0 — без ограничения) и занято байт: печатает «ГБ БАЙТ»
q_now() {
  local acc
  acc=$(st_cli get account "$(mb_resolve "$1")" --json 2>/dev/null || echo '{}')
  jq -r '"\(((.quotas.maxDiskQuota // 0) / 1073741824) | round) \(.usedDiskQuota // 0)"' <<<"$acc"
}
# q_apply АДРЕС ГБ — сменить размер и сказать владельцу в MAX; печатает итог, код 1 — ошибка
q_apply() {
  local out used
  out=$(mb_quota "$1" "$2" </dev/null 2>&1) || { strip_ansi <<<"$out" | sed 's/^[[:space:]]*[✖✔›]*[[:space:]]*//' | grep -v '^$' | tail -n 2; return 1; }
  read -r _ used < <(q_now "$1")
  mu_tell "$1" "$(mx_msg "💽" "Размер ящика изменён" "📮 $(h "$(nolink "$1")")" "Теперь: <b>$(q_label "$2")</b> · занято $(human_bytes "${used:-0}")")"
  echo "Размер $1: $(q_label "$2")$( (( $2 > 0 && ${used:-0} > $2 * 1073741824 )) && echo " — меньше, чем уже занято: новые письма не придут, пока не освободится место")"
}
# Экран выбора размера ящика для администратора
bot_screen_qpick() { # АДРЕС
  local a="$1" cur used
  [[ -n "$(mb_resolve "$a")" ]] || { scr "$(mx_msg "❓" "Ящика $(h "$a") нет")" "$(kb "$(kb_row "↩️ Ящики|e/boxes")")"; return 0; }
  read -r cur used < <(q_now "$a")
  local -a rows=()
  mapfile -t rows < <(q_rows "e/qset:$a" "$cur")
  rows+=("$(kb_row "✍️ Своё число|e/wait:quota:$a")" "$(nav_row "qpick:$a")")
  scr "$(mx_msg "📏" "Размер ящика" "📮 <b>$(h "$(nolink "$a")")</b>" "Сейчас: $(q_label "$cur") · занято $(human_bytes "$used")" "" "Выберите новый размер. Если он меньше занятого, новые письма перестанут приходить, пока владелец не освободит место.")" "$(kb "${rows[@]}")"
}
# Пользователь просит больше места: администраторам — кнопки размеров
q_req_send() { # UID АДРЕС ГБ ИМЯ
  local cur used
  read -r cur used < <(q_now "$2")
  max_send "$(mx_msg "💽" "Просят больше места" "👤 $(h "${4:-без имени}") · 📮 $(h "$(nolink "$2")")" \
    "Сейчас: $(q_label "$cur") · занято $(human_bytes "$used")$( (( cur > 0 )) && echo " ($(( used * 100 / (cur * 1073741824) ))%)")" "Просит: <b>$(q_label "$3")</b>")" \
    "$(kb "$(kb_row "✅ Дать $(q_label "$3")|qok:$2:$3")" "$(kb_row "📏 Другой размер|e/qpick:$2" "✖ Отказать|qno:$2")")"
}
q_req_wait() { # UID → секунд до следующего запроса (0 — можно)
  local f="$BASE_DIR/qreq-$1" t
  [[ -r "$f" ]] || { echo 0; return; }
  t=$(( $(stat -c %Y "$f") + 43200 - $(date +%s) )); (( t > 0 )) || t=0; echo "$t"
}

# reg_decide ID ok|no — решение по заявке: создать/привязать ящик или отказать, человеку пишет бот.
# Итог в RD_ST: gone (уже обработана), no, has (уже есть ящик), fail, new, link; RD_ADDR, RD_NAME, RD_MSG.
reg_decide() {
  local rl rk ru rc2 rp
  RD_ST=""; RD_ADDR=""; RD_NAME=""; RD_MSG=""
  rl=$(tsv_get "$REG_REQ" 1 "$1") || { RD_ST=gone; echo "Заявка уже обработана"; return 1; }
  IFS=$'\t' read -r _ rk ru rc2 RD_ADDR RD_NAME _ <<<"$rl"
  tsv_del "$REG_REQ" 1 "$1"
  if [[ "$2" == "no" ]]; then
    RD_ST=no
    bot_send "$rc2" "$(mx_msg "✖" "Заявка отклонена" "$( [[ "$rk" == new ]] && echo "Ящик $(h "$(nolink "$RD_ADDR")") не создан." || echo "Ящик $(h "$(nolink "$RD_ADDR")") не привязан.") Если это ошибка — свяжитесь с администратором.")" >/dev/null 2>&1 || true
    echo "Заявка отклонена: $RD_NAME → $RD_ADDR"; return 0
  fi
  if [[ -n "$(mu_addr "$ru" 2>/dev/null)" ]]; then
    RD_ST=has; RD_MSG=$(mu_addr "$ru"); echo "У человека уже есть ящик: $RD_MSG"; return 1
  fi
  reg_load
  if [[ "$rk" == "new" ]]; then
    rp=$(reg_problem "${RD_ADDR%@*}" "${RD_ADDR#*@}")
    if [[ -n "$rp" ]] || ! rp=$(reg_create "$ru" "$rc2" "$RD_ADDR" "$RD_NAME"); then
      RD_ST=fail; RD_MSG="${rp:-не удалось создать $RD_ADDR}"
      bot_send "$rc2" "$(mx_msg "❌" "Ящик не создан" "Адрес $(h "$(nolink "$RD_ADDR")") недоступен — попробуйте другое имя.")" "$(kb "$(kb_row "📮 Получить ящик|u/reg")")" >/dev/null 2>&1 || true
      echo "Ящик не создан: $RD_MSG"; return 1
    fi
    RD_ST=new
    bot_send "$rc2" "$(reg_creds_text "$RD_ADDR" "$rp")" "$(reg_creds_kb)" >/dev/null 2>&1 || true
    echo "Ящик создан: $RD_ADDR ($RD_NAME), пароль отправлен в MAX"
  else
    if [[ -z "$(mb_resolve "$RD_ADDR")" ]]; then RD_ST=fail; RD_MSG="Ящика $RD_ADDR уже нет"; echo "$RD_MSG"; return 1; fi
    if rp=$(mu_line_addr "$RD_ADDR") && [[ "$(cut -f1 <<<"$rp")" != "$ru" ]]; then
      RD_ST=fail; RD_MSG="Ящик $RD_ADDR уже зарегистрирован за другим пользователем ($(cut -f4 <<<"$rp"))"
      bot_send "$rc2" "$(mx_msg "✖" "Ящик не привязан" "$(h "$(nolink "$RD_ADDR")") уже зарегистрирован за другим пользователем.")" >/dev/null 2>&1 || true
      echo "$RD_MSG"; return 1
    fi
    mu_set "$ru" "$rc2" "$RD_ADDR" "$RD_NAME" 0
    RD_ST="link"
    bot_send "$rc2" "$(mx_msg "🔗" "Ящик привязан" "📮 $(h "$(nolink "$RD_ADDR")")" "Теперь здесь можно сменить пароль, включить автоответ и пересылку, получать уведомления о письмах.")" "$(kb "$(kb_row "📮 Мой ящик|u/home" "📲 Настроить почту|u/help")")" >/dev/null 2>&1 || true
    echo "Ящик привязан: $RD_ADDR ($RD_NAME)"
  fi
}

# Ответ пользователя текстом на вопрос бота; 0 — обработано
bot_user_wait() { # ЧАТ UID ИМЯ ТЕКСТ
  local chat="$1" uid="$2" nm="$3" text="$4" f="$BASE_DIR/bot-wait-$1" kind arg ts a dom code login name prob pass out rc=0 l id
  [[ -r "$f" ]] || return 1
  IFS='|' read -r kind arg ts <"$f"
  [[ "$kind" =~ ^(ureg|ulink|ulinkp|uvac|ufwd)$ ]] || return 1
  rm -f "$f"
  (( $(date +%s) - ${ts:-0} < 900 )) || return 1
  text="${text#"${text%%[![:space:]]*}"}"; text="${text%"${text##*[![:space:]]}"}"
  if [[ "${text,,}" =~ ^/?(отмена|cancel|меню|menu|start)$ ]]; then return 1; fi
  reg_load
  a=$(mu_addr "$uid" 2>/dev/null || true)
  local back; back=$(kb "$(kb_row "📮 Мой ящик|u/home")")
  case "$kind" in
    ureg)
      dom="${arg%%:*}"
      [[ -z "$a" ]] || { bot_send "$chat" "$(mx_msg "📮" "У вас уже есть ящик" "$(h "$(nolink "$a")")")" "$back"; return 0; }
      login="${text%%[[:space:]]*}"; name="${text#"$login"}"; name="${name#"${name%%[![:space:]]*}"}"
      login="${login,,}"; login="${login%%@*}"
      [[ -n "$name" ]] || name="$nm"
      prob=$(reg_problem "$login" "$dom")
      if [[ -n "$prob" ]]; then
        printf '%s|%s|%s\n' ureg "$dom" "$(date +%s)" >"$f"
        bot_send "$chat" "$(mx_msg "❌" "Такое имя не подойдёт" "$(h "${prob^}")." "" "Пришлите другое имя — или выберите из предложенных выше.")" "$(kb "$(kb_row "✖ Отмена|u/home")")"
        return 0
      fi
      out=$(reg_confirm "$chat" "$login@$dom" "$name")
      bot_send "$chat" "$(jq -r .text <<<"$out")" "$(jq -c .attachments <<<"$out")" ;;
    ulink)
      text="${text,,}"
      prob=$(link_problem "$uid" "$text")
      if [[ -n "$prob" ]]; then
        bot_send "$chat" "$(mx_msg "❌" "Не получилось" "$(h "$prob").")" "$(kb "$(kb_row "✍️ Другой адрес|u/link" "✖ Отмена|u/home")")"
      else
        printf '%s|%s|%s\n' ulinkp "$text" "$(date +%s)" >"$f"
        bot_send "$chat" "$(mx_msg "🔐" "Шаг 2 из 2 · пароль" "📮 <b>$(h "$(nolink "$text")")</b>" "" "Пришлите пароль от этого ящика — так видно, что он ваш. Сообщение с паролем я сразу удалю.")" \
          "$(kb "$(kb_row "🙋 Не помню пароль — спросить администратора|u/linkreq:$text")" "$(kb_row "✖ Отмена|u/home")")"
      fi ;;
    ulinkp)
      local gone=1
      [[ -z "${BOT_UMID:-}" ]] || bot_api DELETE "/messages?message_id=$(jq -rn --arg m "$BOT_UMID" '$m | @uri')" 2>/dev/null | jq -e '.success == true' >/dev/null 2>&1 || gone=0
      if reg_link_pass "$uid" "$chat" "$arg" "$text" "$nm"; then
        bot_send "$chat" "$(mx_msg "🔗" "Ящик привязан" "📮 $(h "$(nolink "$RA_ADDR")")" "Теперь здесь можно читать письма, менять пароль, включить автоответ и уведомления о письмах." \
          "$( ((gone)) || printf '\n%s' "⚠️ Удалите сообщение с паролем из чата — у меня не получилось.")")" "$(kb "$(kb_row "📮 Мой ящик|u/home" "📲 Настроить почту|u/help")")"
      else
        [[ "$RA_MSG" != Пароль\ не\ подошёл.\ Осталось* ]] || printf '%s|%s|%s\n' ulinkp "$arg" "$(date +%s)" >"$f"
        bot_send "$chat" "$(mx_msg "❌" "Не получилось" "$(h "$RA_MSG")." "$( [[ -r "$f" ]] && echo "Пришлите пароль ещё раз.")" "$( ((gone)) || echo "⚠️ Удалите сообщение с паролем из чата.")")" \
          "$(kb "$(kb_row "🙋 Спросить администратора|u/linkreq:$arg")" "$(kb_row "✖ Отмена|u/home")")"
      fi ;;
    uvac)
      [[ -n "$a" ]] || return 0
      out=$(mb_vacation "$a" on "${text:0:2000}" 2>&1) || rc=$?
      bot_send "$chat" "$(mx_msg "$( ((rc)) && echo "❌" || echo "🏖️")" "$( ((rc)) && echo "Автоответ не включён" || echo "Автоответ включён")" \
        "$( ((rc)) && pre "$(bot_out 4 <<<"$out")" || echo "Отправители получат ваш текст (не чаще раза в несколько дней каждому).")")" "$back" ;;
    ufwd)
      [[ -n "$a" ]] || return 0
      if [[ "${text,,}" == "off" || "${text,,}" == "выкл" ]]; then out=$(mb_forward "$a" off 2>&1) || rc=$?
      else out=$(mb_forward "$a" "$text" copy 2>&1) || rc=$?; fi
      bot_send "$chat" "$(mx_msg "$( ((rc)) && echo "❌" || echo "↪️")" "Пересылка" "$(pre "$(bot_out 4 <<<"$out")")")" "$back" ;;
    *) return 1 ;;
  esac
  return 0
}

# Нажатие пользовательской кнопки (u/…): доступно любому, работает только с ЕГО ящиком
bot_user_action() { # ПОЛЕЗНАЯ_НАГРУЗКА ЧАТ CALLBACK UID ИМЯ
  local raw="${1#u/}" chat="$2" cb="$3" uid="$4" nm="$5" act arg a body="" out rc=0 np sec url dom l
  BU_NAME="$nm"
  bot_loader_start u
  [[ "$raw" =~ ^[a-z]+(:[A-Za-z0-9@._:/+-]*)?$ ]] || { bot_answer "$cb" "" "Неизвестная кнопка"; return 0; }
  act="${raw%%:*}"; arg=""; [[ "$raw" == *:* ]] && arg="${raw#*:}"
  printf '%s кнопка u/%s от %s\n' "$(date -Is)" "$raw" "$uid"
  a=$(mu_addr "$uid" 2>/dev/null || true)
  [[ -z "$a" || -n "$(mb_resolve "$a")" ]] || { tsv_del "$MU_FILE" 1 "$uid"; a=""; }
  reg_load
  local wait="$BASE_DIR/bot-wait-$chat" cancel
  cancel=$(kb "$(kb_row "✖ Отмена|u/home")")
  case "$act" in
    home) rm -f "$wait"; body=$(bot_user_home "$uid" "$chat") ;;
    lang)
      [[ "$arg" =~ ^(ru|en)$ ]] || { bot_answer "$cb" "" ""; return 0; }
      bot_lang_set "$uid" "$chat" "$arg"; BOT_LANG="$arg"
      bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "$([[ "$arg" == en ]] && echo "🌐 English" || echo "🌐 Русский")"; return 0 ;;
    help)
      if [[ -z "$arg" ]]; then body=$(bot_help_menu "$a")
      else
        out=$(help_text "$arg" "$a") || { bot_answer "$cb" "" ""; return 0; }
        local -a hr=()
        if [[ ( "$arg" == iphone || "$arg" == mac ) && -n "$a" ]] && web_on; then hr+=("$(kb_row "📲 Профиль для iPhone и Mac|u/prof")"); fi
        [[ "$arg" == servers ]] || hr+=("$(kb_row "⚙️ Настройки серверов|u/help:servers")")
        hr+=("$(kb_row "↩️ Устройства|u/help" "📮 Мой ящик|u/home")")
        bot_answer "$cb" "" ""
        bot_send "$chat" "$out" "$(kb "${hr[@]}")"
        return 0
      fi ;;
    admreq)
      rm -f "$BASE_DIR/bot-asked-$chat"
      bot_request_access "$chat" "$uid" "$nm"
      bot_answer "$cb" "" "Запрос отправлен администратору"
      return 0 ;;
    reg|regd)
      [[ -z "$a" ]] || { bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "У вас уже есть ящик"; return 0; }
      if l=$(req_of_uid "$uid"); then bot_answer "$cb" "" "Заявка на $(cut -f5 <<<"$l") уже ждёт решения"; return 0; fi
      local code="" doms
      code=$(bot_inv_code "$chat" || true)
      if [[ -n "$code" ]] && doms=$(inv_doms "$code"); then :
      elif [[ "$REG_ON" == "1" ]]; then doms="$REG_DOMAINS"
      else bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "Регистрация только по приглашению"; return 0; fi
      if [[ "$act" == "regd" ]]; then
        [[ " $doms " == *" $arg "* ]] || return 0
        dom="$arg"
      elif [[ $(wc -w <<<"$doms") -gt 1 ]]; then
        local -a dr=()
        for dom in $doms; do dr+=("@$dom|u/regd:$dom"); done
        bot_answer "$cb" "$(scr "$(mx_msg "🌐" "Выберите домен" "В каком домене нужен ящик?")" "$(kb_grid "${dr[@]}" "✖ Отмена|u/home")")" ""
        return 0
      else
        dom="${doms%% *}"
      fi
      printf '%s|%s|%s\n' ureg "$dom" "$(date +%s)" >"$wait"
      local -a sr=()
      local sg
      while read -r sg; do [[ -z "$sg" ]] || sr+=("$(kb_row "📮 $sg@$dom|u/regpk:$sg@$dom")"); done < <(reg_suggest "$nm" "$dom")
      body=$(scr "$(mx_msg "✍️" "Шаг 1 из 2 · Имя ящика" "$( ((${#sr[@]})) && echo "Выберите готовый адрес или пришлите своё имя латиницей." || echo "Пришлите имя ящика латиницей.")" "" \
        "Пример: <code>ivan.petrov</code> → ivan.petrov@$(h "$(nolink "$dom")")" "Можно: латинские буквы, цифры, точка, дефис." "" \
        "Подпись в письмах — как в MAX. Чтобы другая, пришлите через пробел: <code>ivan.petrov Иван Петров</code>")" "$(kb "${sr[@]}" "$(kb_row "✖ Отмена|u/home")")") ;;
    regpk)
      [[ -z "$a" ]] || { bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "У вас уже есть ящик"; return 0; }
      l=$(reg_problem "${arg%@*}" "${arg#*@}")
      [[ -z "$l" ]] || { bot_answer "$cb" "" "${l^}"; return 0; }
      rm -f "$wait"
      body=$(reg_confirm "$chat" "$arg" "$nm") ;;
    regok)
      [[ -z "$a" ]] || { bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "У вас уже есть ящик"; return 0; }
      local pa="" pn="" pt=0
      [[ -r "$BASE_DIR/bot-regp-$chat" ]] && IFS='|' read -r pa pn pt <"$BASE_DIR/bot-regp-$chat"
      if [[ "$pa" != "$arg" ]] || (( $(date +%s) - ${pt:-0} > 1800 )); then bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "Выбор устарел — начните заново"; return 0; fi
      rm -f "$BASE_DIR/bot-regp-$chat" "$wait"
      [[ "$pn" != "-" ]] || pn="$nm"
      if reg_apply "$uid" "$chat" "${arg%@*}" "${arg#*@}" "$pn" "$(bot_inv_code "$chat" || true)"; then
        if [[ "$RA_ST" == new ]]; then body=$(scr "$(reg_creds_text "$RA_ADDR" "$RA_PASS")" "$(reg_creds_kb)")
        else body=$(scr "$(mx_msg "📨" "Заявка отправлена" "📮 <b>$(h "$(nolink "$RA_ADDR")")</b>" "" "Администратор уже получил её. Как только одобрит — пришлю сюда логин и пароль." "А пока можно посмотреть, как настроить почту.")" "$(kb "$(kb_row "📲 Как настроить почту|u/help")")"); fi
      else
        body=$(scr "$(mx_msg "❌" "Ящик не создан" "$(h "$RA_MSG").")" "$(kb "$(kb_row "✍️ Другое имя|u/regd:${arg#*@}" "✖ Отмена|u/home")")")
      fi ;;
    link)
      [[ -z "$a" ]] || { bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "Ящик уже привязан"; return 0; }
      printf '%s|%s|%s\n' ulink "" "$(date +%s)" >"$wait"
      body=$(scr "$(mx_msg "🔗" "Привязать свой ящик · шаг 1 из 2" "Пришлите адрес ящика на этом сервере." "Затем я попрошу пароль от него — так видно, что ящик ваш. Один ящик можно привязать только к одному человеку.")" "$cancel") ;;
    qreq|qreqs)
      [[ -n "$a" ]] || { bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "Сначала получите ящик"; return 0; }
      local qc qu qw
      read -r qc qu < <(q_now "$a")
      (( qc > 0 )) || { bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "У ящика нет ограничения"; return 0; }
      qw=$(q_req_wait "$uid")
      if (( qw > 0 )); then
        body=$(scr "$(mx_msg "⏳" "Запрос уже отправлен" "Администратор получил его. Повторить можно через $(( (qw + 3599) / 3600 )) ч.")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")")
      elif [[ "$act" == qreq ]]; then
        local -a qr=()
        mapfile -t qr < <(q_rows "u/qreqs" "" "$qc")
        qr+=("$(kb_row "✖ Отмена|u/home")")
        body=$(scr "$(mx_msg "💽" "Больше места" "📮 $(h "$(nolink "$a")")" "Сейчас: $(q_label "$qc") · занято $(human_bytes "$qu") ($(( qu * 100 / (qc * 1073741824) ))%)" "" "Сколько нужно? Администратор получит запрос и решит.")" "$(kb "${qr[@]}")")
      else
        q_gb_ok "$arg" && { (( arg == 0 || arg > qc )); } || { bot_answer "$cb" "" "Выберите размер больше нынешнего"; return 0; }
        if q_req_send "$uid" "$a" "$arg" "$nm" >/dev/null 2>&1; then
          touch "$BASE_DIR/qreq-$uid"
          body=$(scr "$(mx_msg "📨" "Запрос отправлен" "Просите: <b>$(q_label "$arg")</b>." "Когда администратор решит, я напишу сюда. А пока можно освободить место — очистить «Корзину» и «Спам».")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")")
        else
          body=$(scr "$(mx_msg "❌" "Не получилось отправить" "Попробуйте позже.")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")")
        fi
      fi ;;
    linkreq)
      [[ -z "$a" ]] || { bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "Ящик уже привязан"; return 0; }
      rm -f "$wait"
      if reg_link_apply "$uid" "$chat" "$arg" "$nm"; then
        body=$(scr "$(mx_msg "⏳" "Запрос отправлен" "Администратор проверит, что $(h "$(nolink "$RA_ADDR")") — ваш ящик. Ответ придёт сюда.")" "$(kb "$(kb_row "📮 Главная|u/home")")")
      else
        body=$(scr "$(mx_msg "❌" "Не получилось" "$(h "$RA_MSG").")" "$(kb "$(kb_row "✍️ Другой адрес|u/link" "✖ Отмена|u/home")")")
      fi ;;
    *)
      if [[ -z "$a" ]]; then bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "Сначала получите или привяжите ящик"; return 0; fi
      case "$act" in
        ml)
          [[ "${arg%%:*}" =~ ^(spam|del|notspam)$ ]] || { bot_answer "$cb" "" "Неизвестная кнопка"; return 0; }
          body=$(mail_btn_done "${arg%%:*}" "${arg#*:}" "$a" "$(kb "$(kb_row "📮 Мой ящик|u/home")")") ;;
        clean|cleango)
          # «Корзина» и «Спам»: сначала показываем, сколько писем уйдёт, потом удаляем
          local cf cn cs
          cf=$(web_folders "$a" 2>/dev/null) || cf='{}'
          cn=$(jq -r '(.trash.n // 0) + (.junk.n // 0)' <<<"$cf" 2>/dev/null); cs=$(jq -r '(.trash.size // 0) + (.junk.size // 0)' <<<"$cf" 2>/dev/null)
          if (( ${cn:-0} == 0 )); then
            body=$(scr "$(mx_msg "✅" "Корзина и спам пусты" "Чистить нечего. Место занимают письма в других папках — удалите ненужные с большими вложениями.")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")")
          elif [[ "$act" == clean ]]; then
            body=$(scr "$(mx_msg "🧹" "Очистить корзину и спам?" "📮 $(h "$(nolink "$a")")" "Удалится писем: <b>$cn</b> ($(human_bytes "$cs")). Вернуть их не получится.")" "$(kb "$(kb_row "🧹 Удалить навсегда|u/cleango" "✖ Отмена|u/home")")")
          else
            local c1 c2; c1=$(mb_clean "$a" trash 2>/dev/null) || c1=0; c2=$(mb_clean "$a" junk 2>/dev/null) || c2=0
            wc_drop "$a" 2>/dev/null || true
            if (( ${c1:-0} + ${c2:-0} > 0 )); then body=$(scr "$(mx_msg "✅" "Готово" "Удалено писем: <b>$(( c1 + c2 ))</b>, освободилось примерно $(human_bytes "$cs").")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")")
            else body=$(scr "$(mx_msg "❌" "Не получилось очистить" "Попробуйте позже.")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")"); fi
          fi ;;
        sdoff)
          local w1 w2 w3
          IFS=$'\x1f' read -r _ w1 w2 w3 _ < <(tsv_get "$WP_FILE" 1 "$uid" 2>/dev/null | tr '\t' '\037'; echo) || true
          tsv_set "$WP_FILE" "$uid"$'\t'"$w1"$'\t'"${w2:-1}"$'\t'"$w3"$'\t'0
          body=$(scr "$(mx_msg "🔕" "Сводка спама выключена" "Включить снова: мини-приложение → «Мой ящик» → «Сводка спама».")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")") ;;
        pass)
          body=$(scr "$(mx_msg "❓" "Новый пароль ящика?" "Старый пароль перестанет работать во всех программах и на телефоне — там нужно будет ввести новый." \
            "Забыли пароль? Это и есть восстановление.")" "$(kb "$(kb_row "✅ Да, новый пароль|u/passdo:$(date +%s)" "✖ Отмена|u/home")")") ;;
        passdo)
          if [[ ! "$arg" =~ ^[0-9]+$ ]] || (( $(date +%s) - arg > 600 )); then bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "Кнопка устарела"; return 0; fi
          np=$(gen_password)
          if out=$(MB_PASSWORD="$np" mb_passwd "$a" 2>&1); then
            body=$(scr "$(mx_msg "🔐" "Новый пароль" "📮 <code>$(h "$a")</code>" "🔐 <code>$(h "$np")</code>" "" \
              "Введите его в почтовых программах. Сохраните пароль и удалите это сообщение.")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")")
          else
            body=$(scr "$(mx_msg "❌" "Пароль не изменён" "$(pre "$(bot_out 4 <<<"$out")")")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")")
          fi ;;
        app)
          if sec=$(mb_app_create "$a" "MAX $(date '+%d.%m %H:%M')"); then
            bot_send "$chat" "$(mx_msg "🔑" "Пароль приложения" "📮 Логин: <code>$(h "$a")</code>" "🔐 Пароль: <code>$(h "$sec")</code>" "" \
              "Вставьте его в почтовую программу вместо основного пароля. Отдельный пароль для каждого устройства: потеряли телефон — администратор отключит только его." \
              "Удалите это сообщение, когда настроите программу.")"
            bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "🔑 Пароль создан"
          else
            bot_answer "$cb" "" "Не удалось: у ящика уже 5 паролей приложений"
          fi
          return 0 ;;
        vac)
          if [[ "$(jm "$(jq -cn --arg i "$(mb_resolve "$a")" '[["VacationResponse/get", {accountId: $i}, "0"]]')" 2>/dev/null | jq -r '.methodResponses[0][1].list[0].isEnabled // false')" == "true" ]]; then
            ( mb_vacation "$a" off ) >/dev/null 2>&1 || true
            bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "🏖️ Автоответ выключен"; return 0
          fi
          printf '%s|%s|%s\n' uvac "" "$(date +%s)" >"$wait"
          body=$(scr "$(mx_msg "✍️" "Текст автоответа" "Пришлите текст. Пример: Я в отпуске до 10 января, по срочным вопросам — info@…")" "$cancel") ;;
        fwd)
          printf '%s|%s|%s\n' ufwd "" "$(date +%s)" >"$wait"
          body=$(scr "$(mx_msg "✍️" "Пересылка" "Пришлите адреса через запятую — куда пересылать письма (копия останется в ящике)." "<code>off</code> — выключить пересылку.")" "$cancel") ;;
        watch)
          l=$(mu_line "$uid" | cut -f5)
          mu_field_set "$uid" 5 "$([[ "$l" == "1" ]] && echo 0 || echo 1)"
          body=$(bot_user_home "$uid" "$chat") ;;
        prof)
          if url=$(profile_link "$a" "$nm"); then
            bot_send "$chat" "$(mx_msg "📲" "Профиль почты для iPhone и Mac" "Нажмите кнопку и откройте ссылку в <b>Safari</b> (на Mac — в любом браузере)." \
              "iPhone: «Разрешить» → «Настройки» → «Профиль загружен» → «Установить»." "Mac: откройте скачанный файл → «Системные настройки» → «Профили»." "" \
              "Ссылка одноразовая и действует 15 минут. В профиле — отдельный пароль приложения.")" "$(kb "$(kb_row "📲 Установить профиль|$url")")"
            bot_answer "$cb" "" "Ссылка отправлена"
          else
            rc=$?
            bot_answer "$cb" "" "$( (( rc == 2 )) && echo "У ящика уже 5 паролей приложений" || echo "Панель на сервере выключена — настройте вручную")"
          fi
          return 0 ;;
        web)
          url=$(web_login_link "$uid") || { bot_answer "$cb" "" "Веб-панель выключена"; return 0; }
          bot_send "$chat" "$(mx_msg "📊" "Панель" "Ссылка одноразовая и действует 10 минут.")" "$(kb "$(kb_row "📊 Открыть панель|$url")")"
          bot_answer "$cb" "" ""
          return 0 ;;
        *) bot_answer "$cb" "" "Неизвестная кнопка"; return 0 ;;
      esac ;;
  esac
  bot_answer "$cb" "$body" ""
}

