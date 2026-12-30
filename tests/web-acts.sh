#!/usr/bin/env bash
# Таблица действий панели (src/web/actions.sh) и их код (act-*.sh) не расходятся:
# у каждого действия есть ветка в своём разделе, у каждой ветки — строка с правами, «чужих» прав нет.
#   bash tests/web-acts.sh
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
n=0 bad=0
is() { n=$(( n + 1 )); [[ "$2" == "$3" ]] || { bad=$(( bad + 1 )); echo "✖ $1: «$2», ждали «$3»"; }; }
# shellcheck source=/dev/null
source src/web/actions.sh
is "строк в таблице столько же, сколько действий (нет повторов)" "$(grep -cE '^  \[[a-z]' src/web/actions.sh)" "${#WEB_ACT[@]}"
code=$(for f in src/web/act-*.sh; do
  g="${f##*/act-}"; g="${g%.sh}"
  grep -qxF "web_act_$g() {" "$f" || echo "нет-функции:$g $g"
  grep -oE '^    [a-z0-9_|]+\)' "$f" | tr -d ' )' | tr '|' '\n' | sed "s/\$/ $g/"
done | sort)
is "у действия две ветки" "$(cut -d' ' -f1 <<<"$code" | uniq -d)" ""
tab=$(for a in "${!WEB_ACT[@]}"; do web_act_info "$a"; [[ "${WEB_A[2]}" == - ]] || echo "$a ${WEB_A[2]}"; done | sort)
is "таблица и ветки расходятся" "$(comm -3 <(echo "$code") <(echo "$tab") | tr -d '\t' | paste -sd';')" ""
for a in "${!WEB_ACT[@]}"; do
  web_act_info "$a"
  is "$a: описание" "$([[ "${WEB_A[0]}" =~ ^(self|any|box|admin)$ && "${WEB_A[1]}" =~ ^(read|write)$ && "${WEB_A[3]:-quiet}" == quiet ]] && echo ok)" ok
  [[ "$a" != adm_* ]] || is "$a: только администратору" "${WEB_A[0]}" admin
done
for a in dash boxes box box_more; do web_act_info "$a"; is "$a: только администратору" "${WEB_A[0]}" admin; done
web_act_ro dash; is "dash читает" "$?" 0; web_act_ro mysend; is "mysend меняет" "$?" 1
for a in "" "@" "*" 'a]' "$(printf 'dash\nx')" nope; do web_act_info "$a"; is "неизвестное «$a»" "$?" 1; done
echo "Проверок: $n, ошибок: $bad"
(( bad == 0 ))
