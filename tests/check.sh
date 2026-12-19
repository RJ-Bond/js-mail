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
if bash -n install.sh; then ok "синтаксис bash"; else bad "синтаксис bash"; fi
if grep -rlq $'\r' install.sh build.sh src tests; then bad "есть CRLF: $(grep -rl $'\r' install.sh build.sh src tests | head -n 3 | tr '\n' ' ')"; else ok "окончания строк LF"; fi
dup=$(grep -ohE '^[a-z_][a-z0-9_]*\(\) [{(]' install.sh | sed 's/().*//' | sort | uniq -d)
if [[ -z "$dup" ]]; then ok "имена функций не повторяются"; else bad "функции объявлены дважды: $(tr '\n' ' ' <<<"$dup")"; fi

if command -v node >/dev/null 2>&1; then
  for f in src/app/app.js src/hook/hook.js; do
    if node --check "$f" 2>/tmp/js-mail-check.$$; then ok "синтаксис $f"; else bad "синтаксис $f: $(head -n 5 /tmp/js-mail-check.$$)"; fi
  done
  rm -f /tmp/js-mail-check.$$
else
  skip "node не установлен — JS не проверен"
fi

if command -v shellcheck >/dev/null 2>&1; then
  if shellcheck -S warning install.sh build.sh tests/check.sh; then ok "ShellCheck"; else bad "ShellCheck"; fi
else
  skip "shellcheck не установлен"
fi

if (( fail )); then printf '\nЕсть ошибки.\n'; exit 1; fi
printf '\nВсё в порядке.\n'
