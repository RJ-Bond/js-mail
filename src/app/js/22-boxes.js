// ---------- Ящики (администратор)
async function vBoxes(d0) {
  const d = d0 && d0.boxes ? d0 : await call("boxes");
  setCnt("boxes", d.boxes.length); fullBadge(d.boxes);
  const touch = "ontouchstart" in window, tab = wide() && d.boxes.length > 0;
  let h = d.boxes.length ? boxStats(d) : "";
  h += '<div class="card"><div class="chead"><h2>Ящики: ' + d.boxes.length + "</h2>" + (touch && d.boxes.length && !tab ? '<span class="muted">← смахните строку</span>' : "") + "</div>" +
    (tab ? '<div class="fbar" id="bulk" hidden><b id="bseln"></b><button class="sec" id="bq">' + ic("gauge") + 'Размер</button><button class="sec" id="bsend">' + ic("ban") + 'Запретить отправку</button><button class="sec" id="bsendon">' + ic("send") + 'Разрешить</button><button class="sec ib" id="bclr" title="Снять выбор" aria-label="Снять выбор">' + ic("x") + "</button></div>" : "");
  if (d.boxes.length > 1) {
    const fc = (f) => d.boxes.filter((b) => boxFlags(b).split(" ").includes(f)).length;
    h += '<div class="seg bfc" id="bfc">' + [["", "Все", d.boxes.length], ["full", "Почти полные", fc("full")], ["nolog", "Не заходили", fc("nolog")], ["nosend", "Не отправляют", fc("nosend")]]
      .filter((x) => !x[0] || x[2] || BFLT === x[0]).map((x) => '<button data-bf="' + x[0] + '" class="' + (BFLT === x[0] ? "on" : "") + '">' + x[1] + ' <span class="cnt">' + x[2] + "</span></button>").join("") + "</div>";
  }
  h += '<div class="list">';
  if (!d.boxes.length) h += empty("in", "Ящиков пока нет", "Создайте первый — пароль покажется сразу. Или откройте регистрацию во вкладке «Пользователи».", '<button id="nb0">' + ic("plus") + "Создать ящик</button>");
  if (tab) h += boxTable(d.boxes);
  for (const b of tab ? [] : d.boxes) {
    const p = pct(b.used, b.q);
    h += '<div class="swr" data-f="' + boxFlags(b) + '"><div class="swa"><button class="sa1" data-sp="' + e(b.a) + '">' + ic("key") + "Пароль</button>" +
      '<button class="' + (b.send ? "sa2" : "sa3") + '" data-ss="' + e(b.a) + '" data-on="' + (b.send ? 1 : 0) + '">' + ic(b.send ? "ban" : "send") + (b.send ? "Запрет" : "Разрешить") + "</button></div>" +
      '<div class="li swc bxc" data-a="' + e(b.a) + '">' + avatar(b.name, b.a, b.ph) + '<div class="t"><div class="a">' + e(b.a) + (b.send ? "" : ' <span class="pill bad">не отправляет</span>') + (b.user ? " " + MXI(b.user) : "") + "</div>" +
      '<div class="muted">' + (b.used ? fmtB(b.used) : "пусто") + (b.q > 0 ? " из " + fmtB(b.q) : " · без ограничения") + (b.name ? " · " + e(b.name) : "") + "</div>" +
      '<div class="muted">' + (seenBest(b.seen) ? "вход " + ago(seenBest(b.seen)[0]) : '<span style="color:var(--warn)">не заходил</span>') + "</div></div>" + fillRing(p, !(b.q > 0)) + "</div></div>";
  }
  h += '<div id="bnone" hidden>' + empty("search", "Ничего не найдено", "Попробуйте другое слово или выберите «Все».", "", "empty-search") + "</div>";
  h += "</div></div>";
  h += '<div class="card"><div class="chead"><h2>Почтовые домены: ' + d.domains.length + '</h2></div><div class="list">' +
    d.domains.map((x) => '<div class="li" data-dom="' + e(x) + '"><span class="tic">' + ic("globe") + '</span><div class="t"><div class="a">' + e(x) + '</div><div class="muted">' + ((n) => n + " " + plural(n, "ящик", "ящика", "ящиков"))(d.boxes.filter((b) => b.a.endsWith("@" + x)).length) + "</div></div>" + ic("chev", "chev") + "</div>").join("") +
    '</div><div class="btns"><button class="sec" id="dadd">' + ic("plus") + 'Добавить домен</button><button class="sec" data-bot2="e/domains">' + ic("list") + "Все домены</button><button class=\"sec\" data-bot2=\"job:dns\">" + ic("globe") + "DNS-записи</button></div></div>";
  $("#main").innerHTML = h;
  if (BOXQ || BFLT) boxFilter();
  const M = $("#main");
  M.querySelectorAll("[data-bf]").forEach((b) => (b.onclick = () => {
    BFLT = b.classList.contains("bst") && BFLT === b.dataset.bf ? "" : b.dataset.bf; hap("s");
    M.querySelectorAll("[data-bf]").forEach((x) => x.classList.toggle("on", x.dataset.bf === BFLT && (BFLT !== "" || !x.classList.contains("bst"))));
    boxFilter();
  }));
  for (const id of ["#nb0", "#nb1"]) if ($(id)) $(id).onclick = () => newBox().catch(fail);
  $("#dadd").onclick = () => domainAdd();
  M.querySelectorAll("[data-bot2]").forEach((b) => (b.onclick = () => botPage(b.dataset.bot2, b.textContent.trim())));
  M.querySelectorAll("[data-dom]").forEach((x) => (x.onclick = () => botPage("e/domains", "Домены")));
  const cur = document.querySelector(".page[data-box]");
  if (cur) M.querySelectorAll("[data-a]").forEach((x) => x.classList.toggle("sel", x.dataset.a === cur.dataset.box));
  M.querySelectorAll("[data-a]").forEach((x) => (x.onclick = () => { if (x.dataset.open) return swClose(x); boxSheet(x.dataset.a); }));
  if (tab) bindBoxTable(M, d);
  M.querySelectorAll("[data-sp]").forEach((x) => (x.onclick = async () => {
    passSheet(x.dataset.sp, false);
  }));
  M.querySelectorAll("[data-ss]").forEach((x) => (x.onclick = async () => {
    const a = x.dataset.ss, on = x.dataset.on === "1";
    if (on && !(await ask("Запретить отправку писем с " + a + "?"))) return;
    try { await call("adm_send", { addr: a, on: !on }); toast(on ? "Отправка запрещена" : "Отправка разрешена"); vBoxes(); } catch (y) { fail(y); }
  }));
  bindSwipe(M);
}
const mbcall = (a, op, extra) => call("adm_mb", Object.assign({ addr: a, op: op }, extra || {}));
async function boxSheet(a, quiet) {
  const sk = quiet ? null : skPage(SK.card(3) + SK.rows(4), "Ящик");
  let b;
  try { b = (await call("box", { addr: a })).box; } catch (x) { if (sk) sk.close(true); return fail(x); }
  if (sk) { if (sk.gone()) return; sk.close(true); quiet = true; }
  const p = pct(b.used, b.q);
  const m = page('<div class="card"><div style="display:flex;gap:12px;align-items:center">' + avatar(b.name, b.a) + '<div style="min-width:0"><h3 style="margin:0;word-break:break-all">' + e(b.a) + '</h3><div class="muted">' + e(b.name || "") + (b.user ? " " + MXI(b.user) : "") + "</div></div></div>" +
    (b.q > 0 ? '<div class="bar"><i class="' + barCls(p) + '" style="width:' + p + '%"></i></div>' : "") +
    '<div class="muted" style="margin-top:4px">' + fmtB(b.used) + (b.q > 0 ? " из " + fmtB(b.q) + " (" + p + "%)" : " · без ограничения") + (b.unread !== null && b.unread !== undefined ? " · " + b.unread + " непрочитанных" : "") + "</div>" +
    '<div class="seen"><h2 style="font-size:15px;margin:12px 0 2px">' + ic("clock") + " Последний вход" + (seenBest(b.seen) ? ' <span class="muted" style="font-weight:400">· ' + ago(seenBest(b.seen)[0]) + "</span>" : "") + "</h2>" + seenHtml(b.seen) + "</div>" +
    '<div class="agrid">' +
    '<button data-x="pass"><b>' + ic("lock") + '</b>Пароль</button><button data-x="apps"><b>' + ic("key") + "</b>Приложения · " + b.napp + '</button><button data-x="alias"><b>' + ic("tag") + "</b>Псевдонимы</button>" +
    '<button data-x="quota"><b>' + ic("gauge") + '</b>Квота</button><button data-x="log"><b>' + ic("list") + '</b>Журнал</button><button data-x="copy"><b>' + ic("copy") + "</b>Копировать</button></div>" +
    '<div class="tgs">' + tgl("fwd", "Пересылка", b.fw ? e(b.fw) + ' · <a href="#" data-ed="fwd">изменить</a>' : "выключена", !!b.fw, "fwd") +
    tgl("vac", "Автоответ", b.vac ? 'включён · <a href="#" data-ed="vac">изменить</a>' : "выключен", !!b.vac, "sun") +
    tgl("send", "Отправка писем", b.send ? "разрешена" : "запрещена — ящик только принимает", !!b.send, "send") + sigRow(b.sig) + "</div>" +
    '<div class="row"><span class="k">Псевдонимы</span><span class="v">' + e(b.aliases || "нет") + "</span></div>" +
    '<div class="btns"><button class="sec" id="pvo">' + ic("eye") + "Открыть как пользователь</button>" +
    // Администратор, вошедший через MAX, может назвать ящик своим: тогда при входе откроется почта
    (!ME.web && ME.box !== a && !b.user ? '<button class="sec" id="lme">' + ic("userp") + (ME.box ? "Сделать моим ящиком" : "Это мой ящик") + "</button>" : "") + "</div></div>" +
    '<div id="bmore">' + SK.card(3) + SK.card(2) + "</div>", "Ящик", quiet);
  call("box_more", { addr: a }).then((d) => { const el = m.querySelector("#bmore"); if (el) { el.innerHTML = moreHtml(d, true); bindMore(el, d); } },
    (x) => { const el = m.querySelector("#bmore"); if (el) el.innerHTML = '<div class="card muted">Подробности не загрузились: ' + e(x.message) + "</div>"; });
  m.querySelector("#pvo").onclick = () => { m.close(); previewStart(a, b.user || b.name); };
  const lme = m.querySelector("#lme");
  if (lme) lme.onclick = async () => {
    if (!(await ask(a + " — ваш ящик?\n\nОн привяжется к вашему MAX: при входе будет открываться почта, а панель сервера — кнопкой «Админка». Новые письма можно получать в MAX."))) return;
    lme.disabled = true;
    try { await call("adm_linkme", { addr: a }); ME = await call("me"); m.close(); hap("n", "success"); toast("Ящик привязан — открываю почту"); setMode(""); }
    catch (y) { fail(y); lme.disabled = false; }
  };
  const again = () => { m.close(); boxSheet(a, true); };
  m.refresh = again;
  m.dataset.box = a;
  const mark = (on) => document.querySelectorAll("#main [data-a]").forEach((x) => x.classList.toggle("sel", on && x.dataset.a === a));
  mark(true); m.onclose = () => { if (!document.querySelector(".page[data-box]")) mark(false); };
  m.querySelector("[data-sig]").onclick = () => sigSheet(b.sig, b.name, a, async (t) => { await mbcall(a, "sig", { text: t }); again(); });
  const act = {
    pass: async () => { passSheet(a, false); },
    send: async () => { if (b.send && !(await ask("Запретить отправку писем с " + a + "?"))) return; await call("adm_send", { addr: a, on: !b.send }); toast(b.send ? "Отправка запрещена" : "Отправка разрешена"); again(); if (TAB === "boxes") vBoxes(); },
    apps: async () => {
      const r = await mbcall(a, "apps");
      const s2 = subSheet("<h3>" + ic("key") + " Пароли приложений</h3><p class=\"muted\">Отдельный пароль для телефона или программы. Удалите — и с ним больше не войти, основной пароль не меняется.</p>" +
        (r.apps.length ? r.apps.map((x) => '<div class="row"><span>' + e(x.desc || "без названия") + '</span><button class="sec" data-del="' + x.n + '" aria-label="Удалить">' + ic("trash") + "</button></div>").join("") : '<div class="empty" style="padding:10px 0 4px"><div class="muted">Пока пусто — добавьте ниже.</div></div>') +
        '<input id="ad" placeholder="Для чего: Телефон Ивана" style="margin-top:10px"><div class="btns"><button id="aa"' + (r.apps.length >= 5 ? " disabled" : "") + ">" + ic("plus") + "Создать</button></div>", again);
      s2.querySelectorAll("[data-del]").forEach((x) => (x.onclick = async () => { if (!(await ask("Удалить пароль?"))) return; try { await mbcall(a, "app_del", { n: Number(x.dataset.del) }); toast("Удалён"); s2.close(); act.apps(); } catch (y) { fail(y); } }));
      s2.querySelector("#aa").onclick = async () => { try { const q = await mbcall(a, "app_add", { desc: s2.querySelector("#ad").value.trim() }); s2.close(); secretSheet("Пароль приложения", a, q.password, "Вставьте его в программу вместо основного пароля."); } catch (y) { fail(y); } };
    },
    alias: async () => {
     
      const list = (b.aliases || "").split(", ").filter(Boolean);
      const s2 = subSheet("<h3>" + ic("tag") + " Псевдонимы</h3><p class=\"muted\">Письма на эти адреса приходят в " + e(a) + ".</p>" +
        (list.length ? list.map((x) => '<div class="row"><span class="mono">' + e(x) + '</span><button class="sec" data-del="' + e(x) + '" aria-label="Удалить">' + ic("x") + "</button></div>").join("") : '<div class="empty" style="padding:10px 0 4px"><div class="muted">Пока пусто — добавьте ниже.</div></div>') +
        '<input id="al" placeholder="info или info@' + e(a.split("@")[1]) + '" style="margin-top:10px"><div class="btns"><button id="aa">' + ic("plus") + 'Добавить</button></div>', again);
      s2.querySelectorAll("[data-del]").forEach((x) => (x.onclick = async () => { try { const r = await mbcall(a, "alias_del", { alias: x.dataset.del }); toast(r.message || "Удалён"); s2.close(); again(); } catch (y) { fail(y); } }));
      s2.querySelector("#aa").onclick = async () => { const v = s2.querySelector("#al").value.trim(); if (!v) return toast("Укажите псевдоним", true); try { const r = await mbcall(a, "alias_add", { alias: v }); toast(r.message || "Добавлен"); s2.close(); again(); } catch (y) { fail(y); } };
    },
    fwd: async () => {
     
      const s2 = subSheet("<h3>" + ic("fwd") + " Пересылка</h3><input id=\"ft\" placeholder=\"адрес@пример.ру, через запятую\" value=\"" + e(b.fw) + '"><div class="muted" style="margin-top:6px">Копия письма остаётся в ящике.</div><div class="btns"><button id="fs">Сохранить</button>' + (b.fw ? '<button class="sec" id="fo">Выключить</button>' : "") + "</div>", again);
      s2.querySelector("#fs").onclick = async () => { const v = s2.querySelector("#ft").value.trim(); if (!v) return toast("Укажите адрес", true); try { await mbcall(a, "fwd", { to: v }); toast("Пересылка включена"); s2.close(); again(); } catch (y) { fail(y); } };
      if (s2.querySelector("#fo")) s2.querySelector("#fo").onclick = async () => { try { await mbcall(a, "fwd", { to: "off" }); toast("Пересылка выключена"); s2.close(); again(); } catch (y) { fail(y); } };
    },
    vac: async () => {
      const v = await mbcall(a, "vac_get");
      const s2 = subSheet("<h3>" + ic("sun") + " Автоответ</h3><textarea id=\"vt\" placeholder=\"Я в отпуске до 10 января…\">" + e(v.text) + '</textarea><div class="btns"><button id="vs">' + (v.on ? "Сохранить" : "Включить") + "</button>" + (v.on ? '<button class="sec" id="vo">Выключить</button>' : "") + "</div>", again);
      s2.querySelector("#vs").onclick = async () => { const t = s2.querySelector("#vt").value.trim(); if (!t) return toast("Напишите текст", true); try { await mbcall(a, "vac", { on: true, text: t }); toast("Автоответ включён"); s2.close(); again(); } catch (y) { fail(y); } };
      if (s2.querySelector("#vo")) s2.querySelector("#vo").onclick = async () => { try { await mbcall(a, "vac", { on: false }); toast("Автоответ выключен"); s2.close(); again(); } catch (y) { fail(y); } };
    },
    quota: async () => {
     
      const s2 = subSheet("<h3>" + ic("gauge") + " Размер ящика</h3><p class=\"muted\">Сейчас: " + (b.q > 0 ? fmtB(b.q) : "без ограничения") + ", занято " + fmtB(b.used) + '. Владельцу придёт сообщение в MAX.</p><div id="qgp"></div><div class="btns"><button id="qs">Сохранить</button></div>', again);
      const qp = qPicker(s2.querySelector("#qgp"), b.q > 0 ? Math.round(b.q / 1073741824) : 0, b.used);
      s2.querySelector("#qs").onclick = async () => { const q = qp.val(); if (!Number.isInteger(q)) return toast("Укажите размер в ГБ", true); try { const r = await mbcall(a, "quota", { gb: q }); toast(r.message || "Сохранено"); s2.close(); again(); if (TAB === "boxes") vBoxes(); } catch (y) { fail(y); } };
    },
    log: async () => {
      const r = await mbcall(a, "log");
      subSheet("<h3>" + ic("list") + " Журнал за 3 дня</h3><pre class=\"log\">" + e(r.text || "Писем не было.") + "</pre>", again);
    },
    copy: async () => {
      const all = (await call("boxes")).boxes.map((x) => x.a).filter((x) => x !== a);
      const s2 = subSheet("<h3>" + ic("copy") + " Скопировать письма</h3><p class=\"muted\">Все папки " + e(a) + ' (кроме «Корзины» и «Спама»). Повторный запуск докопирует новое без дублей.</p><label class="muted">Куда</label><select id="ct" data-t="Куда скопировать">' + all.map((x) => "<option>" + e(x) + "</option>").join("") +
        '</select><div class="seg" style="margin:10px 0 0"><button class="on" data-m="0">Копировать в папку «Из ' + e(a) + '»</button><button data-m="1">Перенести (удалить здесь)</button></div><div class="btns"><button id="cs">Начать</button></div>', again);
      let mv = false;
      s2.querySelectorAll("[data-m]").forEach((x) => (x.onclick = () => { mv = x.dataset.m === "1"; s2.querySelectorAll("[data-m]").forEach((y) => y.classList.toggle("on", y === x)); }));
      s2.querySelector("#cs").onclick = async () => { if (mv && !(await ask("Перенести письма? Из " + a + " они удалятся."))) return; try { const r = await mbcall(a, "copy", { to: s2.querySelector("#ct").value, move: mv }); toast(r.message); s2.close(); } catch (y) { fail(y); } };
    },
  };
  m.querySelectorAll("[data-x]").forEach((x) => (x.onclick = async () => { x.disabled = true; try { await act[x.dataset.x](); } catch (y) { fail(y); } x.disabled = false; }));
  onTg(m, {
    fwd: async (on) => { if (on) { await act.fwd(); return false; } await mbcall(a, "fwd", { to: "off" }); toast("Пересылка выключена"); m.close(); again(); },
    vac: async (on) => { if (on) { await act.vac(); return false; } await mbcall(a, "vac", { on: false }); toast("Автоответ выключен"); m.close(); again(); },
    send: async (on) => { if (!on && !(await ask("Запретить отправку писем с " + a + "?"))) return false; await call("adm_send", { addr: a, on: on }); toast(on ? "Отправка разрешена" : "Отправка запрещена"); if (TAB === "boxes") vBoxes(); },
    ed_fwd: () => act.fwd(), ed_vac: () => act.vac(),
  });
}
