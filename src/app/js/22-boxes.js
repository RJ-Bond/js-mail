// ---------- Ящики (администратор)
async function vBoxes(d0) {
  const d = d0 && d0.boxes ? d0 : await call("boxes");
  setCnt("boxes", d.boxes.length); fullBadge(d.boxes);
  // Вид: список (на компьютере — таблица) или карточки; помним на устройстве
  const cards = PREF.bxv === "c" && d.boxes.length > 0, touch = "ontouchstart" in window && !cards, tab = wide() && d.boxes.length > 0 && !cards;
  let h = d.boxes.length ? boxUsage(d) + boxStats(d) : "";
  // Число ящиков уже на чипе «Все N» — заголовок нужен, только когда чипов нет
  const hint = touch && d.boxes.length && !tab && hintOn("bxsw") ? '<div class="muted bxsw">Смахните строку влево — пароль и запрет отправки</div>' : "";
  h += '<div class="card">' + (d.boxes.length <= 1 ? '<div class="chead"><h2>Ящики: ' + d.boxes.length + "</h2></div>" : "") +
    (tab ? '<div class="fbar" id="bulk" hidden><b id="bseln"></b><button class="sec" id="bq">' + ic("gauge") + 'Размер</button><button class="sec" id="bsend">' + ic("ban") + 'Запретить отправку</button><button class="sec" id="bsendon">' + ic("send") + 'Разрешить</button><button class="sec" id="bmsg">' + ic("mail") + 'Написать</button><button class="sec rdz" id="bdelm">' + ic("trash") + 'Удалить</button><button class="sec ib" id="bclr" title="Снять выбор" aria-label="Снять выбор">' + ic("x") + "</button></div>" : "");
  if (d.boxes.length > 1) {
    const fc = (f) => d.boxes.filter((b) => boxFlags(b).split(" ").includes(f)).length;
    h += '<div class="bxhd"><div class="seg bfc" id="bfc">' + [["", "Все", d.boxes.length], ["full", "Почти полные", fc("full")], ["nolog", "Не заходили", fc("nolog")], ["nosend", "Не отправляют", fc("nosend")]]
      .filter((x) => !x[0] || x[2] || BFLT === x[0]).map((x) => '<button data-bf="' + x[0] + '" class="' + (BFLT === x[0] ? "on" : "") + '">' + x[1] + ' <span class="cnt">' + x[2] + "</span></button>").join("") + '</div><div class="mini bxvs" role="group" aria-label="Вид">' + [["", "list", wide() ? "Таблица" : "Список"], ["c", "grid", "Карточки"]].map((x) => '<button type="button" data-bxv="' + x[0] + '" class="' + ((PREF.bxv || "") === x[0] ? "on" : "") + '" title="' + x[2] + '" aria-label="' + x[2] + '">' + ic(x[1]) + "</button>").join("") + "</div></div>";
  }
  h += '<div class="list">';
  if (!d.boxes.length) h += empty("in", "Ящиков пока нет", "Создайте первый — пароль покажется сразу. Или откройте регистрацию во вкладке «Пользователи».", '<button id="nb0">' + ic("plus") + "Создать ящик</button>", "empty-boxes");
  if (cards) h += boxCards(d.boxes);
  if (tab) h += boxTable(d.boxes);
  for (const b of tab || cards ? [] : d.boxes) {
    const p = pct(b.used, b.q);
    h += '<div class="swr" data-f="' + boxFlags(b) + '"><div class="swa"><button class="sa1" data-sp="' + e(b.a) + '">' + ic("key") + "Пароль</button>" +
      '<button class="' + (b.send ? "sa2" : "sa3") + '" data-ss="' + e(b.a) + '" data-on="' + (b.send ? 1 : 0) + '">' + ic(b.send ? "ban" : "send") + (b.send ? "Запрет" : "Разрешить") + "</button></div>" +
      '<div class="li swc bxc" data-a="' + e(b.a) + '">' + avatar(b.name, b.a, b.ph) + '<div class="t"><div class="a">' + e(b.a) + '</div><div class="muted bxl2">' + (b.send ? "" : '<span class="pill bad">' + ic("ban") + "не отправляет</span>") + (b.name && (b.send || wide()) ? '<span class="bxnm">' + e(b.name) + "</span>" : "") + seenLine(b.seen) + "</div></div>" +
      fillRing(p, !(b.q > 0), b.used) + "</div></div>";
  }
  h += '<div id="bnone" hidden>' + empty("search", "Ничего не найдено", "Попробуйте другое слово или выберите «Все».", "", "empty-search") + "</div>";
  h += "</div>" + hint + "</div>";
  h += '<div class="card" id="shc"><div class="chead"><h2>' + ic("userp") + " Общие ящики</h2></div>" + SK.rows(1).replace(/^<div class="card">|<\/div>$/g, "") + "</div>";
  h += '<div id="btools"></div>';
  h += '<div class="card cfgl" id="bdoml"><span class="tic">' + ic("globe") + '</span><div class="t"><b>Почтовые домены: ' + d.domains.length + '</b><span class="muted">' + e(d.domains.join(", ")) + ' · DNS-записи, размеры, подпись — в «Настройках»</span></div><button class="sec" id="bdomg">Открыть</button></div>';
  $("#main").innerHTML = h;
  if (BOXQ || BFLT) boxFilter();
  const M = $("#main");
  M.querySelectorAll("[data-bf]").forEach((b) => (b.onclick = () => {
    BFLT = b.classList.contains("bst") && BFLT === b.dataset.bf ? "" : b.dataset.bf; hap("s");
    M.querySelectorAll("[data-bf]").forEach((x) => x.classList.toggle("on", x.dataset.bf === BFLT && (BFLT !== "" || !x.classList.contains("bst"))));
    boxFilter();
  }));
  for (const id of ["#nb0", "#nb1"]) if ($(id)) $(id).onclick = () => newBox().catch(fail);
  if ($("#bdomg")) $("#bdomg").onclick = () => go("c_dns");
  boxTools($("#btools"));
  if ($("#bxut")) $("#bxut").onclick = () => { hap("s"); const on = $("#main .bxu").classList.toggle("open"); $("#bxut").setAttribute("aria-expanded", on); $("#bxut").firstChild.textContent = on ? "Свернуть" : "Подробнее"; };
  const cur = document.querySelector(".page[data-box]");
  if (cur) M.querySelectorAll("[data-a]").forEach((x) => x.classList.toggle("sel", x.dataset.a === cur.dataset.box));
  M.querySelectorAll("[data-a]").forEach((x) => (x.onclick = () => { if (x.dataset.open) return swClose(x); boxSheet(x.dataset.a); }));
  if (tab) bindBoxTable(M, d);
  if (cards) { bindBoxCards(M); ringGo(M); }
  M.querySelectorAll("[data-bxv]").forEach((b) => (b.onclick = () => { PREF.bxv = b.dataset.bxv; savePrefs(); hap("s"); vBoxes(d); }));
  M.querySelectorAll("[data-sp]").forEach((x) => (x.onclick = async () => {
    passSheet(x.dataset.sp, false);
  }));
  M.querySelectorAll("[data-ss]").forEach((x) => (x.onclick = async () => {
    const a = x.dataset.ss, on = x.dataset.on === "1";
    if (on && !(await ask("Запретить отправку писем с " + a + "?"))) return;
    try { await call("adm_send", { addr: a, on: !on }); toast(on ? "Отправка запрещена" : "Отправка разрешена"); vBoxes(); } catch (y) { fail(y); }
  }));
  bindSwipe(M);
  sharedCard($("#shc"), d);
}
// Общие ящики (info@, sales@): письма видят все участники
async function sharedCard(C, d) {
  let r;
  try { r = await call("adm_shared", { op: "list" }); } catch (x) { C.remove(); return; }
  if (!C.isConnected) return;
  const L = r.list || [];
  C.innerHTML = '<div class="chead"><h2>' + ic("userp") + " Общие ящики" + (L.length ? ": " + L.length : "") + "</h2></div>" +
    (L.length ? '<div class="list">' + L.map((g, i) => '<div class="li" data-sh="' + i + '"><span class="tic">' + ic("userp") + '</span><div class="t"><div class="a">' + e(g.a) + (g.name ? ' <span class="muted">· ' + e(g.name) + "</span>" : "") + "</div>" +
      '<div class="muted">' + (g.mem.length ? g.mem.length + " " + plural(g.mem.length, "участник", "участника", "участников") + ": " + e(g.mem.map((x) => x.split("@")[0]).join(", ")) : '<span style="color:var(--warn)">нет участников — письма никто не видит</span>') + (g.used ? " · " + fmtB(g.used) : "") + "</div></div>" + ic("chev", "chev") + "</div>").join("") + "</div>"
      : '<div class="muted" style="margin-bottom:8px">Один адрес на нескольких человек — info@, sales@, support@. Письма лежат в отдельном ящике, его видит каждый участник: в «Почте» мини-приложения и в почтовой программе.</div>') +
    '<div class="btns"><button class="sec" id="shadd">' + ic("plus") + "Создать общий ящик</button></div>";
  C.querySelector("#shadd").onclick = () => sharedNew(r.domains || d.domains, () => sharedCard(C, d));
  C.querySelectorAll("[data-sh]").forEach((x) => (x.onclick = () => sharedSheet(L[+x.dataset.sh], d, () => sharedCard(C, d))));
}
function sharedNew(doms, after) {
  const m = sheet("<h3>" + ic("userp") + ' Общий ящик</h3><p class="muted">Например, info или sales. Пароля у общего ящика нет — в него входят участники своими паролями.</p>' +
    '<div class="lbl">Адрес</div><div class="addr"><input id="shl" placeholder="info" autocapitalize="off" autocomplete="off" spellcheck="false"><span>@</span><select id="shd">' + doms.map((x) => "<option>" + e(x) + "</option>").join("") + "</select></div>" +
    '<div class="lbl">Название</div><input id="shn" maxlength="60" placeholder="Отдел продаж"><div class="btns"><button class="big" id="shok">' + ic("plus") + "Создать</button></div>");
  setTimeout(() => m.querySelector("#shl").focus(), 250);
  m.querySelector("#shok").onclick = async () => {
    const a = m.querySelector("#shl").value.trim().toLowerCase() + "@" + m.querySelector("#shd").value;
    try { const z = await call("adm_shared", { op: "add", addr: a, name: m.querySelector("#shn").value.trim() }); m.close(); toast(z.message); after(); } catch (x) { fail(x); }
  };
}
function sharedSheet(g, d, after) {
  const free = d.boxes.map((b) => b.a.toLowerCase()).filter((a) => !g.mem.includes(a));
  const m = sheet("<h3>" + ic("userp") + " " + e(g.a) + '</h3><p class="muted">' + e(g.name || "Общий ящик") + (g.used ? " · " + fmtB(g.used) : "") + "</p>" +
    '<div class="lbl">Участники — видят и разбирают письма</div><div class="list">' + (g.mem.length ? g.mem.map((a) => '<div class="li" style="cursor:default"><span class="tic">' + ic("user") + '</span><div class="t"><div class="a">' + e(a) + '</div></div><button class="sec ib" data-shr="' + e(a) + '" aria-label="Убрать">' + ic("x") + "</button></div>").join("") : '<div class="muted">Пока никого.</div>') + "</div>" +
    (free.length ? '<div class="lbl">Добавить участника</div><div class="row2"><select id="shm">' + free.map((a) => "<option>" + e(a) + "</option>").join("") + '</select><button id="shma">' + ic("plus") + "Добавить</button></div>" : "") +
    '<div class="btns"><button class="sec dng" id="shdel">' + ic("trash") + "Удалить общий ящик</button></div>");
  const mem = async (op, a) => { try { const z = await call("adm_shared", { op: op, addr: g.a, member: a }); toast(z.message); m.close(); after(); } catch (x) { fail(x); } };
  if (m.querySelector("#shma")) m.querySelector("#shma").onclick = () => mem("mem_add", m.querySelector("#shm").value);
  m.querySelectorAll("[data-shr]").forEach((b) => (b.onclick = async () => { if (await ask("Убрать " + b.dataset.shr + " из участников? Письма общего ящика у него пропадут из почты.")) mem("mem_del", b.dataset.shr); }));
  m.querySelector("#shdel").onclick = async () => {
    const ty = await askTyped("Удалить общий ящик?", "Все его письма удалятся без возможности вернуть.", g.a, "Удалить");
    if (ty === null) return;
    try { const z = await call("adm_shared", { op: "del", addr: g.a, typed: ty }); toast(z.message); m.close(); after(); } catch (x) { fail(x); }
  };
}
// Значок «привязан»: к вашему профилю или к чьему-то основному ящику
const lnkChip = (b) => {
  const mb = ME.box ? ME.box.toLowerCase() : "", me = !!mb && (b.lnk === mb || String(b.a).toLowerCase() === mb);
  return (b.rw ? ' <span class="lnkc webc" title="Зарегистрирован на сайте, без MAX">' + ic("globe") + "с сайта</span>" : "") +
    (b.lnk || me ? ' <span class="lnkc' + (me ? " me" : "") + '" title="' + (me ? "Ваш ящик" : "Привязан к " + e(b.lnk)) + '">' + ic("userp") + e(me ? "ваш" : b.lnk.split("@")[0]) + "</span>" : "");
};
// Удаление ящика целиком: письма, папки, календари, контакты, псевдонимы; подтверждение — вписать адрес
async function boxDel(a, after) {
  if (ME.box && ME.box.toLowerCase() === a.toLowerCase()) return toast("Свой ящик здесь не удалить");
  hap("w");
  const ty = await askTyped("Удалить ящик " + a + "?", "Безвозвратно удалятся все письма, папки, календари, контакты и псевдонимы ящика. Вернуть можно только из резервной копии сервера целиком.", a, "Удалить навсегда");
  if (ty === null) return;
  try { const z = await call("adm_mb", { addr: a, op: "del", typed: ty }); toast(z.message || "Ящик удалён"); hap("s"); if (after) after(); } catch (x) { fail(x); }
}
const mbcall = (a, op, extra) => call("adm_mb", Object.assign({ addr: a, op: op }, extra || {}));
async function boxSheet(a, quiet) {
  const sk = quiet ? null : skPage(SK.card(3) + SK.rows(4), "Ящик");
  let b;
  try { b = (await call("box", { addr: a })).box; } catch (x) { if (sk) sk.close(true); return fail(x); }
  if (sk) { if (sk.gone()) return; sk.close(true); quiet = true; }
  const p = pct(b.used, b.q);
  const m = page('<div class="card"><div style="display:flex;gap:12px;align-items:center">' + avatar(b.name, b.a) + '<div style="min-width:0"><h3 style="margin:0;word-break:break-all">' + e(b.a) + '</h3><div class="muted">' + e(b.name || "") + (b.user ? " " + MXI(b.user) : "") + lnkChip(b) + "</div></div></div>" +
    (b.q > 0 ? '<div class="bar"><i class="' + barCls(p) + '" style="width:' + p + '%"></i></div>' : "") +
    '<div class="muted" style="margin-top:4px">' + fmtB(b.used) + (b.q > 0 ? " из " + fmtB(b.q) + " (" + p + "%)" : " · без ограничения") + (b.unread !== null && b.unread !== undefined ? " · " + b.unread + " непрочитанных" : "") + "</div>" +
    '<div class="seen"><h2 style="font-size:15px;margin:12px 0 2px">' + ic("clock") + " Где входил" + "</h2>" + seenHtml(b.seen) + '<div id="bmua"></div></div>' +
    ((b.gh || []).length ? '<div class="row"><span class="k">Рост за месяц</span><span class="v">' + growHtml(b) + "</span></div>" + ((b.gh || []).length > 1 ? '<div class="bgm">' + b.gh.concat([["", b.used]]).map((x, i, A) => { const mx = Math.max(...A.map((y) => y[1]), 1); return '<span title="' + e(fmtB(x[1])) + '"><i style="height:' + Math.max(4, Math.round((x[1] / mx) * 44)) + 'px"></i><small>' + (x[0] ? MON[Number(x[0].slice(5)) - 1].slice(0, 3).toLowerCase() : "сейчас") + "</small></span>"; }).join("") + "</div>" : "") : "") +
    // Главное — двумя кнопками, остальное — строками с пояснением
    '<div class="btns bxmn"><button data-x="pass">' + ic("lock") + 'Новый пароль</button><button class="sec" data-x="quota">' + ic("gauge") + "Размер ящика</button></div>" +
    '<div class="tgs bxls">' + [["apps", "key", "Пароли приложений", b.napp ? "создано: " + b.napp : "отдельный пароль для телефона или программы"], ["alias", "tag", "Псевдонимы", b.aliases || "других адресов нет"], ["log", "list", "Журнал писем", "что пришло и ушло за 3 дня"], ["copy", "copy", "Скопировать письма", "в другой ящик, со всеми папками"]]
      .map((x) => '<button type="button" class="tg lnk" data-x="' + x[0] + '"><span class="tl"><span class="tic">' + ic(x[1]) + '</span><span class="tt">' + x[2] + "<small>" + e(x[3]) + "</small></span></span>" + ic("chev", "chev") + "</button>").join("") + "</div>" +
    '<div class="tgs">' + tgl("fwd", "Пересылка", b.fw ? e(b.fw) + ' · <a href="#" data-ed="fwd">изменить</a>' : "выключена", !!b.fw, "fwd") +
    tgl("vac", "Автоответ", b.vac ? 'включён · <a href="#" data-ed="vac">изменить</a>' : "выключен", !!b.vac, "sun") +
    tgl("send", "Отправка писем", b.send ? "разрешена" : "запрещена — ящик только принимает", !!b.send, "send") + sigRow(b.sig) +
    '<div class="tg lnk" id="bslim"><span class="tl"><span class="tic">' + ic("zap") + '</span><span class="tt">Порог отправки<small>' + (b.slim === null || b.slim === undefined ? "общий: " + (b.slg ? b.slg + " писем в час" : "не следим") : b.slim ? "свой: " + b.slim + " писем в час" : "без порога") + "</small></span></span>" + ic("chev", "chev") + "</div>" +
    (ME.box && ME.box.toLowerCase() === a.toLowerCase() ? "" : tgl("pmust", "Сменить пароль при входе", b.pmust ? "ждём: на сайте откроется только смена пароля" : "на сайте попросим придумать новый", !!b.pmust, "lock")) +
    (b.tfa ? '<div class="tg lnk" id="btfa"><span class="tl"><span class="tic">' + ic("shield") + '</span><span class="tt">Второй фактор включён<small>потерян телефон — сбросить</small></span></span>' + ic("chev", "chev") + "</div>" : "") + "</div>" +
    '<div class="btns"><button class="sec" id="pvo">' + ic("eye") + "Открыть как пользователь</button>" +
    // Администратор, вошедший через MAX, может назвать ящик своим: тогда при входе откроется почта
    (!ME.web && ME.box !== a && !b.user ? '<button class="sec" id="lme">' + ic("userp") + (ME.box ? "Сделать моим ящиком" : "Это мой ящик") + "</button>" : "") + "</div>" +
    // Привязка к профилю: свой — «Отвязать», чужой — кто владелец; не привязан — «Привязать к моему профилю»
    (b.lnk ? '<div class="row bxl"><span class="k">' + ic("userp") + "Привязан к</span><span class=\"v\">" + e(ME.box && b.lnk === ME.box.toLowerCase() ? "вашему профилю" : b.lnk) + ' · <a href="#" id="bunl">отвязать</a></span></div>'
      : ME.box && ME.box.toLowerCase() !== a.toLowerCase() ? '<div class="btns"><button class="sec" id="blnk">' + ic("userp") + "Привязать к моему профилю</button></div>" : "") +
    (ME.box && ME.box.toLowerCase() === a.toLowerCase() ? "" : '<div class="btns bxdz"><button class="sec dng" id="bdel">' + ic("trash") + "Удалить ящик</button></div>") + "</div>" +
    '<div id="bmore">' + SK.card(3) + SK.card(2) + "</div>", "Ящик", quiet);
  call("box_more", { addr: a }).then((d) => { const el = m.querySelector("#bmore"); if (el) { el.innerHTML = moreHtml(d, true); bindMore(el, d); } const mu = m.querySelector("#bmua"); if (mu) { mu.innerHTML = muaChips(d.mua, a); muaBind(mu, again); } },
    (x) => { const el = m.querySelector("#bmore"); if (el) el.innerHTML = '<div class="card muted">Подробности не загрузились: ' + e(x.message) + "</div>"; });
  m.querySelector("#pvo").onclick = () => { m.close(); previewStart(a, b.user || b.name); };
  if (m.querySelector("#blnk")) m.querySelector("#blnk").onclick = async () => { try { const z = await call("adm_mb", { addr: a, op: "link" }); hap("n", "success"); toast(z.message); again(); if (TAB === "boxes") vBoxes(); } catch (x) { fail(x); } };
  if (m.querySelector("#bunl")) m.querySelector("#bunl").onclick = async (ev) => { ev.preventDefault(); if (!(await ask("Отвязать " + a + " от " + b.lnk + "? Ящик и письма останутся, он пропадёт из переключателя в «Почте»."))) return; try { const z = await call("adm_mb", { addr: a, op: "unlink" }); toast(z.message); again(); if (TAB === "boxes") vBoxes(); } catch (x) { fail(x); } };
  if (m.querySelector("#bdel")) m.querySelector("#bdel").onclick = () => boxDel(a, () => { m.close(); vBoxes(); });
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
  m.querySelector("[data-sig]").onclick = () => sigSheet(b.sig, b.name, a, async (t, l) => { await mbcall(a, "sig", { text: t, logo: l }); again(); },
    { logo: b.sigl, tpl: () => call("adm_sigtpl", { op: "get", dom: a.split("@")[1] }).then((r) => (r.tpl && r.tpl.text ? Object.assign({}, r.tpl, { text: r.tpl.text.replace(/\{name\}/g, b.name || "").replace(/\{addr\}/g, a) }) : r.tpl)) });
  m.querySelector("#bslim").onclick = async () => {
    const v = await askText("Порог отправки для " + a, "Писем на внешние адреса в час. Пусто — общий порог сервера (" + (b.slg || "выключен") + "), 0 — не следить. Ближе к порогу владелец получит предупреждение в MAX.", b.slim === null || b.slim === undefined ? "" : String(b.slim), "Сохранить");
    if (v === null) return;
    try { const z = await mbcall(a, "slim", { n: v.trim() }); toast(z.message); again(); } catch (y) { fail(y); }
  };
  if (m.querySelector("#btfa")) m.querySelector("#btfa").onclick = async () => {
    if (!(await ask("Выключить второй фактор у " + a + "? Делайте это, только если владелец потерял телефон и резервные коды — и вы уверены, что просит именно он. Входы на сайте завершатся."))) return;
    try { const z = await mbcall(a, "tfa_off"); toast(z.message); again(); } catch (y) { fail(y); }
  };
  const act = {
    pass: async () => { passSheet(a, false); },
    pmust: async () => {
      if (!b.pmust && !(await ask("Попросить " + a + " сменить пароль? При следующем открытии сайта почты откроется только смена пароля. Почтовые программы работают со старым, пока его не сменят."))) return again();
      const z = await mbcall(a, "pmust", { on: !b.pmust }); toast(z.message); again();
    },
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
// Шаблон подписи для домена: пользователи подставляют его кнопкой «Шаблон», администратор — всем сразу
async function domSigSheet(doms, dom) {
  let r;
  try { r = await call("adm_sigtpl", { op: "get", dom: dom }); } catch (x) { return fail(x); }
  const t = r.tpl || {};
  let logo = "keep", lsrc = t.logo || "";
  const m = sheet("<h3>" + ic("pen") + ' Подпись домена</h3><p class="muted">Общий вид подписи для всех ящиков домена. <code>{name}</code> заменится именем владельца, <code>{addr}</code> — адресом.</p>' +
    (doms.length > 1 ? '<div class="seg" id="dsd">' + doms.map((x) => '<button data-dd="' + e(x) + '" class="' + (x === dom ? "on" : "") + '">' + e(x) + "</button>").join("") + "</div>" : "") +
    '<textarea id="dst" rows="5" placeholder="С уважением,\n{name}\nООО «Ромашка» · +7 900 000-00-00\n{addr}">' + e(t.text || "") + "</textarea>" +
    '<div class="sgl"><div class="sgi" id="dsi"></div><div class="sgb"><label class="btn sec">' + ic("img") + '<span>Логотип</span><input type="file" accept="image/png,image/jpeg,image/webp" hidden id="dsf"></label><button class="sec" id="dslx">' + ic("x") + "Убрать</button></div></div>" +
    '<div class="btns"><button id="dss">' + ic("check") + 'Сохранить</button><button class="sec" id="dsa">' + ic("userp") + "Применить ко всем ящикам</button></div>");
  const li = m.querySelector("#dsi"), show = () => { li.innerHTML = lsrc ? '<img src="' + e(lsrc) + '" alt="">' : '<span class="muted">Без логотипа</span>'; m.querySelector("#dslx").hidden = !lsrc; };
  show();
  m.querySelectorAll("[data-dd]").forEach((b) => (b.onclick = () => { m.close(); domSigSheet(doms, b.dataset.dd); }));
  m.querySelector("#dsf").onchange = async (ev) => { const f = ev.target.files[0]; if (!f) return; try { lsrc = logo = await logoPng(f); show(); } catch (x) { fail(x); } };
  m.querySelector("#dslx").onclick = () => { lsrc = ""; logo = ""; show(); };
  const saveT = async () => { const z = await call("adm_sigtpl", { op: "set", dom: dom, text: m.querySelector("#dst").value.replace(/\s+$/, ""), logo: logo }); logo = "keep"; return z; };
  m.querySelector("#dss").onclick = async () => { try { toast((await saveT()).message); m.close(); } catch (x) { fail(x); } };
  m.querySelector("#dsa").onclick = async () => {
    if (!(await ask("Заменить подпись у всех ящиков " + dom + "? Свои подписи пользователей будут заменены шаблоном."))) return;
    try { await saveT(); const z = await call("adm_sigtpl", { op: "apply", dom: dom }); toast(z.message); m.close(); } catch (x) { fail(x); }
  };
}

// Домен: сколько ящиков, размер новых ящиков и лимит на весь домен
// Почтовые домены — карточка раздела «Домены и DNS»
function domCard(d) {
  const ssl = DASHD ? DASHD.ssl : null;
  return '<div class="chead dmh c1"><h2><span>Почтовые домены</span>' + hcnt(d.domains.length) + '</h2><span><button id="dadd">' + ic("plus") + 'Добавить</button><button class="sec ib" id="dmore" title="Ещё" aria-label="Ещё">' + ic("more") + '</button></span></div><div class="dmcs">' +
    d.domains.map((x) => { const q = domQ(d, x); return '<div class="card dmc" data-dom="' + e(x) + '" role="button" tabindex="0"><div class="dmt"><span class="tic">' + ic("globe") + '</span><div class="t"><b>' + e(x) + '</b><div class="muted">' + q.n + " " + plural(q.n, "ящик", "ящика", "ящиков") +
      " · новым " + (q.def > 0 ? q.def + " ГБ" : "без ограничения") + "</div></div>" + ic("chev", "chev") + '</div><div class="dmpl">' + dmPlain(null, ssl) + '</div><details class="dmtx"><summary>Технические записи' + ic("chev", "chev") + '</summary><div class="dmbs">' + DMB.map((y) => dmBadge(y[0], "wait")).join("") + (ssl === null || ssl === undefined ? "" : dmBadge("SSL", ssl >= 7 ? "ok" : "miss", "ещё " + ssl + " дн.")) + "</div></details>" +
      (q.lim ? usage(q.alloc, q.lim * 1073741824, "роздано ") : "") + '<div class="dmf"><span class="muted"></span><button class="sec" data-ddns="' + e(x) + '" title="DNS-записи домена: что вписать у регистратора">' + ic("globe") + "DNS-записи</button></div></div>"; }).join("") + "</div>";
}
function bindDom(M, d) {
  M.querySelector("#dadd").onclick = () => domainAdd();
  M.querySelector("#dmore").onclick = () => {
    const s = menuSheet("<h3>" + ic("globe") + ' Домены</h3><div class="mmenu"><button id="dsig">' + ic("pen") + 'Подпись домена</button><button id="dbot">' + ic("list") + "Все домены</button></div>");
    s.querySelector("#dsig").onclick = () => { s.close(); domSigSheet(d.domains, d.domains[0]); };
    s.querySelector("#dbot").onclick = () => { s.close(); botPage("e/domains", "Все домены"); };
  };
  M.querySelectorAll("[data-dom]").forEach((x) => (x.onclick = () => domQSheet(d, x.dataset.dom)));
  M.querySelectorAll("[data-ddns]").forEach((b) => (b.onclick = (ev) => { ev.stopPropagation(); hap("s"); domDnsPage(b.dataset.ddns); }));
  M.querySelectorAll(".dmtx").forEach((x) => (x.onclick = (ev) => ev.stopPropagation()));
  // Кольцо «готово N из M» у каждого домена — без захода внутрь; по нажатию — сразу экран DNS
  let miss = 0;
  M.querySelectorAll("[data-dom]").forEach((li) => {
    const dom = li.dataset.dom, t = li.querySelector(".tic");
    call0("adm_domdns", { dom: dom }).then((r) => {
      if (!li.isConnected || !r || !r.rows) return;
      const req = r.rows.filter((x) => x.req), ok = req.filter((x) => x.st === "ok").length, p = Math.round((ok / Math.max(1, req.length)) * 100);
      const rg = document.createElement("button"); rg.type = "button";
      rg.className = "ddr sm" + (ok === req.length ? " done" : ok < req.length - 2 ? " low" : "");
      rg.style.setProperty("--p", p); rg.title = ok === req.length ? "DNS: все записи на месте" : "DNS: готово " + ok + " из " + req.length + " — нажмите, что добавить";
      rg.setAttribute("aria-label", rg.title); rg.innerHTML = "<b>" + ok + "</b><small>из " + req.length + "</small>";
      rg.onclick = (ev) => { ev.stopPropagation(); hap("s"); domDnsPage(dom); };
      t.replaceWith(rg);
      domBadges(li, r.rows); li.querySelector(".dmpl").innerHTML = dmPlain(r.rows, DASHD ? DASHD.ssl : null);
      const mu = li.querySelector(".dmf .muted"); if (mu) mu.innerHTML = ok < req.length ? '<b style="color:var(--warn)">Не хватает записей: ' + (req.length - ok) + "</b>" : "Все записи на месте";
      // Проверка сервера смотрит не все записи: строка сверху не должна говорить «в порядке», когда у домена чего-то не хватает
      miss += req.length - ok; const hd = M.querySelector(":scope>.cfgh");
      if (miss && hd && !hd.classList.contains("bad")) { cvrSet(hd, "warn", "Не хватает записей DNS: " + miss, "Покажу, что именно вписать у регистратора"); const a = hd.querySelector("#cva"); if (a) a.innerHTML = ic("pen") + "Исправить записи"; }
    }).catch(() => li.querySelectorAll(".dmb.wait").forEach((x) => x.remove()));
  });
}
function domQ(d, x) {
  const c = (d.dq || {})[x] || {}, bx = d.boxes.filter((b) => b.a.endsWith("@" + x));
  return { n: bx.length, def: c.def != null ? c.def : d.quota || 0, own: c.def != null, lim: c.lim || 0, alloc: bx.reduce((s, b) => s + (b.q > 0 ? b.q : b.used || 0), 0) };
}
const DLIM = [10, 50, 100, 500, 0];
function domQSheet(d, x) {
  const q = domQ(d, x);
  let lim = q.lim;
  const m = sheet("<h3>" + ic("globe") + " @" + e(x) + '</h3><p class="muted">' + q.n + " " + plural(q.n, "ящик", "ящика", "ящиков") + " · роздано " + fmtB(q.alloc) + (q.lim ? " из " + q.lim + " ГБ" : "") + "</p>" +
    '<div class="lbl">Размер новых ящиков</div><div id="dqd"></div><div class="muted" style="margin-top:6px">Так создаются ящики этого домена: в панели (можно поменять), в боте и при регистрации.</div>' +
    '<div class="lbl">Лимит домена</div><div class="chips qchips">' + DLIM.map((g) => '<button type="button" class="chip' + (g === lim ? " on" : "") + '" data-l="' + g + '">' + (g ? g + " ГБ" : "∞ Без лимита") + "</button>").join("") +
    '<button type="button" class="chip' + (DLIM.includes(lim) ? "" : " on") + '" data-l="x">' + ic("pen") + 'Другой</button></div><input type="number" class="qx" id="dqx" min="1" max="100000" inputmode="numeric" placeholder="Сколько ГБ на весь домен"' + (DLIM.includes(lim) ? " hidden" : ' value="' + lim + '"') + ">" +
    '<div class="muted" style="margin-top:6px">Сколько всего можно раздать ящикам домена — например, по договору с клиентом. При лимите у каждого ящика должен быть размер.</div>' +
    '<div class="btns"><button id="dqs">' + ic("check") + 'Сохранить</button><button class="sec" id="dqb">' + ic("list") + "Домен в боте</button></div>");
  const dp = qPicker(m.querySelector("#dqd"), q.def, null), lx = m.querySelector("#dqx");
  m.querySelectorAll("[data-l]").forEach((b) => (b.onclick = () => {
    m.querySelectorAll("[data-l]").forEach((y) => y.classList.toggle("on", y === b));
    lx.hidden = b.dataset.l !== "x"; if (!lx.hidden) lx.focus(); else lim = +b.dataset.l;
  }));
  m.querySelector("#dqb").onclick = () => { m.close(); botPage("e/domains", "Домены"); };
  m.querySelector("#dqs").onclick = async () => {
    const def = dp.val(), l = lx.hidden ? lim : parseInt(lx.value, 10);
    if (!Number.isInteger(def)) return toast("Выберите размер новых ящиков", true);
    if (!Number.isInteger(l) || l < 0) return toast("Лимит — целое число ГБ", true);
    try { const r = await call("adm_domq", { dom: x, def: def, lim: l }); toast(r.message); m.close(); go(TAB); } catch (y) { fail(y); }
  };
}
// DNS-записи почтового домена: что вписать у регистратора — с копированием и проверкой.
// wait — домен только что добавлен: ждём, пока сервер его подключит
const DNSW = {
  MX: "Куда доставлять почту для домена", A: "Адрес сервера", PTR: "Обратная запись IP — без неё письма уходят в спам",
  spf: "Какие серверы могут отправлять письма от имени домена", dmarc: "Что делать с поддельными письмами от имени домена", dkim: "Цифровая подпись писем",
  SRV: "Автонастройка почтовых программ", CNAME: "Автонастройка почтовых программ", sts: "Защищённая доставка (MTA-STS)", rpt: "Отчёты о защищённой доставке",
};
const dnsWhy = (r) => (r.t === "TXT" ? (/^v=spf1/i.test(r.v) ? DNSW.spf : /^v=DMARC1/i.test(r.v) ? DNSW.dmarc : /_domainkey/.test(r.full) ? DNSW.dkim : /^v=STSv1/i.test(r.v) ? DNSW.sts : /^v=TLSRPT/i.test(r.v) ? DNSW.rpt : "Служебная запись") : DNSW[r.t] || "");
// Подсказка по регистратору — по NS-серверам зоны
function dnsReg(ns) {
  const s = (ns || []).join(" ").toLowerCase();
  const R = [[/cloudflare/, "Cloudflare", "DNS → Records → «Add record». У записей A выключите оранжевое облако — должно быть «DNS only»."],
    [/reg\.ru/, "Рег.ру", "«Домены» → домен → «DNS-серверы и управление зоной» → «Добавить запись»."],
    [/timeweb/, "Timeweb", "«Домены и SSL» → домен → «Настройки DNS» → «Добавить запись»."],
    [/beget/, "Beget", "Раздел «DNS» → домен → «Редактировать» у нужного типа записи."],
    [/nic\.ru/, "RU-CENTER", "«DNS-хостинг» → «Управление DNS-зонами» → домен → «Добавить новую запись», затем «Выгрузить зону»."],
    [/yandex/, "Яндекс 360", "admin.yandex.ru → «Домены» → домен → «DNS-записи» → «Добавить»."],
    [/selectel/, "Selectel", "«DNS-хостинг» → зона → «Добавить запись»."],
    [/sprinthost|ns\d?\.spaceweb|jino|hostland|masterhost|ihc/, "ваш хостинг", "Раздел «DNS» или «Управление зоной» в панели хостинга."],
    [/domaincontrol|godaddy/, "GoDaddy", "My Products → домен → DNS → «Add New Record»."],
    [/namecheap|registrar-servers/, "Namecheap", "Domain List → Manage → Advanced DNS → «Add new record»."]];
  for (const x of R) if (x[0].test(s)) return { n: x[1], h: x[2] };
  return null;
}
// Обычный SVG → SVG Tiny PS, который принимают почтовые службы: версия, название, без скриптов, растра и внешних ссылок
function svgTiny(src, dom) {
  if (src.length > 200000) throw new Error("Файл больше 200 КБ — упростите логотип");
  const D = new DOMParser().parseFromString(src, "image/svg+xml"), r = D.documentElement;
  if (!r || r.nodeName !== "svg" || D.querySelector("parsererror")) throw new Error("Это не SVG-файл");
  if (r.querySelector("image, foreignObject")) throw new Error("Внутри логотипа — обычная картинка. Нужен векторный SVG: линии и фигуры");
  if (!r.getAttribute("viewBox")) { const a = parseFloat(r.getAttribute("width")), b = parseFloat(r.getAttribute("height")); if (!(a > 0 && b > 0)) throw new Error("У логотипа не указан размер (viewBox)"); r.setAttribute("viewBox", "0 0 " + a + " " + b); }
  const v = r.getAttribute("viewBox").trim().split(/[\s,]+/).map(Number);
  if (Math.abs(v[2] - v[3]) > Math.max(v[2], v[3]) * 0.02) throw new Error("Логотип должен быть квадратным — сейчас " + Math.round(v[2]) + "×" + Math.round(v[3]));
  r.querySelectorAll("script, animate, animateTransform, animateMotion, set, metadata, a, iframe, audio, video").forEach((x) => (x.nodeName === "a" ? x.replaceWith(...x.childNodes) : x.remove()));
  [r, ...r.querySelectorAll("*")].forEach((x) => [...x.attributes].forEach((t) => { if (/^on/i.test(t.name) || /^(inkscape|sodipodi):/.test(t.name) || t.name === "xml:space" || (/href$/i.test(t.name) && !t.value.startsWith("#"))) x.removeAttributeNode(t); }));
  for (const k of ["x", "y", "overflow"]) r.removeAttribute(k);
  r.setAttribute("version", "1.2"); r.setAttribute("baseProfile", "tiny-ps");
  r.querySelectorAll(":scope > title").forEach((x) => x.remove());
  const t = D.createElementNS("http://www.w3.org/2000/svg", "title"); t.textContent = dom; r.insertBefore(t, r.firstChild);
  return new XMLSerializer().serializeToString(r).replace(/<!--[\s\S]*?-->/g, "");
}
async function domDnsPage(dom, o) {
  o = o || {};
  const pg = page('<div id="ddw">' + SK.steps() + SK.rows(5) + "</div>", "DNS · " + dom);
  const w = pg.querySelector("#ddw");
  let R = null, tm = 0, t0 = Date.now(), busy = false;
  // Что раскрыто: страница перерисовывается сама раз в 30 секунд и не должна это сбрасывать
  const OP = { how: wide(), ok: wide() };
  const st = { ok: ["check", "Работает", "ok"], miss: ["plus", "Нужно добавить", "bad"], diff: ["x", "Стоит другое значение", "warn"] };
  const cp = (v, t) => '<button class="dcp" data-cp="' + e(v) + '" title="Скопировать ' + t + '" aria-label="Скопировать ' + t + '">' + ic("copy") + "</button>";
  const fld = (k, v, t, mono) => '<div class="dfl"><span class="k">' + k + '</span><span class="v' + (mono ? " mono" : "") + '">' + e(v) + "</span>" + cp(v, t) + "</div>";
  const txtParts = (v) => (v.match(/.{1,250}/g) || []).map((x) => '"' + x + '"').join(" ");
  const card = (r) => {
    const s = st[r.st] || st.miss, opt = !r.req;
    return '<div class="dnr s-' + r.st + (opt ? " opt" : "") + '"><div class="dnh"><span class="dtp">' + e(r.t) + '</span><span class="dwh">' + e(dnsWhy(r)) + (r.dk === "pending" ? ' <i class="dkt new">новый ключ</i>' : r.dk === "retiring" ? ' <i class="dkt old">старый ключ</i>' : "") + '</span><span class="dst ' + s[2] + '">' + ic(s[0]) + (r.st !== "ok" && opt ? "По желанию" : s[1]) + "</span></div>" +
      (r.ptr ? '<div class="muted dptr">' + (r.nat ? "Делает интернет-провайдер (владелец IP): напишите в поддержку." : "В панели VPS («PTR», «rDNS», «Обратная зона») или через поддержку хостинга.") + " Это не у регистратора домена.</div>" +
          fld("IP", r.n, "IP", true) + fld("Имя", r.v, "имя", true) + '<div class="dfl dreq"><span class="k">Текст</span><span class="v">Прошу настроить PTR (обратную DNS-запись) для IP ' + e(r.n) + " на имя " + e(r.v) + "</span>" + cp("Прошу настроить PTR (обратную DNS-запись) для IP " + r.n + " на имя " + r.v + ".", "текст") + "</div>"
        : fld("Имя", r.n, "имя") + (r.pr ? fld("Приоритет", r.pr, "приоритет") : "") + (r.w ? fld("Вес", r.w, "вес") : "") + (r.port ? fld("Порт", r.port, "порт") : "") + fld("Значение", r.v, "значение", true) + (r.t === "TXT" && r.v.length > 120 ? '<div class="muted dprh">Длина ' + r.v.length + " " + plural(r.v.length, "символ", "символа", "символов") + " — копируйте кнопкой, не вручную; у регистратора должно получиться столько же.</div>" : "")) +
      (r.t === "TXT" && r.v.length > 255 ? '<div class="dfl dtxp"><span class="k">Частями</span><span class="v mono">' + e(txtParts(r.v)) + "</span>" + cp(txtParts(r.v), "значение частями") + '</div><div class="muted dprh">Если регистратор не принимает строку длиннее 255 символов — вставьте это значение целиком, с кавычками.</div>' : "") +
      (r.st === "diff" && r.cut ? '<div class="dcur">' + ic("x") + "<div><b>Запись обрезана:</b> в DNS только " + r.cut + " символов из " + r.v.replace(/ /g, "").length + ". Регистратор сократил длинное значение — подпись писем не сходится, Gmail кладёт их в спам. Удалите запись и добавьте заново значением «Частями» выше.</div></div>" : "") +
      (r.st === "diff" && r.cur && !r.cut ? '<div class="dcur">' + ic("x") + "<div><b>Сейчас в DNS:</b> " + e(r.cur).replace(/\n/g, "<br>") + "<br>" + (r.t === "TXT" && /^v=spf1/i.test(r.v) ? "SPF на домене может быть только одна — замените её значением выше." : r.t === "MX" ? "Удалите старые MX-записи (от прежней почты) и оставьте эту." : "Замените на значение выше.") + "</div></div>" : "") + "</div>";
  };
  // Смена ключей DKIM: новые ключи «ожидают» → записи в DNS → переключение; старые неделю остаются в DNS
  const dkCard = () => {
    const k = (R.ex || {}).dkim;
    if (!k || !k.keys || !k.keys.length) return "";
    const dt = (s) => new Date(s * 1000).toLocaleDateString("ru-RU", { day: "numeric", month: "long" });
    const miss = k.keys.filter((x) => x.st === "pending" && !x.dns).length;
    let body, btn = "";
    if (k.pend) {
      body = k.ready ? "Записи новых ключей уже видны в DNS. Переключите подпись — письма начнут подписываться новыми ключами, а старые ещё 7 дней останутся в DNS для писем в пути."
        : "Добавьте у регистратора " + (miss === 1 ? "запись" : miss + " " + plural(miss, "запись", "записи", "записей")) + " с пометкой «новый ключ» выше. Пока их нет в DNS, письма подписываются старыми ключами — ничего не сломается.";
      btn = '<button id="dka"' + (k.ready ? "" : " disabled") + ">" + ic("check") + 'Переключить подпись</button><button class="sec" id="dkc">Отменить</button>';
    } else if (k.till) {
      body = "Письма подписываются новыми ключами с " + dt(k.since) + ". Старые ключи Stalwart удалит " + dt(k.till) + " — после этого удалите у регистратора записи с пометкой «старый ключ».";
    } else {
      body = "Ключам " + k.age + " " + plural(k.age, "день", "дня", "дней") + ". " + (k.age >= 365 ? "Пора сменить: ключи подписи принято менять раз в год." : "Менять ключи принято раз в год — js-mail напомнит.");
      btn = '<button class="' + (k.age >= 365 ? "" : "sec") + '" id="dkn">' + ic("key") + "Сменить ключ</button>";
    }
    return '<div class="lbl">Ключ подписи DKIM</div><div class="card dkc' + (k.age >= 365 && !k.pend ? " st-warn" : "") + '"><div class="muted">' + body + "</div>" + (btn ? '<div class="btns">' + btn + "</div>" : "") + "</div>";
  };
  const dkRun = async (op, b) => {
    if (op === "new" && !(await ask("Сменить ключ подписи DKIM для " + dom + "? Сначала создадутся новые ключи — их записи нужно будет добавить у регистратора. Подпись переключится, только когда записи появятся в DNS.", { ok: "Создать ключи" }))) return;
    if (op === "cancel" && !(await ask("Отменить смену ключей? Новые ключи удалятся, их записи у регистратора можно будет удалить.", { ok: "Отменить смену", danger: true }))) return;
    if (b) b.disabled = true;
    try {
      await call("adm_dkim", { dom: dom, op: op });
      hap("n", "success");
      toast(op === "new" ? "Новые ключи созданы — добавьте записи в DNS" : op === "activate" ? "Письма подписываются новыми ключами" : "Смена ключей отменена");
      await load(false);
    } catch (x) { fail(x); if (b) b.disabled = false; }
  };
  // DNSSEC и BIMI — по желанию: подпись ответов DNS и логотип отправителя в почтовых программах
  const exCard = () => {
    const x = R.ex || {};
    if (!x.dnssec) return "";
    const row = (s, t, d) => '<div class="dxr"><span class="dxi ' + s + '">' + ic(s === "ok" ? "check" : s === "warn" ? "x" : "plus") + "</span><div><b>" + t + '</b><div class="muted">' + d + "</div></div></div>";
    const sec = x.dnssec === "on" ? row("ok", "DNSSEC включён", "Ответы DNS подписаны — подменить адрес сервера или MX-запись по дороге нельзя.")
      : x.dnssec === "nods" ? row("warn", "DNSSEC: не хватает DS-записи", "Зона подписана, но регистратор не получил DS-запись — защита не действует. Скопируйте DS из панели DNS-хостинга в панель регистратора (или включите DNSSEC там, где куплен домен).")
      : row("off", "DNSSEC выключен", "Подпись ответов DNS. Включается у регистратора или DNS-хостинга одной настройкой; на доставку писем не влияет, но защищает от подмены записей.");
    const strict = x.dmarc === "quarantine" || x.dmarc === "reject";
    // Свой логотип: файл лежит на этом же сервере, запись для DNS — готовая
    const rec = x.logo ? "v=BIMI1; l=" + x.logo : "", live = x.bimi && x.logo && x.bimi.includes(x.logo);
    const vmc = '<div class="muted" style="margin-top:6px">Gmail и Apple показывают логотип только с платным сертификатом (VMC или CMC); остальные службы решают сами.</div>';
    const upb = '<div class="btns"><button class="sec" id="bmu">' + ic("plus") + (x.logo ? "Заменить логотип" : "Загрузить логотип (SVG)") + "</button>" + (x.logo ? '<button class="sec" id="bmd">' + ic("trash") + "Убрать</button>" : "") + "</div>";
    const bimi = x.logo ? row(live ? "ok" : "warn", live ? "Логотип домена подключён" : "Логотип загружен — добавьте запись в DNS", '<img class="bmi" src="' + e(x.logo) + '?' + Date.now() + '" alt="Логотип">' + (live ? "" : fld("Имя", "default._bimi", "имя") + fld("Тип", "TXT", "тип") + fld("Значение", rec, "значение", true)) +
        (strict ? "" : "<div>Нужен DMARC с политикой quarantine или reject — сейчас " + (x.dmarc ? "p=" + e(x.dmarc) : "DMARC не найден") + ".</div>") + vmc + upb)
      : x.bimi ? row("ok", "Логотип BIMI есть", '<span class="mono">' + e(x.bimi) + "</span>")
      : row("off", "Логотип BIMI", strict ? 'Почтовые программы могут показывать ваш логотип рядом с письмами. Загрузите квадратный логотип в SVG — сервер разместит его и даст готовую запись для DNS.' + vmc + upb
        : "Нужен DMARC с политикой quarantine или reject — сейчас " + (x.dmarc ? "p=" + e(x.dmarc) : "DMARC не найден") + ".");
    return '<div class="lbl">Дополнительная защита</div><div class="card dxc">' + sec + bimi + "</div>";
  };
  const bimiBind = () => {
    const up = w.querySelector("#bmu"), dl = w.querySelector("#bmd");
    if (up) up.onclick = () => {
      const i = document.createElement("input"); i.type = "file"; i.accept = ".svg,image/svg+xml";
      i.onchange = async () => {
        const f = i.files[0]; if (!f) return;
        try { const z = await call("adm_bimi", { dom: dom, op: "set", svg: svgTiny(await f.text(), dom) }); hap("n", "success"); toast(z.message); await load(false); } catch (x) { fail(x); }
      };
      i.click();
    };
    if (dl) dl.onclick = async () => { if (!(await ask("Убрать логотип домена? Запись default._bimi у регистратора тоже нужно будет удалить."))) return; try { const z = await call("adm_bimi", { dom: dom, op: "del" }); toast(z.message); await load(false); } catch (x) { fail(x); } };
  };
  const zoneTxt = () => R.rows.filter((r) => !r.ptr).map((r) => r.full + ".\t3600\tIN\t" + r.t + "\t" + (r.t === "TXT" ? '"' + r.v + '"' : (r.pr ? r.pr + " " : "") + (r.w ? r.w + " " + r.port + " " : "") + r.v + (/^(MX|SRV|CNAME)$/.test(r.t) ? "." : ""))).join("\n");
  const draw = () => {
    const req = R.rows.filter((r) => r.req), okN = req.filter((r) => r.st === "ok").length, opt = R.rows.filter((r) => !r.req), reg = dnsReg(R.ns), done = okN === req.length;
    const zones = [...new Set(req.filter((r) => !r.ptr).map((r) => r.zone))];
    w.innerHTML = '<div class="card ddh' + (done ? " st-ok" : "") + '"><div class="ddt"><div class="ddr" style="--p:' + Math.round((okN / Math.max(1, req.length)) * 100) + '"><b>' + okN + "</b><small>из " + req.length + "</small></div><div>" +
      "<h3>" + (done ? "Домен готов к почте" : "Готово " + okN + " из " + req.length + " записей") + '</h3><div class="muted">' + (done ? "Все обязательные записи на месте — письма с @" + e(dom) + " будут доходить и не попадать в спам." : "Добавьте записи у регистратора домена " + e(zones.join(", ") || R.zone) + ". Статус обновляется сам, пока страница открыта.") + "</div>" +
      '<div class="muted ddc" id="ddc"></div></div></div>' + (R.un ? '<div class="tcy">DNS-серверы не ответили на часть запросов (" + R.un + "). Отметки «нет записи» могут быть неверными — проверьте ещё раз через минуту.</div>' : "") + '<div class="btns"><button id="ddr">' + ic("refresh") + 'Проверить сейчас</button><button class="sec" id="ddz">' + ic("copy") + "Всё одним текстом</button></div></div>" +
      '<details class="card ddi" data-op="how"' + (OP.how ? " open" : "") + "><summary><h2>" + ic("help") + " Где вписывать" + (reg ? '<small class="muted">' + e(reg.n) + "</small>" : "") + ic("chev", "chev") + "</h2></summary>" + (reg ? '<p><b>' + e(reg.n) + ":</b> " + e(reg.h) + "</p>" : "<p>В панели компании, где куплен домен: раздел «DNS», «Управление зоной» или «DNS-записи» → «Добавить запись».</p>") +
      '<ul class="ddl"><li><b>Имя</b> (хост, поддомен) — как в карточке; <b>@</b> — сам домен. Домен к имени дописывать не нужно.</li><li><b>Значение</b> — целиком, без кавычек. Точка в конце не нужна (если панель просит — поставьте).</li><li>У MX и SRV приоритет, вес и порт — отдельными полями. TTL — любой.</li><li>Новые записи видны через 5–60 минут, иногда до суток.</li></ul>' +
      (R.ns.length ? '<div class="muted">DNS-серверы зоны: ' + R.ns.map(e).join(", ") + "</div>" : "") + "</details>" +
      // Сначала то, что нужно исправить; работающие записи — ниже, на телефоне свёрнуты
      (done ? "" : '<div class="lbl">Нужно исправить: ' + (req.length - okN) + "</div>" + req.filter((r) => r.st !== "ok").map(card).join("")) +
      (okN ? '<details class="ddo" data-op="ok"' + (OP.ok ? " open" : "") + '><summary class="lbl">Уже работают: ' + okN + "</summary>" + req.filter((r) => r.st === "ok").map(card).join("") + "</details>" : "") +
      (opt.length ? '<details class="ddo" data-op="opt"' + ((OP.opt === undefined ? done : OP.opt) ? " open" : "") + '><summary class="lbl">По желанию: автонастройка программ и защита доставки · ' + opt.filter((r) => r.st === "ok").length + " из " + opt.length + "</summary>" + opt.map(card).join("") + "</details>" : "") +
      dkCard() + exCard() +
      '<div class="muted ddf">⛔ Не создавайте AAAA-запись для ' + e(R.host) + ": почта работает только по IPv4.</div>";
    pg.querySelectorAll("[data-cp]").forEach((b) => (b.onclick = () => { hap("s"); copyText(b.dataset.cp); b.classList.add("on"); setTimeout(() => b.classList.remove("on"), 1200); }));
    pg.querySelector("#ddr").onclick = () => load(true);
    pg.querySelectorAll("[data-op]").forEach((x) => (x.ontoggle = () => { OP[x.dataset.op] = x.open; }));
    [["#dkn", "new"], ["#dka", "activate"], ["#dkc", "cancel"]].forEach(([s, op]) => { const b = pg.querySelector(s); if (b) b.onclick = () => dkRun(op, b); });
    bimiBind();
    pg.querySelector("#ddz").onclick = () => copyText(zoneTxt(), "Записи скопированы — формат зоны BIND, подходит для импорта");
    tick();
  };
  const tick = () => { const c = pg.querySelector("#ddc"); if (c) { const s = Math.round((Date.now() - t0) / 1000); c.textContent = "Проверено " + (s < 10 ? "только что" : s < 60 ? s + " с назад" : Math.round(s / 60) + " мин назад") + (busy ? " · проверяю…" : ""); } };
  // first — открытие страницы: прошлый результат сразу, следом свежая проверка
  const load = async (loud, first) => {
    if (busy || !pg.isConnected) return;
    busy = true; tick();
    const b = pg.querySelector("#ddr"); if (b) b.disabled = true;
    try {
      const r = await call0("adm_domdns", { dom: dom, op: first ? "peek" : "now" });
      const was = R ? R.rows.filter((x) => x.req && x.st === "ok").length : -1;
      R = r; t0 = Date.now() - (r.age || 0) * 1000; busy = false; draw();
      const now = R.rows.filter((x) => x.req && x.st === "ok").length;
      if (was >= 0 && now > was) { hap("n", "success"); toast("Новая запись заработала: " + now + " из " + R.rows.filter((x) => x.req).length); }
      else if (loud) toast(R.need ? "Не хватает записей: " + R.need : "Все записи на месте");
    } catch (x) {
      busy = false;
      // Домен ещё подключается (фоновая задача) — ждём
      if (o.wait && /не подключён/.test(x.message) && Date.now() - t0 < 300000) { w.innerHTML = '<div class="card ddh"><div class="ddt"><span class="ddsp"></span><div><h3>Подключаю ' + e(dom) + '</h3><div class="muted">Создаю ключи подписи и настраиваю сервер — около минуты. Потом здесь появятся записи для регистратора.</div></div></div></div>'; }
      else if (!R) { w.innerHTML = errBox(x.message); return; }
      else { fail(x); if (b) b.disabled = false; }
    }
  };
  // Пока домен подключается — раз в 8 секунд, потом раз в 30, пока не хватает записей
  const next = () => { clearTimeout(tm); tm = setTimeout(async () => { if (!pg.isConnected) return; if (!document.hidden && (!R || R.need)) await load(false); next(); }, R ? 30000 : 8000); };
  const iv = setInterval(() => { if (!pg.isConnected) return clearInterval(iv); tick(); }, 5000);
  pg.refresh = () => load(true);
  load(false, true).then(() => { next(); if (R && R.age > 5) load(false); });
}
