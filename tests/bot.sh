#!/usr/bin/env bash
# shellcheck disable=SC2154,SC2034  # BASE_DIR, MAX_* и др. приходят из install.sh через eval и читаются им же
# Проверка бота MAX на установленном сервере — для CI. Сеть MAX подменена: всё, что бот
# отправил бы, записывается в журнал, а события приходят так же, как от MAX (bot_handle).
#   bash tests/bot.sh АДРЕС_ЯЩИКА
set -uo pipefail
A="${1:?адрес ящика}"
eval "$(sed -e '/^main "\$@" <\/dev\/null$/d' -e '/^exit \$?$/d' /opt/js-mail/install.sh)"
set +e +u +o pipefail
load_env >/dev/null 2>&1 || true
# Подставной MAX: запросы — в журнал, ответы — как у настоящего API
LOG=$(mktemp); FAILS=0; N=0
max_api() { printf '%s %s %s\n' "$1" "$2" "${3:-}" >>"$LOG"; printf '{"success":true,"message":{"body":{"mid":"mid.test"}}}'; }
max_post() { printf 'POST /messages?%s %s\n' "$(max_dest "$1")" "$2" >>"$LOG"; }
save_notify() { :; }   # настройки сервера тест не меняет
ADM=4242 CH=-4242 USR=4343 UCH=-4343
MAX_ADMINS="$ADM" MAX_CHAT_ID="$CH" MAX_CHATS="" MAX_BOT_TOKEN="test"
trap 'rm -f "$LOG" ; [[ -f "$BOT_LANG_FILE" ]] && tsv_del "$BOT_LANG_FILE" 1 "$USR"; rm -f "$BASE_DIR/bot-asked-$UCH" "$BASE_DIR/bot-panel-$CH" "$BASE_DIR/bot-panel-$UCH" "$BASE_DIR/bot-inv-$UCH" "$BASE_DIR/bot-inv-u$USR"; tsv_del "$INV_FILE" 1 "${IC:-}"' EXIT
msg() { # UID ЧАТ ТЕКСТ
  jq -cn --argjson u "$1" --argjson c "$2" --arg t "$3" \
    '{update_type: "message_created", message: {sender: {user_id: $u, name: "Тест"}, recipient: {chat_id: $c, chat_type: "dialog"}, body: {mid: "m.in", text: $t}}}'
}
btn() { # UID ЧАТ PAYLOAD
  jq -cn --argjson u "$1" --argjson c "$2" --arg p "$3" \
    '{update_type: "message_callback", callback: {callback_id: "cb.test", payload: $p, user: {user_id: $u, name: "Тест"}}, message: {recipient: {chat_id: $c, chat_type: "dialog"}, body: {mid: "m.bot"}}}'
}
run() { : >"$LOG"; bot_handle "$1" >/dev/null 2>&1; cat "$LOG"; }
check() { # ОПИСАНИЕ ШАБЛОН ВЫВОД [!]
  N=$(( N + 1 ))
  if grep -qE -- "$2" <<<"$3"; then echo "  ✔ $1"; else echo "  ✖ $1: $(head -c 400 <<<"$3")"; FAILS=$(( FAILS + 1 )); fi
}
nocheck() { # ОПИСАНИЕ ШАБЛОН ВЫВОД — шаблона быть не должно
  N=$(( N + 1 ))
  if grep -qE -- "$2" <<<"$3"; then echo "  ✖ $1: $(grep -oE -- ".{0,80}$2.{0,80}" <<<"$3" | head -n 1)"; FAILS=$(( FAILS + 1 )); else echo "  ✔ $1"; fi
}
echo "Бот MAX (подставная сеть), ящик $A"

r=$(run "$(msg "$ADM" "$CH" "меню")")
check "администратору — панель" "Панель|панель" "$r"
check "в панели есть кнопки" '"inline_keyboard"' "$r"
r=$(run "$(btn "$ADM" "$CH" "e/boxes")")
check "кнопка «Ящики» — список с ящиком" "$(sed 's/[.]/[.․]/g' <<<"${A%@*}")" "$r"
r=$(run "$(btn "$ADM" "$CH" "e/mb:$A")")
check "карточка ящика: кнопки пароля и удаления" 'mbpass|mbdel' "$r"
r=$(run "$(btn "$ADM" "$CH" "e/ask:mbdel:$A")")
check "удаление — сначала вопрос" 'Удалить ящик' "$r"
check "в вопросе — кнопка подтверждения" "e/do:[0-9]+:mbdel:$A" "$r"
check "ящик после вопроса цел" "$A" "$(mb_resolve "$A" >/dev/null && echo "$A")"
for p in e/menu e/updates e/users e/domains e/spam e/sec:server; do
  r=$(run "$(btn "$ADM" "$CH" "$p")")
  check "экран $p открывается" '"(text|message)"' "$r"
  nocheck "экран $p без ошибок bash" 'command not found|unbound variable|syntax error' "$r"
done

# Чужой человек: кнопки администратора — отказ, сообщение — запрос доступа
r=$(run "$(btn "$USR" "$UCH" "e/boxes")")
check "чужому — «Только для администратора»" 'Только для администратора' "$r"
nocheck "чужому список ящиков не показан" "$(sed 's/[.]/[.․]/g' <<<"$A")" "$r"
r=$(run "$(msg "$USR" "$UCH" "привет")")
check "незнакомцу — экран пользователя или запрос доступа" '"text"' "$r"
r=$(run "$(btn "$USR" "$UCH" "u/home")")
check "пользовательская кнопка отвечает" '"(text|message|notification)"' "$r"
nocheck "пользователю без ящика не видна чужая почта" "$(sed 's/[.]/[.․]/g' <<<"$A")" "$r"
# Английский: /en — экраны пользователю по-английски, кнопки те же; /ru — обратно
r=$(run "$(msg "$USR" "$UCH" "/en")")
check "/en — экран по-английски" 'I already have a mailbox|How to set up mail' "$r"
nocheck "/en — без русских кнопок главного экрана" 'У меня уже есть ящик' "$r"
check "/en — кнопка вернуть русский" 'u/lang:ru' "$r"
r=$(run "$(btn "$USR" "$UCH" "u/lang:ru")")
check "кнопка «Русский» — снова по-русски" 'У меня уже есть ящик' "$r"
r=$(run "$(msg "$ADM" "$CH" "меню")")
nocheck "администратору панель не переводится" 'I already have|My mailbox' "$r"
# Подтверждение входа на сайт чужим кодом — отказ без падения
r=$(run "$(btn "$USR" "$UCH" "wlok:0123456789abcdef")")
nocheck "вход на сайт с несуществующим кодом не падает" 'command not found|unbound variable' "$r"

# Приглашение на два домена: бот и мини-приложение предлагают оба, даже если в общей регистрации домен один или она закрыта
D1=$(mail_domains | head -n 1); D2=second.example
eval "_$(declare -f is_mail_domain)"; is_mail_domain() { [[ "$1" == "$D2" ]] || _is_mail_domain "$@"; }
eval "_$(declare -f reg_load)"; reg_load() { _reg_load; REG_DOMAINS="$D1"; REG_ON=0; }
rm -f "$BASE_DIR/bot-inv-$UCH" "$BASE_DIR/bot-inv-u$USR"
r=$(web_reg regmeta "$USR" "Иван Петров" '{}'); check "без приглашения регистрация закрыта" '"mode":"off".*"inv":null' "$r"
IC=$(inv_new "$D1 $D2" 2 7)
r=$(run "$(jq -cn --argjson u "$USR" --argjson c "$UCH" --arg p "$IC" '{update_type: "bot_started", chat_id: $c, user: {user_id: $u, name: "Иван"}, payload: $p}')")
check "бот: приглашение на оба домена" "second" "$r"
r=$(web_reg regmeta "$USR" "Иван Петров" '{}')
check "мини-приложение: оба домена приглашения, ящик сразу" "\"mode\":\"open\",\"domains\":\\[\"$D1\",\"$D2\"\\].*\"left\":2" "$r"
r=$(web_reg regsug "$USR" "Иван Петров" "{\"dom\":\"$D2\"}"); nocheck "мини-приложение: второй домен можно выбрать" '"error"' "$r"
r=$(web_reg regmeta "$USR" "Иван Петров" '{"pv":true}'); check "просмотр администратора — без приглашения" '"inv":null' "$r"
r=$(reg_create() { echo "pw-$3"; }; reg_prof() { :; }; bot_send() { :; }; notify_info() { :; }; mu_addr() { return 1; }; addr_taken() { return 1; }
  web_reg regdo "$USR" "Иван Петров" "{\"login\":\"ivan.petrov\",\"dom\":\"$D2\",\"name\":\"Иван\"}")
check "мини-приложение: ящик во втором домене создаётся" "\"st\":\"new\",\"addr\":\"ivan.petrov@$D2\"" "$r"
check "место в приглашении занято" "^1$" "$(tsv_get "$INV_FILE" 1 "$IC" | cut -f3)"

echo "Итого: $N проверок, ошибок: $FAILS"
(( FAILS == 0 ))
