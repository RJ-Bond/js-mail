# ---- Консоль: регистрация, приглашения, пользователи ----------------------------
do_selfreg() (
  local sub="${1:-status}" v w
  reg_load
  case "$sub" in
    on)  reg_mode_set req; ok "Регистрация через бота открыта: человек пишет боту → «Получить ящик» → вы подтверждаете заявку." ;;
    open) reg_mode_set open; ok "Открытая регистрация: любой, кто найдёт бота, сразу получает ящик (один на человека, не больше $REG_OPEN_DAY_MAX в сутки)." ;;
    off) reg_mode_set off; ok "Регистрация закрыта: ящики через бота — только по приглашениям (js-mail invite add)." ;;
    quota)
      v="${2:-}"; [[ "$v" =~ ^[0-9]+$ ]] || die "Использование: js-mail selfreg quota <ГБ> (0 — без ограничения)"
      REG_QUOTA="$v"; reg_save; ok "Новым ящикам из бота: $( ((v)) && echo "$v ГБ" || echo "без ограничения")." ;;
    domains)
      shift; [[ $# -gt 0 ]] || die "Использование: js-mail selfreg domains <домен> [домен…]"
      for w in "$@"; do is_mail_domain "${w,,}" || die "Домен $w не подключён."; done
      REG_DOMAINS="${*,,}"; reg_save; ok "Через бота можно получить ящик в: $REG_DOMAINS" ;;
    reserve)
      case "${2:-}" in
        add) [[ -n "${3:-}" ]] || die "Укажите имя"; REG_RESERVED=$(words_add "$REG_RESERVED" "${3,,}") ;;
        del) REG_RESERVED=$(words_del "$REG_RESERVED" "${3,,}") ;;
        *) die "Использование: js-mail selfreg reserve add|del <имя>" ;;
      esac
      reg_save; ok "Запрещённые имена (кроме служебных): ${REG_RESERVED:-нет}" ;;
    status)
      hdr "🙋 РЕГИСТРАЦИЯ ЯЩИКОВ ЧЕРЕЗ MAX"
      kv "📝" "Регистрация" "$(reg_mode_text)"
      kv "🌐" "Домены" "$REG_DOMAINS"
      kv "📏" "Квота новых" "$( ((REG_QUOTA)) && echo "$REG_QUOTA ГБ" || echo "без ограничения")"
      kv "⛔" "Служебные имена" "$REG_RESERVED_BASE${REG_RESERVED:+ $REG_RESERVED}"
      kv "👤" "Один человек" "— один ящик"
      req_prune
      if [[ -s "$REG_REQ" ]]; then kv "⏳" "Заявок" "$(grep -c . "$REG_REQ") — решать кнопками в MAX (Почта → Пользователи)"; fi
      note "Команды: js-mail selfreg open|on|off | quota <ГБ> | domains <домены> | reserve add|del <имя>"
      note "Приглашения: js-mail invite · пользователи: js-mail users" ;;
    *) die "Использование: js-mail selfreg open|on|off|status | quota <ГБ> | domains <домен…> | reserve add|del <имя>" ;;
  esac
)

do_invite() (
  local sub="${1:-list}" code d left exp c dom n days
  case "$sub" in
    add)
      dom="${2:-$MAIL_DOMAIN}"; n="${3:-10}"; days="${4:-7}"
      dom=$(inv_doms_in "$dom") || die "Домен ${dom:-?} не подключён."
      [[ "$n" =~ ^[0-9]+$ && "$days" =~ ^[0-9]+$ ]] && (( n > 0 && days > 0 )) || die "Использование: js-mail invite add [домен[,домен]|all] [человек] [дней]"
      code=$(inv_new "$dom" "$n" "$days")
      ok "Приглашение $code: $n человек, $days дн., ящики $(inv_doms_txt "$dom")$([[ "$dom" != *" "* ]] || echo " — домен выберет сам человек")"
      if [[ -n "$(inv_link "$code")" ]]; then kv "🔗" "Ссылка" "$(inv_link "$code")"
      else note "Ник бота неизвестен: пусть человек напишет боту код $code."; fi ;;
    del|rm)
      [[ -n "${2:-}" ]] || die "Использование: js-mail invite del <код>"
      tsv_get "$INV_FILE" 1 "$2" >/dev/null || die "Нет приглашения $2"
      tsv_del "$INV_FILE" 1 "$2"; ok "Приглашение $2 удалено." ;;
    list|ls)
      hdr "🎟 ПРИГЛАШЕНИЯ"
      inv_prune
      if [[ ! -s "$INV_FILE" ]]; then note "Приглашений нет: js-mail invite add [домен[,домен]|all] [человек] [дней]"; return 0; fi
      while IFS=$'\t' read -r code d left exp c; do
        printf '   %s%s%s  %s · осталось %s · до %s\n' "$C_V" "$code" "$C_0" "$(inv_doms_txt "$d")" "$left" "$(date -d "@$exp" '+%d.%m.%Y')"
        [[ -z "$(inv_link "$code")" ]] || note "   $(inv_link "$code")"
      done <"$INV_FILE" ;;
    *) die "Использование: js-mail invite [list] | add [домен[,домен]|all] [человек] [дней] | del <код>" ;;
  esac
)

do_users() (
  local sub="${1:-list}" u c a n w ts l
  case "$sub" in
    list|ls)
      hdr "👤 ПОЛЬЗОВАТЕЛИ MAX С ПОЧТОВЫМИ ЯЩИКАМИ"
      if [[ ! -s "$MU_FILE" ]]; then note "Пока никого: ящик через бота (js-mail selfreg on, js-mail invite add)."; return 0; fi
      while IFS=$'\t' read -r u c a n w ts; do
        printf '   %s%s%s — %s  %s(MAX %s, с %s%s)%s\n' "$C_V" "$a" "$C_0" "$n" "$C_D" "$u" "$(date -d "@$ts" '+%d.%m.%Y')" "$([[ "$w" == 1 ]] && echo ", письма в MAX")" "$C_0"
      done <"$MU_FILE"
      note "Отвязать: js-mail users unlink <адрес | id>" ;;
    unlink)
      [[ -n "${2:-}" ]] || die "Использование: js-mail users unlink <адрес | id>"
      if l=$(mu_line "$2") || l=$(mu_line_addr "$2"); then
        tsv_del "$MU_FILE" 1 "$(cut -f1 <<<"$l")"
        ok "Ящик $(cut -f3 <<<"$l") отвязан от MAX (сам ящик не тронут)."
      else die "Нет такого пользователя: js-mail users"; fi ;;
    requests|req)
      hdr "⏳ ЗАЯВКИ НА ЯЩИКИ"
      req_prune
      if [[ ! -s "$REG_REQ" ]]; then note "Заявок нет."; return 0; fi
      local rid kind
      while IFS=$'\t' read -r rid kind u c a n ts; do
        [[ -n "$rid" ]] || continue
        printf '   %s%s%s  %s → %s%s%s  %s(%s, MAX %s)%s\n' "$C_B" "$rid" "$C_0" "$n" "$C_V" "$a" "$C_0" "$C_D" \
          "$( [[ "$kind" == link ]] && echo "привязать свой" || echo "новый ящик") · $(date -d "@$ts" '+%d.%m %H:%M')" "$u" "$C_0"
      done <"$REG_REQ"
      note "Решение: js-mail users approve <id> | reject <id>" ;;
    approve|ok|reject|no)
      [[ -n "${2:-}" ]] || die "Использование: js-mail users $sub <id заявки> (список: js-mail users requests)"
      local r=ok; [[ "$sub" == reject || "$sub" == no ]] && r=no
      if l=$(reg_decide "$2" "$r"); then ok "$l"; else die "$l"; fi ;;
    *) die "Использование: js-mail users [list] | requests | approve <id> | reject <id> | unlink <адрес | id>" ;;
  esac
)

selfreg_submenu() {
  local c v
  SUBMENU_BACK=0
  reg_load
  printf '\n🙋 Ящики через бота MAX\n'
  printf '  1) 📝 Режим регистрации (сейчас: %s)\n' "$(reg_mode_text)"
  printf '  2) 🎟 Приглашения: список\n  3) ➕ Новое приглашение\n  4) 📏 Квота новых ящиков (сейчас: %s)\n' "$( ((REG_QUOTA)) && echo "$REG_QUOTA ГБ" || echo "без ограничения")"
  printf '  5) 🌐 Домены для регистрации (сейчас: %s)\n  6) 👤 Пользователи MAX и их ящики\n  7) ℹ️  Состояние\n' "$REG_DOMAINS"
  printf '  8) ⏳ Заявки: одобрить / отклонить%s\n  0) ↩️  Назад\n' "$( v=$(req_count); (( v > 0 )) && printf ' %s(ждут: %s)%s' "$C_Y" "$v" "$C_0")"
  read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
  case "$c" in
    8) run_action do_users requests
       if (( $(req_count) > 0 )); then
         read -r -p "ID заявки (Enter — назад): " v </dev/tty || v=""
         if [[ -n "$v" ]]; then
           local yn; read -r -p "1 — одобрить, 2 — отклонить: " yn </dev/tty || yn=""
           case "$yn" in 1) run_action do_users approve "$v" ;; 2) run_action do_users reject "$v" ;; esac
         fi
       fi ;;
    1) printf '  1) ⚡ Открытая — ящик сразу, без подтверждения\n  2) 📝 По заявкам — вы подтверждаете\n  3) 🔒 Закрыта — только приглашения\n'
       read -r -p "Выбор: " v </dev/tty || v=""
       case "$v" in 1) run_action do_selfreg open ;; 2) run_action do_selfreg on ;; 3) run_action do_selfreg off ;; esac ;;
    2) run_action do_invite list ;;
    3) read -r -p "Домен, несколько — через запятую, all — все [$MAIL_DOMAIN]: " v </dev/tty || v=""
       local n d
       read -r -p "Сколько человек [10]: " n </dev/tty || n=""
       read -r -p "Сколько дней действует [7]: " d </dev/tty || d=""
       run_action do_invite add "${v:-$MAIL_DOMAIN}" "${n:-10}" "${d:-7}" ;;
    4) read -r -p "ГБ (0 — без ограничения): " v </dev/tty || v=""; [[ -z "$v" ]] || run_action do_selfreg quota "$v" ;;
    5) read -r -p "Домены через пробел: " v </dev/tty || v=""
       # shellcheck disable=SC2086
       [[ -z "$v" ]] || run_action do_selfreg domains $v ;;
    6) run_action do_users list ;;
    7) run_action do_selfreg status ;;
    *) SUBMENU_BACK=1 ;;
  esac
}

