// ---------- Сайт без MAX: вход паролем ящика, через MAX, регистрация
async function pre(action, args) {
  let r, o;
  try { r = await fetch(API, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ pre: action, args: args || {} }) }); o = await r.json(); }
  catch (x) { throw new Error("Нет связи с сервером"); }
  if (o.error) { const er = new Error(o.error); er.wait = o.wait; er.left = o.left; er.need2fa = o.need2fa; er.lnk = o.lnk; throw er; }
  // «Не запоминать»: сессия только до закрытия вкладки
  // Сам вход — в cookie (HttpOnly), здесь только метка «c.…»
  if (o.wsid) { SID = o.wsid; sset(SS, "jsm_sid", SID); sset(LS, "jsm_wsid", args && args.rem === false ? "" : SID); }
  return o;
}
async function loggedIn(then) {
  try { ME = await call("me"); } catch (x) { return fail(x); }
  $("#tabs").hidden = false;
  hap("n", "success");
  await boot(loadPrefs());
  if (then && ME.box && VIEWS[then]) go(then);
}
async function webLogout() {
  if (!(await ask("Выйти из почты на этом устройстве?"))) return;
  await Promise.race([pushOut(), new Promise((r) => setTimeout(r, 3000))]);
  try { await fetch(API, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ logout: 1 }) }); } catch (x) { /* нет связи — cookie истечёт сама */ }
  sset(LS, "jsm_wsid", ""); sset(SS, "jsm_sid", ""); SID = ""; BC.clear();
  location.reload();
}
// Новый пароль ящика: свой (со шкалой надёжности) или «Придумать» — случайный
function passSheet(a, mine, after) {
  const m = sheet("<h3>" + ic("key") + " Новый пароль</h3><p class=\"muted\">" + e(a) + " · старый пароль перестанет работать" + (mine ? " во всех программах" : "") + ".</p>" +
    pwField("npw", "новый пароль, от 10 символов", "new-password") + capsHtml +
    '<div class="pwm" id="npm"><i></i><i></i><i></i><i></i><span></span></div>' +
    '<div id="np2w" hidden>' + pwField("npw2", "повторите пароль", "new-password") + '<div class="pwq" id="npq"></div></div>' +
    '<div class="btns"><button id="npok">' + ic("ok") + 'Сменить пароль</button><button class="sec" id="npg">' + ic("zap") + "Придумать</button></div>" +
    '<p class="muted" style="font-size:12.5px;margin-top:8px">Пустое поле — пароль придумает сервер.</p>');
  pwBind(m);
  const P = m.querySelector("#npw"), pm = m.querySelector("#npm"), login = a.split("@")[0];
  // Повтор пароля: опечатку в скрытом поле иначе не заметить
  const P2 = m.querySelector("#npw2"), q = m.querySelector("#npq");
  const same = () => { q.textContent = P2.value ? (P2.value === P.value ? "✓ Пароли совпадают" : "Пароли не совпадают") : ""; q.className = "pwq" + (P2.value ? (P2.value === P.value ? " ok" : " bad") : ""); };
  const upd = () => { const sc = pwScore(P.value, login); pm.dataset.s = P.value ? sc.s : ""; pm.querySelector("span").textContent = P.value ? "Надёжность: " + sc.t : ""; m.querySelector("#np2w").hidden = !P.value; same(); };
  P.addEventListener("input", upd); P2.addEventListener("input", same);
  m.querySelector("#npg").onclick = () => { P.value = pwGen(); P.type = "text"; P2.value = P.value; P2.type = "text"; upd(); P.focus(); hap("s"); };
  setTimeout(() => P.focus(), 60);
  const go = async () => {
    const v = P.value;
    if (v && pwScore(v, login).s < 1) { toast("Пароль: " + pwScore(v, login).t, true); P.focus(); return; }
    if (v && P2.value !== v) { toast(P2.value ? "Пароли не совпадают" : "Повторите пароль", true); hap("n", "error"); P2.focus(); return; }
    const b = m.querySelector("#npok"); b.disabled = true;
    try {
      const r = await call(mine ? "mypass" : "adm_pass", Object.assign(mine ? {} : { addr: a }, v ? { pass: v } : {}));
      m.close(); hap("n", "success");
      if (v) toast("Пароль изменён"); else secretSheet("Новый пароль" + (mine ? "" : " ящика"), a, r.password, "Старый пароль больше не работает" + (mine ? " — обновите его в программах." : "."));
      if (after) after();
    } catch (y) { fail(y); b.disabled = false; }
  };
  m.querySelector("#npok").onclick = go;
  P.addEventListener("keydown", (ev) => { if (ev.key === "Enter") { ev.preventDefault(); if (P.value && !P2.value) P2.focus(); else go(); } });
  P2.addEventListener("keydown", (ev) => { if (ev.key === "Enter") { ev.preventDefault(); go(); } });
}
// ---------- «Это вы?» после входа с нового места: карточка на «Мой ящик» и страница по ссылке из письма
const lcRows = (x) => '<div class="lcr">' + ic("globe") + "<span>IP <b>" + e(x.ip) + "</b>" + (x.org ? " · " + e(x.org) : "") + "</span></div>" +
  '<div class="lcr">' + ic("phone") + "<span>" + e(x.ln || "") + '</span></div><div class="lcr">' + ic("clock") + "<span>" + e(fmtDT(new Date(x.ts * 1000).toISOString())) + " · " + ago(x.ts) + "</span></div>";
const lcDone = (r) => '<div class="lcd ' + (r.st === "no" ? "bad" : "ok") + '">' + ic(r.st === "no" ? "shield" : "check") + "<span>" + e(r.message || (r.st === "no" ? "Отмечено: вход не ваш" : "Отмечено: это вы")) + "</span></div>";
function lcCards(host) {
  if (!host) return;
  call0("mylc").then((r) => {
    const L = (r.list || []).slice(0, 2).filter((x) => !host.querySelector('.lcc[data-lc="' + x.c + '"]'));
    if (!L.length || !host.isConnected) return;
    host.insertAdjacentHTML("afterbegin", L.map((x) => '<div class="card lcc" data-lc="' + e(x.c) + '"><h2>' + ic("lock") + ' <span class="lcl">Вход с нового места — это вы?</span><span class="lcm">Это вы вошли?</span></h2>' +
      '<button type="button" class="lcs" aria-expanded="false"><span>' + e([x.org || x.ip, ago(x.ts)].filter(Boolean).join(" · ")) + "</span>" + ic("chev", "dn") + '</button><div class="lcx">' + lcRows(x) + "</div>" +
      '<div class="btns"><button data-lv="ok">' + ic("check") + 'Это я</button><button class="sec dng" data-lv="no">' + ic("ban") + '<span class="lcl">Это не я</span><span class="lcm">Не я</span></button></div></div>').join(""));
    host.querySelectorAll(".lcs").forEach((b) => (b.onclick = () => { b.setAttribute("aria-expanded", String(b.closest(".lcc").classList.toggle("open"))); hap("s"); }));
    host.querySelectorAll(".lcc[data-lc]").forEach((c) => c.querySelectorAll("[data-lv]").forEach((b) => (b.onclick = async () => {
      const v = b.dataset.lv;
      if (v === "no" && !(await ask("Отметить вход как чужой? Адрес заблокируем на 30 дней, входы на сайте завершатся — затем смените пароль."))) return;
      b.disabled = true;
      try {
        const z = await call("mylc", { op: v, c: c.dataset.lc });
        hap("n", v === "no" ? "warning" : "success");
        c.querySelector(".btns").outerHTML = lcDone(z);
        if (v === "ok") setTimeout(() => { c.classList.add("lcgo"); setTimeout(() => c.remove(), 400); }, 1800);
        else { c.insertAdjacentHTML("beforeend", '<div class="btns"><button id="lcpw">' + ic("key") + "Сменить пароль</button></div>"); c.querySelector("#lcpw").onclick = () => passSheet(ME.box, true); }
      } catch (x) { fail(x); b.disabled = false; }
    })));
  }).catch(() => null);
}
// Страница по ссылке из письма: ?lc=КОД&v=ok|no — без входа, решение только по нажатию (сканеры писем ссылку открывают сами)
const LC = (() => { try { const q = new URLSearchParams(location.search), c = q.get("lc") || ""; return /^[0-9a-f]{24}$/.test(c) ? { c: c, v: q.get("v") === "no" ? "no" : q.get("v") === "ok" ? "ok" : "" } : null; } catch (x) { return null; } })();
async function vLc() {
  $("#tabs").hidden = true; fab(false);
  $("#ttl").textContent = "Почта"; $("#sub").textContent = "Проверка входа";
  try { history.replaceState(null, "", location.pathname); } catch (x) { /* не важно */ }
  const M = $("#main");
  M.innerHTML = '<div class="card">' + SK.rows(3) + "</div>";
  let d;
  try { d = await pre("wlc", { c: LC.c }); } catch (x) { M.innerHTML = '<div class="auth">' + ABG + '<div class="lcw">' + errBox(x.message) + '<div class="btns"><a class="btn sec" href="' + location.pathname + '">Войти в почту</a></div></div></div>'; return; }
  const draw = (r) => {
    const open = r.st === "new";
    M.innerHTML = '<div class="auth">' + ABG + '<div class="lcw"><div class="card lcc lcp"><span class="lci">' + ic("lock") + "</span><h2>Вход в ящик с нового места</h2>" +
      '<div class="muted" style="margin:-2px 0 10px">' + e(r.a) + "</div>" + lcRows(r) +
      (open ? (LC.v ? '<div class="muted lch">' + (LC.v === "no" ? "Вы нажали «Это не я» в письме — подтвердите здесь." : "Вы нажали «Это я» в письме — подтвердите здесь.") + "</div>" : "") +
        '<div class="btns"><button data-lv="ok"' + (LC.v === "no" ? ' class="sec"' : "") + ">" + ic("check") + 'Это я</button><button class="' + (LC.v === "no" ? "dngf" : "sec dng") + '" data-lv="no">' + ic("ban") + "Это не я</button></div>"
        : lcDone(r) + (r.st === "no" ? '<p class="muted">Смените пароль: войдите в почту → «Профиль» → «Новый пароль». Не помните пароль — на странице входа «Забыли пароль?».</p>' : "")) +
      '<div class="btns"><a class="btn sec" href="' + location.pathname + '">' + ic("mail") + "Войти в почту</a></div></div></div></div>";
    M.querySelectorAll("[data-lv]").forEach((b) => (b.onclick = async () => {
      const v = b.dataset.lv;
      if (v === "no" && !(await ask("Отметить вход как чужой? Адрес заблокируем на 30 дней, входы на сайте завершатся — затем смените пароль."))) return;
      b.disabled = true;
      try { const z = await pre("wlc", { c: LC.c, v: v }); hap("n", v === "no" ? "warning" : "success"); draw(z); } catch (x) { fail(x); b.disabled = false; }
    }));
  };
  draw(d);
}
