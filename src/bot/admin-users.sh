# ---- Бот: экраны администратора для пользователей, приглашений, копирования ------
bot_screen_users() { # [СТРАНИЦА]
  local BOT_HDR="users" BOT_ACT="users" pg="${1:-1}" per=8 total=0
  [[ "$pg" =~ ^[0-9]+$ ]] && (( pg >= 1 )) || pg=1
  local rid kind u c a n ts w cnt=0
  local -a L=() rows=()
  reg_load; req_prune
  L=("📝 Регистрация: $(reg_mode_text)$( [[ "$(reg_mode)" == open ]] && echo " (сегодня: $(reg_open_today) из $REG_OPEN_DAY_MAX)")"
     "🌐 Домены: $(h "$(nolink "$REG_DOMAINS")") · 📏 новым ящикам: $( (( REG_QUOTA > 0 )) && echo "$REG_QUOTA ГБ" || echo "без ограничения")")
  if [[ -s "$REG_REQ" ]]; then
    L+=("" "⏳ <b>Заявки:</b>")
    while IFS=$'\t' read -r rid kind u c a n ts; do
      [[ -n "$rid" ]] || continue
      L+=("• $(h "$n") → $(h "$(nolink "$a")")$( [[ "$kind" == link ]] && echo " (привязать свой)")")
      if [[ "$kind" == link ]]; then rows+=("$(kb_row "✅ ${a%@*}|e/regok:$rid" "✖ Отклонить|e/regno:$rid")")
      else rows+=("$(kb_row "✅ ${a%@*} · $(q_label "$REG_QUOTA")|e/regok:$rid" "📏|e/rqok:$rid" "✖|e/regno:$rid")"); fi
    done <"$REG_REQ"
  fi
  if [[ -s "$MU_FILE" ]]; then
    total=$(grep -c . "$MU_FILE" || true)
    local pages=$(( (total + per - 1) / per )); (( pages >= 1 )) || pages=1
    (( pg <= pages )) || pg=$pages
    L+=("" "👤 <b>Пользователи MAX: $total</b>$( (( pages > 1 )) && echo " · стр. $pg из $pages")")
    local -a ub=()
    while IFS=$'\t' read -r u c a n w ts; do
      [[ -n "$u" ]] || continue
      cnt=$(( cnt + 1 ))
      (( cnt > (pg - 1) * per && cnt <= pg * per )) || continue
      L+=("• $(h "$n") — $(h "$(nolink "$a")")$( [[ "$w" == 1 ]] && echo " 📩")")
      ub+=("✖ ${n:0:18}|e/ask:unlink:$u")
    done <"$MU_FILE"
    while (( ${#ub[@]} > 0 )); do
      if (( ${#ub[@]} >= 2 )); then rows+=("$(kb_row "${ub[0]}" "${ub[1]}")"); ub=("${ub[@]:2}"); else rows+=("$(kb_row "${ub[0]}")"); ub=(); fi
    done
    if (( pages > 1 )); then
      local -a pn=()
      (( pg > 1 )) && pn+=("‹ $(( pg - 1 ))|e/users:$(( pg - 1 ))")
      pn+=("$pg из $pages|e/users:$pg")
      (( pg < pages )) && pn+=("$(( pg + 1 )) ›|e/users:$(( pg + 1 ))")
      rows+=("$(kb_row "${pn[@]}")")
    fi
  else
    L+=("" "Пока никто не получил ящик через бота.")
  fi
  local -a rm=()
  [[ "$(reg_mode)" == open ]] || rm+=("⚡ Открытая|e/regmode:open")
  [[ "$(reg_mode)" == req ]] || rm+=("📝 По заявкам|e/regmode:req")
  [[ "$(reg_mode)" == off ]] || rm+=("🔒 Закрыть|e/regmode:off")
  rows+=("$(kb_row "${rm[@]}")" "$(kb_row "🎟 Приглашения|e/inv" "$([[ "$REG_WEB" == "1" ]] && echo "🌐 С сайта: да" || echo "🌐 С сайта: нет")|e/regweb")")
  rows+=("$(kb_row "📏 Размер новых: $(q_label "$REG_QUOTA")|e/rqpick" "🌐 Домены|e/wait:regdom")")
  rows+=("$(kb_row "📣 Написать новость|e/wait:news")")
  rows+=("$(back_row users)")
  scr "$(mx_msg "🙋" "Пользователи и заявки" "${L[@]}")" "$(kb "${rows[@]}")"
}

bot_screen_inv() {
  local code d left exp c n=0 dom
  local -a L=() rows=() add=()
  inv_prune
  if [[ -s "$INV_FILE" ]]; then
    while IFS=$'\t' read -r code d left exp c; do
      [[ -n "$code" ]] || continue
      n=$(( n + 1 ))
      L+=("🎟 <code>$code</code> · $(h "$(nolink "$(inv_doms_txt "$d")")") · осталось $left · до $(date -d "@$exp" '+%d.%m')")
      rows+=("$(kb_row "🔗 Ссылка $code|e/invshow:$code" "🗑 Удалить|e/invdel:$code")")
    done <"$INV_FILE"
  fi
  (( n > 0 )) || L+=("Приглашений нет.")
  L+=("" "По ссылке-приглашению человек сам создаёт ящик в боте — без вашего подтверждения. Новое приглашение: 10 человек, 7 дней.")
  for dom in $(mail_domains | head -n 4); do add+=("➕ @$dom|e/invadd:$dom"); done
  # Одно приглашение на все домены — человек сам выберет, в каком нужен ящик
  (( ${#add[@]} < 2 )) || add+=("➕ Все домены на выбор|e/invadd:all")
  rows+=("$(kb_grid "${add[@]}" | jq -c '.[0].payload.buttons[]')")
  rows+=("$(nav_row inv)")
  scr "$(mx_msg "🎟" "Приглашения" "${L[@]}")" "$(kb "${rows[@]}")"
}

bot_send_invite() { # ЧАТ КОД
  local l link
  l=$(tsv_get "$INV_FILE" 1 "$2") || return 0
  link=$(inv_link "$2")
  local -a L=("🌐 $(h "$(nolink "$(inv_doms_txt "$(cut -f2 <<<"$l")")")") · 👥 осталось: $(cut -f3 <<<"$l") · ⏳ до $(date -d "@$(cut -f4 <<<"$l")" '+%d.%m.%Y')" "")
  if [[ -n "$link" ]]; then L+=("Перешлите ссылку людям — по ней бот сразу предложит создать ящик:" "$link")
  else L+=("Пусть человек найдёт бота в MAX и пришлёт ему код: <code>$2</code>"); fi
  bot_send "$1" "$(mx_msg "🎟" "Приглашение" "${L[@]}")" "$(kb "$(kb_row "🎟 Приглашения|e/inv")")"
}

bot_screen_mbcp() { # АДРЕС — куда копировать
  local a="$1" x
  local -a b=()
  while read -r x; do
    [[ -n "$x" && "$x" != "$a" ]] || continue
    b+=("📮 $x|e/mbcpt:$a/$x")
  done < <(bot_mail_accounts)
  b+=("↩️ Ящик|e/mb:$a")
  scr "$(mx_msg "📦" "Скопировать письма" "Из $(h "$(nolink "$a")") — в какой ящик?" "Копирование идёт внутри сервера, пароли не нужны; повторный запуск не создаёт дублей.")" "$(kb_grid "${b[@]}")"
}

bot_screen_mbcpt() { # ОТКУДА/КУДА — как копировать
  local f="${1%%/*}" t="${1#*/}"
  scr "$(mx_msg "📦" "Как копировать?" "📤 $(h "$(nolink "$f")") → 📮 $(h "$(nolink "$t")")" "" \
    "📁 В папку — всё ляжет в отдельную папку «Из $(h "$(nolink "$f")")»." "🔀 В те же папки — Входящие во Входящие, Отправленные в Отправленные." \
    "📦 Перенести — как «в те же папки», но из старого ящика письма удалятся." "«Корзина» и «Спам» не копируются.")" \
    "$(kb "$(kb_row "📁 В папку|e/ask:mbcp:$1/f")" "$(kb_row "🔀 В те же папки|e/ask:mbcp:$1/m")" "$(kb_row "📦 Перенести|e/ask:mbcp:$1/v")" "$(kb_row "↩️ Назад|e/mbcp:$f")")"
}

bot_screen_mbmv() { # АДРЕС — сменить адрес или домен
  local a="$1" d
  local -a b=()
  for d in $(mail_domains); do
    [[ "$d" != "${a#*@}" ]] && b+=("→ @$d|e/ask:mbren:$a/${a%@*}@$d")
  done
  b+=("✍️ Другой адрес|e/wait:mbren:$a" "↩️ Ящик|e/mb:$a")
  scr "$(mx_msg "🔀" "Сменить адрес ящика" "📮 $(h "$(nolink "$a")")" "" \
    "Письма, папки и пароль останутся. Старый адрес станет псевдонимом — письма на него будут приходить сюда же." \
    "$( (( ${#b[@]} > 2 )) && echo "Перевести в другой домен:" || echo "Других доменов нет — можно сменить имя ящика.")")" "$(kb_grid "${b[@]}")"
}

