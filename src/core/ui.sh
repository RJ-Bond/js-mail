# ============================================================================
# Вывод и ввод
# ============================================================================
if [[ -t 1 ]]; then
  C_R=$'\e[31m'; C_G=$'\e[32m'; C_Y=$'\e[33m'; C_C=$'\e[36m'; C_B=$'\e[1m'; C_0=$'\e[0m'
else
  C_R=""; C_G=""; C_Y=""; C_C=""; C_B=""; C_0=""
fi

log()  { printf ' %s›%s %s\n' "$C_C" "$C_0" "$*"; }
ok()   { printf ' %s✔%s %s\n' "$C_G" "$C_0" "$*"; }
warn() { printf ' %s⚠%s %s\n' "$C_Y" "$C_0" "$*" >&2; }
err()  { printf ' %s✖%s %s\n' "$C_R" "$C_0" "$*" >&2; }
die()  { err "$*"; exit 1; }

# Шаги долгих операций: «[3/8] Stalwart», время каждого шага и итог
STEP_N=0; STEP_TOTAL=0; STEP_T0=0; STEP_START=0
dur() {
  local t="${1:-0}"
  if (( t < 60 )); then printf '%d с' "$t"; else printf '%d мин %d с' "$(( t / 60 ))" "$(( t % 60 ))"; fi
}
steps_begin() { STEP_TOTAL="$1"; STEP_N=0; STEP_T0=0; STEP_START=$(date +%s); }
step_took() {
  local now
  now=$(date +%s)
  if (( STEP_T0 > 0 && now - STEP_T0 >= 3 )); then printf '   %s⏱ %s%s\n' "${C_D:-}" "$(dur $(( now - STEP_T0 )))" "$C_0"; fi
  STEP_T0=$now
}
step() {
  local n=""
  step_took
  if (( STEP_TOTAL > 0 )); then
    STEP_N=$(( STEP_N + 1 ))
    (( STEP_N <= STEP_TOTAL )) || STEP_TOTAL=$STEP_N
    n="[$STEP_N/$STEP_TOTAL] "
  fi
  printf '\n%s▶%s %s%s%s%s\n' "$C_C" "$C_0" "$C_B" "$n" "$*" "$C_0"
  # Задание из мини-приложения: шаг виден там же
  [[ -z "${JS_JOB_STEP:-}" ]] || printf '%s\t%s\t%s\n' "${STEP_N:-0}" "${STEP_TOTAL:-0}" "$*" >"$JS_JOB_STEP" 2>/dev/null || true
}
steps_end() {
  step_took
  if (( STEP_START > 0 )); then ok "${1:-Готово} за $(dur $(( $(date +%s) - STEP_START )))."; fi
  STEP_TOTAL=0; STEP_T0=0; STEP_START=0
}

# Красная рамка перед необратимым действием: danger "Заголовок" "строка"...
danger() {
  local t="$1" l
  shift
  printf '\n%s┌──────────────────────────────────────────────────────────────────┐%s\n' "$C_R" "$C_0"
  printf '%s│%s %s⛔ %s%s\e[68G%s│%s\n' "$C_R" "$C_0" "$C_R$C_B" "$t" "$C_0" "$C_R" "$C_0"
  for l in "$@"; do printf '%s│%s   %s\e[68G%s│%s\n' "$C_R" "$C_0" "$l" "$C_R" "$C_0"; done
  printf '%s└──────────────────────────────────────────────────────────────────┘%s\n' "$C_R" "$C_0"
}

# Простой режим для консоли без эмодзи (текстовая консоль Linux: TERM=linux) или JS_THEME=plain:
# весь вывод проходит через фильтр, который заменяет эмодзи и редкие символы на ASCII.
JS_PLAIN=0
PLAIN_PL='use utf8; $|=1; binmode STDOUT;
my %m = ("✔"=>"+","✖"=>"x","⚠"=>"!","●"=>"*","○"=>"o","★"=>"*","→"=>"->","←"=>"<-","━"=>"=","…"=>"...",
  "›"=>">","▶"=>">","✅"=>"[+]","❌"=>"[x]","⬜"=>"[ ]","—"=>"-","–"=>"-","⏱"=>"t","⛔"=>"!!","✗"=>"x","┌"=>"+","┐"=>"+","└"=>"+","┘"=>"+","│"=>"|","─"=>"-");
my $re = join("|", map { quotemeta } sort { length($b) <=> length($a) } keys %m);
my $r = "";
while (sysread(STDIN, my $b, 8192)) {
  $r .= $b; my $cut = length($r);
  for my $i (1 .. 3) { last if $i > length($r); my $c = ord(substr($r, -$i, 1));
    if (($c & 0xC0) == 0xC0) { my $need = $c >= 0xF0 ? 4 : $c >= 0xE0 ? 3 : 2; $cut = length($r) - $i if $need > $i; last }
    last if ($c & 0x80) == 0 }
  my $s = substr($r, 0, $cut); $r = substr($r, $cut);
  utf8::decode($s); $s =~ s/($re)/$m{$1}/g;
  $s =~ s/[\x{1F000}-\x{1FAFF}\x{2600}-\x{27BF}\x{2B00}-\x{2BFF}\x{2300}-\x{23FF}\x{2190}-\x{21FF}\x{2800}-\x{28FF}\x{FE0F}\x{200D}]//g;
  utf8::encode($s); print $s }'
PLAIN_PID=""
theme_detect() {
  local t="${JS_THEME:-}"
  [[ -n "$t" || ! -r "$BASE_DIR/theme" ]] || t=$(<"$BASE_DIR/theme")
  case "${t:-auto}" in
    plain) JS_PLAIN=1 ;;
    color) JS_PLAIN=0 ;;
    *) if [[ "${TERM:-}" == "linux" ]]; then JS_PLAIN=1; fi ;;
  esac
}
plain_filter_on() {
  (( JS_PLAIN )) && [[ -t 1 && -z "$PLAIN_PID" ]] || return 0
  command -v perl >/dev/null 2>&1 || return 0
  exec 7>&1 8>&2
  exec > >(perl -e "$PLAIN_PL") 2>&1
  PLAIN_PID=$!
  trap plain_filter_off EXIT
}
plain_filter_off() {
  [[ -n "$PLAIN_PID" ]] || return 0
  exec 1>&7 2>&8 7>&- 8>&-
  wait "$PLAIN_PID" 2>/dev/null || true
  PLAIN_PID=""
}

# Индикатор хода: spin_start "текст" … spin_stop (только в терминале)
SPIN_PID=""
spin_start() {
  spin_stop
  [[ -t 1 ]] || [[ -n "$PLAIN_PID" ]] || return 0
  has_tty || return 0
  local frames='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏' text="$1"
  (( JS_PLAIN )) && frames='|/-\'
  (( JS_PLAIN )) && text="${text//…/...}"
  ( trap 'exit 0' TERM
    while :; do
      for (( i = 0; i < ${#frames}; i++ )); do
        printf '\r\e[K  %s%s%s %s' "$C_C" "${frames:i:1}" "$C_0" "$text" >/dev/tty; sleep 0.1
      done
    done ) 2>/dev/null &
  SPIN_PID=$!
}
spin_stop() {
  [[ -n "$SPIN_PID" ]] || return 0
  kill "$SPIN_PID" 2>/dev/null || true
  wait "$SPIN_PID" 2>/dev/null || true
  SPIN_PID=""
  printf '\r\e[K' >/dev/tty 2>/dev/null || true
}

has_tty() { { : </dev/tty; } 2>/dev/null; }

# ask ПЕРЕМЕННАЯ "Вопрос" ["значение по умолчанию"]
ask() {
  local __var="$1" __prompt="$2" __def="${3:-}" __ans=""
  has_tty || die "Нет терминала для ввода: «$__prompt». Передайте значение переменной окружения."
  if [[ -n "$__def" ]]; then __prompt="$__prompt [$__def]"; fi
  read -r -p "$__prompt: " __ans </dev/tty || die "Ввод прерван."
  printf -v "$__var" '%s' "${__ans:-$__def}"
}

# Ввод пароля или ключа (виден на экране); пустой ответ оставляет прежнее значение
ask_secret() {
  local __var="$1" __prompt="$2" __def="${3:-}" __ans=""
  has_tty || die "Нет терминала для ввода: «$__prompt». Передайте значение переменной окружения."
  if [[ -n "$__def" ]]; then __prompt="$__prompt [Enter — оставить прежнее]"; fi
  printf '%s   (вставить — правой кнопкой мыши, Shift+Insert или Ctrl+Shift+V)%s\n' "$C_D" "$C_0" >/dev/tty
  read -r -p "$__prompt: " __ans </dev/tty || die "Ввод прерван."
  # Маркеры вставки (\e[200~ … \e[201~), если терминал их прислал
  __ans="${__ans//$'\e[200~'/}"; __ans="${__ans//$'\e[201~'/}"
  # Убираем случайные пробелы и переводы строк по краям вставленного текста
  __ans="${__ans#"${__ans%%[![:space:]]*}"}"
  __ans="${__ans%"${__ans##*[![:space:]]}"}"
  if [[ -n "$__ans" ]]; then
    printf ' ✔ получено %d симв. (…%s)\n' "${#__ans}" "${__ans: -4}" >/dev/tty
  fi
  printf -v "$__var" '%s' "${__ans:-$__def}"
}

confirm() {
  local ans=""
  has_tty || return 1
  read -r -p "$1 (y/N): " ans </dev/tty || return 1
  [[ "$ans" =~ ^([yY]|[дД])$ ]]
}

pause() {
  has_tty || return 0
  printf '\n'
  read -r -p "Нажмите [Enter], чтобы вернуться в главное меню..." _ </dev/tty || true
}

