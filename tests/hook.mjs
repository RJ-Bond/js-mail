// Приёмник js-mail-hook без Docker: страница и её CSP, вход сайта в cookie (HttpOnly), выход.
// Запуск: node tests/hook.mjs   (нужен только node; сервер js-mail изображает этот скрипт — отвечает на файлы запросов)
import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import crypto from "node:crypto";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const sp = fs.mkdtempSync(path.join(os.tmpdir(), "jsm-hook-"));
const port = 18000 + Math.floor(Math.random() * 1000);
const base = "http://127.0.0.1:" + port + "/js-mail-app/";
const INL = 'document.title = "t";', INL2 = "window.x = 1;";
fs.mkdirSync(path.join(sp, "app"), { recursive: true });
fs.writeFileSync(path.join(sp, "app", "index.html"), "<!DOCTYPE html><html><head><title>x</title><script src=\"https://st.max.ru/js/max-web-app.js\"></script></head><body><script>" + INL + "</script><script>" + INL2 + "</script></body></html>");

const hook = spawn(process.execPath, [path.join(root, "src", "hook", "hook.js")], {
  env: { ...process.env, JSM_SPOOL: sp, JSM_PORT: String(port), WEB_ON: "1", HOOK_SECRET: "test-secret-0123456789", HOOK_PATH: "x" },
  stdio: ["ignore", "inherit", "inherit"],
});

// Сервер js-mail: берёт файл из req/, кладёт ответ в resp/
const seen = new Set();
const srv = setInterval(() => {
  let list = [];
  try { list = fs.readdirSync(path.join(sp, "req")).filter((f) => f.endsWith(".json")); } catch (e) { return; }
  for (const f of list) {
    if (seen.has(f)) continue;
    seen.add(f);
    let q; try { q = JSON.parse(fs.readFileSync(path.join(sp, "req", f), "utf8")); } catch (e) { continue; }
    fs.unlinkSync(path.join(sp, "req", f));
    let o;
    if (q.pre === "wlogin") o = q.args.pass === "good" ? { ok: true, wl: { u: "", b: "user@example.org", n: "Тест", rem: q.args.rem !== false } } : { error: "Неверный пароль" };
    else if (q.action === "me") o = q.wbox ? { role: "user", box: q.wbox } : { error: "auth" };
    else if (q.action === "mymails") o = { list: [{ id: "a", subj: "Тема " + (globalThis.ver || 1) }], total: 1 };
    else if (q.action === "multi") o = { res: q.args.list.map((x) => (x.action === "bad" ? { error: "нет" } : { a: x.action, v: globalThis.ver || 1 })) };
    else o = { error: "Неизвестное действие" };
    fs.writeFileSync(path.join(sp, "resp", f), JSON.stringify(o));
  }
}, 20);

let fails = 0, n = 0;
const check = (name, ok, extra) => { n++; if (ok) console.log("  ✔ " + name); else { fails++; console.log("  ✘ " + name + (extra ? " — " + extra : "")); } };
const post = (body, headers) => fetch(base + "api", { method: "POST", headers: { "Content-Type": "application/json", ...(headers || {}) }, body: JSON.stringify(body) });

try {
  for (let i = 0; i < 50; i++) { try { await fetch(base); break; } catch (e) { await new Promise((r) => setTimeout(r, 100)); } }

  // 1. Страница: встроенные скрипты разрешены по отпечатку, 'unsafe-inline' для скриптов нет
  const pg = await fetch(base);
  const csp = pg.headers.get("content-security-policy") || "";
  const sh = (s) => "'sha256-" + crypto.createHash("sha256").update(s, "utf8").digest("base64") + "'";
  const scr = (/script-src ([^;]*)/.exec(csp) || [, ""])[1];
  check("CSP: оба встроенных скрипта по sha256", scr.includes(sh(INL)) && scr.includes(sh(INL2)), csp);
  check("CSP: в script-src нет 'unsafe-inline'", !scr.includes("unsafe-inline"), scr);
  check("CSP: MAX-скрипт разрешён", scr.includes("https://st.max.ru"));

  // Страница сжата: Brotli, для старых браузеров — gzip, повторно — 304
  for (const [ae, ce] of [["gzip, deflate, br", "br"], ["gzip", "gzip"]]) {
    const z = await fetch(base, { headers: { "Accept-Encoding": ae } });
    check("страница сжата: " + ce, z.headers.get("content-encoding") === ce && (await z.text()).includes(INL), z.headers.get("content-encoding"));
  }
  const p3 = await fetch(base, { headers: { "If-None-Match": pg.headers.get("etag") } });
  check("страница не изменилась — 304", p3.status === 304, String(p3.status));

  // 2. Вход паролем: токен — только в cookie с HttpOnly, странице — метка c.
  let r = await post({ pre: "wlogin", args: { a: "user@example.org", pass: "good" } });
  let o = await r.json();
  const sc = r.headers.get("set-cookie") || "";
  check("вход: метка c. вместо токена", /^c\.[A-Za-z0-9_-]{24}$/.test(o.wsid || ""), JSON.stringify(o));
  check("вход: cookie __Host-jsm HttpOnly Secure SameSite=Strict", /^__Host-jsm=w\./.test(sc) && /HttpOnly/.test(sc) && /Secure/.test(sc) && /SameSite=Strict/.test(sc) && /Path=\//.test(sc), sc);
  check("вход: «запомнить» — cookie на 30 дней", /Max-Age=2[0-9]{6}/.test(sc), sc);
  check("вход: токена нет в ответе", !JSON.stringify(o).includes("w."));
  const ck = sc.split(";")[0], mark = o.wsid;

  r = await post({ pre: "wlogin", args: { a: "user@example.org", pass: "good", rem: false } });
  check("«не запоминать» — cookie до закрытия браузера", !/Max-Age/.test(r.headers.get("set-cookie") || ""), r.headers.get("set-cookie"));

  // 3. Запросы с меткой и cookie
  r = await post({ action: "me", sid: mark }, { Cookie: ck, "X-JSM-Host": "mail.example.org", Origin: "https://mail.example.org" });
  o = await r.json();
  check("метка + cookie → вход есть", r.status === 200 && o.box === "user@example.org", r.status + " " + JSON.stringify(o));
  check("в ответе снова только метка", o.sid === mark, o.sid);

  r = await post({ action: "me", sid: mark });
  check("метка без cookie → 401 и cookie стирается", r.status === 401 && /Max-Age=0/.test(r.headers.get("set-cookie") || ""));

  r = await post({ action: "me", sid: "c.AAAAAAAAAAAAAAAAAAAAAAAA" }, { Cookie: ck });
  check("чужая метка с cookie → 401", r.status === 401);

  r = await post({ action: "me", sid: mark }, { Cookie: ck, "X-JSM-Host": "mail.example.org", Origin: "https://evil.example.com" });
  check("запрос с чужого сайта → 403", r.status === 403);

  r = await post({ action: "me", sid: mark }, { Cookie: ck, "X-JSM-Host": "mail.example.org", Origin: "https://MAIL.example.org" });
  check("свой сайт (другой регистр) → 200", r.status === 200);

  // 4. Старый вход (токен w. в хранилище страницы) переезжает в cookie
  const w = ck.slice("__Host-jsm=".length);
  r = await post({ action: "me", sid: w });
  o = await r.json();
  check("старый токен w. работает и переезжает в cookie", r.status === 200 && /^c\./.test(o.sid || "") && /^__Host-jsm=w\./.test(r.headers.get("set-cookie") || ""), JSON.stringify(o));

  // 5. Выход
  r = await post({ logout: 1 });
  check("выход: cookie стирается", r.status === 200 && /__Host-jsm=;.*Max-Age=0/.test(r.headers.get("set-cookie") || ""), r.headers.get("set-cookie"));

  // 6. Неверный пароль — без cookie
  r = await post({ pre: "wlogin", args: { a: "user@example.org", pass: "bad" } });
  check("неверный пароль — cookie не ставится", !r.headers.get("set-cookie"));
  // Передаём только изменения: отпечаток прошлого ответа совпал — вместо ответа {_s: 1}
  {
    const l = await post({ pre: "wlogin", args: { pass: "good" } }), ck = (l.headers.get("set-cookie") || "").split(";")[0], sid = (await l.json()).wsid;
    const ask = async (b) => (await post({ sid, ...b }, { Cookie: ck })).json();
    const r0 = await ask({ action: "mymails" }), r1 = await ask({ action: "mymails", _h: "" }), r2 = await ask({ action: "mymails", _h: r1._h });
    check("без отпечатка ответ прежний", r0.total === 1 && !("_h" in r0), JSON.stringify(r0));
    check("первый ответ — целиком и с отпечатком", r1.total === 1 && /^[\w-]{22}$/.test(r1._h), JSON.stringify(r1));
    check("не изменилось — без содержимого", r2._s === 1 && !r2.list && r2.sid === sid, JSON.stringify(r2));
    globalThis.ver = 2;
    const r3 = await ask({ action: "mymails", _h: r1._h });
    check("изменилось — снова целиком", r3.list[0].subj === "Тема 2" && r3._h !== r1._h, JSON.stringify(r3));
    const L = (h) => ({ action: "multi", args: { list: [{ action: "my", _h: h }, { action: "bad", _h: h }, { action: "x" }] } });
    const m1 = await ask(L("")), m2 = await ask(L(m1.res[0]._h));
    check("пачка: отпечаток у каждого ответа свой", m1.res[0].v === 2 && m1.res[1].error === "нет" && !m1.res[1]._h && !m1.res[2]._h && m2.res[0]._s === 1 && m2.res[2].a === "x", JSON.stringify([m1, m2]));
    const out = await (await post({ sid: "c.wrong", action: "mymails", _h: r3._h }, { Cookie: ck })).json();
    check("чужой вход отпечатком ничего не узнаёт", out.error === "auth", JSON.stringify(out));
  }
  // Большие файлы ссылкой: приём только вошедшим, предел, страница, скачивание целиком и с середины
  {
    const l = await post({ pre: "wlogin", args: { pass: "good" } }), ck = (l.headers.get("set-cookie") || "").split(";")[0], sid = (await l.json()).wsid;
    const up = (b, h) => fetch(base + "big", { method: "POST", headers: { "X-Sid": sid, Cookie: ck, "X-Name": encodeURIComponent('План <b>"дома".pdf'), "Content-Type": "text/html", ...(h || {}) }, body: b });
    const D = path.join(sp, "big"), conf = (mb) => fs.writeFileSync(path.join(D, "conf.json"), JSON.stringify({ mb, days: 14 }));
    const data = crypto.randomBytes(3 * 1048576);
    conf(4);
    const a0 = await up(data, { "X-Sid": "c.wrong" });
    check("большой файл: без входа не принимается", a0.status === 401);
    const a1 = await up(Buffer.alloc(5 * 1048576)).catch(() => ({ status: 413 }));
    check("большой файл: больше предела — отказ", a1.status === 413);
    const a2 = await up(data), j = await a2.json();
    check("большой файл: принят", a2.status === 200 && /^[a-f0-9]{40}$/.test(j.big || "") && j.size === data.length && j.exp > Date.now() / 1000 + 13 * 86400, JSON.stringify(j));
    const m = JSON.parse(fs.readFileSync(path.join(D, j.big + ".json"), "utf8"));
    check("большой файл: владелец — ящик", m.o === "b:user@example.org" && !fs.readdirSync(D).some((x) => x.endsWith(".part")));
    const p = await fetch(base + "d/" + j.big), t = await p.text();
    check("страница файла: имя безопасно, скриптов нет", p.status === 200 && t.includes("План &#60;b&#62;") && !/<script|<b>"/.test(t) && /default-src 'none'/.test(p.headers.get("content-security-policy")));
    const g = await fetch(base + "d/" + j.big + "/get"), gb = Buffer.from(await g.arrayBuffer());
    check("файл скачивается целиком и только как файл", gb.equals(data) && g.headers.get("content-type") === "application/octet-stream" && /^attachment/.test(g.headers.get("content-disposition")) && g.headers.get("x-content-type-options") === "nosniff");
    const r = await fetch(base + "d/" + j.big + "/get", { headers: { Range: "bytes=1048576-" } }), rb = Buffer.from(await r.arrayBuffer());
    check("докачка с середины", r.status === 206 && rb.equals(data.subarray(1048576)) && r.headers.get("content-range") === "bytes 1048576-" + (data.length - 1) + "/" + data.length);
    check("неверный диапазон — 416", (await fetch(base + "d/" + j.big + "/get", { headers: { Range: "bytes=99999999-" } })).status === 416);
    check("скачивание посчитано один раз", fs.statSync(path.join(D, j.big + ".dl")).size === 1);
    fs.writeFileSync(path.join(D, j.big + ".json"), JSON.stringify({ ...m, exp: 1000 }));
    const x = await fetch(base + "d/" + j.big + "/get");
    check("срок вышел — файла нет", x.status === 410 && !(await x.text()).includes("/get"));
    check("чужой код — 410 без подробностей", (await fetch(base + "d/" + "a".repeat(40))).status === 410);
    conf(0);
    check("выключено администратором — отказ", (await up(Buffer.from("x"))).status === 403);
    check("папка не попадает в бэкап", /^Signature: 8a477f597d28d172789f06886806bc55/.test(fs.readFileSync(path.join(D, "CACHEDIR.TAG"), "utf8")));
  }
  // Свой бренд: название, логотип и цвет подставлены в настоящую страницу, скрипты по-прежнему разрешены по отпечатку
  {
    const get = async (u, h) => { const r = await fetch(base + u, { headers: h || {} }); return { r, t: await r.text() }; };
    fs.writeFileSync(path.join(sp, "app", "index.html"), fs.readFileSync(path.join(root, "src", "app", "index.html"), "utf8"));
    const p0 = await get(""), m0 = JSON.parse((await get("manifest.webmanifest")).t);
    check("без бренда — обычная страница", /<title>JS Mail</.test(p0.t) && !p0.t.includes("JSMB") && m0.short_name === "Почта");
    const B = path.join(sp, "app", "brand"); fs.mkdirSync(B);
    for (const f of ["logo", "icon-192", "icon-512", "icon-mask", "icon-apple"]) fs.writeFileSync(path.join(B, f + ".png"), "PNG-" + f);
    fs.writeFileSync(path.join(B, "brand.json"), JSON.stringify({ name: 'Ро&"$1</script>', acc: "green", v: "ab12", logo: true }));
    const p1 = await get(""), L = "data:image/png;base64," + Buffer.from("PNG-logo").toString("base64"), n1 = "Ро&#38;&#34;$1&#60;/script&#62;";
    check("бренд: название везде и безопасно", p1.t.includes("<title>" + n1 + "</title>") && p1.t.includes('<h1 id="ttl">' + n1 + "<") && p1.t.includes('id="splogo"><b>' + n1 + "<") && !p1.t.includes("$1</script>") && !/>JS Mail</.test(p1.t));
    check("бренд: логотип в шапке и на вкладке", p1.t.split(L).length === 3 && p1.t.includes("img/icon-apple.png?b=ab12") && p1.t.includes('content="#047857"'));
    const c1 = p1.r.headers.get("content-security-policy"), ss = [...p1.t.matchAll(/<script>([\s\S]*?)<\/script>/g)].map((x) => x[1]);
    check("бренд: все скрипты страницы разрешены", ss.length >= 4 && ss.every((x) => c1.includes(sh(x))), String(ss.length));
    const p2 = await get("", { "X-JSM-Root": "1" });
    check("бренд: и со своего адреса панели", p2.t.includes('<base href="/js-mail-app/">') && p2.t.includes(n1) && p2.r.headers.get("etag") !== p0.r.headers.get("etag"));
    const m1 = JSON.parse((await get("manifest.webmanifest")).t), sw = (await get("sw.js")).t;
    check("бренд: описание приложения", m1.name === 'Ро&"$1</script>' && m1.theme_color === "#047857" && m1.icons.every((x) => x.src.endsWith("?b=ab12")));
    let okSw = true; try { new Function(sw); } catch (e) { okSw = false; }
    check("бренд: помощник уведомлений", okSw && sw.includes("img/icon-192.png?b=ab12") && !sw.includes("'JS Mail'"));
    check("бренд: значок отдаётся свой", (await get("img/icon-192.png?b=ab12")).t === "PNG-icon-192");
    fs.rmSync(B, { recursive: true }); const p3 = await get("");
    check("бренд убран — снова обычная страница", p3.t === p0.t);
  }
} catch (e) {
  fails++; console.log("  ✘ ошибка теста: " + (e && e.stack || e));
} finally {
  clearInterval(srv);
  hook.kill();
  fs.rmSync(sp, { recursive: true, force: true });
}
console.log((fails ? "❌ " : "✅ ") + "hook: " + (n - fails) + " из " + n);
process.exit(fails ? 1 : 0);
