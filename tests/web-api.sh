#!/usr/bin/env bash
# shellcheck disable=SC2154  # BASE_DIR, HOOK_DIR и др. приходят из install.sh через eval
# Проверка веб-панели (API мини-приложения и сайта) на установленном сервере — для CI.
#   bash tests/web-api.sh АДРЕС_ЯЩИКА
# Запросы идут прямо в обработчик (web_api), как их передаёт js-mail-hook после входа паролем ящика.
# В ящике должно быть хотя бы одно письмо во «Входящих».
set -uo pipefail
A="${1:?адрес ящика}"
# Функции js-mail без запуска меню
eval "$(sed -e '/^main "\$@" <\/dev\/null$/d' -e '/^exit \$?$/d' /opt/js-mail/install.sh)"
set +e +u +o pipefail
load_env >/dev/null 2>&1 || true
export MB_RES_CACHE=1
IAT=$(( $(date +%s) + 5 )) FAILS=0 N=0
q() { jq -cn --arg w "$A" --argjson i "$IAT" --arg a "$1" --argjson x "${2:-{\}}" '{wbox: $w, iat: $i, action: $a, args: $x}'; }
api() { web_api "$(q "$@")" 2>/dev/null; }
check() { # ОПИСАНИЕ JQ-УСЛОВИЕ JSON
  N=$(( N + 1 ))
  if jq -e "$2" >/dev/null 2>&1 <<<"$3"; then echo "  ✔ $1"; else echo "  ✖ $1: $(head -c 300 <<<"$3")"; FAILS=$(( FAILS + 1 )); fi
}
echo "Веб-панель: $A"

r=$(api me); check "me: пользователь и ящик" ".role == \"user\" and .box == \"$A\" and .web == true" "$r"
r=$(web_api '{"action":"me","args":{}}' 2>/dev/null); check "без входа — auth" '.error == "auth"' "$r"
r=$(api dash); check "чужое (админское) действие — отказ" '.error | test("администратор")' "$r"

r=$(api multi '{"list":[{"action":"me"},{"action":"my"},{"action":"myfolders"},{"action":"myclean"}]}')
check "multi: четыре ответа" '.res | length == 4' "$r"
check "multi: ящик и папки" '.res[1].box.a != null and (.res[2].folders | length) > 0' "$r"
check "multi: изменения не выполняет" '.res[3].error == "Неизвестное действие"' "$r"

F=$(api myfolders); IB=$(jq -r '.folders[] | select(.role == "inbox") | .id' <<<"$F")
check "папка «Входящие»" '[.folders[] | select(.role == "inbox")] | length == 1' "$F"
L=$(api mymails "$(jq -cn --arg b "$IB" '{pos: 0, box: $b}')")
check "список писем" '.total >= 1 and (.list | length) >= 1 and (.list[0] | has("tn") and has("fl"))' "$L"
MID=$(jq -r '.list[0].id' <<<"$L"); W=$(jq -r '.list[0].subj | split(" ")[0]' <<<"$L")
r=$(api mymails "$(jq -cn --arg b "$IB" --arg q "$W" '{pos: 0, box: $b, q: $q}')"); check "поиск по слову из темы «$W»" '.total >= 1' "$r"
r=$(api mymails "$(jq -cn --arg b "$IB" '{pos: 0, box: $b, q: "zzqqxxnotfound123"}')"); check "поиск без совпадений" '.total == 0' "$r"
r=$(api mymail "$(jq -cn --arg i "$MID" '{id: $i}')"); check "письмо открывается" 'has("subj") and has("thr") and has("unsub") and (.error == null)' "$r"

r=$(api mymailact "$(jq -cn --arg i "$MID" '{id: $i, op: "flag"}')"); check "отметить важным" '.ok == true' "$r"
r=$(api mymails '{"pos":0,"box":"@flagged"}'); check "«Отмеченные» — письмо там" "[.list[].id] | index(\"$MID\") != null" "$r"
api mymailact "$(jq -cn --arg i "$MID" '{id: $i, op: "unflag"}')" >/dev/null
r=$(api mymails '{"pos":0,"box":"@flagged"}'); check "отметка снята" "[.list[].id] | index(\"$MID\") == null" "$r"

r=$(api mydraft '{"to":"someone@example.net","subj":"CI черновик","text":"текст"}'); check "черновик сохранён" '.ok == true and .id != null' "$r"
D1=$(jq -r '.id' <<<"$r")
r=$(api mydraft "$(jq -cn --arg d "$D1" '{to: "someone@example.net", subj: "CI черновик 2", text: "текст 2", did: $d}')"); check "черновик заменён" ".ok == true and .id != \"$D1\"" "$r"
D2=$(jq -r '.id' <<<"$r")
DR=$(jq -r '.folders[] | select(.role == "drafts") | .id' <<<"$F")
r=$(api mymails "$(jq -cn --arg b "$DR" '{pos: 0, box: $b}')"); check "в «Черновиках» один экземпляр" "[.list[] | select(.subj | startswith(\"CI черновик\"))] | length == 1" "$r"
api mymailact "$(jq -cn --arg i "$D2" '{id: $i, op: "del"}')" >/dev/null

TO=$(jq -r '[.folders[] | select(.role == "archive" or .role == "")][0].id // empty' <<<"$F")
[[ -n "$TO" ]] || TO="$IB"
r=$(api myrule "$(jq -cn --arg t "$TO" '{op: "add", kind: "from", v: "newsletter@shop.example", act: "move", to: $t}')"); check "правило добавлено" '.ok == true' "$r"
r=$(api myrules); check "правило в списке" '[.rules[] | select(.v == "newsletter@shop.example" and .act == "move")] | length == 1' "$r"
RID=$(jq -r '.rules[] | select(.v == "newsletter@shop.example") | .id' <<<"$r")
r=$(api myrule "$(jq -cn --arg i "$RID" '{op: "del", id: $i}')"); check "правило удалено" '.ok == true' "$r"
r=$(api myrules); check "правил не осталось" '[.rules[] | select(.v == "newsletter@shop.example")] | length == 0' "$r"

# Администратор: отчёт за месяц и журнал действий
U=4242; export MAX_ADMINS="$U"
qa() { jq -cn --arg u "$U" --arg a "$1" --argjson x "${2:-{\}}" '{uid: $u, name: "CI Admin", action: $a, args: $x}'; }
r=$(web_api "$(qa adm_report)" 2>/dev/null); check "отчёт за месяц" '.text | test("Отчёт за")' "$r"
mkdir -p "$HOOK_DIR/req" "$HOOK_DIR/resp"
qa adm_regquota '{"gb":2}' >"$HOOK_DIR/req/ci1.json"
MAX_ADMINS="$U" web_handle
r=$(cat "$HOOK_DIR/resp/ci1.json" 2>/dev/null); rm -f "$HOOK_DIR/resp/ci1.json"
check "действие администратора выполнено" '.error == null' "$r"
if [[ -r "$BASE_DIR/admin-actions.log" ]] && grep -q $'CI Admin\tadm_regquota' "$BASE_DIR/admin-actions.log"; then echo "  ✔ запись в журнале"; else echo "  ✖ записи в журнале нет"; FAILS=$(( FAILS + 1 )); fi

echo "Проверок: $N, ошибок: $FAILS"
(( FAILS == 0 ))
