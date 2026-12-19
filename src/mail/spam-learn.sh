# ---- Обучение спам-фильтра --------------------------------------------------
spam_learn_status() {
  local r sp hm need
  r=$(jm "$(jq -cn '[["x:SpamTrainingSample/query", {}, "0"], ["x:SpamTrainingSample/get", {"#ids": {resultOf: "0", name: "x:SpamTrainingSample/query", path: "/ids"}, properties: ["isSpam"]}, "1"]]')" 2>/dev/null) || return 1
  sp=$(jq '[.methodResponses[1][1].list[] | select(.isSpam == true)] | length' <<<"$r")
  hm=$(jq '[.methodResponses[1][1].list[] | select(.isSpam == false)] | length' <<<"$r")
  need=$(st_cli get spamclassifier --json 2>/dev/null | jq -r '.minSpamSamples // 30' 2>/dev/null)
  printf '%s %s %s\n' "$sp" "$hm" "${need:-30}"
}

