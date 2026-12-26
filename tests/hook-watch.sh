#!/usr/bin/env bash
# Слежение за webhook бота: ложных тревог нет, настоящий сбой замечен (без Docker и сети — всё подменено)
cd "$(dirname "$0")/.." || exit 1
BASE_DIR=$(mktemp -d); trap 'rm -rf "$BASE_DIR"' EXIT
# shellcheck disable=SC2034,SC2329
MAIL_HOSTNAME=mail.example.com MAX_HOOK=1 BOT_LOG="$BASE_DIR/log" NPM_DIR="$BASE_DIR" NPM_IMAGE=x
# shellcheck disable=SC1090
source <(grep -v '^@@include' src/bot/webhook.sh)
hook_load() { HOOK_PATH=abc; HOOK_SECRET=s; }
hook_container() { [[ "$CONT" == 1 ]]; }
hook_selftest() { HOOK_WHY="приёмник не отвечает"; [[ "$SELF" == 1 ]]; }
npm_hook_location() { :; }; sleep() { :; }; mx_msg() { :; }; h() { :; }
notify() { echo x >>"$BASE_DIR/alarms"; }; notify_info() { echo x >>"$BASE_DIR/okays"; }
# API: up — отвечает, down — нет; состояние подписки — файл sub
bot_api() {
  [[ "$API" == up ]] || return 1
  case "$1" in
    GET) if [[ -f "$BASE_DIR/sub" ]]; then jq -cn --arg u "$(hook_url)" '{subscriptions: [{url: $u}]}'; else echo '{"subscriptions":[]}'; fi ;;
    POST) touch "$BASE_DIR/sub"; echo '{"success":true}' ;;
    DELETE) rm -f "$BASE_DIR/sub" ;;
  esac
}
n=0; bad=0
al() { [[ -f "$BASE_DIR/$1" ]] && grep -c . "$BASE_DIR/$1" || echo 0; }
t() { # ЧТО ЖДЁМ_КОД ЖДЁМ_ТРЕВОГ
  local rc=0; hook_watch >/dev/null || rc=$?; n=$(( n + 1 ))
  [[ "$rc:$(al alarms)" == "$2:$3" ]] || { bad=$(( bad + 1 )); echo "✖ $1: код $rc, тревог $(al alarms) (ждали $2, $3)"; }
}
CONT=1 SELF=1 API=up
t "первый запуск — подписались" 0 0
API=down; for i in 1 2 3 4 5; do t "MAX не отвечает, раз $i — остаёмся на webhook" 0 0; done
[[ ! -f "$BASE_DIR/hook-resub" ]] || { bad=$(( bad + 1 )); echo "✖ сбой API принят за отписку"; }
API=up; t "MAX снова отвечает" 0 0
SELF=0; t "сбой 1" 0 0; t "сбой 2" 0 0
SELF=1; t "прошло само — без тревоги" 0 0
SELF=0; t "снова сбой 1" 0 0; t "сбой 2" 0 0; t "сбой 3 — тревога и опрос" 1 1; t "тревога одна" 1 1
SELF=1; t "починилось — снова webhook" 0 1
[[ "$(al okays)" == 1 ]] || { bad=$(( bad + 1 )); echo "✖ нет сообщения «снова работает»"; }
rm -f "$BASE_DIR/sub"; t "MAX снял подписку — подписались заново" 0 1
rm -f "$BASE_DIR/sub"; t "снял второй раз за 6 часов — тревога" 1 2
echo "Проверок: $n, ошибок: $bad"
(( bad == 0 ))
