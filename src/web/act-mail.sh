# ---- Действия панели — письма: списки, чтение, папки, отправка, правила, контакты ----
# Вызывается из web_api и берёт оттуда act, args, box, own, role, uid, nm, wbox, nwho, q (переменные вызывающей функции).
# Новое действие: ветка здесь и строка в actions.sh — их сверяет tests/web-acts.sh
# shellcheck disable=SC2128  # args — строка JSON из web_api; массив с тем же именем есть в другой функции
web_act_mail() {
  case "$act" in
    mymails)
      web_mails_rd "$box" "$args" && return
      a=$(jq -r '.pos // 0 | tonumber? // 0 | floor | if . < 0 then 0 else . end' <<<"$args")
      web_mails "$box" "$a" "$(jq -r '.box // ""' <<<"$args")" "$(jq -r '.q // "" | tostring | gsub("[[:cntrl:]]"; " ") | .[0:100]' <<<"$args")" "$(jq -c '.f // {} | if type == "object" then . else {} end' <<<"$args")" ;;
    mymatts) web_mail_atts "$box" "$args" ;;
    mymail) web_mail "$box" "$(jq -r '.id // ""' <<<"$args")" ;;
    mymailact)
      a=$(jq -r '.op // ""' <<<"$args")
      [[ "$a" =~ ^(unread|read|flag|unflag|spam|notspam|restore|del|move)$ ]] || { werr "Неизвестное действие"; return; }
      out=$(mb_mail_act "$box" "$(jq -r '.id // ""' <<<"$args")" "$a" "$(jq -r '.to // ""' <<<"$args")" 2>&1) || { werr "$(bot_out 1 <<<"$out" | sed 's/^[[:space:]]*✖[[:space:]]*//; s/[[:space:]]*$//')"; return; }
      jq -cn --arg m "$out" --arg op "$a" '{ok: true, message: $m, gone: ($op | IN("spam", "notspam", "restore", "del", "move"))}' ;;
    myfolders) wc_get "$box" folders 15 || web_folders "$box" | wc_put "$box" folders ;;
    myclean)
      a=$(jq -r '.role // ""' <<<"$args")
      [[ "$a" == trash || "$a" == junk ]] || { werr "Очистить можно корзину или спам"; return; }
      out=$(mb_clean "$box" "$a" 2>&1) || { werr "$(bot_out 1 <<<"$out" | sed 's/^[[:space:]]*✖[[:space:]]*//; s/[[:space:]]*$//')"; return; }
      jq -cn --arg n "$out" '{ok: true, n: ($n | tonumber? // 0)}' ;;
    mysend)
      local sf="$BASE_DIR/send-$uid" now
      now=$(date +%s)
      if [[ -r "$sf" ]] && (( $(awk -v t=$(( now - 3600 )) '$1 > t' "$sf" | wc -l) >= 40 )); then werr "Слишком много писем за час — подождите немного"; return; fi
      MS_NAME="$nm" MS_UID="$uid" MS_OWN="$(jq -r 'if (.wbox // "") != "" then "b:" + (.wbox | ascii_downcase) else (.uid // "" | tostring) end' <<<"$q")" \
        mb_mail_send "$box" "$args" || { werr "$MS_ERR"; return; }
      # Большие файлы ссылкой хранятся полный срок с момента отправки
      big_extend "$args" "$own" "$uid" "$(jq -r '.at // 0 | tonumber? // 0 | floor' <<<"$args")" || true
      # Письмо из черновика: черновик больше не нужен
      a=$(jq -r '.did // ""' <<<"$args"); [[ -z "$a" ]] || draft_drop "$(mb_resolve "$box")" "$a"
      # Файлы с устройства ушли с письмом — с сервера их можно убрать
      while read -r a; do [[ "$a" =~ ^[a-f0-9]{32}$ ]] && rm -f "$HOOK_DIR/up/$a" "$HOOK_DIR/up/$a.meta"; done < <(jq -r '.up // [] | .[]?.f // empty' <<<"$args")
      { [[ -r "$sf" ]] && awk -v t=$(( now - 3600 )) '$1 > t' "$sf"; echo "$now"; } >"$sf.tmp" && mv -f "$sf.tmp" "$sf"
      if [[ -n "$MS_SCHED" ]]; then jq -cn --arg i "$MS_SCHED" --argjson at "$(jq -r '.at | floor' <<<"$args")" '{ok: true, sched: $i, at: $at}'
      else jq -cn '{ok: true, message: "Письмо отправлено"}'; fi ;;
    mybig) web_big "$args" "$own" "$uid" ;;
    mydraft) MS_OWN="$(jq -r 'if (.wbox // "") != "" then "b:" + (.wbox | ascii_downcase) else (.uid // "" | tostring) end' <<<"$q")" web_draft "$box" "$args" ;;
    myrules) web_rules "$box" ;;
    mybulk) web_bulk "$box" "$args" ;;
    mysnooze) web_snooze "$box" "$args" ;;
    myfpref) web_fpref "$box" "$args" ;;
    mybook) web_book "$box" "$args" ;;
    mysubs) web_subs "$box" ;;
    myrule) web_rule "$box" "$args" ;;
    mycontacts)
      mb_contacts "$box" 2>/dev/null || jq -cn '{list: [], sig: ""}' ;;
    mysched)
      jq -cn --argjson l "$(sched_list "$box")" '{list: $l}' ;;
    myschedx)
      local sx sl
      sx=$(jq -r '.id // ""' <<<"$args"); [[ "$sx" =~ ^[0-9a-f]{1,16}$ ]] || { werr "Нет такого письма"; return; }
      sl=$(sched_take "$sx" "${box,,}") || { werr "Письмо уже отправлено или отменено"; return; }
      if [[ "$(jq -r '.op // ""' <<<"$args")" == now ]]; then
        local src=0; sched_send "$sl" || src=$?
        if (( src == 2 )); then sched_add "$sl"; werr "Почтовый сервер не ответил — письмо уйдёт по расписанию"; return; fi
        (( src == 0 )) || { werr "Не отправилось: $MS_ERR"; return; }
        jq -cn '{ok: true, message: "Письмо отправлено"}'
      else
        jq -cn '{ok: true, message: "Отправка отменена — письмо осталось в «Черновиках»"}'
      fi ;;
    myimport)
      if [[ "$(jq -r '.op // "status"' <<<"$args")" == start ]]; then
        local mf="$BASE_DIR/import-$uid"
        if [[ -r "$mf" ]] && (( $(awk -v t=$(( $(date +%s) - 3600 )) '$1 > t' "$mf" | wc -l) >= 5 )); then werr "Слишком много попыток — подождите час"; return; fi
        echo "$(date +%s)" >>"$mf"
        migrate_web_start "$box" "$uid" "$args" || { werr "$MS_ERR"; return; }
        sleep 1
      fi
      jq -cn --argjson s "$(migrate_web_status "$box")" '{imp: $s}' ;;
    myatt)
      local ai an at as tf
      a=$(jq -r '.id // ""' <<<"$args"); ai=$(jq -r '.n // 0 | tonumber? // 0 | floor' <<<"$args")
      [[ "$a" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || { werr "Нет такого письма"; return; }
      x=$(jm "$(jq -cn --arg i "$(mb_resolve "$box")" --arg e "$a" '[["Email/get", {accountId: $i, ids: [$e], properties: ["attachments"]}, "0"]]')" 2>/dev/null         | jq -c --argjson n "$ai" '[.methodResponses[0][1].list[0].attachments[]? | select(.type != "message/delivery-status")][$n] // empty') || x=""
      [[ -n "$x" ]] || { werr "Вложение не найдено"; return; }
      an=$(jq -r '.name // (if .type == "message/rfc822" then "письмо.eml" else "вложение" end) | gsub("[/\\\r\n]"; "_")' <<<"$x")
      at=$(jq -r '.type // "application/octet-stream"' <<<"$x"); as=$(jq -r '.size // 0' <<<"$x")
      (( as <= 26214400 )) || { werr "Файл больше 25 МБ — откройте его в почтовой программе"; return; }
      [[ "$at" =~ ^[A-Za-z0-9.+/-]{3,100}$ ]] || at="application/octet-stream"
      tf=$(mktemp)
      if ! mb_blob "$(mb_resolve "$box")" "$(jq -r '.blobId' <<<"$x")" "$an" "$at" >"$tf" 2>/dev/null || [[ ! -s "$tf" ]]; then rm -f "$tf"; werr "Не удалось скачать вложение"; return; fi
      local aw; aw=$(att_scan "$tf" "$an"); jq -e 'type == "object"' >/dev/null 2>&1 <<<"$aw" || aw=null
      if [[ "$aw" != null && "$(att_mode)" == block ]]; then rm -f "$tf"; jq -cn --argjson w "$aw" '{error: "Администратор запретил открывать такие вложения: файл может навредить компьютеру", w: $w}'; return; fi
      x=$(web_file_put "$an" "$at" <"$tf"); rm -f "$tf"
      [[ -n "$x" ]] || { werr "Не удалось подготовить файл"; return; }
      jq -cn --arg u "$x" --argjson w "$aw" '{url: $u} + (if $w then {w: $w} else {} end)' ;;
    myfolder)
      a=$(jq -r '.op // ""' <<<"$args")
      [[ "$a" =~ ^(add|ren|del|read|clear|info|back|auto)$ ]] || { werr "Неизвестное действие"; return; }
      if [[ "$a" == info ]]; then web_folder_info "$box" "$(jq -r '.id // ""' <<<"$args")"; return; fi
      if [[ "$a" == back ]]; then web_folder_back "$box" "$args"; return; fi
      if [[ "$a" == auto ]]; then
        x=$(jq -r '.days // 0 | tonumber? // 0 | floor' <<<"$args")
        [[ "$x" =~ ^(0|7|14|30|60|90)$ ]] || { werr "Выберите 7, 14, 30, 60 или 90 дней"; return; }
        ac_set "$box" "$x"
        jq -cn --argjson d "$x" '{ok: true, auto: $d, message: (if $d > 0 then "Письма старше \($d) дн. в «Корзине» и «Спаме» будут удаляться сами" else "Автоочистка выключена" end)}'
        return
      fi
      if [[ "$a" == read || "$a" == clear ]]; then web_folder_bulk "$box" "$a" "$(jq -r '.id // ""' <<<"$args")"; return; fi
      if [[ "$a" == add && -n "$(jq -r '.parent // ""' <<<"$args")" ]]; then web_subfolder "$box" "$(jq -r '.parent' <<<"$args")" "$(jq -r '.name // ""' <<<"$args")"; return; fi
      mb_folder "$box" "$a" "$(jq -r '.id // ""' <<<"$args")" "$(jq -r '.name // ""' <<<"$args")" || { werr "$MS_ERR"; return; }
      jq -cn --arg op "$a" '{ok: true, message: ({add: "Папка создана", ren: "Папка переименована", del: "Папка удалена"}[$op])}' ;;
  esac
}
