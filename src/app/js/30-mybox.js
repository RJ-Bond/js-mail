// Проверка ящика: что стоит поправить
function myCheck(d, x, f, p) {
  const it = [];
  const pq = d.q > 0 ? Math.round((d.used * 100) / d.q) : 0;
  const sec = secItems(d, x, p).filter((i) => !i[0]);
  if (sec.length)
    it.push([
      "warn",
      "shield",
      sec.length === 1 ? sec[0][2] : "Безопасность: есть что проверить — " + sec.length,
      sec.length === 1 ? sec[0][3] : sec.map((i) => i[2]).join(" · "),
      "prof",
      "Открыть профиль",
    ]);
  if (!d.napp) it.push(["info", "phone", "Нет отдельного пароля для телефона", "Если телефон потеряется, его можно будет отключить, не меняя основной пароль.", "dev", "Создать"]);
  if (f && f.trash && f.junk && f.trash.size + f.junk.size > 50 * 1048576)
    it.push(["info", "trash", "В корзине и спаме " + fmtB(f.trash.size + f.junk.size), "Их можно очистить и освободить место.", "space", "Посмотреть"]);
  if (d.vac && d.vac.on) it.push(["info", "sun", "Включён автоответ", "Не забудьте выключить, когда вернётесь.", "vac", "Выключить"]);
  if (ME.web && pushOk() && !PREVIEW && !pushMine() && Notification.permission !== "denied" && !BN.on())
    it.push(["info", "bell", "Уведомления о письмах выключены", "Включите — придут, даже когда почта закрыта.", "push", "Включить"]);
  if (!d.watch && !ME.web) it.push(["info", "bell", "Уведомления о письмах выключены", "Бот может сообщать о каждом новом письме.", "watch", "Включить"]);
  // Заполненность профиля — как полоса в «Профиле»; скрыта там — не напоминаем и здесь
  if (p && !PREVIEW && !(Number(sget(LS, "jsm_pfban") || 0) > Date.now())) {
    const dn = pfDone(p, p.dn || ME.name);
    if (dn.n < dn.it.length)
      it.push([
        "info",
        "gift",
        "Заполните профиль — " + dn.n + " из " + dn.it.length,
        "Не хватает: " +
          dn.it
            .filter((x) => !x[2])
            .map((x) => x[1].toLowerCase())
            .join(", ") +
          ".",
        "prof",
        "Заполнить",
      ]);
  }
  if (!it.length && pq >= 90) return "";
  if (!it.length)
    return (
      '<div class="card allok">' + pic("all-ok", '<span class="ic">✓</span>') + '<div><b>С ящиком всё в порядке</b><div class="muted">место есть, пересылок наружу нет, входы обычные</div></div></div>'
    );
  const col = { bad: "bad", warn: "warn", info: "acc" };
  // На телефоне — одной строкой «Проверка ящика · 2 совета», подробности по нажатию
  return (
    '<div class="card mck' +
    (wide() && innerWidth < 1200 ? " open" : "") +
    '"><h2 class="mckh">' +
    ic("check") +
    ' Проверка ящика<span class="mckn">' +
    it.length +
    " " +
    plural(it.length, "совет", "совета", "советов") +
    "</span>" +
    ic("chev", "chev") +
    "</h2>" +
    it
      .map(
        (x) =>
          '<div class="td"><span class="tic" style="--c:var(--' +
          col[x[0]] +
          ')">' +
          ic(x[1]) +
          '</span><div class="t"><b>' +
          e(x[2]) +
          '</b><div class="muted">' +
          e(x[3]) +
          '</div><div class="act"><button class="' +
          (x[0] === "info" ? "sec" : "") +
          '" data-fix="' +
          x[4] +
          '">' +
          e(x[5]) +
          "</button></div></div></div>",
      )
      .join("") +
    "</div>"
  );
}
// Полоса «Место» по папкам и очистка корзины и спама — для карточки и для окна по нажатию на «занято»
function spaceBind(root, d, f, ax, done) {
  if (PREVIEW || !root.querySelector("#spbar")) return;
  call("myspace", ax)
    .then((sp) => {
      const el = root.querySelector("#spbar");
      if (!el) return;
      el.innerHTML = spaceBar(sp, d, f);
      el.querySelectorAll("[data-fid]").forEach(
        (r) =>
          (r.onclick = () => {
            if (done) done();
            mailsPage(r.dataset.fid);
          }),
      );
      const cl = el.querySelector("#spcl");
      if (cl)
        cl.onclick = async () => {
          const n = ((f.trash && f.trash.n) || 0) + ((f.junk && f.junk.n) || 0);
          if (
            !(await dangerAsk({
              title: "Очистить «Корзину» и «Спам»?",
              text: n + " " + plural(n, "письмо удалится", "письма удалятся", "писем удалятся") + " навсегда. Вернуть их не получится.",
              hold: n > 50,
            }))
          )
            return;
          cl.disabled = true;
          try {
            let k = 0;
            for (const r of ["trash", "junk"]) if (f[r] && f[r].n) k += (await call("myclean", Object.assign({ role: r }, ax))).n || 0;
            if (done) done();
            doneFx("«Корзина» и «Спам» пусты", "Удалено писем: " + k);
            vMy();
          } catch (y) {
            fail(y);
            cl.disabled = false;
          }
        };
    })
    .catch(() => {
      const el = root.querySelector("#spbar");
      if (el) el.innerHTML = "";
    });
}
function spaceSheet(d, f, ax) {
  if (!f || !f.folders) return;
  const m = sheet(
    "<h3>" +
      ic("disk") +
      " Место в ящике</h3>" +
      (d.q > 0 ? usage(d.used, d.q) : '<p class="muted">Занято ' + fmtB(d.used) + ", ограничения нет.</p>") +
      '<div id="spbar"><div class="sk" style="height:12px;border-radius:6px;margin:10px 0"></div></div>' +
      (d.q > 0 && !ax ? '<div class="btns"><button class="sec" id="spmore">' + ic("plus") + "Попросить больше места</button></div>" : ""),
  );
  if (m.querySelector("#spmore"))
    m.querySelector("#spmore").onclick = () => {
      m.close();
      quotaReq(d);
    };
  spaceBind(m, d, f, ax, () => m.close());
}
// Плановые работы на сервере: плашка заранее (за трое суток) и пока они идут
function mtBar() {
  const x = ME && ME.mt,
    n = Date.now() / 1000;
  if (!x || PREVIEW || (x.b && x.b <= n)) return "";
  const on = x.on || x.a <= n,
    d1 = new Date(x.a * 1000),
    d2 = new Date((x.b || x.a) * 1000),
    sd = d1.toDateString() === d2.toDateString();
  const when = x.b ? whenTxt(+d1) + " — " + (sd ? hhmm(d2) : whenTxt(+d2)) : "";
  return (
    '<div class="card mtbar' +
    (on ? " on" : "") +
    '">' +
    ic("sliders") +
    "<div><b>" +
    (on ? "Идут работы на сервере" : "Плановые работы") +
    "</b>" +
    (when ? '<span class="mtw">' + e(when) + "</span>" : "") +
    '<div class="muted">' +
    e(x.t || "") +
    "</div></div></div>"
  );
}
// Последние письма других своих ящиков: видно, не переключаясь; один ящик — три письма, несколько — по два
function othBoxes(host, L) {
  if (!host) return;
  const O = L.filter((x) => x.a !== MYACC);
  if (!O.length) {
    host.innerHTML = "";
    return;
  }
  host.innerHTML =
    '<div class="card feed obx"><h2><span>' +
    (O.length > 1 ? "Другие ящики" : "Другой ящик") +
    "</span></h2>" +
    O.map((x) => {
      const M = (x.lms || (x.lm ? [x.lm] : [])).slice(0, wide() && innerWidth >= 1200 ? 1 : O.length > 1 ? 2 : 3);
      return (
        '<div class="obr" style="' +
        toneCss(accTone(L, x.a)) +
        '"><button class="oba" data-acc="' +
        e(x.a) +
        '" title="Открыть этот ящик"><i></i><span>' +
        e(accAddr(x)) +
        "</span>" +
        (x.un ? '<b class="cnt" title="Непрочитанные">' + (x.un > 99 ? "99+" : x.un) + "</b>" : "") +
        ic("chev") +
        "</button>" +
        (M.length
          ? M.map(
              (l) =>
                '<button class="obl' +
                (l.seen ? "" : " new") +
                '" data-om="' +
                e(l.id) +
                '" data-oa="' +
                e(x.a) +
                '">' +
                avatar(l.from || "?", l.fe || l.from || "") +
                '<span class="obt"><span class="ob1"><b>' +
                e(l.from || "без отправителя") +
                '</b><small class="muted">' +
                mtime(l.ts) +
                '</small></span><span class="ob2">' +
                e(l.subj || "(без темы)") +
                "</span></span></button>",
            ).join("")
          : '<div class="obl"><span class="muted">писем пока нет</span></div>') +
        "</div>"
      );
    }).join("") +
    "</div>";
  host.querySelectorAll("[data-acc]").forEach((b) => (b.onclick = () => accPick(b.dataset.acc)));
  // Письмо другого ящика: переключаемся на него и открываем
  host.querySelectorAll("[data-om]").forEach(
    (b) =>
      (b.onclick = async () => {
        hap("s");
        accSet(b.dataset.oa);
        hdrAcc();
        try {
          await vMy();
          const r = document.querySelector('#myfeed [data-mid="' + CSS.escape(b.dataset.om) + '"]');
          if (r) r.click();
          else mailPage(b.dataset.om);
        } catch (x) {
          fail(x);
        }
      }),
  );
}
function spaceHtml(d, f) {
  if (!f || !f.folders) return "";
  const cnt = (n) => n + " " + plural(n, "письмо", "письма", "писем");
  // Без лимита — одна строка «Место в ящике · 347 КБ», доли по папкам — по нажатию
  const one = !(d.q > 0) && !PREVIEW;
  return (
    '<div class="card' +
    (one ? " spc1" : "") +
    '" id="myspace"><h2' +
    (one ? ' role="button" tabindex="0" aria-expanded="false"' : "") +
    ">" +
    ic("disk") +
    " Место в ящике" +
    (one ? '<span class="spsum">' + fmtB(d.used) + " · без ограничения</span>" + ic("chev", "chev") : "") +
    "</h2>" +
    (one ? "" : usage(d.used, d.q)) +
    (PREVIEW ? "" : '<div id="spbar"><div class="sk" style="height:12px;border-radius:6px;margin:10px 0"></div></div>') +
    (d.q > 0 ? '<div class="btns" style="margin:4px 0 8px"><button class="sec" data-fix="more">' + ic("plus") + "Попросить больше места</button></div>" : "") +
    // Папки списком — только в просмотре; у самого пользователя их показывает полоса по папкам
    f.folders
      .filter((x) => PREVIEW && (x.total || (x.role && x.role !== "archive")))
      .map((x) => {
        const cl = x.role === "trash" ? f.trash : x.role === "junk" ? f.junk : null;
        return (
          '<div class="li" data-fid="' +
          e(x.id || "") +
          '"><span class="tic"' +
          (cl ? ' style="--c:var(--mute)"' : "") +
          ">" +
          ic(FICON[frole(x)] || "list") +
          '</span><div class="t"><div class="a">' +
          e(fnm(x)) +
          '</div><div class="muted">' +
          cnt(x.total) +
          (x.unread ? " · новых " + x.unread : "") +
          (cl && cl.size ? " · " + fmtB(cl.size) : "") +
          "</div></div>" +
          (cl && cl.n ? '<button class="sec" data-clean="' + x.role + '" data-n="' + cl.n + '">' + ic("trash") + "Очистить</button>" : "") +
          "</div>"
        );
      })
      .join("") +
    "</div>"
  );
}
async function vMy() {
  let d;
  // Выбранный привязанный ящик: сводка, письма и место — его; «Профиль» и проверка входа — общие для человека
  await accReady();
  const acc = PREVIEW ? "" : MYACC,
    ax = acc ? { acc } : undefined;
  SHBOX = acc;
  if (PREVIEW) {
    const b = (await call("box", { addr: PREVIEW.a })).box;
    const v = b.vac ? await mbcall(PREVIEW.a, "vac_get").catch(() => null) : null;
    d = Object.assign({}, b, { vac: { on: !!b.vac, text: v && v.text ? v.text : "" } });
  } else {
    // Запомненный ящик отвязали — открываем ящик входа
    try {
      d = (await call("my", ax)).box;
    } catch (x) {
      if (acc && /доступа/.test(x.message)) {
        accSet("");
        return vMy();
      }
      throw x;
    }
    // Счётчик у «Почты» — выбранного ящика: «Почта» открывает именно его
    if (d.unread !== null && d.unread !== undefined) setUnread(d.unread);
  }
  const first = ((PREVIEW ? PREVIEW.name : ME.name) || "").split(" ")[0];
  const p = d.q > 0 ? d.used / d.q : 0;
  const rcol = d.q > 0 ? (p >= 0.9 ? "#fda4af" : p >= 0.7 ? "#fde68a" : "#86efac") : "#fff";
  const bd = !PREVIEW && festBday(ME.prof),
    sky = skyNow(),
    fl = PREVIEW ? "" : festLine(bd);
  // Две колонки на широком экране: слева ящик и действия, справа новости, письма и проверка (на телефоне — подряд)
  // Широкий экран: приветствие во всю ширину, под ним письма (крупно) и узкая колонка с остальным
  const TWO = wide() && window.innerWidth >= 1200;
  let h =
    (PREVIEW ? "" : '<div id="myaccs"></div><div id="mylc"></div>') +
    (TWO ? "" : '<div class="myl">') +
    mtBar() +
    '<div class="mcard' +
    (acc ? " lnk" : "") +
    (!PREVIEW && sget(LS, "jsm_multi") === "1" ? " multi" : "") +
    '" id="mcard"><div class="mci"><div class="mcf' +
    (sky ? " wsky s-" + sky : "") +
    (festNY() ? " wgrl" : "") +
    '">' +
    skyHtml(sky, bd) +
    // Без кольца: приветствие и три цифры — непрочитанные, письма за сегодня, место (с полоской, если есть лимит)
    '<div class="mct">' +
    (festNY() ? xtree() : "") +
    '<div class="mcdt">' +
    e(todayStr()) +
    (acc ? "" : '<span class="mcflip" title="Ваш адрес QR-кодом">' + ic("qr") + "визитка</span>") +
    '</div><div class="h">' +
    e(bd ? "С днём рождения" + (first ? ", " + first : "") + "!" : hello(first)) +
    "</div>" +
    (fl ? '<div class="mcfl"' + (bd ? "" : ' id="nycd" data-f="' + festNY() + '"') + ">" + e(fl) + "</div>" : "") +
    '<div class="a">' +
    e(d.a) +
    "</div></div>" +
    // Первая цифра — новые письма от людей (рассылки не считаются): общее число новых уже у ленты ящиков и «Свежих писем»
    '<div class="mcst"><button class="mcs1 mcs0" id="mcun"><b id="mcpp">–</b><small id="mcppl">' +
    (wide() ? "новых от людей" : "новых · люди") +
    '</small></button><button class="mcs1" id="mctdb" title="Показать сегодняшние письма"><b id="mctd">–</b><small>' +
    (wide() ? "писем сегодня" : "за сегодня") +
    "</small></button>" +
    '<button class="mcs1" id="mcsp" title="Место по папкам: что сколько занимает"><b>' +
    fmtB(d.used) +
    "</b><small>" +
    (d.q > 0 ? "из " + fmtB(d.q) + '</small><i class="mcbar"><i style="width:' + Math.max(3, Math.round(p * 100)) + "%;background:" + rcol + '"></i></i>' : "занято</small>") +
    "</button>" +
    '<button class="mcgo" id="mcgo">' +
    ic("mail") +
    "Открыть почту" +
    ic("chev") +
    "</button></div></div>" +
    '<div class="mcb"><div class="mcqr" id="mcqr"><div class="sk" style="width:116px;height:116px;margin:0 auto"></div></div><div class="mcba">' +
    e(d.a) +
    "</div>" +
    '<div class="mcbb"><button class="sec" id="mcs">' +
    ic("share") +
    'Поделиться</button><button class="sec" id="mcc">' +
    ic("copy") +
    "Скопировать</button></div></div></div></div>" +
    (TWO ? '<div class="myl">' : "");
  if (p >= 0.9)
    h +=
      '<div class="card st-bad"><div class="status"><span class="ic">!</span><div><b>Ящик почти полон — ' +
      Math.round(p * 100) +
      '%</b><div class="muted">Скоро новые письма перестанут приходить.</div></div></div><div class="btns"><button data-fix="space">' +
      ic("trash") +
      "Освободить место</button>" +
      (d.q > 0 && !acc ? '<button class="sec" data-fix="more">' + ic("plus") + "Попросить больше места</button>" : "") +
      "</div></div>";
  if (d.unread !== null && d.unread !== undefined && !d.last)
    // Одна карточка: последнее письмо; сколько новых — на вкладке «Почта» и у ленты ящиков (раньше — две плитки, одна почти пустая)
    h +=
      '<div class="tiles tun1">' +
      (d.last
        ? '<div class="card tile tlast" id="tlast"><div class="tunb" id="tun">' +
          (d.unread > 0 ? ic("mail") + " Последнее письмо" : ic("check") + " всё прочитано") +
          '</div><div class="tlh"><span id="tlav">' +
          avatar(d.lfrom || "?", "") +
          '</span><div class="t"><b>' +
          e(d.lfrom || "Последнее письмо") +
          "</b><small>" +
          ago(d.last) +
          '</small></div></div><div class="tls" id="tlsj">&nbsp;</div><span class="tlo">Открыть' +
          ic("chev") +
          "</span></div></div>"
        : '<div class="card tile emp" style="text-align:center;cursor:default"><div class="n">' +
          ic("gift") +
          '</div><div class="l">писем пока нет</div>' +
          (acc ? "" : '<button class="sec wel" id="mwel">Прислать приветствие</button>') +
          "</div></div>");
  if (d.ask && d.ask.n)
    h +=
      '<div class="card st-ok" id="myans" style="cursor:pointer"><div class="status"><span class="ic">' +
      ic("bell") +
      '</span><div><b>Ответ администратора</b><div class="muted">' +
      e(String(d.ask.t || "").slice(0, 140)) +
      "</div></div></div></div>";
  let hr = "",
    nwH = "";
  // «Ждут ответа», события недели и последние вложения; пустых карточек нет
  const USE = '<div id="myuse" class="muse"><div id="mywaitb"></div>' + (TWO ? "" : '<div id="mysoon"></div><div id="myatts"></div>') + "</div>",
    SOON = TWO ? '<div id="mysoon"></div>' : "";
  // Новость — одной строкой: заголовок и «→»; крестик прячет её до следующей новости
  const nwN = nwHome(d.news, d.newsun);
  if (nwN && d.news.pin) h = '<div id="mypin">' + nwN + "</div>" + h;
  else nwH = nwN;
  hr += (TWO ? "" : nwH) + '<div id="myfeed"><div class="card">' + SK.mrows(3) + "</div></div>" + (TWO || !acc ? USE : "");
  // Одна колонка (телефон, узкое окно): свежие письма — сразу под приветствием, а не под кнопками и подсказками
  if (!TWO) {
    const fh = '<div id="myfeed"><div class="card">' + SK.mrows(3) + "</div></div>";
    hr = hr.replace(fh, "");
    h += fh;
  }
  // Четыре круглых действия одного оттенка (цветная — только «Написать»); профиль и настройка — в своих вкладках
  const AG0 = [
    ["mw", "pen", "Написать", ""],
    ["ml", "mail", "Почта", "#3b82f6"],
    ["ma", "phone", "Устройство", "#0ea5e9"],
    ["mbo", "userp", "Контакты", "#8b5cf6"],
    ["mru", "list", "Правила", "#10b981"],
    ["mh", "help", "Помощь", "#f43f5e", d.ask && d.ask.n ? "!" : 0],
  ];
  // На компьютере «Написать» и «Почта» уже в шапке, «Профиль» — в меню, визитка — на карточке: здесь контакты и правила
  // Привязанный ящик: устройство, профиль, визитка и помощь — у основного; здесь письма и возврат к основному
  const AG = acc
    ? [AG0[1], AG0[0], ["mbk", "userp", "Основной ящик", "#8b5cf6"]]
    : wide() && $("#hcw")
      ? [AG0[2], AG0[3], AG0[4], AG0[5]]
      : // Телефон: «Почта» и «Подключение» — в нижнем меню, здесь то, чего там нет
        [AG0[0], AG0[3], AG0[4], AG0[5]];
  if (!(acc && wide() && $("#hcw")))
    h +=
      '<div class="ract">' +
      AG.map(
        (x) =>
          '<button id="' +
          x[0] +
          '"' +
          (x[3] ? ' style="--c:var(--acc)"' : ' class="pri"') +
          "><b>" +
          ic(x[1]) +
          (x[4] ? "<i>" + (x[4] > 99 ? "99+" : x[4]) + "</i>" : "") +
          "</b><span>" +
          x[2] +
          "</span></button>",
      ).join("") +
      "</div>";
  h +=
    SOON +
    (TWO ? nwH : "") +
    (PREVIEW ? "" : '<div id="myoth"></div>') +
    (!TWO && acc ? USE : "") +
    '<div id="mycheck">' +
    SK.card(2) +
    "</div>" +
    (TWO ? '<div id="myrest">' + SK.card(3) + "</div>" : "") +
    "</div>";
  h += '<div class="myr">' + hr + (TWO ? "" : '<div id="myrest">' + SK.card(3) + "</div>") + "</div>";

  $("#main").innerHTML = h;
  const M = $("#main");
  // Тихое обновление: карточка «Это вы?» остаётся той же
  if (vMy.lc) {
    $("#mylc").replaceWith(vMy.lc);
    vMy.lc = null;
  }
  const mc = $("#mcard");
  let qrOk = false;
  const flip = async () => {
    mc.classList.toggle("fl");
    hap("i", "light");
    if (!mc.classList.contains("fl") || qrOk) return;
    qrOk = true;
    if (PREVIEW) {
      $("#mcqr").innerHTML = '<div class="muted" style="padding:30px 10px">В просмотре визитка не показывается</div>';
      return;
    }
    try {
      const r = await call("myqr", { kind: "vcard" });
      const sv = String(r.svg || ""),
        i = sv.indexOf("<svg");
      $("#mcqr").innerHTML = i >= 0 ? sv.slice(i) : "";
    } catch (y) {
      qrOk = false;
      $("#mcqr").innerHTML = '<div class="muted">' + e(y.message) + "</div>";
    }
  };
  mc.onclick = (ev) => {
    if (!acc && !ev.target.closest("button")) flip();
  };
  $("#mcs").onclick = () => share(((PREVIEW ? PREVIEW.name : ME.name) ? (PREVIEW ? PREVIEW.name : ME.name) + ", " : "") + "мой адрес: " + d.a);
  $("#mcc").onclick = () => copyText(d.a, "Адрес скопирован");
  const pMore = (PREVIEW ? call("box_more", { addr: PREVIEW.a }) : call("my_more", ax)).catch(() => null);
  const pFold = (PREVIEW ? mbcall(PREVIEW.a, "folders") : call("myfolders", ax)).catch(() => null);
  // Лента ящиков и цвет карточки по домену
  if (!PREVIEW)
    myBoxes()
      .then((r) => {
        if (M !== $("#main") || !$("#myaccs")) return;
        // Новое устройство: открываем основной ящик
        if (accLoad.pending) {
          accLoad.pending = false;
          if (r.main && r.main !== acc && r.list.some((x) => x.a === r.main)) {
            MYACC = r.main;
            hdrAcc();
            return vMy().catch(() => null);
          }
        }
        const bk = $("#mbk");
        if (bk && acc) {
          const to = acc === r.main ? "" : r.main,
            nm = bk.querySelector("span");
          if (nm) nm.textContent = acc === r.main ? "Ящик входа" : "Основной ящик";
          bk.onclick = () => accPick(to);
          if (acc !== r.main && !$("#mmain")) bk.insertAdjacentHTML("afterend", '<button id="mmain" style="--c:#f59e0b"><b>' + ic("star") + "</b><span>Сделать основным</span></button>");
          if ($("#mmain")) $("#mmain").onclick = () => accMain(acc);
        }
        // Адрес уже на ленте ящиков — на карточке его не повторяем
        sset(LS, "jsm_multi", r.list.length > 1 ? "1" : "");
        $("#mcard").classList.toggle("multi", r.list.length > 1);
        othBoxes($("#myoth"), r.list);
        const f0 = $("#mcard .mcf");
        if (f0) f0.style.cssText = r.list.length > 1 ? toneCss(accTone(r.list, acc)) : "";
        accStrip($("#myaccs"), r.list);
      })
      .catch(() => null);
  const [x, f] = await Promise.all([pMore, pFold]);
  if (!$("#myfeed") || M !== $("#main")) return;
  preMails(f);
  $("#mycheck").innerHTML = acc ? "" : myCheck(d, x, f, PREVIEW ? null : ME.prof);
  const ckc = $("#mycheck .mck");
  if (ckc)
    ckc.querySelector(".mckh").onclick = () => {
      ckc.classList.toggle("open");
      hap("s");
    };
  if (!PREVIEW && !acc) {
    lcCards($("#mylc"));
    linkSug($("#mycheck"));
  }
  // Новые от людей; старый сервер без этого числа — все новые
  if ($("#mcpp")) {
    if (x && x.ppl !== null && x.ppl !== undefined) {
      if (x.ppl) $("#mcpp").textContent = x.ppl;
      else $("#mcpp").innerHTML = ic("check");
      $("#mcppl").textContent = x.ppl ? plural(x.ppl, "новое", "новых", "новых") + (wide() ? " от людей" : " · люди") : d.unread > 0 ? "люди: прочитано" : "всё прочитано";
      $("#mcun").title = x.ppl ? "Непрочитанные письма от людей" : "Письма от людей прочитаны";
    } else {
      $("#mcpp").textContent = d.unread || 0;
      $("#mcppl").textContent = plural(d.unread || 0, "новое", "новых", "новых");
    }
  }
  // «Писем сегодня» — из счёта по дням (последний день — сегодня)
  if ($("#mctd")) {
    const dd = x && x.days && x.days.length ? x.days[x.days.length - 1] : null;
    $("#mctd").textContent = dd ? dd.in : "–";
  }
  // Последнее письмо: тема и аватар — из свежих; нажатие открывает само письмо
  const r0 = x && x.recent && x.recent[0];
  if (r0 && $("#tlast")) {
    $("#tlsj").textContent = r0.subj || "(без темы)";
    $("#tlav").innerHTML = avatar(r0.from || r0.fe || "?", r0.fe || "");
    $("#tlast .tlh b").textContent = r0.from || r0.fe || "без отправителя";
    $("#tlast .tlh small").textContent = ago(isoTs(r0.ts));
    $("#tlast").dataset.mid = r0.id;
  }
  // Свежие письма сразу под карточкой; «Ждут ответа» — под ними. Обновляются сами раз в 30 секунд
  const feed = (xx, old) => {
    const fd = $("#myfeed");
    if (!fd) return;
    // Письма людей — первыми (широкий экран — до 8, прочитанные тоже), рассылки — одной строкой (раскрывается)
    const all = xx && xx.recent ? xx.recent.slice(0, wide() ? 25 : 12) : [];
    const ppl = all.filter((y) => !y.bulk).slice(0, wide() ? 8 : 4),
      blk = all.filter((y) => y.bulk).slice(0, 10),
      grp = blk.length >= 2;
    const rn = all.filter((y) => ppl.includes(y) || blk.includes(y));
    const sig = JSON.stringify(rn.map((y) => [y.id, y.seen])) + JSON.stringify([((xx && xx.wait) || []).map((y) => y.id), (xx && xx.cal) || 0, ((xx && xx.atts) || []).map((y) => y.id + y.n)]);
    if (old && fd.dataset.sig === sig) return;
    const was = new Set([...fd.querySelectorAll("[data-mid]")].map((r) => r.dataset.mid));
    fd.dataset.sig = sig;
    const nn = rn.filter((y) => !y.seen).length;
    const un = !acc && UNREAD > 0 ? UNREAD : d.unread || nn;
    const bn = blk.filter((y) => !y.seen).length,
      open0 = !!fd.querySelector(".fbg.open") || !ppl.length;
    const who = [...new Set(blk.map((y) => y.from || y.fe))].slice(0, 3).join(", ") + (new Set(blk.map((y) => y.from || y.fe)).size > 3 ? "…" : "");
    fd.innerHTML = rn.length
      ? '<div class="card feed"><h2><span>Свежие письма</span>' +
        (un && !PREVIEW ? '<button class="lnk mlrd" id="mlrd" title="Отметить прочитанными все письма во «Входящих»">' + ic("check") + "Прочитать все</button>" : "") +
        '<a href="#" id="ml2">Все →</a></h2>' +
        (grp
          ? mailRows(ppl, false, null) +
            '<div class="fbg' +
            (open0 ? " open" : "") +
            '"><button class="fbh" aria-expanded="' +
            open0 +
            '"><span class="fbi">' +
            ic("tag") +
            '</span><span class="t"><b>Рассылки' +
            (bn ? ": " + bn + " " + plural(bn, "новая", "новые", "новых") : ": " + blk.length) +
            "</b><small>" +
            e(who) +
            "</small></span>" +
            ic("chev", "chev") +
            '</button><div class="fbl">' +
            mailRows(blk, false, null) +
            "</div></div>"
          : mailRows(rn, false, null)) +
        "</div>"
      : "";
    const fb = fd.querySelector(".fbh");
    if (fb)
      fb.onclick = () => {
        const g = fb.parentNode,
          o = g.classList.toggle("open");
        fb.setAttribute("aria-expanded", String(o));
        hap("s");
      };
    const rd = fd.querySelector("#mlrd");
    if (rd)
      rd.onclick = async (ev) => {
        ev.preventDefault();
        const ib = f && f.folders && (f.folders.find((y) => y.role === "inbox") || {}).id;
        if (!ib) return mailsPage();
        rd.disabled = true;
        try {
          const r = await call("myfolder", { op: "read", id: ib });
          hap("s");
          toast(r.message || "Всё прочитано");
          setUnread(0);
          MYB.p = null;
          vMy().catch(() => null);
        } catch (y) {
          fail(y);
          rd.disabled = false;
        }
      };
    // Уже показанные письма не «въезжают» заново — анимация только у новых
    const still = M.classList.contains("still");
    fd.querySelectorAll("[data-mid]").forEach((r) => {
      if (still || (old && was.has(r.dataset.mid))) r.style.animation = "none";
      else if (old) r.classList.add("fresh");
    });
    $("#mywaitb").innerHTML = waitHtml(xx && xx.wait);
    // На широком экране вложения видны в самих письмах — отдельной карточки нет
    const at = $("#myatts");
    $("#mysoon").innerHTML = soonHtml(xx && xx.cal);
    if (at) at.innerHTML = attsHtml(xx && xx.atts);
    if (still || old)
      $("#mywaitb")
        .querySelectorAll(".ml")
        .forEach((r) => (r.style.animation = "none"));
    if (at)
      at.querySelectorAll("[data-am]").forEach(
        (b) =>
          (b.onclick = () => {
            hap("s");
            mailPage(b.dataset.am);
          }),
      );
    for (const b of [fd, $("#mywaitb")]) {
      bindMails(b, () => null, acc ? "" : "inbox", { reload: () => vMy() });
      rowActs(b, f, () => vMy());
    }
    if ($("#ml2"))
      $("#ml2").onclick = (ev) => {
        ev.preventDefault();
        mailsPage();
      };
  };
  feed(x, false);
  myLive((xx) => feed(xx, true));
  // «Место» карточкой — только когда оно кончается; иначе — по нажатию на «занято»
  const rest = PREVIEW || p >= 0.7 ? spaceHtml(d, f) : "";
  $("#myrest").innerHTML = rest;
  const sp1 = $("#myspace.spc1");
  if (sp1) {
    const h2 = sp1.querySelector("h2"),
      tg = () => {
        const o = sp1.classList.toggle("open");
        h2.setAttribute("aria-expanded", String(o));
        hap("s");
      };
    h2.onclick = tg;
    h2.onkeydown = (ev) => {
      if (ev.key === "Enter" || ev.key === " ") {
        ev.preventDefault();
        tg();
      }
    };
  }
  spaceBind(M, d, f, ax);
  // Кнопки
  const fix = {
    more: () => (PREVIEW ? call("myquotareq").catch(fail) : quotaReq(d)),
    space: () => ($("#myspace") ? jump($("#myspace")) : spaceSheet(d, f, ax)),
    prof: () => go("prof"),
    dev: () => addDevice(vMy),
    push: async () => {
      toast(await pushSub(true, "mypush"));
      vMy();
    },
    watch: async () => {
      await call("mywatch");
      toast("Новые письма будут приходить в MAX");
      vMy();
    },
    vac: async () => {
      await call("myvac", { on: false });
      toast("Автоответ выключен");
      vMy();
    },
  };
  M.querySelectorAll("[data-fix]").forEach((b) => (b.onclick = () => Promise.resolve().then(fix[b.dataset.fix]).catch(fail)));
  M.querySelectorAll("[data-fid]").forEach((r) => (r.onclick = () => mailsPage(r.dataset.fid)));
  M.querySelectorAll("[data-clean]").forEach(
    (b) =>
      (b.onclick = async (ev) => {
        ev.stopPropagation();
        const nm = FNAME[b.dataset.clean],
          n = Number(b.dataset.n);
        if (
          !(await dangerAsk({
            title: "Очистить «" + nm + "»?",
            text: n + " " + plural(n, "письмо удалится", "письма удалятся", "писем удалятся") + " навсегда. Вернуть их не получится.",
            hold: n > 50,
          }))
        )
          return;
        b.disabled = true;
        try {
          const r = await call("myclean", Object.assign({ role: b.dataset.clean }, ax));
          doneFx("«" + nm + "» — пусто", "Удалено писем: " + r.n);
          vMy();
        } catch (y) {
          fail(y);
          b.disabled = false;
        }
      }),
  );
  for (const id of ["#ml", "#tun"])
    if ($(id))
      $(id).onclick = (ev) => {
        if (ev && ev.preventDefault) ev.preventDefault();
        if (ev && ev.stopPropagation) ev.stopPropagation();
        mailsPage();
      };
  if ($("#mw")) $("#mw").onclick = () => compose();
  if ($("#mwel"))
    $("#mwel").onclick = async (ev) => {
      const b = ev.currentTarget;
      b.disabled = true;
      try {
        await call("mywelcome");
        hap("n", "success");
        toast("Письмо пришло — загляните во «Входящие»");
        vMy();
      } catch (y) {
        fail(y);
        b.disabled = false;
      }
    };
  for (const id of ["#ma", "#ma2"])
    if ($(id))
      $(id).onclick = () => {
        if (PREVIEW) return call("myapp").catch(fail);
        addDevice(vMy);
      };
  if ($("#tlast"))
    $("#tlast").onclick = () => {
      const id = $("#tlast").dataset.mid,
        r = id && document.querySelector('#myfeed [data-mid="' + CSS.escape(id) + '"]');
      if (r) r.click();
      else mailsPage();
    };
  if ($("#mbk")) $("#mbk").onclick = () => accPick(acc === MYMAIN ? "" : MYMAIN);
  if ($("#mh")) $("#mh").onclick = () => (PREVIEW ? call("myask").catch(fail) : askAdmin());
  if ($("#mpr")) $("#mpr").onclick = () => go("prof");
  if ($("#mbo")) $("#mbo").onclick = () => bookSheet();
  if ($("#mru")) $("#mru").onclick = () => rulesSheet();
  if ($("#mqr"))
    $("#mqr").onclick = () => {
      const c = $("#mcard");
      if (c) {
        c.click();
        c.scrollIntoView({ block: "nearest", behavior: "smooth" });
      }
    };
  if ($("#myans")) $("#myans").onclick = () => askAdmin();
  if ($("#mynews")) {
    $("#mynews").onclick = (ev) => {
      ev.preventDefault();
      if (ev.target.closest("#nwx")) {
        sset(LS, "jm_news_hide", String(d.news.id));
        const c = $("#mynews");
        c.classList.add("out");
        setTimeout(() => c.remove(), 220);
        return;
      }
      newsPage(d.news.id);
    };
    $("#mynews").onkeydown = (ev) => {
      if (ev.key === "Enter" && ev.target === ev.currentTarget) newsPage(d.news.id);
    };
  }
  if ($("#mcgo"))
    $("#mcgo").onclick = (ev) => {
      ev.stopPropagation();
      mailsPage();
    };
  if ($("#mcun"))
    $("#mcun").onclick = (ev) => {
      ev.stopPropagation();
      mailsPage("", undefined, { u: true });
    };
  if ($("#mctdb"))
    $("#mctdb").onclick = (ev) => {
      ev.stopPropagation();
      mailsPage("", undefined, { td: true });
    };
  if ($("#mcsp"))
    $("#mcsp").onclick = (ev) => {
      ev.stopPropagation();
      spaceSheet(d, f, ax);
    };
  countUp(M);
}
