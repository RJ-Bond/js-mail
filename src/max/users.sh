# ============================================================================
# Пользователи MAX: свой ящик через бота, заявки, приглашения
# ============================================================================
MU_FILE="$BASE_DIR/max-users"     # uid  чат  адрес  имя  уведомления(0|1)  создан
REG_ENV="$BASE_DIR/selfreg.env"
REG_REQ="$BASE_DIR/reg-requests"  # id  вид(new|link)  uid  чат  адрес  имя  время
INV_FILE="$BASE_DIR/invites"      # код  домены(через пробел)  осталось  действует_до  создан  всего_мест
REG_RESERVED_BASE="admin administrator postmaster abuse hostmaster webmaster root info support noreply no-reply mailer-daemon security dmarc js-mail-test"

reg_load() {
  REG_ON=0; REG_OPEN=0; REG_DOMAINS=""; REG_QUOTA=5; REG_RESERVED=""; REG_WEB=1
  # shellcheck disable=SC1090
  [[ -r "$REG_ENV" ]] && . "$REG_ENV"
  [[ -n "$REG_DOMAINS" ]] || REG_DOMAINS="$MAIL_DOMAIN"
  [[ "$REG_QUOTA" =~ ^[0-9]+$ ]] || REG_QUOTA=5
}
reg_save() { save_env "$REG_ENV" REG_ON REG_OPEN REG_DOMAINS REG_QUOTA REG_RESERVED REG_WEB; }
# Открытая регистрация: не больше стольких ящиков в сутки, дальше — обычные заявки
REG_OPEN_DAY_MAX=20
# Режим: off — только приглашения, req — по заявкам, open — сразу, без подтверждения
reg_mode() { if [[ "$REG_ON" != "1" ]]; then echo off; elif [[ "$REG_OPEN" == "1" ]]; then echo open; else echo req; fi; }
reg_mode_set() { # off|req|open
  case "$1" in
    off) REG_ON=0 ;; req) REG_ON=1; REG_OPEN=0 ;; open) REG_ON=1; REG_OPEN=1 ;; *) return 1 ;;
  esac
  reg_save
}
reg_mode_text() {
  case "$(reg_mode)" in
    open) echo "открыта для всех — ящик сразу, без подтверждения" ;;
    req)  echo "открыта по заявкам — вы подтверждаете" ;;
    *)    echo "закрыта — только по приглашениям" ;;
  esac
}
# Сколько ящиков выдано открытой регистрацией за сегодня
reg_open_today() { local n; n=$(grep -c "^$(date +%F) " "$BASE_DIR/reg-open.log" 2>/dev/null) || true; echo "${n:-0}"; }

# Таблицы через табуляцию; пустых полей не бывает (иначе read сдвинет колонки)
clean_name() { local s="${1//[$'\t\r\n']/ }"; s="${s:0:60}"; printf '%s' "${s:--}"; }
# Без awk: списки короткие, а ищут в них по нескольку раз на каждый запрос панели
tsv_get() { # ФАЙЛ КОЛОНКА ЗНАЧЕНИЕ → строка; нет — код 1
  [[ -r "$1" ]] || return 1
  local l x i
  while IFS= read -r l || [[ -n "$l" ]]; do
    [[ "$l" == *"$3"* ]] || continue
    x="$l"; i=$2
    while (( --i > 0 )); do [[ "$x" == *$'\t'* ]] || { x=""; break; }; x="${x#*$'\t'}"; done
    if [[ "${x%%$'\t'*}" == "$3" ]]; then printf '%s\n' "$l"; return 0; fi
  done <"$1"
  return 1
}
# Колонка строки списка — без запуска cut
tsv_col() { # НОМЕР СТРОКА
  local x="$2" i=$1
  while (( --i > 0 )); do [[ "$x" == *$'\t'* ]] || return 0; x="${x#*$'\t'}"; done
  printf '%s\n' "${x%%$'\t'*}"
}
tsv_del() {
  [[ -r "$1" ]] || return 0
  awk -F'\t' -v c="$2" -v v="$3" '$c != v' "$1" >"$1.tmp" && mv "$1.tmp" "$1"
  chmod 600 "$1"
}
# Когда менялся пароль ящика (для проверки «пароль давно не меняли»)
PASS_TS="$BASE_DIR/pass-ts"
pass_ts_set() { tsv_set "$PASS_TS" "${1,,}"$'\t'"$(date +%s)" 2>/dev/null || true; }
# Администратор потребовал сменить пароль: пока не сменён, на сайте доступна только смена. Адрес<TAB>когда
PASS_MUST="$BASE_DIR/pass-must"
pass_must() { tsv_get "$PASS_MUST" 1 "${1,,}" >/dev/null 2>&1; }
pass_must_set() { if [[ "$2" == 1 ]]; then tsv_set "$PASS_MUST" "${1,,}"$'\t'"$(date +%s)"; else tsv_del "$PASS_MUST" 1 "${1,,}"; fi; }
pass_ts_get() { local l; l=$(tsv_get "$PASS_TS" 1 "${1,,}" 2>/dev/null) || return 0; tsv_col 2 "$l"; }
# Настройки уведомлений о письмах у пользователя MAX: uid, тихие часы, начало письма (1/0), только от
WP_FILE="$BASE_DIR/watch-prefs"
tsv_set() { # ФАЙЛ СТРОКА — заменить строку с тем же ключом (первая колонка)
  local key="${2%%$'\t'*}"
  { [[ -r "$1" ]] && awk -F'\t' -v v="$key" '$1 != v' "$1"; printf '%s\n' "$2"; } >"$1.tmp"
  mv "$1.tmp" "$1"; chmod 600 "$1"
}

mu_line() { tsv_get "$MU_FILE" 1 "$1"; }
mu_line_addr() { tsv_get "$MU_FILE" 3 "${1,,}"; }
mu_addr() { local l; l=$(mu_line "$1") || return 1; tsv_col 3 "$l"; }
mu_set() { tsv_set "$MU_FILE" "$1"$'\t'"$2"$'\t'"${3,,}"$'\t'"$(clean_name "$4")"$'\t'"${5:-0}"$'\t'"$(date +%s)"; }
mu_field_set() { # uid КОЛОНКА ЗНАЧЕНИЕ
  [[ -r "$MU_FILE" ]] || return 1
  awk -F'\t' -v OFS='\t' -v i="$1" -v c="$2" -v v="$3" '$1 == i { $c = v } { print }' "$MU_FILE" >"$MU_FILE.tmp" \
    && mv "$MU_FILE.tmp" "$MU_FILE"
  chmod 600 "$MU_FILE"
}
mu_readdr() { # СТАРЫЙ НОВЫЙ — ящик сменил адрес
  [[ -r "$MU_FILE" ]] || return 0
  awk -F'\t' -v OFS='\t' -v o="${1,,}" -v n="${2,,}" '$3 == o { $3 = n } { print }' "$MU_FILE" >"$MU_FILE.tmp" \
    && mv "$MU_FILE.tmp" "$MU_FILE"
  chmod 600 "$MU_FILE"
}
# Сообщение владельцу ящика в MAX (если ящик привязан)
mu_tell() { # АДРЕС ТЕКСТ [КНОПКИ]
  local l
  l=$(mu_line_addr "$1") || return 0
  max_send_to "$(cut -f2 <<<"$l")" "$2" "${3:-}" >/dev/null 2>&1 || true
}

req_add() { # ВИД UID ЧАТ АДРЕС ИМЯ → id заявки
  local id
  id="$(date +%s)$(( RANDOM % 900 + 100 ))"
  tsv_set "$REG_REQ" "$id"$'\t'"$1"$'\t'"$2"$'\t'"$3"$'\t'"${4,,}"$'\t'"$(clean_name "$5")"$'\t'"$(date +%s)"
  printf '%s' "$id"
}
# Заявки старше недели забываются
req_prune() {
  [[ -r "$REG_REQ" ]] || return 0
  awk -F'\t' -v t=$(( $(date +%s) - 7 * 86400 )) '$7 >= t' "$REG_REQ" >"$REG_REQ.tmp" && mv "$REG_REQ.tmp" "$REG_REQ"
}
# req_count — сколько заявок ждут решения (за последние 7 дней); mu_count — привязано людей в MAX
req_count() {
  [[ -s "$REG_REQ" ]] || { echo 0; return 0; }
  awk -F'\t' -v t=$(( $(date +%s) - 7 * 86400 )) '$7 >= t {n++} END {print n + 0}' "$REG_REQ"
}
mu_count() { if [[ -s "$MU_FILE" ]]; then grep -c . "$MU_FILE"; else echo 0; fi; }
req_of_uid() { tsv_get "$REG_REQ" 3 "$1"; }
req_of_addr() { tsv_get "$REG_REQ" 5 "${1,,}"; }

inv_new() { # "ДОМЕН [ДОМЕН…]" КОЛ-ВО ДНЕЙ → код
  local code
  code="j$(openssl rand -hex 5)"
  tsv_set "$INV_FILE" "$code"$'\t'"${1,,}"$'\t'"$2"$'\t'"$(( $(date +%s) + $3 * 86400 ))"$'\t'"$(date +%s)"$'\t'"$2"
  printf '%s' "$code"
}
inv_valid() { # КОД → строка приглашения, если оно действует
  local l
  [[ "$1" =~ ^j[0-9a-f]{10}$ ]] || return 1
  l=$(tsv_get "$INV_FILE" 1 "$1") || return 1
  awk -F'\t' -v now="$(date +%s)" '$3 > 0 && $4 > now { ok = 1 } END { exit !ok }' <<<"$l" || return 1
  printf '%s' "$l"
}
# Домены приглашения, из которых человек выбирает; отключённые с тех пор не предлагаем
inv_doms() { # КОД → «домен домен»
  local l d out=""
  l=$(inv_valid "$1") || return 1
  for d in $(cut -f2 <<<"$l"); do if is_mail_domain "$d"; then out+=" $d"; fi; done
  [[ -n "$out" ]] && printf '%s' "${out# }"
}
# Проверенный список доменов из ввода («a.ru, b.ru», all — все): без повторов; незнакомый — код 1 и его имя
inv_doms_in() {
  local d out=""
  [[ "${1,,}" != all ]] || { mail_domains | paste -sd' ' -; return 0; }
  for d in $(tr ',;' '  ' <<<"${1,,}" | tr -cd 'a-z0-9. \n-'); do
    is_mail_domain "$d" || { printf '%s' "$d"; return 1; }
    [[ " $out " == *" $d "* ]] || out+="${out:+ }$d"
  done
  [[ -n "$out" ]] && printf '%s' "$out"
}
inv_doms_txt() { printf '@%s' "${1// / / @}"; }   # «@a.ru / @b.ru»
inv_use() {
  [[ -r "$INV_FILE" ]] || return 0
  awk -F'\t' -v OFS='\t' -v c="$1" '$1 == c { $3 = $3 - 1 } { print }' "$INV_FILE" >"$INV_FILE.tmp" && mv "$INV_FILE.tmp" "$INV_FILE"
  chmod 600 "$INV_FILE"
}
inv_prune() {
  [[ -r "$INV_FILE" ]] || return 0
  awk -F'\t' -v now="$(date +%s)" '$3 > 0 && $4 > now' "$INV_FILE" >"$INV_FILE.tmp" && mv "$INV_FILE.tmp" "$INV_FILE"
}
# Ник бота для ссылок max.ru/<ник> (запоминается)
bot_username() {
  local f="$BASE_DIR/bot-username" u=""
  [[ -s "$f" ]] && u=$(<"$f")
  if [[ -z "$u" ]] && max_configured; then
    u=$(bot_api GET /me | jq -r '.username // empty' 2>/dev/null)
    [[ -z "$u" ]] || echo "$u" >"$f"
  fi
  printf '%s' "$u"
}
inv_link() { local u; u=$(bot_username); [[ -n "$u" ]] && printf 'https://max.ru/%s?start=%s' "$u" "$1"; }
# Приглашение, по которому человек пришёл в бота, — и для чата, и для человека: мини-приложение знает только user_id
bot_inv_mark() { # UID ЧАТ КОД
  local f="$BASE_DIR/bot-inv-"
  echo "$3" >"$f$2"
  [[ ! "$1" =~ ^[0-9]+$ ]] || cp -p "$f$2" "${f}u$1"
}
# Приглашение чата или человека («u<user_id>»), действует сутки
bot_inv_code() {
  local f="$BASE_DIR/bot-inv-$1" c
  [[ -r "$f" ]] && (( $(date +%s) - $(stat -c %Y "$f") < 86400 )) || return 1
  c=$(<"$f")
  inv_valid "$c" >/dev/null || { rm -f "$f"; return 1; }
  printf '%s' "$c"
}

# Адрес занят: ящик или чей-то псевдоним
addr_taken() {
  local a="${1,,}" did
  [[ -n "$(mb_resolve "$a")" ]] && return 0
  did=$(st_domain_id "${a#*@}")
  [[ -n "$did" ]] || return 1
  st_acc_list aliases \
    | jq -e --arg n "${a%@*}" --arg d "$did" 'select(any(.aliases // {} | .[]; .name == $n and .domainId == $d))' >/dev/null 2>&1
}

# reg_problem ИМЯ ДОМЕН — почему такой ящик выдать нельзя (пусто — можно)
reg_problem() {
  local l="${1,,}" d="${2,,}" w
  if [[ ! "$l" =~ ^[a-z0-9]([a-z0-9._-]*[a-z0-9])?$ ]]; then echo "имя ящика — латинские буквы, цифры, точка, дефис и подчёркивание"; return; fi
  if (( ${#l} < 2 || ${#l} > 40 )); then echo "имя ящика — от 2 до 40 символов"; return; fi
  for w in $REG_RESERVED_BASE $REG_RESERVED; do
    if [[ "$l" == "${w,,}" ]]; then echo "имя «$l» служебное — выберите другое"; return; fi
  done
  if ! is_mail_domain "$d"; then echo "домен $d не подключён"; return; fi
  if addr_taken "$l@$d" || req_of_addr "$l@$d" >/dev/null; then echo "адрес $l@$d уже занят — выберите другое имя"; return; fi
}

# reg_create UID ЧАТ АДРЕС ИМЯ — создать ящик и привязать к человеку; печатает пароль
# (при ошибке — её текст и код 1)
reg_create() {
  local pass out
  pass=$(gen_password)
  if ! out=$(MB_PASSWORD="$pass" MB_QUOTA_GB="${RC_QUOTA:-$(domq_def "${3#*@}")}" mb_add "$3" "$4" 2>&1); then
    strip_ansi <<<"$out" | grep -v '^[[:space:]]*$' | tail -n 3
    return 1
  fi
  mu_set "$1" "$2" "$3" "$4" 0
  printf '%s' "$pass"
}

reg_creds_text() { # АДРЕС ПАРОЛЬ
  local -a L=("📮 Логин: <code>$(h "$1")</code>" "🔐 Пароль: <code>$(h "$2")</code>" ""
    "<b>Что дальше</b>"
    "1️⃣ «📲 Настроить почту» — пошагово для телефона и компьютера"
    "2️⃣ «📮 Мой ящик» → «📩 Письма в MAX» — новые письма будут приходить сюда")
  if wm_ready; then L+=("3️⃣ $(h "$(wm_hint)")"); fi
  L+=("" "🔒 Сохраните пароль в надёжном месте и удалите это сообщение.")
  mx_msg "🎉" "Ваш почтовый ящик готов" "${L[@]}"
}
reg_creds_kb() {
  local -a r=("$(kb_row "📲 Настроить почту|u/help" "📮 Мой ящик|u/home")")
  if [[ "${WEB_MAXAPP:-0}" == "1" ]] && web_on && [[ -n "$(bot_username)" ]]; then r+=("$(kb_row "📊 Открыть приложение|@app")"); fi
  kb "${r[@]}"
}

# Латиница из имени: «Иван Петров» → «Ivan Petrov»
translit() {
  sed -e 's/щ/sch/g; s/Щ/Sch/g; s/ж/zh/g; s/Ж/Zh/g; s/ч/ch/g; s/Ч/Ch/g; s/ш/sh/g; s/Ш/Sh/g; s/ю/yu/g; s/Ю/Yu/g; s/я/ya/g; s/Я/Ya/g; s/х/kh/g; s/Х/Kh/g; s/ц/ts/g; s/Ц/Ts/g' \
      -e 's/а/a/g; s/А/A/g; s/б/b/g; s/Б/B/g; s/в/v/g; s/В/V/g; s/г/g/g; s/Г/G/g; s/д/d/g; s/Д/D/g; s/е/e/g; s/Е/E/g; s/ё/e/g; s/Ё/E/g; s/з/z/g; s/З/Z/g' \
      -e 's/и/i/g; s/И/I/g; s/й/y/g; s/Й/Y/g; s/к/k/g; s/К/K/g; s/л/l/g; s/Л/L/g; s/м/m/g; s/М/M/g; s/н/n/g; s/Н/N/g; s/о/o/g; s/О/O/g; s/п/p/g; s/П/P/g' \
      -e 's/р/r/g; s/Р/R/g; s/с/s/g; s/С/S/g; s/т/t/g; s/Т/T/g; s/у/u/g; s/У/U/g; s/ф/f/g; s/Ф/F/g; s/ъ//g; s/Ъ//g; s/ы/y/g; s/Ы/Y/g; s/ь//g; s/Ь//g; s/э/e/g; s/Э/E/g' <<<"$1"
}
# reg_suggest ИМЯ ДОМЕН — до 3 свободных имён ящика из имени человека, по строке
reg_suggest() {
  local t w1="" w2="" c n=0
  local -a cand=()
  t=$(translit "$1" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9\n' ' ')
  read -r w1 w2 _ <<<"$t" || true
  [[ -n "$w1" ]] || return 0
  if [[ -n "$w2" ]]; then cand=("$w1.$w2" "${w1:0:1}.$w2" "$w1$w2" "$w2.$w1" "$w1.${w2:0:1}")
  else cand=("$w1" "$w1.mail" "$w1.$(date +%y)"); fi
  for c in "${cand[@]}"; do
    (( n < 3 )) || break
    [[ -z "$(reg_problem "$c" "$2")" ]] || continue
    printf '%s\n' "$c"; n=$(( n + 1 ))
  done
}

# reg_alt ИМЯ_ЯЩИКА ДОМЕН — до трёх свободных вариантов, если имя занято: ivan.petrov → i.petrov, ivan.petrov2…
reg_alt() {
  local c n=0 y; y=$(date +%y)
  for c in $(reg_suggest "$1" "$2") "$1$y" "$1.mail" "$1.$y" "${1}2" "${1}3"; do
    (( n < 3 )) || break
    [[ "$c" != "$1" && -z "$(reg_problem "$c" "$2")" ]] || continue
    printf '%s\n' "$c"; n=$(( n + 1 ))
  done | awk '!s[$0]++'
}

# reg_apply UID ЧАТ ИМЯ_ЯЩИКА ДОМЕН ИМЯ [КОД_ПРИГЛАШЕНИЯ] — ящик сразу (приглашение, открытая
# регистрация) или заявка администратору. Итог: RA_ST new|req|err, RA_ADDR, RA_PASS, RA_MSG
reg_apply() {
  local uid="$1" chat="$2" login="${3,,}" dom="${4,,}" name="${5//|/ }" code="${6:-}" prob l id
  RA_ST=err; RA_ADDR="$login@$dom"; RA_PASS=""; RA_MSG=""
  reg_load
  l=$(mu_addr "$uid" 2>/dev/null || true)
  [[ -z "$l" ]] || { RA_MSG="У вас уже есть ящик: $l"; return 1; }
  prob=$(reg_problem "$login" "$dom")
  [[ -z "$prob" ]] || { RA_MSG="${prob^}"; return 1; }
  if [[ -n "$code" ]]; then
    l=$(inv_doms "$code") && [[ " $l " == *" $dom "* ]] || { RA_MSG="Приглашение больше не действует — попросите у администратора новую ссылку"; return 1; }
    RA_PASS=$(reg_create "$uid" "$chat" "$RA_ADDR" "$name") || { RA_MSG="Ящик не создан: $RA_PASS"; RA_PASS=""; return 1; }
    inv_use "$code"; rm -f "$BASE_DIR/bot-inv-$chat" "$BASE_DIR/bot-inv-u$uid"
    notify_info "$(mx_msg "🆕" "Ящик по приглашению" "📮 $(h "$(nolink "$RA_ADDR")") · 👤 $(h "$name")")"
    RA_ST=new; return 0
  fi
  [[ "$REG_ON" == "1" ]] || { RA_MSG="Регистрация закрыта — попросите у администратора приглашение"; return 1; }
  ! req_of_uid "$uid" >/dev/null || { RA_MSG="Заявка уже отправлена — дождитесь решения администратора"; return 1; }
  [[ " ${REG_DOMAINS:-$MAIL_DOMAIN} " == *" $dom "* ]] || { RA_MSG="В домене $dom ящики не выдаются"; return 1; }
  if [[ "$REG_OPEN" == "1" ]] && (( $(reg_open_today) < REG_OPEN_DAY_MAX )); then
    RA_PASS=$(reg_create "$uid" "$chat" "$RA_ADDR" "$name") || { RA_MSG="Ящик не создан: $RA_PASS"; RA_PASS=""; return 1; }
    printf '%s %s %s\n' "$(date +%F)" "$uid" "$RA_ADDR" >>"$BASE_DIR/reg-open.log"
    notify_info "$(mx_msg "🆕" "Ящик через открытую регистрацию" "📮 $(h "$(nolink "$RA_ADDR")") · 👤 $(h "$name")")"
    RA_ST=new; return 0
  fi
  [[ "$REG_OPEN" != "1" ]] || notify_info "$(mx_msg "⚠️" "Открытая регистрация: за сутки уже $REG_OPEN_DAY_MAX ящиков" "Следующие — заявками на ваше подтверждение.")"
  id=$(req_add new "$uid" "$chat" "$RA_ADDR" "$name")
  reg_notify_admins "$id" new "$RA_ADDR" "$name" "$uid"
  RA_ST=req
}
# Один ящик — один пользователь. link_problem UID АДРЕС → текст, почему ящик нельзя привязать
# (пусто — можно): нет такого, уже зарегистрирован за другим, на него ждёт чужая заявка
link_problem() {
  local uid="$1" ad="${2,,}" l
  valid_email "$ad" || { echo "Это не похоже на адрес почты"; return; }
  if [[ -z "$(mb_resolve "$ad")" || "$ad" == "${STALWART_ADMIN_USER,,}" ]]; then echo "Такого ящика на этом сервере нет"; return; fi
  if l=$(mu_line_addr "$ad") && [[ "$(cut -f1 <<<"$l")" != "$uid" ]]; then
    echo "Ящик $ad уже зарегистрирован за другим пользователем. Если это ваш ящик — напишите администратору"; return; fi
  if l=$(req_of_addr "$ad") && [[ "$(cut -f3 <<<"$l")" != "$uid" ]]; then
    echo "На ящик $ad уже подана заявка другим пользователем — дождитесь решения администратора"; return; fi
  if l=$(mu_addr "$uid" 2>/dev/null) && [[ -n "$l" ]]; then echo "У вас уже есть ящик: $l"; return; fi
}

# mb_pass_ok АДРЕС ПАРОЛЬ — пароль подходит к ящику (вход в почтовый сервер от имени ящика)
mb_pass_ok() {
  local code
  [[ -n "$2" && ${#2} -le 200 ]] || return 1
  code=$(printf 'user = %s\n' "$(curl_cfg_q "${1,,}:$2")" \
    | docker exec -i stalwart-mail curl -s -m 20 -o /dev/null -w '%{http_code}' -K - http://stalwart-mail:8080/jmap/session 2>/dev/null)
  [[ "$code" == "200" ]]
}

# Неверные пароли при привязке: не больше 5 в час на человека и 30 в час всего — подбор не пройдёт,
# а почтовый сервер не заблокирует сам себя за неудачные входы
LINK_FAILS="$BASE_DIR/link-fails"
link_fails() { # [UID] → сколько неудач за час
  [[ -r "$LINK_FAILS" ]] || { echo 0; return; }
  awk -v t=$(( $(date +%s) - 3600 )) -v u="${1:-}" '$1 >= t && (u == "" || $2 == u) {n++} END {print n + 0}' "$LINK_FAILS"
}
link_fail_add() {
  [[ -r "$LINK_FAILS" ]] && awk -v t=$(( $(date +%s) - 3600 )) '$1 >= t' "$LINK_FAILS" >"$LINK_FAILS.tmp" && mv "$LINK_FAILS.tmp" "$LINK_FAILS"
  printf '%s %s %s\n' "$(date +%s)" "$1" "${2,,}" >>"$LINK_FAILS"; chmod 600 "$LINK_FAILS"
}

# reg_link_pass UID ЧАТ АДРЕС ПАРОЛЬ ИМЯ — привязать свой ящик, подтвердив паролем; RA_ST link|err, RA_MSG
reg_link_pass() {
  local uid="$1" chat="$2" ad="${3,,}" pw="$4" nm="$5" prob left l
  RA_ST=err; RA_ADDR="$ad"; RA_MSG=""
  prob=$(link_problem "$uid" "$ad"); [[ -z "$prob" ]] || { RA_MSG="$prob"; return 1; }
  if (( $(link_fails "$uid") >= 5 || $(link_fails) >= 30 )); then
    RA_MSG="Слишком много неверных паролей — попробуйте через час или попросите администратора"; return 1; fi
  if ! mb_pass_ok "$ad" "$pw"; then
    link_fail_add "$uid" "$ad"
    left=$(( 5 - $(link_fails "$uid") ))
    if (( left > 0 )); then RA_MSG="Пароль не подошёл. Осталось попыток: $left"
    else RA_MSG="Пароль не подошёл. Попытки закончились — попробуйте через час или попросите администратора"; fi
    (( $(link_fails "$uid") != 3 )) || notify_info "$(mx_msg "⚠️" "Подбор пароля к ящику?" "📮 $(h "$(nolink "$ad")") · 👤 $(h "$nm") · <code>$uid</code>" "Три неверных пароля подряд при привязке ящика.")"
    return 1
  fi
  # заявка этого человека на тот же ящик больше не нужна
  if l=$(req_of_uid "$uid") && [[ "$(cut -f5 <<<"$l")" == "$ad" ]]; then tsv_del "$REG_REQ" 1 "$(cut -f1 <<<"$l")"; fi
  mu_set "$uid" "$chat" "$ad" "$nm" 0
  notify_info "$(mx_msg "🔗" "Ящик привязан по паролю" "📮 $(h "$(nolink "$ad")") · 👤 $(h "$nm") · <code>$uid</code>")"
  RA_ST="link"
}

# reg_link_apply UID ЧАТ АДРЕС ИМЯ — запрос администратору привязать ящик (если пароль забыт); RA_ST req|err, RA_MSG
reg_link_apply() {
  local uid="$1" chat="$2" ad="${3,,}" nm="$4" id prob
  RA_ST=err; RA_ADDR="$ad"; RA_MSG=""
  prob=$(link_problem "$uid" "$ad"); [[ -z "$prob" ]] || { RA_MSG="$prob"; return 1; }
  ! req_of_uid "$uid" >/dev/null || { RA_MSG="Заявка уже отправлена — дождитесь решения администратора"; return 1; }
  id=$(req_add link "$uid" "$chat" "$ad" "$nm")
  reg_notify_admins "$id" link "$ad" "$nm" "$uid"
  RA_ST=req
}
# Экран «Шаг 2 из 2»: проверить адрес и имя; выбор запоминается до нажатия «Создать»
reg_confirm() { # ЧАТ АДРЕС ИМЯ
  local chat="$1" ad="$2" nm="${3//|/ }" how btn q=""
  printf '%s|%s|%s\n' "$ad" "$(clean_name "$nm")" "$(date +%s)" >"$BASE_DIR/bot-regp-$chat"
  reg_load
  if bot_inv_code "$chat" >/dev/null || [[ "$(reg_mode)" == open ]]; then how="⚡ Ящик создастся сразу — логин и пароль придут сюда."; btn="✅ Создать ящик"
  else how="⏳ Заявку подтвердит администратор — логин и пароль придут сюда."; btn="📨 Отправить заявку"; fi
  local dq; dq=$(domq_def "${ad#*@}")
  [[ "$dq" =~ ^[1-9] ]] && q="💽 Размер ящика: $dq ГБ"
  scr "$(mx_msg "✅" "Шаг 2 из 2 · Всё верно?" "📮 <b>$(h "$(nolink "$ad")")</b>" "👤 $(h "${nm:-без имени}") — так будут подписаны письма" ${q:+"$q"} "" "$how")" \
    "$(kb "$(kb_row "$btn|u/regok:$ad")" "$(kb_row "✏️ Другое имя|u/regd:${ad#*@}" "✖ Отмена|u/home")")"
}

