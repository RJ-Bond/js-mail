// ---------- Мой ящик
// Пересылку и автоответ настраивают и из «Профиля»: после сохранения перерисовываем открытый экран, а не всегда главную
const mbRedraw = () => (TAB === "prof" ? vProf() : vMy());
function myFwd(d) {
  const s2 = sheet(
    "<h3>" +
      ic("fwd") +
      ' Пересылка</h3><input id="ft" placeholder="адрес@пример.ру, через запятую" value="' +
      e(d.fw) +
      '"><div class="muted" style="margin-top:6px">Копия письма остаётся в ящике.</div><div class="btns"><button id="fs">Сохранить</button></div>',
  );
  s2.querySelector("#fs").onclick = async () => {
    const t = s2.querySelector("#ft").value.trim();
    if (!t) return toast("Укажите адрес", true);
    try {
      await call("myfwd", { to: t });
      toast("Пересылка включена");
      s2.close();
      mbRedraw();
    } catch (x) {
      fail(x);
    }
  };
}
function myVac(d) {
  const s2 = sheet(
    "<h3>" +
      ic("sun") +
      ' Автоответ</h3><textarea id="vt" placeholder="Я в отпуске до 10 января…">' +
      e(d.vac.text) +
      '</textarea><div class="btns"><button id="vs">' +
      (d.vac.on ? "Сохранить" : "Включить") +
      "</button></div>",
  );
  s2.querySelector("#vs").onclick = async () => {
    const t = s2.querySelector("#vt").value.trim();
    if (!t) return toast("Напишите текст автоответа", true);
    try {
      await call("myvac", { on: true, text: t });
      toast("Автоответ включён");
      s2.close();
      mbRedraw();
    } catch (x) {
      fail(x);
    }
  };
}
// Письма, папки, устройства — общие помощники экрана «Мой ящик»
const FNAME = { snoozed: "Отложено", flagged: "Отмеченные", inbox: "Входящие", sent: "Отправленные", drafts: "Черновики", trash: "Корзина", junk: "Спам", archive: "Архив" };
// Папки без роли, но с привычным английским именем (их создают Thunderbird, Outlook, iPhone) — по-русски
const FALIAS = {
  отложено: "snoozed",
  archive: "archive",
  archives: "archive",
  "sent items": "sent",
  "sent messages": "sent",
  "deleted items": "trash",
  "deleted messages": "trash",
  "junk e-mail": "junk",
  "junk email": "junk",
};
const frole = (x) =>
  x.role ||
  FALIAS[
    String(x.name || "")
      .trim()
      .toLowerCase()
  ] ||
  "";
const fnm = (x) => FNAME[frole(x)] || x.name;
const FICON = { snoozed: "clock", flagged: "star", inbox: "in", sent: "send", drafts: "pen", trash: "trash", junk: "spam", archive: "pkg" };
const fmtDT = (iso) => {
  const t = isoTs(iso);
  if (!t) return "";
  const d = new Date(t * 1000),
    n = new Date();
  const t0 = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime() / 1000;
  return (
    (t >= t0
      ? "сегодня"
      : t >= t0 - 86400
        ? "вчера"
        : String(d.getDate()).padStart(2, "0") + "." + String(d.getMonth() + 1).padStart(2, "0") + (d.getFullYear() !== n.getFullYear() ? "." + d.getFullYear() : "")) +
    " " +
    hhmm(d)
  );
};
// HTML письма → обычный текст: разбор в «неживом» документе, ничего не загружается и не выполняется
// Файл по ссылке сервера: в MAX — внешним браузером, на сайте — скачиваем, не уходя со страницы
async function saveFile(url, name) {
  if (INMAX()) return openLink(url);
  const r = await fetch(url, { credentials: "same-origin" });
  if (!r.ok) throw new Error(r.status === 410 ? "Ссылка устарела — нажмите ещё раз" : "Файл не скачался");
  const b = await r.blob(),
    u = URL.createObjectURL(b),
    a = document.createElement("a");
  a.href = u;
  a.download = name || "файл";
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(u), 60000);
}
// Вложение смотрим прямо в приложении: картинки — везде, PDF — на компьютере (в телефоне его откроет система)
const canView = (a) => !!a && a.size <= 26214400 && (/^image\/(png|jpeg|gif|webp)$/i.test(a.type || "") || (/^application\/pdf$/i.test(a.type || "") && wide() && !INMAX()));
function attView(url, a) {
  const img = /^image\//i.test(a.type || "");
  const pg = page(
    '<div class="attv' +
      (img ? "" : " pdf") +
      '">' +
      (img ? '<img alt="" src="' + e(url) + '">' : '<iframe title="' + e(a.name) + '" src="' + e(url) + '"></iframe>') +
      '</div><div class="btns"><button class="sec" id="avd">' +
      ic("down") +
      "Скачать · " +
      fmtB(a.size) +
      "</button></div>",
    a.name || "Вложение",
    false,
    // Компьютер: почта открыта на весь экран — вложение окном поверх неё, письмо остаётся на месте
    !!document.querySelector(".page.full"),
  );
  pg.classList.add("attp");
  pg.querySelector("#avd").onclick = () => saveFile(url, a.name).catch(fail);
}
// Письмо как его сверстали: HTML в изолированной рамке (без скриптов, форм и встроенных окон).
// Картинки из интернета скрываются (imgs = false), пока их не разрешат: так отправитель не узнает о прочтении.
function mailClean(html, imgs, cids, dark) {
  const doc = new DOMParser().parseFromString(String(html || ""), "text/html");
  doc.querySelectorAll("script,iframe,frame,frameset,object,embed,applet,form,base,meta,link,noscript,template,svg script").forEach((x) => x.remove());
  let hid = 0;
  const strip = (v) =>
    v.replace(/url\(\s*(['"]?)\s*(https?:)?\/\/[^)]*\)/gi, () => {
      hid++;
      return "none";
    });
  doc.querySelectorAll("*").forEach((el) => {
    for (const at of [...el.attributes]) {
      const n = at.name.toLowerCase(),
        v = at.value;
      if (n.startsWith("on") || n === "formaction" || n === "srcdoc") {
        el.removeAttribute(at.name);
        continue;
      }
      if ((n === "href" || n === "src" || n === "action" || n === "background" || n === "poster" || n === "xlink:href") && /^\s*(javascript|vbscript|data:text)/i.test(v)) {
        el.removeAttribute(at.name);
        continue;
      }
      if (!imgs && n === "style" && /url\(/i.test(v)) el.setAttribute("style", strip(v));
      if (!imgs && n === "background" && /^\s*(https?:)?\/\//i.test(v)) {
        el.removeAttribute(at.name);
        hid++;
      }
    }
    if (el.tagName === "IMG" || el.tagName === "SOURCE") {
      const src = el.getAttribute("src") || "";
      el.removeAttribute("srcset");
      // Картинка внутри письма: сервер отдал её временной ссылкой (cids), иначе убираем
      if (/^cid:/i.test(src)) {
        let k = src.slice(4).trim().replace(/^<|>$/g, "");
        try {
          k = decodeURIComponent(k);
        } catch (x) {
          /* как есть */
        }
        const u = cids && (cids[k] || cids[k.toLowerCase()]);
        if (u && /^https:\/\//.test(u)) el.setAttribute("src", u);
        else el.remove();
        return;
      }
      if (!imgs && /^\s*(https?:)?\/\//i.test(src) && !ownUrl(src)) {
        el.removeAttribute("src");
        el.setAttribute("data-hid", "1");
        hid++;
      }
    }
    if (el.tagName === "A") {
      el.setAttribute("target", "_blank");
      el.setAttribute("rel", "noopener noreferrer");
    }
  });
  // Тёмную тему письма включаем сами (ниже): своя тёмная версия письма вместе с ней дала бы светлое на светлом
  doc.querySelectorAll("style").forEach((st) => {
    st.textContent = st.textContent.replace(/prefers-color-scheme\s*:\s*dark/gi, "max-width:0px").replace(/color-scheme\s*:[^;}]*/gi, "color-scheme:light");
  });
  if (!imgs)
    doc.querySelectorAll("style").forEach((st) => {
      st.textContent = strip(st.textContent);
    });
  const css =
    "<style>html,body{margin:0;padding:0;background:#fff;color:#111;font:15px/1.5 -apple-system,Segoe UI,Roboto,Arial,sans-serif;word-wrap:break-word;overflow-wrap:anywhere}" +
    "body{padding:4px 2px}img{max-width:100%!important;height:auto!important}table{max-width:100%!important}img[data-hid]{display:inline-block;min-width:24px;min-height:12px;background:#eef0f6;border-radius:4px}" +
    "pre{white-space:pre-wrap}a{color:#4f46e5}</style>" +
    // Тёмная тема: письмо «негативом», картинки — как есть
    (dark
      ? '<style>html{background:#ececf1!important;filter:invert(1) hue-rotate(180deg)}img,video,picture,svg,[background],[style*="background-image"]{filter:invert(1) hue-rotate(180deg)}</style>'
      : "");
  return {
    html: '<!DOCTYPE html><html><head><meta charset="utf-8">' + css + (doc.head ? doc.head.innerHTML : "") + "</head><body>" + (doc.body ? doc.body.innerHTML : "") + "</body></html>",
    hid: hid,
  };
}
// Картинки из интернета: по умолчанию сразу; «Скрывать до нажатия» в «Профиле» (PREF.mimg = "0") —
// тогда сразу только от доверенных отправителей (PREF.imok) и со своего сервера
const imgOk = (fe) => PREF.mimg !== "0" || (!!fe && (PREF.imok || []).includes(String(fe).toLowerCase()));
const ownUrl = (u) => {
  try {
    const h = new URL(u, location.href).hostname;
    return (!!(ME && ME.host) && h === ME.host) || h === location.hostname;
  } catch (x) {
    return false;
  }
};
// Письмо шире экрана (рассылки часто свёрстаны жёстко под 600 пикселей): сначала сужаем то, что не помещается, — текст остаётся
// обычного размера; не помогло — уменьшаем письмо целиком, как другие почтовые программы. Прокручивать вбок не нужно
function mailNarrow(d) {
  const root = d.documentElement,
    W = root.clientWidth;
  if (!W || !d.body) return;
  if (d.fitW !== W) {
    d.fitW = W;
    d.body.style.zoom = "";
  }
  const over = () => root.scrollWidth > W + 1;
  if (!over()) return;
  if (!d.body.style.zoom) {
    const wide = [...d.body.querySelectorAll("*")].map((x) => [x, x.getBoundingClientRect()]).filter((x) => x[1].width > W + 1 || (x[0].tagName === "IMG" && x[1].right > W + 1));
    for (const [x, r] of wide) {
      const img = x.tagName === "IMG",
        set = (k, v) => x.style.setProperty(k, v, "important");
      set("min-width", "0");
      set("box-sizing", "border-box");
      // Проценты внутри таблицы картинку не сужают — только точная ширина: экран без полей по бокам
      set("max-width", img ? Math.round(Math.max(W * 0.6, W - 2 * Math.max(0, r.left))) + "px" : "100%");
      if (!img && (x.style.width || x.getAttribute("width"))) set("width", x.tagName === "TD" || x.tagName === "TH" ? "auto" : "100%");
    }
  }
  if (over()) d.body.style.zoom = String(Math.max(0.3, Math.floor((((Number(d.body.style.zoom) || 1) * W) / root.scrollWidth) * 1000) / 1000));
}
function mailFrame(box, html, cids, fe, ltr) {
  let imgs = imgOk(fe);
  const draw = () => {
    box.dataset.imgs = imgs ? "1" : "";
    const c = mailClean(html, imgs, cids, isDark() && PREF.mlight !== "1" && box.dataset.light !== "1");
    box.innerHTML =
      (c.hid && !imgs
        ? '<div class="mimg">' +
          ic("img") +
          '<span>Картинки из интернета скрыты — так отправитель не узнает, что вы открыли письмо</span><span class="mimb"><button class="sec" data-im="1">Показать</button>' +
          (fe ? '<button class="sec" data-im="2" title="' + e(fe) + '">Всегда от отправителя</button>' : "") +
          "</span></div>"
        : "") + '<iframe class="mfr" sandbox="allow-same-origin allow-popups allow-popups-to-escape-sandbox" referrerpolicy="no-referrer" title="Письмо"></iframe>';
    box.querySelectorAll("[data-im]").forEach(
      (b) =>
        (b.onclick = () => {
          if (b.dataset.im === "2") {
            const a = String(fe).toLowerCase();
            PREF.imok = [a].concat((PREF.imok || []).filter((x) => x !== a)).slice(0, 300);
            savePrefs();
            toast("Картинки от " + a + " будут показываться сразу");
          }
          imgs = true;
          hap("s");
          draw();
        }),
    );
    const f = box.querySelector("iframe");
    // Высота рамки — по содержимому: письмо читается целиком, без второй полосы прокрутки внутри
    const fit = () => {
      try {
        const d = f.contentDocument;
        if (d && d.documentElement) {
          if (d.URL === "about:srcdoc") mailNarrow(d);
          f.style.height = Math.max(60, d.documentElement.scrollHeight, d.body ? d.body.getBoundingClientRect().height + 8 : 0) + "px";
        }
      } catch (x) {
        /* недоступно */
      }
    };
    // Настройка — как только готов текст письма, не дожидаясь картинок: «load» рамки ждёт их все,
    // и у рассылки с медленным сервером картинок письмо долго оставалось в маленькой рамке с прокруткой
    let doc0 = null;
    const setup = () => {
      let d = null;
      try {
        d = f.contentDocument;
      } catch (x) {
        return;
      }
      if (!d || d === doc0 || d.URL !== "about:srcdoc" || d.readyState === "loading" || !d.body) return;
      doc0 = d;
      fit();
      try {
        d.documentElement.style.overflowY = "hidden";
        // Картинка не загрузилась — её место тоже меняет высоту письма
        d.querySelectorAll("img").forEach((i) => {
          i.addEventListener("load", fit);
          i.addEventListener("error", fit);
        });
        [150, 600, 1500].forEach((t) => setTimeout(fit, t));
        if (window.ResizeObserver) new ResizeObserver(fit).observe(d.body);
        // Ссылки — как везде в приложении: в MAX внешним браузером, mailto — новым письмом
        const onLink = (ev) => {
          if (ev.type === "auxclick" && ev.button !== 1) return;
          const a = ev.target.closest && ev.target.closest("a[href]");
          if (!a) return;
          ev.preventDefault();
          const h = a.getAttribute("href") || "";
          if (/^mailto:/i.test(h)) {
            const to = decodeURIComponent(h.slice(7).split("?")[0] || "");
            if (to) compose({ to: to });
            return;
          }
          // Текст ссылки обманывает или сайт похож на известный — сначала покажем настоящий адрес
          if (/^https?:\/\//i.test(h)) safeLink(h, a.textContent, ltr);
        };
        d.addEventListener("click", onLink);
        d.addEventListener("auxclick", onLink);
      } catch (x) {
        /* рамка недоступна */
      }
    };
    f.addEventListener("load", () => {
      setup();
      fit();
    });
    f.srcdoc = c.html;
    // Опрос, пока документ письма не разобран (обычно 1–2 шага); после — только «load» (перезагрузка рамки при переносе)
    let n = 0;
    const tk = setInterval(() => {
      setup();
      if (doc0 || ++n > 60 || !f.isConnected) clearInterval(tk);
    }, 50);
  };
  box.redraw = draw;
  draw();
}
function html2text(h) {
  try {
    const doc = new DOMParser().parseFromString(
      String(h || "")
        .replace(/<(br|\/p|\/div|\/tr|\/h[1-6]|\/li|\/blockquote)\b[^>]*>/gi, "$&\n")
        .replace(/<\/t[dh]>/gi, "$& "),
      "text/html",
    );
    doc.querySelectorAll("script,style,head,title").forEach((x) => x.remove());
    return (doc.body ? doc.body.textContent : "")
      .replace(/[ \t ]+\n/g, "\n")
      .replace(/\n{3,}/g, "\n\n")
      .trim();
  } catch (x) {
    return "";
  }
}
const linkify = (t) => e(t).replace(/https?:\/\/[^\s<]+[^\s<.,;:!?)»"'\]]/g, (u) => '<a href="' + u + '" target="_blank" rel="noopener">' + u + "</a>");
// Одно письмо отдельным экраном; hk — что сделать со строкой списка: seen, unread, gone
const NOPV = "Это просмотр: письма пользователя не открываются — это его переписка";
const MACT = {
  junk: [
    ["notspam", "in", "Не спам", "sec"],
    ["del", "trash", "Удалить навсегда", "danger"],
  ],
  trash: [
    ["restore", "in", "Восстановить", "sec"],
    ["del", "trash", "Удалить навсегда", "danger"],
  ],
  snoozed: [
    ["restore", "in", "Вернуть сейчас", "sec"],
    ["del", "trash", "Удалить", "sec"],
  ],
  sent: [["del", "trash", "Удалить", "sec"]],
  drafts: [
    ["edit", "pen", "Продолжить", ""],
    ["del", "trash", "Удалить", "sec"],
  ],
  "": [
    ["unread", "mail", "Непрочитанным", "sec"],
    ["spam", "spam", "Это спам", "sec"],
    ["del", "trash", "Удалить", "sec"],
  ],
};
// «Имя <адрес>» → аватар, имя крупно, адрес мельче
function mWho(f, dsn, ok) {
  const mm = /^(.*?)\s*<([^>]+)>$/.exec(f || ""),
    nm = mm ? mm[1] : f || "",
    ad = mm ? mm[2] : "";
  return (
    '<div class="mwho">' +
    (dsn ? '<span class="av avd">!</span>' : avatar(nm || ad, ad || nm)) +
    '<div style="min-width:0"><b>' +
    e(nm || ad || "без отправителя") +
    "</b>" +
    (ad && nm ? '<div class="muted">' + e(ad) + "</div>" : "") +
    (ok ? '<button type="button" class="mver" id="mver">' + ic("shield") + "Адрес подлинный</button>" : "") +
    "</div></div>"
  );
}
// Подпись домена проверил наш сервер (верхний Authentication-Results — его), и ничего подозрительного нет
function mGenuine(m) {
  const a = m.auth || {},
    h = String((ME && ME.host) || "").toLowerCase();
  return !m.dsn && a.dmarc === "pass" && !!h && a.srv === h && !["junk", "sent", "drafts"].includes(m.role) && !fakeWarn(m).length;
}
// Пустая правая колонка почты (широкий экран)
const mEmpty = () => '<div class="m3e">' + empty("mail", "Выберите письмо", "Нажмите на письмо в списке — оно откроется здесь.") + "</div>";
// «Имя <адрес>, адрес2» → [{n, e}]
function mPeople(s) {
  const out = [],
    re = /(?:"?([^",<]*?)"?\s*<([^>]+)>|([^\s,<>"]+@[^\s,<>"]+))/g;
  let x;
  while ((x = re.exec(String(s || "")))) out.push({ n: (x[1] || "").trim(), e: (x[2] || x[3] || "").trim() });
  return out;
}
const fmtFull = (iso) => {
  const t = isoTs(iso);
  return t ? new Date(t * 1000).toLocaleString(LANG === "en" ? "en-GB" : "ru-RU", { weekday: "short", day: "numeric", month: "long", year: "numeric", hour: "2-digit", minute: "2-digit" }) : "";
};
// Упомянули вложение, а файлов нет: «во вложении», «прикрепляю», «attached»… Цитата и пересланное не считаются
const attMiss = (t) =>
  /(вложени[еийя]|прикрепл[яеиё]|прилага[юеё]|см\.?\s+файл|\battach(ed|ment)|\benclosed)/i.test(
    String(t || "")
      .split(/\n-{5,} Пересланное письмо|\n[^\n]* пишет:\n|\n-- \n/)[0]
      .split("\n")
      .filter((l) => !/^>/.test(l))
      .join("\n"),
  );
// Вложение: цвет по типу файла
const extOf = (n) => ((/\.([a-z0-9]{1,5})$/i.exec(n || "") || [])[1] || "").toLowerCase();
const extK = (n) => {
  const x = extOf(n);
  return x === "pdf" ? "pdf" : /^(docx?|odt|rtf|txt)$/.test(x) ? "doc" : /^(xlsx?|csv|ods)$/.test(x) ? "xls" : /^(pptx?|odp|key)$/.test(x) ? "ppt" : /^(zip|rar|7z|gz|tar)$/.test(x) ? "zip" : "";
};
// Правая колонка почты без письма: сводка (mailsPage кладёт свою в into.home)
// Телефон: шапка письма ушла вверх — тема и отправитель остаются строкой рядом с «Назад»
function mBarSubj(pg, m) {
  const cv = pg.querySelector(".mcov"),
    t = pg.querySelector(".pghd b");
  if (!cv || !t || !window.IntersectionObserver) return;
  const p = mPeople(m.from)[0],
    o = new IntersectionObserver(
      (l) => {
        const on = !l[0].isIntersecting && l[0].boundingClientRect.top < 0;
        if (on === t.classList.contains("mbs")) return;
        t.classList.toggle("mbs", on);
        t.innerHTML = on ? e(m.subj || "(без темы)") + "<small>" + e((p && (p.n || p.e)) || m.fe || "") + "</small>" : "Письмо";
      },
      { root: pg, rootMargin: "-56px 0px 0px 0px" },
    );
  o.observe(cv);
}
const paneHome = (into) => {
  if (into.home) into.home();
  else into.innerHTML = mEmpty();
};
async function mailPage(id, hk) {
  if (PREVIEW) return toast(NOPV, true);
  hk = hk || {};
  const into = hk.into && hk.into.isConnected ? hk.into : null;
  const sk = into ? null : skPage(SK.letter(), "Письмо");
  if (into) {
    into.innerHTML = SK.letter();
    into.dataset.mid = id;
    cwPlace();
  }
  let m;
  try {
    m = await call("mymail", { id: id });
  } catch (x) {
    if (sk) sk.close(true);
    else if (into) paneHome(into);
    return fail(x);
  }
  if (sk && sk.gone()) return;
  if (into && into.dataset.mid !== id) return;
  const at0 = Date.now();
  m.id0 = id;
  BC.seen(id);
  if (hk.seen) hk.seen();
  const body = m.text && /\S/.test(m.text) ? m.text : html2text(m.html);
  const ds = m.dsn;
  const acts = (MACT[m.role] || MACT[""]).slice();
  if (!["junk", "trash", "drafts"].includes(m.role)) acts.splice(acts.length - 1, 0, ["move", "folder", "В папку", "sec"]);
  if (["inbox", "", "archive"].includes(m.role) && !hk.snz) acts.splice(1, 0, ["snooze", "clock", "Напомнить", "sec"]);
  const self = (myBox() || "").toLowerCase();
  const others = (m.toe || []).concat(m.cce || []).filter((a) => a && a.toLowerCase() !== self && a.toLowerCase() !== (m.fe || "").toLowerCase());
  const canRe = !["drafts", "junk", "sent"].includes(m.role) && !!(m.rt || m.fe);
  // Компьютер и правая колонка: действия значками над письмом; телефон — панель внизу экрана
  const TB = !!into || wide();
  const RP = [].concat(canRe ? [["re", "reply", "Ответить"]] : [], canRe && others.length ? [["all", "rall", "Ответить всем"]] : [], m.role !== "drafts" ? [["fwd", "share", "Переслать"]] : []);
  const sib = (d) => (hk.sib ? hk.sib(d) : null);
  const tbtn = (k, v, icn, t, cls, dis) =>
    '<button class="tbi' + (cls ? " " + cls : "") + '" data-' + k + '="' + v + '" title="' + t + '" aria-label="' + t + '"' + (dis ? " disabled" : "") + ">" + icn + "</button>";
  const star = '<button class="mstar' + (m.fl ? " on" : "") + '" id="mstar" title="' + (m.fl ? "Снять отметку" : "Отметить как важное") + '" aria-pressed="' + !!m.fl + '">' + ic("star") + "</button>";
  const moreB = '<button class="mstar" id="mmore" title="Ещё" aria-label="Ещё">' + ic("more") + "</button>";
  // Над письмом — главное; «Напомнить», «Непрочитанным», «Спам» — в «Ещё»
  const TBA = ["edit", "notspam", "restore", "move", "del"];
  const tool = TB
    ? '<div class="mtool">' +
      (into && into.dataset.back ? tbtn("bk", "1", ic("chev", "back"), "К списку писем") + '<i class="tsep"></i>' : "") +
      RP.map((r) => tbtn("rp", r[0], ic(r[1]), r[2])).join("") +
      (RP.length ? '<i class="tsep"></i>' : "") +
      acts
        .filter((a) => TBA.includes(a[0]))
        .map((a) => (a[0] === "edit" ? '<button class="mted" data-op="edit">' + ic("pen") + a[2] + "</button>" : tbtn("op", a[0], ic(a[1]), a[2], a[0] === "del" ? "dz" : "")))
        .join("") +
      '<span class="tsp"></span>' +
      (hk.sib ? tbtn("nv", "-1", ic("chev", "back"), "Предыдущее письмо", "", !sib(-1)) + tbtn("nv", "1", ic("chev"), "Следующее письмо", "", !sib(1)) : "") +
      star +
      moreB +
      "</div>"
    : "";
  // Шапка: отправитель и дата в одну строку, «Кому: мне» — раскрывается во всех получателей
  const ppl = mPeople(m.to).concat(mPeople(m.cc)),
    pnm = (p) => (p.e.toLowerCase() === self ? "мне" : p.n || p.e);
  const shortTo = ppl.slice(0, 2).map(pnm).join(", ") + (ppl.length > 2 ? " и ещё " + (ppl.length - 2) : "");
  const hdr =
    '<div class="mhd"><div class="mhr">' +
    mWho(m.from, ds, mGenuine(m)) +
    '<span class="mdt" title="' +
    e(fmtFull(m.ts)) +
    '">' +
    e(fmtDT(m.ts)) +
    "</span></div>" +
    (ppl.length
      ? '<button class="mto" id="mto" aria-expanded="false"><span class="k">Кому:</span> <span class="mtn">' +
        e(shortTo) +
        "</span>" +
        ic("chev", "dn") +
        "</button>" +
        '<div class="mtoa" id="mtoa" hidden>' +
        (m.to ? '<div><span class="k">Кому</span> ' + e(m.to) + "</div>" : "") +
        (m.cc ? '<div><span class="k">Копия</span> ' + e(m.cc) + "</div>" : "") +
        '<div><span class="k">Дата</span> ' +
        e(fmtFull(m.ts)) +
        "</div></div>"
      : "") +
    "</div>";
  // Вложения — карточками под текстом, над ним — одна строка, ведущая к ним: у картинок миниатюры, у документов — цветной значок типа
  const A = m.att || [],
    isIm = (a) => /^image\/(png|jpeg|gif|webp)$/i.test(a.type || "");
  // Документы — строками в ряд, крупно — только картинки
  const attC = (big) => {
    const h = A.map((a, i) =>
      isIm(a) !== big
        ? ""
        : '<button class="mac' +
          (big ? " im" : "") +
          (attBad(a.name) ? " mrk" : "") +
          '" data-att="' +
          i +
          '" title="' +
          e(a.name) +
          " · " +
          fmtB(a.size) +
          '">' +
          '<span class="mth' +
          (isIm(a) ? "" : " k" + (extK(a.name) || "x")) +
          '"' +
          (isIm(a) && a.size <= 5242880 ? ' data-th="' + i + '"' : "") +
          ">" +
          (isIm(a) ? ic("img") : "<b>" + e((extOf(a.name) || "файл").slice(0, 4).toUpperCase()) + "</b>") +
          "</span>" +
          '<span class="mat"><b>' +
          e(a.name) +
          "</b><small>" +
          (attBad(a.name) ? "может навредить · " : "") +
          fmtB(a.size) +
          "</small></span></button>",
    ).join("");
    return h ? '<div class="matg' + (big ? " big" : "") + '">' + h + "</div>" : "";
  };
  // Над вложениями — сколько их и «Скачать все»: не нужно искать кнопку под фотографиями
  const attH = A.length
    ? '<div class="matt" id="matt">' +
      (A.length > 1
        ? '<div class="math"><b>' +
          A.length +
          " " +
          plural(A.length, "вложение", "вложения", "вложений") +
          '</b><small class="muted">' +
          fmtB(A.reduce((s, a) => s + (a.size || 0), 0)) +
          "</small>" +
          (INMAX() ? "" : '<button class="lnkb" id="mall">' + ic("down") + "Скачать все</button>") +
          "</div>"
        : "") +
      attC(false) +
      attC(true) +
      "</div>"
    : "";
  const attS = A.length
    ? '<button class="mats" id="mats">' +
      ic("clip") +
      "<span>" +
      (A.length > 1 ? A.length + " " + plural(A.length, "файл", "файла", "файлов") : e(A[0].name)) +
      " · " +
      fmtB(A.reduce((s, a) => s + (a.size || 0), 0)) +
      "</span>" +
      ic("chev", "dn") +
      "</button>"
    : "";
  // Возможная подделка — красная полоса над письмом
  const fw = fakeWarn(m);
  const fakeH = fw.length
    ? '<div class="mfake" role="alert"><span class="mfi">' +
      ic("shield") +
      "</span><div><b>Осторожно: возможно, письмо поддельное</b><ul>" +
      fw.map((x) => "<li>" + e(x) + "</li>").join("") +
      '</ul><div class="muted">Не переходите по ссылкам, не открывайте вложения и не вводите пароль. Сомневаетесь — свяжитесь с отправителем другим способом.</div></div></div>'
    : "";
  // Недоставленное письмо: понятная причина, кому, и «отправить снова»
  const dsnH = ds
    ? '<div class="card mdsn ' +
      (ds.temp ? "st-warn" : "st-bad") +
      '"><div class="mdsh"><span class="mdsi">' +
      ic(ds.temp ? "clock" : "ban") +
      "</span><div><b>" +
      (ds.temp ? "Письмо пока не доставлено" : "Ваше письмо не доставлено") +
      '</b><div class="muted">' +
      e(ds.why) +
      "</div></div></div>" +
      (ds.rcpt && ds.rcpt.length ? '<div class="mdsr"><span class="k">Кому</span>' + ds.rcpt.map((a) => '<span class="mdsc">' + e(a) + "</span>").join("") + "</div>" : "") +
      (ds.subj ? '<div class="mdsr"><span class="k">Тема</span><span>' + e(ds.subj) + "</span></div>" : "") +
      (!ds.temp && ds.rcpt && ds.rcpt.length
        ? '<div class="btns"><button id="mdfix">' + ic("pen") + (["user", "domain"].includes(ds.kind) ? "Исправить адрес и отправить снова" : "Отправить снова") + "</button></div>"
        : ds.temp
          ? '<div class="muted mdsn2">Делать ничего не нужно — сервер сам попробует ещё раз.</div>'
          : "") +
      (ds.line ? '<details class="mdsd"><summary>Ответ сервера получателя</summary><div class="dsnl">' + e(ds.line) + "</div></details>" : "") +
      "</div>"
    : "";
  // Быстрый ответ внизу письма
  const rn = (() => {
    const p = mPeople(m.from)[0];
    return m.rt && m.rt.toLowerCase() !== (m.fe || "").toLowerCase() ? m.rt : p ? p.n || p.e : m.fe || "";
  })();
  const qrIdle = '<button class="mqb" id="mqb">' + ic("reply") + "<span>Ответить: " + e(rn) + "…</span></button>";
  // Телефон: главные действия — внизу, остальные — в «Ещё»
  const ALL = RP.map((r) => ["rp", r[0], r[1], r[2]]).concat(acts.map((a) => ["op", a[0], a[1], a[2]]));
  const PRI = ["re", "edit", "notspam", "restore", "fwd", "move", "del"];
  const bb = TB
    ? []
    : ALL.filter((x) => PRI.includes(x[1]))
        .sort((a, b) => PRI.indexOf(a[1]) - PRI.indexOf(b[1]))
        .slice(0, 4);
  const rest = TB ? acts.filter((a) => !TBA.includes(a[0])).map((a) => ["op", a[0], a[1], a[2]]) : ALL.filter((x) => !bb.includes(x));
  const bbar = TB
    ? ""
    : '<div class="mbb">' +
      bb
        .map(
          (x) =>
            "<button data-" + x[0] + '="' + x[1] + '"' + (x[1] === "del" ? ' class="dz"' : "") + ">" + ic(x[2]) + "<span>" + e(x[3] === "Удалить навсегда" ? "Насовсем" : x[3]) + "</span></button>",
        )
        .join("") +
      '<button data-mm="1">' +
      ic("more") +
      "<span>Ещё</span></button></div>";
  const pg_html =
    dsnH +
    '<div class="card mrc">' +
    tool +
    '<div class="mcov" style="--av:' +
    avTone(m.fe || m.from || "") +
    '">' +
    (TB ? '<h3 class="msubj">' + e(m.subj || "(без темы)") + "</h3>" : '<div class="msh"><h3 class="msubj">' + e(m.subj || "(без темы)") + "</h3>" + star + moreB + "</div>") +
    hdr +
    "</div>" +
    fakeH +
    (m.unsub ? '<div class="unsub">' + ic("mail") + '<span>Это рассылка · <a href="#" id="msubs">все рассылки</a></span><button class="sec" id="munsub">Отписаться</button></div>' : "") +
    attS +
    (m.html && /\S/.test(m.html) ? '<div class="mhtml" id="mhtml"></div>' : '<div class="mbody">' + (body ? linkify(body) : '<span class="muted">Текста нет — только вложения.</span>') + "</div>") +
    (m.trunc ? '<div class="muted" style="margin-top:10px">Письмо длинное — здесь его начало. Целиком — в почтовой программе.</div>' : "") +
    attH +
    (canRe ? '<div class="mqr" id="mqr">' + qrIdle + "</div>" : "") +
    "</div>" +
    (m.thr && m.thr.length
      ? '<div class="card"><h2>' +
        ic("list") +
        " В переписке ещё " +
        m.thr.length +
        "</h2>" +
        m.thr
          .slice()
          .reverse()
          .map(
            (t) =>
              '<div class="li thr' +
              (t.seen ? "" : " new") +
              '" data-thr="' +
              e(t.id) +
              '"><span class="tic">' +
              ic("mail") +
              '</span><div class="t"><div class="a">' +
              e(t.from || "без отправителя") +
              ' <span class="muted">· ' +
              ago(isoTs(t.ts)) +
              '</span></div><div class="muted">' +
              e(pvClean(t.prev) || "…") +
              "</div></div>" +
              ic("chev", "chev") +
              "</div>",
          )
          .join("") +
        "</div>"
      : "") +
    bbar;
  let pg;
  if (into) {
    into.innerHTML = '<div class="pgc" style="padding:0">' + pg_html + "</div>";
    into.scrollTop = 0;
    into.close = () => {
      paneHome(into);
      delete into.dataset.mid;
      if (into.onshut) into.onshut();
      if (hk.closed) hk.closed();
    };
    pg = into;
    if (into.onopen) into.onopen(id);
  } else {
    sk.close(true);
    pg = page(pg_html, "Письмо", true);
    if (!TB) {
      pg.classList.add("mrd");
      mBarSubj(pg, m);
    }
  }
  const body0 = body || "";
  const qhead = fmtDT(m.ts) + ", " + (m.from || "");
  const quote =
    "\n\n" +
    qhead +
    " пишет:\n" +
    body0
      .split("\n")
      .slice(0, 300)
      .map((l) => "> " + l)
      .join("\n");
  const qto = m.rt || m.fe,
    qsj = (/^(re|ответ)[:.]/i.test(m.subj || "") ? "" : "Re: ") + (m.subj || "");
  const acc = SHBOX || "";
  // Кому пришло письмо — ответ уйдёт от того же адреса, если это псевдоним ящика
  const rcv = (m.toe || []).concat(m.cce || []).map((x) => String(x).toLowerCase());
  const doRp = (k) => {
    const sj = m.subj || "";
    if (k === "fwd")
      return compose({
        subj: (/^(fwd?|пересл)[:.]/i.test(sj) ? "" : "Fwd: ") + sj,
        fwd: id,
        natt: A.length,
        acc: acc,
        rcv: rcv,
        text: "\n\n---------- Пересланное письмо ----------\nОт: " + (m.from || "") + "\nДата: " + fmtDT(m.ts) + "\nТема: " + sj + (m.to ? "\nКому: " + m.to : "") + "\n\n" + body0,
      });
    compose({ to: qto, cc: k === "all" ? others.join(", ") : "", re: id, subj: qsj, acc: acc, rcv: rcv, text: quote });
  };
  pg.querySelectorAll("[data-rp]").forEach((b) => (b.onclick = () => doRp(b.dataset.rp)));
  const hb = pg.querySelector("#mhtml");
  if (hb) mailFrame(hb, m.html, m.cids || {}, m.fe || "", m);
  const mbd = pg.querySelector(".mbody");
  if (mbd) safeLinks(mbd, m);
  pg.mprint = () => mailPrint(m, body0, hb ? hb.dataset.imgs === "1" : true, at0).catch(fail);
  // Соседние письма списка: стрелки в шапке, J/K, на телефоне — свайп по письму
  const go = (d) => {
    const r = sib(d);
    if (!r) return toast(d > 0 ? "Это последнее письмо в списке" : "Это первое письмо в списке");
    hap("s");
    if (!into) pg.close(true);
    r.click();
    if (into && r.scrollIntoView) r.scrollIntoView({ block: "nearest" });
  };
  pg.mnav = go;
  pg.querySelectorAll("[data-nv]").forEach((b) => (b.onclick = () => go(Number(b.dataset.nv))));
  const bk = pg.querySelector("[data-bk]");
  if (bk) bk.onclick = () => into.close();
  if (!TB && hk.sib && "ontouchstart" in window) {
    const c = pg.querySelector(".pgc");
    let x0 = 0,
      y0 = 0,
      dx = 0,
      md = "";
    c.addEventListener(
      "touchstart",
      (ev) => {
        x0 = ev.touches[0].clientX;
        y0 = ev.touches[0].clientY;
        dx = 0;
        md = ev.target.closest && ev.target.closest(".matt,.mbb,.mqr,pre") ? "n" : "";
      },
      { passive: true },
    );
    c.addEventListener(
      "touchmove",
      (ev) => {
        const mx = ev.touches[0].clientX - x0,
          my = ev.touches[0].clientY - y0;
        if (!md) md = Math.abs(mx) > 14 && Math.abs(mx) > Math.abs(my) * 1.6 ? "x" : Math.abs(my) > 12 ? "y" : "";
        if (md !== "x") return;
        dx = mx;
        c.style.transition = "none";
        c.style.transform = "translateX(" + Math.round(dx * 0.35) + "px)";
        c.style.opacity = String(1 - Math.min(0.35, Math.abs(dx) / 700));
      },
      { passive: true },
    );
    c.addEventListener("touchend", () => {
      c.style.transition = "";
      c.style.transform = "";
      c.style.opacity = "";
      if (md === "x" && Math.abs(dx) > 90) go(dx < 0 ? 1 : -1);
    });
  }
  // Важное: звезда у темы
  const sb = pg.querySelector("#mstar");
  sb.onclick = async () => {
    const on = !sb.classList.contains("on");
    sb.classList.toggle("on", on);
    sb.setAttribute("aria-pressed", on);
    hap("s");
    if (on) starFx(sb);
    try {
      await call("mymailact", { id: id, op: on ? "flag" : "unflag" });
      m.fl = on;
      if (hk.flag) hk.flag(on);
    } catch (x) {
      sb.classList.toggle("on", !on);
      fail(x);
    }
  };
  if (pg.querySelector("#mver")) pg.querySelector("#mver").onclick = () => toast("Письмо действительно отправил " + ((m.fe || "").split("@")[1] || "этот домен") + ": подпись домена проверена");
  // Все получатели
  const mt = pg.querySelector("#mto");
  if (mt)
    mt.onclick = () => {
      const a = pg.querySelector("#mtoa"),
        o = a.hidden;
      a.hidden = !o;
      mt.setAttribute("aria-expanded", o);
      mt.classList.toggle("on", o);
      hap("s");
    };
  // Отписка: ссылка из письма открывается в браузере, mailto — готовое письмо отправителю рассылки
  const ub = pg.querySelector("#munsub");
  if (ub) ub.onclick = () => unsubGo(m.unsub);
  const sl = pg.querySelector("#msubs");
  if (sl)
    sl.onclick = (ev) => {
      ev.preventDefault();
      subsPage();
    };
  // Действия с письмом
  const doOp = async (op, b) => {
    if (op === "move")
      return moveSheet(id, () => {
        if (hk.gone) hk.gone();
        pg.close();
      });
    if (op === "snooze")
      return snoozeAsk([id], () => {
        if (hk.gone) hk.gone();
        pg.close();
      });
    if (op === "edit") {
      if (!into) pg.close();
      return compose({ to: (m.toe || []).join(", "), cc: (m.cce || []).join(", "), subj: m.subj || "", text: body0, html: m.html || "", did: id, fwd: A.length ? id : "", natt: A.length, acc: acc });
    }
    if (
      op === "del" &&
      (m.role === "trash" || m.role === "junk") &&
      !(await dangerAsk({
        title: "Удалить письмо навсегда?",
        text: "Вернуть его не получится.",
        list: [{ from: m.from || m.fe, subj: m.subj, ts: m.ts }],
        info: m.size ? "Освободится " + fmtB(m.size) : "",
      }))
    )
      return;
    if (b) b.disabled = true;
    try {
      const r = await call("mymailact", { id: id, op: op });
      hap("s");
      toast(r.message, false, r.gone ? mailUndo(id, op, m.role, hk) : null);
      if (r.gone) {
        if (hk.gone) hk.gone();
      } else if (op === "unread" && hk.unread) hk.unread();
      pg.close();
    } catch (x) {
      fail(x);
      if (b) b.disabled = false;
    }
  };
  pg.querySelectorAll("[data-op]").forEach((b) => (b.onclick = () => doOp(b.dataset.op, b)));
  // Клавиши у открытого письма — те же, что в меню
  pg.mop = (op) => {
    if (op === "flag") {
      const b = pg.querySelector("#mstar");
      if (b) b.click();
      return !!b;
    }
    if (!acts.some((a) => a[0] === op)) return false;
    doOp(op, null);
    return true;
  };
  // «Ещё»: на телефоне — действия, не уместившиеся внизу; адресная книга, блокировка, правило, светлое письмо
  const moreMenu = () => {
    const fe = (m.fe || "").toLowerCase(),
      nm = (/^(.*?)\s*</.exec(m.from || "") || [])[1] || "";
    const hb2 = pg.querySelector("#mhtml");
    const it = rest
      .map((x) => [x[0] + ":" + x[1], x[2], x[3]])
      .concat(INMAX() ? [] : [["print", "print", "Печать или PDF"]])
      .concat(fe ? [["book", "user", "В адресную книгу"]] : [])
      .concat(
        fe && !["sent", "drafts"].includes(m.role)
          ? [
              ["rule", "sliders", "Правило для этого отправителя"],
              ["block", "ban", "Заблокировать отправителя"],
            ]
          : [],
      )
      .concat(hb2 && isDark() && PREF.mlight !== "1" ? [["light", "sun", hb2.dataset.light === "1" ? "Тёмное письмо" : "Светлое письмо"]] : []);
    const dzk = (x) => ["op:spam", "block", "op:del"].indexOf(x[0]),
      row = (x) => mItem("mx", x[0], x[1], e(x[2]), x[0].replace(/^(op|rp):/, ""), x[0] === "op:del" ? "dng" : "");
    const dz = it.filter((x) => dzk(x) >= 0).sort((a, b) => dzk(a) - dzk(b));
    const s = menuSheet(
      '<div class="mmh"><b>' + e(m.subj || "(без темы)") + '</b><div class="muted">' + e(m.from || "") + '</div></div><div class="mmenu">' + it.filter((x) => dzk(x) < 0).map(row).join("") + (dz.length ? "<hr>" : "") + dz.map(row).join("") + "</div>",
    );
    s.querySelectorAll("[data-mx]").forEach(
      (b) =>
        (b.onclick = () => {
          const op = b.dataset.mx;
          s.close();
          if (op.startsWith("rp:")) return doRp(op.slice(3));
          if (op.startsWith("op:")) return doOp(op.slice(3), null);
          if (op === "print") return pg.mprint();
          if (op === "book") return bookSheet({ e: fe, n: nm });
          if (op === "rule") return rulesSheet(null, { kind: "from", v: fe });
          if (op === "block")
            return blockSender(fe, async () => {
              if (m.role !== "junk") {
                try {
                  await call("mymailact", { id: id, op: "spam" });
                  if (hk.gone) hk.gone();
                  pg.close();
                } catch (x) {
                  fail(x);
                }
              }
            });
          if (op === "light") {
            hb2.dataset.light = hb2.dataset.light === "1" ? "" : "1";
            hb2.redraw();
          }
        }),
    );
  };
  pg.querySelector("#mmore").onclick = moreMenu;
  pg.querySelectorAll("[data-mm]").forEach((b) => (b.onclick = moreMenu));
  // Другие письма переписки
  pg.querySelectorAll("[data-thr]").forEach((r) => (r.onclick = () => mailPage(r.dataset.thr, into ? hk : {})));
  // Вложения: миниатюры картинок (ссылки живут 15 минут — потом берём новые)
  const TH = {};
  const attUrl = async (i) => {
    const t = TH[i];
    if (t && Date.now() - t.t < 600000) return t;
    const x = await call("myatt", { id: id, n: i });
    return (TH[i] = { url: x.url, w: x.w, t: Date.now() });
  };
  [...pg.querySelectorAll("[data-th]")].slice(0, 8).forEach((s) => {
    const i = Number(s.dataset.th);
    call0("myatt", { id: id, n: i })
      .then((x) => {
        TH[i] = { url: x.url, w: x.w, t: Date.now() };
        if (!s.isConnected) return;
        const im = new Image();
        im.alt = "";
        im.decoding = "async";
        im.onload = () => {
          s.innerHTML = "";
          s.appendChild(im);
          s.classList.add("ok");
        };
        im.src = x.url;
      })
      .catch(() => null);
  });
  pg.querySelectorAll("[data-att]").forEach(
    (r) =>
      (r.onclick = async () => {
        const a = A[Number(r.dataset.att)];
        if (a && a.size > MAXATT) return toast("Файл больше 25 МБ — откройте его в почтовой программе", true);
        r.classList.add("busy");
        try {
          await attGo(await attUrl(Number(r.dataset.att)), a);
        } catch (y) {
          fail(y);
        } finally {
          r.classList.remove("busy");
        }
      }),
  );
  const ms = pg.querySelector("#mats");
  // Вложения и так видны на экране — строка над письмом не нужна
  if (ms) {
    const r = pg.querySelector("#matt").getBoundingClientRect(),
      vb = (into || document.documentElement).getBoundingClientRect();
    ms.hidden = !m.html && r.height > 0 && r.top + 60 < Math.min(into ? vb.bottom : innerHeight - 70, innerHeight);
  }
  if (ms)
    ms.onclick = () => {
      pg.querySelector("#matt").scrollIntoView({ behavior: RMO() ? "auto" : "smooth", block: "center" });
      hap("s");
    };
  const ma = pg.querySelector("#mall");
  if (ma)
    ma.onclick = async () => {
      ma.disabled = true;
      let n = 0,
        sk = 0;
      for (let i = 0; i < A.length; i++) {
        if (A[i].size > MAXATT) continue;
        try {
          const x = await attUrl(i);
          // Опасные — только по одному, с предупреждением
          if (x.w) {
            sk++;
            continue;
          }
          await saveFile(x.url, A[i].name);
          n++;
        } catch (y) {
          fail(y);
        }
      }
      ma.disabled = false;
      if (sk) toast("Опасные файлы пропущены: " + sk + " — откройте их отдельно", true);
      else if (n) toast("Скачано файлов: " + n);
    };
  // Недоставленное: исходное письмо ищем в «Отправленных» по теме и открываем заново — адрес можно поправить
  const df = pg.querySelector("#mdfix");
  if (df)
    df.onclick = async () => {
      df.disabled = true;
      let o = null,
        oid = "";
      try {
        if (ds.subj) {
          const sf = ((await call("myfolders")).folders || []).find((x) => frole(x) === "sent");
          if (sf) {
            const L = (await call("mymails", { pos: 0, box: sf.id, q: ds.subj })).list || [];
            const x = L.find((y) => y.subj === ds.subj) || L[0];
            if (x) {
              o = await call("mymail", { id: x.id });
              oid = x.id;
            }
          }
        }
      } catch (x) {
        o = null;
      }
      df.disabled = false;
      const t = o ? ((o.text && /\S/.test(o.text) ? o.text : html2text(o.html || "")) || "").split(/\n-- \n/)[0] : "";
      compose({ to: (ds.rcpt || []).join(", "), subj: o ? o.subj || "" : ds.subj || "", text: t, fwd: o && (o.att || []).length ? oid : "", natt: o ? (o.att || []).length : 0, acc: acc });
      toast(o ? "Проверьте адрес и нажмите «Отправить»" : "Исходное письмо не нашлось — допишите текст");
    };
  // Быстрый ответ: строка внизу письма раскрывается в небольшой редактор
  const qw = pg.querySelector("#mqr");
  const qidle = () => {
    if (!qw) return;
    qw.classList.remove("on");
    qw.innerHTML = qrIdle;
    qw.querySelector("#mqb").onclick = () => qopen("");
  };
  const qopen = (txt) => {
    qw.classList.add("on");
    qw.innerHTML =
      '<div class="mqh">' +
      ic("reply") +
      "<span>Ответ: <b>" +
      e(rn) +
      '</b></span><button class="lnk" data-qx="full" title="Оформление, копия и файлы">Развернуть</button></div>' +
      '<div class="ced mqt" contenteditable="true" role="textbox" aria-multiline="true" aria-label="Ваш ответ" data-ph="Ваш ответ…"></div>' +
      '<div class="btns"><button id="mqs" title="Ctrl+Enter">' +
      ic("send") +
      'Отправить</button><button class="sec" data-qx="x">Отмена</button></div>';
    const t = qw.querySelector(".mqt");
    t.innerHTML = txt ? txt2html(txt) : "";
    const emp = () => t.classList.toggle("emp", !t.textContent.trim());
    emp();
    t.addEventListener("input", emp);
    t.addEventListener("keydown", (ev) => {
      if (ev.key === "Enter" && (ev.ctrlKey || ev.metaKey)) {
        ev.preventDefault();
        qw.querySelector("#mqs").click();
      } else if (ev.key === "Escape" && !t.textContent.trim()) {
        ev.stopPropagation();
        qidle();
      }
    });
    setTimeout(() => {
      t.focus();
      if (t.scrollIntoView) t.scrollIntoView({ block: "nearest", behavior: RMO() ? "auto" : "smooth" });
    }, 30);
    qw.querySelector('[data-qx="x"]').onclick = qidle;
    qw.querySelector('[data-qx="full"]').onclick = () => {
      const v = edToText(t.innerHTML);
      qidle();
      compose({ to: qto, re: id, subj: qsj, acc: acc, rcv: rcv, text: (v ? v : "") + quote });
    };
    qw.querySelector("#mqs").onclick = () => qsend(edToText(t.innerHTML).trim());
  };
  const qsend = async (txt) => {
    if (!txt) return toast("Напишите ответ", true);
    if (attMiss(txt) && !(await ask("Отправить без вложения? В ответе говорится о файле, но он не прикреплён. Прикрепить можно в полном редакторе — «Развернуть»."))) return;
    const a = Object.assign({ to: qto, cc: "", subj: qsj, text: txt + quote, html: "", re: id, fwd: "", did: "", up: [] }, acc ? { acc: acc } : {});
    const back = () => {
      if (qw && qw.isConnected) qopen(txt);
      else compose({ to: qto, re: id, subj: qsj, acc: acc, rcv: rcv, text: txt + quote });
    };
    qidle();
    let done = false;
    const send = async () => {
      if (done) return;
      done = true;
      PEND.delete(send);
      try {
        await call("mysend", a);
        hap("n", "success");
        toast("Ответ отправлен");
      } catch (x) {
        fail(x);
        back();
      }
    };
    send.args = a;
    send.cancel = () => {
      done = true;
      PEND.delete(send);
    };
    PEND.add(send);
    const tm = setTimeout(send, 5300);
    hap("s");
    toast("Ответ уходит…", false, async () => {
      if (done) throw new Error("Ответ уже отправлен");
      done = true;
      PEND.delete(send);
      clearTimeout(tm);
      back();
    });
  };
  qidle();
}
// Начало письма без служебного: ссылки-разметки [текст](адрес) → текст, голые адреса и
// «Если письмо не отображается…» убираются — остаётся то, что читается
function pvClean(t) {
  // Превью обрезано сервером: ссылка «[текст](адр…» без конца — тоже оставляем только текст
  return (
    String(t || "")
      .replace(/\[([^\]]*)\]\((?:https?:|mailto:)[^)]*\)/gi, "$1")
      .replace(/\[([^\]\n]*)\]\([^)]*$/, "$1")
      .replace(/\[([^\]\n]*)$/, "$1")
      .replace(/<?\bhttps?:\/\/\S+>?/gi, " ")
      .replace(/^\s*(если|if)\s[^.!?]{0,60}(не\s*отобража|не\s*видн|display|view)[^.!?]*[.!?]?/gi, " ")
      .replace(/[\u200b-\u200f\u034f\u00ad]+/g, "")
      // Невидимые знаки-распорки, линейки из звёздочек и чёрточек, пустые скобки — мусор из писем-рассылок
      .replace(/[\u115f\u1160\u17b4\u17b5\u180e\u2060-\u2064\u2800\u3164\uffa0]+/g, " ")
      .replace(/([*_=~#•·—–-])(?:\s*\1){3,}/g, " ")
      .replace(/\(\s*\)|\[\s*\]|<\s*>/g, " ")
      .replace(/\s{2,}/g, " ")
      .trim()
  );
}
// Строка письма; to — показывать получателя (для «Отправленных» и «Черновиков»)
// Фото коллег из MAX (ME.phs: адрес → картинка) — для писем со своего сервера
// Признаки подделки: проверка отправителя не прошла (DMARC), письмо «от вашего домена» с чужого сервера,
// адрес в имени не совпадает с настоящим, домен похож на ваш, имя банка или службы — с чужого домена
const FAKEB = [
  [/сбер|sber/, /(^|\.)sber(bank)?\.(ru|com)$/, "Сбер"],
  [/госуслуг|gosuslug/, /(^|\.)gosuslugi\.ru$/, "Госуслуги"],
  [/тинькофф|tinkoff|т-банк|t-bank/, /(^|\.)(tinkoff|tbank)\.ru$/, "Т-Банк"],
  [/\bвтб\b|\bvtb\b/, /(^|\.)vtb\.(ru|com)$/, "ВТБ"],
  [/альфа.?банк|alfa.?bank/, /(^|\.)alfabank\.(ru|com)$/, "Альфа-Банк"],
  [/почта росси/, /(^|\.)pochta\.ru$/, "Почта России"],
  [/налогов|\bфнс\b/, /(^|\.)nalog\.(gov\.)?ru$/, "ФНС"],
  [/яндекс|yandex/, /(^|\.)(yandex\.[a-z]+|ya\.ru)$/, "Яндекс"],
  [/озон|\bozon\b/, /(^|\.)ozon\.(ru|com)$/, "Ozon"],
  [/wildberries|вайлдберриз/, /(^|\.)(wildberries|wb)\.ru$/, "Wildberries"],
  [/\bapple\b|icloud/, /(^|\.)(apple|icloud)\.com$/, "Apple"],
  [/paypal/, /(^|\.)paypal\.com$/, "PayPal"],
  [/microsoft|outlook/, /(^|\.)(microsoft|outlook|live|office)\.com$/, "Microsoft"],
  [/\bgoogle\b|gmail/, /(^|\.)(google|gmail|youtube)\.com$/, "Google"],
];
const dNorm = (d) => d.replace(/rn/g, "m").replace(/0/g, "o").replace(/[1l|]/g, "i").replace(/vv/g, "w");
function dNear(a, b) {
  if (a === b || a.length < 5) return false;
  if (dNorm(a) === dNorm(b)) return true;
  if (Math.abs(a.length - b.length) > 2) return false;
  const p = Array.from({ length: b.length + 1 }, (_, j) => j);
  for (let i = 1; i <= a.length; i++) {
    let q = p[0];
    p[0] = i;
    for (let j = 1; j <= b.length; j++) {
      const t = p[j];
      p[j] = Math.min(p[j] + 1, p[j - 1] + 1, q + (a[i - 1] === b[j - 1] ? 0 : 1));
      q = t;
    }
  }
  return p[b.length] <= 2;
}
function fakeWarn(m) {
  const fe = String(m.fe || "").toLowerCase(),
    fd = fe.split("@")[1] || "",
    a = m.auth || {},
    W = [];
  if (!fd || ["sent", "drafts"].includes(m.role)) return W;
  const own = (ME && ME.mdoms) || [],
    isOwn = own.some((d) => fd === d || fd.endsWith("." + d));
  const nm = String(m.from || "")
    .replace(/\s*<[^>]*>\s*$/, "")
    .toLowerCase();
  if (a.dmarc === "fail") W.push("Отправитель не подтверждён: домен " + fd + " не разрешает отправлять письма с сервера, откуда оно пришло (DMARC)");
  else if (isOwn && /^(fail|softfail)$/.test(a.spf || "") && a.dkim !== "pass") W.push("Письмо «от вашего домена» " + fd + " пришло с чужого сервера");
  const ne = (nm.match(/[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}/) || [])[0];
  if (ne && ne !== fe) W.push("В имени отправителя написано " + ne + ", а на самом деле письмо с адреса " + fe);
  if (!isOwn) {
    const lk = own.find((d) => dNear(fd, d));
    if (lk) W.push("Домен " + fd + " похож на ваш " + lk + ", но это другой домен");
  }
  const b = FAKEB.find((x) => x[0].test(nm) && !x[1].test(fd));
  if (b) W.push("В имени — «" + b[2] + "», но письмо не с его адреса (" + fd + ")");
  return W;
}
const mailAv = (x, to) =>
  '<span class="avw">' +
  (x.dsn ? '<span class="av avd">!</span>' : avatar(to ? x.to : x.from, to ? x.te || x.to : x.fe || x.from, ((ME && ME.phs) || {})[to ? x.te : x.fe])) +
  '<span class="md"></span></span>';
// o.fn — имя папки по id (поиск во всех папках, «Отмеченные»): у строки появляется значок папки
// Время письма — везде одинаково: сегодня — часы, вчера — «вчера», раньше — дата; точное — в подсказке
const MOS = ["янв", "фев", "мар", "апр", "мая", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"];
function mtime(iso) {
  const t = isoTs(iso);
  if (!t) return "";
  const d = new Date(t * 1000),
    n = new Date(),
    t0 = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime() / 1000;
  return t >= t0 ? hhmm(d) : t >= t0 - 86400 ? "вчера" : d.getFullYear() === n.getFullYear() ? d.getDate() + " " + MOS[d.getMonth()] : fmtD(t);
}
const mailRow = (x, to, o) =>
  '<div class="ml' +
  (x.seen ? "" : " new") +
  '" data-mid="' +
  e(x.id || "") +
  '" data-fe="' +
  e(x.fe || "") +
  '" data-ts="' +
  isoTs(x.ts) +
  '">' +
  mailAv(x, to) +
  '<div class="t"><div class="mf"><span>' +
  (to ? "Кому: " + e(x.to || "—") + (x.more ? " и др." : "") : e(x.from || "без отправителя")) +
  "</span>" +
  (x.snz
    ? '<span class="snz" title="Вернётся во «Входящие»">' + ic("clock") + whenTxt(x.snz * 1000) + "</span>"
    : '<span class="muted mtm" title="' + e(fmtFull(x.ts)) + '">' + mtime(x.ts) + "</span>") +
  "</div>" +
  '<div class="ms">' +
  (x.dsn ? '<span class="dsn">не доставлено</span>' : "") +
  (x.fl ? '<span class="mfl" title="Важное">' + ic("star") + "</span>" : "") +
  (x.att ? '<span title="Есть вложения">' + ic("clip", "att") + "</span>" : "") +
  e(x.subj || "(без темы)") +
  (x.tn > 1 ? ' <span class="tnb" title="Писем в переписке">' + x.tn + "</span>" : "") +
  (x.sz >= 2097152 && !(o && o.at) ? ' <span class="msz" title="Большое вложение">' + fmtB(x.sz) + "</span>" : "") +
  (o && o.fn && x.mb && o.fn(x.mb) ? ' <span class="mfc">' + e(o.fn(x.mb)) + "</span>" : "") +
  "</div>" +
  (pvClean(x.prev) ? '<div class="mp">' + e(pvClean(x.prev)) + "</div>" : "") +
  (o && o.at && x.att && x.id ? '<div class="mlat">' + chipsH(ATTC[x.id]) + "</div>" : "") +
  "</div></div>";
// Письма по дням: «Сегодня», «Вчера», «На этой неделе», дальше — месяцы
const MON = ["Январь", "Февраль", "Март", "Апрель", "Май", "Июнь", "Июль", "Август", "Сентябрь", "Октябрь", "Ноябрь", "Декабрь"];
function dayGrp(iso) {
  const t = isoTs(iso);
  if (!t) return "Раньше";
  const d = new Date(t * 1000),
    n = new Date(),
    t0 = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime() / 1000;
  if (t >= t0) return "Сегодня";
  if (t >= t0 - 86400) return "Вчера";
  if (t >= t0 - 6 * 86400) return "На этой неделе";
  if (d.getFullYear() === n.getFullYear() && d.getMonth() === n.getMonth()) return "В этом месяце";
  return MON[d.getMonth()] + (d.getFullYear() !== n.getFullYear() ? " " + d.getFullYear() : "");
}
function mailRows(list, to, st, o) {
  st = st || { g: "" };
  avSpread(list.filter((x) => !x.dsn).map((x) => (to ? x.te || x.to : x.fe || x.from)));
  return list
    .map((x) => {
      const g = dayGrp(x.ts);
      const hd = g !== st.g ? '<div class="mgrp">' + g + "</div>" : "";
      st.g = g;
      return hd + mailRow(x, to, o);
    })
    .join("");
}
// Строка уходит плавно; пустой заголовок дня — вместе с ней
function rowOut(r, done) {
  r.style.height = r.offsetHeight + "px";
  r.classList.add("out");
  setTimeout(() => {
    const p = r.previousElementSibling,
      n = r.nextElementSibling;
    r.remove();
    if (p && p.classList.contains("mgrp") && (!n || !n.classList.contains("ml"))) p.remove();
    if (done) done();
  }, 320);
}
// «Отменить» для удаления и спама: письмо возвращается в папку, где было
function mailUndo(id, op, role, hk) {
  if (!["del", "spam"].includes(op) || role === "trash" || role === "junk") return null;
  return async () => {
    if (hk && hk.fid) await call("mymailact", { id: id, op: "move", to: hk.fid });
    else await call("mymailact", { id: id, op: op === "spam" ? "notspam" : "restore" });
    if (hk && hk.reload) hk.reload();
  };
}
// Строка письма → {from, subj, ts} для окна удаления
function rowInfo(r) {
  const fr = r.querySelector(".mf>span:first-child"),
    sj = r.querySelector(".ms");
  return { from: fr ? fr.textContent.trim() : "", subj: sj ? sj.textContent.trim() : "", ts: "" };
}
// Действие над строкой письма (меню, свайп): строка уходит сразу, при ошибке список перечитывается
async function mailAct(r, op, role, hk) {
  if (op === "del" && (role === "trash" || role === "junk") && !(await dangerAsk({ title: "Удалить письмо навсегда?", text: "Вернуть его не получится.", list: [rowInfo(r)] }))) return;
  const id = r.dataset.mid,
    gone = op === "del" || op === "spam";
  if (gone) hk.gone();
  try {
    const res = await call("mymailact", { id: id, op: op });
    hap("s");
    toast(res.message, false, res.gone ? mailUndo(id, op, role, hk) : null);
    if (!res.gone) {
      if (op === "unread") hk.unread();
      else if (op === "read") hk.seen();
    }
  } catch (x) {
    fail(x);
    if (gone && hk.reload) hk.reload();
  }
}
// Свайп по письму: влево — удалить, вправо — прочитано/непрочитано
function mailSwipe(r, role, hk) {
  const canRead = !["trash", "junk", "sent", "drafts"].includes(role);
  const del = role === "trash" || role === "junk" ? "Удалить навсегда" : "Удалить";
  let x0 = 0,
    y0 = 0,
    dx = 0,
    mode = "";
  r.addEventListener(
    "touchstart",
    (ev) => {
      x0 = ev.touches[0].clientX;
      y0 = ev.touches[0].clientY;
      dx = 0;
      mode = "";
    },
    { passive: true },
  );
  r.addEventListener(
    "touchmove",
    (ev) => {
      const mx = ev.touches[0].clientX - x0,
        my = ev.touches[0].clientY - y0;
      if (!mode) mode = Math.abs(mx) > 10 && Math.abs(mx) > Math.abs(my) * 1.2 ? "x" : Math.abs(my) > 10 ? "y" : "";
      if (mode !== "x") return;
      dx = mx > 0 && !canRead ? 0 : Math.max(-160, Math.min(160, mx));
      const l = dx < 0,
        far = Math.abs(dx) > 90;
      r.classList.add("swing");
      r.classList.toggle("l", l);
      r.classList.toggle("r", !l);
      r.style.setProperty("--dx", dx + "px");
      r.style.setProperty("--sbg", far ? (l ? "var(--bad)" : "var(--acc)") : "rgba(127,127,127,.25)");
      r.style.setProperty("--slbl", JSON.stringify(l ? del : r.classList.contains("new") ? "Прочитано" : "Непрочитано"));
      if (far !== !!r.dataset.far) {
        r.dataset.far = far ? "1" : "";
        if (far) hap("s");
      }
    },
    { passive: true },
  );
  r.addEventListener("touchend", () => {
    if (mode !== "x") return;
    const d = dx;
    r.classList.remove("swing", "l", "r");
    r.style.removeProperty("--dx");
    r.dataset.far = "";
    r.dataset.sw = "1";
    setTimeout(() => delete r.dataset.sw, 80);
    if (d < -90) mailAct(r, "del", role, hk);
    else if (d > 90 && canRead) mailAct(r, r.classList.contains("new") ? "read" : "unread", role, hk);
  });
}
