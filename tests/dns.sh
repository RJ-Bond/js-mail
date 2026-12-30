#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2317,SC2329  # переменные и подставные функции используют функции из install.sh
# Записи DNS в панели без сервера и сети: запросы идут одновременно, повторно — из сохранённого,
# «DNS не ответил» не выдаётся за «записи нет». dig подставной.
#   bash tests/dns.sh
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAILS=0 N=0
is() { # ОПИСАНИЕ ОЖИДАЕТСЯ ПОЛУЧЕНО
  N=$(( N + 1 ))
  if [[ "$2" == "$3" ]]; then echo "  ✔ $1"; else echo "  ✖ $1: ожидалось «$2», получено «$3»"; FAILS=$(( FAILS + 1 )); fi
}
command -v jq >/dev/null || { echo "jq не установлен — пропуск"; exit 0; }
fn() { local f; for f in "$@"; do eval "$(sed -n "/^$f() {/,/^}/p" install.sh)"; declare -F "$f" >/dev/null || { echo "  ✖ в install.sh нет функции $f"; exit 1; }; done; }
fn dns_init dnsq dns_prefetch dns_present dns_expect dns_zone_of dns_add domdns_calc web_domdns dns_extra
JS_VERSION=1 MAIL_DOMAIN=main.ru MAIL_HOSTNAME=mail.main.ru NC_DOMAIN="" NPM_DOMAIN="" BASE_DIR="$T" DNS_DIR="$T"
DNS_SERVERS="10.0.0.1 10.0.0.2 10.0.0.3" DNS_LIVE="" DNS_MEMO=""
declare -A DNS_ZONE_CACHE=()
echo zone >"$T/a.ru.zone"
valid_domain() { [[ "$1" == *.* ]]; }; is_mail_domain() { [[ "$1" == a.ru ]]; }; werr() { jq -cn --arg e "$1" '{error: $e}'; }
spf_value() { echo "v=spf1 mx -all"; }; zone_guess() { echo a.ru; }; st_domain_id() { :; }; bimi_url() { :; }
dns_domain_rows() {
  local i
  dns_add 1 MX "$1" "10 $MAIL_HOSTNAME."; dns_add 1 TXT "$1" "v=spf1 mx -all"; dns_add 1 TXT "_dmarc.$1" "v=DMARC1; p=none"
  for i in 1 2 3 4 5 6 7 8; do dns_add 0 CNAME "h$i.$1" "mail.main.ru."; done
}
# Первый сервер недоступен (молчит секунду), остальные отвечают за 0,1 с; QUIET — запросы, на которые не отвечает никто
QUIET="нет"
dig() {
  local x="$*"
  [[ "$x" != *"@10.0.0.1"* ]] || { sleep 1; return 9; }
  sleep 0.1
  [[ "$x" != *"$QUIET"* ]] || return 9
  echo "$x" >>"$T/q"
  case "$x" in
    *"SOA a.ru"*) echo "a.ru. 60 IN SOA ns. h. 1 2 3 4 5" ;;
    *"MX a.ru"*) echo "10 mail.main.ru." ;;
    *"TXT a.ru"*) echo '"v=spf1 mx -all"' ;;
    *"NS a.ru"*) echo "ns1.reg.ru." ;;
    *"CNAME h"*) echo "mail.main.ru." ;;
  esac
}
ms() { local t="${EPOCHREALTIME/[.,]/}"; echo $(( t / 1000 )); }
echo "Записи DNS"
DNS_LIVE=""; t=$(ms); dns_init; t=$(( $(ms) - t ))
is "выбран ответивший сервер, а не молчащий" 1 "$([[ "$DNS_LIVE" == 10.0.0.[23] ]] && echo 1)"
is "молчащий сервер не задерживает" 1 "$(( t < 700 ))"
DNS_LIVE=""; : >"$T/q"; t=$(ms); r=$(web_domdns '{"dom":"a.ru"}'); t=$(( $(ms) - t ))
is "готово и не хватает" "10 1 0 0" "$(jq -r '"\(.ok) \(.need) \(.un) \(.age)"' <<<"$r")"
is "записи верны: MX есть, DMARC нет" "ok miss" "$(jq -r '[.rows[] | select(.t == "MX" or (.full | startswith("_dmarc"))) | .st] | join(" ")' <<<"$r")"
is "серверы зоны" "ns1.reg.ru" "$(jq -r '.ns[0]' <<<"$r")"
is "ни один вопрос не задан дважды" "" "$(grep -v ' NS \. ' "$T/q" | sed 's/ @.*//' | sort | uniq -d)"
is "16 запросов — одновременно, а не по очереди ($t мс)" 1 "$(( t < 1500 ))"
: >"$T/q"; r=$(web_domdns '{"dom":"a.ru","op":"peek"}')
is "повторно — из сохранённого, без DNS" "10 0" "$(jq -r .ok <<<"$r") $(wc -l <"$T/q" | tr -d ' ')"
r=$(web_domdns '{"dom":"a.ru","op":"now"}'); is "«Проверить сейчас» спрашивает DNS" 1 "$(( $(wc -l <"$T/q") > 5 ))"
touch -d '20 minutes ago' "$T/cache/dns/a.ru.json"
t=$(ms); r=$(web_domdns '{"dom":"a.ru"}'); t=$(( $(ms) - t )); is "устаревшее — сразу ($t мс)" 1 "$(( t < 400 && $(jq .age <<<"$r") >= 1200 ))"
for _ in {1..40}; do r=$(web_domdns '{"dom":"a.ru","op":"peek"}'); (( $(jq .age <<<"$r") > 60 )) || break; sleep 0.1; done
is "и обновляется в фоне" 1 "$(( $(jq .age <<<"$r") < 60 ))"
MAIL_HOSTNAME=mx.main.ru; r=$(web_domdns '{"dom":"a.ru","op":"peek"}'); is "сменилось имя сервера — прошлый результат не берётся" "mx.main.ru diff" "$(jq -r '"\(.host) \(.rows[0].st)"' <<<"$r")"
MAIL_HOSTNAME=mail.main.ru; rm -rf "$T/cache"; QUIET="CNAME h3"; r=$(web_domdns '{"dom":"a.ru"}')
is "никто не ответил — отмечено, результат не запомнен" "1 no" "$(jq -r .un <<<"$r") $([[ -e "$T/cache/dns/a.ru.json" ]] && echo yes || echo no)"
is "чужой домен — отказ" "Домен b.ru ещё не подключён к почте" "$(web_domdns '{"dom":"b.ru"}' | jq -r .error)"
n=$(find "${TMPDIR:-/tmp}" -maxdepth 2 -name "+short_*" 2>/dev/null | wc -l); is "временные папки убраны" 0 "$((n))"
echo "Проверок: $N, ошибок: $FAILS"
(( FAILS == 0 ))
