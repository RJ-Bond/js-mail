#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2317,SC2329  # переменные и подставные функции используют функции из install.sh
# Защита входа без сервера: ступенчатые баны, тревога о новой стране, метка итога обновления.
# Stalwart и DNS подставные, файлы — во временной папке; сеть и настройки компьютера не трогаются.
#   bash tests/security.sh
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAILS=0 N=0
is() { # ОПИСАНИЕ ОЖИДАЕТСЯ ПОЛУЧЕНО
  N=$(( N + 1 ))
  if [[ "$2" == "$3" ]]; then echo "  ✔ $1"; else echo "  ✖ $1: ожидалось «$2», получено «$3»"; FAILS=$(( FAILS + 1 )); fi
}
# Только нужные функции: сам install.sh не выполняется
fn() { local f; for f in "$@"; do eval "$(sed -n "/^$f() {/,/^}/p" install.sh)"; declare -F "$f" >/dev/null || { echo "  ✖ в install.sh нет функции $f"; exit 1; }; done; }
BASE_DIR="$T" AUTH_BANS="$T/auth-bans" AUTH_IPS="$T/auth-ips" BAN_BASE=1800
KNOWN_LOGINS="$T/known" IP_CC_CACHE="$T/ip-cc" TRUSTED_CC="$T/trusted" PU_MARK="$T/mark"
eval "$(grep -m1 '^ip_net() {' install.sh)"; eval "$(grep -m1 '^cc_trusted() {' install.sh)"
fn auth_ban_tiers ip_country cc_name cc_trust cc_new_for post_update_mark post_update_notice

echo "Ступенчатые баны"
st_has_auth() { return 0; }
ban_tiers_apply() { :; }
st_bl_reload() { echo reload >>"$T/calls"; }
CREATE_RC=0
st_cli() {
  case "$1" in
    query) cat "$T/blocked" ;;
    create) echo "$*" >>"$T/calls"; if (( CREATE_RC )); then CREATE_RC=0; return 1; fi ;;
    *) echo "$*" >>"$T/calls" ;;
  esac
}
# IP [ПРИЧИНА] — Stalwart только что забанил адрес на 30 минут; печатает, на сколько бан стал в итоге
ban() {
  EXP=$(( $(date +%s) + 1800 )); : >"$T/calls"; rm -f "$T/ban-tiers-run"
  jq -cn --arg a "$1" --arg r "${2:-authFailure}" --argjson e "$EXP" '{id: "b1", address: $a, reason: $r, expiresAt: ($e | todateiso8601)}' >"$T/blocked"
  auth_ban_tiers
  DUR=$(awk -F'\t' -v i="$1" '$2 == i { d = $3 } END { print d }' "$AUTH_BANS" 2>/dev/null)
}
# Прошлый бан истёк — чтобы следующий считался новым
expire() { awk -F'\t' -v OFS='\t' '{ $1 -= 700000; $4 -= 700000; print }' "$AUTH_BANS" >"$AUTH_BANS.t" && mv "$AUTH_BANS.t" "$AUTH_BANS"; }
if command -v jq >/dev/null 2>&1; then
  X=203.0.113.5 K=198.51.100.7
  ban $X; is "чужой адрес, первый бан — 30 минут" 1800 "$DUR"
  is "первый бан Stalwart не переписывается" "" "$(cat "$T/calls")"
  rm -f "$T/ban-tiers-run"; auth_ban_tiers; is "тот же бан второй раз не считается" 1 "$(wc -l <"$AUTH_BANS" | tr -d ' ')"
  expire; ban $X; is "чужой адрес, второй бан — сутки" 86400 "$DUR"
  is "срок продлён в Stalwart" 1 "$(grep -c "create blockedip --field address=$X .*expiresAt=$(date -u -d "@$(( EXP - 1800 + 86400 ))" +%Y-%m-%dT%H:%M:%SZ)" "$T/calls")"
  is "список блокировок перечитан" 1 "$(grep -c reload "$T/calls")"
  expire; ban $X; is "чужой адрес, третий бан — неделя" 604800 "$DUR"
  printf '%s\t%s\tci\n' "$K" "$(date -u +%FT%TZ)" >"$AUTH_IPS"
  ban $K; is "знакомый адрес — 15 минут" 900 "$DUR"
  # Прошлые баны знакомого — без сдвига давности всех сразу: дописываем ещё два старых
  O=$(( $(date +%s) - 600000 )); printf '%s\t%s\t900\t%s\n' "$O" "$K" "$O" "$O" "$K" "$O" >>"$AUTH_BANS"; sed -i "s/^\([0-9]*\t$K\t900\t\)[0-9]\{10\}\$/\1$O/" "$AUTH_BANS"
  ban $K; is "знакомый адрес, четвёртый бан — сутки" 86400 "$DUR"
  n=$(wc -l <"$AUTH_BANS"); ban 203.0.113.99 portScanning; is "бан за сканирование портов не трогаем" "$n" "$(wc -l <"$AUTH_BANS")"
  ban 203.0.113.0/24; is "заблокированную сеть не трогаем" "$n" "$(wc -l <"$AUTH_BANS")"
  Y=203.0.113.77; ban $Y; expire; CREATE_RC=1; ban $Y
  is "Stalwart не принял новый срок — прежний бан возвращён" 1 "$(grep -c "create blockedip --field address=$Y .*expiresAt=$(date -u -d "@$EXP" +%Y-%m-%dT%H:%M:%SZ)" "$T/calls")"
else echo "  – jq не установлен — баны не проверены"; fi

echo "Новая страна"
# Подставной DNS: 203.0.113 — DE, 198.51.100 — RU, 192.0.2 — неизвестно
dnsq() {
  echo "$*" >>"$T/dns"
  case "$*" in
    *113.0.203.origin.asn.cymru.com) echo '"64500 | 203.0.113.0/24 | DE | ripencc | 2020-01-01"' ;;
    *100.51.198.origin.asn.cymru.com) echo '"64501 | 198.51.100.0/24 | RU | ripencc | 2020-01-01"' ;;
    *origin6.asn.cymru.com) echo '"64502 | 2001:db8::/32 | NL | ripencc | 2020-01-01"' ;;
  esac
}
: >"$T/dns"
is "страна по адресу" RU "$(ip_country 198.51.100.7)"
is "наружу уходит только сеть, без последнего числа адреса" "+short TXT 0.100.51.198.origin.asn.cymru.com" "$(cat "$T/dns")"
is "второй раз — из сохранённого, без DNS" "RU 1" "$(ip_country 198.51.100.200) $(wc -l <"$T/dns" | tr -d ' ')"
is "неизвестная страна — пусто" "" "$(ip_country 192.0.2.1)"
is "не адрес — пусто" "" "$(ip_country 'a;b')"
if python3 -c '' 2>/dev/null; then
  : >"$T/dns"; is "страна по IPv6" NL "$(ip_country 2001:db8:1:2:3:4:5:6)"
  is "IPv6: наружу уходит только сеть /48" "+short TXT 1.0.0.0.8.b.d.0.1.0.0.2.origin6.asn.cymru.com" "$(cat "$T/dns")"
fi
echo "ci net:198.51.100" >"$KNOWN_LOGINS"
is "вход из новой страны — тревога" DE "$(cc_new_for ci 203.0.113.5)"
is "та же страна ещё раз — без тревоги" "" "$(cc_new_for ci 203.0.113.6)"
is "прежняя страна ящика — без тревоги" "" "$(cc_new_for ci 198.51.100.9)"
is "страна не определилась — без тревоги" "" "$(cc_new_for ci 192.0.2.1)"
printf 'ci2 net:198.51.100\n' >>"$KNOWN_LOGINS"
cc_trust DE; cc_trust DE; is "доверенная страна записана один раз" DE "$(cat "$TRUSTED_CC")"
is "доверенная страна — без тревоги" "" "$(cc_new_for ci2 203.0.113.5)"
cc_trust "../x"; is "неверный код страны не принимается" DE "$(cat "$TRUSTED_CC")"

echo "Итог обновления"
SELF_PATH="$T/install.sh" JS_VERSION=9.9.9
# Как в настоящем скрипте: любая ошибка обрывает работу. Подоболочка отдельно от условия — иначе set -e не действует
( set -Eeuo pipefail; post_update_mark "" ); rc=$?
is "нет прежней версии рядом — донастройка не обрывается" 0 "$rc"
container_running() { return 0; }
systemctl() { return 1; }
st_count() { echo 0; }
h() { printf '%s' "$1"; }
mx_msg() { printf '%s\n' "$@"; }
kb() { :; }; kb_row() { :; }
max_send() { printf '%s\n' "$1" >"$T/sent"; }
back() { sed -i "s/^[0-9]*/$(( $(date +%s) - 100 ))/" "$PU_MARK"; }
rm -f "$T/sent"; post_update_notice; is "раньше 90 секунд итог не уходит" no "$([[ -e "$T/sent" ]] && echo yes || echo no)"
back; post_update_notice; is "прежняя версия неизвестна — итог всё равно приходит" 1 "$(grep -c '<b>9.9.9</b>' "$T/sent" 2>/dev/null)"
rm -f "$T/sent"; echo 'JS_VERSION="9.9.8"' >"$SELF_PATH.bak"
post_update_mark "задания cron"; back; post_update_notice
is "прежняя и новая версия" 1 "$(grep -c '9.9.8 → 9.9.9' "$T/sent" 2>/dev/null)"
is "что не обновилось — в сообщении" 1 "$(grep -c 'задания cron' "$T/sent" 2>/dev/null)"
rm -f "$T/sent"; post_update_notice; is "итог приходит один раз" no "$([[ -e "$T/sent" ]] && echo yes || echo no)"

echo "Проверок: $N, ошибок: $FAILS"
(( FAILS == 0 ))
