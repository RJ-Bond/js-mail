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
r=$(timeout 10 openssl s_client -quiet -connect "127.0.0.1:$SMTP_ALT_PORT" </dev/null 2>/dev/null | head -n 1); check "запасной порт отправки $SMTP_ALT_PORT отвечает по SSL" '.r | startswith("220 ")' "$(jq -cn --arg r "$r" '{r: $r}')"

a1=$(st_acc_get "$(mb_resolve "$A")"); check "st_acc_get: учётная запись ящика" 'has("name")' "$a1"
# Прямой путь к Stalwart (без docker exec): работает, данные те же, что у stalwart-cli; адрес умер — запрос всё равно проходит
check "Stalwart: прямой путь с хоста" '.ip | test("^[0-9.]+$")' "$(st_addr; jq -cn --arg i "$ST_IP" '{ip: $i}')"
for x in "Account id,emailAddress,quotas,permissions,description,@type" "Domain id,name" "BlockedIp id,address,reason" "AllowedIp id,address,reason" "QueuedMessage id,returnPath,size,recipients"; do
  r=$(jq -cn --argjson a "$(st_list "${x%% *}" "${x#* }" | jq -Ssc 'sort_by(.id)')" --argjson b "$(l="${x%% *}"; st_cli query "${l,,}" --fields "${x#* }" --json 2>/dev/null | jq -Ssc 'sort_by(.id)')" '{same: ($a == $b), a: ($a | length), b: ($b | length)}')
  check "st_list ${x%% *} = stalwart-cli" '.same' "$r"
done
read -r x y _ <"$ST_ADDR_FILE"
# У NPM порт 8080 закрыт — «в соединении отказано»; на 127.0.0.1:8080 может ответить чужая программа (Nextcloud AIO)
printf '%s %s %s %s\n' "$x" "$y" "$(docker inspect -f '{{(index .NetworkSettings.Networks "proxy-net").IPAddress}}' npm)" "$(date +%s)" >"$ST_ADDR_FILE"
r=$(jm '[["x:Domain/query", {}, "0"]]' 2>/dev/null); check "Stalwart: по адресу никого — запрос через контейнер" '.methodResponses[0][1].ids | length > 0' "$r"
printf '%s %s 127.0.0.1 %s\n' "$x" "$y" "$(date +%s)" >"$ST_ADDR_FILE"
jm '[["x:Domain/query", {}, "0"]]' >/dev/null 2>&1
r=$(jm '[["x:Domain/query", {}, "0"]]' 2>/dev/null); check "Stalwart: ответил чужой — адрес определён заново" '.methodResponses[0][1].ids | length > 0' "$r"
r=$(api me); check "me: пользователь и ящик" ".role == \"user\" and .box == \"$A\" and .web == true" "$r"
r=$(web_api '{"action":"me","args":{}}' 2>/dev/null); check "без входа — auth" '.error == "auth"' "$r"
r=$(api dash); check "чужое (админское) действие — отказ" '.error | test("администратор")' "$r"

r=$(api multi '{"list":[{"action":"me"},{"action":"my"},{"action":"myfolders"},{"action":"myclean"}]}')
check "multi: четыре ответа" '.res | length == 4' "$r"
check "multi: ящик и папки" '.res[1].box.a != null and (.res[2].folders | length) > 0' "$r"
check "me: почтовые домены (mdoms)" '(.res[0].mdoms | type) == "array" and (.res[0].mdoms | length) > 0' "$r"
check "multi: изменения не выполняет" '.res[3].error == "Неизвестное действие"' "$r"

F=$(api myfolders); IB=$(jq -r '.folders[] | select(.role == "inbox") | .id' <<<"$F")
check "папка «Входящие»" '[.folders[] | select(.role == "inbox")] | length == 1' "$F"
L=$(api mymails "$(jq -cn --arg b "$IB" '{pos: 0, box: $b}')")
check "список писем" '.total >= 1 and (.list | length) >= 1 and (.list[0] | has("tn") and has("fl"))' "$L"
MID=$(jq -r '.list[0].id' <<<"$L"); W=$(jq -r '.list[0].subj | split(" ")[0]' <<<"$L")
r=$(api mymails "$(jq -cn --arg b "$IB" --arg q "$W" '{pos: 0, box: $b, q: $q}')"); check "поиск по слову из темы «$W»" '.total >= 1' "$r"
r=$(api mymails "$(jq -cn --arg b "$IB" '{pos: 0, box: $b, q: "zzqqxxnotfound123"}')"); check "поиск без совпадений" '.total == 0' "$r"
r=$(api mymails "$(jq -cn --arg b "$IB" '{pos: 0, box: $b, f: {all: true, d: 3650}}')"); check "фильтры: во всех папках за 10 лет, у строки папка" '.total >= 1 and (.list[0].mb | length) > 0 and (.list[0] | has("sz"))' "$r"
r=$(api mymails "$(jq -cn --arg b "$IB" '{pos: 0, box: $b, f: {fr: "zzqq-nobody-sender"}}')"); check "фильтр «от кого» без совпадений" '.total == 0' "$r"
r=$(api mysend '{"to":"x@example.com","subj":"t","text":"t","acc":"nobody-shared@example.invalid"}'); check "отправка от чужого общего ящика — отказ" '.error | test("Нет доступа")' "$r"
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

# Несколько писем сразу, папки (вид, подпапка, «прочитать все»), адресная книга, рассылки
r=$(api mybulk "$(jq -cn --arg i "$MID" '{ids: [$i], op: "unread"}')"); check "несколько писем: непрочитанным" '.ok == true and .n == 1' "$r"
r=$(api mybulk "$(jq -cn --arg i "$MID" '{ids: [$i], op: "read"}')"); check "несколько писем: прочитано" '.ok == true and .gone == false' "$r"
r=$(api mybulk '{"ids": [], "op": "read"}'); check "несколько писем: пустой выбор — отказ" '.error != null' "$r"
r=$(api myfolder "$(jq -cn --arg i "$IB" '{op: "read", id: $i}')"); check "папка: прочитать все" '.ok == true' "$r"
r=$(api myfolder '{"op": "add", "name": "CI папка"}'); check "своя папка создана" '.ok == true' "$r"
FID=$(api myfolders | jq -r '.folders[] | select(.name == "CI папка") | .id')
r=$(api myfolder "$(jq -cn --arg p "$FID" '{op: "add", name: "CI подпапка", parent: $p}')"); check "подпапка создана" '.ok == true' "$r"
r=$(api myfpref "$(jq -cn --arg i "$FID" '{op: "set", id: $i, c: "green", i: "work"}')"); check "цвет и значок папки" ".fp.c[\"$FID\"] == \"green\" and .fp.i[\"$FID\"] == \"work\"" "$r"
r=$(api myfolders); check "папки: родитель и вид" "([.folders[] | select(.parent == \"$FID\")] | length == 1) and .fp.c[\"$FID\"] == \"green\"" "$r"
SID2=$(jq -r --arg p "$FID" '.folders[] | select(.parent == $p) | .id' <<<"$r")
api myfolder "$(jq -cn --arg i "$SID2" '{op: "del", id: $i}')" >/dev/null; r=$(api myfolder "$(jq -cn --arg i "$FID" '{op: "del", id: $i}')"); check "папки удалены" '.ok == true' "$r"
r=$(api mybook '{"op": "add", "e": "Friend@Example.org", "n": "CI друг"}'); check "адресная книга: добавлен" '.ok == true' "$r"
r=$(api mycontacts); check "адресная книга — первой в подсказках" '.list[0].e == "friend@example.org" and .list[0].bk == true' "$r"
api mybook '{"op": "del", "e": "friend@example.org"}' >/dev/null
r=$(api mysubs); check "мои рассылки" '.list | type == "array"' "$r"
r=$(api my_more); check "свежие письма и «Ждут ответа»" '(.recent | length > 0) and (.wait | type == "array")' "$r"
check "«Скоро» и вложения — списками" '(.cal | type == "array") and (.atts | type == "array")' "$r"
check "другие ящики: до трёх последних писем" '[.cnt[] | (.lms | type == "array" and length <= 3) and .lm == .lms[0]] | all' "$(api myboxes)"
b6() { printf '%s' "$1" | base64 -w0; }
r=$(jq -cn --arg r " \"=?utf-8?B?$(b6 'Отдел профессионал')?="$'\r\n'" =?utf-8?B?$(b6 'ьного обучения')?=\" <a@example.org>" '{methodResponses: [["Email/get", {list: [{from: [{name: "Отдел профессионал ьного обучения"}], "header:From:asRaw": $r}, {from: [{name: "Анна Петрова"}], "header:From:asRaw": "\"Анна Петрова\" <a@example.org>"}]}, "0"]]}' | jq -c "$JQ_FROMFIX")
check "имя отправителя по частям — без лишних пробелов" '[.methodResponses[0][1].list[].from[0].name] == ["Отдел профессионального обучения", "Анна Петрова"]' "$r"
r=$(api myspace); check "место по папкам" '(.list | length > 0) and (.list[0].size > 0)' "$r"

# Большие файлы ссылкой: список, срок продлевается при отправке, чужой файл не удалить
BF=$(printf 'jsmt-big' | sha256sum | cut -c1-40); BG=$(printf 'jsmt-alien' | sha256sum | cut -c1-40); NW=$(date +%s)
mkdir -p "$BIG_DIR"; echo test >"$BIG_DIR/$BF"; echo test >"$BIG_DIR/$BG"; printf 'xx' >"$BIG_DIR/$BF.dl"
jq -cn --arg o "b:$A" --argjson n "$NW" '{o: $o, n: "jsmt.zip", t: "application/zip", s: 5, ts: $n, exp: ($n + 600)}' >"$BIG_DIR/$BF.json"
jq -cn --argjson n "$NW" '{o: "b:alien@example.org", n: "x.zip", t: "application/zip", s: 5, ts: $n, exp: ($n + 600)}' >"$BIG_DIR/$BG.json"
r=$(api mybig); check "большие файлы: только свои, со счётчиком" "([.list[] | select(.id == \"$BF\" and .dl == 2)] | length == 1) and ([.list[] | select(.id == \"$BG\")] | length == 0)" "$r"
big_extend "{\"html\": \"https://mail.example.org/js-mail-app/d/$BF\"}" "$A" "" 0; check "срок файла считается от отправки" ".exp > $(( NW + 86400 * 13 ))" "$(cat "$BIG_DIR/$BF.json")"
r=$(api mybig "{\"op\": \"del\", \"id\": \"$BG\"}"); check "чужой файл не удаляется" '.error != null' "$r"
r=$(api mybig '{"op": "del", "id": "../../etc/passwd"}'); check "код файла проверяется" '.error != null' "$r"
r=$(api mybig "{\"op\": \"del\", \"id\": \"$BF\"}"); check "свой файл удалён" '.ok == true' "$r"
x=1; [[ ! -e "$BIG_DIR/$BF" && ! -e "$BIG_DIR/$BF.dl" && -e "$BIG_DIR/$BG" ]] || x=0; check "с диска — только свой" '. == 1' "$x"
big_rm "$BG"
# Уведомления на устройстве: включить, проверить, выключить
PS='{"endpoint": "https://push.example.net/jsmt-test", "keys": {"p256dh": "'"$(printf 'A%.0s' {1..87})"'", "auth": "'"$(printf 'B%.0s' {1..22})"'"}}'
r=$(api mypush '{"op": "vapid"}'); check "пуш: ключ сервера" '.key | test("^[A-Za-z0-9_-]{80,}$")' "$r"
r=$(api mypush "{\"op\": \"sub\", \"sub\": $PS}"); check "пуш: включён" '.ok == true' "$r"
r=$(api mypush "{\"op\": \"st\", \"sub\": $PS}"); check "пуш: сервер помнит" '.on == true' "$r"
r=$(api mypush "{\"op\": \"unsub\", \"sub\": $PS}"); check "пуш: выключен" '(.ok == true) and (.left == false)' "$r"
r=$(api mypush "{\"op\": \"st\", \"sub\": $PS}"); check "пуш: забыт" '.on == false' "$r"
r=$(api mypush '{"op": "sub", "sub": {"endpoint": "http://127.0.0.1/x"}}'); check "пуш: чужой адрес не принимается" '.error != null' "$r"

# Администратор: отчёт за месяц и журнал действий
U=4242; export MAX_ADMINS="$U"
qa() { jq -cn --arg u "$U" --arg a "$1" --argjson x "${2:-{\}}" '{uid: $u, name: "CI Admin", action: $a, args: $x}'; }
r=$(web_api "$(qa adm_domdns "$(jq -cn --arg d "$MAIL_DOMAIN" '{dom: $d, op: "now"}')")" 2>/dev/null); check "записи DNS: строки, итог, сколько без ответа" '(.rows | length) > 5 and (.un | type) == "number" and .age == 0 and .error == null' "$r"
r=$(web_api "$(qa adm_report)" 2>/dev/null); check "отчёт за месяц" '.text | test("Отчёт за")' "$r"
printf '%s\tme\t150\n%s\tmymails\t2400\n%s\tmymails\t900\n%s\tdash\t100\n' "$EPOCHSECONDS" "$EPOCHSECONDS" "$EPOCHSECONDS" "$(( EPOCHSECONDS - 90000 ))" >>"$WEB_TIMES"
r=$(web_api "$(qa adm_slow)" 2>/dev/null); check "скорость панели: сутки и самое долгое" '.n >= 3 and .p95 >= .p50 and ([.top[] | select(.a == "mymails")][0].max >= 2400) and ([.top[] | select(.a == "dash" and .n == 1 and .max == 100)] | length == 0)' "$r"
# Зимний режим: общий для всех, виден и до входа; чужое значение не принимается
WS=$(winter_get)
r=$(web_api "$(qa adm_winter '{"mode":"on"}')" 2>/dev/null); check "зимний режим включён" '.ok == true and .wint == "on"' "$r"
r=$(web_api "$(qa me)" 2>/dev/null); check "зимний режим виден приложению" '.wint == "on"' "$r"
r=$(web_api "$(qa adm_winter '{"mode":"лето"}')" 2>/dev/null); check "неизвестный зимний режим отклонён" '.error != null' "$r"
r=$(web_api "$(qa adm_winter '{"mode":"auto"}')" 2>/dev/null); check "зимний режим — снова сам" '.ok == true and .wint == ""' "$r"
[[ -z "$WS" ]] || echo "$WS" >"$BASE_DIR/winter"
# «Обзор»: лента событий одним jq, загрузка процессора без ожидания
r=$(web_api "$(qa adm_events)" 2>/dev/null); check "события: время, заголовок и вид" '(.events | length) > 0 and all(.events[]; (.ts | type) == "number" and .title != "" and (.kind | type) == "string")' "$r"
check "события: у входа — чем вошли и сколько раз" 'all(.events[] | select(.icon == "🔐"); (.via | length) > 0 and (.n | type) == "number" and (.pl | IN("new", "known", "wait")) and .nw == (.pl == "new"))' "$r"
r=$(web_api "$(qa dash)" 2>/dev/null); check "письма по дням: 30 дней числами" '(.mail.days | length) == 30 and all(.mail.days[]; (.in | type) == "number" and (.d | test("^[0-9]{2}\\.[0-9]{2}$")))' "$r"
cpu_pct >/dev/null; sleep 3; x=$(cpu_pct); check "загрузка процессора — с прошлого замера" 'type == "number" and . >= 0 and . <= 100' "$x"
# Новость по расписанию: прошедшее время не принимается; бот не подключён — понятный отказ
if max_configured; then
  r=$(web_api "$(qa adm_news '{"op":"sched","t":"a","b":"b","at":5}')" 2>/dev/null); check "прошедшее время новости отклонено" '.error != null' "$r"
  [[ -s "$NEWS_LATER" ]] || { r=$(web_api "$(qa adm_news "{\"op\":\"sched\",\"t\":\"a\",\"b\":\"b\",\"at\":$(( $(date +%s) + 86400 ))}")" 2>/dev/null); check "новость запланирована" '.later.t == "a"' "$r"
    r=$(web_api "$(qa adm_news '{"op":"unsched"}')" 2>/dev/null); check "отправка новости отменена" '.later == null' "$r"; }
else
  r=$(web_api "$(qa adm_news "{\"op\":\"sched\",\"t\":\"a\",\"b\":\"b\",\"at\":$(( $(date +%s) + 86400 ))}")" 2>/dev/null); check "без бота новость не планируется" '.error | test("не подключён")' "$r"
fi
# Новости: виды, «кому», закрепление, реакции, картинка, история версий. Файлы новостей сервера не трогаем — свои на время
NB=$(mktemp -d); N0=("$NEWS_FILE" "$NEWS_ST" "$NEWS_EV" "$NEWS_LATER"); NEWS_FILE="$NB/n" NEWS_ST="$NB/s" NEWS_EV="$NB/e" NEWS_LATER="$NB/l"
D="${A#*@}"; far=$(( EPOCHSECONDS + 86400 ))
r=$(web_api "$(qa adm_news '{"op":"add","t":"Всем","b":"текст"}')" 2>/dev/null); check "новость опубликована" '.ok and .news[0].t == "Всем" and .news[0].st == {v: 0, c: 0} and (.mx | type == "array")' "$r"
r=$(web_api "$(qa adm_news "{\"op\":\"add\",\"t\":\"Домену\",\"b\":\"## Р\\n[[Почта|mail]]\",\"k\":\"work\",\"cv\":\"🎄\",\"pin\":$far,\"aud\":{\"d\":[\"$D\"]}}")" 2>/dev/null); check "новость домену: вид, обложка, закрепление" ".news[0].k == \"work\" and .news[0].cv == \"🎄\" and .news[0].pin == $far and .news[0].aud.d == [\"$D\"]" "$r"
r=$(web_api "$(qa adm_news '{"op":"add","t":"Чужая","b":"секрет","cv":"img/../../x","k":"bad","aud":{"u":["nobody@example.invalid"]}}')" 2>/dev/null); NX=$(jq -r '.news[0].id' <<<"$r"); check "чужие вид и обложка отброшены" '.news[0] | has("k") or has("cv") | not' "$r"
r=$(web_api "$(qa adm_news '{"op":"add","t":"x","b":"x","aud":{"d":["evil.example"],"u":[]}}')" 2>/dev/null); check "пустое «кому» — отказ, а не «всем»" '.error != null' "$r"
r=$(api news); check "лента: своя и общая, чужой нет" '[.news[].t] == ["Домену", "Всем"] and ([.news[] | has("aud") or has("sent") or has("st")] | any | not)' "$r"; NI=$(jq -r '.news[0].id' <<<"$r")
r=$(api my); check "«Мой ящик»: закреплённая новость и число новых" '.box.news.t == "Домену" and .box.newsun == 2' "$r"
r=$(api newsact "{\"id\":\"$NI\",\"op\":\"r\",\"v\":\"up\"}"); check "реакция" '.rx.up == 1 and .my == "up"' "$r"
r=$(api newsact "{\"id\":\"$NI\",\"op\":\"r\",\"v\":\"heart\"}"); check "реакция одна на человека" '.rx == {heart: 1}' "$r"
r=$(api newsact "{\"id\":\"$NX\",\"op\":\"v\"}"); check "чужую новость не отметить" '.error != null' "$r"
r=$(api newsact "{\"id\":\"$NI\",\"op\":\"c\"}"); r=$(web_api "$(qa adm_news '{"op":"list"}')" 2>/dev/null); check "открыли и нажали кнопку — по одному" ".news[] | select(.id == \"$NI\") | .st == {v: 1, c: 1}" "$r"
r=$(api adm_news '{"op":"list"}'); check "пользователю список новостей администратора закрыт" '.error != null' "$r"
r=$(web_api "$(qa adm_news '{"op":"log"}')" 2>/dev/null); check "история версий для новости" '(.vers | length) > 0 and (.vers[0].items | length) > 0' "$r"
f=$(openssl rand -hex 16); mkdir -p "$HOOK_DIR/up"; { printf '\xff\xd8\xff\xe0'; head -c 500 /dev/zero; } >"$HOOK_DIR/up/$f"; echo "{\"o\":\"$U\"}" >"$HOOK_DIR/up/$f.meta"
r=$(web_api "$(qa adm_news "{\"op\":\"img\",\"f\":\"$f\"}")" 2>/dev/null); check "картинка новости" '.img | test("^img/nw-[0-9a-f]{24}[.]jpg$")' "$r"; x=$(jq -r '.img // "нет"' <<<"$r"); [[ ! -s "$HOOK_DIR/app/$x" ]] || rm -f "$HOOK_DIR/app/$x"
f=$(openssl rand -hex 16); echo '<svg onload=x>' >"$HOOK_DIR/up/$f"; echo "{\"o\":\"$U\"}" >"$HOOK_DIR/up/$f.meta"
r=$(web_api "$(qa adm_news "{\"op\":\"img\",\"f\":\"$f\"}")" 2>/dev/null); check "не картинка — отказ" '.error != null' "$r"
r=$(jq -cn --arg m "$(news_msg "Т" $'## Раздел\n- **а** <b>\n[[Сайт|https://example.com/]]' upd)" --argjson k "$(news_kb $'[[Сайт|https://example.com/]]')" '{m: $m, k: $k}'); check "сообщение в MAX: раздел, список, кнопка ссылкой" '(.m | contains("<b>Раздел</b>") and contains("• <b>а</b> &lt;b&gt;") and (contains("[[") | not)) and .k[0].payload.buttons[0][0].url == "https://example.com/"' "$r"
r=$(web_api "$(qa adm_news "{\"op\":\"del\",\"id\":\"$NI\"}")" 2>/dev/null); check "удалённая новость уносит отметки" '.news | length == 2' "$r"; check "отметок не осталось" '.n == 0' "{\"n\":$(grep -c "$NI" "$NEWS_EV")}"
NEWS_FILE="${N0[0]}" NEWS_ST="${N0[1]}" NEWS_EV="${N0[2]}" NEWS_LATER="${N0[3]}"; rm -rf "$NB"
mkdir -p "$HOOK_DIR/req" "$HOOK_DIR/resp"
qa adm_regquota '{"gb":2}' >"$HOOK_DIR/req/ci1.json"
MAX_ADMINS="$U" web_handle
r=$(cat "$HOOK_DIR/resp/ci1.json" 2>/dev/null); rm -f "$HOOK_DIR/resp/ci1.json"
check "действие администратора выполнено" '.error == null' "$r"
if [[ -r "$BASE_DIR/admin-actions.log" ]] && grep -q $'CI Admin\tadm_regquota' "$BASE_DIR/admin-actions.log"; then echo "  ✔ запись в журнале"; else echo "  ✖ записи в журнале нет"; FAILS=$(( FAILS + 1 )); fi
r=$(web_api "$(qa dash)" 2>/dev/null)
check "обзор: паспорт и остановленные контейнеры" '(.pass | type == "object") and (.sys.cont.down | type == "array")' "$r"
r=$(web_api "$(qa adm_restart '{"cont":"ci-not-ours"}')" 2>/dev/null)
check "чужой контейнер не перезапускается" '.error | test("не относится")' "$r"
r=$(web_api "$(qa adm_job '{"job":"sendto","to":"not-an-address"}')" 2>/dev/null)
check "тест на адрес: неверный адрес" '.error | test("не похоже")' "$r"
r=$(web_api "$(qa adm_job '{"job":"sendto","to":"ci@example.net","dom":"not-ours.example"}')" 2>/dev/null)
check "тест на адрес: чужой домен" '.error | test("Нет такого домена")' "$r"
c=$(inv_new "$(mail_domains | head -n 1)" 3 1)
r=$(web_api "$(qa adm_users)" 2>/dev/null); tsv_del "$INV_FILE" 1 "$c"
check "приглашение: всего мест" "[.invites[] | select(.code == \"$c\") | .n] == [3]" "$r"
# Быстрый читатель почты: работает, ключ — только на чтение, ответы те же, что прежним способом
export WEB_ON=1
rd_container >/dev/null 2>&1; rd_ping
check "читатель почты отвечает" '.rc == 0' "$(jq -cn --arg r "$?" --arg l "$(docker logs --tail 5 "$RD_NAME" 2>&1)" '{rc: ($r | tonumber), log: $l}')"
check "читатель: без портов, только чтение диска, не root" '.[0] | .HostConfig.ReadonlyRootfs and (.HostConfig.PortBindings // {} | length) == 0 and (.HostConfig.CapDrop | index("ALL")) != null and .Config.User == "65534:65534"' "$(docker inspect "$RD_NAME" 2>/dev/null)"
r=$(STALWART_API_KEY=$(<"$RD_DIR/key") ST_ADDR_FILE=/dev/null st_jmap "$(jq -cn --arg i "$(mb_resolve "$A")" --argjson u "$JMAP_USING" '{using: $u, methodCalls: [["Mailbox/get", {accountId: $i, properties: ["role"]}, "0"], ["Mailbox/set", {accountId: $i, create: {x: {name: "ci-ro"}}}, "1"], ["x:Account/set", {update: {($i): {description: "x"}}}, "2"], ["x:ApiKey/get", {ids: null}, "3"]]}')" 2>/dev/null)
check "ключ читателя: читает, но не меняет" '[.methodResponses[] | .[1].type // "ok"] == ["ok", "forbidden", "forbidden", "forbidden"]' "$r"
for x in me my my_more myfolders myboxes; do
  wc_drop "$A"; r=$(api "$x"); wc_drop "$A"
  r=$(jq -cn --argjson a "${r:-null}" --argjson b "$(JS_READER=0 api "$x" || echo null)" 'def z: walk(if type == "object" then del(.app, .web, .mail) else . end); {same: (($a | z) == ($b | z)), a: $a, b: $b}')
  check "читатель и прежний способ — одинаково: $x" '.same and (.a.error == null)' "$r"
done
# Списки писем и открытие письма — тоже через читателя
x=$(JS_READER=0 api mymails | jq -r '.list[0].id')
for a in 'mymails {}' 'mymails {"f":{"p":true}}' 'mymails {"f":{"n":true}}' 'mymails {"f":{"all":true,"d":30}}' 'mymails {"box":"@flagged"}' 'mymails {"q":"CI"}' "mymail {\"id\":\"$x\"}"; do
  r=$(jq -cn --argjson a "$(api "${a%% *}" "${a#* }" || echo null)" --argjson b "$(JS_READER=0 api "${a%% *}" "${a#* }" || echo null)" 'def z: if .cids then .cids |= keys else . end; {same: (($a | z) == ($b | z)), a: $a, b: $b}')
  check "читатель и прежний способ — одинаково: $a" '.same and (.a.error == null)' "$r"
done
check "письма читает читатель, а не запасной путь" '.r | startswith("{")' "$(jq -cn --arg r "$(web_mails_rd "$A" '{}')" '{r: $r}')"
check "письмо читает читатель, а не запасной путь" '.r | startswith("{")' "$(jq -cn --arg r "$(web_mail_rd "$(mb_resolve "$A")" "$x")" '{r: $r}')"
# Приглашение на несколько доменов: чужой домен не проходит, выбор — только из доменов приглашения
r=$(web_api "$(qa adm_invadd '{"domains":["not-ours.example"],"n":1,"days":1}')" 2>/dev/null); check "приглашение: чужой домен" '.error | test("Нет такого домена")' "$r"
r=$(web_api "$(qa adm_invadd '{"domains":[],"n":1,"days":1}')" 2>/dev/null); check "приглашение: без домена" '.error == "Выберите домен"' "$r"
r=$(web_api "$(qa adm_invadd "$(mail_domains | jq -Rsc '{domains: (split("\n") | map(select(. != ""))), n: 2, days: 1}')")" 2>/dev/null); check "приглашение: все домены" '.ok and (.code | length) == 11' "$r"
c=$(jq -r .code <<<"$r"); r=$(web_pre winfo 203.0.113.9 "$(jq -cn --arg c "$c" '{inv: $c}')"); check "приглашение: домены на выбор" '.inv.doms == .mdoms and .inv.dom == .mdoms[0]' "$r"
r=$(web_pre wregcheck 203.0.113.9 "$(jq -cn --arg c "$c" '{inv: $c, login: "ci-free-name", dom: "not-ours.example"}')"); check "приглашение: чужой домен при регистрации" '.ok == false' "$r"
tsv_del "$INV_FILE" 1 "$c"
r=$(web_api "$(qa boxes)" 2>/dev/null); check "ящики: место на диске" '.disk.total > 0' "$r"

# Второй ящик: привязка паролем, переключение, отправка только со своих адресов, удаление администратором
D2=$(mail_domains | head -n 1); B2="jsmt-ci2@$D2"
r=$(web_api "$(qa adm_boxadd "$(jq -cn --arg d "$D2" '{local: "jsmt-ci2", domain: $d, q: 1}')")" 2>/dev/null)
check "второй ящик создан" '.ok == true and (.password | length) > 8' "$r"
P2=$(jq -r '.password // ""' <<<"$r")
r=$(web_api "$(qa adm_users)" 2>/dev/null); check "пользователи: ящик, созданный вручную" "[.others[] | select(.addr == \"$B2\") | .src] == [\"adm\"] and (.others[0].ts > 0)" "$r"
printf '%s web 203.0.113.9 %s\n' "$(date +%F)" "$B2" >>"$BASE_DIR/reg-open.log"
r=$(web_api "$(qa adm_users)" 2>/dev/null); check "пользователи: зарегистрирован на сайте" "[.others[] | select(.addr == \"$B2\") | .src] == [\"web\"]" "$r"
sed -i '$d' "$BASE_DIR/reg-open.log"
r=$(api mylinks "$(jq -cn --arg a "$B2" '{op: "add", addr: $a, pass: "wrong-pass-123"}')"); check "привязка с неверным паролем — отказ" '.error | test("Неверный")' "$r"
r=$(api mylinks "$(jq -cn --arg a "$B2" --arg p "$P2" '{op: "add", addr: $a, pass: $p}')"); check "привязка с паролем ящика" ".ok == true and ([.list[].a] | index(\"$B2\")) != null" "$r"
r=$(api mylinks "$(jq -cn --arg a "$B2" '{op: "main", addr: $a}')"); check "второй ящик — основной" ".ok == true and .main == \"$B2\"" "$r"
r=$(api mylinks); check "основной ящик в списке" ".main == \"$B2\"" "$r"
r=$(api mylinks '{"op":"main","addr":"nobody-ci@example.invalid"}'); check "основным — только свой привязанный" '.error | test("не привязан")' "$r"
r=$(api mylinks '{"op":"main","addr":""}'); check "основной снова ящик входа" '.ok == true and .main == ""' "$r"
r=$(api myshared); check "привязанный ящик в переключателе" "[.list[] | select(.a == \"$B2\" and .own == true)] | length == 1" "$r"
check "псевдонимы ящика — список" '.al | type == "array"' "$r"
r=$(api myfolders "$(jq -cn --arg a "$B2" '{acc: $a}')"); check "папки привязанного ящика" '[.folders[] | select(.role == "inbox")] | length == 1' "$r"
r=$(api mysend "$(jq -cn --arg t "$A" '{to: $t, subj: "ci", text: "ci", fa: "nobody-ci@example.invalid"}')"); check "чужой адрес в «От кого» — отказ" '.error | test("не относится")' "$r"
r=$(api my "$(jq -cn --arg a "$B2" '{acc: $a}')"); check "«Мой ящик» привязанного ящика" ".box.a == \"$B2\"" "$r"
r=$(api my_more "$(jq -cn --arg a "$B2" '{acc: $a}')"); check "свежие письма привязанного ящика" '.recent | type == "array"' "$r"
r=$(api mylinks "$(jq -cn --arg a "$B2" '{op: "del", addr: $a}')"); check "ящик отвязан" '.ok == true' "$r"
r=$(api my "$(jq -cn --arg a "$B2" '{acc: $a}')"); check "отвязанный ящик — сводка закрыта" '.error | test("Нет доступа")' "$r"
r=$(api myfolders "$(jq -cn --arg a "$B2" '{acc: $a}')"); check "отвязанный ящик закрыт" '.error | test("Нет доступа")' "$r"
r=$(web_api "$(qa adm_mb "$(jq -cn --arg a "$B2" '{op: "del", addr: $a, typed: "не тот"}')")" 2>/dev/null); check "удаление без верного подтверждения — отказ" '.error | test("впишите")' "$r"
r=$(web_api "$(qa adm_mb "$(jq -cn --arg a "$B2" '{op: "del", addr: $a, typed: $a}')")" 2>/dev/null); check "администратор удалил ящик" '.ok == true' "$r"
MB_RES_CACHE=0; [[ -z "$(mb_resolve "$B2")" ]] && echo "  ✔ ящика больше нет" || { echo "  ✖ ящик остался"; FAILS=$(( FAILS + 1 )); }; N=$(( N + 1 ))
export MB_RES_CACHE=1

# Свой бренд: название, цвет и логотип; картинку берём только у того, кто её загрузил, и нужного размера
br_png() { # РАЗМЕР [ВЛАДЕЛЕЦ] → имя файла в hook/up; серверу хватает заголовка PNG
  local t x; t=$(openssl rand -hex 16); x=$(printf '\\x%02x\\x%02x' $(( $1 / 256 )) $(( $1 % 256 ))); mkdir -p "$HOOK_DIR/up"
  { printf '\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR'; printf '%b' "\\x00\\x00$x\\x00\\x00$x"; head -c 200 /dev/zero; } >"$HOOK_DIR/up/$t"
  jq -cn --arg o "${2:-$U}" '{o: $o}' >"$HOOK_DIR/up/$t.meta"; echo "$t"
}
br_args() { jq -cn --arg a "$(br_png "$1" "${2:-}")" --arg b "$(br_png 192)" --arg c "$(br_png 512)" --arg d "$(br_png 512)" --arg f "$(br_png 180)" '{op: "set", name: " Ромашка <b> ", acc: "green", logo: {logo: $a, "icon-192": $b, "icon-512": $c, "icon-mask": $d, "icon-apple": $f}}'; }
r=$(web_api "$(qa adm_brand)" 2>/dev/null); check "бренд: пока обычный вид" '.brand == null' "$r"
r=$(web_api "$(qa adm_brand "$(br_args 192 999)")" 2>/dev/null); check "бренд: чужая картинка — отказ" '.error | test("ещё раз")' "$r"
r=$(web_api "$(qa adm_brand "$(br_args 100)")" 2>/dev/null); check "бренд: не тот размер — отказ" '.error | test("размер")' "$r"
r=$(web_api "$(qa adm_brand "$(br_args 192)")" 2>/dev/null); check "бренд сохранён, название очищено" '.ok == true and .brand.name == "Ромашка b" and .brand.acc == "green" and .brand.logo == true' "$r"
r=$(letter_body code "Код" "Привет" | jq -c '{h: .bodyValues.h.value}'); check "письмо — с названием и цветом бренда" '(.h | contains("Ромашка b")) and (.h | contains("#047857"))' "$r"
r=$(web_api "$(qa adm_brand '{"op":"set","name":"Лютик","acc":"","logo":"keep"}')" 2>/dev/null); check "бренд: новое название, логотип прежний" '.brand.name == "Лютик" and .brand.logo == true and .brand.acc == ""' "$r"
r=$(web_api "$(qa adm_brand '{"op":"reset"}')" 2>/dev/null); check "бренд убран" '.ok == true and .brand == null' "$r"
r=$(sig_logo_put "data:image/png;base64,$(base64 -w0 "$HOOK_DIR/up/$(br_png 64)")"); check "логотип подписи принимается" 'test("/sig/[a-f0-9]{24}\\.png$")' "$(jq -Rn --arg x "$r" '$x')"

# Имена вложений в списке: настоящее письмо с файлом, номер вложения — тот же, что у myatt
MI=$(mb_resolve "$A"); MF=$(mktemp); echo "проверка" >"$MF"
r=$(jm "$(jq -cn --arg i "$MI" --arg x "$(jm_role_box "$MI" inbox)" --arg b "$(mb_upload "$MI" "$MF" text/plain)" '[["Email/set", {accountId: $i, create: {n: {mailboxIds: {($x): true}, from: [{email: "ci@example.net"}], subject: "ci-att", bodyValues: {t: {value: "x"}}, textBody: [{partId: "t", type: "text/plain"}], attachments: [{blobId: $b, type: "text/plain", name: "смета.txt", disposition: "attachment"}]}}}, "0"]]')")
ME1=$(jq -r '.methodResponses[0][1].created.n.id // ""' <<<"$r"); rm -f "$MF"
r=$(api mymatts "$(jq -cn --arg e "$ME1" '{ids: [$e]}')"); check "вложения для списка: имя файла" ".m[\"$ME1\"][0].n == \"смета.txt\"" "$r"
r=$(api myatt "$(jq -cn --arg e "$ME1" --argjson n "$(jq --arg e "$ME1" '.m[$e][0].i // 9' <<<"$r")" '{id: $e, n: $n}')"); check "и файл по этому номеру открывается" '.url | test("^https://")' "$r"
jm "$(jq -cn --arg i "$MI" --arg e "$ME1" '[["Email/set", {accountId: $i, destroy: [$e]}, "0"]]')" >/dev/null 2>&1 || true
r=$(api mymatts '{"ids":["нет такого", 5, {"a":1}]}'); check "вложения для списка: чужие номера не мешают" '.m == {}' "$r"

# «Это вы?» после входа с нового места: страница по ссылке и карточка в «Мой ящик»
c=$(lc_new "$A" 203.0.113.77 "CI Net" imap)
r=$(web_pre wlc 198.51.100.9 "$(jq -cn --arg c "$c" '{c: $c}')"); check "ссылка из письма: данные входа" '.ip == "203.0.113.77" and .st == "new" and (.ln | test("IMAP"))' "$r"
r=$(api mylc); check "карточка «это вы?» в ящике" "[.list[] | select(.c == \"$c\")] | length == 1" "$r"
r=$(web_pre wlc 203.0.113.77 "$(jq -cn --arg c "$c" '{c: $c, v: "no"}')"); check "«Это не я» со своего же адреса — отказ" '.error | test("текущий адрес")' "$r"
r=$(api mylc "$(jq -cn --arg c "$c" '{op: "ok", c: $c}')"); check "«Это я» из карточки" '.ok == true and .st == "ok"' "$r"
r=$(web_pre wlc 198.51.100.9 "$(jq -cn --arg c "$c" '{c: $c, v: "no"}')"); check "повторное решение не меняет ответ" '.done == true and .st == "ok"' "$r"
r=$(web_pre wlc 198.51.100.9 '{"c":"0123456789abcdef01234567"}'); check "чужой код — устарел" '.error | test("устарела")' "$r"
awk -F'\t' -v c="$c" '$1 != c' "$LC_FILE" >"$LC_FILE.t" && mv -f "$LC_FILE.t" "$LC_FILE"
# Свой адрес панели
r=$(web_api "$(qa adm_webhost)" 2>/dev/null); check "адрес панели: сведения" '(.app | endswith("/js-mail-app/")) and (.ip | type == "string") and (.sug | length > 3)' "$r"
r=$(web_api "$(qa adm_webhost '{"h":"jsmt-panel.example.invalid"}')" 2>/dev/null); check "адрес панели: DNS ещё не готов" '.dns.ok == false' "$r"
r=$(web_api "$(qa adm_webhost '{"op":"set","h":"не адрес"}')" 2>/dev/null); check "адрес панели: кривой адрес — отказ" '.error | test("Впишите")' "$r"
x=$(web_host_check "$MAIL_HOSTNAME" 2>&1); check "адрес панели: адрес почты занят" 'test("занят")' "$(jq -cn --arg o "$x" '$o')"
x=$(web_host_check "autoconfig.example.net" 2>&1); check "адрес панели: поддомен автонастройки — отказ" 'test("автонастройки")' "$(jq -cn --arg o "$x" '$o')"
r=$(web_api "$(qa adm_webhost '{"op":"off"}')" 2>/dev/null); check "адрес панели: убрать, когда не подключён — отказ" '.error | test("не подключён")' "$r"

# Папка перед очисткой: сведения, автоочистка «Корзины» и «Спама», «Вернуть»
r=$(api myfolders); FI=$(jq -r '[.folders[] | select(.role == "inbox")][0].id // ""' <<<"$r"); FT=$(jq -r '[.folders[] | select(.role == "trash")][0].id // ""' <<<"$r")
r=$(api myfolder "$(jq -cn --arg i "$FI" '{op: "info", id: $i}')"); check "папка: сведения перед очисткой" '(.n | type == "number") and (.size | type == "number") and (.list | type == "array") and (.kids | type == "number")' "$r"
r=$(api myfolder '{"op":"info","id":"no-such-folder"}'); check "папка: чужая — отказ" '.error | test("не найдена")' "$r"
r=$(api myfolder '{"op":"auto","days":30}'); check "автоочистка включена" '.ok == true and .auto == 30' "$r"
r=$(api myfolder "$(jq -cn --arg i "$FT" '{op: "info", id: $i}')"); check "автоочистка видна у «Корзины»" '.auto == 30' "$r"
x=$(do_mail_autoclean 2>&1 | tail -n 1); check "ночная автоочистка отработала" 'test("автоочистка: ящиков [1-9]")' "$(jq -cn --arg o "$x" '$o')"
r=$(api myfolder '{"op":"auto","days":5}'); check "автоочистка: странный срок — отказ" '.error | test("Выберите")' "$r"
r=$(api myfolder '{"op":"auto","days":0}'); check "автоочистка выключена" '.ok == true and .auto == 0' "$r"
r=$(api myfolder "$(jq -cn --arg i "$FI" '{op: "back", id: $i, ids: []}')"); check "«Вернуть» без писем — отказ" '.error | test("Нечего")' "$r"
r=$(api mylinks); check "привязка: список и подсказки" '(.list | type == "array") and (.sug | type == "array") and (.adm | type == "boolean")' "$r"

# Новый ящик на адресе, который занят псевдонимом другого ящика
AL3="jsmt-ci3@$D2"
( ASSUME_YES=1 mb_alias "$A" add "$AL3" </dev/null ) >/dev/null 2>&1
r=$(web_api "$(qa adm_boxadd "$(jq -cn --arg d "$D2" '{local: "jsmt-ci3", domain: $d, q: 1}')")" 2>/dev/null); check "ящик на адресе-псевдониме — понятная ошибка" '.error | test("псевдоним ящика")' "$r"
r=$(web_api "$(qa adm_boxadd "$(jq -cn --arg d "$D2" '{local: "jsmt-ci3", domain: $d, q: 1, unalias: true}')")" 2>/dev/null); check "псевдоним снят, ящик создан" '.ok == true' "$r"
r=$(web_api "$(qa adm_mb "$(jq -cn --arg a "$AL3" '{op: "link", addr: $a}')")" 2>/dev/null); check "привязка администратором без своего ящика — отказ" '.error | test("свой ящик")' "$r"
bl_set "$A" "$AL3" add
r=$(web_api "$(qa boxes)" 2>/dev/null); check "в списке ящиков видно, к кому привязан" "[.boxes[] | select(.a == \"$AL3\" and .lnk == \"$A\")] | length == 1" "$r"
r=$(web_api "$(qa adm_mb "$(jq -cn --arg a "$AL3" '{op: "unlink", addr: $a}')")" 2>/dev/null); check "администратор отвязал ящик" '.ok == true' "$r"
bl_is "$A" "$AL3" && { echo "  ✖ привязка осталась"; FAILS=$(( FAILS + 1 )); } || echo "  ✔ привязки больше нет"; N=$(( N + 1 ))
r=$(web_api "$(qa adm_mb "$(jq -cn --arg a "$AL3" '{op: "del", addr: $a, typed: $a}')")" 2>/dev/null); check "тестовый ящик удалён" '.ok == true' "$r"

# Админка: очередь, «Где письмо?», IP, статистика, журнал, уведомления, помощник, шаблоны, массовые действия
r=$(web_api "$(qa adm_queue)" 2>/dev/null); check "очередь: список" '.list | type == "array"' "$r"
r=$(web_api "$(qa adm_queue '{"op":"del","id":"../x"}')" 2>/dev/null); check "очередь: чужой id — отказ" '.error != null' "$r"
r=$(web_api "$(qa adm_trace '{"q":"not-an-address"}')" 2>/dev/null); check "«Где письмо?»: неверный адрес" '.error | test("целиком")' "$r"
r=$(web_api "$(qa adm_trace "$(jq -cn --arg a "$A" '{q: $a, h: 1}')")" 2>/dev/null); check "«Где письмо?»: журнал по адресу" '.list | type == "array"' "$r"
r=$(web_api "$(qa adm_ips '{"op":"allow","ip":"203.0.113.250","note":"jsmt CI"}')" 2>/dev/null); check "свой IP добавлен" '.ok == true' "$r"
r=$(web_api "$(qa adm_ips)" 2>/dev/null); check "IP: блоки и свои" '(.blocked | type == "array") and ([.allowed[] | select(.ip == "203.0.113.250" and .note == "jsmt CI")] | length == 1)' "$r"
x=$(jq -r '[.allowed[] | select(.ip == "203.0.113.250")][0].id // ""' <<<"$r")
r=$(web_api "$(qa adm_ips "$(jq -cn --arg i "$x" '{op: "unallow", id: $i}')")" 2>/dev/null); check "свой IP убран" '.ok == true' "$r"
r=$(web_api "$(qa adm_ips '{"op":"block","ip":"192.168.1.5"}')" 2>/dev/null); check "локальную сеть не заблокировать" '.error | test("локальной")' "$r"
r=$(web_api "$(qa adm_stats)" 2>/dev/null); check "статистика месяца" '(.tot.in | type == "number") and (.out | type == "array")' "$r"
check "статистика: по дням и прошлый месяц" '(.days | type == "array") and (has("prev"))' "$r"
r=$(web_api "$(qa adm_audit '{"d":30}')" 2>/dev/null); check "журнал действий" '(.list | length) > 0 and (.who | length) > 0' "$r"
r=$(web_api "$(qa adm_logins)" 2>/dev/null); check "входы за сутки: список" '(.d == 1) and (.fails | type) == "array" and (.list | type) == "array" and all(.list[]; (.ts | type) == "number" and (.a | length) > 0)' "$r"
r=$(web_api "$(qa adm_whatsnew)" 2>/dev/null); check "что нового: текущая версия" ".cur == \"$JS_VERSION\"" "$r"
r=$(web_api "$(qa adm_restore '{"op":"start","addr":"nobody@example.invalid","snap":"abcdef12"}')" 2>/dev/null); check "восстановление: нет ящика — отказ" '.error | test("Ящика нет")' "$r"
notif_add "$(mx_msg "🧪" "jsmt проверка уведомлений" "строка")"
r=$(web_api "$(qa adm_notif)" 2>/dev/null); check "уведомление в ленте" '[.list[] | select(.h | test("jsmt проверка"))] | length == 1' "$r"
r=$(web_api "$(qa adm_notif '{"op":"seen"}')" 2>/dev/null); r=$(web_api "$(qa adm_notif)" 2>/dev/null); check "прочитано — новых нет" '.unread == 0' "$r"
r=$(web_api "$(qa adm_notif '{"op":"vapid"}')" 2>/dev/null); check "ключ для пуш-уведомлений" '.key | test("^[A-Za-z0-9_-]{80,}$")' "$r"
sed -i '/jsmt проверка уведомлений/d' "$NOTIF_LOG"
r=$(web_api "$(qa adm_tpl '{"op":"save","t":{"name":"jsmt Отдел","q":2,"sig":"С уважением,\n{name}","sh":[]}}')" 2>/dev/null); check "шаблон сохранён" '[.list[] | select(.name == "jsmt Отдел" and .q == 2)] | length == 1' "$r"
TP=$(jq -r '[.list[] | select(.name == "jsmt Отдел")][0].id' <<<"$r")
r=$(web_api "$(qa adm_boxadd "$(jq -cn --arg d "$D2" --arg t "$TP" '{local: "jsmt-imp1", domain: $d, q: 1, tpl: $t}')")" 2>/dev/null); check "ящик по шаблону создан" '.ok == true' "$r"
IMP="jsmt-imp1@$D2"
r=$(web_api "$(qa adm_bulk "$(jq -cn --arg a "$IMP" '{op: "msg", list: [$a], subj: "jsmt тема", text: "jsmt текст"}')")" 2>/dev/null); check "письмо в выбранные ящики" '.n == 1' "$r"
# Помощник домена: видит только свой домен, настройки сервера ему закрыты
r=$(web_api "$(qa adm_dadm "$(jq -cn --arg a "$IMP" --arg d "$D2" '{op: "set", addr: $a, doms: [$d]}')")" 2>/dev/null); check "помощник назначен" "[.list[] | select(.a == \"$IMP\")] | length == 1" "$r"
qd() { jq -cn --arg w "$IMP" --argjson i "$IAT" --arg a "$1" --argjson x "${2:-{\}}" '{wbox: $w, iat: $i, action: $a, args: $x}'; }
web_sess_ok() { return 0; }
r=$(web_api "$(qd me)" 2>/dev/null); check "помощник: роль и домены" ".role == \"dadmin\" and .doms == [\"$D2\"]" "$r"
r=$(web_api "$(qd boxes)" 2>/dev/null); check "помощник: только ящики своего домена" "(.boxes | length) > 0 and all(.boxes[]; .a | endswith(\"@$D2\")) and .domains == [\"$D2\"]" "$r"
r=$(web_api "$(qd dash)" 2>/dev/null); check "помощник: обзор сервера закрыт" '.error | test("администратор")' "$r"
r=$(web_api "$(qd adm_pass "$(jq -cn --arg a "$A" '{addr: $a}')")" 2>/dev/null)
if [[ "${A#*@}" == "$D2" ]]; then echo "  ✔ (ящик A на домене помощника — пропуск)"; N=$(( N + 1 )); else check "помощник: чужой домен закрыт" '.error | test("администратор")' "$r"; fi
r=$(web_api "$(qa adm_dadm "$(jq -cn --arg a "$IMP" '{op: "del", addr: $a}')")" 2>/dev/null); check "помощник снят" "[.list[] | select(.a == \"$IMP\")] | length == 0" "$r"
# Требование сменить пароль: сайт закрыт, пока пароль прежний
r=$(web_api "$(qa adm_mb "$(jq -cn --arg a "$IMP" '{op: "pmust", addr: $a, on: true}')")" 2>/dev/null); check "требование сменить пароль включено" '.ok == true' "$r"
r=$(web_api "$(qd me)" 2>/dev/null); check "me: нужно сменить пароль" '.pmust == true' "$r"
r=$(web_api "$(qd my)" 2>/dev/null); check "до смены пароля ящик на сайте закрыт" '.error | test("смените пароль")' "$r"
r=$(web_api "$(qa adm_mb "$(jq -cn --arg a "$IMP" '{op: "pmust", addr: $a, on: false}')")" 2>/dev/null); check "требование снято" '.ok == true' "$r"
r=$(web_api "$(qd my)" 2>/dev/null); check "после снятия ящик открыт" ".box.a == \"$IMP\"" "$r"
r=$(web_api "$(qa adm_bulk "$(jq -cn --arg a "$IMP" '{op: "del", list: [$a], typed: "удалить 2"}')")" 2>/dev/null); check "удаление списком без верного подтверждения — отказ" '.error | test("УДАЛИТЬ 1")' "$r"
r=$(web_api "$(qa adm_bulk "$(jq -cn --arg a "$IMP" '{op: "del", list: [$a], typed: "удалить 1"}')")" 2>/dev/null); check "удаление списком" '.n == 1' "$r"
r=$(web_api "$(qa adm_tpl "$(jq -cn --arg i "$TP" '{op: "del", id: $i}')")" 2>/dev/null); check "шаблон удалён" '[.list[] | select(.name == "jsmt Отдел")] | length == 0' "$r"

# 1.36.36–37: список ящиков со счётчиками, карта входов, сеть и спам-листы, журнал отправки
r=$(api myboxes); check "мои ящики одним запросом: список и счётчики" '(.list | type) == "array" and (.cnt | type) == "object"' "$r"
r=$(api mylogmap); check "откуда входили: список по провайдерам" '(.list | type) == "array" and (.n | type) == "number"' "$r"
r=$(api mydevs); check "мои устройства: пароли и программы" '(.apps | type) == "object" and (.mua | type) == "array"' "$r"
r=$(api myqr '{"kind":"site"}'); check "QR «Настроить на телефоне»: ссылка на панель без ключей" '(.svg | test("<svg")) and (.url | test("^https://[^?#]+[?]go=setup$"))' "$r"
r=$(api mywebkill '{"t":1}'); check "завершить чужой вход: ответ без ошибки разбора" '(.ok == true) or (.error | type) == "string"' "$r"
r=$(web_api "$(qa adm_net)" 2>/dev/null); check "сеть и спам-листы: состояние" '(.nat | type) == "boolean" and (.rbl | type) == "array"' "$r"
r=$(web_api "$(qa adm_sendlog '{"h":24}')" 2>/dev/null); check "журнал отправки: список и итоги" '(.list | type) == "array" and (.n.ok | type) == "number"' "$r"

# 1.36.39: вкладки «Почты», рост ящиков, плановые работы, логотип домена
for k in p n td; do r=$(api mymails "$(jq -cn --arg b "$IB" --arg k "$k" '{pos: 0, box: $b, f: {($k): true}}')"); check "вкладка «Почты» ($k): список и число" '(.list | type) == "array" and (.total | type) == "number"' "$r"; done
r=$(web_api "$(qa boxes)" 2>/dev/null); check "ящики: рост по месяцам" 'all(.boxes[]; .gh | type == "array")' "$r"
if [[ -e "$MAINT_PLAN" ]]; then echo "  (работы уже запланированы — пропуск)"; else
  T0=$(( $(date +%s) + 7200 ))
  r=$(web_api "$(qa adm_status "$(jq -cn --argjson t "$T0" '{op: "plan", at: $t, till: ($t + 1800), note: "jsmt работы", max: false}')")" 2>/dev/null); check "плановые работы: записаны" ".plan.a == $T0 and .plan.t == \"jsmt работы\"" "$r"
  r=$(api me); check "me: плашка о работах" ".mt.a == $T0" "$r"
  r=$(web_api "$(qa adm_status "$(jq -cn --argjson t "$T0" '{op: "plan", at: $t, till: ($t - 60), max: false}')")" 2>/dev/null); check "плановые работы: конец раньше начала — отказ" '.error | type == "string"' "$r"
  r=$(web_api "$(qa adm_status '{"op":"planoff"}')" 2>/dev/null); check "плановые работы: план отменён" '.plan == null' "$r"
fi
if [[ -e "$BIMI_DIR/$D2.svg" ]]; then echo "  (логотип уже загружен — пропуск)"; else
  r=$(web_api "$(qa adm_bimi "$(jq -cn --arg d "$D2" '{op: "set", dom: $d, svg: "<svg xmlns=\"http://www.w3.org/2000/svg\" version=\"1.2\" baseProfile=\"tiny-ps\" viewBox=\"0 0 64 64\"><title>jsmt</title><script>alert(1)</script></svg>"}')")" 2>/dev/null); check "логотип со скриптом — отказ" '.error | type == "string"' "$r"
  r=$(web_api "$(qa adm_bimi "$(jq -cn --arg d "$D2" '{op: "set", dom: $d, svg: "<svg xmlns=\"http://www.w3.org/2000/svg\" version=\"1.2\" baseProfile=\"tiny-ps\" viewBox=\"0 0 64 64\"><title>jsmt</title><rect width=\"64\" height=\"64\" fill=\"#63f\"/></svg>"}')")" 2>/dev/null); check "логотип загружен" '.ok == true and (.url | endswith(".svg"))' "$r"
  r=$(web_api "$(qa adm_bimi "$(jq -cn --arg d "$D2" '{op: "del", dom: $d}')")" 2>/dev/null); check "логотип убран" '.ok == true' "$r"
fi

# Служба js-mail-web: отвечает и на первый, и на следующие запросы (раньше после первой пачки
# обработчик ждал свой же inotifywait и больше ничего не брал)
if ! systemctl is-active -q js-mail-web.service 2>/dev/null; then
  env -i PATH="$PATH" HOME=/root "$LINK_PATH" web serve >/dev/null 2>&1 & SV=$!
  sleep 1
  for k in 1 2 3; do
    id="$(date +%s%N | cut -c1-13)-jsmt0$k.json"
    jq -cn --arg w "$A" --argjson i "$(( $(date +%s) + 5 ))" '{wbox: $w, iat: $i, action: "me", args: {}}' >"$HOOK_DIR/req/$id.tmp" && mv "$HOOK_DIR/req/$id.tmp" "$HOOK_DIR/req/$id"
    for _ in $(seq 1 100); do [[ -s "$HOOK_DIR/resp/$id" ]] && break; sleep 0.1; done
    check "служба отвечает на запрос $k" ".box == \"$A\"" "$(cat "$HOOK_DIR/resp/$id" 2>/dev/null)"
    rm -f "$HOOK_DIR/resp/$id"; sleep 1.5
  done
  pkill -P "$SV" 2>/dev/null; kill "$SV" 2>/dev/null; pkill -f "inotifywait -mq .*hook/req" 2>/dev/null; wait "$SV" 2>/dev/null
fi

echo "Проверок: $N, ошибок: $FAILS"
(( FAILS == 0 ))
