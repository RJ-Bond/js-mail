// ---------- Сайт без MAX: вход паролем ящика, через MAX, регистрация
async function pre(action, args) {
  let r, o;
  try { r = await fetch(API, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ pre: action, args: args || {} }) }); o = await r.json(); }
  catch (x) { throw new Error("Нет связи с сервером"); }
  if (o.error) { const er = new Error(o.error); er.wait = o.wait; er.left = o.left; er.need2fa = o.need2fa; throw er; }
  // «Не запоминать»: сессия только до закрытия вкладки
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
