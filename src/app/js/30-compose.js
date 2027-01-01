// Новое письмо, ответ (re — id исходного) или пересылка (fwd — id; вложения перешлёт сервер); did — черновик из папки
function compose(o) {
  if (PREVIEW) return toast(NOPV, true);
  if (!myBox()) return toast("Сначала нужен почтовый ящик", true);
  o = o || {};
  // Черновик на устройстве: свой у нового письма, у ответа и пересылки каждого письма, у черновика из папки
  const ck = o.did ? ":d" + o.did : o.re ? ":r" + o.re : o.fwd ? ":f" + o.fwd : o.to ? null : "";
  const plain = ck !== null;
  const DK = "jm_draft_" + myBox() + (ck || "");
  let dr = null,
    did = o.did || "",
    sent = false,
    srvAt = "",
    FROM = o.acc !== undefined ? o.acc || "" : MYACC;
  if (plain && !o.did && !o.keep)
    try {
      dr = JSON.parse(localStorage.getItem(DK) || "null");
    } catch (x) {
      dr = null;
    }
  if (dr && dr.did) did = dr.did;
  const tb = (c, icn, t) => '<button type="button" data-cmd="' + c + '" title="' + t + '" aria-label="' + t + '">' + icn + "</button>";
  // Сверху — от кого, кому и тема, посередине прокручивается текст, внизу всегда видны оформление и «Отправить»
  const pg = page(
    '<div class="card cmp"><div class="cmb"><div class="cf cfrom" id="csig"><span>От</span><b>' +
      e(FROM || myBox()) +
      "</b></div>" +
      '<div class="cf"><span>Кому</span><input id="cto" data-lb="Кому" placeholder="имя или адрес"><button type="button" class="ccb" id="ccb">+ Копия</button></div>' +
      '<div class="cf" id="ccw" hidden><span>Копия</span><input id="ccc" data-lb="Копия" placeholder="имя или адрес"></div>' +
      '<label class="cf"><span>Тема</span><input id="csj" maxlength="250" placeholder="О чём письмо"></label>' +
      '<div id="ctx" class="ced" contenteditable="true" role="textbox" aria-multiline="true" aria-label="Текст письма" data-ph="Текст письма"></div>' +
      '<div class="csgb" id="csgb" hidden></div>' +
      '<div class="cfl" id="cfl"></div><input type="file" id="cfi" multiple hidden>' +
      (o.natt ? '<div class="cmf">' + ic("clip") + (o.did ? "Вложения черновика" : "Вложения исходного письма") + " (" + o.natt + ") уйдут вместе с ним</div>" : "") +
      '</div><div class="cmt"><div class="edt" id="cbar">' +
      tb("bold", "<b>Ж</b>", "Жирный") +
      tb("italic", "<i>К</i>", "Курсив") +
      tb("underline", "<u>Ч</u>", "Подчёркнутый") +
      tb("insertUnorderedList", ic("ul"), "Список") +
      tb("insertOrderedList", ic("ol"), "Нумерованный список") +
      tb("quote", ic("quote"), "Цитата") +
      tb("link", ic("link"), "Ссылка") +
      tb("removeFormat", ic("nofmt"), "Убрать оформление") +
      '<span class="sp"></span>' +
      tb("attach", ic("clip"), "Прикрепить файлы") +
      "</div>" +
      '<div class="btns snd"><button class="big" id="csend">' +
      ic("send") +
      'Отправить</button><button class="sec lat" id="clat" aria-label="Отправить позже" title="Отправить позже">' +
      ic("clock") +
      "<span>Позже</span></button></div></div></div>",
    o.did ? "Черновик" : o.re ? "Ответ" : o.fwd ? "Пересылка" : "Новое письмо",
    false,
    true,
  );
  pg.classList.add("cpg");
  cwInit(pg);
  const T = pg.querySelector("#cto"),
    C = pg.querySelector("#ccc"),
    J = pg.querySelector("#csj"),
    X = pg.querySelector("#ctx"),
    B = pg.querySelector("#csend");
  const src = dr || o;
  T.value = src.to || "";
  C.value = src.cc || "";
  J.value = src.subj || "";
  let CT = [];
  const TC = chipField(T, () => CT),
    CC = chipField(C, () => CT);
  X.innerHTML = src.html && /\S/.test(src.html) ? edClean(src.html) : txt2html(src.text || "");
  // Поле текста — по высоте написанного, подпись сразу под ним: нажатие на пустое место ниже тоже ставит курсор в текст
  pg.querySelector(".cmb").addEventListener("mousedown", (ev) => {
    if (ev.target !== ev.currentTarget) return;
    ev.preventDefault();
    X.focus();
    const s = window.getSelection();
    if (s) {
      s.selectAllChildren(X);
      s.collapseToEnd();
    }
  });
  const rich = () => /<(b|strong|i|em|u|s|ul|ol|blockquote|a|h[1-3])\b/i.test(X.innerHTML);
  const edHtml = () => edClean(X.innerHTML),
    edText = () => edToText(X.innerHTML);
  const emp = () => X.classList.toggle("emp", !X.textContent.trim() && !X.querySelector("li,blockquote"));
  emp();
  const showCc = () => {
    pg.querySelector("#ccw").hidden = false;
    pg.querySelector("#ccb").hidden = true;
  };
  if (C.value) showCc();
  pg.querySelector("#ccb").onclick = () => {
    showCc();
    C.focus();
  };
  // Вложения: кнопка, перетаскивание файлов на письмо, вставка картинки из буфера
  const FILES = (o.files || []).map((x) => Object.assign({}, x));
  const fl = pg.querySelector("#cfl");
  const fdraw = (one) => {
    if (one && one.el) {
      const b = one.el.querySelector("i"),
        sm = one.el.querySelector("small");
      if (b) b.style.width = (one.p || 0) + "%";
      if (sm) sm.textContent = "загрузка " + (one.p || 0) + "%";
      return;
    }
    fl.innerHTML = FILES.map(
      (x, i) =>
        '<div class="cfile' +
        (x.st === "err" ? " bad" : "") +
        '" data-fi="' +
        i +
        '">' +
        (x.th ? '<img alt="" src="' + x.th + '">' : '<span class="tic">' + ic("clip") + "</span>") +
        '<span class="t"><b>' +
        e(x.name) +
        "</b><small>" +
        (x.st === "up" ? "загрузка " + (x.p || 0) + "%" : x.st === "err" ? e(x.err || "не загрузился") : fmtB(x.size) + (x.big ? " · ссылкой до " + bigDay(x.exp) : "")) +
        "</small></span>" +
        '<button type="button" class="ib" data-fx="' +
        i +
        '" aria-label="Убрать" title="Убрать">' +
        ic("x") +
        "</button>" +
        (x.st === "up" ? '<i style="width:' + (x.p || 0) + '%"></i>' : "") +
        "</div>",
    ).join("");
    fl.querySelectorAll(".cfile").forEach((el) => {
      FILES[+el.dataset.fi].el = el;
    });
    fl.querySelectorAll("[data-fx]").forEach(
      (b) =>
        (b.onclick = () => {
          const x = FILES.splice(+b.dataset.fx, 1)[0];
          if (x && x.xhr && x.st === "up") x.xhr.abort();
          if (x && x.big && x.st === "ok") {
            bigOut(X, x.big);
            emp();
            save();
            call0("mybig", { op: "del", id: x.big }).catch(() => null);
          }
          hap("s");
          fdraw();
        }),
    );
  };
  // Не помещается в письмо — уходит ссылкой: предел и срок знает сервер
  const addBig = async (f) => {
    const nm = f.name || "файл";
    let c;
    try {
      c = await bigInfo();
    } catch (x) {
      return fail(x);
    }
    if (!c.mb) return toast("Большие файлы выключил администратор — отправьте частями", true);
    if (f.size > c.mb * 1048576) return toast("Файл «" + nm + "» больше " + c.mb + " МБ — это предел сервера", true);
    const it = { name: nm, size: f.size, type: f.type, st: "up", p: 0, big: true };
    it.done = () => {
      if (!FILES.includes(it)) return call0("mybig", { op: "del", id: it.big }).catch(() => null);
      bigLine(X, it);
      emp();
      save();
    };
    FILES.push(it);
    upFile(f, it, fdraw);
    fdraw();
    toast("Файл «" + nm + "» уйдёт ссылкой на " + c.days + " дней");
  };
  const addFiles = (list) => {
    for (const f of list) {
      if (FILES.length >= 10) {
        toast("Не больше 10 файлов в одном письме", true);
        break;
      }
      const tot = FILES.reduce((a, x) => a + (x.big ? 0 : x.size || 0), 0) + f.size;
      if (!f.size) {
        toast("Файл «" + (f.name || "") + "» пустой", true);
        continue;
      }
      if (tot > MAXATT) {
        addBig(f);
        continue;
      }
      const it = { name: f.name || "картинка.png", size: f.size, type: f.type, st: "up", p: 0 };
      if (/^image\//.test(f.type) && window.URL) it.th = URL.createObjectURL(f);
      FILES.push(it);
      upFile(f, it, fdraw);
    }
    fdraw();
    hap("s");
  };
  fdraw();
  const fi = pg.querySelector("#cfi");
  fi.onchange = () => {
    addFiles([...fi.files]);
    fi.value = "";
  };
  const card = pg.querySelector(".cmp");
  card.addEventListener("dragover", (ev) => {
    if ([...ev.dataTransfer.types].includes("Files")) {
      ev.preventDefault();
      card.classList.add("drop");
    }
  });
  card.addEventListener("dragleave", (ev) => {
    if (!card.contains(ev.relatedTarget)) card.classList.remove("drop");
  });
  card.addEventListener("drop", (ev) => {
    card.classList.remove("drop");
    if (ev.dataTransfer.files && ev.dataTransfer.files.length) {
      ev.preventDefault();
      addFiles([...ev.dataTransfer.files]);
    }
  });
  X.addEventListener("paste", (ev) => {
    const cd = ev.clipboardData;
    if (!cd) return;
    const fs = [...(cd.files || [])];
    if (fs.length) {
      ev.preventDefault();
      addFiles(fs);
      return;
    }
    const h = cd.getData("text/html");
    if (h) {
      ev.preventDefault();
      document.execCommand("insertHTML", false, edClean(h));
    }
  });
  // Панель оформления
  const bar = pg.querySelector("#cbar");
  const upd = () =>
    bar.querySelectorAll("[data-cmd]").forEach((b) => {
      const c = b.dataset.cmd;
      let on = false;
      try {
        on = ["bold", "italic", "underline", "insertUnorderedList", "insertOrderedList"].includes(c) && document.queryCommandState(c);
      } catch (x) {
        on = false;
      }
      b.classList.toggle("on", on);
    });
  bar.querySelectorAll("[data-cmd]").forEach((b) => {
    b.onmousedown = (ev) => ev.preventDefault();
    b.onclick = async () => {
      const c = b.dataset.cmd;
      if (c === "attach") return fi.click();
      X.focus();
      if (c === "quote") {
        let inQ = false;
        try {
          inQ = /blockquote/i.test(document.queryCommandValue("formatBlock"));
        } catch (x) {
          inQ = false;
        }
        document.execCommand("formatBlock", false, inQ ? "div" : "blockquote");
      } else if (c === "link") {
        const sel = window.getSelection(),
          rng = sel && sel.rangeCount ? sel.getRangeAt(0).cloneRange() : null;
        const u = await askText("Ссылка", "Адрес страницы", "https://", "Вставить");
        if (!u || u === "https://") return;
        X.focus();
        if (rng) {
          sel.removeAllRanges();
          sel.addRange(rng);
        }
        const href = /^(https?:|mailto:)/i.test(u) ? u : "https://" + u;
        if (rng && !rng.collapsed) document.execCommand("createLink", false, href);
        else document.execCommand("insertHTML", false, '<a href="' + e(href) + '">' + e(href) + "</a>");
      } else document.execCommand(c, false, null);
      hap("s");
      emp();
      save();
      upd();
    };
  });
  X.addEventListener("keyup", upd);
  X.addEventListener("mouseup", upd);
  let tm = 0;
  const okFiles = () => FILES.filter((x) => x.st === "ok" && !x.big);
  const cur = () => JSON.stringify({ to: T.value, cc: C.value, subj: J.value, html: X.innerHTML, f: okFiles().map((x) => x.f) });
  const save = () => {
    if (!plain) return;
    clearTimeout(tm);
    tm = setTimeout(() => {
      try {
        localStorage.setItem(DK, JSON.stringify({ to: T.value, cc: C.value, subj: J.value, html: X.innerHTML, did: did }));
      } catch (x) {
        /* нет места */
      }
    }, 400);
  };
  X.addEventListener("input", () => {
    emp();
    save();
  });
  for (const i of [T, C, J]) i.addEventListener("input", save);
  setTimeout(() => {
    if (!T.value) return T.focus();
    X.focus();
    try {
      const r = document.createRange();
      r.setStart(X, 0);
      r.collapse(true);
      const s = window.getSelection();
      s.removeAllRanges();
      s.addRange(r);
    } catch (x) {
      /* старый браузер */
    }
    X.scrollTop = 0;
  }, 320);
  if (dr && (dr.to || dr.text || dr.html)) toast("Черновик восстановлен");
  const init = cur();
  srvAt = o.did ? init : "";
  const draftArgs = () =>
    Object.assign(
      { to: T.value, cc: C.value, subj: J.value, text: edText(), html: rich() ? edHtml() : "", did: did, fwd: o.fwd || "", up: okFiles().map((x) => ({ f: x.f })) },
      FROM ? { acc: FROM } : FA ? { fa: FA } : {},
    );
  // Закрыли, не отправив: черновик — в папку «Черновики» (с вложениями), чтобы продолжить с любого устройства
  pg.onclose = () => {
    if (sent) return;
    const v = cur(),
      has = /\S/.test(J.value + X.textContent) || okFiles().length;
    if (!has || v === srvAt || v === init) return;
    call0("mydraft", draftArgs())
      .then((r) => {
        did = r.id;
        srvAt = v;
        if (plain)
          try {
            localStorage.setItem(DK, JSON.stringify({ to: T.value, cc: C.value, subj: J.value, html: X.innerHTML, did: did }));
          } catch (x) {
            /* нет места */
          }
        toast("Сохранено в «Черновики»");
      })
      .catch(() => toast("Черновик сохранён только на этом устройстве"));
  };
  // Подсказки адресов и подпись — с сервера, не задерживая открытие
  let SIG = "",
    SHL = [],
    AL = [],
    FA = o.fa || "",
    FAU = false;
  // От кого: свой ящик или общий (sales@, info@). Ответ, пересылка и черновик — только из ящика исходного письма
  const lock = !!(o.re || o.fwd || o.did);
  const sigEdit = (ev) => {
    if (ev) ev.preventDefault();
    sigSheet(SIG, ME.name, myBox(), async (v) => {
      await call("mysig", { text: v });
      SIG = v;
      sigLine();
    });
  };
  const sigLine = () => {
    const el = pg.querySelector("#csig"),
      sg = pg.querySelector("#csgb");
    if (!el) return;
    // Варианты: свой адрес, его псевдонимы (тот же ящик) и общие ящики (только для нового письма)
    const al = FROM ? [] : AL,
      opts = [{ v: "", t: myBox() }].concat(
        al.map((x) => ({ v: "al:" + x, t: x + " · псевдоним" })),
        lock ? [] : SHL.map((x) => ({ v: x.a, t: x.a + (x.name ? " · " + x.name : "") })),
      );
    const cur = FROM || (FA ? "al:" + FA : "");
    el.innerHTML =
      "<span>От</span>" +
      (opts.length > 1
        ? '<select id="cfr" aria-label="От кого">' + opts.map((x) => '<option value="' + e(x.v) + '"' + (x.v === cur ? " selected" : "") + ">" + e(x.t) + "</option>").join("") + "</select>"
        : "<b>" + e(FROM || FA || myBox()) + "</b>");
    // Подпись — бледным блоком под текстом: так видно, как письмо уйдёт
    sg.hidden = !!FROM;
    sg.classList.toggle("none", !SIG);
    sg.innerHTML =
      !FROM && SIG
        ? '<span class="csgl">--</span><div>' + e(SIG).replace(/\n/g, "<br>") + '</div><button type="button" class="lnk" id="csge2">изменить</button>'
        : !FROM
          ? '<button type="button" class="lnk" id="csge">+ подпись</button>'
          : "";
    const fr = el.querySelector("#cfr");
    if (fr)
      fr.onchange = () => {
        const v = fr.value;
        FAU = true;
        if (v.startsWith("al:")) {
          FROM = "";
          FA = v.slice(3);
        } else {
          FROM = v;
          FA = "";
        }
        hap("s");
        sigLine();
      };
    for (const k of ["#csge", "#csge2"]) {
      const b = pg.querySelector(k);
      if (b) b.onclick = sigEdit;
    }
  };
  call("mycontacts")
    .then((r) => {
      CT = r.list || [];
      SIG = r.sig || "";
      sigLine();
      TC.draw();
      CC.draw();
    })
    .catch(() => null);
  if (!(lock && FROM))
    call0("myshared")
      .then((r) => {
        SHL = lock ? [] : r.list || [];
        AL = (r.al || []).map((x) => String(x).toLowerCase());
        if (!FA && !FAU && o.rcv) FA = AL.find((x) => o.rcv.includes(x)) || "";
        if (FA && !AL.includes(FA)) FA = "";
        if (SHL.length || AL.length) sigLine();
      })
      .catch(() => null);
  // Отменили отправку или она не удалась — письмо открывается снова, со всем написанным
  const reopen = () =>
    compose(
      Object.assign({}, o, {
        keep: true,
        acc: FROM,
        fa: FA,
        to: T.value,
        cc: C.value,
        subj: J.value,
        html: X.innerHTML,
        text: "",
        did: did,
        files: FILES.filter((x) => x.st === "ok").map((x) => ({ name: x.name, size: x.size, type: x.type, st: "ok", f: x.f, th: x.th, big: x.big, exp: x.exp })),
      }),
    );
  const send = async (at) => {
    TC.commit();
    CC.commit();
    const bad = TC.bad() || CC.bad();
    if (bad) {
      toast("Проверьте адрес: " + bad.e, true);
      hap("n", "error");
      return (TC.bad() ? T : C).focus();
    }
    if (!T.value.trim() && !C.value.trim()) {
      toast("Укажите, кому отправить", true);
      return T.focus();
    }
    if (FILES.some((x) => x.st === "up")) return toast("Подождите, вложения ещё загружаются", true);
    if (FILES.some((x) => x.st === "err")) return toast("Уберите вложения, которые не загрузились", true);
    if (!J.value.trim() && !(await ask(at ? "Запланировать письмо без темы?" : "Отправить письмо без темы?"))) return;
    if (!FILES.length && !o.natt && attMiss(edText()) && !(await ask("Отправить без вложения? В письме говорится о файле, но он не прикреплён."))) return;
    const a = Object.assign(
      { to: T.value, cc: C.value, subj: J.value, text: edText(), html: rich() ? edHtml() : "", re: o.re || "", fwd: o.fwd || "", did: did, up: okFiles().map((x) => ({ f: x.f })) },
      at ? { at: at } : {},
      FROM ? { acc: FROM } : FA ? { fa: FA } : {},
    );
    if (at) {
      B.disabled = true;
      L.disabled = true;
      try {
        const r = await call("mysend", a);
        sent = true;
        if (plain)
          try {
            localStorage.removeItem(DK);
          } catch (x) {
            /* нет хранилища */
          }
        clearTimeout(tm);
        pg.close();
        hap("n", "success");
        toast("Письмо уйдёт " + whenTxt(r.at * 1000) + " · список — в «Почте»");
      } catch (x) {
        fail(x);
        B.disabled = false;
        L.disabled = false;
      }
      return;
    }
    // «Отменить» ещё 5 секунд: письмо уходит после того, как подсказка исчезнет
    sent = true;
    clearTimeout(tm);
    pg.close();
    let done = false;
    const go = async () => {
      if (done) return;
      done = true;
      PEND.delete(go);
      try {
        const r = await call("mysend", a);
        if (plain)
          try {
            localStorage.removeItem(DK);
          } catch (x) {
            /* нет хранилища */
          }
        sendFx();
        hap("n", "success");
        toast(r.message || "Письмо отправлено");
        if (TAB === "my") vMy();
      } catch (x) {
        fail(x);
        reopen();
      }
    };
    go.args = a;
    go.cancel = () => {
      done = true;
      PEND.delete(go);
    };
    PEND.add(go);
    const t = setTimeout(go, 5300);
    hap("s");
    toast("Письмо уходит…", false, async () => {
      if (done) throw new Error("Письмо уже отправлено");
      done = true;
      PEND.delete(go);
      clearTimeout(t);
      reopen();
    });
  };
  const L = pg.querySelector("#clat");
  B.onclick = () => send(0);
  L.onclick = () => laterSheet((ts) => send(Math.floor(ts / 1000)));
}
// Отчёт за месяц — тот же, что 1-го числа приходит в MAX; стрелками — другие месяцы
async function reportSheet(m) {
  let r;
  try {
    r = await call("adm_report", m ? { m: m } : {});
  } catch (x) {
    return fail(x);
  }
  const sh = (d) => {
    const x = new Date(r.m + "-15");
    x.setMonth(x.getMonth() + d);
    return x.getFullYear() + "-" + String(x.getMonth() + 1).padStart(2, "0");
  };
  const nx = sh(1);
  const s = sheet(
    '<div class="rph"><button class="sec ib" id="rpp" aria-label="Раньше">' +
      ic("chev", "back") +
      "</button><b>" +
      MON[Number(r.m.slice(5)) - 1] +
      " " +
      r.m.slice(0, 4) +
      '</b><button class="sec ib" id="rpn" aria-label="Позже"' +
      (nx > r.cur ? " disabled" : "") +
      ">" +
      ic("chev") +
      '</button></div><div class="rpt">' +
      botHtml(
        String(r.text || "")
          .split("\n")
          .slice(2)
          .join("\n"),
      ) +
      "</div>",
  );
  s.querySelector("#rpp").onclick = () => {
    s.close();
    reportSheet(sh(-1));
  };
  s.querySelector("#rpn").onclick = () => {
    s.close();
    reportSheet(nx);
  };
}
// Правила для входящих: «если отправитель или тема содержит … — в папку, прочитанным, важным, в корзину»
const RACT = { block: "в «Спам» (заблокирован)", move: "в папку", read: "отметить прочитанным", flag: "отметить важным", trash: "в корзину", other: "своё действие" };
