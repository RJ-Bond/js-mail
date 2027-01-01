// ---------- Вход и регистрация на сайте
// Ссылка-приглашение ?inv=КОД: регистрация сразу открыта в доменах приглашения
const INV = (() => { try { const v = new URLSearchParams(location.search).get("inv") || ""; return /^j[0-9a-f]{10}$/.test(v) ? v : ""; } catch (x) { return ""; } })();
// Пароль: сила, генератор, показать/скрыть, Caps Lock
const PWBAD = /^(?:(?:123|qwe|asd|zxc|password|passw|pass|parol|пароль|admin|letmein|iloveyou|qwerty|йцукен)|(.)\1+$)/i;
function pwScore(p, login) {
  if (!p) return { s: 0, t: "" };
  if (p.length < 10) return { s: 0, t: "короче 10 символов" };
  if (login && p.toLowerCase().includes(login.toLowerCase())) return { s: 0, t: "не должен содержать имя ящика" };
  if (PWBAD.test(p) || new Set(p).size < 5) return { s: 1, t: "слишком простой — легко угадать" };
  const cl = [/[a-zа-яё]/, /[A-ZА-ЯЁ]/, /\d/, /[^\wа-яё]/i].filter((r) => r.test(p)).length;
  const s = Math.min(4, 1 + (p.length >= 14 ? 1 : 0) + (cl >= 3 ? 1 : 0) + (p.length >= 18 || cl === 4 ? 1 : 0));
  return { s: s, t: ["", "слабый", "средний", "хороший", "отличный"][s] };
}
function pwGen() {
  const A = "abcdefghjkmnpqrstuvwxyzABCDEFGHJKMNPQRSTUVWXYZ23456789", b = new Uint32Array(16);
  crypto.getRandomValues(b);
  const c = [...b].map((x) => A[x % A.length]);
  c[3] = String(2 + (b[3] % 8)); c[9] = "ABCDEFGHJKMNPQRSTUVWXYZ"[b[9] % 23];
  return [0, 4, 8, 12].map((i) => c.slice(i, i + 4).join("")).join("-");
}
const pwField = (id, ph, ac, icn) => '<div class="pwf' + (icn ? " ifi" : "") + '">' + (icn ? ic(icn) : "") + '<input id="' + id + '" type="password" autocomplete="' + ac + '" placeholder="' + ph + '" autocapitalize="off" spellcheck="false"><button type="button" class="pwe" data-pw="' + id + '" aria-label="Показать пароль" title="Показать пароль">' + ic("eye") + "</button></div>";
function pwBind(root) {
  root.querySelectorAll("[data-pw]").forEach((b) => (b.onclick = () => {
    const i = root.querySelector("#" + b.dataset.pw), sh = i.type === "password";
    i.type = sh ? "text" : "password"; b.classList.toggle("on", sh); b.title = sh ? "Скрыть пароль" : "Показать пароль"; i.focus();
  }));
  const caps = root.querySelector(".caps");
  if (caps) root.querySelectorAll(".pwf input").forEach((i) => {
    const f = (ev) => { if (ev.getModifierState) caps.hidden = !ev.getModifierState("CapsLock"); };
    i.addEventListener("keydown", f); i.addEventListener("keyup", f); i.addEventListener("blur", () => (caps.hidden = true));
  });
}
const capsHtml = '<div class="caps" hidden>' + ic("up") + "Включён Caps Lock — пароль вводится заглавными</div>";
// Подсказка домена: «ivan» → ivan@домен, Tab или Enter дописывает. chips — строкой кнопок «@домен» под полем
function addrSug(inp, doms, next, chips) {
  const box = document.createElement("div"); box.className = chips ? "acl achip" : "acl"; box.hidden = true; (inp.closest(".ifi") || inp).insertAdjacentElement("afterend", box);
  const list = () => { const v = inp.value.trim().toLowerCase(); if (!v) return []; const [u, d] = v.split("@"); if (!u) return []; return doms.filter((x) => d === undefined || (x.startsWith(d) && x !== d)).map((x) => u + "@" + x); };
  const pick = (a) => { inp.value = a; box.hidden = true; hap("s"); if (next) next.focus(); };
  const draw = () => {
    const l = list(); box.hidden = !l.length;
    box.innerHTML = chips ? l.map((a, i) => '<button type="button" data-a="' + e(a) + '"' + (i ? "" : ' class="on"') + ">@" + e(a.split("@")[1]) + "</button>").join("") + '<small class="achh">Tab — дописать первый</small>'
      : l.map((a) => '<button type="button" data-a="' + e(a) + '">' + e(a) + "<small>нажмите Tab, чтобы дописать</small></button>").join(""); box.querySelectorAll("[data-a]").forEach((b) => (b.onmousedown = (ev) => { ev.preventDefault(); pick(b.dataset.a); })); };
  inp.addEventListener("input", draw);
  inp.addEventListener("keydown", (ev) => { const l = list(); if (l.length && !box.hidden && (ev.key === "Tab" || ev.key === "Enter")) { ev.preventDefault(); pick(l[0]); } if (ev.key === "Escape") box.hidden = true; });
  inp.addEventListener("blur", () => setTimeout(() => (box.hidden = true), 120));
}
// Подпись под названием: почтовые домены («a.ru · b.ru»), а не адрес сервера — доменов может быть несколько
// Фон страниц входа и регистрации: узор из конвертов (к центру растворяется) и бумажные самолётики с пунктирным следом
const ABGP = (c, s) => '<svg class="abp ' + c + '" viewBox="0 0 170 90" style="--s:' + s + '"><path d="M2 86C30 84 46 58 72 54s44 8 62-22" fill="none" stroke="currentColor" stroke-width="2" stroke-dasharray="5 8" stroke-linecap="round" opacity=".45"/><g transform="translate(128 10) rotate(-24)"><path d="M0 0 40 14 0 28 8 14z" fill="currentColor"/><path d="M8 14 40 14 15 22z" fill="#fff" opacity=".5"/></g></svg>';
const ABG = '<div class="abg" aria-hidden="true">' + ABGP("p1", 1) + ABGP("p2", 0.8) + ABGP("p3", 0.65) + ABGP("p4", 0.9) + "</div>";
const domsTxt = (l) => (l || []).slice(0, 3).join(" · ") + ((l || []).length > 3 ? " и ещё " + (l.length - 3) : "");
// Переключатель темы прямо на экране входа
const thSw = () => '<div class="thsw" id="thsw">' + [["", "auto", "Как в системе"], ["light", "sun", "Светлая"], ["dark", "moon", "Тёмная"]].map((x) => '<button type="button" data-th="' + x[0] + '" class="' + ((PREF.theme || "") === x[0] ? "on" : "") + '" title="' + x[2] + '" aria-label="' + x[2] + '">' + ic(x[1]) + "</button>").join("") + '<button type="button" class="lgsw" data-noen data-lang="' + (LANG === "en" ? "ru" : "en") + '" title="' + (LANG === "en" ? "Русский" : "English") + '">' + (LANG === "en" ? "RU" : "EN") + "</button></div>";
function thBind() {
  document.querySelectorAll("#thsw [data-th]").forEach((b) => (b.onclick = () => {
    // В шапке телефона виден только текущий вариант: нажатие — следующий (система → светлая → тёмная)
    const o = ["", "light", "dark"], t = b.closest("#hx") ? o[(o.indexOf(PREF.theme || "") + 1) % 3] : b.dataset.th;
    PREF.theme = t; savePrefs(); hap("s");
    document.querySelectorAll("#thsw [data-th]").forEach((x) => x.classList.toggle("on", x.dataset.th === t));
  }));
  langBind(document.getElementById("thsw") || document);
}
// Витрина слева на компьютере: что получает человек, и быстрый вход по QR
function authShow(inf, dom0, qr) {
  const F = [["mail", "Ящик @" + dom0, "с вашим именем — для работы и переписки"], ["phone", "Письма в MAX", "уведомления о новых письмах и мини-приложение"], ["shield", "Защита", "фильтр спама и блокировка подбора паролей"], ["laptop", "На любом устройстве", "телефон, компьютер, почтовые программы"]];
  return '<aside class="authx"><div class="axbg"><i></i><i></i><i></i></div>' + frost("tl", "bl") + '<div class="axin"><div class="axb">' + (BRAND.logo ? '<img alt="" src="' + ($("#hd .logo") || {}).src + '">' : ic("mail")) + "<span>" + e(BRAND.name || domsTxt(inf.mdoms) || "Почта") + "</span></div>" +
    "<h2>Почта, которая<br>работает на вас</h2>" + '<div class="axf">' + F.map((x) => '<div><span class="tic">' + ic(x[0]) + "</span><div><b>" + e(x[1]) + "</b><small>" + x[2] + "</small></div></div>").join("") + "</div>" +
    // Стопка писем: заполняет место между возможностями и QR (на низких экранах скрыта)
    '<div class="axil" aria-hidden="true">' + [0, 1, 2].map((i) => '<div class="axl l' + i + '"><span class="axav"></span><div><i></i><i></i><i></i></div>' + (i ? "" : '<em>новое</em>') + "</div>").join("") + "</div>" +
    (qr ? '<div class="axq" id="axq"><div class="axqc" id="axqc"><div class="sk" style="width:132px;height:132px;margin:0"></div></div><div><b>' + MXI("", "") + " Вход по QR-коду</b><small>Наведите камеру телефона, подтвердите вход в боте MAX — сайт откроется сам.</small><div class=\"rst wait\" id=\"axqs\">Готовлю код…</div></div></div>" : "") +
    "</div></aside>";
}
async function qrInline(n) {
  n = n || 0;
  const box = $("#axqc"), st = $("#axqs"); if (!box) return;
  let s;
  try { s = await pre("wlstart"); } catch (x) { st.className = "rst bad"; st.textContent = x.message; return; }
  const sv = String(s.svg || ""), i = sv.indexOf("<svg");
  const lg = ($("#hd .logo") || {}).src || "";
  box.innerHTML = (i >= 0 ? sv.slice(i) : "") + (lg ? '<img class="axql" alt="" src="' + lg + '">' : ""); st.className = "rst wait axpl"; st.innerHTML = "<i></i>Ждём подтверждения в MAX…";
  const t0 = Date.now();
  while (box.isConnected && Date.now() - t0 < 590e3) {
    await new Promise((ok) => setTimeout(ok, 2500));
    if (!box.isConnected || document.hidden) continue;
    try { const r = await pre("wlpoll", { code: s.code, key: s.key }); if (r.wsid) { toast("Вход выполнен"); return loggedIn(); } }
    catch (x) { st.className = "rst bad"; st.textContent = x.message; n = 9; break; }
  }
  if (!box.isConnected) return;
  if (n < 2 && !document.hidden && Date.now() - t0 >= 590e3) { box.innerHTML = '<div class="sk" style="width:132px;height:132px;margin:0"></div>'; st.className = "rst wait"; st.textContent = "Обновляю код…"; return qrInline(n + 1); }
  box.innerHTML = '<button class="sec" id="axqr">' + ic("refresh") + "Новый код</button>"; st.className = "rst"; st.textContent = "Код устарел";
  $("#axqr").onclick = () => { box.innerHTML = '<div class="sk" style="width:132px;height:132px;margin:0"></div>'; qrInline(); };
}
// Значки под формой входа: нажатие показывает, что они значат
const LGFT = [["lock", "Шифрование HTTPS", "Пароль и письма передаются только в зашифрованном виде — их не прочитать по дороге, даже в чужом Wi-Fi."],
  ["phone", "Как приложение", "Сайт можно установить на телефон или компьютер: значок на рабочем столе, отдельное окно и уведомления."],
  ["server", "Свой сервер", "Почта хранится на собственном сервере, а не у крупного почтового сервиса: письма никто не анализирует для рекламы."]];
// «Как мы храним данные»: коротко и честно — где письма, что видит администратор, что уходит наружу.
// Открывается со страницы входа, из профиля и по ссылке …/js-mail-app/?v=privacy (Policy в security.txt)
function privacySheet(dom) {
  const d = dom || (ME && ME.mdoms && ME.mdoms[0]) || location.hostname.replace(/^(mail|post|webmail)\./, "");
  const S = [["server", "Где письма", "На сервере этой почты" + (location.hostname ? " (" + e(location.hostname) + ")" : "") + ", а не у крупного почтового сервиса. Письма никто не читает и не анализирует для рекламы."],
    ["lock", "Пароль", "Хранится только на сервере и передаётся лишь по HTTPS. В панели его не увидеть — администратор может только задать новый. При создании и смене пароль сверяется с базой утечек анонимно: наружу уходят первые 5 знаков его отпечатка (SHA-1), сам пароль — нет."],
    ["cloud", "Резервные копии", "Если администратор включил бэкапы, копии шифруются на сервере ключом, который есть только у него, и уже зашифрованными уходят в облачное хранилище."],
    ["eye", "Что видит администратор", "Размер ящика, время и адреса входов (IP, устройство, почтовая программа) и журнал отправки — кому и когда ушло письмо, без текста. Это нужно, чтобы замечать взлом и рассылку спама. Технически у администратора сервера есть доступ ко всему на нём — как у любого почтового сервиса."],
    ["globe", "Что уходит наружу", "Значки сайтов у писем загружаются через сервер — сайты не видят ваш адрес. При входе через MAX сервер получает ваше имя и номер в MAX, чтобы узнать вас. Страну входа сервер узнаёт по своей базе, ваш адрес никуда не отправляется. Если база недоступна — спрашивает у службы Team Cymru страну сети, без последней части IP и без адреса ящика. Счётчиков и рекламы в почте нет."],
    ["trash", "Удаление", "Удалённые письма сначала лежат в «Корзине», потом стираются с сервера. В резервных копиях они остаются до конца срока их хранения."],
    ["shield", "Нашли уязвимость?", "Напишите на postmaster@" + e(d) + " — адрес указан и в /.well-known/security.txt."]];
  sheet("<h3>" + ic("shield") + ' Как мы храним данные</h3><div class="pvl">' + S.map((x) => '<div class="pvi"><span class="tic">' + ic(x[0]) + "</span><div><b>" + x[1] + "</b><p>" + x[2] + "</p></div></div>").join("") + "</div>");
}
// Пауза после неудачных входов: обратный отсчёт, форма недоступна
function lockRun(until) {
  const box = $("#lglk"), B = $("#lgo"); if (!box) return;
  const tick = () => {
    const l = Math.max(0, Math.round(until - Date.now() / 1000));
    if (!box.isConnected) return;
    if (!l) { box.hidden = true; if (B) B.disabled = false; sset(SS, "jsm_lock", ""); return; }
    box.hidden = false; if (B) B.disabled = true;
    box.innerHTML = ic("clock") + "<span>Слишком много неудачных попыток. Попробовать снова можно через <b>" + Math.floor(l / 60) + ":" + String(l % 60).padStart(2, "0") + '</b>. <a href="#" data-fg>Забыли пароль?</a></span>';
    box.querySelector("[data-fg]").onclick = (ev) => { ev.preventDefault(); $("#lgfg").click(); };
    setTimeout(tick, 1000);
  };
  sset(SS, "jsm_lock", String(until)); tick();
}
async function vLogin(tab) {
  tab = tab || (INV ? "reg" : "in");
  $("#tabs").hidden = true; fab(false);
  $("#ttl").textContent = appName("Почта");
  const M = $("#main");
  M.innerHTML = SK.auth();
  let inf;
  try { inf = await pre("winfo", INV ? { inv: INV } : {}); } catch (x) { M.innerHTML = errBox(x.message); if ($("#rt")) $("#rt").onclick = () => vLogin(tab); return; }
  setWint(inf.wint);
  $("#sub").textContent = domsTxt(inf.mdoms);
  const iv = inf.inv, rdoms = iv ? invDoms({ domains: iv.doms, dom: iv.dom }) : inf.domains, dom0 = (iv && iv.dom) || inf.domains[0] || inf.host.replace(/^mail\./, "");
  // Заголовок: «Почта домен», а если доменов почты несколько — просто «Почта» (домены — в подписи)
  const ttlDom = BRAND.name ? BRAND.name : (inf.mdoms || []).length > 1 && !iv ? "Почта" : "Почта " + dom0;
  const canReg = !!iv || (inf.mode === "open" && inf.web), logo = ($("#hd .logo") || {}).src || "";
  const qr = wide() && inf.max && tab === "in";
  // «С возвращением»: устройство помнит ящик прошлого входа (только если при входе стояло «Запомнить меня»)
  const wb = (() => { try { const o = JSON.parse(sget(LS, "jsm_lastbox") || "null"); return o && /^[^@\s]+@[^@\s]+$/.test(o.a) ? o : null; } catch (x) { return null; } })();
  // Телефон: главное — вход через MAX, поля пароля — по кнопке. Входили здесь паролем или вход на паузе — поля сразу
  const pwh = !!inf.max && !qr && !wide() && !wb && !((Number(sget(SS, "jsm_lock")) || 0) > Date.now() / 1000);
  const pwShow = () => { const b = $("#lgpb"), k = $("#lgc"); if (b) b.remove(); if (k) k.hidden = false; };
  let c = "";
  if (tab === "in") {
    c = (logo ? '<span class="hatw"><img class="authl" alt="" src="' + logo + '"></span>' : "") + "<h1>" + e(ttlDom) + '</h1><div class="ah">' + (inf.domains.length > 1 ? "Ящики " + inf.domains.map((d) => "@" + e(d)).join(", ") : "Войдите в свой почтовый ящик") + "</div>" +
      (inf.max && !qr && !wb ? '<button class="big maxb" id="lgm">' + MXI("", "mxw") + "Войти через MAX</button>" : "") +
      (inf.max && !qr && !wb ? '<div class="lgmh">' + (pwh ? "Без пароля: подтвердите в боте" : 'Без пароля — подтвердите вход одной кнопкой в боте</div><div class="orl"><span>или паролем ящика</span>') + "</div>" : "") +
      (pwh ? '<button type="button" class="big sec" id="lgpb">' + ic("key") + "<span>Войти с паролем</span></button>" : "") +
      '<div class="card" id="lgc"' + (pwh ? " hidden" : "") + '><form id="lgf" autocomplete="on">' +
      (wb ? '<div class="lgwb" id="lgwb">' + avatar(wb.n || wb.a, wb.a, wb.p) + '<div class="t"><small>С возвращением</small><b>' + e(wb.n || wb.a) + "</b>" + (wb.n ? "<span>" + e(wb.a) + "</span>" : "") + '</div><button type="button" class="sec" id="lgwx">Другой ящик</button></div>' : "") +
      '<div id="lgaw"' + (wb ? " hidden" : "") + '><div class="lbl" style="margin-top:0">Адрес почты</div><div class="ifi">' + ic("mail") + '<input id="lga" type="email" autocomplete="username" autocapitalize="off" spellcheck="false" placeholder="ivan@' + e(dom0) + '"' + (wb ? ' value="' + e(wb.a) + '"' : "") + "></div></div>" +
      '<div class="lbl"' + (wb ? ' style="margin-top:0"' : "") + '>Пароль</div>' + pwField("lgp", "пароль от ящика", "current-password", "lock") + capsHtml +
      '<label class="rmb"><input type="checkbox" id="lgr" checked><span>Запомнить меня на этом устройстве<small>Снимите на чужом компьютере — выход при закрытии браузера</small></span></label>' +
      '<div class="lgerr" id="lgerr" role="alert" hidden></div><div class="lglk" id="lglk" hidden></div><div class="lgleft" id="lgleft" hidden></div><div class="lglnk" id="lglnk" hidden></div>' +
      '<div class="btns"><button class="big' + (inf.max && !qr && !wb ? " sec" : "") + '" id="lgo" type="submit">' + ic("ok") + "<span>Войти</span></button></div></form></div>" +
      (qr ? '<button class="big sec" id="lgm">' + MXI("", "") + "Войти через MAX на этом компьютере</button>" : inf.max && wb ? '<div class="orl"><span>или без пароля</span></div><button class="big sec" id="lgm">' + MXI("", "") + "Войти через MAX</button>" : "") +
      '<div class="afoot">' + (canReg ? '<span><a href="#" id="lgreg">Создать ящик</a></span>' : inf.mode === "req" && inf.max ? "<span>Нет ящика? Заявка — через MAX</span>" : "") + '<span><a href="#" id="lgfg">Забыли пароль?</a></span></div>' +
      '<div class="lgft">' + LGFT.map((x, i) => '<button type="button" data-ft="' + i + '" aria-expanded="false">' + ic(x[0]) + x[1] + "</button>").join("") + '<button type="button" id="lgpv">' + ic("eye") + 'Как мы храним данные</button></div><div class="lgfh" id="lgfh" hidden></div>';
  } else if (canReg) {
    c = '<div class="rgw">' + (iv ? '<div class="invb">' + ic("ticket") + "<div><b>Вас пригласили в почту " + invDomsH({ domains: iv.doms, dom: iv.dom }) + "</b><small>" + (rdoms.length > 1 ? "Выберите домен ниже · ящик создастся" : "Ящик создастся") + " сразу, без ожидания · мест: " + iv.left + " · до " + fmtD(iv.exp).slice(0, 5) + "</small></div></div>"
      : INV ? '<div class="invb bad">' + ic("x") + "<div><b>Приглашение не действует</b><small>Срок вышел или места закончились — попросите у администратора новую ссылку.</small></div></div>" : "") +
      (logo && !wide() ? '<img class="authl" alt="" src="' + logo + '">' : "") + "<h1>Новый ящик</h1>" +
      '<div class="rsteps rsw"><button data-st="1" class="on"><span>1</span>Адрес</button><i></i><button data-st="2" disabled><span>2</span>Пароль</button><i></i><button data-st="3" disabled><span>3</span>О себе</button></div>' +
      '<div class="card rgf"><section data-sp="1">' +
      (rdoms.length > 1 ? '<div class="lbl" style="margin-top:0">Домен</div><div class="seg" id="rd">' + rdoms.map((d, i) => '<button data-d="' + e(d) + '" class="' + (i ? "" : "on") + '">@' + e(d) + "</button>").join("") + "</div>" : "") +
      '<div class="lbl"' + (rdoms.length > 1 ? "" : ' style="margin-top:0"') + '>Придумайте адрес</div><label class="rgin"><input id="rl" autocomplete="off" autocapitalize="off" autocorrect="off" spellcheck="false" maxlength="40" placeholder="ivan.petrov"><span class="rdom">@' + e(dom0) + "</span></label>" +
      '<div class="rst" id="rst"></div><div class="chips" id="rsg"></div>' +
      '<div class="muted rgh">Латиница, цифры, точка и дефис. Адрес потом не поменять — выберите тот, что не стыдно дать коллегам.</div>' +
      '<div class="btns"><button class="big" id="rn1" disabled>Далее' + ic("chev") + "</button></div></section>" +
      '<section data-sp="2" hidden><div class="lbl" style="margin-top:0">Пароль — от 10 символов</div>' + pwField("rp1", "придумайте пароль", "new-password") +
      '<div class="pwm" id="pwm"><i></i><i></i><i></i><i></i><span></span></div>' +
      '<button type="button" class="sec pwg" id="pwg">' + ic("zap") + "Придумать за меня</button>" +
      '<div class="lbl">Ещё раз</div>' + pwField("rp2", "повторите пароль", "new-password") + capsHtml + '<div class="rst" id="rpst"></div>' +
      '<div class="btns"><button class="sec" data-back="1">Назад</button><button class="big" id="rn2" disabled>Далее' + ic("chev") + "</button></div></section>" +
      '<section data-sp="3" hidden><div class="lbl" style="margin-top:0">Имя — так подписывать письма</div><input id="rn" maxlength="60" autocomplete="name" placeholder="Иван Петров">' +
      '<div class="rgpv" id="rpv"></div>' + regAbout().replace("<details ", "<details open ") +
      '<input id="hpx" tabindex="-1" autocomplete="off" aria-hidden="true" style="position:absolute;left:-9999px;width:1px;height:1px;opacity:0">' +
      (inf.quota ? '<div class="rgnote">' + ic("disk") + "<span>Размер ящика — " + inf.quota + " ГБ</span></div>" : "") +
      '<div class="btns"><button class="sec" data-back="2">Назад</button><button class="big" id="rgo" disabled>' + ic("check") + "Создать ящик</button></div></section></div>" +
      '<div class="afoot"><span>Уже есть ящик? <a href="#" id="lgin">Войти</a></span></div></div>';
  } else {
    c = "<h1>" + e(ttlDom) + "</h1>" + '<div class="card">' + (inf.mode === "req" ? empty("clock", "Ящики выдаются по заявкам", inf.max ? "Заявку принимает бот MAX: войдите через MAX — откроется форма, а ответ администратора придёт в бот." : "Обратитесь к администратору сервера.")
      : empty("lock", "Ящики выдаются по приглашению", "Попросите у администратора ссылку-приглашение.")) + "</div>" + (inf.mode === "req" && inf.max ? '<button class="big maxb" id="lgm">' + MXI("", "mxw") + "Войти через MAX</button>" : "") +
      '<div class="afoot"><span><a href="#" id="lgin">Войти</a></span></div>';
  }
  const hx = $("#hx"); if (hx) hx.innerHTML = "";
  M.innerHTML = '<div class="auth">' + ABG + '<div class="authg">' + (wide() ? authShow(inf, dom0, qr) : "") + '<div class="authc">' + (festNY() ? '<i class="grl" aria-hidden="true"></i>' : "") + frost("tl", "tr", "bl", "br") + thSw() + c + "</div></div></div>";
  // Телефон: переключатель темы — значком в шапке, а не отдельной строкой над логотипом
  if (!wide() && hx && $("#thsw")) hx.appendChild($("#thsw"));
  thBind();
  M.querySelectorAll("[data-ft]").forEach((b) => (b.onclick = () => {
    const h = $("#lgfh"), on = b.getAttribute("aria-expanded") !== "true";
    M.querySelectorAll("[data-ft]").forEach((x) => x.setAttribute("aria-expanded", String(on && x === b)));
    h.hidden = !on; if (on) { h.textContent = LGFT[Number(b.dataset.ft)][2]; h.classList.remove("in"); void h.offsetWidth; h.classList.add("in"); }
  }));
  if ($("#lgpv")) $("#lgpv").onclick = () => privacySheet((inf.domains || [])[0]);
  if (qr) qrInline();
  if ($("#lgm")) $("#lgm").onclick = maxLogin;
  if ($("#lgreg")) $("#lgreg").onclick = (ev) => { ev.preventDefault(); hap("s"); vLogin("reg"); };
  if ($("#lgin")) $("#lgin").onclick = (ev) => { ev.preventDefault(); hap("s"); vLogin("in"); };
  if ($("#lgfg")) $("#lgfg").onclick = (ev) => { ev.preventDefault(); forgotSheet(inf); };
  const F = $("#lgf");
  if (F) {
    const A = $("#lga"), P = $("#lgp"), B = $("#lgo");
    if ($("#lgpb")) $("#lgpb").onclick = () => { hap("s"); pwShow(); A.focus(); };
    pwBind(F); addrSug(A, inf.domains.length ? inf.domains : [dom0], P, true);
    const lk = Number(sget(SS, "jsm_lock")) || 0;
    if (lk > Date.now() / 1000) lockRun(lk); else setTimeout(() => (wb ? P : A).focus(), 200);
    if ($("#lgwx")) $("#lgwx").onclick = () => { hap("s"); sset(LS, "jsm_lastbox", ""); $("#lgwb").remove(); $("#lgaw").hidden = false; A.value = ""; A.focus(); };
    // Ошибка — у полей формы, а не всплывающим сообщением; исправили поле — ошибка уходит
    const er = $("#lgerr");
    const err = (t, fl) => {
      pwShow(); er.hidden = false; er.innerHTML = ic("x") + "<span></span>"; er.lastChild.textContent = t;
      F.querySelectorAll(".lbad").forEach((x) => x.classList.remove("lbad")); fl.forEach((x) => (x.closest(".ifi") || x).classList.add("lbad"));
      F.classList.remove("shake"); void F.offsetWidth; F.classList.add("shake"); hap("n", "error");
    };
    [A, P].forEach((x) => x.addEventListener("input", () => { er.hidden = true; F.querySelectorAll(".lbad").forEach((y) => y.classList.remove("lbad")); }));
    const done = (a) => {
      if ($("#lgr").checked) sset(LS, "jsm_lastbox", JSON.stringify({ a: a, n: wb && wb.a === a ? wb.n || "" : "", p: wb && wb.a === a ? wb.p || "" : "" })); else sset(LS, "jsm_lastbox", "");
      B.classList.remove("ld"); B.classList.add("okd"); B.lastChild.textContent = "Готово";
      setTimeout(() => loggedIn(), 380);
    };
    F.onsubmit = async (ev) => {
      ev.preventDefault();
      if (!A.value.trim() || !P.value) { if (wb && !A.value.trim()) $("#lgaw").hidden = false; return err(!A.value.trim() ? "Введите адрес почты" : "Введите пароль", [!A.value.trim() ? A : P]); }
      B.disabled = true; B.classList.add("ld"); er.hidden = true;
      try {
        const a0 = { addr: A.value.trim(), pass: P.value, rem: $("#lgr").checked }, r = await pre("wlogin", a0);
        if (r.need2fa) { B.disabled = false; B.classList.remove("ld"); return tfaStep(a0, () => { P.value = ""; done(a0.addr); }); }
        P.value = ""; done(a0.addr);
      }
      catch (x) {
        B.disabled = false; B.classList.remove("ld");
        if (x.wait) { lockRun(Date.now() / 1000 + x.wait); return; }
        err(x.message, /адрес|ящик/i.test(x.message) && !/пароль/i.test(x.message) ? [A] : [A, P]); P.select();
        // Второй ящик, привязанный к профилю: у него свой пароль — проще войти основным адресом
        const ln = $("#lglnk");
        if (ln) { ln.hidden = !x.lnk; if (x.lnk) ln.innerHTML = ic("link") + "<div><b>Это ваш дополнительный ящик?</b><span>У него свой пароль. Войдите основным адресом — тем, к которому он привязан, — а между ящиками переключайтесь внутри. Новый пароль этому ящику может задать администратор.</span></div>"; }
        const lf = $("#lgleft");
        if (x.left !== undefined && x.left <= 3) { lf.hidden = false; lf.innerHTML = ic("lock") + "<span>Осталось попыток: <b>" + x.left + '</b>. Не помните пароль? <a href="#">Восстановить</a></span>'; lf.querySelector("a").onclick = (ev2) => { ev2.preventDefault(); forgotSheet(inf); }; }
      }
    };
    return;
  }
  const L = $("#rl");
  if (!L) return;
  regWizard(M, inf, dom0, iv);
}
// Регистрация по шагам: адрес (с проверкой и свободными вариантами) → пароль (сила, генератор) → о себе → готово
function regWizard(M, inf, dom0, iv) {
  const t0 = Date.now();
  let dom = dom0, ok = false, tm = 0, seq = 0, step = 1;
  const L = $("#rl"), N = $("#rn"), P1 = $("#rp1"), P2 = $("#rp2"), st = $("#rst"), sg = $("#rsg"), pst = $("#rpst"), pm = $("#pwm");
  const show = (n) => {
    step = n; hap("s");
    M.querySelectorAll("[data-sp]").forEach((x) => { const on = Number(x.dataset.sp) === n; x.hidden = !on; if (on) { x.classList.remove("in"); void x.offsetWidth; x.classList.add("in"); } });
    M.querySelectorAll("[data-st]").forEach((b) => { const k = Number(b.dataset.st); b.classList.toggle("on", k <= n); b.classList.toggle("cur", k === n); b.disabled = k > n; });
    setTimeout(() => (n === 1 ? L : n === 2 ? P1 : N).focus(), 80);
  };
  M.querySelectorAll("[data-st]").forEach((b) => (b.onclick = () => { const k = Number(b.dataset.st); if (k < step) show(k); }));
  M.querySelectorAll("[data-back]").forEach((b) => (b.onclick = () => show(Number(b.dataset.back))));
  const sugs = (list) => {
    sg.innerHTML = list && list.length ? '<span class="muted">Свободны:</span>' + list.map((x) => '<button class="chip" data-s="' + e(x) + '">' + e(x) + "</button>").join("") : "";
    sg.querySelectorAll("[data-s]").forEach((b) => (b.onclick = () => { L.value = b.dataset.s; hap("s"); chk(); }));
  };
  const chk = () => {
    ok = false; $("#rn1").disabled = true; sugs([]);
    const v = L.value; if (!v) { st.className = "rst"; st.textContent = ""; return; }
    st.className = "rst wait"; st.textContent = "Проверяю…";
    clearTimeout(tm); const my = ++seq;
    tm = setTimeout(async () => {
      try {
        const c = await pre("wregcheck", { login: v, dom: dom, inv: INV });
        if (my !== seq) return;
        ok = c.ok; $("#rn1").disabled = !ok;
        st.className = "rst " + (ok ? "ok" : "bad"); st.innerHTML = ic(ok ? "check" : "x") + "<span></span>"; st.lastChild.textContent = ok ? c.addr + " свободен" : c.msg;
        if (!ok) sugs(c.sug); else hap("s");
      } catch (x) { if (my === seq) { st.className = "rst bad"; st.textContent = x.message; } }
    }, 450);
  };
  L.addEventListener("input", () => { const c = L.value.toLowerCase().replace(/\s+/g, "").replace(/@.*$/, ""); if (c !== L.value) L.value = c; chk(); });
  L.addEventListener("keydown", (ev) => { if (ev.key === "Enter" && ok) show(2); });
  if ($("#rd")) $("#rd").querySelectorAll("[data-d]").forEach((b) => (b.onclick = () => {
    dom = b.dataset.d; $(".rdom").textContent = "@" + dom; hap("s");
    $("#rd").querySelectorAll("[data-d]").forEach((x) => x.classList.toggle("on", x === b)); chk();
  }));
  $("#rn1").onclick = () => { if (ok) show(2); };
  // Шаг 2: пароль
  const pOk = () => pwScore(P1.value, L.value).s >= 1 && P1.value === P2.value;
  const pupd = () => {
    const sc = pwScore(P1.value, L.value);
    pm.dataset.s = P1.value ? sc.s : ""; pm.querySelector("span").textContent = P1.value ? "Надёжность: " + sc.t : "";
    pst.className = "rst" + (P2.value ? (pOk() ? " ok" : " bad") : "");
    pst.textContent = !P2.value ? "" : sc.s < 1 ? "Пароль " + sc.t : P1.value !== P2.value ? "Пароли не совпадают" : "Пароли совпадают";
    $("#rn2").disabled = !pOk();
  };
  P1.oninput = P2.oninput = pupd;
  P2.addEventListener("keydown", (ev) => { if (ev.key === "Enter" && pOk()) show(3); });
  $("#pwg").onclick = () => {
    const g = pwGen(); P1.value = P2.value = g; P1.type = P2.type = "text";
    M.querySelectorAll('[data-pw="rp1"],[data-pw="rp2"]').forEach((b) => b.classList.add("on"));
    pupd(); copyText(g, "Пароль придуман и скопирован — сохраните его");
  };
  $("#rn2").onclick = () => { if (pOk()) show(3); };
  pwBind(M);
  // Шаг 3: о себе
  const pv = () => { const a = (L.value || "имя") + "@" + dom, nm = N.value.trim() || a; $("#rpv").innerHTML = '<span class="muted">Так увидят ваши письма:</span><div class="rgfrom">' + avatar(nm, a) + '<div style="min-width:0"><b>' + e(nm) + '</b><div class="muted">' + e(a) + "</div></div></div>"; $("#rgo").disabled = !N.value.trim(); };
  N.addEventListener("input", pv); pv();
  regAboutBind(M);
  $("#rgo").onclick = async () => {
    const go2 = $("#rgo"); go2.disabled = true;
    try {
      const r = await pre("wreg", Object.assign({ login: L.value, dom: dom, name: N.value.trim(), pass: P1.value, hp: $("#hpx").value, t: Date.now() - t0, inv: INV }, regAboutVal(M)));
      P1.value = P2.value = "";
      regWebDone(r.addr);
    } catch (x) { fail(x); go2.disabled = false; if (/адрес|имя ящика|занят/i.test(x.message)) show(1); }
  };
  show(1);
}
// Ящик создан на сайте: праздник, адрес крупно и что делать дальше
function regWebDone(addr) {
  const M = $("#main");
  M.innerHTML = '<div class="auth">' + ABG + '<div class="authc rgdone"><div class="card rgok"><div class="cft">' + Array.from({ length: 34 }, (_, i) => '<i style="left:' + ((i * 37) % 100) + "%;animation-delay:" + ((i % 9) * 0.08).toFixed(2) + "s;background:hsl(" + ((i * 47) % 360) + ',80%,60%)"></i>').join("") + "</div>" +
    '<div class="eic big">' + ic("check") + "</div><h2>Ящик готов!</h2>" +
    '<button class="rgad" id="rgad" title="Скопировать">' + e(addr) + ic("copy") + "</button>" +
    '<div class="muted" style="margin:10px 4px 0">Логин — этот адрес, пароль — тот, что вы придумали. Вы уже вошли.</div>' +
    '<div class="rgnx"><button id="rgm"><span class="tic">' + ic("in") + '</span><b>Открыть почту</b><small>письма, папки, отправка</small></button>' +
    '<button id="rgs2"><span class="tic" style="--c:#0ea5e9">' + ic("phone") + '</span><b>Настроить телефон</b><small>QR-код для почтовой программы</small></button>' +
    '<button id="rgp"><span class="tic" style="--c:#f59e0b">' + ic("user") + '</span><b>Заполнить профиль</b><small>фото, запасной адрес</small></button></div></div></div></div>';
  hap("n", "success");
  $("#rgad").onclick = () => copyText(addr, "Адрес скопирован");
  $("#rgm").onclick = () => loggedIn();
  $("#rgs2").onclick = () => loggedIn("setup");
  $("#rgp").onclick = () => loggedIn("prof");
}
// «Войти через MAX»: QR-код и ссылка на бота; сайт ждёт, пока вход подтвердят в боте
async function maxLogin() {
  let s;
  try { s = await pre("wlstart"); } catch (x) { return fail(x); }
  const sv = String(s.svg || ""), i = sv.indexOf("<svg");
  const m = sheet("<h3>" + MXI() + ' Вход через MAX</h3><p class="muted">На телефоне нажмите «Открыть MAX», на компьютере — наведите камеру телефона на код. В боте нажмите «✅ Да, войти» — и сайт откроется сам.</p>' +
    (i >= 0 ? '<div class="qr">' + sv.slice(i) + "</div>" : "") + '<div class="btns"><button id="wlo">' + ic("share") + 'Открыть MAX</button></div><div class="rst wait" id="wls" style="justify-content:center">Ждём подтверждения в MAX…</div>');
  m.querySelector("#wlo").onclick = () => { try { window.open(s.link, "_blank", "noopener"); } catch (x) { location.href = s.link; } };
  const st = m.querySelector("#wls"), t0 = Date.now();
  while (m.isConnected && Date.now() - t0 < 600e3) {
    await new Promise((ok) => setTimeout(ok, 2000));
    if (!m.isConnected) return;
    try {
      const r = await pre("wlpoll", { code: s.code, key: s.key });
      if (r.wsid) { m.close(); toast("Вход выполнен"); return loggedIn(); }
    } catch (x) { st.className = "rst bad"; st.textContent = x.message; return; }
  }
  if (m.isConnected) { st.className = "rst bad"; st.textContent = "Время вышло — закройте и начните заново"; }
}
// Параметр запуска из ссылки max.ru/бот?startapp=…: m_ID — открыть письмо
const START = (() => { try { return (W && W.initDataUnsafe && W.initDataUnsafe.start_param) || new URLSearchParams(location.search).get("WebAppStartParam") || (/^[A-Za-z0-9_-]{1,64}$/.test(new URLSearchParams(location.search).get("m") || "") ? "m_" + new URLSearchParams(location.search).get("m") : new URLSearchParams(location.search).get("go") === "setup" ? "go_setup" : ""); } catch (x) { return ""; } })();
// Администратор попросил новый пароль: на сайте, пока его не сменят, открыта только эта страница
function mustPass() {
  if (!ME || !ME.pmust || !ME.web || ME.role === "admin" || PREVIEW) return false;
  document.querySelectorAll("#tabs, .fab").forEach((x) => (x.hidden = true));
  $("#main").innerHTML = '<div class="card mpass"><span class="mhi">' + ic("lock") + "</span><h2>Придумайте новый пароль</h2><p class=\"muted\">Администратор просит сменить пароль ящика " + e(ME.box) + ". После этого откроется почта. В телефоне и почтовых программах пароль тоже нужно будет обновить.</p>" +
    '<div class="btns"><button class="big" id="mpgo">' + ic("key") + 'Сменить пароль</button><button class="sec" id="mpout">' + ic("logout") + "Выйти</button></div></div>";
  // Придуманный сервером пароль показывается в окне — ждём, пока его закроют
  const go1 = () => passSheet(ME.box, true, () => { BC.clear(); const t = setInterval(() => { if (!document.querySelector(".modal")) { clearInterval(t); location.reload(); } }, 400); });
  $("#mpgo").onclick = go1;
  $("#mpout").onclick = () => webLogout();
  return true;
}
async function boot(prefsP) {
  setWint(ME.wint);
  if (mustPass()) return;
  // QR-код с «Подключения»: на телефоне сразу открывается эта страница, у администратора — его ящик
  const toSetup = START === "go_setup" && ME.role !== "none";
  if (toSetup) { if (ME.box && admMode()) MODE = ""; try { history.replaceState(null, "", location.pathname); } catch (x) { /* не важно */ } }
  $("#ttl").textContent = admMode() ? "Панель сервера" : ME.role === "none" ? appName("Почта") : appName();
  if (ME.prof && ME.prof.dn) ME.name = ME.prof.dn;
  try { const o = JSON.parse(sget(LS, "jsm_lastbox") || "null"); if (o && ME.box && o.a.toLowerCase() === ME.box.toLowerCase() && ME.name) { const p = (ME.prof && ME.prof.photo) || ME.mph || ""; if (o.n !== ME.name || (o.p || "") !== p) sset(LS, "jsm_lastbox", JSON.stringify({ a: o.a, n: ME.name, p: p })); } } catch (x) { /* не важно */ }
  $("#sub").textContent = domsTxt(ME.mdoms) || ME.host || "";
  // Часовой пояс — с устройства, если человек его ещё не выбирал
  if (ME.prof && !ME.prof.tz && devTz()) call("myprofset", { tz: devTz() }).then((r) => { ME.prof = r.prof; }).catch(() => null);
  hdrX();
  if (ME.role === "none") { $("#tabs").hidden = true; return vReg(); }
  const tabs = ownTabs();
  setTabs(tabs);
  setBadge(ME.requests || 0);
  setMeUnread(ME.unread || 0);
  fab(admMode());
  setTimeout(pushKeep, 4000);
  const om = /^m_([A-Za-z0-9_-]{1,64})$/.exec(START);
  if (om && ME.box) { await go("my"); mailPage(om[1]); return; }
  // Кнопки новости в MAX: n_<новость> — открыть её, g_<новость>_<раздел> — сразу в раздел
  const nm = /^(?:n_([0-9a-f]{12})|g_(0|[0-9a-f]{12})_([a-z]{2,12}))$/.exec(START);
  if (nm && ME.box) { await go("my"); if (nm[1]) newsPage(nm[1]); else nwGo(nm[3], nm[2] === "0" ? "" : nm[2]); return; }
  if (toSetup) return go("setup");
  if (START === "f_junk" && ME.box) {
    await go("my");
    const fj = await call("myfolders").then((r) => (r.folders.find((x) => x.role === "junk") || {}).id || "").catch(() => "");
    mailsPage(fj); return;
  }
  go(tabs[0]);
  try { const o = BC.get(); if (o && o.tab !== tabs[0]) { o.tab = tabs[0]; sset(BC.st(), "jsm_boot", JSON.stringify(o)); } } catch (x) { /* не важно */ }
  if (ME.role === "user" && prefsP) { await prefsP; if (!PREF.onb && !ME.onb) onboard(true); }
}
// Второй фактор при входе: 6 цифр из приложения или резервный код
function tfaStep(a0, done) {
  let bk = false;
  const m = sheet("<h3>" + ic("shield") + ' Код из приложения</h3><p class="muted" id="tfh">Откройте приложение-аутентификатор (Яндекс Ключ, Google Authenticator и т. п.) и введите 6 цифр для ' + e(a0.addr) + ".</p>" +
    '<input id="tfc" class="tfc" inputmode="numeric" autocomplete="one-time-code" maxlength="6" placeholder="••••••">' + '<div class="rst" id="tfs"></div>' +
    '<div class="btns"><button id="tfo" disabled>' + ic("ok") + 'Войти</button></div><div class="muted" style="margin-top:10px;font-size:13px"><a href="#" id="tfb">Нет телефона? Резервный код</a></div>');
  const C = m.querySelector("#tfc"), O = m.querySelector("#tfo"), S = m.querySelector("#tfs");
  const okLen = () => (bk ? /^[a-z0-9]{10}$/i.test(C.value.trim()) : /^\d{6}$/.test(C.value));
  const go = async () => {
    if (!okLen()) return;
    O.disabled = true; S.className = "rst wait"; S.textContent = "Проверяем…";
    try { const r = await pre("wlogin", Object.assign({}, a0, { code: C.value.trim() })); if (r.wsid) { m.close(); hap("n", "success"); toast("Вход выполнен"); done(); } }
    catch (x) { S.className = "rst bad"; S.textContent = x.message + (x.left !== undefined && x.left <= 3 ? " · осталось попыток: " + x.left : ""); C.select(); O.disabled = false; hap("n", "error"); }
  };
  C.oninput = () => { if (!bk) C.value = C.value.replace(/\D/g, "").slice(0, 6); O.disabled = !okLen(); if (!bk && C.value.length === 6) go(); };
  O.onclick = go;
  C.onkeydown = (ev) => { if (ev.key === "Enter") go(); };
  m.querySelector("#tfb").onclick = (ev) => {
    ev.preventDefault(); bk = !bk; C.value = ""; O.disabled = true;
    C.maxLength = bk ? 12 : 6; C.inputMode = bk ? "text" : "numeric"; C.placeholder = bk ? "резервный код" : "••••••";
    m.querySelector("#tfh").textContent = bk ? "Введите один из резервных кодов, сохранённых при включении. Каждый работает один раз." : "Введите 6 цифр из приложения-аутентификатора.";
    ev.target.textContent = bk ? "Ввести код из приложения" : "Нет телефона? Резервный код"; C.focus();
  };
  setTimeout(() => C.focus(), 250);
}
// Ссылка …/?v=privacy (Policy в security.txt) открывает «Как мы храним данные» поверх страницы
if (/[?&]v=privacy\b/.test(location.search)) setTimeout(() => privacySheet(), 900);
