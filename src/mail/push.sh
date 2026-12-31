# ---- Уведомления в браузере и на телефоне (Web Push): подписки, очередь, новые письма ------
# Подписка — файл hook/push-subs/<отпечаток>.json. Один браузер — одна подписка, но у неё два получателя:
#   adm — уведомления администратора (лента «Уведомления»), box — письма этого ящика.
# Сообщение (push-out) адресовано: «adm» или «b:ящик»; hook.js отдаёт его только таким подпискам.
PUSH_STATE="$BASE_DIR/push-watch"
# HOOK_DIR задаётся позже (bot/webhook.sh), поэтому путь — от BASE_DIR
PUSH_DIR="$BASE_DIR/hook/push-subs"
push_any() { compgen -G "$PUSH_DIR/*.json" >/dev/null; }
# Убрать подписку; имя — ровно 32 шестнадцатеричных знака, иначе ничего не делаем
push_rm() { # ОТПЕЧАТОК
  [[ "${1:-}" =~ ^[a-f0-9]{32}$ ]] || return 1
  rm -f "${PUSH_DIR:?}/${1:?}.json"
}
push_save() { # ОТПЕЧАТОК JSON
  [[ "${1:-}" =~ ^[a-f0-9]{32}$ ]] || return 1
  ( umask 077; printf '%s\n' "$2" >"$PUSH_DIR/$1.tmp" ) && mv -f "$PUSH_DIR/$1.tmp" "$PUSH_DIR/$1.json"
}

# КОМУ(adm|b:ящик) ЗАГОЛОВОК ТЕКСТ ССЫЛКА [тихо 1] [МЕТКА]
push_put() {
  local f
  push_any || return 0
  mkdir -p "$HOOK_DIR/push-out"
  f="$HOOK_DIR/push-out/$(date +%s%N)-$RANDOM.json"
  ( umask 077
    jq -cn --arg to "$1" --arg h "$2" --arg t "$3" --arg u "$4" --arg q "${5:-}" --arg g "${6:-}" --arg s "mailto:postmaster@${MAIL_DOMAIN:-localhost}" \
      '{to: $to, title: $h, body: $t, url: $u, sub: $s} + (if $q == "1" then {quiet: true} else {} end) + (if $g != "" then {tag: $g} else {} end)' >"$f.tmp" && mv -f "$f.tmp" "$f" )
}

# Подписать или отписать браузер. op: st — включено ли, sub, unsub, all (выход из почты: обе роли сразу)
push_sub() { # ARGS{op, sub} РОЛЬ(adm|box) UID ЯЩИК ВРЕМЯ_ВХОДА
  local op ep h cur='{}' new
  op=$(jq -r '.op // "st"' <<<"$1"); ep=$(jq -r '.sub.endpoint // ""' <<<"$1" 2>/dev/null)
  [[ "$ep" =~ ^https://[A-Za-z0-9.-]+/[^[:space:]]{1,900}$ ]] || { werr "Браузер не дал адрес для уведомлений"; return; }
  mkdir -p "$PUSH_DIR"
  h=$(printf '%s' "$ep" | sha256sum | cut -c1-32)
  # Подписки прежних версий — только администраторские, без поля adm. Другой человек в том же браузере начинает с чистой
  [[ ! -s "$PUSH_DIR/$h.json" ]] \
    || cur=$(jq -c --arg u "$3" 'if type != "object" or (.uid // "") != $u then {} elif has("adm") then . else . + {adm: true} end' "$PUSH_DIR/$h.json" 2>/dev/null) || cur='{}'
  case "$op" in
    st) jq -cn --argjson c "$cur" --arg k "$2" --arg b "${4,,}" '{on: (if $k == "adm" then ($c.adm == true) else (($c.box // "") != "" and $c.box == $b) end)}'; return ;;
    sub)
      jq -e '(.sub.keys.p256dh // "" | test("^[A-Za-z0-9_-]{80,100}=*$")) and (.sub.keys.auth // "" | test("^[A-Za-z0-9_-]{16,40}=*$"))' >/dev/null 2>&1 <<<"$1" \
        || { werr "Браузер не дал ключи для уведомлений"; return; }
      new=$(jq -c --argjson c "$cur" --arg k "$2" --arg u "$3" --arg b "${4,,}" --arg i "${5:-0}" --arg n "$(date +%s)" \
        '{endpoint: .sub.endpoint, keys: {p256dh: .sub.keys.p256dh, auth: .sub.keys.auth}, uid: $u, ts: ($n | tonumber), iat: ($i | tonumber? // 0),
          adm: ($k == "adm" or $c.adm == true), box: (if $k == "box" then $b else ($c.box // "") end)}' <<<"$1") || { werr "Не удалось включить уведомления"; return; }
      push_save "$h" "$new" || { werr "Не удалось включить уведомления"; return; }
      # Не больше десяти устройств на ящик: самые старые забываются
      if [[ "$2" == box ]]; then
        while read -r h; do push_box_off "$h"; done < <(push_list | awk -F'\t' -v b="${4,,}" '$1 == b { print $4 "\t" $5 }' | sort -rn | tail -n +11 | cut -f2)
      fi
      jq -cn '{ok: true, message: "Уведомления включены на этом устройстве"}' ;;
    unsub|all)
      new=$(jq -c --arg k "$2" --arg o "$op" '(if $o == "all" then {} elif $k == "adm" then .adm = false else .box = "" end) | select(.adm == true or (.box // "") != "")' <<<"$cur" 2>/dev/null) || new=""
      if [[ -n "$new" ]]; then push_save "$h" "$new"; else push_rm "$h"; fi
      # left — браузеру ещё нужна подписка для второй роли: отписываться от службы нельзя
      jq -cn --arg l "$new" '{ok: true, left: ($l != ""), message: "Уведомления на этом устройстве выключены"}' ;;
    *) werr "Неизвестное действие" ;;
  esac
}
# Подписки на письма: «ящик uid время_входа время_подписки отпечаток»
push_list() {
  local f h
  for f in "$PUSH_DIR"/*.json; do
    [[ -s "$f" ]] || continue
    h="${f##*/}"; h="${h%.json}"
    jq -r --arg h "$h" 'select(type == "object" and (.box // "") != "") | [.box, .uid, (.iat // 0), (.ts // 0), $h] | map(tostring) | join("\t")' "$f" 2>/dev/null || true
  done
}
# Снять с подписки роль «письма»; второй роли нет — подписка удаляется
push_box_off() { # ОТПЕЧАТОК
  local t
  [[ "${1:-}" =~ ^[a-f0-9]{32}$ ]] || return 0
  t=$(jq -c '.box = "" | select(.adm == true)' "$PUSH_DIR/$1.json" 2>/dev/null) || t=""
  if [[ -n "$t" ]]; then push_save "$1" "$t"; else push_rm "$1"; fi
}
# Ящик удалён или все входы сброшены — уведомления о его письмах никому не уходят
push_box_drop() { # ЯЩИК
  local b h
  push_any || return 0
  while IFS=$'\t' read -r b _ _ _ h; do [[ "$b" != "${1,,}" ]] || push_box_off "$h"; done < <(push_list)
}

# Раз в минуту (служба панели): новые письма во «Входящих» подписанных ящиков. Тихие часы, «только от людей» и
# «только от» — те же, что для уведомлений в MAX
push_tick() {
  local b u iat h id box last rows rt from subj prev fe mid blk wq wpv wfr wpp qz n s t now
  local -A pusr=()
  push_any && st_has_auth && container_running stalwart-mail || return 0
  while IFS=$'\t' read -r b u iat _ h; do
    # Вход сброшен (пароль сменили, «выйти везде») или ящик отвязан от пользователя MAX — подписка больше не действует
    if (( iat > 0 )); then web_sess_live "$b" "$iat" || { push_box_off "$h"; continue; }
    elif [[ "$(mu_addr "$u" 2>/dev/null)" != "$b" ]]; then push_box_off "$h"; continue; fi
    pusr[$b]="$u"
  done < <(push_list)
  touch "$PUSH_STATE"
  now=$(command date -u +%Y-%m-%dT%H:%M:%SZ)
  for b in "${!pusr[@]}"; do
    id=""; box=""; last=""
    read -r _ id box last < <(awk -v a="$b" '$1 == a' "$PUSH_STATE") || true
    if [[ -z "$id" || -z "$box" ]]; then
      id=$(mb_resolve "$b"); [[ -n "$id" ]] || continue
      box=$(jm_role_box "$id" inbox 2>/dev/null) || continue
      [[ -n "$box" ]] || continue
      last="$now"
    fi
    rows=$(mailwatch_new "$id" "$box" "$last") || continue
    wq=""; wpv=1; wfr=""; wpp=""
    IFS=$'\x1f' read -r _ wq wpv wfr _ wpp _ < <(tsv_get "$WP_FILE" 1 "${pusr[$b]}" 2>/dev/null | tr '\t' '\037'; echo) || true
    qz=""; if quiet_now || quiet_in "$wq" "$(prof_tz "$b")"; then qz=1; fi
    n=0
    while IFS=$'\x1f' read -r rt from subj prev fe mid blk; do
      [[ -n "$rt" ]] || continue
      last=$(command date -u -d "$rt + 1 second" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo "$rt")
      t="${from%% <*}"; t="${t:-$fe}"
      if dsn_is "$fe" "$subj"; then t="Письмо не доставлено"
      else
        wp_from_ok "$fe" "$wfr" || continue
        [[ "$wpp" != 1 || "$blk" != 1 ]] || continue
      fi
      n=$(( n + 1 )); (( n <= 5 )) || continue
      s="${subj:-(без темы)}"; [[ "$wpv" == 0 || -z "$prev" ]] || s+=$'\n'"${prev:0:140}"
      push_put "b:$b" "$t" "$s" "/js-mail-app/?m=$mid" "$qz" "m-$mid"
    done <<<"$rows"
    (( n <= 5 )) || push_put "b:$b" "Ещё новых писем: $(( n - 5 ))" "$b" "/js-mail-app/" "$qz" "more"
    { awk -v a="$b" '$1 != a' "$PUSH_STATE"; printf '%s %s %s %s\n' "$b" "$id" "$box" "$last"; } >"$PUSH_STATE.tmp" && mv -f "$PUSH_STATE.tmp" "$PUSH_STATE"
  done
  # Отписанные ящики забываем: подпишутся снова — начнём с того момента, а не со старых писем
  while read -r b s; do [[ -z "$b" || -z "${pusr[$b]:-}" ]] || printf '%s %s\n' "$b" "$s"; done <"$PUSH_STATE" >"$PUSH_STATE.tmp" && mv -f "$PUSH_STATE.tmp" "$PUSH_STATE"
}
