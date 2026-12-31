#!/usr/bin/env bash
# shellcheck disable=SC2154,SC2034  # BASE_DIR и др. приходят из install.sh через eval, часть переменных читают его функции
# Безопасность на установленном сервере: подпись обновлений, сторож системы, правила ящиков, код перед опасным действием,
# вложения, проверка безопасности. Всё созданное убирает за собой; сообщения в MAX не уходят.
#   bash tests/guard.sh АДРЕС_ЯЩИКА [install.sh.sig]
set -uo pipefail
A="${1:?адрес ящика}"; SIG="${2:-}"
eval "$(sed -e '/^main "\$@" <\/dev\/null$/d' -e '/^exit \$?$/d' /opt/js-mail/install.sh)"
set +e +u +o pipefail
load_env >/dev/null 2>&1 || true
FAILS=0 N=0; T=$(mktemp -d); MSG="$T/msg"; : >"$MSG"
notify() { printf '%s\n' "$1" >>"$MSG"; }; mu_tell() { printf 'владельцу: %s\n' "$2" >>"$MSG"; }; max_send() { :; }
is() { N=$(( N + 1 )); if [[ "$2" == "$3" ]]; then echo "  ✔ $1"; else echo "  ✖ $1: «${2:0:300}», ждали «$3»"; FAILS=$(( FAILS + 1 )); fi; }
has() { N=$(( N + 1 )); if grep -qF -- "$2" "$MSG"; then echo "  ✔ $1"; else echo "  ✖ $1: нет «$2» в: $(tr '\n' ' ' <"$MSG" | head -c 500)"; FAILS=$(( FAILS + 1 )); fi; }
W="jsmtwatch"
fin() { userdel -r "$W" >/dev/null 2>&1; rm -f /etc/cron.d/jsmt-watch /etc/cron.d/js-mail-jsmt; rm -rf "${T:?}"; }
trap fin EXIT

echo "Подпись обновлений"
if [[ -s "$SIG" ]]; then
  script_sig_ok /opt/js-mail/install.sh "$SIG"; is "подпись верна" "$?" 0
  cp /opt/js-mail/install.sh "$T/i"; echo "# лишнее" >>"$T/i"; script_sig_ok "$T/i" "$SIG"; is "изменённый файл отвергнут" "$?" 1
fi
head -c 64 /dev/urandom | base64 -w0 >"$T/s"; script_sig_ok /opt/js-mail/install.sh "$T/s"; is "чужая подпись отвергнута" "$?" 1
: >"$T/s"; script_sig_ok /opt/js-mail/install.sh "$T/s"; is "пустая подпись отвергнута" "$?" 1

echo "Сторож сервера"
SYSW_DIR="$T/sw"; SYSW_LOG="$SYSW_DIR/log"; SYSW_SSH="$SYSW_DIR/ssh"
do_sys_watch; is "первый запуск молчит" "$(cat "$MSG")" ""
do_sys_watch; is "без изменений молчит" "$(cat "$MSG")" ""
useradd -m -s /bin/bash "$W"; echo "$W:$(openssl rand -hex 12)" | chpasswd
mkdir -p "/home/$W/.ssh"; ssh-keygen -q -t ed25519 -N '' -C jsmt-key -f "$T/k"; cp "$T/k.pub" "/home/$W/.ssh/authorized_keys"
echo '* * * * * root true' >/etc/cron.d/jsmt-watch
printf '# Создано js-mail\n*/5 * * * * root /usr/local/bin/js-mail health --cron >> /var/log/js-mail-health.log 2>&1\n' >/etc/cron.d/js-mail-jsmt
do_sys_watch
has "новый пользователь" "Новый пользователь системы: $W"; has "задан пароль" "Пользователю $W задан пароль"
has "новый ключ" "Новый ключ SSH у $W: jsmt-key"; has "новое задание" "Новое задание по расписанию: /etc/cron.d/jsmt-watch"
is "своё задание js-mail не тревожит" "$(grep -c js-mail-jsmt "$MSG")" 0
: >"$MSG"; echo '* * * * * root curl example.org' >>/etc/cron.d/js-mail-jsmt; echo '* * * * * root id' >>/etc/cron.d/jsmt-watch
echo "$W:$(openssl rand -hex 12)" | chpasswd; do_sys_watch
has "чужая строка в своём задании" "/etc/cron.d/js-mail-jsmt"; has "изменённое задание" "Изменено задание по расписанию: /etc/cron.d/jsmt-watch"; has "смена пароля" "Сменён пароль пользователя $W"
: >"$MSG"; do_sys_watch; is "второй раз о том же молчит" "$(cat "$MSG")" ""
journalctl() { printf '%s.1 h sshd-session[1]: Accepted password for %s from 203.0.113.7 port 5 ssh2\n' "$(date +%s)" "$W"; }
do_sys_watch; has "вход по SSH с нового адреса" "$W · 203.0.113.7"; : >"$MSG"; do_sys_watch; is "знакомая сеть молчит" "$(cat "$MSG")" ""
unset -f journalctl

echo "Правила ящиков"
MRULE_STATE="$T/ms"; MRULE_JSON="$T/mj"
rule() { jm "$(jq -cn --arg i "$ID" --arg n "$1" --argjson a "$2" '[["x:MailRule/set", {accountId: $i, create: {r: {name: $n, actions: $a}}}, "0"]]')" | jq -r '.methodResponses[0][1].created.r.id'; }
ID=$(mb_resolve "$A"); : >"$MSG"; mrule_watch; is "первый запуск молчит" "$(cat "$MSG")" ""
is "список прочитан" "$(jq -r type "$MRULE_JSON")" array
tr=$(jm "$(jq -cn --arg i "$ID" '[["Mailbox/get", {accountId: $i, properties: ["role"]}, "0"]]')" | jq -r '.methodResponses[0][1].list[] | select(.role == "trash") | .id')
R1=$(rule "jsmt кража" '{"redirect":{"addresses":{"thief@example.org":true},"keepCopy":true}}')
R2=$(rule "jsmt прятки" "{\"moveTo\":{\"$tr\":true}}"); R3=$(rule "jsmt удаление" '{"discard":true}')
R4=$(rule "jsmt свои" "{\"redirect\":{\"addresses\":{\"$A\":true},\"keepCopy\":true}}")
mrule_watch
has "пересылка наружу" "thief@example.org"; has "правило в корзину" "в корзину"; has "правило удаляет" "удаляет"; has "владельцу тоже" "владельцу:"
is "пересылка внутри домена не тревожит" "$(grep -c 'jsmt свои' "$MRULE_JSON")" 0
: >"$MSG"; mrule_watch; is "второй раз молчит" "$(cat "$MSG")" ""
jm "$(jq -cn --arg i "$ID" --arg a "$R1" --arg b "$R2" --arg c "$R3" --arg d "$R4" '[["x:MailRule/set", {accountId: $i, destroy: [$a, $b, $c, $d]}, "0"]]')" >/dev/null
mrule_watch; is "правила убраны — список пуст" "$(jq '[.[] | select(.name | startswith("jsmt"))] | length' "$MRULE_JSON")" 0

echo "Код перед опасным действием"
TOTP_DIR="$T/totp"; STEP2_FILE="$T/s2"; LINK_FAILS="$T/lf"
st() { step2_need "$1" "$2" && echo да || echo нет; }
is "удаление ящика — просит" "$(st adm_mb '{"op":"del"}')" да; is "чужой пароль — просит" "$(st adm_pass '{}')" да
is "квота — нет" "$(st adm_mb '{"op":"quota"}')" нет; is "обзор — нет" "$(st dash '{}')" нет
is "откат — просит" "$(st adm_job '{"job":"selfrollback"}')" да; is "кнопка бота: удаление" "$(st adm_bot '{"p":"do:1:mbdel:a@b.ru"}')" да
is "без второго фактора не спрашиваем" "$(step2_ok "$A" "w:$A:1" "")" ""
SEC=$(head -c 20 /dev/urandom | base32 | tr -d '='); totp_save "$A" "$SEC"$'\t'on$'\t'0$'\t'
is "без кода — просим" "$(step2_ok "$A" "w:$A:1" "" | jq -r '.code2')" true
is "неверный код" "$(step2_ok "$A" "w:$A:1" 000000 | jq -r '.bad')" true
C=$(totp_at "$SEC" $(( $(date +%s) / 30 ))); step2_ok "$A" "w:$A:1" "$C" >/dev/null; is "верный код" "$?" 0
step2_ok "$A" "w:$A:1" "" >/dev/null; is "10 минут не переспрашиваем" "$?" 0
is "другой вход — свой код" "$(step2_ok "$A" "w:$A:2" "" | jq -r '.code2')" true
for i in 1 2 3 4 5; do step2_ok "$A" "w:$A:3" 000000 >/dev/null; done
is "пять ошибок — стоп" "$(step2_ok "$A" "w:$A:3" 000000 | jq -r '.error[0:13]')" "Слишком много"; has "и сообщение" "Пять неверных кодов"

echo "Вложения"
sc() { att_scan "$T/$1" "${2:-$1}" | jq -r '.k + (if .hid then " скрыта" else "" end) + (.n | map(" " + .) | join(""))'; }
echo x >"$T/a.txt"; is "текст" "$(sc a.txt)" ""; is "скрипт" "$(sc a.txt "счёт.pdf.js")" exe; is "макросы" "$(sc a.txt a.docm)" macro
printf 'MZ\x90\x00abc' >"$T/b"; is "программа под видом PDF" "$(sc b "счёт.pdf")" "exe скрыта"
python3 - "$T" <<'PY'
import base64, sys, zipfile
t = sys.argv[1]
with zipfile.ZipFile(t + "/ok.zip", "w") as z: z.writestr("a.txt", "1")
with zipfile.ZipFile(t + "/bad.zip", "w") as z: z.writestr("x/run.exe", "1")
b = bytearray(open(t + "/ok.zip", "rb").read())
i = b.find(b"PK\x01\x02"); b[i + 8] |= 1; b[6] |= 1
open(t + "/enc.zip", "wb").write(b)
PY
is "обычный архив" "$(sc ok.zip)" ""; is "архив с программой" "$(sc bad.zip)" "inner run.exe"; is "архив с паролем" "$(sc enc.zip)" enc
is "битый архив" "$(sc a.txt a.rar)" ""

echo "Проверка безопасности"
SEC_CACHE="$T/sec"; r=$(web_sec '{}')
is "ответ" "$(jq -r '(.items | length > 12) and all(.items[]; .st | IN("ok", "warn", "bad"))' <<<"$r")" true
echo "$r" | jq -r '.items[] | "    \(.st) \(.k): \(.t)"'
is "неизвестный пункт" "$(web_sec '{"op":"fix","k":"nope"}' | jq -r '.error')" "Этот пункт исправляется вручную"
chmod 755 "$BASE_DIR"; chmod 644 "$CLUSTER_ENV"; is "открытый файл с паролями найден" "$(sec_secret_files | grep -c "$CLUSTER_ENV")" 1
sec_fix perm >/dev/null; is "и закрыт" "$(stat -c %a "$CLUSTER_ENV")" 640; chmod 750 "$BASE_DIR"; chmod 600 "$CLUSTER_ENV"
is "защита копий без S3" "$(S3_BUCKET="" web_sec '{"op":"lock"}' | jq -r .conf)" false
echo "Проверок: $N, ошибок: $FAILS"
(( FAILS == 0 ))
