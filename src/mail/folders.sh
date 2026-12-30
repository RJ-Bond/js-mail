# Действия с папками ящика: АДРЕС add|ren|del ID ИМЯ
mb_folder() {
  local id r f role tot tr name="$4" ids
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { MS_ERR="Ящика нет"; return 1; }
  name=$(jq -rn --arg n "$name" '$n | gsub("[\\r\\n\\t/]+"; " ") | gsub("^\\s+|\\s+$"; "") | .[0:60]')
  r=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["name", "role", "totalEmails", "parentId"]}, "0"]]')" 2>/dev/null) \
    || { MS_ERR="Почтовый сервер не ответил"; return 1; }
  if [[ "$2" == add || "$2" == ren ]]; then
    [[ -n "$name" ]] || { MS_ERR="Введите название папки"; return 1; }
    jq -e --arg n "$name" --arg x "$3" '[.methodResponses[0][1].list[] | select(.id != $x and (.name | ascii_downcase) == ($n | ascii_downcase) and .parentId == null)] | length == 0' >/dev/null <<<"$r" \
      || { MS_ERR="Папка «$name» уже есть"; return 1; }
  fi
  if [[ "$2" != add ]]; then
    f=$(jq -c --arg x "$3" '[.methodResponses[0][1].list[] | select(.id == $x)][0] // empty' <<<"$r")
    [[ -n "$f" ]] || { MS_ERR="Папка не найдена"; return 1; }
    role=$(jq -r '.role // ""' <<<"$f")
    [[ -z "$role" ]] || { MS_ERR="Системную папку менять нельзя"; return 1; }
  fi
  case "$2" in
    add) jm "$(jq -cn --arg i "$id" --arg n "$name" '[["Mailbox/set", {accountId: $i, create: {m: {name: $n, parentId: null}}}, "0"]]')" >/dev/null 2>&1 \
           || { MS_ERR="Папка не создалась — возможно, папка с таким названием уже есть"; return 1; } ;;
    ren) jm "$(jq -cn --arg i "$id" --arg x "$3" --arg n "$name" '[["Mailbox/set", {accountId: $i, update: {($x): {name: $n}}}, "0"]]')" >/dev/null 2>&1 \
           || { MS_ERR="Не переименовалась"; return 1; } ;;
    del)
      tot=$(jq -r '.totalEmails // 0' <<<"$f")
      if (( tot > 0 )); then
        (( tot <= 5000 )) || { MS_ERR="В папке больше 5000 писем — удалите её в почтовой программе"; return 1; }
        tr=$(jq -r '[.methodResponses[0][1].list[] | select(.role == "trash")][0].id // empty' <<<"$r")
        [[ -n "$tr" ]] || { MS_ERR="Нет корзины"; return 1; }
        ids=$(jm "$(jq -cn --arg i "$id" --arg x "$3" '[["Email/query", {accountId: $i, filter: {inMailbox: $x}, limit: 5000}, "0"]]')" 2>/dev/null \
          | jq -c '.methodResponses[0][1].ids // []') || { MS_ERR="Почтовый сервер не ответил"; return 1; }
        jm "$(jq -cn --arg i "$id" --arg t "$tr" --argjson l "$ids" '[["Email/set", {accountId: $i, update: ([$l[] | {key: ., value: {mailboxIds: {($t): true}}}] | from_entries)}, "0"]]')" >/dev/null 2>&1 \
          || { MS_ERR="Письма не перенеслись в корзину"; return 1; }
      fi
      jm "$(jq -cn --arg i "$id" --arg x "$3" '[["Mailbox/set", {accountId: $i, destroy: [$x], onDestroyRemoveEmails: true}, "0"]]')" >/dev/null 2>&1 \
        || { MS_ERR="Папка не удалилась"; return 1; } ;;
    *) MS_ERR="Неизвестное действие"; return 1 ;;
  esac
}

# Приветственное письмо во «Входящие» нового ящика: подсказки, с чего начать
mb_welcome() { # АДРЕС ИМЯ
  local id r inb tx
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || return 1
  r=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["role", "totalEmails"]}, "0"]]')" 2>/dev/null) || return 1
  inb=$(jq -r '[.methodResponses[0][1].list[] | select(.role == "inbox")][0] | select(.totalEmails == 0) | .id // empty' <<<"$r")
  [[ -n "$inb" ]] || return 2
  tx="Здравствуйте${2:+, ${2%% *}}!

Это ваш почтовый ящик $1. Несколько советов, с чего начать:

1. Подключите телефон и компьютер — в мини-приложении MAX, вкладка «Подключение»: пошагово для iPhone, Android, Windows и Mac.
2. Для телефона лучше сделать отдельный пароль («Новое устройство»): если телефон потеряется, его можно отключить, не меняя основной пароль.
3. Включите «Новые письма в MAX» — бот будет сообщать о каждом письме.
4. Писать, отвечать и пересылать письма можно прямо в мини-приложении.
5. Добавьте подпись — она будет в конце каждого письма.

Если что-то не получается — «Написать админу» на экране «Мой ящик».

Хорошей почты!"
  jm "$(jq -cn --arg i "$id" --arg b "$inb" --arg a "$1" --arg d "${1#*@}" --arg bn "$(brand_name "Почта ${1#*@}")" --arg ts "$(date -u +%FT%TZ)" --argjson lb "$(letter_body welcome "Добро пожаловать в почту!" "$tx")" '
    [["Email/set", {accountId: $i, create: {w: ({mailboxIds: {($b): true}, keywords: {}, receivedAt: $ts,
       from: [{name: $bn, email: ("postmaster@" + $d)}], to: [{email: $a}], subject: "Добро пожаловать в почту!"} + $lb)}}, "0"]]')" >/dev/null 2>&1
}

