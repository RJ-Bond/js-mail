// Переключатель ящиков (мой и общие: info@, sales@) — с непрочитанными во «Входящих» каждого.
// Свои ящики под одним входом: привязка паролем второго ящика, переключение — в «Почте»
async function linkSheet(after, pre0) {
  let L = [];
  try {
    L = (await call("mylinks", { op: "list" })).list || [];
  } catch (x) {
    return fail(x);
  }
  const m = sheet(
    "<h3>" +
      ic("userp") +
      ' Мои другие ящики</h3><p class="muted">Например, рабочий и личный адрес на разных доменах. Привяжите второй ящик — и переключайтесь между ними в «Почте» без выхода: письма, ответы и «От кого» — из выбранного ящика.</p>' +
      '<div class="list" id="lnl"></div>' +
      '<div class="lbl">Привязать ящик</div><input id="lna" type="email" autocapitalize="off" autocomplete="off" spellcheck="false" placeholder="адрес, например ivan@example.org">' +
      '<div style="margin-top:8px">' +
      pwField("lnp", "пароль этого ящика", "current-password") +
      "</div>" +
      '<div class="btns"><button id="lnok">' +
      ic("plus") +
      'Привязать</button></div><p class="muted" style="font-size:12.5px">Пароль нужен один раз — подтвердить, что ящик ваш. Хранится только сама привязка.</p>',
  );
  pwBind(m);
  const draw = () => {
    m.querySelector("#lnl").innerHTML = L.length
      ? L.map(
          (x) =>
            '<div class="li" style="cursor:default">' +
            avatar(x.name || x.a, x.a) +
            '<div class="t"><div class="a">' +
            e(x.a) +
            '</div><div class="muted">' +
            e(x.name || "привязан") +
            '</div></div><button class="sec ib" data-lnd="' +
            e(x.a) +
            '" title="Отвязать" aria-label="Отвязать">' +
            ic("x") +
            "</button></div>",
        ).join("")
      : '<div class="muted" style="margin-bottom:4px">Пока только ' + e(myBox()) + ".</div>";
    m.querySelectorAll("[data-lnd]").forEach(
      (b) =>
        (b.onclick = async () => {
          if (!(await ask("Отвязать " + b.dataset.lnd + "? Сам ящик и письма останутся, он просто пропадёт из переключателя."))) return;
          try {
            const r = await call("mylinks", { op: "del", addr: b.dataset.lnd });
            L = r.list || [];
            toast(r.message);
            draw();
            if (after) after();
          } catch (x) {
            fail(x);
          }
        }),
    );
  };
  draw();
  const A = m.querySelector("#lna"),
    P = m.querySelector("#lnp"),
    B = m.querySelector("#lnok");
  const go1 = async () => {
    const a = A.value.trim().toLowerCase();
    if (!/^[^@\s]+@[^@\s]+\.[a-z]{2,}$/.test(a)) {
      toast("Впишите адрес ящика", true);
      return A.focus();
    }
    if (!P.value) {
      toast("Впишите пароль этого ящика", true);
      return P.focus();
    }
    B.disabled = true;
    try {
      const r = await call("mylinks", { op: "add", addr: a, pass: P.value });
      L = r.list || [];
      A.value = "";
      P.value = "";
      hap("n", "success");
      toast(r.message);
      draw();
      if (after) after();
    } catch (x) {
      fail(x);
      P.select();
    } finally {
      B.disabled = false;
    }
  };
  B.onclick = go1;
  A.addEventListener("keydown", (ev) => {
    if (ev.key === "Enter") {
      ev.preventDefault();
      P.focus();
    }
  });
  P.addEventListener("keydown", (ev) => {
    if (ev.key === "Enter") {
      ev.preventDefault();
      go1();
    }
  });
  if (pre0) {
    A.value = pre0;
    setTimeout(() => P.focus(), 250);
  } else setTimeout(() => A.focus(), 250);
}
// Меню «кто я»: по нажатию на своё имя внизу меню (компьютер) или на аватар в шапке (телефон)
function acctMenu() {
  if (PREVIEW || !ME) return;
  const nm = ME.name || ME.box || "Администратор",
    ph = (ME.prof && ME.prof.photo) || ME.mph || "";
  const s = menuSheet(
    '<div class="acmh">' +
      avatar(nm, ME.box || "", ph, ME.prof && ME.prof.avc) +
      '<div class="t"><b>' +
      e(nm) +
      "</b><small>" +
      e(ME.box || (ME.role === "admin" ? "администратор" : "")) +
      "</small></div></div>" +
      (ME.box ? '<div class="lbl">Мои ящики</div><div class="mmenu accl" id="acml"><button disabled>' + ic("refresh", "spin") + "<span>Загружаю…</span></button></div>" : "") +
      '<div class="mmenu">' +
      (ME.box ? '<button data-am="prof">' + ic("user") + "Профиль</button>" : "") +
      (ME.role === "admin" && ME.box ? '<button data-am="mode">' + ic(admMode() ? "mail" : "shield") + (admMode() ? "Моя почта" : "Админка") + "</button>" : "") +
      (ME.web ? '<button data-am="out" class="dng">' + ic("logout") + "Выйти</button>" : "") +
      "</div>",
  );
  s.querySelectorAll("[data-am]").forEach(
    (b) =>
      (b.onclick = () => {
        s.close();
        const k = b.dataset.am;
        if (k === "prof") {
          if (admMode()) setMode("");
          go("prof");
        } else if (k === "mode") setMode(admMode() ? "" : "adm");
        else webLogout();
      }),
  );
  if (!ME.box) return;
  call0("mylinks")
    .then(async (r) => {
      const L = [{ a: "", name: "" }].concat(r.list || []),
        cnt = {};
      await Promise.all(
        L.map((x) =>
          call0("myfolders", { acc: x.a || myBox() })
            .then((f) => {
              const ib = (f.folders || []).find((y) => y.role === "inbox");
              cnt[x.a] = ib ? ib.unread || 0 : 0;
            })
            .catch(() => null),
        ),
      );
      const el = s.querySelector("#acml");
      if (!el) return;
      el.innerHTML =
        L.map(
          (x) =>
            '<button data-aa="' +
            e(x.a) +
            '">' +
            avatar(x.a ? x.name || x.a : nm, x.a || myBox(), x.a ? "" : ph) +
            '<span class="t"><b>' +
            e(x.a || myBox()) +
            "</b><small>" +
            (x.a ? "привязан" : "основной") +
            "</small></span>" +
            (cnt[x.a] ? '<span class="cnt">' + cnt[x.a] + "</span>" : "") +
            "</button>",
        ).join("") +
        '<button data-aa="@add" class="mut">' +
        ic("plus") +
        '<span class="t"><b>Добавить ящик</b><small>свой адрес на другом домене</small></span></button>';
      el.querySelectorAll("[data-aa]").forEach(
        (b) =>
          (b.onclick = () => {
            s.close();
            hap("s");
            const a = b.dataset.aa;
            if (a === "@add")
              return linkSheet(() => {
                MYB.p = null;
              });
            if (admMode()) setMode("");
            accSet(a);
            hdrAcc();
            if (TAB === "my") vMy().catch(() => null);
            mailsPage("", a);
          }),
      );
    })
    .catch(() => {
      const el = s.querySelector("#acml");
      if (el) el.innerHTML = '<button data-aa="@add">' + ic("plus") + "Добавить ящик</button>";
      const b = s.querySelector("[data-aa]");
      if (b)
        b.onclick = () => {
          s.close();
          linkSheet();
        };
    });
}
// Подсказка на «Мой ящик»: у этого человека есть ещё ящик (то же имя; у администратора — то же имя до «@» на другом домене)
function linkSug(host) {
  if (!host || PREVIEW) return;
  myBoxes()
    .then((r) => {
      const no = PREF.lnx || [],
        a = (r.sug || []).find((x) => !no.includes(x));
      if (!a || !host.isConnected || host.querySelector(".lsg")) return;
      host.insertAdjacentHTML(
        "afterbegin",
        '<div class="card lsg"><span class="tic">' +
          ic("userp") +
          '</span><div class="t"><b>' +
          (r.adm ? "Это тоже ваш ящик? " : "У вас есть ещё ящик ") +
          e(a) +
          '</b><span class="muted">' +
          (r.adm ? "Привяжите в одно нажатие, без пароля — и переключайтесь между ящиками здесь и в «Почте»" : "Привяжите — и переключайтесь между ящиками без выхода") +
          "</span></div>" +
          '<div class="btns"><button id="lsgy">' +
          ic("plus") +
          'Привязать</button><button class="sec" id="lsgn">Не надо</button></div></div>',
      );
      const c = host.querySelector(".lsg"),
        done = () => {
          c.remove();
          MYB.p = null;
          hdrAcc();
          if (TAB === "my") vMy().catch(() => null);
        };
      c.querySelector("#lsgy").onclick = async (ev) => {
        if (!r.adm) return linkSheet(done, a);
        ev.currentTarget.disabled = true;
        try {
          const z = await call("adm_mb", { addr: a, op: "link" });
          hap("n", "success");
          toast(z.message);
          done();
        } catch (x) {
          fail(x);
          ev.currentTarget.disabled = false;
        }
      };
      c.querySelector("#lsgn").onclick = () => {
        PREF.lnx = no.concat(a).slice(-20);
        savePrefs();
        c.remove();
        hap("s");
      };
    })
    .catch(() => null);
}
// Компьютер: кнопка над «Написать»; телефон: список ящиков в шторке папок (cb отдаёт его странице)
function accBar(m, acc0, cb) {
  if (PREVIEW) return;
  const mk = (r) => [{ a: "", name: "" }].concat((r && r.list) || []);
  // Кнопка — сразу, с прошлого раза: раньше она вставала над «Написать» последней и сдвигала всю колонку
  const c0 = BC.of("myshared"),
    l0 = mk(c0);
  if (!c0 && acc0) l0.push({ a: acc0, name: "", own: MYACC === acc0 });
  accDraw(m, acc0, l0, BC.of("accnt") || {}, c0 ? cb : null);
  call0("myshared")
    .then(async (r) => {
      BC.put("myshared", null, r);
      const all = mk(r),
        cnt = {};
      await Promise.all(
        all.slice(0, 8).map((x) =>
          call0("myfolders", { acc: x.a || myBox() })
            .then((f) => {
              const ib = (f.folders || []).find((y) => y.role === "inbox");
              cnt[x.a] = ib ? ib.unread || 0 : 0;
            })
            .catch(() => null),
        ),
      );
      if (!m.isConnected) return;
      BC.put("accnt", null, cnt);
      accDraw(m, acc0, all, cnt, cb);
    })
    .catch(() => null);
}
// Кнопка ящика видна всегда: в её меню — «Привязать ещё ящик», даже если ящик пока один
function accDraw(m, acc0, all, cnt, cb) {
  if (cb) cb(all, cnt);
  if (acc0) {
    const t = m.querySelector(".pghd b"),
      x = all.find((y) => y.a === acc0);
    if (t) t.textContent = (x && x.own ? "Ящик " : "Общий ящик ") + acc0;
  }
  const host = m.querySelector(".m3f");
  if (!host) return;
  const c = all.find((x) => x.a === acc0) || all[0],
    other = all.filter((x) => x.a !== acc0).reduce((s, x) => s + (cnt[x.a] || 0), 0);
  const d = document.createElement("button");
  d.className = "accd";
  d.type = "button";
  d.setAttribute("aria-haspopup", "dialog");
  d.innerHTML =
    avatar(c.name || c.a || ME.name, c.a || myBox()) +
    '<span class="t"><b>' +
    e(c.a ? (c.own ? c.a.split("@")[1] : c.name || c.a.split("@")[0]) : all.some((y) => y.own) ? myBox().split("@")[1] || "Мой ящик" : "Мой ящик") +
    "</b><small>" +
    e(c.a || myBox()) +
    "</small></span>" +
    (other ? '<span class="cnt" title="Непрочитанные в других ящиках">+' + other + "</span>" : "") +
    ic("chev", "dn");
  d.onclick = () => {
    const s = menuSheet(
      "<h3>" +
        ic("userp") +
        ' Ящики</h3><div class="mmenu accl">' +
        all
          .map(
            (x) =>
              '<button data-acc="' +
              e(x.a) +
              '" class="' +
              (x.a === acc0 ? "on" : "") +
              '">' +
              avatar(x.name || x.a || ME.name, x.a || myBox()) +
              '<span class="t"><b>' +
              e(x.a ? x.name || x.a.split("@")[0] : "Мой ящик") +
              "</b><small>" +
              e(x.a || myBox()) +
              (x.own ? " · мой" : x.a ? " · общий" : "") +
              "</small></span>" +
              (cnt[x.a] ? '<span class="cnt">' + cnt[x.a] + "</span>" : "") +
              (x.a === acc0 ? ic("check") : "") +
              "</button>",
          )
          .join("") +
        '<button data-lnk="1">' +
        ic("plus") +
        '<span class="t"><b>Привязать ещё ящик</b><small>свой адрес на другом домене</small></span></button></div>',
    );
    s.querySelector("[data-lnk]").onclick = () => {
      s.close();
      linkSheet(() => {
        m.close(true);
        mailsPage("", acc0);
      });
    };
    s.querySelectorAll("[data-acc]").forEach(
      (b) =>
        (b.onclick = () => {
          s.close();
          if (b.dataset.acc === acc0) return;
          hap("s");
          // Свой ящик (не общий) — запоминается и для «Мой ящик»
          const t = all.find((y) => y.a === b.dataset.acc);
          if (!b.dataset.acc || (t && t.own)) {
            accSet(b.dataset.acc);
            hdrAcc();
          }
          m.close(true);
          mailsPage("", b.dataset.acc);
        }),
    );
  };
  const old = host.querySelector(".accd");
  if (old && old.innerHTML === d.innerHTML) {
    old.onclick = d.onclick;
    return;
  }
  if (old) old.replaceWith(d);
  else host.insertAdjacentElement("afterbegin", d);
}
// Найденные слова — подсветкой в строках писем
function hlRows(root, q) {
  const w = String(q || "")
    .trim()
    .split(/\s+/)
    .filter((x) => x.length > 1)
    .map((x) => x.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"));
  if (!w.length) return;
  const re = new RegExp("(" + w.join("|") + ")", "gi");
  root.querySelectorAll(".ml:not([data-hl])").forEach((r) => {
    r.dataset.hl = "1";
    r.querySelectorAll(".mf>span:first-child, .ms, .mp").forEach((el) => {
      const tw = document.createTreeWalker(el, NodeFilter.SHOW_TEXT),
        ns = [];
      while (tw.nextNode()) ns.push(tw.currentNode);
      ns.forEach((n) => {
        if (n.parentNode.closest(".tnb,.msz,.mfc,.dsn,.snz")) return;
        re.lastIndex = 0;
        if (!re.test(n.nodeValue)) return;
        const f = document.createElement("span");
        f.innerHTML = e(n.nodeValue).replace(re, "<mark>$1</mark>");
        n.replaceWith(...f.childNodes);
      });
    });
  });
}
