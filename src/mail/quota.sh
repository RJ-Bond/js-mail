# ---- Заполнение ящиков ---------------------------------------------------------
QUOTA_WARN_PCT=90
QUOTA_STATE="$BASE_DIR/quota-warned"

# Ящики с квотой: «адрес<TAB>id<TAB>занято<TAB>квота»
mb_quota_usage() {
  st_cli query account --fields id,emailAddress,usedDiskQuota,quotas --json 2>/dev/null \
    | jq -r 'select((.quotas.maxDiskQuota // 0) > 0)
        | [(.emailAddress // ""), .id, (.usedDiskQuota // 0), .quotas.maxDiskQuota] | map(tostring) | join("\t")' 2>/dev/null
}

# mail_to_inbox ID_ЯЩИКА АДРЕС ТЕМА ТЕКСТ [ВИД [КНОПКА ССЫЛКА [КНОПКА2 ССЫЛКА2]]] — служебное письмо прямо во «Входящие» (оформление — mail/letter.sh)
# (без SMTP: доходит, даже если исходящая почта не работает)
mail_to_inbox() {
  local box
  box=$(jm_role_box "$1" inbox 2>/dev/null) || return 1
  [[ -n "$box" ]] || return 1
  jm "$(jq -cn --arg a "$1" --arg b "$box" --arg to "$2" --arg f "postmaster@${2#*@}" --arg s "$3" --arg bn "$(brand_name "JS Mail")" --argjson lb "$(letter_body "${5:-quota}" "$3" "$4" "${6:-}" "${7:-}" "${8:-}" "${9:-}")" '
    [["Email/set", {accountId: $a, create: {m: ({mailboxIds: {($b): true}, keywords: {},
       from: [{name: $bn, email: $f}], to: [{email: $to}], subject: $s} + $lb)}}, "0"]]')" >/dev/null 2>&1
}

# quota_notify_owner АДРЕС ID ЗАНЯТО КВОТА ПРОЦЕНТ — письмо владельцу при 90% и 98%
# (по одному разу; после очистки ниже 85% счётчик сбрасывается)
# Сколько дней до заполнения по росту с начала месяца (пусто — не растёт или мало данных). АДРЕС ЗАНЯТО ВСЕГО
quota_days_left() {
  local f u0 d; f="$STATS_DIR/boxes-$(date +%Y-%m)"
  [[ -r "$f" ]] || return 0
  u0=$(awk -F'\t' -v a="$1" '$1 == a { print $2 }' "$f"); [[ "$u0" =~ ^[0-9]+$ ]] || return 0
  d=$(( 10#$(date +%d) - 1 )); (( d >= 5 && $2 > u0 )) || return 0
  echo $(( ($3 - $2) * d / ($2 - u0) ))
}
# Предупреждение в MAX владельцу ящика (если ящик привязан к MAX). АДРЕС ТЕКСТ
quota_max_owner() {
  local chat
  max_configured 2>/dev/null || return 1
  chat=$(mu_line_addr "$1" 2>/dev/null | cut -f2); [[ "$chat" =~ ^-?[0-9]+$ ]] || return 1
  max_send_to "$chat" "$2" "$(kb "$(kb_row "🧹 Очистить корзину и спам|u/clean")" "$(kb_row "📮 Мой ящик|u/home")" 2>/dev/null)" >/dev/null 2>&1
}
quota_notify_owner() {
  local a="$1" id="$2" u="$3" t="$4" p="$5" lv=0 was=0 text dl
  # 80% или «закончится за две недели» — заранее, в MAX; 90% и 98% — ещё и письмом
  dl=$(quota_days_left "$a" "$u" "$t")
  if (( p >= 98 )); then lv=98; elif (( p >= QUOTA_WARN_PCT )); then lv=$QUOTA_WARN_PCT; elif (( p >= 80 )) || { [[ -n "$dl" ]] && (( dl <= 14 && p >= 50 )); }; then lv=80; fi
  if [[ -r "$QUOTA_STATE" ]]; then was=$(awk -v a="$a" '$1 == a { print $2 }' "$QUOTA_STATE"); fi
  was="${was:-0}"
  if (( lv == 0 )); then
    if (( was > 0 && p < 85 )); then
      awk -v a="$a" '$1 != a' "$QUOTA_STATE" >"$QUOTA_STATE.tmp" && mv "$QUOTA_STATE.tmp" "$QUOTA_STATE"
    fi
    return 0
  fi
  (( lv > was )) || return 0
  local soon=""
  [[ -n "$dl" ]] && (( dl <= 30 )) && soon=" — при таком росте место закончится примерно через $dl $(plural "$dl" день дня дней)"
  quota_max_owner "$a" "⚠️ <b>Ящик $a заполнен на $p%</b>
Занято $(human_bytes "$u") из $(human_bytes "$t")$soon.
Когда места не останется, новые письма перестанут приходить. Удалите ненужные письма, очистите «Корзину» и «Спам» — или попросите больше места в мини-приложении." || true
  if (( lv < QUOTA_WARN_PCT )); then
    { [[ -r "$QUOTA_STATE" ]] && awk -v a="$a" '$1 != a' "$QUOTA_STATE"; printf '%s %s\n' "$a" "$lv"; } >"$QUOTA_STATE.tmp"
    mv "$QUOTA_STATE.tmp" "$QUOTA_STATE"; return 0
  fi
  text="Здравствуйте!

Ваш почтовый ящик $a заполнен на $p%: занято $(human_bytes "$u") из $(human_bytes "$t").
Когда место закончится, новые письма перестанут приходить: отправители получат отказ.

Что сделать:
• удалите ненужные письма, особенно с большими вложениями;
• очистите папки «Корзина» и «Спам»;
• или попросите администратора увеличить размер ящика.

— $(brand_name "JS Mail"), $MAIL_HOSTNAME"
  if mail_to_inbox "$id" "$a" "⚠️ Почтовый ящик заполнен на $p%" "$text"; then
    { [[ -r "$QUOTA_STATE" ]] && awk -v a="$a" '$1 != a' "$QUOTA_STATE"; printf '%s %s\n' "$a" "$lv"; } >"$QUOTA_STATE.tmp"
    mv "$QUOTA_STATE.tmp" "$QUOTA_STATE"
  fi
}

do_mailbox() (
  local sub="${1:-list}"
  [[ -n "$MAIL_DOMAIN" ]] || die "Сначала выполните установку."
  shift || true
  case "$sub" in
    list|ls)        mb_list ;;
    add|create)     mb_add "$@" ;;
    passwd|password) mb_passwd "$@" ;;
    del|delete|rm|remove) mb_del "$@" ;;
    alias)          mb_alias "$@" ;;
    quota)          mb_quota "$@" ;;
    forward|fwd)    mb_forward "$@" ;;
    vacation|away)  mb_vacation "$@" ;;
    apppass|app)    mb_apppass "$@" ;;
    send)           mb_send "$@" ;;
    copy|cp)        mb_copy "$@" ;;
    rename|move|mv) mb_rename "$@" ;;
    *) die "Использование: js-mail mailbox list | add <адрес> [имя] | passwd <адрес> | alias <адрес> add|del <псевдоним> | quota <адрес> <ГБ> | forward <адрес> <куда>|off | vacation <адрес> on|off | apppass <адрес> [add|del] | send <адрес> on|off | copy <откуда> <куда> [--move] [--merge] | rename <адрес> <новый адрес|@домен> | del <адрес>" ;;
  esac
)

mailbox_submenu() {
  local c
  SUBMENU_BACK=0
  local h="${C_D}" z="${C_0}" pend
  pend=$(req_count)
  if (( pend > 0 )); then pend="  ${C_Y}⏳ заявок: $pend${z}"; else pend=""; fi
  printf '\n📮 Почтовые ящики\n'
  printf '%s  ── Ящики ─────────────────────────────%s\n' "$h" "$z"
  printf '  1) 📋 Список ящиков\n  2) ➕ Создать ящик\n  3) 🔐 Сменить пароль\n'
  printf '  4) 🏷️  Псевдонимы (добавить / удалить)\n  5) 📏 Квота\n'
  printf ' 16) 🔀 Сменить адрес или домен ящика\n 12) ➖ Удалить ящик\n'
  printf '%s  ── Письма ────────────────────────────%s\n' "$h" "$z"
  printf '  6) ↪️  Пересылка\n  7) 🏖️  Автоответ (отпуск)\n 10) 📜 Журнал писем ящика\n'
  printf ' 15) 📦 Скопировать письма в другой ящик\n'
  printf '%s  ── Спам и безопасность ───────────────%s\n' "$h" "$z"
  printf '  8) 🗑️  Спам за сутки\n  9) ✅ Не спам: доверенный отправитель\n'
  printf ' 11) 🔑 Пароли приложений (для телефона, Outlook…)\n'
  printf ' 13) ⛔ Запретить / разрешить отправку\n 14) 🚨 Порог подозрительной рассылки\n'
  printf '%s  ── Через MAX ─────────────────────────%s\n' "$h" "$z"
  printf ' 17) 🙋 Регистрация пользователей, приглашения%s\n' "$pend"
  printf '\n  0) ↩️  Назад\n'
  read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
  case "$c" in
    1) run_action do_mailbox list ;;
    2) run_action do_mailbox add ;;
    3) run_action do_mailbox passwd ;;
    4) run_action do_mailbox alias ;;
    5) run_action do_mailbox quota ;;
    6) run_action do_mailbox forward ;;
    7) run_action do_mailbox vacation ;;
    8) run_action do_spam list ;;
    9) run_action do_spam allow ;;
    10) run_action do_maillog ;;
    11) run_action do_mailbox apppass ;;
    12) run_action do_mailbox del ;;
    13) run_action do_mailbox send ;;
    14) run_action do_send_limit ;;
    15) run_action do_mailbox copy ;;
    16) run_action do_mailbox rename ;;
    17) selfreg_submenu; SUBMENU_BACK=0 ;;
    *) SUBMENU_BACK=1 ;;
  esac
}

