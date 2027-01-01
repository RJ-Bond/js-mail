// o: {fid — папка, reload — перечитать список, into — правая колонка (широкий экран)}
function bindMails(root, onGone, role, o) {
  o = o || {};
  const inbox = role === "inbox";
  root.querySelectorAll("[data-mid]").forEach((r) => {
    if (!r.dataset.mid || r.dataset.bd) return;
    r.dataset.bd = "1";
    const hk = {
      flag: (on) => {
        const ms = r.querySelector(".ms"),
          f = ms && ms.querySelector(".mfl");
        if (on && ms && !f) ms.insertAdjacentHTML("afterbegin", '<span class="mfl" title="Важное">' + ic("star") + "</span>");
        if (!on && f) f.remove();
      },
      seen: () => {
        if (r.classList.contains("new")) {
          r.classList.remove("new");
          if (o.seen) o.seen(-1);
          else if (inbox && !PREVIEW) setUnread(UNREAD - 1);
        }
      },
      unread: () => {
        if (!r.classList.contains("new")) {
          r.classList.add("new");
          if (o.seen) o.seen(1);
          else if (inbox && !PREVIEW) setUnread(UNREAD + 1);
        }
      },
      gone: () => {
        if (o.into && o.into.dataset.mid === r.dataset.mid && o.into.close) o.into.close();
        rowOut(r, onGone);
      },
      fid: o.fid || "",
      reload: o.reload || null,
      into: o.into || null,
      closed: () => r.classList.remove("sel"),
      pick: o.sel ? () => o.sel.toggle(r) : null,
      // Соседнее письмо в списке: d = 1 — ниже, -1 — выше
      sib: (d) => {
        let x = r;
        do {
          x = d > 0 ? x.nextElementSibling : x.previousElementSibling;
        } while (x && !(x.classList.contains("ml") && x.dataset.mid));
        return x && x.isConnected ? x : null;
      },
    };
    // Перетащить на папку (компьютер): выбранные письма или это одно
    if (o.drag) {
      r.draggable = true;
      r.addEventListener("dragstart", (ev) => {
        clearTimeout(tm);
        const ids = o.sel && o.sel.has(r.dataset.mid) ? o.sel.ids() : [r.dataset.mid];
        ev.dataTransfer.setData("text/x-jsm-mails", JSON.stringify(ids));
        ev.dataTransfer.effectAllowed = "move";
        const g = document.createElement("div");
        g.className = "dragc";
        g.textContent = ids.length > 1 ? ids.length + " " + plural(ids.length, "письмо", "письма", "писем") : (r.querySelector(".ms") || r).textContent.slice(0, 60);
        document.body.appendChild(g);
        try {
          ev.dataTransfer.setDragImage(g, 12, 12);
        } catch (x) {
          /* старый браузер */
        }
        setTimeout(() => g.remove(), 0);
        r.classList.add("drg");
      });
      r.addEventListener("dragend", () => r.classList.remove("drg"));
    }
    // Долгое нажатие (или правая кнопка мыши) — меню действий
    let tm = 0,
      sx = 0,
      sy = 0,
      lp = false;
    const menu = () => {
      lp = true;
      hap("i", "medium");
      r.classList.add("lp");
      setTimeout(() => r.classList.remove("lp"), 260);
      mailMenu(r, role || "", hk);
    };
    // Телефон: долгое нажатие выбирает письмо (панель действий сверху), меню — у мыши правой кнопкой
    const hold = (ev) => {
      if (ev && ev.pointerType !== "mouse" && o.sel && !PREVIEW) {
        lp = true;
        hap("i", "medium");
        o.sel.toggle(r);
        return;
      }
      menu();
    };
    let pt = "";
    r.addEventListener("pointerdown", (ev) => {
      lp = false;
      pt = ev.pointerType;
      sx = ev.clientX;
      sy = ev.clientY;
      clearTimeout(tm);
      tm = setTimeout(() => hold(ev), 480);
    });
    r.addEventListener("pointermove", (ev) => {
      if (Math.abs(ev.clientX - sx) > 8 || Math.abs(ev.clientY - sy) > 8) clearTimeout(tm);
    });
    for (const t of ["pointerup", "pointercancel", "pointerleave"]) r.addEventListener(t, () => clearTimeout(tm));
    r.addEventListener("contextmenu", (ev) => {
      ev.preventDefault();
      clearTimeout(tm);
      if (!lp) hold({ pointerType: pt || "mouse" });
    });
    if ("ontouchstart" in window && !PREVIEW) mailSwipe(r, role || "", hk);
    r.onclick = (ev) => {
      if (lp) {
        lp = false;
        return;
      }
      if (r.dataset.sw) return;
      // Выбор: нажатие на аватар, Ctrl/⌘ или Shift — или уже что-то выбрано
      if (o.sel && !PREVIEW && (o.sel.active() || ev.ctrlKey || ev.metaKey || ev.shiftKey || (ev.target.closest && ev.target.closest(".avw")))) {
        o.sel.toggle(r, ev);
        return;
      }
      if (o.into) {
        root.querySelectorAll(".ml.sel").forEach((x) => x.classList.remove("sel"));
        r.classList.add("sel");
      }
      mailPage(r.dataset.mid, hk);
    };
  });
}
function mailMenu(r, role, hk) {
  if (PREVIEW) return toast(NOPV, true);
  const isNew = r.classList.contains("new");
  const sj = r.querySelector(".ms"),
    fr = r.querySelector(".mf span");
  const X = (MACT[role] || MACT[""]).filter((a) => a[0] !== "unread" && a[0] !== "edit");
  // Обычные действия, через черту — опасные: спам, блокировка, удаление (всегда последним)
  const it = [["open", "eye", "Открыть"]]
    .concat(role === "junk" || role === "trash" ? [] : [[isNew ? "read" : "unread", "mail", isNew ? "Прочитанным" : "Непрочитанным"]])
    .concat(["junk", "trash", "drafts"].includes(role) ? [] : [r.querySelector(".mfl") ? ["unflag", "star", "Снять отметку"] : ["flag", "star", "Важное"]])
    .concat(["", "inbox", "archive"].includes(role) ? [["snooze", "clock", "Напомнить позже"]] : [])
    .concat(["junk", "trash", "drafts"].includes(role) ? [] : [["move", "folder", "В папку…"]])
    .concat(X.filter((a) => a[0] !== "spam" && a[0] !== "del"))
    .concat(hk.pick ? [["pick", "sel", "Выбрать"]] : []);
  const dz = X.filter((a) => a[0] === "spam")
    .concat(r.dataset.fe && !["sent", "drafts"].includes(role) ? [["block", "ban", "Заблокировать отправителя"]] : [])
    .concat(X.filter((a) => a[0] === "del"));
  const row = (x) => mItem("mo", x[0], x[1], x[2], x[0], x[0] === "del" ? "dng" : "");
  const m = menuSheet(
    '<div class="mmh"><b>' + e(fr ? fr.textContent : "") + '</b><div class="muted">' + e(sj ? sj.textContent : "") + '</div></div><div class="mmenu">' + it.map(row).join("") + (dz.length ? "<hr>" : "") + dz.map(row).join("") + "</div>",
  );
  // Видно, к какому письму относится меню
  r.classList.add("mctx");
  m.after = () => r.classList.remove("mctx");
  if (!m.classList.contains("pop")) m.onclose = m.after;
  m.querySelectorAll("[data-mo]").forEach(
    (b) =>
      (b.onclick = async () => {
        const op = b.dataset.mo;
        m.close();
        if (op === "open") return mailPage(r.dataset.mid, hk);
        if (op === "pick") return hk.pick();
        if (op === "snooze") return snoozeAsk([r.dataset.mid], () => hk.gone());
        if (op === "block")
          return blockSender(r.dataset.fe, () => {
            if (role !== "junk") mailAct(r, "spam", role, hk);
          });
        if (op === "move") return moveSheet(r.dataset.mid, () => hk.gone());
        if (op === "flag" || op === "unflag") {
          try {
            await call("mymailact", { id: r.dataset.mid, op: op });
            hk.flag(op === "flag");
            hap("s");
          } catch (x) {
            fail(x);
          }
          return;
        }
        return mailAct(r, op, role, hk);
      }),
  );
}
// Текст письма в редакторе: только безопасная разметка (жирный, курсив, списки, цитаты, ссылки)
const ED_OK = new Set(["B", "STRONG", "I", "EM", "U", "S", "STRIKE", "BR", "P", "DIV", "SPAN", "UL", "OL", "LI", "A", "BLOCKQUOTE", "H1", "H2", "H3", "PRE", "CODE"]);
function edClean(html) {
  const d = new DOMParser().parseFromString(String(html || ""), "text/html");
  d.querySelectorAll("script,style,head,title,meta,link,iframe,frame,object,embed,form,input,button,textarea,select,img,svg,video,audio,template,noscript").forEach((x) => x.remove());
  const walk = (n) =>
    [...n.children].forEach((c) => {
      walk(c);
      if (!ED_OK.has(c.tagName)) {
        c.replaceWith(...c.childNodes);
        return;
      }
      for (const at of [...c.attributes]) if (!(c.tagName === "A" && at.name === "href" && /^(https?:|mailto:)/i.test(at.value.trim()))) c.removeAttribute(at.name);
    });
  walk(d.body);
  return d.body.innerHTML;
}
// Тот же текст без разметки — для почтовых программ, которые HTML не показывают
function edToText(html) {
  const d = new DOMParser().parseFromString(String(html || ""), "text/html");
  d.querySelectorAll("li").forEach((li) => {
    const ol = li.parentElement && li.parentElement.tagName === "OL";
    li.insertBefore(d.createTextNode(ol ? [...li.parentElement.children].indexOf(li) + 1 + ". " : "• "), li.firstChild);
  });
  d.querySelectorAll("a[href]").forEach((a) => {
    const h = a.getAttribute("href");
    if (h && a.textContent.trim() !== h.replace(/^mailto:/i, "")) a.appendChild(d.createTextNode(" (" + h + ")"));
  });
  [...d.querySelectorAll("blockquote")].reverse().forEach((q) => {
    const p = d.createElement("div");
    p.textContent = html2text(q.innerHTML)
      .split("\n")
      .map((l) => "> " + l)
      .join("\n");
    q.replaceWith(p);
  });
  return html2text(d.body.innerHTML);
}
// Обычный текст → разметка редактора; строки с «>» — цитатой
function txt2html(t) {
  const out = [];
  let q = [];
  const flush = () => {
    if (q.length) {
      out.push("<blockquote>" + txt2html(q.join("\n")) + "</blockquote>");
      q = [];
    }
  };
  String(t || "")
    .split("\n")
    .forEach((l) => {
      if (/^>/.test(l)) q.push(l.replace(/^> ?/, ""));
      else {
        flush();
        out.push("<div>" + (l ? e(l) : "<br>") + "</div>");
      }
    });
  flush();
  return out.join("");
}
// Вложение с устройства: файл сразу уходит на сервер, письмо потом ссылается на него
function upFile(f, it, redraw) {
  const x = new XMLHttpRequest();
  it.xhr = x;
  x.open("POST", API.replace(/api$/, it.big ? "big" : "up"));
  x.setRequestHeader("X-Sid", SID || "");
  x.setRequestHeader("X-Name", encodeURIComponent(it.name));
  x.setRequestHeader("Content-Type", f.type || "application/octet-stream");
  x.upload.onprogress = (ev) => {
    if (ev.lengthComputable) {
      it.p = Math.round((ev.loaded * 100) / ev.total);
      redraw(it);
    }
  };
  x.onload = () => {
    let r = {};
    try {
      r = JSON.parse(x.responseText);
    } catch (y) {
      r = {};
    }
    if (x.status === 200 && (r.f || r.big)) {
      it.f = r.f || "";
      if (r.big) {
        it.big = r.big;
        it.exp = r.exp;
      }
      it.st = "ok";
      if (it.done) it.done();
    } else {
      it.st = "err";
      it.err = x.status === 401 ? "вход устарел — обновите страницу" : r.error || "не загрузился";
    }
    redraw();
  };
  x.onerror = () => {
    it.st = "err";
    it.err = "нет связи";
    redraw();
  };
  x.send(f);
}
const MAXATT = 26214400;
// Письма, которые ещё можно отменить: уйдут даже при закрытии страницы
const PEND = new Set();
window.addEventListener("pagehide", () =>
  PEND.forEach((g) => {
    if (beacon("mysend", g.args)) g.cancel();
  }),
);
