# ---- Действия панели — админка: пользователи, регистрация, приглашения ----
# Вызывается из web_api и берёт оттуда act, args, box, own, role, uid, nm, wbox, nwho, q (переменные вызывающей функции).
# Новое действие: ветка здесь и строка в actions.sh — их сверяет tests/web-acts.sh
# shellcheck disable=SC2128  # args — строка JSON из web_api; массив с тем же именем есть в другой функции
web_act_users() {
  case "$act" in
    adm_dadm) web_dadm "$args" ;;
    adm_users) web_users ;;
    adm_regok|adm_regno)
      a=$(jq -r '.id // ""' <<<"$args")
      [[ "$a" =~ ^[A-Za-z0-9]+$ ]] || { werr "Нет такой заявки"; return; }
      x=$(jq -r '.q // "" | tostring' <<<"$args")
      [[ -z "$x" ]] || q_gb_ok "$x" || { werr "Размер — целое число ГБ (0 — без ограничения)"; return; }
      out=$(RC_QUOTA="$x" reg_decide "$a" "${act#adm_reg}") || { werr "$out"; return; }
      jq -cn --arg m "$out" '{ok: true, message: $m}' ;;
    adm_regquota)
      x=$(jq -r '.gb // "" | tostring' <<<"$args")
      q_gb_ok "$x" || { werr "Размер — целое число ГБ (0 — без ограничения)"; return; }
      reg_load; REG_QUOTA="$x"; reg_save
      jq -cn --arg m "Новым ящикам: $(q_label "$x")" '{ok: true, message: $m}' ;;
    adm_regtoggle)
      reg_load; if [[ "$REG_ON" == "1" ]]; then REG_ON=0; else REG_ON=1; fi; reg_save
      jq -cn --arg o "$REG_ON" '{ok: true, on: ($o == "1")}' ;;
    adm_regweb)
      reg_load; if [[ "$REG_WEB" == "1" ]]; then REG_WEB=0; else REG_WEB=1; fi; reg_save
      jq -cn --arg w "$REG_WEB" '{ok: true, web: ($w == "1")}' ;;
    adm_winter)
      a=$(jq -r '.mode // ""' <<<"$args")
      case "$a" in
        on|off) printf '%s\n' "$a" >"$BASE_DIR/winter" || { werr "Не удалось сохранить"; return; } ;;
        auto) rm -f "$BASE_DIR/winter" ;;
        *) werr "Неизвестный режим"; return ;;
      esac
      jq -cn --arg w "$(winter_get)" '{ok: true, wint: $w}' ;;
    adm_regmode)
      reg_load; reg_mode_set "$(jq -r '.mode // ""' <<<"$args")" || { werr "Неизвестный режим"; return; }
      jq -cn --arg m "$(reg_mode)" '{ok: true, mode: $m}' ;;
    adm_linkme)
      # «Это мой ящик»: администратор привязывает ящик к своему MAX — открывается почта, панель — по «Админке»
      [[ -z "$wbox" && "$uid" =~ ^[0-9]+$ ]] || { werr "Привязать ящик можно только при входе через MAX"; return; }
      a=$(jq -r '.addr // "" | ascii_downcase' <<<"$args")
      valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
      local lu
      lu=$(mu_line_addr "$a" 2>/dev/null | cut -f1) || lu=""
      [[ -z "$lu" || "$lu" == "$uid" ]] || { werr "Ящик уже привязан к другому человеку в MAX — сначала отвяжите его во вкладке «Люди»"; return; }
      mu_set "$uid" "u$uid" "$a" "${nm:-$(mu_line_addr "$a" 2>/dev/null | cut -f4)}" 0
      notify_info "$(mx_msg "🔗" "Администратор привязал свой ящик" "📮 $(h "$(nolink "$a")") · 👤 $(h "${nm:-$uid}")")" >/dev/null 2>&1 || true
      jq -cn --arg a "$a" '{ok: true, box: $a}' ;;
    adm_invadd)
      # domains — один или несколько: человек сам выберет при регистрации; domain — из старой открытой панели
      a=$(jq -r 'if (.domains | type) == "array" then .domains[:50] | map(strings) | join(",") else .domain // "" end' <<<"$args")
      [[ "${a,,}" != all ]] || a=""
      a=$(inv_doms_in "$a") || { werr "$([[ -n "$a" ]] && echo "Нет такого домена: $a" || echo "Выберите домен")"; return; }
      local ivn ivd
      ivn=$(jq -r '.n // 10 | tonumber? // 10 | floor' <<<"$args"); ivd=$(jq -r '.days // 7 | tonumber? // 7 | floor' <<<"$args")
      (( ivn >= 1 && ivn <= 500 && ivd >= 1 && ivd <= 90 )) || { werr "Человек: 1–500, дней: 1–90"; return; }
      a=$(inv_new "$a" "$ivn" "$ivd")
      jq -cn --arg c "$a" --arg l "$(inv_link "$a")" --arg w "$(web_url)?inv=$a" '{ok: true, code: $c, link: $l, web: $w}' ;;
    adm_invdel)
      a=$(jq -r '.code // ""' <<<"$args")
      [[ "$a" =~ ^j[0-9a-f]{10}$ ]] || { werr "Нет такого приглашения"; return; }
      tsv_del "$INV_FILE" 1 "$a"; jq -cn '{ok: true}' ;;
    adm_unlink)
      a=$(jq -r '.uid // "" | tostring' <<<"$args")
      [[ "$a" =~ ^[0-9]+$ ]] && mu_line "$a" >/dev/null || { werr "Нет такого пользователя"; return; }
      tsv_del "$MU_FILE" 1 "$a"; jq -cn '{ok: true}' ;;
    adm_userdel)
      # Пользователь MAX удаляется вместе со всеми ящиками: основным и привязанными к нему. Подтверждение — вписать адрес
      local ul ub bx nd=0 nf=0 fe=""
      local -a bxs=()
      a=$(jq -r '.uid // "" | tostring' <<<"$args")
      [[ "$a" =~ ^[0-9]+$ ]] && ul=$(mu_line "$a") || { werr "Нет такого пользователя"; return; }
      ub=$(cut -f3 <<<"$ul")
      web_typed_ok userdel "$ub" "$(jq -r '.typed // "" | tostring | gsub("\\s"; "")' <<<"$args")" || { werr "Для подтверждения впишите адрес $ub"; return; }
      mapfile -t bxs < <(printf '%s\n' "$ub"; bl_list "$ub")
      # Сначала проверки, потом удаление: служебный администратор Stalwart и свой ящик не трогаем, и ничего не удаляется наполовину
      for bx in "${bxs[@]}"; do
        [[ -n "$bx" ]] || continue
        [[ "${bx,,}" != "${STALWART_ADMIN_USER,,}" ]] || { werr "Среди ящиков пользователя — служебный администратор Stalwart ($bx), его удалять нельзя. Такого пользователя можно только отвязать"; return; }
        [[ -z "$box" || "${bx,,}" != "${box,,}" ]] || { werr "Это ящик, под которым вы вошли, — удалить его здесь нельзя"; return; }
        [[ -z "$(sh_gid "$bx")" ]] || { werr "$bx — общий ящик: удалите его в разделе «Общие ящики»"; return; }
      done
      for bx in "${bxs[@]}"; do
        [[ -n "$bx" && -n "$(mb_resolve "$bx")" ]] || continue
        if out=$(ASSUME_YES=1 mb_del "$bx" </dev/null 2>&1); then nd=$((nd + 1)); web_epoch_set "$bx" 2>/dev/null || true
        else nf=$((nf + 1)); fe="$bx: $(bot_out 3 <<<"$out" | tr '\n' ' ')"; fi
      done
      (( nf == 0 )) || { werr "Удалено ящиков: $nd, не удалось: $nf ($fe). Пользователь остался — повторите удаление"; return; }
      tsv_del "$MU_FILE" 1 "$a"; bl_forget "$ub" 2>/dev/null || true
      jq -cn --argjson n "$nd" '{ok: true, deleted: $n}' ;;
  esac
}
