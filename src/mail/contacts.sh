# ---- Адресная книга для подсказок: кому писали и кто писал ------------------------------
# mb_contacts АДРЕС → {list: [{e, n}], sig} — список кэшируется на 30 минут
mb_contacts() {
  local a="${1,,}" id f r sentb inb sig list
  id=$(mb_resolve "$a"); [[ -n "$id" ]] || return 1
  r=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["role"]}, "0"], ["Identity/get", {accountId: $i}, "1"]]')" 2>/dev/null) || return 1
  sig=$(jq -r --arg a "$a" '(.methodResponses[1][1].list // []) | ([.[] | select((.email // "" | ascii_downcase) == $a)] + .)[0].textSignature // ""' <<<"$r")
  f="$BASE_DIR/contacts/$(printf '%s' "$a" | sha256sum | cut -c1-16)"
  if [[ -s "$f" ]] && (( $(date +%s) - $(stat -c %Y "$f") < 1800 )); then list=$(<"$f")
  else
    sentb=$(jq -r '[.methodResponses[0][1].list[]? | select(.role == "sent")][0].id // ""' <<<"$r")
    inb=$(jq -r '[.methodResponses[0][1].list[]? | select(.role == "inbox")][0].id // ""' <<<"$r")
    list=$(jm "$(jq -cn --arg i "$id" --arg s "$sentb" --arg n "$inb" '
        (if $s != "" then [["Email/query", {accountId: $i, filter: {inMailbox: $s}, sort: [{property: "receivedAt", isAscending: false}], limit: 300}, "s"],
          ["Email/get", {accountId: $i, "#ids": {resultOf: "s", name: "Email/query", path: "/ids"}, properties: ["to", "cc"]}, "sg"]] else [] end)
        + (if $n != "" then [["Email/query", {accountId: $i, filter: {inMailbox: $n}, sort: [{property: "receivedAt", isAscending: false}], limit: 200}, "n"],
          ["Email/get", {accountId: $i, "#ids": {resultOf: "n", name: "Email/query", path: "/ids"}, properties: ["from"]}, "ng"]] else [] end)')" 2>/dev/null \
      | jq -c --arg me "$a" '
        [.methodResponses[]? | select(.[2] == "sg") | .[1].list[]? | ((.to // []) + (.cc // []))[] | {e: (.email // "" | ascii_downcase), n: (.name // ""), w: 3}]
        + [.methodResponses[]? | select(.[2] == "ng") | .[1].list[]? | (.from // [])[] | {e: (.email // "" | ascii_downcase), n: (.name // ""), w: 1}]
        | map(select(.e != "" and .e != $me and (.e | test("^(mailer-daemon|postmaster|no-?reply|do-?not-?reply|bounces?|notifications?)[@+]") | not)))
        | group_by(.e) | map({e: .[0].e, n: ([.[] | .n | select(. != "")][0] // ""), s: (map(.w) | add)}) | sort_by(-.s) | .[0:200] | map({e, n})') || list='[]'
    [[ -n "$list" ]] || list='[]'
    mkdir -p "$BASE_DIR/contacts"; chmod 700 "$BASE_DIR/contacts"
    printf '%s' "$list" >"$f"
  fi
  # Адресная книга — первой, затем адреса из переписки
  jq -cn --argjson l "$list" --argjson b "$(book_get "$a")" --arg s "$sig" '{list: ([$b[] | . + {bk: true}] + [$l[] | select(.e as $e | $b | any(.e == $e) | not)]), sig: $s}'
}

