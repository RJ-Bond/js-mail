#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2329,SC1090
# Быстрые замены программ в службе панели: дают то же, что настоящие date, awk и обычный путь запроса к почте
cd "$(dirname "$0")/.." || exit 1
n=0; bad=0
eq() { n=$(( n + 1 )); [[ "$2" == "$3" ]] || { bad=$(( bad + 1 )); echo "✖ $1: «$2», ждали «$3»"; }; }
source <(sed -n '/^web_date() {/,/^}/p' src/web/api.sh)
source <(sed -n '/^tsv_get() {/,/^}/p;/^tsv_col() {/,/^}/p' src/max/users.sh)
source <(sed -n '/^ym_ago() {/,/^}/p' src/web/site.sh)
source <(sed -n "/^JQ_FROMFIX='/,/^}/p;/^jm_answer() {/,/^}/p;/^jm_from() {/,/^}/p" src/mail/mailbox.sh)
for z in "" UTC Europe/Moscow America/New_York Asia/Kolkata; do
  if [[ -n "$z" ]]; then export TZ="$z"; else unset TZ; fi
  for t in 0 1 951782399 951782400 1709164800 1711846800 1735689599 1798261782 4102444800; do
    for f in +%s -Is +%F +%FT%TZ +%d.%m "+%Y-%m-%d %H:%M:%S" +%H:%M +%Y%m%d; do
      eq "date -d @$t $f ($z)" "$(web_date -d "@$t" "$f")" "$(command date -d "@$t" "$f")"
      eq "date -u -d @$t $f ($z)" "$(web_date -u -d "@$t" "$f")" "$(command date -u -d "@$t" "$f")"
    done
    i=$(command date -u -d "@$t" +%FT%TZ); eq "ISO $i" "$(web_date -d "$i" +%s)" "$t"; eq "ISO доли $i" "$(web_date -d "${i%Z}.123456789Z" +%s)" "$t"
  done
  # Чего быстрый путь не умеет — отдаёт настоящей date
  for a in "yesterday" "2026-02-28 +1 day" "2026-12-26 07:00"; do eq "date -d $a" "$(web_date -d "$a" +%F)" "$(command date -d "$a" +%F)"; done
  eq "сутки вперёд" "$(web_date -u -d '+7 day' +%F)" "$(command date -u -d '+7 day' +%F)"; eq "назад" "$(web_date -u -d '-14 day' +%F)" "$(command date -u -d '-14 day' +%F)"
  eq "месяц словом" "$(web_date -d @0 +%b)" "$(command date -d @0 +%b)"
  ym_ago 0; eq "этот месяц" "$YM" "$(command date +%Y-%m)"; ym_ago 1; eq "прошлый месяц" "$YM" "$(command date -d "$(command date +%Y-%m-15) -1 month" +%Y-%m)"; ym_ago 12; eq "год назад" "$YM" "$(command date -d "$(command date +%Y-%m-15) -12 month" +%Y-%m)"
done
unset TZ
web_date -d "чушь" +%s >/dev/null 2>&1; eq "неверная дата — ошибка" "$?" 1
f=$(mktemp); trap 'rm -f "$f"' EXIT
printf 'a\t1\tX y\n\t2\t\nab\t\ta\nc*\t3\tпо-русски\nпоследняя\tбез перевода' >"$f"
for q in "1 a" "3 a" "1 ab" "1 b" "1 c*" "1 " "2 2" "1 последняя" "9 a"; do
  c="${q%% *}"; v="${q#* }"
  eq "tsv_get $q" "$(tsv_get "$f" "$c" "$v"; echo "=$?")" "$(awk -F'\t' -v c="$c" -v v="$v" '$c "" == v "" && c <= NF { print; f = 1; exit } END { exit !f }' "$f"; echo "=$?")"
done
tsv_get /нет 1 a; eq "tsv_get без файла" "$?" 1
for c in 1 2 3 4; do eq "tsv_col $c" "$(tsv_col "$c" $'а б\t\tв')" "$(printf 'а б\t\tв\n' | cut -f"$c")"; done
# jm: что уходит в Stalwart и как понимается ответ
JMAP_USING='["u"]' ST_ADDR_FILE=/dev/null; SENT=$(mktemp); trap 'rm -f "$f" "$SENT"' EXIT
st_jmap() { printf '%s' "$1" >"$SENT"; printf '%s' "$ANS"; }
jm_big() { echo BIG; }
ANS='{"methodResponses":[["Email/get",{"list":[]},"0"]]}'
eq "обычный ответ" "$(jm '[["Mailbox/get",{"a":1},"0"]]')" "$ANS"; eq "запрос" "$(<"$SENT")" '{"using":["u"],"methodCalls":[["Mailbox/get",{"a":1},"0"]]}'
jm '[["Email/get",{"properties":["from","subject"]},"0"]]' >/dev/null; eq "имя как в письме" "$(jq -c '.methodCalls[0][1].properties | sort' "$SENT")" '["from","header:From:asRaw","subject"]'
jm '[["Email/get",{"properties":["id","from"]},"0"]]' >/dev/null; eq "имя, другой порядок" "$(jq -c '.methodCalls[0][1].properties | sort' "$SENT")" '["from","header:From:asRaw","id"]'
eq "больше 16 вызовов" "$(jm "$(jq -cn '[range(17) | ["Core/echo", {}, "\(.)"]]')")" BIG
ANS='{"methodResponses":[["error",{"type":"notFound","description":"нет"},"0"]]}'; eq "ошибка вызова" "$(jm '[["X",{},"0"]]' 2>&1; echo "=$?")" $'JMAP: notFound: нет\n=1'
ANS='{"methodResponses":[["Email/set",{"notUpdated":{"a":{"type":"forbidden"}}},"0"]]}'; jm '[["X",{},"0"]]' >/dev/null 2>&1; eq "не изменено — ошибка" "$?" 1
ANS='{"type":"about:blank","detail":"Forbidden"}'; jm '[["X",{},"0"]]' >/dev/null 2>&1; eq "отказ — ошибка" "$?" 1
ANS=''; jm '[["X",{},"0"]]' >/dev/null 2>&1; eq "пустой ответ — ошибка" "$?" 1
ANS='{"methodResponses":[["Email/get",{"list":[{"subject":"[\"error\" \"notCreated\":{"}]},"0"]]}'; eq "похожее в тексте письма — не ошибка" "$(jm '[["X",{},"0"]]' 2>&1)" "$ANS"
echo "Проверок: $n, ошибок: $bad"
(( bad == 0 ))
