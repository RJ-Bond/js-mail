# ---- Пароли приложений -------------------------------------------------------
# Отдельный пароль для каждой почтовой программы: потерянный телефон отключается
# одним паролем, основной пароль ящика менять не нужно.
ap_list_json() {
  jm "$(jq -cn --arg a "$1" '[["x:AppPassword/query", {accountId: $a}, "0"],
      ["x:AppPassword/get", {accountId: $a, "#ids": {resultOf: "0", name: "x:AppPassword/query", path: "/ids"}}, "1"]]')" \
    | jr 1 | jq -c '.list | sort_by(.createdAt)'
}

ap_show() {
  local addr="$1" list="$2"
  if jq -e 'length == 0' >/dev/null <<<"$list"; then
    kv "🔑" "Пароли приложений" "нет — программы входят с основным паролем ящика"
    return 0
  fi
  printf '   %s🔑 Пароли приложений %s%s\n' "$C_B" "$addr" "$C_0"
  jq -r 'to_entries[] | "\(.key + 1)\t\(.value.description // "без названия")\t\(.value.createdAt // "" | .[8:10] + "." + .[5:7] + "." + .[0:4])"' <<<"$list" \
    | while IFS=$'\t' read -r n d c; do
        printf '   %3s) %s%*s %sсоздан %s%s\n' "$n" "$d" "$(( ${#d} < 32 ? 32 - ${#d} : 0 ))" '' "$C_D" "$c" "$C_0"
      done
}

# mb_apppass АДРЕС [list | add [название] | del <номер>]
mb_apppass() {
  local addr="${1:-}" act="${2:-}" arg="${3:-}" id list out sec pid n
  mb_ask_addr addr "js-mail mailbox apppass <ящик> [list | add <название> | del <номер>]"
  mb_need_stalwart
  id=$(mb_find "$addr")
  list=$(ap_list_json "$id") || die "Stalwart не вернул пароли приложений."
  if [[ -z "$act" ]]; then
    ap_show "$addr" "$list"
    has_tty || return 0
    ask act "a — добавить пароль, d — удалить, Enter — назад" ""
    case "$act" in a|A|ф|Ф) act=add ;; d|D|в|В) act=del ;; *) return 0 ;; esac
  fi
  case "$act" in
    list|ls) ap_show "$addr" "$list" ;;
    add|new)
      if [[ -z "$arg" ]]; then
        has_tty || die "Укажите название: js-mail mailbox apppass $addr add \"Телефон\""
        ask arg "Для какой программы или устройства (например, Телефон Ивана)" "Почтовая программа"
      fi
      out=$(jm "$(jq -cn --arg a "$id" --arg d "$arg" '[["x:AppPassword/set", {accountId: $a, create: {p: {description: $d}}}, "0"]]')") \
        || die "Stalwart не создал пароль (у ящика не больше 5 паролей приложений; лишние удалите)."
      sec=$(jq -r '.methodResponses[0][1].created.p.secret // empty' <<<"$out")
      [[ -n "$sec" ]] || die "Stalwart не вернул пароль."
      ok "Пароль приложения «$arg» для $addr создан."
      kv "👤" "Логин" "$addr"
      kv "🔐" "Пароль" "$sec"
      note "Он показывается только сейчас: вставьте его в программу вместо основного пароля ящика."
      note "IMAP $MAIL_HOSTNAME:993 SSL/TLS · SMTP $MAIL_HOSTNAME:465 SSL/TLS"
      note "Отключить устройство: js-mail mailbox apppass $addr del <номер> — основной пароль менять не нужно." ;;
    del|rm|delete)
      if [[ -z "$arg" ]]; then
        ap_show "$addr" "$list"
        jq -e 'length > 0' >/dev/null <<<"$list" || return 0
        has_tty || die "Укажите номер: js-mail mailbox apppass $addr del <номер>"
        ask arg "Номер пароля для удаления (Enter — отмена)" ""
        [[ -n "$arg" ]] || return 0
      fi
      [[ "$arg" =~ ^[0-9]+$ ]] || die "Номер — цифра из списка: js-mail mailbox apppass $addr"
      n=$(jq 'length' <<<"$list")
      (( arg >= 1 && arg <= n )) || die "Нет пароля с номером $arg (всего: $n)."
      pid=$(jq -r --argjson i "$(( arg - 1 ))" '.[$i].id' <<<"$list")
      jm "$(jq -cn --arg a "$id" --arg p "$pid" '[["x:AppPassword/set", {accountId: $a, destroy: [$p]}, "0"]]')" >/dev/null \
        || die "Stalwart не удалил пароль."
      ok "Пароль «$(jq -r --argjson i "$(( arg - 1 ))" '.[$i].description // ""' <<<"$list")» удалён: с ним больше не войти." ;;
    *) die "Использование: js-mail mailbox apppass <ящик> [list | add <название> | del <номер>]" ;;
  esac
}

