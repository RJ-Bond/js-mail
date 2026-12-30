// UI-тест мини-приложения: страница из src/app с подставным сервером (mock.js) открывается в
// headless Chrome на каждом экране — светлая и тёмная тема, телефон и компьютер. Любая ошибка JS
// роняет тест; скриншоты — в tests/ui/out (в CI — артефакт). Нужны Node 22+ и Chrome.
// node tests/ui/run.mjs [фильтр]   (CHROME=путь — если Chrome не находится сам)
// Контраст текста: если стоит axe-core (cd tests/ui && npm i --no-save axe-core), на каждом экране
// проверяется правило color-contrast; отчёт — tests/ui/out/contrast.txt. Ошибка теста — текст
// с контрастом ниже 3:1 (читается с трудом); от 3 до 4.5 — только в отчёте. CONTRAST=0 — не проверять.
import { spawn } from "node:child_process";
import { readFileSync, writeFileSync, mkdirSync, mkdtempSync, existsSync, cpSync } from "node:fs";
import { cpus, tmpdir } from "node:os";
import { join, dirname } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url)), SRC = join(HERE, "..", "..", "src", "app"), OUT = join(HERE, "out");
mkdirSync(OUT, { recursive: true });
// Страница как у build.sh: index.html + app.css + части app.js; перед стилями — подставной сервер
let html = readFileSync(join(SRC, "index.html"), "utf8");
const js = readFileSync(join(SRC, "app.js"), "utf8").split("\n").filter((l) => l.startsWith("@@include ")).map((l) => readFileSync(join(SRC, l.slice(10).trim()), "utf8")).join("");
const css = readFileSync(join(SRC, "app.css"), "utf8").split("\n").map((l) => (l.startsWith("@@include ") ? readFileSync(join(SRC, l.slice(10).trim()), "utf8") : l + "\n")).join("");
html = html.replace("@@include app.css", () => css).replace("@@include app.js", () => js);
// Как на сервере (web_write_app): строки-комментарии в страницу не попадают
html = html.split("\n").filter((l) => !/^\s*\/\/ /.test(l) && !/^\s*\/\*[^*]*\*\/\s*$/.test(l)).join("\n");
const anchor = "async function mailsPage(";
if (html.split(anchor).length !== 2) throw new Error("нет точки для крючков стенда");
html = html.replace(anchor, () => "window.__mp = (f) => mailsPage(f); window.__pv = (a, n) => previewStart(a, n); window.__go = (t) => go(t); window.__mode = (m) => setMode(m); window.TRQ_SET = (q) => { TRQ = q; }; window.__c = (o) => compose(o); window.__f = { flagCc, call0, BC, newsPage, newsEdit, nwMd, nwBody, nwBlocks, empty, loadPrefs, monSheet, tfaSetup, askTyped, tfaStep, vLogin, laterSheet, schedSheet, addDevice, impSheet, subsPage, rulesSheet, bookSheet, recSheet, tzSheet, passSheet, sigSheet, forgotSheet, webSec, avSheet };\n" + anchor);
html = html.replace("<style>", '<script src="mock.js"></script>\n<style>');
// Скрипт MAX скачиваем один раз на весь прогон: он стоит в <head>, и один зависший запрос к st.max.ru вешал весь экран
const MAXJS = "https://st.max.ru/js/max-web-app.js";
if (html.split(MAXJS).length !== 2) throw new Error("в index.html не найден скрипт MAX");
let maxjs = null;
for (let i = 0; i < 3 && maxjs === null; i++) { try { const r = await fetch(MAXJS, { signal: AbortSignal.timeout(5000) }); if (r.ok) maxjs = await r.text(); } catch (x) { /* ещё попытка */ } }
if (maxjs === null) console.log("Скрипт MAX не скачался — экраны снимаются без него, как в обычном браузере без MAX");
writeFileSync(join(OUT, "max-web-app.js"), maxjs || "");
html = html.replace(MAXJS, "max-web-app.js");
writeFileSync(join(OUT, "app.html"), html);
// Рисунки пустых экранов — как на сервере, в img/
cpSync(join(HERE, "..", "..", "assets", "app"), join(OUT, "img"), { recursive: true });
cpSync(join(HERE, "..", "..", "assets", "app", "mail-welcome.jpg"), join(OUT, "img", "nw-0123456789abcdef01234567.jpg"));
// Версия в моке — текущая из src/core/constants.sh (чтобы скриншоты в docs не показывали старую)
const JSV = (/^JS_VERSION="([^"]+)"/m.exec(readFileSync(join(HERE, "..", "..", "src", "core", "constants.sh"), "utf8")) || [, "1.0.0"])[1];
writeFileSync(join(OUT, "mock.js"), readFileSync(join(HERE, "mock.js"), "utf8").replace(/__JSV__/g, JSV));
const PAGE = pathToFileURL(join(OUT, "app.html")).href;

// Экраны: [имя, параметры адреса, ширина, высота, действие после загрузки]
const W = [390, 844], D = [1366, 900];
const A = (v) => `__mode("adm"); __go("${v}")`, U = (v) => `__mode(""); __go("${v}")`;
const SC = [
  ["adm-cfg", "", D, A("c_backup")], ["adm-cfg-dns", "", D, A("c_dns")], ["adm-cfg-m", "", W, A("c_more")], ["adm-cfg-upd-m", "", W, A("c_upd")],
  ["adm-cfg-cl", "", D, A("c_ssl") + '; document.querySelector("[data-sg=cfg]").click(); await new Promise((r) => setTimeout(r, 400))'],
  ["my-links", "", W, U("prof") + '; await new Promise((r) => setTimeout(r, 1300)); document.querySelector("#mylnk").click(); await new Promise((r) => setTimeout(r, 700))'],
  ["my-mail-accs", "", D, U("my") + '; __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector(".accd").click(); await new Promise((r) => setTimeout(r, 600))'],
  ["my-cmp-chips", "", D, '__mode(""); __c({ to: "Анна Смирнова <anna@example.com>, ivan@example.com, без-собаки", cc: "olga@example.org", subj: "Отчёт за ноябрь", text: "Добрый день!" }); await new Promise((r) => setTimeout(r, 1200)); const i = document.querySelector(".adrs input"); i.focus(); i.value = "petr@example.net,"; i.dispatchEvent(new Event("input")); if (document.querySelector("#cto").value !== "Анна Смирнова <anna@example.com>, Иван Петров <ivan@example.com>, без-собаки, petr@example.net") throw new Error("адреса: " + document.querySelector("#cto").value)'],
  ["my-cmp-dark", "theme=dark", D, '__mode(""); __c({ to: "anna@example.com, без-собаки", subj: "Отчёт", text: "Добрый день!" })'], ["my-cmp-esc", "", D, '__mode(""); __c({}); await new Promise((r) => setTimeout(r, 700)); document.activeElement.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true })); await new Promise((r) => setTimeout(r, 400)); if (document.querySelector(".cwin,.cwbg")) throw new Error("Esc не закрыл письмо")'],
  ["my-cmp-chips-m", "", W, U("my") + '; __c({ to: "Анна Смирнова <anna@example.com>, ivan@example.com", subj: "Отчёт за ноябрь", text: "Добрый день!" }); await new Promise((r) => setTimeout(r, 1200))'],
  ["my-mail-cwin", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector("#mnew").click(); await new Promise((r) => setTimeout(r, 600)); if (!document.querySelector(".page.full") || !document.querySelector(".page.cwin")) throw new Error("почта под окном письма закрылась"); document.querySelector(".pgx").click(); await new Promise((r) => setTimeout(r, 300)); if (document.querySelector(".cwin,.cwbg") || !document.querySelector(".page.full #mlist")) throw new Error("окно письма закрылось не так")'],
  ["my-mail-mini-m", "", [390, 560], '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); const p = document.querySelector(".page"); p.scrollTop = 9999'],
  ["my-lc-open-m", "", W, U("my") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelector(".lcs").click()'],
  ["my-cmp-from", "", W, U("my") + '; __c({}); await new Promise((r) => setTimeout(r, 1200)); document.querySelector("#csig").scrollIntoView()'],
  ["adm-newbox-mine", "", D, A("boxes") + '; await new Promise((r) => setTimeout(r, 1000)); document.querySelector("#hnew").click(); await new Promise((r) => setTimeout(r, 500)); const nb = [...document.querySelectorAll(".modal button")].find((x) => /ящик/i.test(x.textContent)); if (nb) nb.click(); await new Promise((r) => setTimeout(r, 900))'],
  ["adm-boxdel", "", D, A("boxes") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelector("[data-rd]").click(); await new Promise((r) => setTimeout(r, 600))'],
  ["my-pass2", "", W, U("prof") + '; await new Promise((r) => setTimeout(r, 1300)); document.querySelector("#mp").click(); await new Promise((r) => setTimeout(r, 500)); const p = document.querySelector("#npw"); p.value = "Long-Pass-2026x"; p.dispatchEvent(new Event("input")); const p2 = document.querySelector("#npw2"); p2.value = "Long-Pass"; p2.dispatchEvent(new Event("input")); await new Promise((r) => setTimeout(r, 300))'],
  ["adm-dash", "", D, A("dash")], ["adm-dash-m", "", W, A("dash")], ["adm-dash-dark", "theme=dark", D, A("dash")],
  ["adm-upd", "", W, A("dash") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("#updcard").scrollIntoView()'], ["adm-events", "", D, A("events")], ["adm-event-m", "", W, A("events") + '; await new Promise((r) => setTimeout(r, 900)); const g = [...document.querySelectorAll("[data-ei]")].find((x) => /olga/.test(x.textContent)); if (!g || !g.querySelector(".flg svg")) throw new Error("нет флага в строке"); g.click(); await new Promise((r) => setTimeout(r, 500)); if (document.querySelectorAll(".evgl > div").length !== 3 || document.querySelectorAll(".evgl .flg").length !== 3) throw new Error("нет списка входов с флагами"); if (!document.querySelector(".evpl .flg svg")) throw new Error("нет флага страны"); if (!document.querySelector(".evst.ok")) throw new Error("не видно, что место знакомое")'], ["adm-event-dark", "theme=dark", W, A("events") + '; await new Promise((r) => setTimeout(r, 900)); const g = [...document.querySelectorAll("[data-ei]")].find((x) => /olga/.test(x.textContent)); if (!g || !g.querySelector(".flg svg")) throw new Error("нет флага в строке"); g.click(); await new Promise((r) => setTimeout(r, 500)); if (document.querySelectorAll(".evgl > div").length !== 3 || document.querySelectorAll(".evgl .flg").length !== 3) throw new Error("нет списка входов с флагами"); if (!document.querySelector(".evpl .flg svg")) throw new Error("нет флага страны"); if (!document.querySelector(".evst.ok")) throw new Error("не видно, что место знакомое")'], ["en-event-m", "lang=en", W, A("events") + '; await new Promise((r) => setTimeout(r, 900)); const g = [...document.querySelectorAll("[data-ei]")].find((x) => /olga/.test(x.textContent)); if (!g || !g.querySelector(".flg svg")) throw new Error("нет флага в строке"); g.click(); await new Promise((r) => setTimeout(r, 500)); if (document.querySelectorAll(".evgl > div").length !== 3 || document.querySelectorAll(".evgl .flg").length !== 3) throw new Error("нет списка входов с флагами"); if (!document.querySelector(".evpl .flg svg")) throw new Error("нет флага страны"); if (!document.querySelector(".evst.ok")) throw new Error("не видно, что место знакомое")'], ["adm-events-m", "", W, A("events")], ["adm-event-new", "", W, A("events") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-ei]").click(); await new Promise((r) => setTimeout(r, 500)); if (!document.querySelector(".evst.new")) throw new Error("не видно, что место новое")'], ["en-event-new", "lang=en", W, A("events") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-ei]").click()'], ["flags", "", W, A("events") + '; await new Promise((r) => setTimeout(r, 900)); const F = "RU DE NL LU AT HU BG EE LT LV AM UA PL ID MC ES TH FR IT IE BE RO NG FI SE DK NO IS JP CH AE CZ VN CN TR GB US KZ".split(" "); document.querySelector("#main").innerHTML = \'<div class="card" style="font-size:40px;display:flex;flex-wrap:wrap;gap:14px;line-height:1.2">\' + F.map((c) => "<span>" + window.__f.flagCc(c) + "<small style=font-size:12px>" + c + "</small></span>").join("") + "</div>"'], ["adm-logins", "", D, A("logins")], ["adm-logins-m", "", W, A("logins")], ["adm-dark-logins-m", "theme=dark", W, A("logins")], ["en-logins", "lang=en", W, A("logins")], ["adm-logins-bad", "", W, A("logins") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelector("[data-lf=bad]").click(); const b = document.querySelector("[data-lf=bad]").getBoundingClientRect(); if (b.right > innerWidth || b.left < 0) throw new Error("выбранный фильтр за краем")'], ["adm-logins-mua", "", W, A("logins") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelector("[data-mua]").click(); await new Promise((r) => setTimeout(r, 500)); document.querySelector("[data-mp=Thunderbird]").click(); if (document.querySelector("#mun").value !== "Thunderbird") throw new Error("название не подставилось")'], ["adm-logins-block", "", W, A("logins") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelector("[data-lbl]").click()'], ["en-logins-bad", "lang=en", W, A("logins") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelector("[data-lf=bad]").click()'], ["adm-logins-bot", "", W, A("dash") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelector(\'[data-bot="e/logins"]\').click()'], ["adm-cmore-m", "", W, A("c_more")], ["adm-boxes", "", D, A("boxes")], ["adm-boxes-m", "", W, A("boxes")],
  ["adm-people", "", D, A("people")], ["adm-monitor", "", D, A("dash") + '; await new Promise((r) => setTimeout(r, 900)); __f.monSheet()'], ["adm-status", "", W, A("dash") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-stp]").click()'],
  ["adm-shared", "", D, A("boxes") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelector("[data-sh]").click()'],
  ["adm-domq", "", W, A("c_dns") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelector("[data-dom]").click()'],
  ["adm-dns", "", D, A("c_dns") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelector("[data-ddns]").click(); await new Promise((r) => setTimeout(r, 900))'],
  ["adm-webhost", "", D, A("c_access") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-act=adr]").click(); await new Promise((r) => setTimeout(r, 1400)); document.querySelector(".whc").scrollIntoView()'],
  ["adm-webhost-m", "", W, A("c_access") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-act=adr]").click(); await new Promise((r) => setTimeout(r, 1400)); document.querySelector(".whc").scrollIntoView()'],
  ["adm-webhost-on", "wh=on", D, A("c_access") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-act=adr]").click(); await new Promise((r) => setTimeout(r, 1200)); document.querySelector(".whc").scrollIntoView()'],
  ["adm-webhost-run", "", D, A("c_access") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-act=adr]").click(); await new Promise((r) => setTimeout(r, 1400)); document.querySelector("#whgo").click(); await new Promise((r) => setTimeout(r, 700)); if (!document.querySelector(".whc .jp")) throw new Error("нет хода подключения")'],
  // Админка компактнее: плитки не повторяют «Что исправить», вход — две строки, рейтинги вкладками, фильтры журнала одной строкой
  ["adm-dash-dup", "", W, A("dash") + '; await new Promise((r) => setTimeout(r, 1200)); const t = [...document.querySelectorAll(".lvt .lvh")].map((x) => x.textContent).join(); if (/Бэкап|Службы|Обновления/.test(t) || !/Очередь/.test(t)) throw new Error("плитки: " + t)'],
  ["adm-logins-row", "", W, A("logins") + '; await new Promise((r) => setTimeout(r, 1200)); const r = document.querySelectorAll(".lgd"); for (const x of r) if (x.querySelector("summary").offsetHeight > 84) throw new Error("строка входа высокая: " + x.offsetHeight); r[0].querySelector("summary").click(); if (!r[0].open) throw new Error("не раскрылась")'],
  ["adm-stats-top", "", W, A("r_stats") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelector("[data-st=grow]").click(); if (!/МБ/.test(document.querySelector("#rpl").textContent)) throw new Error("вкладка «Растут» пустая"); document.querySelector("#rpl").scrollIntoView({block: "center"})'],
  ["adm-audit-m", "", W, A("r_audit") + '; await new Promise((r) => setTimeout(r, 1200)); if (document.querySelector("#auq").offsetParent) throw new Error("поиск не свёрнут"); document.querySelector("#aus").click(); if (!document.querySelector("#auq").offsetParent) throw new Error("поиск не раскрылся"); if (document.querySelector(".auf").offsetHeight > 110) throw new Error("фильтры в несколько строк")'],
  ["adm-ssl-m", "", W, A("c_ssl") + '; await new Promise((r) => setTimeout(r, 1200)); if (document.querySelectorAll("#cfgs-c_ssl > .card").length !== 1 || !document.querySelector(".sslc [data-bp]")) throw new Error("SSL не одной карточкой"); document.querySelector(".sslc").scrollIntoView({block: "center"})'],
  // «Пользователи»: не только MAX — и с сайта, и созданные вручную; строка открывает ящик
  ["adm-users-all", "", W, A("people") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-pt=users]").click(); const o = document.querySelectorAll("[data-ob]"); if (o.length !== 2 || !/с сайта/.test(o[0].textContent) || !/вручную/.test(o[1].textContent)) throw new Error("нет пользователей без MAX")'],
  ["adm-users-open", "", W, A("people") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-pt=users]").click(); document.querySelector("[data-ob]").click(); await new Promise((r) => setTimeout(r, 900)); if (!document.querySelector(".modal, .page")) throw new Error("ящик не открылся")'],
  ["en-users-all", "lang=en", W, A("people") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-pt=users]").click()'],
  // Приглашение на несколько доменов: форма с галочками и выбор домена при регистрации
  ["adm-invite-m", "", W, A("people") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-pt=inv]").click(); const b = document.querySelectorAll("#invform [data-ivd]"); if (b.length < 2) throw new Error("нет выбора доменов"); b[1].click(); if (document.querySelectorAll("#invform .ivd.on").length !== 1) throw new Error("галочка не снялась"); b[1].click(); document.querySelector("#invform").scrollIntoView({block: "center"})'],
  ["adm-invite", "", D, A("people") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-pt=inv]").click()'],
  ["reg-inv2", "s=login&inv=j2aaaaaaaaa", W, '__f.vLogin("reg"); await new Promise((r) => setTimeout(r, 900)); const b = document.querySelectorAll("#rd [data-d]"); if (b.length !== 2) throw new Error("нет выбора домена"); b[1].click(); if (document.querySelector(".rdom").textContent !== "@example.org") throw new Error("домен не сменился")'],
  ["en-reg-inv2", "s=login&lang=en&inv=j2aaaaaaaaa", W, '__f.vLogin("reg")'], ["en-invite", "lang=en", W, A("people") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-pt=inv]").click()'],
  // У экранов бота первой идёт картинка: кнопки раздела должны остаться; служебные отчёты — отдельно от писем людей
  ["adm-deltest-m", "deltest=1", W, A("c_mail") + '; await new Promise((r) => setTimeout(r, 1500)); const t = document.querySelector(".cvn").textContent; if (t !== "Тест доставки сегодня 06:10 не пройден") throw new Error("заголовок не о проблеме: " + t)'],
  ["adm-deltest-fix", "deltest=2", W, A("c_mail") + '; await new Promise((r) => setTimeout(r, 1500)); if (!/^Тест доставки 27.12 06:10 не пройден$/.test(document.querySelector(".cvn").textContent)) throw new Error("заголовок: " + document.querySelector(".cvn").textContent); document.querySelector("#cva").click(); await new Promise((r) => setTimeout(r, 6500)); if (/Тест доставки/.test(document.querySelector(".cvr .cvt").firstChild.nextSibling.textContent)) throw new Error("проблема осталась после теста")'],
  ["adm-queue-m", "", W, A("c_mail") + '; await new Promise((r) => setTimeout(r, 1500)); if (!document.querySelector("#cfgb [data-bp=\\"e/log\\"]")) throw new Error("пропали кнопки раздела"); const q = document.querySelector("#qcard"); if (!/отправки\\s*2/.test(q.textContent) || !q.querySelector(".qsv")) throw new Error("отчёты не отделены"); q.querySelector(".qsv summary").click(); q.querySelector(".qsv").scrollIntoView({block: "center"})'],
  ["adm-queue", "", D, A("c_mail") + '; await new Promise((r) => setTimeout(r, 900))'], ["adm-ips", "", D, A("c_guard") + '; await new Promise((r) => setTimeout(r, 900))'],
  ["adm-restore", "", D, A("c_backup") + '; await new Promise((r) => setTimeout(r, 900))'], ["adm-restore-run", "rsrun=1", W, A("c_backup") + '; await new Promise((r) => setTimeout(r, 900))'],
  ["adm-whatsnew", "", D, A("c_upd") + '; await new Promise((r) => setTimeout(r, 900))'], ["adm-stats", "", D, A("r_stats")], ["adm-stats-m", "", W, A("r_stats")],
  ["adm-trace", "", D, 'TRQ_SET("client@example.net"); ' + A("r_trace") + '; await new Promise((r) => setTimeout(r, 900))'], ["adm-audit", "", D, A("r_audit")],
  ["adm-notif", "", D, A("dash") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("#hbell").click(); await new Promise((r) => setTimeout(r, 900))'],
  ["adm-dadm", "", D, A("c_access") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-act=dad]").click(); await new Promise((r) => setTimeout(r, 900)); document.querySelector("#pdadm, .dadc, [id^=dad]") || 0'], ["adm-news", "", D, A("c_upd") + '; await new Promise((r) => setTimeout(r, 900))'],
  ["adm-news-m", "later=1", W, A("c_upd") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector(".nzar").scrollIntoView()'],
  // Редактор: новость с картинкой целиком, просмотр «Телефон» и «MAX», кому показать, телефон
  ["adm-news-ed", "", D, A("c_upd") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-nwe]").click(); await new Promise((r) => setTimeout(r, 700))'],
  ["adm-news-ed-dark", "theme=dark", D, A("c_upd") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelectorAll("[data-nwe]")[1].click(); await new Promise((r) => setTimeout(r, 400)); document.querySelector("[data-pv=max]").click(); await new Promise((r) => setTimeout(r, 300))'],
  ["adm-news-ed-tel", "", D, A("c_upd") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("#nwa").click(); await new Promise((r) => setTimeout(r, 400)); document.querySelector("[data-tp=\'2\']").click(); document.querySelector("[data-am=sel]").click(); document.querySelector("[data-pv=tel]").click(); await new Promise((r) => setTimeout(r, 500)); document.querySelector("[data-aa]").click(); await new Promise((r) => setTimeout(r, 200)); document.querySelector(".nzau").scrollIntoView({block: "center"})'],
  ["adm-news-ed-m", "", W, A("c_upd") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelectorAll("[data-nwe]")[1].click(); await new Promise((r) => setTimeout(r, 700))'],
  ["adm-news-log", "", D, A("c_upd") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("#nwa").click(); await new Promise((r) => setTimeout(r, 400)); document.querySelector("#nwlog").click(); await new Promise((r) => setTimeout(r, 500)); if (document.querySelectorAll("[data-li]:checked").length !== 4) throw new Error("отмечены не те пункты")'],
  // Разметка → редактор → разметка: ничего не теряется; кнопки панели дают нужные блоки
  ["adm-news-md", "", D, A("c_upd") + ' ; await new Promise((r) => setTimeout(r, 900)); ' + String.raw`const src = "Строка **жирная** и __курсив__\nвторая [ссылка](https://example.com/a)\n\n## Раздел\n- раз\n- **два** ~~три~~ \x60код\x60\n\n> Плашка\n> две строки\n\n![](img/nw-0123456789abcdef01234567.jpg)\n\n---\n\n[[Кнопка|mail]]\n\n[[Сайт|https://example.com/]]\n\nконец"; const d = document.createElement("div"); d.innerHTML = __f.nwBody(src, true); const back = __f.nwMd(d); if (back !== src) throw new Error("разметка изменилась: " + JSON.stringify(back)); document.querySelector("#nwa").click(); await new Promise((r) => setTimeout(r, 400)); const T = document.querySelector("#nwt"), B = document.querySelector("#nwb"); T.value = "Проба"; T.dispatchEvent(new Event("input")); B.innerHTML = "<p>один два</p>"; B.focus(); const sel = (a, b) => { const g = document.createRange(), n = B.querySelector("p,h3,li,blockquote").firstChild; g.setStart(n, a); g.setEnd(n, b); const s = getSelection(); s.removeAllRanges(); s.addRange(g); }; const want = (w, m) => { const v = __f.nwMd(B); if (v !== w) throw new Error(m + ": " + JSON.stringify(v)); }; const hit = (k) => document.querySelector('[data-md="' + k + '"]').click(); sel(0, 4); hit("b"); want("**один** два", "жирный"); hit("b"); want("один два", "жирный снят"); hit("h"); want("## один два", "заголовок"); hit("h"); want("один два", "заголовок снят"); hit("l"); want("- один два", "список"); hit("l"); want("один два", "список снят"); hit("q"); want("> один два", "плашка"); hit("q"); want("один два", "плашка снята"); hit("r"); want("один два\n\n---", "черта"); document.execCommand("insertText", false, "после"); want("один два\n\n---\n\nпосле", "текст после черты"); hit("q"); document.execCommand("insertText", false, "!"); want("один два\n\n---\n\n> после!", "плашка после черты"); hit("g"); await new Promise((r) => setTimeout(r, 200)); document.querySelector("#nzbo").click(); await new Promise((r) => setTimeout(r, 300)); want("один два\n\n---\n\n> после!\n\n[[Открыть почту|mail]]", "кнопка")`],
  ["my-news", "", D, U("my") + '; await new Promise((r) => setTimeout(r, 900)); __f.newsPage(); await new Promise((r) => setTimeout(r, 700))'],
  ["my-news-m", "nopic=1", W, U("my") + '; await new Promise((r) => setTimeout(r, 900)); __f.newsPage("a2a2a2a2a2a2"); await new Promise((r) => setTimeout(r, 700)); document.querySelector("[data-rx=heart]").click(); await new Promise((r) => setTimeout(r, 500)); if (!document.querySelector("[data-rx=heart].on b")) throw new Error("реакция не отметилась")'],
  ["my-news-dark", "theme=dark&nopic=1", W, U("my") + '; await new Promise((r) => setTimeout(r, 900)); __f.newsPage(); await new Promise((r) => setTimeout(r, 700)); document.querySelector("[data-nwo]").click(); await new Promise((r) => setTimeout(r, 500))'],
  ["my-pin", "pin=1&nopic=1", D, U("my") + '; await new Promise((r) => setTimeout(r, 1300))'], ["my-pin-m", "pin=1", W, U("my") + '; await new Promise((r) => setTimeout(r, 1300))'], ["my-pin-dark", "pin=1&nopic=1&theme=dark", D, U("my") + '; await new Promise((r) => setTimeout(r, 1300))'],
  ["adm-tpl", "", D, A("boxes") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("#btpl").click(); await new Promise((r) => setTimeout(r, 900))'],
  ["adm-bulk", "", D, A("boxes") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("#ball").click(); await new Promise((r) => setTimeout(r, 300))'],
  ["dadm-boxes", "dadm=1", W, U("dboxes")],
  ["adm-sendto", "twodom=1", D, A("boxes") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("#hnew").click(); await new Promise((r) => setTimeout(r, 400)); document.querySelector("[data-q=\'4\']").click(); await new Promise((r) => setTimeout(r, 900))'],
  ["adm-dns-cut", "dkcut=1", D, A("c_dns") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelector("[data-ddns]").click(); await new Promise((r) => setTimeout(r, 900)); document.querySelector(".dtxp").scrollIntoView({block: "center"})'],
  ["adm-dns-m", "", W, A("c_dns") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelector("[data-ddns]").click(); await new Promise((r) => setTimeout(r, 900))'],
  ["adm-dns-dkim", "", W, A("c_dns") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelector("[data-ddns]").click(); await new Promise((r) => setTimeout(r, 900)); document.querySelector(".dkc").scrollIntoView({block: "start"})'],
  ["adm-domsig", "", D, A("c_dns") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("#dmore").click(); await new Promise((r) => setTimeout(r, 400)); document.querySelector("#dsig").click()'],
  ["my-mt", "mt=1", D, U("my")], ["my-pmust", "pmust=1", D, ""],
  ["my-mail-grp", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); if (document.querySelector("#mlist .mgn")) throw new Error("письма свёрнуты в группу"); const h = [...document.querySelectorAll("#mlist .ml[data-mid]")]; if (h.length < 3 || h.some((x) => !x.offsetHeight)) throw new Error("письмо скрыто"); if (document.querySelector("[data-tf=p]")) throw new Error("осталась вкладка «Люди»")'],
  ["my-mail-tab", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector("[data-tf=n]").click(); await new Promise((r) => setTimeout(r, 600)); if (!document.querySelector("[data-tf=n].on") || !document.querySelector("#mlist .ml")) throw new Error("вкладка «Рассылки» не открылась")'],
  ["my-space", "", D, U("my") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelector("#mcsp").click(); await new Promise((r) => setTimeout(r, 500)); if (!document.querySelector(".modal .spb")) throw new Error("нет места по папкам")'],
  ["adm-stp", "", D, A("dash") + '; await new Promise((r) => setTimeout(r, 800)); document.querySelector("[data-stp]").click(); await new Promise((r) => setTimeout(r, 600)); if (!document.querySelector("#stpo")) throw new Error("нельзя запланировать работы")'],
  ["my-sky-dawn", "hour=8", D, U("my")], ["my-sky-eve", "hour=19", W, U("my")], ["my-sky-night", "hour=23&theme=dark", W, U("my")], ["my-sky-mt", "hour=19&mt=1", D, U("my")],
  ["my-fest-ny", "fest=1", D, U("my")], ["my-fest-bday", "fest=1&bday=1", W, U("my")], ["adm-fest", "fest=1&theme=dark", W, A("dash")],
  ["adm-winter", "fest=1&wint=on&mon=3", D, A("dash") + '; await new Promise((r) => setTimeout(r, 900)); if (!document.querySelector("#snow") || !document.querySelector("#whycard [data-wint=off]")) throw new Error("зимний режим: нет снега или напоминания"); document.querySelector("#dcfg").click(); await new Promise((r) => setTimeout(r, 500)); document.querySelector(".modal [data-wint=off]").click(); await new Promise((r) => setTimeout(r, 500)); if (document.querySelector("#snow")) throw new Error("зимний режим не выключился")'],
  // Ёлка: 20-го — одна игрушка, 24-го — пять, в январе — все и звезда; небо и мороз — по времени суток
  ["my-ny-toy", "fest=1&day=24&hour=9", W, U("my") + '; await new Promise((r) => setTimeout(r, 900)); if (document.querySelectorAll(".xtr .toy").length !== 5 || document.querySelector(".xtr.lit")) throw new Error("24 декабря на ёлке не пять игрушек")'],
  ["my-ny-jan", "fest=1&mon=1&day=2&hour=22", D, U("my") + '; await new Promise((r) => setTimeout(r, 900)); if (document.querySelectorAll(".xtr .toy").length !== 12 || !document.querySelector(".xtr.lit")) throw new Error("после Нового года ёлка не наряжена")'],
  ["my-ny-dusk", "fest=1&day=29&hour=17", D, U("my")], ["my-ny-night-m", "fest=1&day=27&hour=21", W, U("my")], ["my-ny-xl", "fest=1&day=30&hour=13", [1920, 1080], U("my")],
  // Второй свой ящик, новых от людей нет: галочка вместо нуля, точное время, полезное — в короткой колонке
  ["my-ny-acc", "fest=1&day=24&hour=13&ppl0=1", [1920, 1000], U("my") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-acc=\\"anna@example.org\\"]").click(); await new Promise((r) => setTimeout(r, 1200)); if (!document.querySelector("#mcpp .ico") || !document.querySelector(".mtm") || !document.querySelector(".atr") || !document.querySelector(".snr") || document.querySelectorAll("#myoth .obl").length < 1) throw new Error("«Мой ящик»: нет галочки, времени, событий, вложений или другого ящика")'],
  // Лента ящиков: четыре вида; нажатие переключает без заглушек; перетаскивание меняет порядок
  ...["", "card", "tab", "dot"].flatMap((v) => [["my-mb-" + (v || "seg"), "accs3=1&mbv=" + v, D, U("my")], ["my-mb-" + (v || "seg") + "-m", "accs3=1&fest=1&day=24&hour=13&mbv=" + v, W, U("my")], ["my-mb-" + (v || "seg") + "-dark", "accs3=1&theme=dark&fest=1&hour=18&mbv=" + v, D, U("my")]]),
  ["my-mb-pick", "", W, U("my") + '; await new Promise((r) => setTimeout(r, 900)); __go("prof"); await new Promise((r) => setTimeout(r, 1300)); document.querySelector("[data-lkp=mbv][data-v=dot]").click(); await new Promise((r) => setTimeout(r, 300)); document.querySelector(".mbs").scrollIntoView({ block: "center" }); if (!document.querySelector("[data-lkp=mbv][data-v=dot].on") || JSON.parse(localStorage.getItem("jsm_pref")).mbv !== "dot") throw new Error("вид ленты не сохранился")'],
  ["my-mb-switch", "accs3=1&fest=1&mbv=tab", D, U("my") + '; await new Promise((r) => setTimeout(r, 1200)); let sk = 0; const t = setInterval(() => { if (document.querySelectorAll("#main .mrows .sk, #myfeed .sk").length || !document.querySelector("#myaccs .myac")) sk++; }, 5); document.querySelector("[data-acc=\\"anna@example.org\\"]").click(); if (!document.querySelector(".myac.on[data-acc=\\"anna@example.org\\"]")) throw new Error("выбор в ленте меняется не сразу"); await new Promise((r) => setTimeout(r, 1000)); clearInterval(t); if (sk || document.querySelector("#main.swt, #main.still")) throw new Error("при переключении ящика видна заглушка: " + sk)'],
  ["my-mb-drag", "accs3=1", D, U("my") + '; await new Promise((r) => setTimeout(r, 1200)); const c = () => [...document.querySelectorAll(".myac:not(.add)")], o = () => c().map((x) => x.dataset.acc).join(), b = c()[2], q = b.getBoundingClientRect(), f = (n, x) => new PointerEvent(n, { bubbles: true, pointerId: 7, pointerType: "mouse", clientX: x, clientY: q.top + 9 }), w = o(); b.dispatchEvent(f("pointerdown", q.left + 9)); for (const d of [20, 200, 420]) document.dispatchEvent(f("pointermove", q.left + 9 - d)); await new Promise((r) => setTimeout(r, 250)); document.dispatchEvent(f("pointerup", q.left - 411)); await new Promise((r) => setTimeout(r, 200)); if (o() !== "sales@example.net," + w.replace(",sales@example.net", "")) throw new Error("порядок ящиков не сменился: " + o()); if (!JSON.parse(localStorage.getItem("jsm_pref")).mbo) throw new Error("порядок не запомнен")'],
  ["my-oth-open", "", D, U("my") + '; await new Promise((r) => setTimeout(r, 1000)); document.querySelector("[data-om=q1]").click(); await new Promise((r) => setTimeout(r, 1800)); if (!document.querySelector(".myac.on[data-acc=\\"anna@example.org\\"]") || !document.querySelector(".page")) throw new Error("письмо другого ящика не открылось")'],
  ["login-ny-dark", "s=login&fest=1&theme=dark", W, ""],
  ["my-ny-eve", "fest=1&day=31&hour=23&min=20", W, U("my")],
  // 31 декабря 23:59:54 — через несколько секунд год сменится при открытой странице
  ["my-ny-salute", "fest=1&day=31&hour=23&min=59", D, 'const mm = window.matchMedia; window.matchMedia = (q) => (/reduced-motion/.test(q) ? { matches: false } : mm.call(window, q)); ' + U("my") + '; await new Promise((r) => setTimeout(r, 4600)); if (!document.querySelector("#fwk")) throw new Error("нет салюта в полночь"); if (document.querySelector("#nycd").textContent !== "С Новым годом!") throw new Error("отсчёт не сменился поздравлением")'],
  ["my-ny-skin", "fest=1&skin=ny&acc=xmas&bg=winter", D, U("my")], ["my-ny-skin-dark", "fest=1&skin=ny&acc=xmas&bg=winter&theme=dark&hour=19", D, U("my")], ["my-ny-skin-m", "fest=1&skin=ny&acc=xmas&bg=winter&hour=19", W, U("my")],
  ["my-ny-over", "fest=1&skin=ny&acc=xmas&bg=winter&wint=off", D, U("my") + '; const r = document.documentElement; if (r.dataset.skin || r.dataset.bg || r.classList.contains("winter")) throw new Error("новогодняя тема осталась после выключения")'],
  ["login-ny", "s=login&fest=1", D, ""], ["login-ny-m", "s=login&fest=1", W, ""], ["my-ny-empty", "fest=1", W, '__mode("adm"); __go("events"); await new Promise((r) => setTimeout(r, 900)); document.querySelector("#main").innerHTML = \'<div class="card">\' + __f.empty("mail", "Писем пока нет", "Здесь появятся письма.") + "</div>"'],
  ["adm-ny", "fest=1", D, A("dash")], ["adm-ny-greet", "fest=1", D, A("dash") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-nyg=\'1\']").click(); await new Promise((r) => setTimeout(r, 900)); if (!document.querySelector("#nwat").value.endsWith("-12-31T12:00")) throw new Error("нет времени поздравления"); document.querySelector("#nwat").scrollIntoView({ block: "center" })'],
  ["adm-ny-later", "fest=1&later=1", D, A("c_upd") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector(".nwlt").scrollIntoView({ block: "center" })'],
  // Сервер отвечает 3 секунды: возвращаемся на «Обзор» — прошлый виден сразу, свежий заменяет его на месте
  ["adm-dash-slow", "", D, A("dash") + '; await new Promise((r) => setTimeout(r, 900)); __go("events"); await new Promise((r) => setTimeout(r, 700)); const f0 = window.fetch; window.fetch = async (...a) => { await new Promise((r) => setTimeout(r, 3000)); return f0(...a); }; __go("dash"); await new Promise((r) => setTimeout(r, 600)); const w = document.querySelector("#dwait"); if (!document.querySelector("#hpcard") || !w || w.hidden) throw new Error("прошлый «Обзор» не показан сразу"); await new Promise((r) => setTimeout(r, 3800)); if (!document.querySelector("#hpcard") || !document.querySelector("#dwait").hidden) throw new Error("свежий «Обзор» не пришёл")'],
  ["my-winter-off", "fest=1&wint=off", W, U("my") + '; if (document.querySelector("#snow, .grl")) throw new Error("снег при выключенном зимнем режиме")'],
  ["my-bg-blobs", "bg=blobs", D, U("my")], ["my-bg-hills", "bg=hills", D, U("my")], ["my-bg-stars", "bg=stars", D, U("my")], ["my-bg-stars-dark", "bg=stars&theme=dark", D, U("my")], ["my-bg-env", "bg=env&theme=dark", W, U("my")], ["my-bg-hills-dark", "bg=hills&theme=dark", W, U("my")],
  ["adm-skin-ocean", "skin=ocean&acc=blue", D, A("dash")], ["my-skin-forest", "skin=forest&acc=green&theme=dark", D, U("my")], ["my-skin-sunset", "skin=sunset&acc=orange", D, U("my")], ["my-skin-graph", "skin=graphite&acc=graphite", W, U("my")], ["my-skin-oled", "skin=oled&theme=dark", W, U("my")], ["adm-skin-sunset-dark", "skin=sunset&acc=orange&theme=dark", D, A("boxes")],
  ["adm-health", "", D, A("dash") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("#hpq").click(); await new Promise((r) => setTimeout(r, 500)); if (document.querySelectorAll(".hpwr").length < 7) throw new Error("нет расклада здоровья")'],
  ["my-look-m", "", W, U("prof") + '; await new Promise((r) => setTimeout(r, 1300)); document.querySelector("[data-pft=look]").click(); await new Promise((r) => setTimeout(r, 500)); if (document.querySelectorAll("[data-skn]").length !== 6) throw new Error("нет готовых тем")'],
  ["my-home", "", D, U("my")], ["my-home-m", "", W, U("my")], ["my-home-dark", "theme=dark", W, U("my")],
  ["my-lasso", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); const rs = document.querySelectorAll("#mlist .ml[data-mid]"), a = rs[0].querySelector(".avw").getBoundingClientRect(), z = rs[3].getBoundingClientRect(); rs[0].querySelector(".avw").dispatchEvent(new MouseEvent("mousedown", { bubbles: true, button: 0, clientX: a.left + 5, clientY: a.top + 5 })); document.dispatchEvent(new MouseEvent("mousemove", { bubbles: true, clientX: a.left + 260, clientY: z.top + 10 })); await new Promise((r) => setTimeout(r, 400))'],
  ["my-home-xl", "", [1920, 1080], U("my")], ["my-acc-xl", "", [1920, 1080], U("my") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelectorAll("#myaccs .myac")[1].click(); await new Promise((r) => setTimeout(r, 1500))'],
  ["my-fmenu-trash", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector(\'#fseg [data-f="f5"]\').dispatchEvent(new MouseEvent("contextmenu", { bubbles: true })); await new Promise((r) => setTimeout(r, 700))'],
  ["my-fmenu-own", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector(\'#fseg [data-f="f6"]\').dispatchEvent(new MouseEvent("contextmenu", { bubbles: true })); await new Promise((r) => setTimeout(r, 700))'],
  ["my-fclear-ask", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector(\'#fseg [data-f="f5"]\').dispatchEvent(new MouseEvent("contextmenu", { bubbles: true })); await new Promise((r) => setTimeout(r, 700)); document.querySelector(\'[data-fo="clear"]\').click(); await new Promise((r) => setTimeout(r, 700))'],
  ["my-fclear-ask-m", "", W, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector(\'#fseg [data-f="f5"]\').dispatchEvent(new MouseEvent("contextmenu", { bubbles: true })); await new Promise((r) => setTimeout(r, 700)); document.querySelector(\'[data-fo="clear"]\').click(); await new Promise((r) => setTimeout(r, 700))'],
  ["my-fclear-hold", "bigbin=1", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector(\'#fseg [data-f="f5"]\').dispatchEvent(new MouseEvent("contextmenu", { bubbles: true })); await new Promise((r) => setTimeout(r, 700)); document.querySelector(\'[data-fo="clear"]\').click(); await new Promise((r) => setTimeout(r, 700)); document.querySelector(\'.dk [data-a="1"]\').dispatchEvent(new PointerEvent("pointerdown", { bubbles: true })); await new Promise((r) => setTimeout(r, 400)); const hb = document.querySelector(\'.dk [data-a="1"]\'); if (!hb || !hb.classList.contains("hing")) throw new Error("удержание не началось"); hb.dispatchEvent(new PointerEvent("pointerup", { bubbles: true })); await new Promise((r) => setTimeout(r, 1500)); if (!document.querySelector(".dk")) throw new Error("окно закрылось без полного удержания")'],
  ["my-fclear-done", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector(\'#fseg [data-f="f5"]\').dispatchEvent(new MouseEvent("contextmenu", { bubbles: true })); await new Promise((r) => setTimeout(r, 700)); document.querySelector(\'[data-fo="clear"]\').click(); await new Promise((r) => setTimeout(r, 700)); document.querySelector(\'.dk [data-a="1"]\').click(); await new Promise((r) => setTimeout(r, 1100))'],
  ["my-fclear-back", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector(\'#fseg [data-f="f6"]\').dispatchEvent(new MouseEvent("contextmenu", { bubbles: true })); await new Promise((r) => setTimeout(r, 700)); document.querySelector(\'[data-fo="clear"]\').click(); await new Promise((r) => setTimeout(r, 700)); document.querySelector(\'.dk [data-a="1"]\').click(); await new Promise((r) => setTimeout(r, 1100)); if (!document.querySelector(".toast .tu") || document.querySelector(".toast .tu").textContent !== "Вернуть") throw new Error("нет «Вернуть»")'],
  ["my-fboth", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector(\'#fseg [data-f="f5"]\').dispatchEvent(new MouseEvent("contextmenu", { bubbles: true })); await new Promise((r) => setTimeout(r, 700)); document.querySelector(\'[data-fo="both"]\').click(); await new Promise((r) => setTimeout(r, 700))'],
  ["my-fdel", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector(\'#fseg [data-f="f7"]\').dispatchEvent(new MouseEvent("contextmenu", { bubbles: true })); await new Promise((r) => setTimeout(r, 700)); document.querySelector(\'[data-fo="del"]\').click(); await new Promise((r) => setTimeout(r, 700))'],
  ["my-fauto", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector(\'#fseg [data-f="f5"]\').dispatchEvent(new MouseEvent("contextmenu", { bubbles: true })); await new Promise((r) => setTimeout(r, 700)); document.querySelector(\'[data-fo="auto"]\').click(); await new Promise((r) => setTimeout(r, 700))'],
  ["my-accs", "", D, U("my") + '; await new Promise((r) => setTimeout(r, 1500)); document.querySelector(\'.myac[data-acc="anna@example.org"]\').click(); await new Promise((r) => setTimeout(r, 1500))'],
  ["my-accs-m", "", W, U("my") + '; await new Promise((r) => setTimeout(r, 1500)); document.querySelector(\'.myac[data-acc="anna@example.org"]\').click(); await new Promise((r) => setTimeout(r, 1500))'],
  ["my-acc-hdr", "", D, U("my") + '; await new Promise((r) => setTimeout(r, 1500)); document.querySelector("#hacc").click(); await new Promise((r) => setTimeout(r, 600))'],
  ["my-acc-back", "", W, U("my") + '; await new Promise((r) => setTimeout(r, 1500)); document.querySelector(\'.myac[data-acc="anna@example.org"]\').click(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector("#mbk").click(); await new Promise((r) => setTimeout(r, 1500)); if (document.querySelector(".myac.on").dataset.acc !== "") throw new Error("не вернулся к основному")'],
  ["my-acc-main", "", D, U("my") + '; await new Promise((r) => setTimeout(r, 1500)); document.querySelector(\'.myac[data-acc="anna@example.org"]\').click(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector(\'.myac[data-acc="anna@example.org"] .myst\').click(); await new Promise((r) => setTimeout(r, 1500)); if (!document.querySelector(\'.myac[data-acc="anna@example.org"] .myst.on\')) throw new Error("звёздочка не горит")'],
  ["my-acc-newdev", "mainb=anna@example.org", D, U("my") + '; await new Promise((r) => setTimeout(r, 1500)); await new Promise((r) => setTimeout(r, 1500)); if (!document.querySelector(\'.myac.on[data-acc="anna@example.org"]\')) throw new Error("на новом устройстве открылся не основной")'],
  ["my-acc-remember", "", D, U("my") + '; await new Promise((r) => setTimeout(r, 1500)); document.querySelector(\'.myac[data-acc="anna@example.org"]\').click(); await new Promise((r) => setTimeout(r, 1500)); if (String(localStorage.getItem("jsm_myacc:admin@example.com")).split("\\n")[0] !== "anna@example.org") throw new Error("выбор не запомнен")'],
  ["my-lnsug-adm", "lnadm=1", D, U("my") + '; await new Promise((r) => setTimeout(r, 1500))'],
  ["my-mail-fc", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector("[data-fc]").click(); await new Promise((r) => setTimeout(r, 500)); if (!document.querySelector(".m3.fc")) throw new Error("папки не свернулись"); if (localStorage.getItem("jsm_m3fc") !== "1") throw new Error("не запомнено")'],
  ["my-mail-fsub", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector(\'[data-fx="f6"]\').click(); await new Promise((r) => setTimeout(r, 500)); if (!document.querySelector(\'#fseg [data-f="f7"].fsub-h\')) throw new Error("подпапка не скрылась"); if (!document.querySelector(\'#fseg [data-f="f6"] .cnt\')) throw new Error("нет суммы непрочитанных")'],
  ["adm-dash-more", "", D, A("dash") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-ppm]").click(); await new Promise((r) => setTimeout(r, 300)); if (!document.querySelector(".pport.all")) throw new Error("паспорт не раскрылся")'],
  ["adm-box-mua", "", W, A("boxes") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelectorAll(".swc")[4].click(); await new Promise((r) => setTimeout(r, 1500)); const x = document.querySelector("#bmua .mua"); if (!x) throw new Error("нет программы"); x.scrollIntoView({block: "center"})'],
  ["my-mail-same", "ws=1", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1800)); const { call0, BC } = window.__f, A = { pos: 0, box: document.querySelector("#fseg .on").dataset.f }; const x = await call0("mymails", A); BC.put("mymails", A, x); const n0 = window.SAMEN || 0, y = await call0("mymails", A); if ((window.SAMEN || 0) !== n0 + 1) throw new Error("отпечаток не ушёл или не совпал"); if (!y.list || JSON.stringify(y) !== JSON.stringify(x)) throw new Error("сохранённый ответ не тот"); BC.seen(x.list.find((z) => !z.seen).id); const z = await call0("mymails", A); if (window.SAMEN !== n0 + 1 || JSON.stringify(z) !== JSON.stringify(x)) throw new Error("после правки нужен полный ответ")'],
  ["my-mail", "", D, '__mode(""); __mp()'], ["my-mail-open", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector("#mlist .ml").click(); await new Promise((r) => setTimeout(r, 1200))'],
  ["my-mail-wide1", "wideml=1", W, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector("#mlist .ml").click(); await new Promise((r) => setTimeout(r, 2200)); const f = document.querySelector("iframe.mfr"), d = f.contentDocument, q = d.documentElement; if (q.scrollWidth > q.clientWidth + 1) throw new Error("письмо шире рамки: " + q.scrollWidth + " > " + q.clientWidth); if (q.scrollHeight > f.clientHeight + 1) throw new Error("прокрутка внутри рамки"); if (f.clientHeight > d.body.getBoundingClientRect().height + 40) throw new Error("пустое место под письмом: " + f.clientHeight); if (d.body.style.zoom) throw new Error("текст уменьшен, хотя можно было сузить")'],
  ["my-mail-wide2", "wideml=2", W, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector("#mlist .ml").click(); await new Promise((r) => setTimeout(r, 2200)); const f = document.querySelector("iframe.mfr"), d = f.contentDocument, q = d.documentElement; if (q.scrollWidth > q.clientWidth + 1) throw new Error("письмо шире рамки: " + q.scrollWidth + " > " + q.clientWidth); if (q.scrollHeight > f.clientHeight + 1) throw new Error("прокрутка внутри рамки"); if (f.clientHeight > d.body.getBoundingClientRect().height + 40) throw new Error("пустое место под письмом: " + f.clientHeight); if (d.body.style.zoom) throw new Error("текст уменьшен, хотя можно было сузить")'],
  ["my-mail-wide3", "wideml=3", W, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector("#mlist .ml").click(); await new Promise((r) => setTimeout(r, 2200)); const f = document.querySelector("iframe.mfr"), d = f.contentDocument, q = d.documentElement; if (q.scrollWidth > q.clientWidth + 1) throw new Error("письмо шире рамки: " + q.scrollWidth + " > " + q.clientWidth); if (q.scrollHeight > f.clientHeight + 1) throw new Error("прокрутка внутри рамки"); if (f.clientHeight > d.body.getBoundingClientRect().height + 40) throw new Error("пустое место под письмом: " + f.clientHeight)'],
  ["my-mail-open-m", "", W, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector("#mlist .ml").click(); await new Promise((r) => setTimeout(r, 1200))'], ["my-mail-m", "", W, '__mode(""); __mp()'], ["my-mail-folders", "", W, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); const B = [...document.querySelectorAll("#mfs [data-mf]")]; const b = B.find((x) => /Спам/.test(x.textContent)); if (!b || !B.some((x) => /Корзина/.test(x.textContent))) throw new Error("нет папок над письмами"); b.click(); await new Promise((r) => setTimeout(r, 1200)); const o = document.querySelector("#mfs .on"), t = o.getBoundingClientRect(); if (!/Спам/.test(o.textContent) || !/Спам/.test(document.querySelector("#mft").textContent)) throw new Error("папка не открылась"); if (t.left < 0 || t.right > innerWidth) throw new Error("выбранная папка за краем")'], ["my-dark-mail-folders", "theme=dark", W, '__mode(""); __mp()'],
  ["my-mail-dsn", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector("#mlist .ml[data-mid=m5]").click(); await new Promise((r) => setTimeout(r, 1200))'],
  ["my-mail-img", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector("#mlist .ml[data-mid=m2]").click(); await new Promise((r) => setTimeout(r, 1500))'],
  ["my-mail-qr", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector("#mlist .ml").click(); await new Promise((r) => setTimeout(r, 1200)); document.querySelector("#mqb").click(); await new Promise((r) => setTimeout(r, 500))'],
  ["my-mail-srch", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); const q = document.querySelector("#msq"); q.focus(); q.value = "отчёт"; q.oninput(); await new Promise((r) => setTimeout(r, 1200))'],
  ["my-mail-cmp", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector(".flay").click(); await new Promise((r) => setTimeout(r, 300)); document.querySelector("[data-ly=cmp]").click(); await new Promise((r) => setTimeout(r, 400))'],
  ["my-mail-fsh-m", "", W, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector("#mft").click(); await new Promise((r) => setTimeout(r, 600))'],
  ["my-mail-sel-m", "", W, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); const r = document.querySelector("#mlist .ml .avw"); r.click(); await new Promise((r) => setTimeout(r, 400))'],
  ["my-mail-acc", "", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); const b = document.querySelector(".accd"); if (b) b.click(); await new Promise((r) => setTimeout(r, 600))'],
  // Старый WebView: у кнопок align-items:flex-start по умолчанию — картинки тем сжимались в полоску
  ["my-prof-look-old", "", W, U("prof") + '; const s = document.createElement("style"); s.textContent = "@layer ua{button{align-items:flex-start}}"; document.head.prepend(s); await new Promise((r) => setTimeout(r, 1300)); document.querySelector("[data-pft=look]").click(); await new Promise((r) => setTimeout(r, 500)); const p = document.querySelector(".skp"); if (p.offsetWidth < 60) throw new Error("превью темы сжато: " + p.offsetWidth); window.scrollTo(0, 430); await new Promise((r) => setTimeout(r, 500)); '],
  ["my-prof", "", D, U("prof")], ["my-prof-m", "", W, U("prof")], ["my-web", "", W, U("prof") + '; await new Promise((r) => setTimeout(r, 1500)); document.querySelector("[data-pft=sec]").click(); document.querySelector("#pfweb").scrollIntoView()'], ["my-2fa", "", W, U("prof") + "; await new Promise((r) => setTimeout(r, 1200)); __f.tfaSetup(() => {})"],
  ["my-prof-dark", "theme=dark", D, U("prof")], ["my-prof-full", "full=1", W, U("prof")],
  ["my-prof-av", "", W, U("prof") + '; await new Promise((r) => setTimeout(r, 1300)); document.querySelector(".pfav").click()'],
  ["my-prof-bday", "", W, U("prof") + '; await new Promise((r) => setTimeout(r, 1300)); document.querySelector("#pbb").click()'],
  ["my-prof-mini", "", W, U("prof") + '; await new Promise((r) => setTimeout(r, 1300)); window.scrollTo(0, 900); await new Promise((r) => setTimeout(r, 500))'],
  ["my-prof-space", "", W, U("prof") + '; await new Promise((r) => setTimeout(r, 1300)); document.querySelector("#pfspace").scrollIntoView()'],
  ["my-prof-wide", "full=1&links=1", [1920, 1040], U("prof") + '; await new Promise((r) => setTimeout(r, 1500)); if (document.querySelector("#pzo").hidden) throw new Error("не видно других ящиков"); if (!document.querySelector("#pfspd .pzf")) throw new Error("нет места по папкам")'],
  ["my-prof-edit", "full=1&cov=sea", D, U("prof") + '; await new Promise((r) => setTimeout(r, 1300)); document.querySelector(".pzt[data-pe=name]").click(); if (!document.querySelector("#pzed #pnm")) throw new Error("правка имени не открылась")'],
  ["my-prof-cov", "cov=forest", D, U("prof") + '; await new Promise((r) => setTimeout(r, 1300)); document.querySelector("#pzed0").click(); await new Promise((r) => setTimeout(r, 500)); document.querySelector("[data-cv=night]").click(); await new Promise((r) => setTimeout(r, 1200)); if (!document.querySelector("#pzh.c-night")) throw new Error("обложка не сменилась")'],
  ["my-prof-pv", "", D, A("boxes") + '; __pv("anna@example.com", "Анна Смирнова"); await new Promise((r) => setTimeout(r, 900)); const sk = [...document.querySelectorAll("button")].find((b) => b.textContent === "Пропустить"); if (sk) sk.click(); await __go("prof"); await new Promise((r) => setTimeout(r, 1500)); if (!document.querySelector("#pzme") || document.querySelector("#pzed0")) throw new Error("профиль в просмотре")'],
  ["my-prof-win", "full=1&fest=1", D, U("prof")], ["my-prof-days0", "days0=1", W, U("prof") + '; await new Promise((r) => setTimeout(r, 1300)); document.querySelector("#pfst").scrollIntoView()'],
  ["my-prof-look", "", W, U("prof") + '; await new Promise((r) => setTimeout(r, 1300)); document.querySelector("[data-pft=look]").click(); document.querySelector("#pflook").scrollIntoView()'],
  ["my-prof-sec", "", D, U("prof") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelector("[data-pft=sec]").click()'],
  ["my-prof-lookd", "", D, U("prof") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelector("[data-pft=look]").click()'],
  ["adm-boxes-cmp", "", D, 'localStorage.setItem("jsm_pref", JSON.stringify({ adn: "1", still: "1" })); await __f.loadPrefs(); ' + A("boxes") + '; if (!document.documentElement.classList.contains("admd")) throw new Error("плотность не включилась")'],
  ["my-setup", "", D, U("setup")],
  ["my-setup-wait", "conn=0", D, U("setup") + '; await new Promise((r) => setTimeout(r, 1200)); if (!/Ждём/.test(document.querySelector("#conn").textContent)) throw new Error("нет ожидания")'],
  ["my-setup-trouble", "ipbl=1", W, U("setup") + '; await new Promise((r) => setTimeout(r, 1200)); const d = document.querySelector("#trb details"); d.open = true; document.querySelector("#ipck").click(); await new Promise((r) => setTimeout(r, 700)); if (!document.querySelector("#ipub")) throw new Error("нет кнопки снятия"); document.querySelector("#trb").scrollIntoView()'],
  ["my-setup-canary", "", W, U("setup") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-p=iphone]").click(); await new Promise((r) => setTimeout(r, 500)); document.querySelector("[data-cl=canary]").click(); await new Promise((r) => setTimeout(r, 500)); if (!/IMAP/.test(document.querySelector(".steps").textContent)) throw new Error("нет шагов Canary"); document.querySelector(".clis").scrollIntoView()'], ["my-setup-m", "", W, U("setup")],
  ["my-compose", "", D, '__mode(""); __c({})'], ["typed", "", W, '__f.askTyped("Удалить ящик навсегда?", "Письма удалятся.", "ivan@example.com", "Удалить")'],
  ["typed-part", "", W, '__f.askTyped("Удалить ящик навсегда?", "Письма удалятся.", "ivan@example.com", "Удалить"); await new Promise((r) => setTimeout(r, 300)); const i = document.querySelector(".askin"); i.value = "ivan@exa"; i.dispatchEvent(new Event("input")); await new Promise((r) => setTimeout(r, 400))'],
  ["adm-access-m-end", "", W, A("c_access") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-act=ntf]").click(); await new Promise((r) => setTimeout(r, 900)); window.scrollTo(0, document.body.scrollHeight); await new Promise((r) => setTimeout(r, 500))'],
  ["en-home", "lang=en", D, U("my")], ["en-mail", "lang=en", W, '__mode(""); __mp()'], ["en-prof", "lang=en", W, U("prof")], ["en-setup", "lang=en", D, U("setup")], ["en-login", "s=login&lang=en", D, ""],
  ["adm-events-slot", "", D, A("events") + '; await new Promise((r) => setTimeout(r, 900)); const b = [...document.querySelectorAll(".evch [data-ti]:not(.z)")].pop(), n0 = document.querySelectorAll(".ev").length; b.click(); await new Promise((r) => setTimeout(r, 900)); if (!document.querySelector("#evhx")) throw new Error("нет метки времени"); if (document.querySelectorAll(".ev").length >= n0) throw new Error("список не сузился")'],
  ["adm-logins-slot", "", W, A("logins") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector(".tbs [data-ti=\'20\']").click(); if (!/удачных/.test(document.querySelector("#lgn").textContent)) throw new Error("нет подписи столбика")'],
  ["adm-stats-back", "", W, A("r_stats") + '; await new Promise((r) => setTimeout(r, 900)); if (!document.querySelector(".tabs [data-t=c_more]").classList.contains("on")) throw new Error("внизу подсвечено не «Ещё»"); document.querySelector("#hbk").click(); await new Promise((r) => setTimeout(r, 900)); if (document.querySelector("#ttl").textContent !== "Настройки" || !document.querySelector("#hbk").hidden) throw new Error("«назад» не вернул к настройкам")'],
  ["adm-boxes-more-m", "", W, A("boxes") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("#bxut").click(); await new Promise((r) => setTimeout(r, 400)); if (!document.querySelector(".bsts").offsetHeight) throw new Error("сводка не раскрылась")'],
  ["adm-dns-act-m", "", W, A("c_dns") + '; await new Promise((r) => setTimeout(r, 1300)); document.querySelector(".brws,.rws").scrollIntoView()'], ["adm-bkp-top", "bk=1", D, A("c_backup")],
  ["en-bkp", "lang=en&bk=1", D, A("c_backup")], ["en-dns", "lang=en", D, A("c_dns")], ["en-upd", "lang=en", D, A("c_upd")],
  ["en-dash", "lang=en", D, A("dash")], ["en-boxes", "lang=en", D, A("boxes")], ["en-events", "lang=en", D, A("events")], ["en-guard", "lang=en", D, A("c_guard")],
  ["en-wm", "lang=en", D, A("c_wm")], ["en-stats", "lang=en", D, A("r_stats")], ["en-audit", "lang=en", D, A("r_audit")], ["en-trace", "lang=en", D, A("r_trace")], ["en-people", "lang=en", D, A("people")], ["en-access", "lang=en", D, A("c_access")], ["en-upd", "lang=en", D, A("c_upd")], ["en-server", "lang=en", D, A("c_server")], ["en-backup", "lang=en", D, A("c_backup")],
  ["en-open", "lang=en", D, '__mode(""); __mp(); await new Promise((r) => setTimeout(r, 1500)); document.querySelector("#mlist .ml").click(); await new Promise((r) => setTimeout(r, 1200))'], ["en-compose", "lang=en", D, '__mode(""); __c({})'],
  ["en-news", "lang=en&later=1", D, U("my") + '; await new Promise((r) => setTimeout(r, 900)); __f.newsPage(); await new Promise((r) => setTimeout(r, 700))'],
  ["en-news-ed", "lang=en", D, A("c_upd") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("#nwa").click(); await new Promise((r) => setTimeout(r, 500)); document.querySelector("[data-am=sel]").click(); document.querySelector("[data-tg=nwp]").click(); await new Promise((r) => setTimeout(r, 400))'],
  ["en-news-btn", "lang=en", D, A("c_upd") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("#nwa").click(); await new Promise((r) => setTimeout(r, 500)); document.querySelector("[data-md=g]").click(); await new Promise((r) => setTimeout(r, 400))'],
  ["reg-mini-inv", "newinv=1", W, 'await new Promise((r) => setTimeout(r, 900)); const b = document.querySelectorAll("#rd [data-d]"); if (b.length !== 2) throw new Error("нет выбора домена"); if (!document.querySelector(".invb")) throw new Error("нет плашки приглашения"); b[1].click(); if (document.querySelector(".rdom").textContent !== "@example.org") throw new Error("домен не сменился")'], ["en-reg-mini-inv", "newinv=1&lang=en", W, ""],
  ["en-reg", "s=login&lang=en", W, '__f.vLogin("reg")'], ["en-home-m", "lang=en", W, U("my")],
  ["lc-page", "s=login&lc=0123456789abcdef01234567&v=no", W, ""], ["lc-page-d", "s=login&lc=0123456789abcdef01234567", D, ""],
  ["lc-page-done", "s=login&lc=0123456789abcdef01234567&v=no", W, 'await new Promise((r) => setTimeout(r, 900)); window.confirm = () => true; document.querySelector("[data-lv=no]").click(); await new Promise((r) => setTimeout(r, 400)); const y = [...document.querySelectorAll(".askm button")].pop(); if (y) y.click(); await new Promise((r) => setTimeout(r, 900))'],
  ["my-acct", "", D, U("my") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector(".sbu").click(); await new Promise((r) => setTimeout(r, 900))'],
  ["my-acct-m", "", W, U("my") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("#hav").click(); await new Promise((r) => setTimeout(r, 900))'],
  ["my-setup-lnk", "", W, U("setup") + '; await new Promise((r) => setTimeout(r, 900)); const c = document.querySelector("#stlnk"); if (c) c.scrollIntoView()'],
  ["my-lc", "", W, U("my") + '; await new Promise((r) => setTimeout(r, 1800)); const c = document.querySelector(".lcc"); if (c) c.scrollIntoView()'],
  ["adm-access-bot", "", D, A("c_access") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-act=bot]").click(); await new Promise((r) => setTimeout(r, 1500)); const c = document.querySelector("#cfgb"); if (c) c.scrollIntoView({ block: "center" })'],
  ["adm-dark-boxes", "theme=dark", D, A("boxes")], ["adm-dark-events", "theme=dark", D, A("events")], ["adm-dark-cfg", "theme=dark", D, A("c_server")], ["adm-server-m", "", W, A("c_server")], ["adm-dark-stats", "theme=dark", D, A("r_stats")],
  // Новая админка: всё хорошо, бэкап настроен, сутки по часам, карточки ящиков, плитки настроек
  ["adm-dash-good", "good=1&bk=1", D, A("dash") + '; await new Promise((r) => setTimeout(r, 900)); if (!document.querySelector(".dcv.l-ok")) throw new Error("обложка не зелёная"); document.querySelector("[data-r=\'1\']").click(); if (!document.querySelector(".flwp")) throw new Error("нет графика за сутки")'],
  ["adm-dash-nohr", "nohr=1&bk=1", W, A("dash") + '; await new Promise((r) => setTimeout(r, 900)); document.querySelector("[data-r=\'1\']").click(); if (!document.querySelector(".flno")) throw new Error("нет пояснения про часы"); document.querySelector("#mailcard").scrollIntoView()'],
  ["adm-bkp", "bk=1", D, A("c_backup") + '; await new Promise((r) => setTimeout(r, 1200)); if (document.querySelectorAll(".bkd.has").length !== 16 || !document.querySelector(".bkd.gone")) throw new Error("календарь копий"); const b = document.querySelectorAll("[data-bks]")[3]; b.click(); if (document.querySelector("#rss").value !== b.dataset.bks) throw new Error("копия не выбрана")'],
  ["adm-bkp-m", "bk=1&theme=dark", W, A("c_backup") + '; await new Promise((r) => setTimeout(r, 1200))'],
  ["adm-boxes-k", "", D, 'localStorage.setItem("jsm_pref", JSON.stringify({ bxv: "c" })); await __f.loadPrefs(); ' + A("boxes") + '; await new Promise((r) => setTimeout(r, 1200)); if (document.querySelectorAll(".bxk").length < 4) throw new Error("нет карточек ящиков")'],
  ["adm-boxes-k-m", "", W, 'localStorage.setItem("jsm_pref", JSON.stringify({ bxv: "c" })); await __f.loadPrefs(); ' + A("boxes") + '; await new Promise((r) => setTimeout(r, 1200))'],
  ["adm-tiles", "", D, A("c_more")], ["adm-people-m", "", W, A("people")], ["adm-guard-m", "", W, A("c_guard")], ["adm-dns-list-m", "", W, A("c_dns") + '; await new Promise((r) => setTimeout(r, 900))'], ["adm-dark-guard", "theme=dark", D, A("c_guard")], ["adm-dark-bk", "theme=dark", D, A("c_backup")], ["adm-stats-nohr", "nohr=1", W, A("r_stats")],
  ["adm-wm", "", D, A("c_wm")], ["adm-wm-m", "", W, A("c_wm")], ["adm-access", "", D, A("c_access")], ["adm-access-m", "", W, A("c_access")], ["adm-upd-cfg", "", D, A("c_upd")], ["adm-guard", "", D, A("c_guard")], ["adm-guard-av", "av=1", D, A("c_guard")],
  ["adm-dns-ring", "twodom=1", D, A("c_dns") + '; await new Promise((r) => setTimeout(r, 1500))'],
  ["login-lnk", "s=login&lnkfail=1", W, 'await new Promise((r) => setTimeout(r, 900)); document.querySelector("#lga").value = "admin@example.org"; document.querySelector("#lgp").value = "secret-pass"; document.querySelector("#lgo").click(); await new Promise((r) => setTimeout(r, 900))'],
  ["adm-create", "", D, A("dash") + '; await new Promise((r) => setTimeout(r, 700)); document.querySelector("#hnew").click(); await new Promise((r) => setTimeout(r, 400)); if (!document.querySelector(".qmenu")) throw new Error("нет меню")'],
  ["adm-search", "", D, A("dash") + '; await new Promise((r) => setTimeout(r, 700)); const q = document.querySelector("#hsq"); q.focus(); q.value = "an"; q.dispatchEvent(new Event("input")); await new Promise((r) => setTimeout(r, 700)); if (!document.querySelector(".gsd")) throw new Error("нет результатов")'],
  ["my-logmap", "", D, U("prof") + '; await new Promise((r) => setTimeout(r, 1200)); document.querySelector("[data-pft=dev]").click(); if (!document.querySelector(".lmr")) throw new Error("нет карты входов")'],
  // Внутри MAX (данные входа в адресе) скрипт MAX загружен и прочитан; на сайте его нет вовсе
  ["max-in", "x=1#WebAppData=user%3D%257B%2522id%2522%253A1%257D%26hash%3Dabc&WebAppPlatform=web", W, 'if (!window.WebApp || !window.WebApp.initData) throw new Error("данные MAX не прочитаны"); if (!document.querySelector("#tabs button")) throw new Error("панель не открылась")'],
  ["max-out", "s=login", W, 'if (window.WebApp || document.querySelector("script[src*=max-web-app]")) throw new Error("на сайте загружен скрипт MAX"); if (!document.querySelector("input[type=password]")) throw new Error("нет формы входа")'],
  ["login", "s=login", W, ""], ["login-d", "s=login", D, ""],
  ["privacy", "s=login", W, 'await new Promise((r) => setTimeout(r, 900)); document.querySelector("#lgpv").click(); await new Promise((r) => setTimeout(r, 500)); if (!document.querySelector(".pvl")) throw new Error("нет окна")'],
  ["login-back", "s=login&lastbox=1", W, ""], ["login-back-d", "s=login&lastbox=1", D, ""],
  ["login-err", "s=login", W, 'await new Promise((r) => setTimeout(r, 900)); document.querySelector("#lgo").click(); await new Promise((r) => setTimeout(r, 500)); if (document.querySelector("#lgerr").hidden) throw new Error("ошибка не у формы")'],
  ["login-sug", "s=login", W, 'await new Promise((r) => setTimeout(r, 900)); const a = document.querySelector("#lga"); a.focus(); a.value = "ivan"; a.dispatchEvent(new Event("input")); await new Promise((r) => setTimeout(r, 300)); document.querySelector(\'[data-ft="2"]\').click(); await new Promise((r) => setTimeout(r, 300))'], ["login-2fa", "s=login", W, '__f.tfaStep({ addr: "ivan@example.com", pass: "x" }, () => {})'],
];
const want = process.argv[2] || "";
const chrome = process.env.CHROME || ["/usr/bin/google-chrome", "/usr/bin/chromium", "/usr/bin/chromium-browser", "C:/Program Files/Google/Chrome/Application/chrome.exe", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"].find(existsSync);
if (!chrome) throw new Error("Chrome не найден — укажите CHROME=путь");
// Часы страницы: 21.12.2026 12:00 МСК (hour=N, mon=N в адресе — другой час и месяц), дальше идут как обычно
const FIXED_TIME = "(() => { const R = Date, q = /[?&]hour=(\\d+)/.exec(location.search), mo = /[?&]mon=(\\d+)/.exec(location.search), dy = /[?&]day=(\\d+)/.exec(location.search), mi = /[?&]min=(\\d+)/.exec(location.search), base = R.UTC(2026, mo ? mo[1] - 1 : 11, dy ? +dy[1] : 21, q ? q[1] - 3 : 9, mi ? +mi[1] : 0, mi ? 54 : 0), t0 = R.now(), now = () => base + (R.now() - t0);" +
  " class D extends R { constructor(...a) { if (a.length) super(...a); else super(now()); } static now() { return now(); } } window.Date = D; })();";
let AXE = "";
if (process.env.CONTRAST !== "0") { const f = join(HERE, "node_modules", "axe-core", "axe.min.js"); if (existsSync(f)) AXE = readFileSync(f, "utf8"); }
const CONTRAST = [];
// axe в странице: только color-contrast (без карточки ящика .mci — сквозь 3D-переворот axe видит фон страницы
// вместо градиента и ошибается), итог — [{ t: селектор, r: контраст, n: нужный, fg, bg }]
const AXE_RUN = '(async () => { const r = await axe.run({ exclude: [[".mci"]] }, { runOnly: { type: "rule", values: ["color-contrast"] }, resultTypes: ["violations"] });' +
  ' return JSON.stringify(((r.violations[0] || {}).nodes || []).map((n) => { const d = ((n.any || [])[0] || {}).data || {};' +
  ' return { t: n.target.join(" "), r: d.contrastRatio || 0, n: d.expectedContrastRatio || "", fg: d.fgColor || "", bg: d.bgColor || "", s: (n.html || "").replace(/\\s+/g, " ").slice(0, 90) }; })); })()';
// Вёрстка всей страницы (и ниже экрана): текст вылез за свою рамку, соседи наехали друг на друга, значок слипся с подписью,
// ссылка осталась «браузерной» синей, страница шире окна. Итог — ["вид: где — текст"]
const LAYOUT = [];
const LAY_RUN = `(() => {
  const out = new Set(), cs = (x) => getComputedStyle(x), nm = (x) => x.tagName.toLowerCase() + (x.id ? "#" + x.id : "") + [...x.classList].slice(0, 3).map((c) => "." + c).join("");
  const vis = (x) => { const r = x.getBoundingClientRect(); return r.width > 1 && r.height > 1 && x.checkVisibility({ opacityProperty: true, visibilityProperty: true }); };
  const add = (k, x) => out.add(k + ": " + (x.parentElement ? nm(x.parentElement) + " > " : "") + nm(x) + " — " + (x.textContent || "").replace(/\\s+/g, " ").trim().slice(0, 50));
  const clip = (x, r) => { for (let p = x; p && p !== document.body; p = p.parentElement) { const s = cs(p); if (s.overflowX !== "visible") { const q = p.getBoundingClientRect(); if (r.right > q.right + 1 || r.left < q.left - 1) return true; } } return false; };
  if (document.documentElement.scrollWidth > innerWidth + 1) out.add("страница шире окна: " + document.documentElement.scrollWidth);
  // Открытое окно без содержимого: на снимке пусто, а ошибок JS нет (так ушла в выпуск пустая форма письма)
  for (const x of document.querySelectorAll(".page > .pgc, .modal > .sheet, #main")) {
    if (x.id === "main" && (document.querySelector(".page.full") || !x.checkVisibility())) continue;
    const some = [...x.querySelectorAll("*")].some((c) => /^(INPUT|TEXTAREA|SELECT|IMG|VIDEO|CANVAS|IFRAME)$/.test(c.tagName) ? vis(c) : [...c.childNodes].some((n) => n.nodeType === 3 && n.nodeValue.trim()) && vis(c));
    if (!some) out.add("ПУСТО: " + (x.parentElement ? nm(x.parentElement) + " > " : "") + nm(x));
  }
  for (const x of document.body.querySelectorAll("*")) {
    if (x.closest("svg,script,style,iframe,.mbody,.mhtml,.mci,.blur") || !vis(x)) continue;
    const s = cs(x), b = x.getBoundingClientRect();
    if (x.tagName === "A" && /^rgb\\((0, 0, 238|158, 158, 255)\\)$/.test(s.color) && x.textContent.trim()) add("синяя ссылка", x);
    const boxed = s.backgroundColor !== "rgba(0, 0, 0, 0)" || parseFloat(s.borderLeftWidth) > 0;
    let prev = null;
    for (const n of x.childNodes) {
      if (n.nodeType === 3 && n.nodeValue.trim()) {
        const g = document.createRange(); g.selectNodeContents(n); const r = g.getBoundingClientRect();
        if (parseFloat(s.fontSize) < 1) continue;
        if (boxed && (r.right > b.right + 1 || r.left < b.left - 1) && !clip(x, r) && s.overflowX === "visible") add("текст за рамкой", x);
        if (!boxed && s.whiteSpace === "nowrap" && s.display !== "inline" && s.overflowX === "visible" && r.right > b.right + 2 && x.nextElementSibling && vis(x.nextElementSibling)) { const q = x.nextElementSibling.getBoundingClientRect(); if (r.right > q.left + 1 && r.left < q.right && r.bottom > q.top && r.top < q.bottom) add("текст на соседе", x); }
        if (prev && prev.matches && prev.matches("svg.ico") && !/^\\s/.test(n.nodeValue)) { const q = prev.getBoundingClientRect(); if (q.width && r.top < q.bottom && r.bottom > q.top && r.left - q.right < 2 && r.left >= q.left) add("значок слипся", x); }
      }
      if (n.nodeType === 1 || (n.nodeType === 3 && n.nodeValue.trim())) prev = n;
    }
    const kids = [...x.children].filter((c) => !c.closest("svg") && vis(c) && !/absolute|fixed|sticky/.test(cs(c).position) && cs(c).transform === "none" && cs(c).float === "none");
    for (let i = 1; i < kids.length; i++) {
      const p = kids[i - 1].getBoundingClientRect(), q = kids[i].getBoundingClientRect(), m = cs(kids[i]), l = cs(kids[i - 1]);
      if ([m.marginLeft, m.marginTop, l.marginRight, l.marginBottom].some((v) => parseFloat(v) < 0) || m.display === "inline" || l.display === "inline") continue;
      if (Math.min(p.right, q.right) - Math.max(p.left, q.left) > 2 && Math.min(p.bottom, q.bottom) - Math.max(p.top, q.top) > 2) add("наезжает на соседа", kids[i]);
    }
    if (/^(BUTTON|A)$/.test(x.tagName) && boxed && x.parentElement) { const q = x.parentElement.getBoundingClientRect(), t = cs(x.parentElement); if (t.display !== "contents" && t.overflowX === "visible" && !/absolute|fixed/.test(s.position) && b.right > q.right + 2 && !clip(x, b)) add("кнопка за краем", x); }
  }
  return JSON.stringify([...out]);
})()`;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
// Перевод: на экранах lang=en собираем видимый текст, оставшийся по-русски. Тексты писем, поля ввода и
// данные подставного сервера (имена, темы писем — они и не переводятся) не считаются
const UIW = new Set(["Сервер", "Очередь", "ваш", "Блокировки", "Когда", "Почта", "Входящие", "проблемы", "Готово", "Открыть", "Домены и DNS", "Оповещения", "Бот MAX", "SPF не найден", "Проверка: 1 проблема", "Присылаю в MAX: проблемы, бэкапы, входы с новых мест."]);
const I18N = new Map(), MOCKTXT = readFileSync(join(HERE, "mock.js"), "utf8");
const I18N_RUN = '(() => { const SK = "[data-noen], .mbody, .mhtml, iframe, script, style, textarea, input, select, [contenteditable]", SA = "[data-noen], .mbody, .mhtml, iframe", out = new Set();' +
  ' const vis = (el) => el.getClientRects().length && getComputedStyle(el).visibility !== "hidden";' +
  ' const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT); let n;' +
  ' while ((n = w.nextNode())) { const t = n.nodeValue.replace(/\\s+/g, " ").trim(), p = n.parentElement; if (t && /[а-яё]/i.test(t) && p && !p.closest(SK) && vis(p)) out.add(t); }' +
  ' document.querySelectorAll("[placeholder],[title],[aria-label]").forEach((el) => { if (el.closest(SA)) return; for (const a of ["placeholder", "title", "aria-label"]) { const v = el.getAttribute(a); if (v && /[а-яё]/i.test(v)) out.add(a + ": " + v); } });' +
  ' return JSON.stringify([...out]); })()';

// Порт у каждого экрана свой: несколько Chrome работают одновременно; у каждой части (UI_SHARD) — своя тысяча портов,
// иначе части на одной машине подключаются к чужому браузеру
let PORT = 9300 + ((parseInt(process.env.UI_SHARD, 10) || 1) - 1) * 1000 + Math.floor(Math.random() * 400);
async function shoot([name, qs, [w, h], act]) {
  const port = PORT++, prof = mkdtempSync(join(tmpdir(), "jsm-ui-"));
  const ch = spawn(chrome, ["--headless=new", "--disable-gpu", "--no-sandbox", "--no-first-run", "--allow-file-access-from-files", `--remote-debugging-port=${port}`, `--user-data-dir=${prof}`, `--window-size=${w},${h}`, "about:blank"], { stdio: "ignore" });
  try {
    let tabs = [];
    for (let i = 0; i < 75 && !tabs.length; i++) { try { tabs = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).filter((x) => x.type === "page"); } catch (x) { /* ещё стартует */ } if (!tabs.length) await sleep(200); }
    if (!tabs.length) throw new Error("Chrome не запустился");
    const ws = new WebSocket(tabs[0].webSocketDebuggerUrl);
    await new Promise((r, j) => { ws.onopen = r; ws.onerror = j; });
    let id = 0; const wait = {}, errs = [];
    ws.onmessage = (m) => {
      const d = JSON.parse(m.data);
      if (d.id && wait[d.id]) { wait[d.id](d); delete wait[d.id]; }
      if (d.method === "Runtime.exceptionThrown") { const x = d.params.exceptionDetails; errs.push((x.exception && x.exception.description) || x.text); }
      if (d.method === "Runtime.consoleAPICalled" && d.params.type === "error") errs.push("console.error: " + d.params.args.map((a) => a.value || a.description).join(" "));
    };
    const cmd = (method, params) => new Promise((r, j) => { const i = ++id, tm = setTimeout(() => j(new Error(method + ": нет ответа 60 секунд")), 60000); wait[i] = (d) => { clearTimeout(tm); r(d); }; ws.send(JSON.stringify({ id: i, method, params: params || {} })); });
    await cmd("Runtime.enable"); await cmd("Page.enable");
    await cmd("Emulation.setDeviceMetricsOverride", { width: w, height: Number(process.env.UI_H) || h, deviceScaleFactor: 1, mobile: w < 600 });
    if (w < 600) await cmd("Emulation.setTouchEmulationEnabled", { enabled: true });
    // Одно и то же время и часовой пояс при каждом запуске — скриншоты сравниваются с эталоном (diff.mjs)
    await cmd("Emulation.setTimezoneOverride", { timezoneId: "Europe/Moscow" });
    await cmd("Page.addScriptToEvaluateOnNewDocument", { source: FIXED_TIME });
    await cmd("Page.navigate", { url: PAGE + (qs ? "?" + qs : "") });
    // Ждём саму страницу, а не время: на занятой машине она грузится дольше (раньше падало «__mode is not defined»)
    let ready = false;
    for (let i = 0; i < 200 && !ready; i++) {
      const r = await cmd("Runtime.evaluate", { expression: 'typeof window.__mode === "function" && document.readyState === "complete"', returnByValue: true });
      ready = !!(r.result && r.result.result && r.result.result.value); if (!ready) await sleep(100);
    }
    if (!ready) throw new Error("страница не загрузилась за 20 секунд");
    await sleep(2300);
    if (act) {
      const r = await cmd("Runtime.evaluate", { expression: "(async () => { " + act + " })()", awaitPromise: true });
      if (r.result && r.result.exceptionDetails) errs.push("действие: " + ((r.result.exceptionDetails.exception || {}).description || r.result.exceptionDetails.text));
      await sleep(1800);
    }
    if (/(^|&)lang=en(&|$)/.test(qs)) {
      const r = await cmd("Runtime.evaluate", { expression: I18N_RUN, returnByValue: true });
      const v = r.result && r.result.result && r.result.result.value;
      for (const t of v ? JSON.parse(v) : []) { const b = t.replace(/^(placeholder|title|aria-label): /, ""); // Подставные имена, темы и инициалы — не перевод; слова панели, которые просто встретились в mock.js, — считаются
        const ini = /^[А-ЯЁ]{1,2}$/.test(b) || /^(Good afternoon, Админ!?|· Отдел продаж|Дежурные|Книжный клуб, .*|Что нового в почте ✨|«С уважением.*|Reply to Анна.*|(Админ|Мария) [a-z].*|me, Иван Петров.*|Do not send to: Дежурные)$/.test(b), kid = b.split(" · ").every((x) => !/[а-яё]/i.test(x) || MOCKTXT.includes('"' + x + '"') || /Админ Админов|С уважением/.test(x));
        if (!ini && !(kid && !UIW.has(b))) { if (!I18N.has(t)) I18N.set(t, []); I18N.get(t).push(name); } }
    }
    const shot = await cmd("Page.captureScreenshot", { format: "png" });
    writeFileSync(join(OUT, name + ".png"), Buffer.from(shot.result.data, "base64"));
    {
      const r = await cmd("Runtime.evaluate", { expression: LAY_RUN, returnByValue: true }), v = r.result && r.result.result && r.result.result.value;
      if (v) for (const t of JSON.parse(v)) { LAYOUT.push([t, name]); if (t.startsWith("ПУСТО")) errs.push("пустое окно — " + t.slice(7)); } else errs.push("проверка вёрстки: " + JSON.stringify(r.result).slice(0, 300));
    }
    if (AXE) {
      await cmd("Runtime.evaluate", { expression: AXE });
      const r = await cmd("Runtime.evaluate", { expression: AXE_RUN, awaitPromise: true, returnByValue: true });
      const v = r.result && r.result.result && r.result.result.value;
      if (v) for (const x of JSON.parse(v)) { CONTRAST.push({ scr: name, ...x }); if (x.r && x.r < 3) errs.push(`контраст ${x.r}:1 (${x.fg} на ${x.bg}) — ${x.t}`); }
      else errs.push("axe не отработал: " + JSON.stringify((r.result && r.result.exceptionDetails) || r).slice(0, 200));
    }
    ws.close();
    return errs;
  } finally { ch.kill(); }
}

let bad = 0;
// Часть экранов: UI_SHARD=2/4 — вторая из четырёх (в CI части снимаются на разных машинах)
const [SHI, SHN] = (process.env.UI_SHARD || "1/1").split("/").map(Number);
if (!(SHN >= 1 && SHI >= 1 && SHI <= SHN)) { console.log("UI_SHARD: нужно N/M, например 2/4"); process.exit(1); }
// Сколько экранов снимать сразу: на машине от 16 ядер — 12, иначе четверть ядер (на слабой — по одному); задать самому — UI_JOBS=N
const JOBS = Math.max(1, Number(process.env.UI_JOBS) || (cpus().length >= 16 ? 12 : Math.floor(cpus().length / 4))), queue = SC.filter((x) => want.split(",").some((w) => x[0].includes(w))).filter((x, i) => i % SHN === SHI - 1);
await Promise.all(Array.from({ length: JOBS }, async () => { for (let s; (s = queue.shift());) {
  let errs;
  // Занятая машина не успела запустить Chrome — это не ошибка страницы: пробуем ещё раз (только в этом случае)
  for (let n = 0; n < 2; n++) {
    try { errs = await shoot(s); } catch (x) { errs = [String(x && x.message || x)]; }
    if (errs[0] !== "Chrome не запустился") break;
    if (!n) console.log("↻ " + s[0] + ": Chrome не запустился, ещё попытка");
  }
  if (errs.length) { bad++; console.log("✖ " + s[0] + "\n    " + errs.join("\n    ")); } else console.log("✔ " + s[0]);
} }));
if (AXE) {
  writeFileSync(join(OUT, "contrast.txt"), CONTRAST.map((x) => `${x.scr}\t${x.r}:1 (нужно ${x.n})\t${x.fg} на ${x.bg}\t${x.t}\t${x.s}`).join("\n") + "\n");
  console.log(`Контраст: замечаний ${CONTRAST.length}, из них ниже 3:1 — ${CONTRAST.filter((x) => x.r && x.r < 3).length} (tests/ui/out/contrast.txt)`);
} else if (process.env.CONTRAST !== "0") console.log("Контраст не проверялся: нет axe-core (cd tests/ui && npm i --no-save axe-core)");
if (SC.some((x) => want.split(",").some((w) => x[0].includes(w)) && /lang=en/.test(x[1]))) {
  writeFileSync(join(OUT, "i18n.txt"), [...I18N].map(([t, s]) => `${t}\t${[...new Set(s)].join(", ")}`).sort().join("\n") + "\n");
  console.log(`Перевод: на английских экранах осталось по-русски фраз — ${I18N.size} (tests/ui/out/i18n.txt)`);
}
{
  const by = new Map(); for (const [t, n] of LAYOUT) by.set(t, [...(by.get(t) || []), n]);
  writeFileSync(join(OUT, "layout.txt"), [...by].map(([t, n]) => `${t}\t${n.join(", ")}`).sort().join("\n") + "\n");
  console.log(`Вёрстка: замечаний — ${by.size} (tests/ui/out/layout.txt)`);
}
console.log(bad ? `Экранов с ошибками: ${bad}` : "Ошибок JS нет. Скриншоты: tests/ui/out");
process.exit(bad ? 1 : 0);
