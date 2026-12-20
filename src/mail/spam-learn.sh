# ---- Обучение спам-фильтра --------------------------------------------------
spam_learn_status() {
  local r sp hm need
  r=$(jm "$(jq -cn '[["x:SpamTrainingSample/query", {}, "0"], ["x:SpamTrainingSample/get", {"#ids": {resultOf: "0", name: "x:SpamTrainingSample/query", path: "/ids"}, properties: ["isSpam"]}, "1"]]')" 2>/dev/null) || return 1
  sp=$(jq '[.methodResponses[1][1].list[] | select(.isSpam == true)] | length' <<<"$r")
  hm=$(jq '[.methodResponses[1][1].list[] | select(.isSpam == false)] | length' <<<"$r")
  need=$(st_cli get spamclassifier --json 2>/dev/null | jq -r '.minSpamSamples // 30' 2>/dev/null)
  printf '%s %s %s\n' "$sp" "$hm" "${need:-30}"
}

# «Это спам» / «Не спам» в почте: письмо становится обучающим примером для классификатора Stalwart.
# Без этого фильтр учится только сам (ловушки, DNSBL) и не знает, что считают спамом люди.
# УЧЁТКА true|false IDS_JSON (до 50 писем за раз; ошибки не мешают самому переносу)
spam_train() {
  local id="$1" sp="$2" ids r cr
  ids=$(jq -c '.[0:50]' <<<"$3" 2>/dev/null) || return 0
  [[ "$ids" != "[]" ]] || return 0
  r=$(jm "$(jq -cn --arg i "$id" --argjson l "$ids" '[["Email/get", {accountId: $i, ids: $l, properties: ["blobId"]}, "0"]]')" 2>/dev/null) || return 0
  cr=$(jq -c --argjson s "$sp" '[.methodResponses[0][1].list[]? | select(.blobId) | {key: ("s" + .id), value: {blobId: .blobId, isSpam: $s}}] | from_entries' <<<"$r")
  [[ "$cr" != "{}" ]] || return 0
  jm "$(jq -cn --arg i "$id" --argjson c "$cr" '[["x:SpamTrainingSample/set", {accountId: $i, create: $c}, "0"]]')" >/dev/null 2>&1 || true
  printf '%s %s %s %s\n' "$(date -Is)" "$id" "$sp" "$(jq 'length' <<<"$cr")" >>"$BASE_DIR/spam-train.log" 2>/dev/null || true
}
