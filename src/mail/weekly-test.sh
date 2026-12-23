# ---- Еженедельный тест доставки ---------------------------------------------
delivery_autotest() {
  local out rc=0 prev=""
  printf '\n===== %s тест доставки =====\n' "$(date -Is)"
  [[ -r "$BASE_DIR/deltest" ]] && read -r _ prev <"$BASE_DIR/deltest"
  out=$(do_test_send 2>&1) || rc=$?
  strip_ansi <<<"$out"
  if (( rc == 0 )); then
    echo "$(date +%s) OK" >"$BASE_DIR/deltest"
    [[ "$prev" != "FAIL" ]] || notify_info "$(mx_msg "✅" "Тест доставки снова проходит" "📬 Яндекс, Mail.ru и Gmail принимают письма, SPF и DKIM в порядке")"
  else
    echo "$(date +%s) FAIL" >"$BASE_DIR/deltest"
    notify "$(mx_msg "📭" "Тест доставки не пройден" "Еженедельная проверка: почта Яндекса, Mail.ru и Gmail, PTR, SPF, DKIM, DMARC." "" \
      "$(pre "$(strip_ansi <<<"$out" | grep -v '^[[:space:]]*$' | tail -n 10 | cut -c1-160)")")" \
      "$(kb "$(kb_row "✉️ Повторить тест|job:testsend" "🌍 DNS-записи|job:dns")")"
  fi
}

