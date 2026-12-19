#!/usr/bin/env bash
# Сборка install.sh из исходников в src/.
#
#   ./build.sh           собрать install.sh
#   ./build.sh --check   проверить, что install.sh собран из текущих src/ (для CI и перед коммитом)
#
# Начало — src/js-mail.sh. Строка «@@include путь» заменяется содержимым файла
# (путь — от папки файла, в котором стоит строка); вложенные include тоже работают.
# Готовый install.sh лежит в корне репозитория: его скачивают «curl | bash» и js-mail self-update.
set -euo pipefail
cd "$(dirname "$0")"

build() {
  LC_ALL=C awk '
    function inc(f,   l, n, d) {
      d = f; sub(/\/[^\/]*$/, "", d)
      while ((n = (getline l < f)) > 0) {
        if (l ~ /^@@include /) inc(d "/" substr(l, 11))
        else print l
      }
      if (n < 0) { printf "build.sh: нет файла %s\n", f > "/dev/stderr"; err = 1; exit 1 }
      close(f)
    }
    BEGIN { inc("src/js-mail.sh"); exit err }
  '
}

case "${1:-}" in
  --check)
    tmp=$(mktemp); trap 'rm -f "$tmp"' EXIT
    build >"$tmp"
    if cmp -s "$tmp" install.sh; then echo "install.sh собран из src/ — всё совпадает."
    else
      echo "install.sh не совпадает со сборкой из src/. Правьте файлы в src/ и запустите ./build.sh" >&2
      diff -u install.sh "$tmp" | head -n 40 >&2 || true
      exit 1
    fi ;;
  "")
    build >install.sh.tmp
    bash -n install.sh.tmp
    mv -f install.sh.tmp install.sh
    echo "Собран install.sh: $(wc -l <install.sh) строк, версия $(sed -n 's/^JS_VERSION="\(.*\)"/\1/p' install.sh)." ;;
  *) echo "Использование: ./build.sh [--check]" >&2; exit 2 ;;
esac
