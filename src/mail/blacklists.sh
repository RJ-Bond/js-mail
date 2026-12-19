# ---- Спам-листы (DNSBL) ------------------------------------------------------------
# зона|название|где удалить
RBL_LISTS=(
  "zen.spamhaus.org|Spamhaus|https://check.spamhaus.org/"
  "b.barracudacentral.org|Barracuda|https://www.barracudacentral.org/rbl/removal-request"
  "bl.spamcop.net|SpamCop|https://www.spamcop.net/bl.shtml"
  "bl.mailspike.net|Mailspike|https://mailspike.org/iplookup.html"
  "psbl.surriel.com|PSBL|https://psbl.org/remove"
  "dnsbl.dronebl.org|DroneBL|https://dronebl.org/lookup"
)
RBL_DBL_URL="https://check.spamhaus.org/"
rbl_url() { # ЗОНА → ссылка на удаление
  local l
  [[ "$1" == dbl-* || "$1" == dbl.spamhaus.org ]] && { printf '%s' "$RBL_DBL_URL"; return; }
  for l in "${RBL_LISTS[@]}"; do [[ "${l%%|*}" == "$1" ]] && { l="${l#*|}"; printf '%s' "${l#*|}"; return; }; done
}
# rbl_check [IP] → строки «ip|dom<TAB>название<TAB>зона или домен<TAB>ok|bad|ref|err<TAB>ссылка»
rbl_check() {
  local ip="${1:-$(public_ip)}" rev l z n u res d
  if [[ "$ip" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
    rev="${BASH_REMATCH[4]}.${BASH_REMATCH[3]}.${BASH_REMATCH[2]}.${BASH_REMATCH[1]}"
    for l in "${RBL_LISTS[@]}"; do
      IFS='|' read -r z n u <<<"$l"
      if ! res=$(dig +short +time=3 +tries=2 A "$rev.$z" 2>/dev/null); then printf 'ip\t%s\t%s\terr\t%s\n' "$n" "$z" "$u"; continue; fi
      if grep -q '^127\.255\.255\.' <<<"$res"; then printf 'ip\t%s\t%s\tref\t%s\n' "$n" "$z" "$u"
      elif grep -q '^127\.' <<<"$res"; then printf 'ip\t%s\t%s\tbad\t%s\n' "$n" "$z" "$u"
      else printf 'ip\t%s\t%s\tok\t%s\n' "$n" "$z" "$u"; fi
    done
  fi
  # Домены писем: Spamhaus DBL (ссылки в письмах и адрес отправителя)
  while read -r d; do
    [[ -n "$d" ]] || continue
    if ! res=$(dig +short +time=3 +tries=2 A "$d.dbl.spamhaus.org" 2>/dev/null); then printf 'dom\tSpamhaus DBL\t%s\terr\t%s\n' "$d" "$RBL_DBL_URL"; continue; fi
    if grep -q '^127\.255\.255\.' <<<"$res"; then printf 'dom\tSpamhaus DBL\t%s\tref\t%s\n' "$d" "$RBL_DBL_URL"
    elif grep -q '^127\.0\.1\.' <<<"$res"; then printf 'dom\tSpamhaus DBL\t%s\tbad\t%s\n' "$d" "$RBL_DBL_URL"
    else printf 'dom\tSpamhaus DBL\t%s\tok\t%s\n' "$d" "$RBL_DBL_URL"; fi
  done < <(mail_domains)
}
RBL_HOWTO="Как выбраться: 1) найдите причину — взломанный ящик (js-mail send-limit), рассылка без отписки, открытый релей; 2) подайте заявку на сайте списка (кнопка ниже); 3) пока IP в списке, отправляйте через SMTP-релей (js-mail relay)."
do_rbl() (
  local ip k n z st u nbad=0
  ip=$(public_ip)
  hdr "🚫 СПАМ-ЛИСТЫ"
  kv "🌍" "IP сервера" "$ip"
  while IFS=$'\t' read -r k n z st u; do
    case "$st" in
      ok)  printf '   %s✔%s %s%s\n' "$C_G" "$C_0" "$n" "$([[ "$k" == dom ]] && echo " — $z")" ;;
      bad) nbad=$(( nbad + 1 )); printf '   %s✖%s %s%s %s— в списке! Удалить: %s%s\n' "$C_R" "$C_0" "$n" "$([[ "$k" == dom ]] && echo " — $z")" "$C_Y" "$u" "$C_0" ;;
      ref) printf '   %s?%s %s%s %s— публичный DNS не даёт ответ, проверьте вручную: %s%s\n' "$C_Y" "$C_0" "$n" "$([[ "$k" == dom ]] && echo " — $z")" "$C_D" "$u" "$C_0" ;;
      *)   printf '   %s?%s %s %s— DNS не ответил%s\n' "$C_Y" "$C_0" "$n" "$C_D" "$C_0" ;;
    esac
  done < <(rbl_check "$ip")
  printf '\n'
  if (( nbad == 0 )); then ok "Ни в одном спам-листе нет. Проверка повторяется каждые полчаса — при попадании придёт сообщение в MAX."
  else warn "$RBL_HOWTO"; fi
)
bot_screen_rbl() {
  local ip k n z st u nbad=0 BOT_HDR=net
  local -a L=() B=()
  ip=$(public_ip)
  L+=("🌍 IP сервера: <code>$(h "$ip")</code>" "")
  while IFS=$'\t' read -r k n z st u; do
    case "$st" in
      ok)  L+=("✅ $(h "$n")$([[ "$k" == dom ]] && echo " · $(h "$(nolink "$z")")")") ;;
      bad) nbad=$(( nbad + 1 )); L+=("🔴 <b>$(h "$n")</b>$([[ "$k" == dom ]] && echo " · $(h "$(nolink "$z")")") — в списке")
           (( ${#B[@]} >= 4 )) || B+=("$(kb_row "🔗 Удалить из $n|$u")") ;;
      ref) L+=("⚪ $(h "$n")$([[ "$k" == dom ]] && echo " · $(h "$(nolink "$z")")") — не проверить через публичный DNS") ;;
      *)   L+=("⚪ $(h "$n") — DNS не ответил") ;;
    esac
  done < <(rbl_check "$ip")
  if (( nbad )); then L+=("" "$(h "$RBL_HOWTO")"); else L+=("" "Чисто. Проверка идёт каждые полчаса — если IP или домен попадут в список, я напишу."); fi
  scr "$(mx_msg "$( (( nbad )) && echo "🔴" || echo "🚫")" "Спам-листы$( (( nbad )) && echo ": $nbad")" "${L[@]}")" \
    "$(kb "${B[@]}" "$(kb_row "🔄 Проверить снова|e/rbl" "📤 Релей|e/relay")" "$(nav_row rbl)")"
}

