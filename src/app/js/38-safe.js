// ---------- Безопасность: код перед опасным действием, ссылки-обманки, опасные вложения, проверка сервера, защита копий

// ---- Код из приложения: сервер попросил подтвердить действие (ответ code2). null — передумали
function askCode(bad) {
  return new Promise((res) => {
    let v = null;
    const m = sheet('<div class="sfc"><span class="sfci">' + ic("lock") + "</span><h3>Подтвердите кодом</h3>" +
      '<p class="muted">Это действие не отменить или оно открывает доступ к чужой почте. Введите код из приложения второго фактора — следующие 10 минут не переспросим.</p>' +
      '<input id="sfx" class="tfc" autocomplete="one-time-code" inputmode="numeric" maxlength="12" placeholder="000000" aria-label="Код из приложения"><div class="rst' + (bad ? " bad" : "") + '" id="sfs">' + (bad ? "Код не подошёл — введите свежий" : "") + "</div>" +
      '<div class="btns"><button id="sfo" disabled>Подтвердить</button></div></div>');
    const X = m.querySelector("#sfx"), O = m.querySelector("#sfo"), done = () => { v = X.value.replace(/\s/g, ""); m.close(); };
    m.classList.add("askm");
    X.oninput = () => { const t = X.value.replace(/\s/g, ""); O.disabled = t.length < 6; m.querySelector("#sfs").textContent = ""; if (/^\d{6}$/.test(t)) done(); };
    X.onkeydown = (ev) => { if (ev.key === "Enter" && !O.disabled) done(); };
    O.onclick = done; m.onclose = () => res(v);
    setTimeout(() => X.focus(), 60);
  });
}

// ---- Ссылка в письме: куда ведёт на самом деле
// Главная часть домена: «id.sber.ru» → «sber.ru», «x.gov.ru» — целиком
const regDom = (h) => { const p = String(h).toLowerCase().replace(/\.$/, "").split("."), n = /^(co|com|net|org|gov|edu|ac|msk|spb)$/.test(p[p.length - 2] || "") && p.length > 2 ? 3 : 2; return p.slice(-n).join("."); };
// Кого подделывают: слово в адресе, настоящие домены, имя
const LNKB = [["sberbank", /^(sber|sberbank|sberbank-ast)\.(ru|com)$/, "Сбер"], ["gosuslugi", /^gosuslugi\.ru$/, "Госуслуги"], ["tinkoff", /^(tinkoff|tbank)\.ru$/, "Т-Банк"], ["alfabank", /^alfabank\.(ru|com)$/, "Альфа-Банк"],
  ["wildberries", /^(wildberries|wb)\.(ru|by|kz)$/, "Wildberries"], ["paypal", /^paypal(objects)?\.(com|me)$/, "PayPal"], ["icloud", /^(icloud|apple)\.com$/, "Apple"], ["pochta", /^pochta\.ru$/, "Почта России"], ["vtb", /^vtb\.(ru|com)$/, "ВТБ"]];
const LNKD = ["sberbank.ru", "gosuslugi.ru", "tinkoff.ru", "tbank.ru", "alfabank.ru", "wildberries.ru", "yandex.ru", "google.com", "microsoft.com", "paypal.com", "icloud.com", "pochta.ru", "nalog.ru"];
// Причины не доверять ссылке; пусто — открываем сразу. m — письмо (адрес отправителя и проверка подписи)
function linkWarn(url, text, m) {
  let u; try { u = new URL(url); } catch (x) { return ["Адрес ссылки испорчен"]; }
  const R = [], h = u.hostname.toLowerCase(), rd = regDom(h), own = (ME && ME.mdoms) || [];
  if (own.some((d) => h === d || h.endsWith("." + d)) || h === location.hostname) return R;
  const t = String(text || "").trim(), tm = /^(?:https?:\/\/)?((?:[a-zа-яё0-9-]+\.)+[a-zа-яё]{2,})(?::\d+)?(?:[\/?#]\S*)?$/i.exec(t);
  if (tm) {
    let td = tm[1]; try { td = new URL("http://" + td).hostname; } catch (x) { /* как есть */ }
    const fd = regDom(String((m && m.fe) || "").split("@")[1] || ""), sure = m && m.auth && m.auth.dmarc === "pass";
    // Рассылка подписанного отправителя показывает свой сайт, а ведёт через счётчик переходов — это не обман
    if (regDom(td) !== rd && !(sure && regDom(td) === fd)) R.push("В письме написано «" + tm[1] + "», а ссылка ведёт на другой сайт");
  }
  if (/^\d+\.\d+\.\d+\.\d+$/.test(h) || h[0] === "[") R.push("Вместо имени сайта — числовой адрес: так делают мошенники, чтобы скрыть, чей это сайт");
  if (u.username || u.password) R.push("Перед настоящим адресом вписано «" + decodeURIComponent(u.username).slice(0, 40) + "» — это уловка, сайт другой");
  if (/(^|\.)xn--/.test(h) && !/^xn--/.test(h.split(".").pop())) R.push("В имени сайта буквы из другого алфавита, похожие на латинские");
  const b = LNKB.find((x) => h.replace(/-/g, "").includes(x[0]) && !x[1].test(rd));
  if (b) R.push("В адресе есть «" + b[0] + "», но это не сайт «" + b[2] + "»");
  else {
    const near = own.concat(LNKD).find((d) => rd !== d && rd.length > 5 && (dNorm(rd) === dNorm(d) || (rd.length === d.length && [...rd].filter((c, i) => c !== d[i]).length === 1 && d.length > 7)));
    if (near) R.push("Сайт «" + rd + "» похож на «" + near + "», но это другой сайт");
  }
  return R;
}
function safeLink(url, text, m) {
  const R = linkWarn(url, text, m); if (!R.length) return openLink(url);
  let h = "", rd = "", rest = ""; try { const u = new URL(url); h = u.hostname; rd = regDom(h); rest = (u.pathname + u.search).replace(/^\/$/, ""); } catch (x) { h = url; }
  const pre = rd && h.endsWith(rd) ? h.slice(0, h.length - rd.length) : "", s = sheet('<div class="sfl"><span class="sfci w">' + ic("link") + "</span><h3>Ссылка может обмануть</h3>" +
    '<div class="sfu"><small>На самом деле откроется</small><div class="sfd">' + e(pre) + "<b>" + e(rd || h) + "</b></div>" + (rest ? '<div class="sfp">' + e(rest.length > 90 ? rest.slice(0, 90) + "…" : rest) + "</div>" : "") + "</div>" +
    '<ul class="sfr">' + R.map((x) => "<li>" + ic("ban") + "<span>" + e(x) + "</span></li>").join("") + "</ul>" +
    '<p class="muted">Не вводите там пароль и данные карты. Нужен этот сайт — наберите его адрес сами.</p>' +
    '<div class="btns"><button data-close>Не переходить</button><button class="sec" id="sfgo">Всё равно открыть</button></div></div>');
  s.classList.add("askm"); hap("n", "warning");
  s.querySelector("#sfgo").onclick = () => { s.close(); openLink(url); };
}
// Нажатия на ссылки в тексте письма без оформления
function safeLinks(box, m) {
  const f = (ev) => { if (ev.type === "auxclick" && ev.button !== 1) return; const a = ev.target.closest && ev.target.closest("a[href]"); if (!a || !/^https?:/i.test(a.href)) return; ev.preventDefault(); ev.stopPropagation(); safeLink(a.href, a.textContent, m); };
  box.addEventListener("click", f); box.addEventListener("auxclick", f);
}

// ---- Опасные вложения. Списки — как в src/web/attach.sh: сервер смотрит и внутрь файла, здесь — только по имени
const ATTX = /\.(exe|scr|com|pif|bat|cmd|msi|msix|msp|appx|js|jse|vbs|vbe|wsf|wsh|hta|ps1|psm1|jar|lnk|url|reg|cpl|dll|chm|apk|dmg|pkg|iso|img|vhd|vhdx|one|scf|sct|sh|run|deb|rpm)$/i,
  ATTM = /\.(docm|dotm|xlsm|xltm|xlsb|xlam|pptm|potm|ppam|ppsm|sldm)$/i;
const attBad = (n) => (ATTX.test(n || "") ? "exe" : ATTM.test(n || "") ? "macro" : "");
const ATTW = {
  exe: ["Это программа, а не документ", "Открыв её, вы запустите чужой код: так заражают компьютеры и крадут пароли. Банки, магазины и коллеги программы письмом не присылают."],
  macro: ["Документ с макросами", "Внутри — маленькая программа, которая запустится, если нажать «Включить содержимое». Не нажимайте, если не ждали именно этот файл."],
  page: ["Страница вместо документа", "Такие файлы часто показывают поддельный вход в почту или банк. Не вводите в них пароль."],
  enc: ["Архив с паролем", "Антивирус не может заглянуть внутрь — поэтому вирусы так и прячут. Пароль в самом письме — верный признак обмана."],
  inner: ["Внутри архива программа", "Документы не присылают программами. Не запускайте её, даже если имя похоже на документ."],
};
function attAsk(w, name) {
  return new Promise((res) => {
    const T = ATTW[w.k] || ATTW.exe; let v = false;
    const s = sheet('<div class="sfl"><span class="sfci w">' + ic("clip") + "</span><h3>" + T[0] + "</h3>" + '<div class="sfu"><div class="sfd"><b>' + e(name || "файл") + "</b></div>" +
      (w.hid ? '<div class="sfp">Имя обещает документ, но это программа</div>' : "") + (w.n && w.n.length ? '<div class="sfp">Внутри: ' + e(w.n.join(", ")) + "</div>" : "") + "</div>" +
      '<p class="muted">' + T[1] + "</p>" + '<div class="btns"><button data-close>Не открывать</button><button class="sec" id="sfgo">Скачать на свой риск</button></div></div>');
    s.classList.add("askm"); hap("n", "warning");
    s.querySelector("#sfgo").onclick = () => { v = true; s.close(); }; s.onclose = () => res(v);
  });
}
// Ответ myatt → посмотреть или скачать; об опасном сначала спросим
async function attGo(x, a) {
  if (x.w && !(await attAsk(x.w, a && a.name))) return;
  if (canView(a) && !x.w) attView(x.url, a); else await saveFile(x.url, a ? a.name : "");
}

// ---- «Проверка безопасности» в админке
const SECG = [["srv", "server", "Сервер"], ["acc", "lock", "Вход и доступ"], ["mail", "mail", "Почта"], ["bak", "cloud", "Бэкапы и обновления"]];
const secP = (L) => { const w = { ok: 1, warn: 0.5, bad: 0 }; return L.length ? Math.round((L.reduce((a, x) => a + w[x.st], 0) / L.length) * 100) : 0; };
async function secPage(r0) {
  let r = r0 || (await call("adm_sec", {}));
  const pg = page('<div class="secw"></div>', "Проверка безопасности"), B = pg.querySelector(".secw");
  const load = async () => { r = await call("adm_sec", { force: true }); draw(); };
  const draw = () => {
    const L = r.items, bad = L.filter((x) => x.st === "bad").length, warn = L.filter((x) => x.st === "warn").length, p = secP(L), lv = bad ? "bad" : warn ? "warn" : "ok", C = 2 * Math.PI * 34;
    B.innerHTML = '<div class="card sfhd c-' + lv + '"><div class="secr"><svg viewBox="0 0 80 80" aria-hidden="true"><circle cx="40" cy="40" r="34"/><circle class="rg" cx="40" cy="40" r="34" stroke-dasharray="' + ((C * p) / 100).toFixed(1) + " " + C.toFixed(1) + '"/></svg><b>' + p + "</b></div>" +
      '<div class="t"><h2>' + (bad ? "Есть опасное: " + bad : warn ? "Можно усилить: " + warn : "Всё в порядке") + '</h2><div class="muted">' + (bad ? "Начните с красных пунктов — через них обычно и взламывают." : warn ? "Срочного нет. Жёлтые пункты сделают сервер крепче." : "Проверено пунктов: " + L.length) + "</div></div>" +
      '<button type="button" class="sec" id="secre">' + ic("refresh") + "Проверить снова</button></div>" +
      '<div class="secg">' + SECG.map((g) => {
        const X = L.filter((x) => x.g === g[0]).sort((a, b) => "bad warn ok".indexOf(a.st) - "bad warn ok".indexOf(b.st)); if (!X.length) return "";
        const it = (x) => '<div class="seci ' + x.st + '"><span class="secs">' + ic(x.st === "ok" ? "check" : x.st === "warn" ? "clock" : "ban") + '</span><div class="t"><b>' + e(x.t) + "</b>" + (x.d ? '<div class="muted">' + e(x.d) + "</div>" : "") + "</div>" +
          (x.st !== "ok" && x.fix ? '<button type="button" data-sfx="' + e(x.k) + '">Исправить</button>' : x.st !== "ok" && x.go ? '<button type="button" class="sec" data-sgo="' + e(x.go) + '">' + (x.go === "changes" || x.go === "rules" ? "Показать" : "Открыть") + "</button>" : "") + "</div>";
        const O = X.filter((x) => x.st === "ok"), N = X.filter((x) => x.st !== "ok");
        return '<div class="card secc"><h2>' + ic(g[1]) + " " + g[2] + "</h2>" + N.map(it).join("") + (O.length ? N.length ? '<details class="seco"><summary>В порядке: ' + O.length + "</summary>" + O.map(it).join("") + "</details>" : O.map(it).join("") : "") +
          (g[0] === "mail" ? segPref("Опасные вложения в письмах", "att", r.att, [["warn", "Предупреждать"], ["block", "Не открывать"]]) + '<p class="muted secn">Действует в панели. Почтовые программы на телефоне и компьютере скачивают вложения сами.</p>' : "") + "</div>"; }).join("") + "</div>";
    B.querySelector("#secre").onclick = (ev) => { ev.currentTarget.disabled = true; hap("s"); load().catch(fail); };
    B.querySelectorAll("[data-sfx]").forEach((b) => (b.onclick = async () => {
      const x = L.find((y) => y.k === b.dataset.sfx);
      if (x.k === "osupd") { pg.close(); return runJob("osupd").catch(fail); }
      if (!(await ask("Исправить «" + x.t + "»? " + x.d, { ok: "Исправить", danger: false }))) return;
      b.disabled = true;
      try { toast((await call("adm_sec", { op: "fix", k: x.k })).message); } catch (y) { fail(y); }
      load().catch(fail);
    }));
    B.querySelectorAll("[data-sgo]").forEach((b) => (b.onclick = () => { const g = b.dataset.sgo; hap("s");
      if (g === "changes") return secChanges().catch(fail); if (g === "rules") return secRules().catch(fail);
      pg.close(); if (g === "prof") { setMode(""); return go("prof"); } go(g); }));
    B.querySelectorAll('[data-lkp="att"]').forEach((b) => (b.onclick = async () => { const v = b.dataset.v; if (v === r.att) return; try { toast((await call("adm_sec", { op: "att", mode: v })).message); r.att = v; draw(); } catch (y) { fail(y); } }));
  };
  draw();
}
const SCHI = { user: "user", pass: "key", key: "key", group: "user", sudoers: "shield", sshd: "sliders", unit: "server", cron: "clock", ssh: "lock" };
async function secChanges() {
  const L = (await call("adm_sec", { op: "changes" })).list;
  sheet("<h3>Изменения на сервере</h3><p class=\"muted\">Что появилось или поменялось без панели JS Mail. Незнакомое — повод сменить пароли и ключи SSH.</p>" +
    (L.length ? '<div class="secl">' + L.map((x) => '<div class="li"><span class="tic">' + ic(SCHI[x.k] || "shield") + '</span><div class="t"><div>' + e(x.t) + "</div><small class=\"muted\">" + ago(x.ts) + "</small></div></div>").join("") + "</div>" : empty("shield", "Изменений не было", "О новом сообщим в MAX.")));
}
async function secRules() {
  const L = (await call("adm_sec", { op: "rules" })).list, T = { fwd: ["send", "Пересылка наружу"], hide: ["eye", "Прячет письма"], sieve: ["list", "Сценарий обработки"] };
  const m = sheet("<h3>Пересылки и скрывающие правила</h3><p class=\"muted\">После взлома так тихо крадут письма. Уточните у владельца ящика, его ли это правило.</p>" +
    (L.length ? '<div class="secl">' + L.map((x) => { const t = T[x.k] || T.hide; return '<button type="button" class="li" data-sbx="' + e(x.a) + '"><span class="tic">' + ic(t[0]) + '</span><div class="t"><b>' + e(x.a) + "</b><small class=\"muted\">" + t[1] + (x.to ? ": " + e(x.to) : "") + (x.k === "fwd" && !x.keep ? " · в ящике не остаются" : "") + "</small></div>" + ic("chev") + "</button>"; }).join("") + "</div>" : empty("mail", "Таких правил нет", "Появится новое — сообщим в MAX.")));
  m.querySelectorAll("[data-sbx]").forEach((b) => (b.onclick = () => { m.close(); boxSheet(b.dataset.sbx); }));
}
// Строка-итог на странице «Защита»: оценка и сколько исправить, вся проверка — по нажатию
function secLine(el, p) {
  if (!el) return;
  el.innerHTML = '<div class="card sfbn">' + SK.card(1) + "</div>";
  p.then((r) => { if (!el.isConnected) return;
    const L = r.items, N = L.filter((x) => x.st !== "ok").sort((a, b) => (a.st === "bad" ? 0 : 1) - (b.st === "bad" ? 0 : 1)), bad = N.filter((x) => x.st === "bad").length;
    el.innerHTML = '<button type="button" class="card sfbn c-' + (bad ? "bad" : N.length ? "warn" : "ok") + '"><span class="secs">' + ic("shield") + '</span><div class="t"><b>Проверка безопасности</b><span>' + (N.length ? N.slice(0, 2).map((x) => e(x.t)).join(" · ") + (N.length > 2 ? " · ещё " + (N.length - 2) : "") : "Замечаний нет, пунктов: " + L.length) + '</span></div><em>' + (N.length ? "Исправить: " + N.length : "Открыть") + "</em>" + ic("chev") + "</button>";
    el.querySelector("button").onclick = () => { hap("s"); secPage(r); };
  }, () => el.remove());
}

// ---- «Защита копий от удаления» в «Бэкапах»
async function lockCard(el) {
  let r; try { r = await call("adm_sec", { op: "lock" }); } catch (x) { return el.remove(); }
  if (!el.isConnected) return; if (!r.conf) return el.remove();
  const on = r.days > 0, l = r.last, no = on && l && l.st === "fail";
  el.innerHTML = '<div class="card secx c-' + (no ? "bad" : on ? "ok" : "warn") + '"><span class="secs">' + ic("lock") + '</span><div class="t"><h2>' + (no ? "Защита копий не продлилась" : on ? "Копии нельзя стереть" : "Копии можно стереть с сервера") + '</h2><div class="muted">' +
    (no ? e(l.msg) : on ? "Удаление запрещено на " + r.days + " " + plural(r.days, "день", "дня", "дней") + (l && l.n ? " · защищено файлов: " + l.n + " · " + ago(l.ts) : " · защита ставится") : "Взломщик удалит и почту, и бэкапы. С защитой хранилище не даст стереть копии до срока — никому, даже вам.") + "</div></div>" +
    '<div class="btns">' + (on ? '<button type="button" class="sec" id="lkoff">Выключить</button>' : '<button type="button" id="lkon">' + ic("lock") + "Включить защиту</button>") + "</div></div>";
  const done = (x) => { toast(x.message); lockCard(el); };
  if (on) el.querySelector("#lkoff").onclick = async () => { if (!(await ask("Больше не продлевать защиту? Уже поставленные запреты закончатся сами, раньше срока их не снять.", { ok: "Выключить", danger: true }))) return; try { done(await call("adm_sec", { op: "lock_off" })); } catch (y) { fail(y); } };
  else el.querySelector("#lkon").onclick = () => {
    let d = 30;
    const m = sheet("<h3>" + ic("lock") + ' Защита копий</h3><p class="muted">Сколько дней бэкапы нельзя стереть. Чем дольше срок, тем позже можно заметить взлом и всё вернуть.</p><div class="seg fit" id="lkd">' + [14, 30, 60, 90].map((x) => '<button type="button" data-d="' + x + '"' + (x === d ? ' class="on"' : "") + ">" + x + "</button>").join("") + "</div>" +
      '<ul class="sfr"><li>' + ic("cloud") + "<span>Хранилище должно уметь Object Lock. Yandex Object Storage умеет; ключу нужна роль storage.admin.</span></li><li>" + ic("disk") + "<span>Места уйдёт больше: удалённые файлы хранятся до конца срока.</span></li><li>" + ic("ban") + "<span>Отменить поставленный запрет нельзя, только дождаться срока.</span></li></ul>" +
      '<div class="btns"><button id="lkgo">Включить</button></div>');
    m.querySelectorAll("[data-d]").forEach((b) => (b.onclick = () => { d = Number(b.dataset.d); hap("s"); m.querySelectorAll("[data-d]").forEach((y) => y.classList.toggle("on", y === b)); }));
    m.querySelector("#lkgo").onclick = async (ev) => { const b = ev.currentTarget; b.disabled = true; try { const x = await call("adm_sec", { op: "lock_on", days: d }); m.close(); done(x); } catch (y) { fail(y); b.disabled = false; } };
  };
}
