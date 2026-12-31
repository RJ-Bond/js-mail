#!/usr/bin/env bash
# Сборка install.sh из исходников в src/.
#
#   ./build.sh           собрать install.sh
#   ./build.sh --check-sig  проверить подпись install.sh.sig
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

# Подпись install.sh (install.sh.sig): серверы ставят обновление, только если она верна.
# Закрытый ключ — вне репозитория: ~/.js-mail/sign.pem или файл из JS_MAIL_SIGN_KEY
SIGN_KEY="${JS_MAIL_SIGN_KEY:-$HOME/.js-mail/sign.pem}"
sig_ok() { # ФАЙЛ ПОДПИСЬ
  local d k rc=1
  [[ -s "$2" ]] || return 1
  d=$(mktemp -d)
  base64 -d "$2" >"$d/sig" 2>/dev/null || true
  for k in $(sed -n 's/^SIGN_PUBS="\(.*\)"$/\1/p' "$1"); do
    printf -- '-----BEGIN PUBLIC KEY-----\n%s\n-----END PUBLIC KEY-----\n' "$k" >"$d/pub"
    if openssl pkeyutl -verify -pubin -inkey "$d/pub" -rawin -in "$1" -sigfile "$d/sig" >/dev/null 2>&1; then rc=0; break; fi
  done
  rm -rf "${d:?}"
  return "$rc"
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
  --check-sig)
    if sig_ok install.sh install.sh.sig; then echo "Подпись install.sh верна."
    else echo "Подпись install.sh.sig не подходит к install.sh: серверы не поставят эту версию. Соберите ./build.sh там, где есть ключ" >&2; exit 1; fi ;;
  "")
    build >install.sh.tmp
    bash -n install.sh.tmp
    mv -f install.sh.tmp install.sh
    if [[ -s "$SIGN_KEY" ]]; then
      openssl pkeyutl -sign -inkey "$SIGN_KEY" -rawin -in install.sh | base64 | tr -d '\r\n' >install.sh.sig
      echo >>install.sh.sig
      sig_ok install.sh install.sh.sig || { echo "Ключ $SIGN_KEY не подходит к SIGN_PUBS в src/core/constants.sh" >&2; exit 1; }
    else
      echo "Внимание: нет ключа подписи ($SIGN_KEY) — install.sh.sig устарел, серверы такую версию не поставят." >&2
    fi
    echo "Собран install.sh: $(wc -l <install.sh) строк, версия $(sed -n 's/^JS_VERSION="\(.*\)"/\1/p' install.sh)." ;;
  *) echo "Использование: ./build.sh [--check|--check-sig]" >&2; exit 2 ;;
esac
