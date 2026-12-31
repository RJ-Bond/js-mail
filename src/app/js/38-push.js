// ---------- Уведомления на этом устройстве (Web Push): приходят, даже когда почта закрыта. Внутри MAX их присылает бот
// Подписка у браузера одна, получателей два: письма ящика (mypush) и уведомления администратора (adm_notif)
function pushOk() {
  return !INMAX() && "serviceWorker" in navigator && "PushManager" in window && "Notification" in window && window.isSecureContext;
}
// iPhone умеет пуши только у почты, добавленной на экран «Домой»
const pushIos = () => !INMAX() && IOS && !PWA_ON() && !("PushManager" in window);
const pushMine = () => pushOk() && Notification.permission === "granted" && !!(ME && ME.box) && sget(LS, "jsm_push") === ME.box.toLowerCase();
const pushReg = async () => {
  const r = (await navigator.serviceWorker.getRegistration()) || (await navigator.serviceWorker.register("sw.js", swScope()));
  await navigator.serviceWorker.ready;
  return r;
};
// Включено ли для администратора — знает сервер: сама подписка могла остаться от писем
async function pushAdm() {
  if (!pushOk() || Notification.permission !== "granted") return false;
  const g = await navigator.serviceWorker.getRegistration(),
    s = g && (await g.pushManager.getSubscription());
  return s ? !!(await call0("adm_notif", { op: "st", sub: s.toJSON() })).on : false;
}
async function pushSub(on, act) {
  act = act || "adm_notif";
  const g = await pushReg();
  let s = await g.pushManager.getSubscription();
  if (!on) {
    if (act === "mypush") sset(LS, "jsm_push", "");
    if (!s) return "Уведомления на этом устройстве выключены";
    const r = await call0(act, { op: "unsub", sub: s.toJSON() });
    if (!r.left) await s.unsubscribe();
    return r.message;
  }
  if ((await Notification.requestPermission()) !== "granted") throw new Error("Браузер не разрешил уведомления — включите их в настройках сайта");
  if (!s) {
    const k = (await call0(act, { op: "vapid" })).key,
      raw = atob(k.replace(/-/g, "+").replace(/_/g, "/") + "===".slice((k.length + 3) % 4));
    s = await g.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: Uint8Array.from(raw, (c) => c.charCodeAt(0)) });
  }
  const r = await call0(act, { op: "sub", sub: s.toJSON() });
  if (act === "mypush") {
    sset(LS, "jsm_push", ME.box.toLowerCase());
    sset(LS, "jsm_pusht", String(Date.now()));
    // Прежние уведомления «пока сайт открыт» больше не нужны — иначе о письме придёт два
    sset(LS, "jsm_bn", "");
  }
  return r.message;
}
// Вошли снова или сменили пароль — сервер прежнюю подписку забыл: раз в сутки и после входа подтверждаем её молча
async function pushKeep() {
  try {
    if (!pushMine() || PREVIEW) return;
    if (sget(LS, "jsm_pushs") === String(SID || "") && Date.now() - Number(sget(LS, "jsm_pusht") || 0) < 86400e3) return;
    await pushSub(true, "mypush");
    sset(LS, "jsm_pushs", String(SID || ""));
  } catch (x) {
    /* в следующий раз */
  }
}
// Выход из почты: на этом устройстве больше ничего не показываем
async function pushOut() {
  try {
    sset(LS, "jsm_push", "");
    const g = "serviceWorker" in navigator && (await navigator.serviceWorker.getRegistration()),
      s = g && g.pushManager && (await g.pushManager.getSubscription());
    if (!s) return;
    await call0("mypush", { op: "all", sub: s.toJSON() }).catch(() => null);
    await s.unsubscribe();
  } catch (x) {
    /* подписка пропадёт вместе со входом */
  }
}
// Строка-переключатель в «Профиле»: что доступно именно в этом браузере
function pushRow() {
  if (PREVIEW || INMAX()) return "";
  if (pushOk()) return tgl("push", "На этом устройстве", "придут, даже когда почта закрыта", pushMine(), "bell");
  if (pushIos()) return '<div class="tg lnk" data-ed="ios"><span class="tl"><span class="tic">' + ic("bell") + '</span><span class="tt">На этом iPhone<small>сначала добавьте почту на экран «Домой»</small></span></span>' + ic("chev", "chev") + "</div>";
  return "Notification" in window ? tgl("bn", "В этом браузере", "пока сайт открыт", BN.on(), "bell") : "";
}
const pushIosHelp = () =>
  sheet(
    "<h3>" +
      ic("bell") +
      ' Уведомления на iPhone</h3><ol class="stl"><li>Откройте почту в Safari.</li><li>Нажмите «Поделиться» → «На экран „Домой“».</li><li>Откройте почту новым значком и включите уведомления здесь же.</li></ol><p class="muted">Нужна iOS 16.4 или новее.</p>',
  );
// Нажали на уведомление: письмо — открыть его, остальное — лента администратора
if (!INMAX() && "serviceWorker" in navigator)
  navigator.serviceWorker.addEventListener("message", (ev) => {
    if (!ev.data || !ev.data.go) return;
    const m = /[?&]m=([A-Za-z0-9_-]{1,64})/.exec(ev.data.go);
    if (!m) {
      if (admMode() && /v=notif/.test(ev.data.go)) notifSheet();
      return;
    }
    if (!ME || !ME.box || PREVIEW) return;
    // Открыт другой ящик — письмо искали бы в нём; начинаем со своего
    if (SHBOX || MYACC || document.querySelector(".cwin")) return window.open(ev.data.go, "_blank");
    if (admMode()) setMode("");
    mailPage(m[1]);
  });
Object.assign(EN, {
  "На этом устройстве": "On this device",
  "придут, даже когда почта закрыта": "delivered even when mail is closed",
  "На этом iPhone": "On this iPhone",
  "сначала добавьте почту на экран «Домой»": "first add mail to the Home Screen",
  "В этом браузере": "In this browser",
  "пока сайт открыт": "while the site is open",
  "Уведомления на iPhone": "Notifications on iPhone",
  "Откройте почту в Safari.": "Open your mail in Safari.",
  "Нажмите «Поделиться» → «На экран „Домой“».": "Tap Share → Add to Home Screen.",
  "Откройте почту новым значком и включите уведомления здесь же.": "Open mail from the new icon and turn notifications on here.",
  "Нужна iOS 16.4 или новее.": "Requires iOS 16.4 or later.",
  "Уведомления включены на этом устройстве": "Notifications are on for this device",
  "Уведомления на этом устройстве выключены": "Notifications are off for this device",
  "Включите — придут, даже когда почта закрыта.": "Turn them on: they arrive even when mail is closed.",
  "Время — по вашему поясу:": "Time is in your time zone:",
});
