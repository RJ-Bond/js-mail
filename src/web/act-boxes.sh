# ---- Действия панели — админка: ящики, общие ящики, шаблоны ----
# Вызывается из web_api и берёт оттуда act, args, box, own, role, uid, nm, wbox, nwho, q (переменные вызывающей функции).
# Новое действие: ветка здесь и строка в actions.sh — их сверяет tests/web-acts.sh
# shellcheck disable=SC2128  # args — строка JSON из web_api; массив с тем же именем есть в другой функции
web_act_boxes() {
  case "$act" in
    boxes) if [[ "$role" == dadmin ]]; then web_boxes | dadm_filter; else web_boxes; fi ;;
    adm_bulk) WEB_SELF="$box" web_admbulk "$args" ;;
    adm_tpl) web_tpl "$args" ;;
    box)
      a=$(jq -r '.addr // ""' <<<"$args"); a="${a,,}"
      valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
      jq -cn --argjson b "$(web_box "$a" full)" '{box: $b}' ;;
    box_more)
      a=$(jq -r '.addr // ""' <<<"$args"); a="${a,,}"
      valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
      web_box_more "$a" | jq -c --argjson m "$(mua_load "$a" 2>/dev/null || echo '{}')" --arg a "${a,,}" 'if type == "object" and (has("error") | not) then .mua = ($m[$a] // {}) else . end' ;;
    adm_qr)
      a=$(jq -r '.text // ""' <<<"$args")
      [[ "$a" =~ ^https://max\.ru/[A-Za-z0-9_]+\?start=[A-Za-z0-9]+$ ]] || { werr "QR-код делается только для ссылок-приглашений"; return; }
      command -v qrencode >/dev/null || { werr "Нет программы qrencode — на сервере: sudo apt install qrencode"; return; }
      jq -cn --arg s "$(qrencode -t SVG -m 1 -l M --rle -o - "$a" 2>/dev/null)" '{svg: $s}' ;;
    adm_pass|mypass)
      a="$box"; [[ "$act" == "adm_pass" ]] && a=$(jq -r '.addr // ""' <<<"$args")
      a="${a,,}"; valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
      # Свой пароль (те же правила, что при регистрации) или случайный
      np=$(jq -r '.pass // "" | if type == "string" then . else "" end' <<<"$args")
      if [[ -n "$np" ]]; then
        (( ${#np} >= 10 && ${#np} <= 100 )) || { werr "Пароль — от 10 до 100 символов"; return; }
        [[ "${np,,}" != *"${a%%@*}"* ]] || { werr "Пароль не должен содержать имя ящика"; return; }
        [[ "$np" != *[[:cntrl:]]* ]] || { werr "В пароле есть недопустимые символы"; return; }
        ! pass_pwned "$np" >/dev/null || { werr "Этот пароль есть в базах утечек — его подбирают первым. Придумайте другой"; return; }
        if [[ "$act" == mypass ]] && pass_must "$a" && mb_pass_ok "$a" "$np"; then werr "Это прежний пароль — придумайте новый"; return; fi
      else np=$(gen_password); fi
      # Временный пароль от администратора требование сменить его не снимает
      x=0; [[ "$act" != adm_pass ]] || ! pass_must "$a" || x=1
      out=$(MB_PASSWORD="$np" mb_passwd "$a" 2>&1) || { werr "Пароль не изменён: $(bot_out 3 <<<"$out" | tr '\n' ' ')"; return; }
      (( x == 0 )) || pass_must_set "$a" 1
      jq -cn --arg p "$np" '{ok: true, password: $p}' ;;
    adm_send)
      a=$(jq -r '.addr // ""' <<<"$args"); a="${a,,}"
      valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
      out=$(mb_send "$a" "$(jq -r 'if .on then "on" else "off" end' <<<"$args")" 2>&1) || { werr "$(bot_out 3 <<<"$out" | tr '\n' ' ')"; return; }
      jq -cn '{ok: true}' ;;
    adm_boxadd)
      local bl bd bn bq
      bl=$(jq -r '.local // ""' <<<"$args"); bl="${bl,,}"; bl="${bl//[[:space:]]/}"
      bd=$(jq -r '.domain // ""' <<<"$args"); bd="${bd,,}"
      if [[ "$bl" == *@* ]]; then bd="${bl#*@}"; bl="${bl%%@*}"; fi
      bn=$(jq -r '.name // "" | gsub("[\\r\\n\\t]"; " ")' <<<"$args"); bn="${bn:0:80}"
      bq=$(jq -r '.q // 0 | tonumber? // -1 | floor | tostring' <<<"$args")
      [[ -n "$bl" ]] || { werr "Укажите имя ящика"; return; }
      is_mail_domain "$bd" || { werr "Нет такого домена"; return; }
      [[ "$bq" =~ ^[0-9]+$ ]] && (( bq <= 10000 )) || { werr "Квота — целое число ГБ (0 — без ограничения)"; return; }
      np=$(gen_password)
      out=$(MB_PASSWORD="$np" MB_QUOTA_GB="$bq" MB_UNALIAS="$(jq -r 'if .unalias then 1 else 0 end' <<<"$args")" ASSUME_YES=1 mb_add "$bl@$bd" "$bn" </dev/null 2>&1) || { werr "$(bot_out 2 <<<"$out" | sed 's/^[[:space:]]*[✖✔›]*[[:space:]]*//' | tr '\n' ' ' | sed 's/ *$//')"; return; }
      # Шаблон отдела: подпись и общие ящики
      x=$(jq -r '.tpl // "" | tostring' <<<"$args"); [[ ! "$x" =~ ^[0-9a-f]{8}$ ]] || tpl_apply "$x" "$bl@$bd" >/dev/null 2>&1 || true
      # «Это мой ящик»: сразу привязать к профилю администратора
      x=""
      if [[ "$(jq -r '.mine // false' <<<"$args")" == true && -n "$box" && "$bl@$bd" != "${box,,}" ]] && (( $(bl_list "$box" | wc -l) < 5 )); then bl_set "$box" "$bl@$bd" add; x="${box,,}"; fi
      jq -cn --arg a "$bl@$bd" --arg p "$np" --arg x "$x" '{ok: true, addr: $a, password: $p, lnk: $x}' ;;
    adm_mb)
      # Администратор привязывает ящик к своему профилю (или отвязывает от чьего-то) — без пароля:
      # он и так может сменить пароль любого ящика
      case "$(jq -r '.op // ""' <<<"$args")" in
        link|unlink)
          a=$(jq -r '.addr // "" | ascii_downcase' <<<"$args")
          valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
          if [[ "$(jq -r '.op' <<<"$args")" == link ]]; then
            [[ -n "$box" ]] || { werr "Сначала нужен свой ящик: «Это мой ящик» в карточке ящика"; return; }
            [[ "$a" != "${box,,}" ]] || { werr "Это ваш основной ящик"; return; }
            [[ -z "$(sh_gid "$a")" ]] || { werr "Это общий ящик — участников добавляют в «Общие ящики»"; return; }
            bl_is "$box" "$a" || (( $(bl_list "$box" | wc -l) < 5 )) || { werr "Привязать можно не больше 5 ящиков"; return; }
            bl_set "$box" "$a" add
            jq -cn --arg a "$a" --arg o "${box,,}" '{ok: true, lnk: $o, message: "\($a) привязан к вашему профилю — переключайтесь в «Почте»"}'
          else
            x=$(awk -F'\t' -v b="$a" '$2 == b {print $1; exit}' "$BOX_LINKS" 2>/dev/null)
            [[ -n "$x" ]] || { werr "Ящик ни к кому не привязан"; return; }
            bl_set "$x" "$a" del
            jq -cn --arg a "$a" --arg o "$x" '{ok: true, lnk: "", message: "\($a) отвязан от \($o)"}'
          fi
          return ;;
      esac
      if [[ "$(jq -r '.op // ""' <<<"$args")" == del && "$(jq -r '.addr // "" | ascii_downcase' <<<"$args")" == "${box,,}" && -n "$box" ]]; then
        werr "Это ваш собственный ящик — его удаляют из консоли: js-mail mailbox del"; return
      fi
      web_mb "$args"
      # Пересылку поставил сам администратор — тревоги о ней не нужно
      if [[ "$(jq -r '.op // ""' <<<"$args")" == fwd ]]; then ( exec 7>&-; mrule_known "$(jq -r '.addr // ""' <<<"$args")" ) </dev/null >/dev/null 2>&1 & fi ;;
    adm_shared) web_shared "$args" ;;
    adm_sigtpl) web_sigtpl "$args" ;;
    adm_domq) web_domq "$args" ;;
  esac
}
