# ---- Профиль пользователя: дата рождения, пол, часовой пояс, запасной адрес, фото из MAX ----
# Одна строка на ящик (ключ — адрес): так профиль есть и у тех, кто входит на сайт без MAX.
PROF_FILE="$BASE_DIR/profiles"   # адрес  ДР  пол(m|f)  пояс  запасной  подтверждён  фото(url|upload|none)  фото(файл)  поздравлен(год)  спрошено  создан  цвет(0-359)  обложка
PROF_COLS=13
AV_DIR="$BASE_DIR/hook/app/av"        # фото профиля: страница показывает картинки только со своего адреса
REC_DIR="$BASE_DIR/recovery"     # коды подтверждения запасного адреса и сброса пароля

prof_line() { tsv_get "$PROF_FILE" 1 "${1,,}" 2>/dev/null; }
prof_f() { local l; l=$(prof_line "$1") || return 0; tsv_col "$2" "$l"; }
prof_set() { # АДРЕС КОЛОНКА ЗНАЧЕНИЕ [КОЛОНКА ЗНАЧЕНИЕ…]
  local a="${1,,}" l fd i
  local -a F=()
  shift
  exec {fd}>>"$PROF_FILE.lock"; flock "$fd"
  l=$(prof_line "$a") || l="$a"
  IFS=$'\x1f' read -r -a F <<<"$(tr '\t' '\037' <<<"$l")"
  while (( $# >= 2 )); do
    F[$(( $1 - 1 ))]=$(tr -d '\t\r\n' <<<"$2"); shift 2
  done
  F[0]="$a"
  for (( i = 0; i < PROF_COLS; i++ )); do F[i]="${F[i]:-}"; done
  tsv_set "$PROF_FILE" "$(IFS=$'\t'; printf '%s' "${F[*]:0:PROF_COLS}")"
  exec {fd}>&-
}
prof_del() { # АДРЕС — ящик удалён
  local f
  f=$(prof_f "$1" 8); [[ -z "$f" ]] || rm -f "$AV_DIR/$f"
  tsv_del "$PROF_FILE" 1 "${1,,}"
  rm -f "$REC_DIR/$(rec_key "$1")"
}
prof_readdr() { # СТАРЫЙ НОВЫЙ
  [[ -r "$PROF_FILE" ]] || return 0
  awk -F'\t' -v OFS='\t' -v o="${1,,}" -v n="${2,,}" '$1 == o { $1 = n } { print }' "$PROF_FILE" >"$PROF_FILE.tmp" && mv "$PROF_FILE.tmp" "$PROF_FILE"
  chmod 600 "$PROF_FILE"
}
tz_valid() { # ПОЯС → он же, если такой есть в системе
  [[ "${1:-}" =~ ^(UTC|[A-Z][A-Za-z]+(/[A-Za-z0-9_+-]+){1,2})$ && -f "/usr/share/zoneinfo/$1" ]] && printf '%s' "$1"
}
prof_tz() { tz_valid "$(prof_f "$1" 4)"; }
bday_ok() { # ГГГГ-ММ-ДД, человеку от 5 до 120 лет; --ММ-ДД — без года
  if [[ "${1:-}" =~ ^--([0-9]{2}-[0-9]{2})$ ]]; then [[ "$(date -d "2000-${BASH_REMATCH[1]}" +%m-%d 2>/dev/null)" == "${BASH_REMATCH[1]}" ]]; return; fi
  [[ "${1:-}" =~ ^([0-9]{4})-[0-9]{2}-[0-9]{2}$ ]] || return 1
  [[ "$(date -d "$1" +%F 2>/dev/null)" == "$1" ]] || return 1
  local y; y=$(date +%Y)
  (( 10#${BASH_REMATCH[1]} >= y - 120 && 10#${BASH_REMATCH[1]} <= y - 5 ))
}
# Имя ящика (подпись «От кого»): описание учётной записи в Stalwart
prof_dn() { st_acc_get "$(mb_resolve "$1")" 2>/dev/null | jq -r '.description // ""' 2>/dev/null; }

prof_json() { # АДРЕС [ИМЯ]
  local a="${1,,}" l bd="" sx="" tz="" rc="" ro="" pu="" pf="" ask="" cr="" avc="" cov="" since="" ph=""
  l=$(prof_line "$a") || l="$a"
  IFS=$'\x1f' read -r _ bd sx tz rc ro pu pf _ ask cr avc cov <<<"${l//$'\t'/$'\x1f'}" || true
  since=$(tsv_col 6 "$(mu_line_addr "$a" 2>/dev/null)"); [[ "$since" =~ ^[0-9]+$ ]] || since="$cr"
  [[ -n "$pf" && -s "$AV_DIR/$pf" ]] && ph="av/$pf"
  jq -cn --arg bd "$bd" --arg sx "$sx" --arg tz "$(tz_valid "$tz")" --arg rc "$rc" --arg ro "$ro" --arg ph "$ph" --arg ask "$ask" --arg s "$since" --arg dn "${2:-}" --arg pu "$pu" --arg avc "$avc" --arg cov "$cov" \
    '{bday: $bd, sex: $sx, tz: $tz, rec: $rc, recok: ($ro == "1" and $rc != ""), photo: $ph, asked: ($ask == "1"), since: ($s | tonumber? // 0), dn: $dn,
      phs: (if $ph == "" then (if $pu == "none" then "none" else "" end) elif $pu == "upload" then "own" else "max" end), avc: ($avc | tonumber? // null), cov: $cov}'
}

# Фото профиля MAX: сервер скачивает его к себе (только с адресов MAX)
prof_photo() { # АДРЕС URL
  local a="${1,,}" u="$2" t ext id old lk
  # Одна загрузка на адрес: параллельные запросы не удаляют файлы друг друга
  exec {lk}>>"$BASE_DIR/av-dl.lock" 2>/dev/null || return 0
  flock -n "$lk" || return 0
  [[ "$u" =~ ^https://([a-z0-9.-]+)/ ]] || return 0
  # Своё фото с устройства или «без фото» — фото из MAX его не заменяет
  case "$(prof_f "$a" 7)" in upload|none) return 0 ;; esac
  case "${BASH_REMATCH[1]}" in oneme.ru|*.oneme.ru|max.ru|*.max.ru|*.okcdn.ru|*.mycdn.me) ;; *) return 0 ;; esac
  old=$(prof_f "$a" 8)
  [[ "$(prof_f "$a" 7)" == "$u" && -n "$old" && -s "$AV_DIR/$old" ]] && return 0
  mkdir -p "$AV_DIR"; t=$(mktemp)
  if ! curl -fsSL -m 15 --max-redirs 3 --proto =https --proto-redir =https --max-filesize 2097152 -o "$t" "$u" 2>/dev/null; then rm -f "$t"; return 0; fi
  case "$(head -c 4 "$t" | od -An -tx1 | tr -d ' \n')" in
    ffd8ff*) ext=jpg ;; 89504e47) ext=png ;; 52494646) ext=webp ;; *) rm -f "$t"; return 0 ;;
  esac
  id="$(openssl rand -hex 16).$ext"
  mv -f "$t" "$AV_DIR/$id"; chmod 644 "$AV_DIR/$id"
  [[ -z "$old" ]] || rm -f "$AV_DIR/$old"
  prof_set "$a" 7 "$u" 8 "$id"
}
# Фото всех, у кого оно есть: {адрес: "av/…"}
prof_photos() {
  { [[ -r "$PROF_FILE" ]] && awk -F'\t' '$8 != "" && $1 ~ /@/ { print $1 "\t" $8 }' "$PROF_FILE"; } | while IFS=$'\t' read -r a f; do
    if [[ -s "$AV_DIR/$f" ]]; then printf '%s\tav/%s\n' "$a" "$f"; fi
  done | jq -Rn '[inputs | split("\t") | {(.[0]): .[1]}] | add // {}'
  return 0  # всегда успех: иначе «prof_photos || echo {}» склеит два JSON
}

# ---- Запасной адрес: подтверждение кодом, сброс пароля с сайта ----
rec_key() { printf '%s' "${1,,}" | sha256sum | cut -c1-24; }
rec_mask() { local u="${1%@*}"; printf '%s***@%s' "${u:0:2}" "${1#*@}"; }
# Письмо с самого ящика (подписано его доменом); копия в «Отправленных» не остаётся
rec_mail() { # ЯЩИК КОМУ ТЕМА ТЕКСТ [ВИД [КНОПКА ССЫЛКА [КНОПКА2 ССЫЛКА2]]]
  local id b r ii
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || return 1
  r=$(jm "$(jq -cn --arg i "$id" '[["Identity/get", {accountId: $i}, "0"], ["Mailbox/get", {accountId: $i, properties: ["role"]}, "1"]]')" 2>/dev/null) || return 1
  ii=$(jq -r --arg a "${1,,}" '(.methodResponses[0][1].list // []) | ([.[] | select((.email // "" | ascii_downcase) == $a)] + .)[0].id // empty' <<<"$r")
  b=$(jq -r '[.methodResponses[1][1].list[]? | select(.role == "drafts")][0].id // ([.methodResponses[1][1].list[]? | select(.role == "inbox")][0].id) // empty' <<<"$r")
  [[ -n "$b" ]] || return 1
  if [[ -z "$ii" ]]; then
    ii=$(jm "$(jq -cn --arg i "$id" --arg a "$1" '[["Identity/set", {accountId: $i, create: {n: {email: $a, name: ""}}}, "0"]]')" 2>/dev/null \
      | jq -r '.methodResponses[0][1].created.n.id // empty') || true
    [[ -n "$ii" ]] || return 1
  fi
  jm "$(jq -cn --arg i "$id" --arg b "$b" --arg a "$1" --arg bn "$(brand_name "Почта ${1#*@}")" --arg to "$2" --arg sj "$3" --argjson lb "$(letter_body "${5:-code}" "$3" "$4" "${6:-}" "${7:-}" "${8:-}" "${9:-}")" --arg ii "$ii" '
    [["Email/set", {accountId: $i, create: {e: ({mailboxIds: {($b): true}, keywords: {"$seen": true}, from: [{name: $bn, email: $a}],
       to: [{email: $to}], subject: $sj} + $lb)}}, "0"],
     ["EmailSubmission/set", {accountId: $i, create: {s: {emailId: "#e", identityId: $ii}}, onSuccessDestroyEmail: ["#s"]}, "1"]]')" >/dev/null 2>&1
}
rec_rate() { # ЯЩИК → можно ли отправить ещё один код (не больше 3 в час на ящик и 30 в час всего)
  local now n m
  now=$(date +%s); mkdir -p "$REC_DIR"; chmod 700 "$REC_DIR"
  { [[ -r "$REC_DIR/sent.log" ]] && awk -v t=$(( now - 3600 )) '$1 > t' "$REC_DIR/sent.log"; } >"$REC_DIR/sent.tmp" 2>/dev/null; mv -f "$REC_DIR/sent.tmp" "$REC_DIR/sent.log"
  n=$(grep -c " ${1,,}$" "$REC_DIR/sent.log" 2>/dev/null) || n=0
  m=$(grep -c . "$REC_DIR/sent.log" 2>/dev/null) || m=0
  (( n < 3 && m < 30 )) || return 1
  echo "$now ${1,,}" >>"$REC_DIR/sent.log"
}
rec_code_new() { # ЯЩИК ВИД(v|r) АДРЕС → код
  local c
  c=$(printf '%06d' $(( $(od -An -N4 -tu4 /dev/urandom | tr -d ' ') % 1000000 )))
  mkdir -p "$REC_DIR"; chmod 700 "$REC_DIR"
  printf '%s %s %s 0 %s\n' "$2" "$(printf '%s' "$c" | sha256sum | cut -c1-64)" "$(( $(date +%s) + 900 ))" "$3" >"$REC_DIR/$(rec_key "$1")"
  printf '%s' "$c"
}
rec_code_check() { # ЯЩИК ВИД КОД → 0 и REC_AD (адрес из заявки); иначе REC_MSG
  local f k h exp n ad
  REC_MSG="Код устарел — запросите новый"; REC_AD=""
  f="$REC_DIR/$(rec_key "$1")"
  read -r k h exp n ad <"$f" 2>/dev/null || return 1
  if [[ "$k" != "$2" ]] || (( $(date +%s) > exp )); then rm -f "$f"; return 1; fi
  if [[ "$(printf '%s' "$3" | tr -dc 0-9 | sha256sum | cut -c1-64)" != "$h" ]]; then
    n=$(( n + 1 ))
    if (( n >= 5 )); then rm -f "$f"; REC_MSG="Слишком много ошибок — запросите новый код"
    else printf '%s %s %s %s %s\n' "$k" "$h" "$exp" "$n" "$ad" >"$f"; REC_MSG="Неверный код — осталось попыток: $(( 5 - n ))"; fi
    return 1
  fi
  rm -f "$f"; REC_AD="$ad"
}

# Сайт: «Забыли пароль?» — код на подтверждённый запасной адрес, затем новый пароль
web_forgot() { # ДЕЙСТВИЕ IP ARGS
  local a c ad np out l
  a=$(jq -r '.addr // "" | ascii_downcase | gsub("^\\s+|\\s+$"; "")' <<<"$3")
  valid_email "$a" || { werr "Введите адрес ящика целиком, например ivan@${MAIL_DOMAIN}"; return; }
  (( $(link_fails "ip:$2") < 5 && $(link_fails) < 30 )) || { werr "Слишком много попыток — подождите час"; return; }
  case "$1" in
    wforgot)
      ad=""
      if [[ -n "$(mb_resolve "$a")" && "$a" != "${STALWART_ADMIN_USER,,}" && "$(prof_f "$a" 6)" == "1" ]]; then ad=$(prof_f "$a" 5); fi
      if [[ -n "$ad" ]] && rec_rate "$a"; then
        c=$(rec_code_new "$a" r "$ad")
        rec_mail "$a" "$ad" "Код для нового пароля: $c" "Здравствуйте!

Кто-то — возможно, вы — попросил новый пароль для ящика $a на сайте $MAIL_HOSTNAME.

Код: $c

Он действует 15 минут. Если это были не вы — ничего не делайте: пароль не изменится.
Письмо пришло на этот адрес, потому что он указан запасным в профиле ящика." || true
        printf '%s сброс пароля: код для %s (IP %s)\n' "$(date -Is)" "$a" "$2" >>"$BASE_DIR/web-logins.log"
      fi
      # Одинаковый ответ, есть запасной адрес или нет: так по сайту не узнать, какие ящики существуют
      jq -cn '{ok: true}' ;;
    wreset)
      rec_code_check "$a" r "$(jq -r '.code // ""' <<<"$3")" || { link_fail_add "ip:$2" "$a"; werr "$REC_MSG"; return; }
      ad="$REC_AD"
      np=$(gen_password)
      out=$(MB_PASSWORD="$np" mb_passwd "$a" 2>&1) || { werr "Пароль не изменён — попробуйте позже"; return; }
      printf '%s сброс пароля: %s — новый пароль (IP %s)\n' "$(date -Is)" "$a" "$2" >>"$BASE_DIR/web-logins.log"
      mu_tell "$a" "$(mx_msg "🔑" "Пароль ящика сброшен" "📮 $(h "$(nolink "$a")")" "🌐 С сайта, кодом с запасного адреса $(h "$(rec_mask "$ad")")" "${2:+IP: <code>$(h "$2")</code>}" "" \
        "Если это были не вы — смените пароль в «Мой профиль» и напишите администратору.")"
      notify_info "$(mx_msg "🔑" "Пароль сброшен через запасной адрес" "📮 $(h "$(nolink "$a")")" "🌐 IP: <code>$(h "$2")</code>")"
      l=$(mu_line_addr "$a" 2>/dev/null | cut -f4 | sed 's/^-$//')
      # Со вторым фактором сразу не входим: новый пароль, а вход — с кодом из приложения
      if totp_on "$a"; then jq -cn --arg p "$np" '{password: $p, need2fa: true}'; return; fi
      jq -cn --arg p "$np" --arg b "$a" --arg n "$l" --argjson t "$(if box_is_admin "$a"; then echo "$ADM_WEB_TTL"; else echo 0; fi)" \
        '{password: $p, wl: ({b: $b, n: $n} + (if $t > 0 then {ttl: $t} else {} end))}' ;;
  esac
}

# Действия профиля в мини-приложении
web_profile() { # ДЕЙСТВИЕ ЯЩИК UID ИМЯ ARGS
  local act="$1" box="$2" uid="$3" nm="$4" args="$5" v w c out t ext old
  case "$act" in
    myprof)
      jq -cn --argjson p "$(prof_json "$box" "$(prof_dn "$box")")" '{prof: $p}' ;;
    myprofset)
      if jq -e 'has("bday")' >/dev/null <<<"$args"; then
        v=$(jq -r '.bday // ""' <<<"$args")
        [[ -z "$v" ]] || bday_ok "$v" || { werr "Проверьте дату рождения"; return; }
        prof_set "$box" 2 "$v"
      fi
      if jq -e 'has("sex")' >/dev/null <<<"$args"; then
        v=$(jq -r '.sex // ""' <<<"$args"); [[ "$v" =~ ^(m|f)?$ ]] || v=""
        prof_set "$box" 3 "$v"
      fi
      if jq -e 'has("tz")' >/dev/null <<<"$args"; then
        v=$(jq -r '.tz // ""' <<<"$args")
        [[ -z "$v" ]] || [[ -n "$(tz_valid "$v")" ]] || { werr "Неизвестный часовой пояс"; return; }
        prof_set "$box" 4 "$v"
      fi
      if jq -e 'has("cov")' >/dev/null <<<"$args"; then
        v=$(jq -r '.cov // "" | tostring' <<<"$args")
        [[ "$v" =~ ^(photo|sea|sunset|forest|night|rose|coffee|graphite)?$ ]] || { werr "Такой обложки нет"; return; }
        prof_set "$box" 13 "$v"
      fi
      jq -e '.asked == true' >/dev/null 2>&1 <<<"$args" && prof_set "$box" 10 1
      jq -cn --argjson p "$(prof_json "$box")" '{ok: true, prof: $p}' ;;
    myname)
      v=$(jq -r '.name // "" | gsub("[\\t\\r\\n|<>\"]"; " ") | gsub("^\\s+|\\s+$"; "") | .[0:60]' <<<"$args")
      [[ -n "${v// /}" ]] || { werr "Введите имя"; return; }
      st_cli update account "$(mb_resolve "$box")" --field "description=$v" >/dev/null 2>&1 || { werr "Имя не сохранилось — попробуйте позже"; return; }
      out=$(jm "$(jq -cn --arg i "$(mb_resolve "$box")" '[["Identity/get", {accountId: $i}, "0"]]')" 2>/dev/null) || out='{}'
      w=$(jq -c --arg n "$v" '{update: ([.methodResponses[0][1].list[]? | {key: .id, value: {name: $n}}] | from_entries)}' <<<"$out" 2>/dev/null) || w='{"update":{}}'
      [[ "$w" == '{"update":{}}' ]] || jm "$(jq -cn --arg i "$(mb_resolve "$box")" --argjson s "$w" '[["Identity/set", ({accountId: $i} + $s), "0"]]')" >/dev/null 2>&1 || true
      if mu_line_addr "$box" >/dev/null 2>&1; then
        awk -F'\t' -v OFS='\t' -v a="${box,,}" -v n="$(clean_name "$v")" '$3 == a { $4 = n } { print }' "$MU_FILE" >"$MU_FILE.tmp" && mv "$MU_FILE.tmp" "$MU_FILE"; chmod 600 "$MU_FILE"
      fi
      jq -cn --arg n "$v" '{ok: true, name: $n}' ;;
    myphoto)
      case "$(jq -r '.op // ""' <<<"$args")" in
        set)
          # Фото с устройства: страница сама уменьшает его до 256×256
          t=$(mktemp)
          jq -r '.img // "" | sub("^data:image/[a-z]+;base64,"; "")' <<<"$args" | base64 -d >"$t" 2>/dev/null || true
          v=$(stat -c %s "$t" 2>/dev/null || echo 0)
          (( v > 200 && v <= 150000 )) || { rm -f "$t"; werr "Картинка слишком большая или повреждена — выберите другую"; return; }
          case "$(head -c 4 "$t" | od -An -tx1 | tr -d ' \n')" in
            ffd8ff*) ext=jpg ;; 89504e47) ext=png ;; 52494646) ext=webp ;; *) rm -f "$t"; werr "Подойдёт JPEG, PNG или WebP"; return ;;
          esac
          mkdir -p "$AV_DIR"; w="$(openssl rand -hex 16).$ext"
          mv -f "$t" "$AV_DIR/$w"; chmod 644 "$AV_DIR/$w"
          old=$(prof_f "$box" 8); [[ -z "$old" ]] || rm -f "$AV_DIR/$old"
          prof_set "$box" 7 upload 8 "$w" ;;
        del)
          # Без фото — инициалы; фото из MAX больше не подставляется само
          old=$(prof_f "$box" 8); [[ -z "$old" ]] || rm -f "$AV_DIR/$old"
          prof_set "$box" 7 none 8 "" ;;
        max)
          # Снова брать фото из MAX: подставится при следующем открытии мини-приложения
          old=$(prof_f "$box" 8); [[ -z "$old" ]] || rm -f "$AV_DIR/$old"
          prof_set "$box" 7 "" 8 "" ;;
        color)
          v=$(jq -r '.h // "" | tostring' <<<"$args")
          [[ -z "$v" ]] || { [[ "$v" =~ ^[0-9]{1,3}$ ]] && (( v < 360 )); } || { werr "Неизвестный цвет"; return; }
          prof_set "$box" 12 "$v" ;;
        *) werr "Неизвестное действие"; return ;;
      esac
      jq -cn --argjson p "$(prof_json "$box")" '{ok: true, prof: $p}' ;;
    myrec)
      case "$(jq -r '.op // ""' <<<"$args")" in
        set)
          v=$(jq -r '.email // "" | ascii_downcase | gsub("^\\s+|\\s+$"; "")' <<<"$args")
          valid_email "$v" || { werr "Проверьте адрес"; return; }
          [[ "$v" != "${box,,}" ]] || { werr "Нужен другой адрес — не этот ящик"; return; }
          is_mail_domain "${v#*@}" && { werr "Укажите адрес на другом сервисе — Яндекс, Mail.ru, Gmail: если этот сервер недоступен, письмо всё равно дойдёт"; return; }
          rec_rate "$box" || { werr "Слишком много писем за час — попробуйте позже"; return; }
          c=$(rec_code_new "$box" v "$v")
          rec_mail "$box" "$v" "Код подтверждения: $c" "Здравствуйте!

Этот адрес указали запасным для ящика $box ($MAIL_HOSTNAME).
Если вы забудете пароль, сюда придёт код для нового.

Код подтверждения: $c

Он действует 15 минут. Если вы ничего не указывали — просто удалите письмо." \
            || { werr "Письмо не отправилось — проверьте адрес или попробуйте позже"; return; }
          jq -cn --arg m "$(rec_mask "$v")" '{ok: true, sent: $m}' ;;
        verify)
          rec_code_check "$box" v "$(jq -r '.code // ""' <<<"$args")" || { werr "$REC_MSG"; return; }
          prof_set "$box" 5 "$REC_AD" 6 1
          jq -cn --argjson p "$(prof_json "$box")" '{ok: true, prof: $p}' ;;
        del)
          prof_set "$box" 5 "" 6 ""
          jq -cn --argjson p "$(prof_json "$box")" '{ok: true, prof: $p}' ;;
        *) werr "Неизвестное действие" ;;
      esac ;;
    mystats) web_mystats "$box" ;;
  esac
}

# Письма ящика по дням, до 30 последних: [{d: "24.12", in, out, spam}] — с того дня, как начат учёт
web_mydays() { # АДРЕС
  local b t i
  b=$(cat "$STATS_DIR/bdstart" 2>/dev/null) || b=""
  [[ "$b" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo '[]'; return; }
  t=$(date +%F)
  for i in {29..0}; do echo "$t -$i day"; done | date -f - +%F \
    | awk -v b="$b" -v a="${1,,}" -v dir="$STATS_DIR" '
        $1 >= b { L[++n] = $1; M[substr($1, 1, 7)] = 1 }
        END {
          for (m in M) while ((getline l < (dir "/" m)) > 0) {
            if (substr(l, 1, 3) != "bd:") continue
            split(l, x, " "); split(x[1], k, ":"); if (k[4] == a) s[m "-" k[2] ":" k[3]] += x[2]
          }
          for (i = 1; i <= n; i++) print L[i], s[L[i] ":in"] + 0, s[L[i] ":out"] + 0, s[L[i] ":spam"] + 0
        }' \
    | jq -Rnc '[inputs | split(" ") | {d: (.[0][8:10] + "." + .[0][5:7]), in: (.[1] | tonumber), out: (.[2] | tonumber), spam: (.[3] | tonumber)}]' || echo '[]'
}
# Почта ящика по месяцам: письма пришло, ушло, в спам; размер ящика на начало месяца
web_mystats() { # АДРЕС
  local a="${1,,}" i m f r s mrows=""
  for i in 5 4 3 2 1 0; do
    m=$(date -d "$(date +%Y-%m-15) -$i month" +%Y-%m)
    f="$STATS_DIR/$m"; s=""
    [[ -r "$STATS_DIR/boxes-$m" ]] && s=$(awk -F'\t' -v a="$a" 'tolower($1) == a { print $2; exit }' "$STATS_DIR/boxes-$m")
    if [[ -r "$f" ]]; then
      r=$(awk -v a="$a" '$1 == "in:" a { i += $2 } $1 == "out:" a { o += $2 } $1 == "spam:" a { p += $2 } END { print i + 0, o + 0, p + 0 }' "$f")
    else r="- - -"; fi
    mrows+="$m $r ${s:--}"$'\n'
  done
  jq -Rsc --arg st "$(cat "$STATS_DIR/started" 2>/dev/null)" --argjson dd "$(web_mydays "$a")" '{started: ($st | tonumber? // 0), days: $dd, months: [split("\n")[] | select(length > 0) | split(" ")
    | {m: .[0], in: (.[1] | tonumber? // null), out: (.[2] | tonumber? // null), spam: (.[3] | tonumber? // null), size: (.[4] | tonumber? // null)}]}' <<<"$mrows"
}

# ---- Дни рождения: поздравление в 9 утра по времени человека, администратору — список ----
bday_tick() {
  [[ -s "$PROF_FILE" ]] || return 0
  local a bd sx tz gy y md today hr l chat nm t adm="" week="" now d0 dd i
  while IFS=$'\x1f' read -r a bd sx tz _ _ _ _ gy _; do
    [[ "$bd" =~ ^([0-9]{4}|-)-([0-9]{2}-[0-9]{2})$ ]] || continue
    md="${BASH_REMATCH[2]}"
    read -r y today hr < <(tz_date "$(tz_valid "$tz")" '+%Y %m-%d %H')
    [[ "$md" == 02-29 ]] && ! date -d "$y-02-29" >/dev/null 2>&1 && md=02-28
    [[ "$today" == "$md" && "$gy" != "$y" ]] && (( 10#$hr >= 9 && 10#$hr < 22 )) || continue
    [[ -n "$(mb_resolve "$a")" ]] || continue
    prof_set "$a" 9 "$y"
    l=$(mu_line_addr "$a" 2>/dev/null) || l=""
    nm=$(cut -f4 <<<"$l" | sed 's/^-$//'); [[ -n "$nm" ]] || nm=$(prof_dn "$a")
    nm="${nm%% *}"
    case "$sx" in m) t="Дорогой ${nm:-друг}" ;; f) t="Дорогая ${nm:-подруга}" ;; *) t="${nm:-Здравствуйте}" ;; esac
    chat=$(cut -f2 <<<"$l")
    if [[ "$chat" =~ ^(-?[0-9]+|u[0-9]+)$ ]]; then
      max_send_to "$chat" "$(mx_msg "🎂" "С днём рождения!" "$(h "$t"), поздравляем вас с днём рождения! 🎉" "" \
        "Пусть в этом году приходят только хорошие письма, а спам обходит стороной." "" "<i>Почта $(h "${a#*@}")</i>")" >/dev/null 2>&1 || true
    else
      bday_letter "$a" "$t" || true
    fi
    printf '%s поздравление с днём рождения: %s\n' "$(date -Is)" "$a"
  done < <(tr '\t' '\037' <"$PROF_FILE")
  # Администратору в 9 утра: у кого сегодня, а по понедельникам — на неделю вперёд
  (( 10#$(date +%H) >= 9 )) || return 0
  [[ "$(cat "$BASE_DIR/bday-admin" 2>/dev/null)" != "$(date +%F)" ]] || return 0
  date +%F >"$BASE_DIR/bday-admin"
  now=$(date +%s)
  for i in 0 1 2 3 4 5 6; do
    (( i == 0 )) || [[ "$(date +%u)" == 1 ]] || break
    d0=$(date -d "@$(( now + i * 86400 ))" +%m-%d); dd=$(date -d "@$(( now + i * 86400 ))" '+%d.%m')
    while IFS=$'\t' read -r a bd; do
      [[ "${bd:5}" == "$d0" ]] || continue
      nm=$(mu_line_addr "$a" 2>/dev/null | cut -f4 | sed 's/^-$//')
      t="👤 $(h "${nm:-$a}") · $(h "$(nolink "$a")")"
      [[ "${bd:0:2}" == -- ]] || t+=" · исполняется $(( $(date -d "@$(( now + i * 86400 ))" +%Y) - 10#${bd:0:4} ))"
      if (( i == 0 )); then adm+="$t"$'\n'; else week+="$dd — $t"$'\n'; fi
    done < <(awk -F'\t' '$2 ~ /^([0-9]{4}|-)-[0-9]{2}-[0-9]{2}$/ { print $1 "\t" $2 }' "$PROF_FILE")
  done
  [[ -n "$adm$week" ]] || return 0
  local -a L=()
  [[ -z "$adm" ]] || { L+=("<b>Сегодня</b>"); mapfile -t -O "${#L[@]}" L < <(printf '%s' "$adm"); }
  [[ -z "$week" ]] || { [[ -z "$adm" ]] || L+=(""); L+=("<b>На этой неделе</b>"); mapfile -t -O "${#L[@]}" L < <(printf '%s' "$week"); }
  L+=("" "<i>Пользователей поздравит бот в 9 утра по их времени.</i>")
  notify_info "$(mx_msg "🎂" "Дни рождения" "${L[@]}")"
}
# Поздравление письмом — тем, кто не привязан к MAX
bday_letter() { # АДРЕС ОБРАЩЕНИЕ
  local id b d="${1#*@}"
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || return 1
  b=$(jm_role_box "$id" inbox 2>/dev/null) || return 1
  local tx
  tx="$2, поздравляем вас с днём рождения!

Пусть в этом году приходят только хорошие письма, а спам обходит стороной.

$(brand_name "Почта $d")"
  jm "$(jq -cn --arg i "$id" --arg b "$b" --arg a "$1" --arg d "$d" --arg bn "$(brand_name "Почта $d")" --arg ts "$(date -u +%FT%TZ)" --argjson lb "$(letter_body bday "С днём рождения!" "$tx")" '
    [["Email/set", {accountId: $i, create: {w: ({mailboxIds: {($b): true}, keywords: {}, receivedAt: $ts,
       from: [{name: $bn, email: ("postmaster@" + $d)}], to: [{email: $a}], subject: "🎂 С днём рождения!"} + $lb)}}, "0"]]')" >/dev/null 2>&1
}
