// ---------- Большие файлы: не помещаются в письмо (25 МБ) — загружаются на сервер, в письмо встаёт ссылка со сроком
const bigUrl = (id) => new URL(API.replace(/api$/, "d/" + id), location.href).href;
const bigDay = (ts) => new Date(ts * 1000).toLocaleDateString(LANG === "en" ? "en-GB" : "ru-RU", { day: "numeric", month: "long" });
const BIG = { p: null };
// Предел и срок — с сервера, один раз за открытие страницы
const bigInfo = () => (BIG.p = BIG.p || call0("mybig").catch((x) => ((BIG.p = null), Promise.reject(x))));
// Строка со ссылкой — в текст письма, перед цитатой: её видно сразу, она остаётся и в черновике
function bigLine(X, it) {
  const d = document.createElement("div"),
    a = document.createElement("a");
  a.href = bigUrl(it.big);
  a.textContent = it.name;
  d.append("📎 ", a, " — " + fmtB(it.size) + (LANG === "en" ? ", available until " : ", скачать до ") + bigDay(it.exp));
  if (!X.textContent.trim() && !X.children.length) X.innerHTML = "<div><br></div><div><br></div>";
  const q = [...X.children].find((c, i) => (c.tagName !== "BLOCKQUOTE" && /( пишет:|^-{6,} Пересланное письмо)/.test(c.textContent)) || (i > 0 && c.tagName === "BLOCKQUOTE"));
  X.insertBefore(d, q || null);
}
const bigOut = (X, id) =>
  X.querySelectorAll('a[href$="/d/' + id + '"]').forEach((a) => {
    const d = a.closest("div");
    (d && X.contains(d) && d !== X && d.querySelectorAll("a").length === 1 ? d : a).remove();
  });
// «Профиль» → «Файлы по ссылке»: что лежит на сервере, до какого числа и сколько раз скачали
async function bigSheet() {
  let r;
  try {
    r = await call("mybig");
  } catch (x) {
    return fail(x);
  }
  const m = sheet("<h3>" + ic("link") + ' Файлы по ссылке</h3><div id="bgl"></div>');
  const draw = () => {
    const L = r.list || [];
    m.querySelector("#bgl").innerHTML = L.length
      ? '<div class="list">' +
        L.map(
          (x) =>
            '<div class="li bgf" style="cursor:default"><span class="mth k' +
            (extK(x.n) || "x") +
            '"><b>' +
            e((extOf(x.n) || "файл").slice(0, 4).toUpperCase()) +
            '</b></span><div class="t"><div class="a">' +
            e(x.n) +
            '</div><div class="muted">' +
            fmtB(x.s) +
            " · до " +
            bigDay(x.exp) +
            (x.dl ? " · скачали " + x.dl + " " + plural(x.dl, "раз", "раза", "раз") : " · ещё не скачивали") +
            '</div></div><button class="sec ib" data-bc="' +
            x.id +
            '" title="Скопировать ссылку" aria-label="Скопировать ссылку">' +
            ic("copy") +
            '</button><button class="sec ib" data-bx="' +
            x.id +
            '" title="Удалить" aria-label="Удалить">' +
            ic("trash") +
            "</button></div>",
        ).join("") +
        "</div>"
      : empty("link", "Файлов по ссылке нет", r.mb ? "Прикрепите к письму файл больше 25 МБ — он уйдёт ссылкой на " + r.days + " дней." : "Администратор выключил большие файлы.");
    m.querySelectorAll("[data-bc]").forEach((b) => (b.onclick = () => copyText(bigUrl(b.dataset.bc), "Ссылка скопирована")));
    m.querySelectorAll("[data-bx]").forEach(
      (b) =>
        (b.onclick = async () => {
          if (!(await ask("Удалить файл? Ссылка в отправленных письмах перестанет работать."))) return;
          try {
            toast((await call("mybig", { op: "del", id: b.dataset.bx })).message);
            r.list = r.list.filter((x) => x.id !== b.dataset.bx);
            draw();
          } catch (x) {
            fail(x);
          }
        }),
    );
  };
  draw();
}
// Админка → «Почта»: предел размера и сколько занято
async function bigCard(el) {
  let r;
  try {
    r = await call("adm_big");
  } catch (x) {
    return;
  }
  const O = [
    [0, "Выключено"],
    [200, "200 МБ"],
    [500, "500 МБ"],
    [1024, "1 ГБ"],
    [2048, "2 ГБ"],
  ];
  el.innerHTML =
    '<div class="card" id="bgcard"><div class="chead c1"><h2>' +
    ic("link") +
    ' <span>Большие файлы ссылкой</span></h2></div><p class="muted">Файл больше 25 МБ уходит ссылкой, получатель скачивает его ' +
    r.days +
    ' дней. Один файл — не больше:</p><div class="seg">' +
    O.map((x) => '<button class="' + (x[0] === r.mb ? "on" : "") + '" data-bm="' + x[0] + '">' + x[1] + "</button>").join("") +
    '</div><div class="muted" style="margin-top:8px">' +
    (r.n ? "Сейчас файлов: " + r.n + ", занято " + fmtB(r.s) + "." : "Сейчас таких файлов нет.") +
    " В бэкап они не входят.</div></div>";
  el.querySelectorAll("[data-bm]").forEach(
    (b) =>
      (b.onclick = async () => {
        try {
          toast((await call("adm_big", { op: "set", mb: Number(b.dataset.bm) })).message);
          BIG.p = null;
          hap("s");
          bigCard(el);
        } catch (x) {
          fail(x);
        }
      }),
  );
}
Object.assign(EN, {
  "Файлы по ссылке": "Files by link",
  "больше 25 МБ — уходят ссылкой со сроком": "over 25 MB: sent as an expiring link",
  "Файлов по ссылке нет": "No files by link",
  "Администратор выключил большие файлы.": "The administrator turned large files off.",
  "Скопировать ссылку": "Copy link",
  "Ссылка скопирована": "Link copied",
  "Файл удалён — ссылка больше не работает": "File deleted: the link no longer works",
  "Удалить файл?": "Delete the file?",
  "Ссылка в отправленных письмах перестанет работать.": "The link in sent mail will stop working.",
  "Большие файлы ссылкой": "Large files by link",
  "Выключено": "Off",
  "Большие файлы выключил администратор — отправьте частями": "Large files are turned off by the administrator: send in parts",
});
ENR.push(
  [/^Прикрепите к письму файл больше 25 МБ — он уйдёт ссылкой на (\d+) дней\.$/, "Attach a file over 25 MB and it is sent as a link valid for $1 days."],
  [/^Файл больше 25 МБ уходит ссылкой, получатель скачивает его (\d+) дней\. Один файл — не больше:$/, "Files over 25 MB are sent as a link valid for $1 days. Maximum per file:"],
  [/^Сейчас файлов: (\d+), занято (.+)\. В бэкап они не входят\.$/, (m, n, s) => "Files now: " + n + ", using " + enTr(s) + ". They are not included in backups."],
  [/^Сейчас таких файлов нет\. В бэкап они не входят\.$/, "No such files now. They are not included in backups."],
  [/^(.+) · до (.+) · ещё не скачивали$/, (m, s, d) => enTr(s) + " · until " + d + " · not downloaded yet"],
  [/^(.+) · до (.+) · скачали (\d+) раза?$/, (m, s, d, n) => enTr(s) + " · until " + d + " · downloaded " + n + " times"],
  [/^Файл «(.+)» уйдёт ссылкой на (\d+) дней$/, "“$1” will be sent as a link valid for $2 days"],
  [/^Файл «(.+)» больше (\d+) МБ — это предел сервера$/, "“$1” is over $2 MB, the server limit"],
);
