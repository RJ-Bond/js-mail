#!/usr/bin/env bash
# Быстрые проверки без сервера: ./tests/check.sh
#   1. install.sh собран из текущих src/
#   2. синтаксис bash, нет CRLF, нет одинаковых имён функций
#   3. синтаксис JS мини-приложения и приёмника webhook (если есть node)
#   4. ShellCheck (если установлен)
# Полная проверка установки в Debian 13 идёт в CI (.github/workflows/ci.yml).
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
fail=0
ok()  { printf '  \033[32m✔\033[0m %s\n' "$1"; }
bad() { printf '  \033[31m✖\033[0m %s\n' "$1"; fail=1; }
skip() { printf '  \033[33m–\033[0m %s\n' "$1"; }

if bash build.sh --check >/dev/null 2>&1; then ok "install.sh собран из src/"; else bad "install.sh не совпадает с src/ — запустите ./build.sh"; fi
if bash build.sh --check-sig >/dev/null 2>&1; then ok "подпись install.sh верна"; else bad "install.sh.sig не подходит к install.sh — серверы не поставят эту версию; соберите ./build.sh там, где есть ключ"; fi
if bash -n install.sh && bash -n tests/web-api.sh && bash -n tests/bot.sh; then ok "синтаксис bash"; else bad "синтаксис bash"; fi
# Текстовые файлы; скриншоты UI-теста (tests/ui/out) и картинки не проверяем
# Шаблон \r через -P: на Windows (Git Bash) символ CR в аргументе портится и совпадает со всем подряд
if grep -qP 'x' <<<x 2>/dev/null; then crlf=$(grep -rlIP --exclude-dir=out '\r$' install.sh build.sh src tests | head -n 3 | tr '\n' ' ')
else crlf=$(grep -rlI --exclude-dir=out $'\r' install.sh build.sh src tests | head -n 3 | tr '\n' ' '); fi
if [[ -n "$crlf" ]]; then bad "есть CRLF: $crlf"; else ok "окончания строк LF"; fi
dup=$(grep -ohE '^[a-z_][a-z0-9_]*\(\) [{(]' install.sh | sed 's/().*//' | sort | uniq -d)
if [[ -z "$dup" ]]; then ok "имена функций не повторяются"; else bad "функции объявлены дважды: $(tr '\n' ' ' <<<"$dup")"; fi

if command -v node >/dev/null 2>&1; then
  # Мини-приложение — части из src/app/js/, склеенные как в build.sh
  sed -n 's|^@@include |src/app/|p' src/app/app.js | xargs cat >/tmp/js-mail-app.$$.js
  for f in /tmp/js-mail-app.$$.js src/hook/hook.js src/reader/reader.js; do
    n=$f; [[ "$f" == /tmp/* ]] && n="src/app/app.js (склеенный)"
    if node --check "$f" 2>/tmp/js-mail-check.$$; then ok "синтаксис $n"; else bad "синтаксис $n: $(head -n 5 /tmp/js-mail-check.$$)"; fi
  done
  rm -f /tmp/js-mail-check.$$ /tmp/js-mail-app.$$.js
  if node tests/lint/css-dup.mjs >/tmp/js-mail-css.$$ 2>&1; then ok "CSS: классы не переопределяют раскладку друг друга"; else bad "CSS: один класс с разной раскладкой — переименуйте:"$'\n'"$(cat /tmp/js-mail-css.$$)"; fi
  rm -f /tmp/js-mail-css.$$
  if node tests/lint/js-globals.mjs >/tmp/js-mail-glb.$$ 2>&1; then ok "JS: $(cat /tmp/js-mail-glb.$$)"; else bad "JS: $(cat /tmp/js-mail-glb.$$)"; fi
  rm -f /tmp/js-mail-glb.$$
  # Приёмник webhook и панели: CSP по отпечаткам скриптов, вход сайта в cookie с HttpOnly
  if node -e 'process.exit(typeof fetch === "function" ? 0 : 1)' 2>/dev/null; then
    if node tests/hook.mjs >/tmp/js-mail-hook.$$ 2>&1; then ok "приёмник: CSP без 'unsafe-inline', вход в cookie ($(tail -n 1 /tmp/js-mail-hook.$$ | grep -oE '[0-9]+ из [0-9]+'))"
    else bad "приёмник (tests/hook.mjs):"$'\n'"$(grep -E '✘|ошибка' /tmp/js-mail-hook.$$ | head -n 8)"; fi
    rm -f /tmp/js-mail-hook.$$
  else skip "node без fetch (нужен 18+) — приёмник не проверен"; fi
  lost=$(for f in src/app/js/*.js; do grep -qx "@@include js/${f##*/}" src/app/app.js || echo "${f##*/}"; done)
  if [[ -z "$lost" ]]; then ok "все части src/app/js/ подключены"; else bad "не подключены в app.js: $(tr '\n' ' ' <<<"$lost")"; fi
  lost=$(for f in src/app/css/*.css; do grep -qx "@@include css/${f##*/}" src/app/app.css || echo "${f##*/}"; done)
  if [[ -z "$lost" ]]; then ok "все части src/app/css/ подключены"; else bad "не подключены в app.css: $(tr '\n' ' ' <<<"$lost")"; fi
else
  skip "node не установлен — JS не проверен"
fi

# JMAP: больше 16 вызовов jm делит на части, не разрывая ссылки (#ids → resultOf)
if command -v jq >/dev/null 2>&1; then
  eval "$(sed -n '/^JM_MAX=16$/,/^jm_big() {$/p' install.sh | sed '$d')"
  calls=$(jq -cn '[range(0; 40) | if . % 5 == 1 then ["Email/get", {"#ids": {resultOf: ("c\(. - 1)"), name: "Email/query", path: "/ids"}}, "c\(.)"] else ["Email/query", {}, "c\(.)"] end]')
  parts=$(jm_split_calls "$calls" 2>/dev/null)
  if jq -se --argjson c "$calls" 'all(.[]; length <= 16) and ([.[][][2]] | sort) == ($c | map(.[2]) | sort)
      and all(.[]; [.[][2]] as $in | all(.[] | select(.[1]["#ids"]); .[1]["#ids"].resultOf as $r | $in | index($r)))' >/dev/null 2>&1 <<<"$parts"; then
    ok "JMAP: большие запросы делятся по 16, ссылки не разрываются"
  else bad "JMAP: jm_split_calls делит неверно"; fi
else
  skip "jq не установлен — разбиение JMAP не проверено"
fi

if bash tests/web-acts.sh >/tmp/js-mail-acts.$$ 2>&1; then ok "действия панели: $(tail -n 1 /tmp/js-mail-acts.$$)"
else bad "действия панели (tests/web-acts.sh):"$'\n'"$(grep -E '✖|: line' /tmp/js-mail-acts.$$ | head -n 8)"; fi
rm -f /tmp/js-mail-acts.$$
if bash tests/dns.sh >/tmp/js-mail-dns.$$ 2>&1; then ok "записи DNS: $(tail -n 1 /tmp/js-mail-dns.$$)"
else bad "записи DNS (tests/dns.sh):"$'\n'"$(grep -E '✖|: line' /tmp/js-mail-dns.$$ | head -n 8)"; fi
rm -f /tmp/js-mail-dns.$$
if bash tests/security.sh >/tmp/js-mail-sec.$$ 2>&1; then ok "защита входа: $(tail -n 1 /tmp/js-mail-sec.$$)"
else bad "защита входа (tests/security.sh):"$'\n'"$(grep -E '✖|: line' /tmp/js-mail-sec.$$ | head -n 8)"; fi
rm -f /tmp/js-mail-sec.$$

if hw=$(bash tests/web-fast.sh 2>&1); then ok "быстрые замены date, awk, jq: $(tail -n 1 <<<"$hw")"
else bad "быстрые замены (tests/web-fast.sh):"$'\n'"$(head -n 8 <<<"$hw")"; fi
if hw=$(bash tests/hook-watch.sh 2>&1); then ok "webhook бота: $(tail -n 1 <<<"$hw")"
else bad "webhook бота (tests/hook-watch.sh):"$'\n'"$(head -n 8 <<<"$hw")"; fi

# Модули читают переменные друг друга: порядок в src/js-mail.sh важен, а ошибка в нём останавливает любой запуск
if hw=$(bash install.sh help 2>&1); then ok "install.sh запускается (help)"
else bad "install.sh не запускается:"$'\n'"$(tail -n 3 <<<"$hw")"; fi

if command -v shellcheck >/dev/null 2>&1; then
  if shellcheck -S warning install.sh build.sh tests/check.sh tests/web-api.sh tests/bot.sh tests/dns.sh tests/web-acts.sh tests/security.sh tests/hook-watch.sh tests/web-fast.sh tests/guard.sh; then ok "ShellCheck"; else bad "ShellCheck"; fi
else
  skip "shellcheck не установлен"
fi

if (( fail )); then printf '\nЕсть ошибки.\n'; exit 1; fi
printf '\nВсё в порядке.\n'
