// JS Mail: события MAX (webhook) и веб-панель / мини-приложение MAX.
// Запросы панели проверяются здесь (подпись MAX или одноразовая ссылка из бота),
// а выполняет их сервер: запрос — файлом в /spool/req, ответ — файлом из /spool/resp.
const http = require('http'), https = require('https'), fs = require('fs'), crypto = require('crypto'), zlib = require('zlib'), dns = require('dns'), net = require('net');
const HOOK = '/js-mail-max/' + (process.env.HOOK_PATH || 'off'), SECRET = Buffer.from(process.env.HOOK_SECRET || '');
const TOKEN = process.env.MAX_BOT_TOKEN || '', WEB = process.env.WEB_ON === '1', APP = '/js-mail-app/', SP = process.env.JSM_SPOOL || '/spool';
let n = 0, PAGE = null;
for (const d of ['in', 'req', 'resp', 'files', 'tokens', 'app', 'up', 'push-out', 'push-subs', 'ico']) fs.mkdirSync(SP + '/' + d, { recursive: true });
const same = (v, b) => { const a = Buffer.from(String(v || '')); return b.length > 0 && a.length === b.length && crypto.timingSafeEqual(a, b); };
const uniq = () => Date.now() + '-' + String(n++ % 1000000).padStart(6, '0');
const put = (dir, body) => {
  const f = SP + '/' + dir + '/' + uniq();
  fs.writeFileSync(f + '.tmp', body, { mode: 0o600 });
  fs.renameSync(f + '.tmp', f + '.json');
  return f + '.json';
};
const base = { 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', 'Referrer-Policy': 'no-referrer',
  'Strict-Transport-Security': 'max-age=31536000', 'Permissions-Policy': 'camera=(), microphone=(), geolocation=(), payment=()', 'Cross-Origin-Opener-Policy': 'same-origin-allow-popups' };
const send = (res, code, type, body, extra) => { res.writeHead(code, Object.assign({ 'Content-Type': type }, base, extra || {})); res.end(body); };
const json = (res, code, o) => send(res, code, 'application/json; charset=utf-8', JSON.stringify(o));
// Большие ответы (списки писем, обзор) — сжатыми, если клиент умеет
const jsonz = (req, res, o) => {
  const b = Buffer.from(JSON.stringify(o));
  if (b.length < 1400 || !/\bgzip\b/.test(String(req.headers['accept-encoding'] || ''))) return send(res, 200, 'application/json; charset=utf-8', b);
  return send(res, 200, 'application/json; charset=utf-8', zlib.gzipSync(b), { 'Content-Encoding': 'gzip', Vary: 'Accept-Encoding' });
};
// «Не изменилось»: страница прислала отпечаток ответа, который у неё уже есть (_h), — если новый такой же, вместо него
// уходит {_s: 1}. Отпечаток считается от готового ответа, то есть уже после всех проверок доступа
const slim = (o, h) => {
  if (typeof h !== 'string' || !o || typeof o !== 'object' || Array.isArray(o) || o.error) return o;
  const n = crypto.createHash('sha256').update(JSON.stringify(o)).digest('base64url').slice(0, 22);
  return n === h ? { _s: 1 } : Object.assign(o, { _h: n });
};
const text = (res, code, s) => send(res, code, 'text/plain; charset=utf-8', s);
function body(req, max, cb) {
  const parts = []; let size = 0, big = false;
  req.on('data', (c) => { size += c.length; if (size > max) { big = true; req.destroy(); } else parts.push(c); });
  req.on('end', () => { if (!big) cb(Buffer.concat(parts)); });
}

// Подпись данных запуска мини-приложения MAX (initData)
function maxUser(initData) {
  if (!TOKEN || typeof initData !== 'string' || initData.length > 8192) return null;
  const p = new URLSearchParams(initData), hash = p.get('hash');
  if (!hash) return null;
  p.delete('hash');
  const dcs = [...p.entries()].sort((a, b) => (a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0)).map(([k, v]) => k + '=' + v).join('\n');
  const key = crypto.createHmac('sha256', 'WebAppData').update(TOKEN).digest();
  const h = crypto.createHmac('sha256', key).update(dcs).digest('hex');
  if (!same(hash.toLowerCase(), Buffer.from(h))) return null;
  let t = Number(p.get('auth_date') || 0);
  if (t > 1e12) t /= 1000;
  if (!t || Date.now() / 1000 - t > 86400) return null;
  try {
    const u = JSON.parse(p.get('user') || '{}');
    const ph = typeof u.photo_url === 'string' && /^https:\/\/[^\s"']{8,500}$/.test(u.photo_url) ? u.photo_url : '';
    return u && u.id ? { id: String(u.id), name: [u.first_name, u.last_name].filter(Boolean).join(' '), photo: ph } : null;
  } catch (e) { return null; }
}
// Одноразовая ссылка из бота: файл /spool/tokens/<токен> = «uid срок»
function tokenUser(t) {
  if (!/^[a-f0-9]{32}$/.test(String(t || ''))) return null;
  const f = SP + '/tokens/' + t;
  let s;
  try { s = fs.readFileSync(f, 'utf8'); fs.unlinkSync(f); } catch (e) { return null; }
  const [uid, exp] = s.trim().split(/\s+/);
  return uid && Number(exp) > Date.now() / 1000 ? { id: uid, name: '' } : null;
}
// Вход с сайта (пароль ящика или подтверждение в MAX): подписанный токен на 30 дней — переживает перезапуск
const WKEY = crypto.createHash('sha256').update('js-mail-web|' + (process.env.HOOK_SECRET || crypto.randomBytes(32).toString('hex'))).digest();
const wSign = (o) => { const p = Buffer.from(JSON.stringify(o)).toString('base64url'); return 'w.' + p + '.' + crypto.createHmac('sha256', WKEY).update(p).digest('base64url'); };
function wUser(sid) {
  const m = /^w\.([A-Za-z0-9_-]{10,2000})\.([A-Za-z0-9_-]{43})$/.exec(String(sid || ''));
  if (!m || !same(m[2], Buffer.from(crypto.createHmac('sha256', WKEY).update(m[1]).digest('base64url')))) return null;
  let o;
  try { o = JSON.parse(Buffer.from(m[1], 'base64url').toString()); } catch (e) { return null; }
  if (!o || !(o.exp > Date.now() / 1000)) return null;
  if (o.b) return { id: '', name: o.n || '', box: String(o.b), iat: o.iat || 0 };
  return /^[0-9]+$/.test(String(o.u || '')) ? { id: String(o.u), name: o.n || '', iat: o.iat || 0 } : null;
}
// Вход на сайте живёт в cookie с HttpOnly: скрипт страницы (и чужой, если бы его подсунули) токен не видит.
// Странице отдаётся только метка «c.<отпечаток>» — по ней она понимает, что вход есть, и различает пользователей в кэше.
const CK = '__Host-jsm';
const ckGet = (req) => { const m = new RegExp('(?:^|;\\s*)' + CK + '=([^;]+)').exec(String(req.headers.cookie || '')); return m ? m[1] : ''; };
const ckMark = (w) => 'c.' + crypto.createHash('sha256').update(w).digest('base64url').slice(0, 24);
const ckSet = (res, w, rem) => {
  let age = 0;
  try { age = Math.floor(JSON.parse(Buffer.from(w.split('.')[1], 'base64url').toString()).exp - Date.now() / 1000); } catch (e) { age = 0; }
  res.setHeader('Set-Cookie', CK + '=' + w + '; Path=/; Secure; HttpOnly; SameSite=Strict' + (rem && age > 0 ? '; Max-Age=' + age : ''));
  return ckMark(w);
};
const ckDel = (res) => res.setHeader('Set-Cookie', CK + '=; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=0');
// Запрос с cookie — только со своей страницы (вдобавок к SameSite). Имя сайта передаёт NPM (X-JSM-Host);
// без него (блок путей в NPM ещё старый) остаётся защита SameSite=Strict
const sameOrigin = (req) => { const o = req.headers.origin, h = req.headers['x-jsm-host']; if (!o || !h) return true; try { return new URL(o).host === String(h).toLowerCase(); } catch (e) { return false; } };
// Метка c.… → токен из cookie (если отпечаток совпал)
const ckSid = (req, sid) => { const w = ckGet(req); return w && ckMark(w) === sid ? w : ''; };
const PRE = /^w(info|login|reg|regcheck|lstart|lpoll|forgot|reset|lc)$/, pres = new Map();
const sessions = new Map();
const newSession = (u) => { const sid = crypto.randomBytes(24).toString('hex'); sessions.set(sid, { u, exp: Date.now() + 12 * 3600e3 }); return sid; };
const sessUser = (sid) => {
  const s = sessions.get(String(sid || ''));
  if (!s) return null;
  if (s.exp < Date.now()) { sessions.delete(sid); return null; }
  return s.u;
};
const fails = new Map();

function api(req, res) {
  const ip = String(req.headers['x-real-ip'] || req.socket.remoteAddress || '');
  const f0 = fails.get(ip) || { n: 0, t: 0 };
  if (f0.n >= 20 && Date.now() - f0.t < 600e3) return json(res, 429, { error: 'Слишком много попыток, подождите 10 минут' });
  body(req, 524288, (b) => {
    let q;
    try { q = JSON.parse(b); } catch (e) { return json(res, 400, { error: 'bad request' }); }
    let u = null, sid = q.sid, viaCk = false;
    // Выход на этом устройстве: cookie стирается
    if (q.logout) { ckDel(res); return json(res, 200, { ok: true }); }
    if (String(sid || '').startsWith('c.')) {
      if (!sameOrigin(req)) return json(res, 403, { error: 'bad origin' });
      const w = ckSid(req, String(sid));
      if (!w) { ckDel(res); return json(res, 401, { error: 'auth' }); }
      sid = w; viaCk = true;
    }
    const pre = typeof q.pre === 'string' && PRE.test(q.pre) ? q.pre : '';
    if (pre) {
      const p0 = pres.get(ip) || { n: 0, t: Date.now() };
      if (Date.now() - p0.t > 600e3) { p0.n = 0; p0.t = Date.now(); }
      if (++p0.n > 600) return json(res, 429, { error: 'Слишком много запросов, подождите 10 минут' });
      pres.set(ip, p0);
    } else if (q.initData) { u = maxUser(q.initData); if (u) sid = newSession(u); }
    else if (q.token) { u = tokenUser(q.token); if (u) sid = newSession(u); }
    else if (String(sid || '').startsWith('w.')) u = wUser(sid);
    else u = sessUser(sid);
    if (!u && !pre) { fails.set(ip, { n: f0.n + 1, t: Date.now() }); return json(res, 401, { error: 'auth' }); }
    const f = put('req', JSON.stringify(pre ? { pre, ip, args: q.args || {} }
      : { uid: u.id, name: u.name, photo: u.photo || '', wbox: u.box || '', iat: u.iat || 0, ip, action: String(q.action || 'me').slice(0, 32), args: q.args || {} }));
    const r = f.replace('/req/', '/resp/'), t0 = Date.now();
    const tick = () => fs.readFile(r, 'utf8', (e, s) => {
      if (!e) {
        fs.unlink(r, () => {});
        let o;
        try { o = JSON.parse(s); } catch (x) { o = { error: 'Сервер вернул неверный ответ' }; }
        if (pre) {
          if (o.wl && typeof o.wl === 'object') {
            const now = Math.floor(Date.now() / 1000);
            const ttl = o.wl.rem === false ? 12 * 3600 : 30 * 86400;
            const w = wSign({ u: String(o.wl.u || ''), b: String(o.wl.b || ''), n: String(o.wl.n || '').slice(0, 60), iat: now, exp: now + (o.wl.ttl > 0 ? Math.min(ttl, o.wl.ttl) : ttl) });
            o.wsid = ckSet(res, w, o.wl.rem !== false);
          }
          delete o.wl;
          return json(res, 200, o);
        }
        if (o.error === 'auth' && String(sid || '').startsWith('w.')) { if (viaCk) ckDel(res); return json(res, 401, { error: 'auth' }); }
        // «Выйти на сайте везде»: этот браузер получает новый вход, остальные — нет
        if (o.wl && typeof o.wl === 'object' && u.box && String(o.wl.b || '') === u.box) {
          const now = Math.floor(Date.now() / 1000), w0 = (() => { try { return JSON.parse(Buffer.from(String(sid).split('.')[1], 'base64url').toString()); } catch (x) { return {}; } })();
          sid = wSign({ u: '', b: u.box, n: String(u.name || '').slice(0, 60), iat: now, exp: Math.max(now + 60, Number(w0.exp) || now + 12 * 3600) });
          viaCk = true;
        }
        delete o.wl;
        const lst = q.action === 'multi' && q.args && Array.isArray(q.args.list) ? q.args.list : null;
        if (lst && Array.isArray(o.res)) o.res = o.res.map((x, i) => slim(x, lst[i] && lst[i]._h));
        else o = slim(o, q._h);
        // Вход сайта (в том числе старый, из хранилища страницы) переезжает в cookie: странице — только метка
        o.sid = String(sid || '').startsWith('w.') ? ckSet(res, sid, true) : sid;
        return jsonz(req, res, o);
      }
      if (Date.now() - t0 > 55000) { fs.unlink(f, () => {}); return json(res, 504, { error: 'Сервер не ответил вовремя' }); }
      setTimeout(tick, Date.now() - t0 < 3000 ? 12 : 100);
    });
    tick();
  });
}

// Большой файл ссылкой: не помещается в письмо — лежит здесь ограниченный срок, получатель скачивает его по ссылке.
// Пишется на диск по мере приёма (в память не собирается). Предел и срок — big/conf.json (web/share.sh)
const BIGD = SP + '/big/', bigNow = new Map();
fs.mkdirSync(BIGD, { recursive: true, mode: 0o700 });
// restic (--exclude-caches) такую папку в бэкап не берёт
try { if (!fs.existsSync(BIGD + 'CACHEDIR.TAG')) fs.writeFileSync(BIGD + 'CACHEDIR.TAG', 'Signature: 8a477f597d28d172789f06886806bc55\n# JS Mail: файлы по ссылке, временные\n'); } catch (e) { /* только чтение */ }
const bigConf = () => { let c = {}; try { c = JSON.parse(fs.readFileSync(BIGD + 'conf.json', 'utf8')); } catch (e) { c = {}; } return { mb: Number.isInteger(c.mb) ? c.mb : 1024, days: c.days > 0 ? c.days : 14 }; };
const bigMeta = (id) => { try { const m = JSON.parse(fs.readFileSync(BIGD + id + '.json', 'utf8')); return m && m.exp ? m : null; } catch (e) { return null; } };
const bigDel = (id) => { if (!/^[a-f0-9]{40}$/.test(id)) return; for (const x of ['', '.json', '.dl', '.part']) try { fs.unlinkSync(BIGD + id + x); } catch (e) { /* уже нет */ } };
const upUser = (req) => {
  let sid = String(req.headers['x-sid'] || '');
  if (sid.startsWith('c.')) sid = sameOrigin(req) ? ckSid(req, sid) : '';
  return sid.startsWith('w.') ? wUser(sid) : sessUser(sid);
};
const upName = (req) => { let nm = ''; try { nm = decodeURIComponent(String(req.headers['x-name'] || '')); } catch (e) { nm = ''; } return nm.replace(/[\x00-\x1f\x7f/\\]/g, '_').slice(0, 120) || 'файл'; };
function bigUp(req, res) {
  const no = (code, t) => { req.resume(); json(res, code, { error: t }); };
  const u = upUser(req);
  if (!u) return no(401, 'auth');
  const C = bigConf(), len = +req.headers['content-length'] || 0, o = u.box ? 'b:' + String(u.box).toLowerCase() : String(u.id);
  if (!C.mb) return no(403, 'Администратор выключил большие файлы');
  if (len <= 0) return no(411, 'Файл пустой');
  if (len > C.mb * 1048576) return no(413, 'Файл больше ' + C.mb + ' МБ');
  // Место одного пользователя — пять предельных файлов; на диске остаётся не меньше десятой части и 2 ГБ
  let used = 0, cnt = 0, busy = 0;
  try { for (const f of fs.readdirSync(BIGD)) if (/^[a-f0-9]{40}\.json$/.test(f)) { const m = bigMeta(f.slice(0, 40)); if (m && m.o === o) { used += m.s; cnt++; } } } catch (e) { /* пусто */ }
  for (const x of bigNow.values()) { if (x.o === o) { used += x.len; cnt++; } busy += x.len; }
  if (cnt >= 50 || used + len > 5 * C.mb * 1048576) return no(413, 'Место для больших файлов закончилось — удалите ненужные в «Профиле»');
  if (bigNow.size >= 8) return no(503, 'Сервер занят — попробуйте через несколько минут');
  try { const s = fs.statfsSync(BIGD); if (s.bavail * s.bsize - busy - len < Math.max(2 * 1073741824, s.blocks * s.bsize * 0.1)) return no(507, 'На сервере мало места — сообщите администратору'); } catch (e) { /* старый node */ }
  const id = crypto.randomBytes(20).toString('hex'), f = BIGD + id, w = fs.createWriteStream(f + '.part', { mode: 0o600 });
  let got = 0, done = false;
  bigNow.set(id, { o, len });
  const end = (ok) => {
    if (done) return;
    done = true; bigNow.delete(id);
    if (!ok) { w.destroy(); bigDel(id); return; }
    const now = Math.floor(Date.now() / 1000), exp = now + C.days * 86400;
    try {
      fs.writeFileSync(f + '.json', JSON.stringify({ o, n: upName(req), t: String(req.headers['content-type'] || '').slice(0, 140), s: got, ts: now, exp }), { mode: 0o600 });
      fs.renameSync(f + '.part', f);
    } catch (e) { bigDel(id); return json(res, 500, { error: 'Файл не сохранился' }); }
    json(res, 200, { big: id, size: got, exp });
  };
  req.on('data', (c) => { got += c.length; if (got > len) { end(false); req.destroy(); } });
  req.on('aborted', () => end(false));
  req.on('close', () => { if (!req.complete) end(false); });
  req.on('error', () => end(false));
  w.on('error', () => { if (!done) { end(false); if (!res.headersSent) json(res, 500, { error: 'Файл не сохранился' }); } });
  w.on('finish', () => { if (done) return; if (got === len) end(true); else { end(false); if (!res.headersSent) json(res, 400, { error: 'Файл загрузился не целиком' }); } });
  req.pipe(w);
}
const fmtSz = (n, en) => { const U = en ? ['B', 'KB', 'MB', 'GB'] : ['Б', 'КБ', 'МБ', 'ГБ']; let i = 0; while (n >= 1024 && i < 3) { n /= 1024; i++; } return String(i && n < 10 ? n.toFixed(1) : Math.round(n)).replace('.', en ? '.' : ',') + ' ' + U[i]; };
const DL_CSP = "default-src 'none'; style-src 'unsafe-inline'; img-src 'self' data:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'";
// Страница файла: имя, размер, срок и кнопка. Сам файл — только по нажатию: ссылки в письмах открывают и антивирусы почтовых служб
function bigPage(req, res, id, m) {
  const en = !/\b(ru|uk|be|kk)\b/i.test(String(req.headers['accept-language'] || 'ru')), b = brand(), c = (b && b.clr) || BCLR.violet, nm = hesc((b && b.name) || 'JS Mail');
  const d = m ? new Date(m.exp * 1000).toLocaleDateString(en ? 'en-GB' : 'ru-RU', { day: 'numeric', month: 'long' }) : '';
  const ext = m ? hesc((/\.([a-z0-9]{1,5})$/i.exec(m.n) || ['', ''])[1].toUpperCase()) : '';
  send(res, m ? 200 : 410, 'text/html; charset=utf-8', `<!DOCTYPE html><html lang="${en ? 'en' : 'ru'}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex">
<title>${m ? hesc(m.n) : en ? 'File is no longer available' : 'Файл больше недоступен'}</title><link rel="icon" href="../img/icon-192.png"><style>
:root{--bg:#f4f4fb;--card:#fff;--tx:#151826;--mu:#5b6078;--ln:#e6e7f0}@media(prefers-color-scheme:dark){:root{--bg:#0f1117;--card:#181b24;--tx:#eceef5;--mu:#9aa0b4;--ln:#262a36}}
*{box-sizing:border-box}body{margin:0;min-height:100vh;display:grid;place-items:center;padding:20px;background:var(--bg);color:var(--tx);font:16px/1.5 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}
main{width:100%;max-width:420px;text-align:center;background:var(--card);border:1px solid var(--ln);border-radius:24px;padding:32px 24px}
.i{width:76px;height:76px;margin:0 auto 18px;border-radius:22px;display:grid;place-items:center;color:#fff;font-weight:800;font-size:18px;background:linear-gradient(135deg,${c[0]},${c[1]})}
h1{font-size:20px;line-height:1.3;margin:0 0 6px;overflow-wrap:anywhere}p{margin:0;color:var(--mu);font-size:14.5px}
a{display:block;margin:22px 0 0;padding:15px;border-radius:16px;background:${c[0]};color:#fff;font-weight:700;text-decoration:none}a:focus-visible{outline:3px solid ${c[1]};outline-offset:3px}
footer{margin-top:20px;font-size:13px;color:var(--mu)}</style></head><body><main><div class="i">${m ? ext || '↓' : '!'}</div>` +
(m ? `<h1>${hesc(m.n)}</h1><p>${fmtSz(m.s, en)} · ${en ? 'available until' : 'доступен до'} ${d}</p><a href="${id}/get" rel="nofollow">${en ? 'Download' : 'Скачать'}</a><footer>${en ? 'Download only files you were expecting.' : 'Скачивайте, только если ждали этот файл.'} ${nm}</footer>`
  : `<h1>${en ? 'File is no longer available' : 'Файл больше недоступен'}</h1><p>${en ? 'The link has expired or the sender deleted the file. Ask them to send it again.' : 'Срок ссылки закончился, или отправитель удалил файл. Попросите прислать его ещё раз.'}</p><footer>${nm}</footer>`) +
'</main></body></html>', { 'Content-Security-Policy': DL_CSP, 'X-Robots-Tag': 'noindex' });
}
function bigGet(req, res, id, get) {
  let m = bigMeta(id);
  if (m && (m.exp * 1000 < Date.now() || !fs.existsSync(BIGD + id))) m = null;
  if (!m || !get) return bigPage(req, res, id, m);
  // Докачка: один диапазон (браузер продолжает прерванную загрузку)
  let a = 0, z = m.s - 1, code = 200;
  const r = /^bytes=(\d*)-(\d*)$/.exec(String(req.headers.range || ''));
  if (r && (r[1] || r[2])) {
    if (r[1]) { a = +r[1]; if (r[2]) z = Math.min(z, +r[2]); } else a = Math.max(0, m.s - +r[2]);
    if (a > z) return send(res, 416, 'text/plain', '', { 'Content-Range': 'bytes */' + m.s });
    code = 206;
  }
  // Тип всегда «файл»: чужая страница или картинка с кодом на нашем адресе не откроется
  res.writeHead(code, Object.assign({}, base, { 'Content-Type': 'application/octet-stream', 'Content-Length': z - a + 1, 'Accept-Ranges': 'bytes', ETag: '"' + id + '"', 'X-Robots-Tag': 'noindex', 'Content-Security-Policy': "default-src 'none'",
    'Content-Disposition': 'attachment; filename="' + m.n.replace(/[^A-Za-z0-9._-]/g, '_') + '"; filename*=UTF-8\'\'' + encodeURIComponent(m.n).replace(/['()*]/g, (x) => '%' + x.charCodeAt(0).toString(16)) }, code === 206 ? { 'Content-Range': 'bytes ' + a + '-' + z + '/' + m.s } : {}));
  if (req.method === 'HEAD') return res.end();
  if (!a) fs.appendFile(BIGD + id + '.dl', '.', () => null);
  const s = fs.createReadStream(BIGD + id, { start: a, end: z });
  s.on('error', () => res.destroy()); res.on('close', () => s.destroy());
  s.pipe(res);
}

// Файл для вложения в письмо: лежит до отправки (не дольше 2 часов), отправить может только тот, кто загрузил
function upload(req, res) {
  const u = upUser(req);
  if (!u) return json(res, 401, { error: 'auth' });
  const MAXB = 25 * 1048576;
  if ((+req.headers['content-length'] || 0) > MAXB) return json(res, 413, { error: 'Файл больше 25 МБ' });
  let cnt = 0;
  try { cnt = fs.readdirSync(SP + '/up').length; } catch (e) { /* папки нет */ }
  if (cnt > 400) return json(res, 503, { error: 'Сервер занят — попробуйте через несколько минут' });
  body(req, MAXB, (b) => {
    if (!b.length) return json(res, 400, { error: 'Файл пустой' });
    const nm = upName(req), t = crypto.randomBytes(16).toString('hex'), f = SP + '/up/' + t;
    fs.writeFileSync(f, b, { mode: 0o600 });
    fs.writeFileSync(f + '.meta', JSON.stringify({ o: u.box ? 'b:' + String(u.box).toLowerCase() : String(u.id), n: nm, t: String(req.headers['content-type'] || '').slice(0, 140) }), { mode: 0o600 });
    json(res, 200, { f: t, size: b.length });
  });
}

// Файл по ссылке: живёт 15 минут; профиль для iPhone (в нём пароль) отдаётся один раз
function file(res, t) {
  if (!/^[a-f0-9]{32}$/.test(t)) return text(res, 404, 'Not found');
  const f = SP + '/files/' + t;
  let meta, data, age;
  try {
    meta = fs.readFileSync(f + '.meta', 'utf8').split('\n');
    data = fs.readFileSync(f);
    age = Date.now() - fs.statSync(f).mtimeMs;
  } catch (e) { return text(res, 410, 'Ссылка устарела. Запросите файл ещё раз.'); }
  // Ссылка работает 15 минут и не одноразовая: MAX и браузеры иногда запрашивают её дважды
  if (age > 15 * 60e3) { try { fs.unlinkSync(f); fs.unlinkSync(f + '.meta'); } catch (e) { /* уже убрано */ } return text(res, 410, 'Ссылка устарела. Запросите файл ещё раз.'); }
  const nm = String(meta[1] || 'file'), ty = meta[0] || 'application/octet-stream';
  if (/apple-aspen-config|mobileconfig/.test(ty)) { try { fs.unlinkSync(f); fs.unlinkSync(f + '.meta'); } catch (e) { /* уже убрано */ } }
  // Картинки, PDF и текст открываются прямо в браузере, остальное скачивается; имя — и по-русски
  const inl = /^(image\/(png|jpeg|gif|webp)|application\/pdf|text\/plain)/.test(ty) && !/svg/.test(ty);
  send(res, 200, ty, data,
    { 'Content-Disposition': (inl ? 'inline' : 'attachment') + '; filename="' + nm.replace(/[^A-Za-z0-9._-]/g, '_') + '"; filename*=UTF-8\'\'' + encodeURIComponent(nm),
      'X-Content-Type-Options': 'nosniff' });
}

// Уборка: зависшие запросы, старые файлы и ссылки
setInterval(() => {
  const now = Date.now();
  for (const [d, ttl] of [['req', 120e3], ['resp', 120e3], ['files', 20 * 60e3], ['tokens', 20 * 60e3], ['up', 120 * 60e3]]) {
    let list = [];
    try { list = fs.readdirSync(SP + '/' + d); } catch (e) { continue; }
    for (const x of list) {
      const p = SP + '/' + d + '/' + x;
      try { if (now - fs.statSync(p).mtimeMs > ttl) fs.unlinkSync(p); } catch (e) { /* уже удалён */ }
    }
  }
  // Файлы по ссылке: срок вышел — удаляем; брошенные загрузки — через два часа
  try {
    for (const x of fs.readdirSync(BIGD)) {
      const id = x.slice(0, 40), m = /^[a-f0-9]{40}(\.json|\.part)?$/.exec(x);
      if (!m) continue;
      if (m[1] === '.json') { const j = bigMeta(id); if (!j || j.exp * 1000 < now) bigDel(id); }
      else if (m[1] === '.part') { if (!bigNow.has(id) && now - fs.statSync(BIGD + x).mtimeMs > 7200e3) bigDel(id); }
      else if (!fs.existsSync(BIGD + id + '.json') && now - fs.statSync(BIGD + x).mtimeMs > 7200e3) bigDel(id);
    }
  } catch (e) { /* папки нет */ }
  for (const [k, s] of sessions) if (s.exp < now) sessions.delete(k);
  for (const [k, v] of fails) if (now - v.t > 600e3) fails.delete(k);
  for (const [k, v] of pres) if (now - v.t > 600e3) pres.delete(k);
}, 60e3);

// Значки сайтов отправителей (favicon) для кружков в списке писем: сервер сам берёт /favicon.ico у домена
// отправителя и держит неделю в кэше. Только публичные адреса (не локальная сеть), только PNG/ICO/GIF/JPEG/WebP
// (SVG — нет: открытый напрямую, он выполнялся бы на нашем адресе), до 64 КБ, не больше 60 новых доменов в минуту.
const ICO_TTL = 7 * 86400e3, icoWait = new Map();
let icoMin = 0, icoN = 0;
const ipPublic = (ip) => {
  if (net.isIPv4(ip)) {
    const [a, b] = ip.split('.').map(Number);
    return !(a === 0 || a === 10 || a === 127 || a >= 224 || (a === 100 && b >= 64 && b < 128) || (a === 169 && b === 254) || (a === 172 && b >= 16 && b < 32) || (a === 192 && b === 168) || (a === 198 && (b === 18 || b === 19)));
  }
  const s = ip.toLowerCase();
  if (s.startsWith('::ffff:')) return ipPublic(s.slice(7));
  return !(s === '::' || s === '::1' || /^f[cd]/.test(s) || /^fe[89ab]/.test(s) || s.startsWith('ff'));
};
const icoKind = (b) => (b.length < 8 ? '' : b[0] === 0x89 && b[1] === 0x50 ? 'image/png' : b[0] === 0 && b[1] === 0 && b[2] === 1 && b[3] === 0 ? 'image/x-icon'
  : b[0] === 0x47 && b[1] === 0x49 ? 'image/gif' : b[0] === 0xff && b[1] === 0xd8 ? 'image/jpeg' : b.slice(0, 4).toString() === 'RIFF' && b.slice(8, 12).toString() === 'WEBP' ? 'image/webp' : '');
function icoGet(host, path, hops, cb) {
  dns.lookup(host, { all: true }, (er, as) => {
    const a = !er && as && as.find((x) => ipPublic(x.address));
    if (!a || as.some((x) => !ipPublic(x.address))) return cb(null);
    let done = false;
    const end = (v) => { if (!done) { done = true; cb(v); } };
    const rq = https.get({ host, servername: host, path, timeout: 4000, headers: { 'User-Agent': 'Mozilla/5.0 (JS Mail favicon)', Accept: 'image/*' },
      lookup: (h, o, c) => (o && o.all ? c(null, [{ address: a.address, family: a.family }]) : c(null, a.address, a.family)) }, (rs) => {
      const loc = rs.headers.location;
      if (rs.statusCode >= 300 && rs.statusCode < 400 && loc && hops > 0) {
        rs.resume();
        try { const u = new URL(loc, 'https://' + host + path); if (u.protocol !== 'https:') return end(null); return icoGet(u.hostname, u.pathname + u.search, hops - 1, end); } catch (x) { return end(null); }
      }
      if (rs.statusCode !== 200) { rs.resume(); return end(null); }
      const ch = []; let sz = 0;
      rs.on('data', (d) => { sz += d.length; if (sz > 65536) { rq.destroy(); end(null); } else ch.push(d); });
      rs.on('end', () => { const b = Buffer.concat(ch); end(icoKind(b) ? b : null); });
      rs.on('error', () => end(null));
    });
    rq.on('timeout', () => { rq.destroy(); end(null); });
    rq.on('error', () => end(null));
  });
}
function ico(res, dom) {
  const f = SP + '/ico/' + dom, out = (b) => (b ? send(res, 200, icoKind(b), b, { 'Cache-Control': 'private, max-age=604800', 'Content-Security-Policy': "default-src 'none'" }) : send(res, 404, 'text/plain', 'Not found', { 'Cache-Control': 'private, max-age=86400' }));
  fs.stat(f, (er, st) => {
    if (!er && Date.now() - st.mtimeMs < ICO_TTL) return fs.readFile(f, (e2, b) => out(e2 || !b.length ? null : b));
    if (icoWait.has(dom)) return icoWait.get(dom).push(out);
    const m = Math.floor(Date.now() / 60e3); if (m !== icoMin) { icoMin = m; icoN = 0; }
    if (++icoN > 60) return out(null);
    icoWait.set(dom, [out]);
    // Сначала сам домен, потом с www (у многих favicon только там)
    icoGet(dom, '/favicon.ico', 2, (b) => {
      const fin = (b2) => { fs.writeFile(f, b2 || '', () => null); const l = icoWait.get(dom) || []; icoWait.delete(dom); l.forEach((o) => o(b2)); };
      if (b || dom.startsWith('www.')) return fin(b);
      icoGet('www.' + dom, '/favicon.ico', 2, fin);
    });
  });
}

// Уведомления в браузеры: письма пользователям и сообщения администратору (Web Push, RFC 8291/8292): сервер кладёт файл в push-out,
// здесь он шифруется для каждого подписанного браузера и отправляется его службе пушей
const b64u = (b) => Buffer.from(b).toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const pubLookup = (h, o, cb) => dns.lookup(h, { all: true }, (e, as) => {
  if (e) return cb(e);
  if (!as.length || as.some((x) => !ipPublic(x.address))) return cb(new Error('внутренний адрес'));
  return o && o.all ? cb(null, as) : cb(null, as[0].address, as[0].family);
});
function vapidJwt(aud, sub, key) {
  const h = b64u(JSON.stringify({ typ: 'JWT', alg: 'ES256' })), p = b64u(JSON.stringify({ aud, exp: Math.floor(Date.now() / 1e3) + 12 * 3600, sub }));
  const sig = crypto.sign('sha256', Buffer.from(h + '.' + p), { key, dsaEncoding: 'ieee-p1363' });
  return h + '.' + p + '.' + b64u(sig);
}
function pushOne(sub, payload, key, pub, subj, file, quiet) {
  try {
    const u = new URL(sub.endpoint);
    // Адрес службы пушей приносит браузер пользователя: только https на обычном порту и только публичные IP
    if (u.protocol !== 'https:' || u.port || net.isIP(u.hostname.replace(/^\[|\]$/g, ''))) return;
    const ua = Buffer.from(sub.keys.p256dh, 'base64'), auth = Buffer.from(sub.keys.auth, 'base64');
    const ec = crypto.createECDH('prime256v1'); ec.generateKeys();
    const as = ec.getPublicKey(), shared = ec.computeSecret(ua), salt = crypto.randomBytes(16);
    const ikm = Buffer.from(crypto.hkdfSync('sha256', shared, auth, Buffer.concat([Buffer.from('WebPush: info\0'), ua, as]), 32));
    const cek = Buffer.from(crypto.hkdfSync('sha256', ikm, salt, Buffer.from('Content-Encoding: aes128gcm\0'), 16));
    const nonce = Buffer.from(crypto.hkdfSync('sha256', ikm, salt, Buffer.from('Content-Encoding: nonce\0'), 12));
    const c = crypto.createCipheriv('aes-128-gcm', cek, nonce);
    const ct = Buffer.concat([c.update(Buffer.concat([Buffer.from(payload), Buffer.from([2])])), c.final(), c.getAuthTag()]);
    const rs = Buffer.alloc(4); rs.writeUInt32BE(4096);
    const body = Buffer.concat([salt, rs, Buffer.from([as.length]), as, ct]);
    const rq = https.request(u, { method: 'POST', timeout: 15e3, lookup: pubLookup, headers: { TTL: '86400', Urgency: quiet ? 'low' : 'high', 'Content-Encoding': 'aes128gcm', 'Content-Type': 'application/octet-stream',
      'Content-Length': body.length, Authorization: 'vapid t=' + vapidJwt(u.origin, subj, key) + ', k=' + pub } }, (r) => {
      r.resume();
      // Подписка больше не действует (браузер отписался) — забываем её
      if (r.statusCode === 404 || r.statusCode === 410) { try { fs.unlinkSync(file); } catch (e) { /* уже удалена */ } }
    });
    rq.on('error', () => null); rq.on('timeout', () => rq.destroy()); rq.end(body);
  } catch (e) { /* неверная подписка — пропускаем */ }
}
setInterval(() => {
  let out = [];
  try { out = fs.readdirSync(SP + '/push-out').filter((x) => x.endsWith('.json')); } catch (e) { return; }
  if (!out.length) return;
  let key = null, pub = '';
  try {
    key = crypto.createPrivateKey(fs.readFileSync(SP + '/vapid.pem'));
    pub = b64u(crypto.createPublicKey(key).export({ type: 'spki', format: 'der' }).subarray(-65));
  } catch (e) { key = null; }
  const subs = [];
  try { for (const f of fs.readdirSync(SP + '/push-subs')) if (f.endsWith('.json')) subs.push([SP + '/push-subs/' + f, JSON.parse(fs.readFileSync(SP + '/push-subs/' + f, 'utf8'))]); } catch (e) { /* нет подписок */ }
  for (const f of out.slice(0, 20)) {
    let m = null;
    try { m = JSON.parse(fs.readFileSync(SP + '/push-out/' + f, 'utf8')); } catch (e) { /* испорчен */ }
    try { fs.unlinkSync(SP + '/push-out/' + f); } catch (e) { /* уже удалён */ }
    if (!m || !key) continue;
    const pl = JSON.stringify({ title: String(m.title || (brand() || {}).name || 'JS Mail').slice(0, 120), body: String(m.body || '').slice(0, 300), url: String(m.url || APP), tag: String(m.tag || '').slice(0, 80), quiet: !!m.quiet });
    // Каждому своё: администратору — «adm», владельцу ящика — «b:ящик». Подписки прежних версий (без поля adm) — администраторские
    const to = String(m.to || ''), mine = (s) => (to === 'adm' ? s.adm === true || s.adm === undefined : to.startsWith('b:') && !!s.box && to === 'b:' + s.box);
    for (const [file, s] of subs) if (s && s.endpoint && s.keys && mine(s)) pushOne(s, pl, key, pub, String(m.sub || 'mailto:postmaster@localhost'), file, !!m.quiet);
  }
}, 4e3);

// Свой бренд (web/brand.sh): название, цвет и логотип подставляются в страницу здесь, до отправки, — старые не мелькают.
// Файла нет или он испорчен — обычный вид
const BDIR = SP + '/app/brand/';
const BCLR = { violet: ['#7c3aed', '#a855f7'], blue: ['#2563eb', '#06b6d4'], teal: ['#0f766e', '#06b6d4'], green: ['#047857', '#22c55e'], amber: ['#b45309', '#f59e0b'], orange: ['#c2410c', '#ef4444'],
  red: ['#be123c', '#f97316'], pink: ['#be185d', '#8b5cf6'], indigo: ['#4338ca', '#6366f1'], graphite: ['#334155', '#64748b'] };
let BRND = { key: '', b: null };
function brand() {
  let st;
  try { st = fs.statSync(BDIR + 'brand.json'); } catch (e) { BRND = { key: '', b: null }; return null; }
  const key = st.mtimeMs + ':' + st.size + ':' + st.ino;
  if (BRND.key === key) return BRND.b;
  let b = null;
  try {
    const j = JSON.parse(fs.readFileSync(BDIR + 'brand.json', 'utf8'));
    const v = /^[a-f0-9]{1,16}$/.test(j.v) ? j.v : '0', acc = BCLR[j.acc] ? j.acc : '';
    b = { name: String(j.name || '').slice(0, 30), acc, v, img: '', clr: BCLR[acc || 'violet'] };
    if (j.logo) b.img = 'data:image/png;base64,' + fs.readFileSync(BDIR + 'logo.png').toString('base64');
  } catch (e) { b = null; }
  BRND = { key, b };
  return b;
}
const hesc = (s) => String(s).replace(/[&<>"']/g, (c) => '&#' + c.charCodeAt(0) + ';');
const ICRE = /img\/icon-(?:192|512|mask|apple)\.png/g;
const brandIcons = (s, b) => (b && b.img ? s.replace(ICRE, (m) => m + '?b=' + b.v) : s);
function brandPage(html, b) {
  if (!b) return html;
  const n = hesc(b.name), J = JSON.stringify({ name: b.name, acc: b.acc, logo: !!b.img }).replace(/</g, '\\u003c');
  html = brandIcons(html, b);
  if (b.img) {
    // Логотип встроен в страницу дважды: значок вкладки и шапка (заставка берёт его из шапки)
    html = html.replace(/(<link rel="icon" href=")data:[^"]+"/, (m, a) => a + b.img + '"').replace(/(<img class="logo"[^>]* src=")data:[^"]+"/, (m, a) => a + b.img + '"')
      .replace(/(<meta property="og:image" content="[^"]*\/)img\/og\.jpg"/, (m, a) => a + 'img/icon-512.png?b=' + b.v + '"')
      .replace('<meta property="og:image:width" content="1200">', '<meta property="og:image:width" content="512">').replace('<meta property="og:image:height" content="630">', '<meta property="og:image:height" content="512">')
      .replace('content="summary_large_image"', 'content="summary"');
  }
  if (b.name) {
    html = html.replace(/<title>[^<]*<\/title>/, () => '<title>' + n + '</title>').replace(/(<meta property="og:title" content=")[^"]*"/, (m, a) => a + n + '"')
      .replace(/(<meta name="apple-mobile-web-app-title" content=")[^"]*"/, (m, a) => a + n + '"')
      .replace(/(<h1 id="ttl">)[^<]*/, (m, a) => a + n).replace(/(<img alt="" id="splogo"><b>)[^<]*/, (m, a) => a + n);
  }
  if (b.acc) html = html.replace(/(<meta name="theme-color" content=")[^"]*"/, (m, a) => a + b.clr[0] + '"').replace('<div id="splash">', () => '<div id="splash" style="--acc:' + b.clr[0] + ';--acc2:' + b.clr[1] + ';--glow:' + b.clr[0] + '73">');
  return html.replace('<head>', () => '<head><script>window.JSMB=' + J + '</script>');
}

const MANIFEST = JSON.stringify({
  name: 'JS Mail — почта', short_name: 'Почта', lang: 'ru', start_url: APP, scope: APP, display: 'standalone',
  background_color: '#f4f4fb', theme_color: '#7c3aed', description: 'Почта, уведомления и настройки ящика',
  icons: [{ src: 'img/icon-192.png', sizes: '192x192', type: 'image/png' }, { src: 'img/icon-512.png', sizes: '512x512', type: 'image/png' },
    { src: 'img/icon-mask.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' }],
});
// Страница — сразу сохранённая на устройстве, свежая — следом; картинки — из кэша; запросы к серверу не кэшируются
const SW = `const C = 'jsm-v3', APP = '${APP}', PG = new URL(self.registration.scope).pathname;
self.addEventListener('install', (e) => { self.skipWaiting(); e.waitUntil(caches.open(C).then((c) => c.add(PG)).catch(() => null)); });
self.addEventListener('activate', (e) => e.waitUntil(caches.keys().then((ks) => Promise.all(ks.filter((k) => k !== C).map((k) => caches.delete(k)))).then(() => self.clients.claim())));
self.addEventListener('fetch', (e) => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET' || u.origin !== location.origin) return;
  if (u.pathname === PG || u.pathname === PG + 'index.html') {
    // Сохранённая страница — сразу, свежая — следом; изменилась (вышла новая версия) — говорим открытой странице
    const net = fetch(e.request).then(async (r) => {
      const c = await caches.open(C);
      // Панель с этого адреса убрали — сохранённую страницу больше не показываем
      if (!r.ok) { if (r.type === 'opaqueredirect' || r.status === 404) await c.delete(PG); return r; }
      const old = await c.match(PG), a = r.clone(), t = old ? await old.clone().text() : '', n = await r.clone().text();
      await c.put(PG, a);
      if (old && t !== n) for (const w of await self.clients.matchAll({ type: 'window' })) w.postMessage('jsm-new');
      return r;
    });
    e.waitUntil(net.catch(() => null));
    e.respondWith(caches.open(C).then((c) => c.match(PG)).then((m) => m || net));
  } else if (u.pathname.startsWith(APP + 'img/')) {
    e.respondWith(caches.match(e.request).then((m) => m || fetch(e.request).then((r) => { if (r.ok) { const k = r.clone(); caches.open(C).then((c) => c.put(e.request, k)); } return r; })));
  }
});
self.addEventListener('push', (e) => {
  let d = {}; try { d = e.data ? e.data.json() : {}; } catch (x) { d = {}; }
  e.waitUntil(self.registration.showNotification(d.title || 'JS Mail', { body: d.body || '', icon: APP + 'img/icon-192.png', badge: APP + 'img/icon-192.png', tag: d.tag || 'jsm-srv-' + Date.now(), silent: !!d.quiet, data: { u: d.url || APP } }));
});
self.addEventListener('notificationclick', (e) => {
  e.notification.close();
  const u = (e.notification.data && e.notification.data.u) || APP;
  e.waitUntil(self.clients.matchAll({ type: 'window' }).then((l) => { if (l[0]) { l[0].focus(); if (u !== APP) l[0].postMessage({ go: u }); return null; } return self.clients.openWindow(u); }));
});`;
// Свои значки: версия стоит прямо в адресе, поэтому старые из кэша не берутся; название — в заголовке уведомления
const brandSw = (b) => { const s = brandIcons(SW, b); return b && b.name ? s.replace("d.title || 'JS Mail'", () => 'd.title || ' + JSON.stringify(b.name)) : s; };
// Публичная страница состояния: без входа, данные — status.json (пишет js-mail status-page --cron)
const STATUS_PAGE = `<!DOCTYPE html><html lang="ru"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Состояние почты</title><meta name="robots" content="noindex"><link rel="icon" href="img/icon-192.png"><style>
:root{--bg:#f4f4fb;--card:#fff;--tx:#151826;--mu:#6b7085;--ln:#e6e7f0;--ok:#16a34a;--bad:#dc2626;--warn:#d97706;--acc:#7c3aed}
@media(prefers-color-scheme:dark){:root{--bg:#0f1117;--card:#181b24;--tx:#eceef5;--mu:#9aa0b4;--ln:#262a36}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--tx);font:15px/1.5 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}
main{max-width:720px;margin:0 auto;padding:28px 16px 40px}h1{font-size:22px;margin:0 0 4px}.mu{color:var(--mu);font-size:13px}
.hero{display:flex;gap:14px;align-items:center;background:var(--card);border:1px solid var(--ln);border-radius:18px;padding:18px;margin:18px 0}
.dot{width:44px;height:44px;border-radius:50%;flex:none;display:grid;place-items:center;color:#fff;font-size:22px;font-weight:700}
.ok .dot{background:var(--ok)}.down .dot{background:var(--bad)}.maint .dot{background:var(--warn)}.hero b{font-size:18px;display:block}
.card{background:var(--card);border:1px solid var(--ln);border-radius:18px;padding:6px 18px;margin:14px 0}
.row{display:flex;justify-content:space-between;gap:10px;padding:12px 0;border-top:1px solid var(--ln)}.row:first-child{border-top:0}
.s{font-weight:600;white-space:nowrap}.s.y{color:var(--ok)}.s.n{color:var(--bad)}
.bars{display:flex;gap:3px;height:34px;align-items:stretch;margin:14px 0 6px}.bars i{flex:1;border-radius:3px;background:var(--ok)}
.bars i.w{background:var(--warn)}.bars i.b{background:var(--bad)}.bars i.e{background:var(--ln)}h2{font-size:15px;margin:18px 0 4px}
.ev{padding:10px 0;border-top:1px solid var(--ln)}.ev:first-child{border-top:0}footer{margin-top:24px;text-align:center}
</style></head><body><main><h1 id="h">Состояние почты</h1><div class="mu" id="u">Загрузка…</div><div id="c"></div>
<footer class="mu">Страница обновляется сама каждую минуту</footer></main><script>
const $=(s)=>document.querySelector(s),e=(s)=>String(s==null?"":s).replace(/[&<>"']/g,(c)=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"})[c]);
const en=!/^(ru|uk|be|kk)/i.test(navigator.language||"ru");const T=(r,n)=>(en?n:r);if(en)document.documentElement.lang="en";
const fd=(t)=>new Date(t*1e3).toLocaleString(en?"en-GB":"ru-RU",{day:"numeric",month:"short",hour:"2-digit",minute:"2-digit"});
const SV={in:["Приём писем","Receiving mail"],out:["Отправка писем","Sending mail"],imap:["Почта в программах и на телефоне","Mail apps and phones"],web:["Веб-почта","Webmail"]};
async function load(){let s;try{const r=await fetch("status.json?"+Date.now(),{cache:"no-store"});if(!r.ok)throw 0;s=await r.json();}catch(x){$("#u").textContent=T("Нет данных — сервер не отвечает или страница выключена","No data — the server is not responding or the page is off");return;}
const st=s.state,H={ok:["Всё работает","All systems operational","✓"],down:["Есть сбой","Partial outage","!"],maint:["Идут работы","Maintenance in progress","⚙"]}[st]||["?","?","?"];
$("#h").textContent=T("Состояние почты","Mail status")+(s.domain?" · "+s.domain:"");document.title=$("#h").textContent;
$("#u").textContent=T("Проверено ","Checked ")+fd(s.ts)+(Date.now()/1e3-s.ts>900?T(" — данные устарели"," — data is stale"):"");
let h='<div class="hero '+e(st)+'"><span class="dot">'+H[2]+"</span><div><b>"+T(H[0],H[1])+'</b><div class="mu">'+(st==="maint"?e(s.note)+(s.since?" · "+T("с ","since ")+fd(s.since):""):st==="down"?T("Мы уже знаем и чиним. Письма не потеряются: отправители повторят доставку.","We are on it. No mail will be lost: senders will retry delivery."):T("Почта принимается, отправляется и открывается","Mail is being received, sent and delivered"))+"</div></div></div>";
if(s.plan)h+='<div class="card"><div class="row"><span><b>'+T("Плановые работы","Scheduled maintenance")+'</b><div class="mu">'+e(s.plan.t)+'</div></span><span class="mu">'+fd(s.plan.a)+" — "+fd(s.plan.b)+"</span></div></div>";
h+='<div class="card">'+(s.svc||[]).map((x)=>'<div class="row"><span>'+e(SV[x.k]?T(SV[x.k][0],SV[x.k][1]):x.n)+'</span><span class="s '+(x.ok?"y":"n")+'">'+(x.ok?T("работает","operational"):T("не отвечает","down"))+"</span></div>").join("")+"</div>";
h+="<h2>"+T("Доступность за 30 дней","Uptime, last 30 days")+" · "+e(s.up30)+'%</h2><div class="bars">'+(s.days||[]).map((d)=>'<i class="'+(d<0?"e":d>0.05?"b":d>0?"w":"")+'" title="'+(d<0?"—":(100-d*100).toFixed(1)+"%")+'"></i>').join("")+'</div><div class="mu" style="display:flex;justify-content:space-between"><span>'+T("30 дней назад","30 days ago")+"</span><span>"+T("сегодня","today")+"</span></div>";
const ev=(s.events||[]).slice(0,10);if(ev.length)h+="<h2>"+T("Последние события","Recent events")+'</h2><div class="card">'+ev.map((x)=>'<div class="ev"><b>'+({ok:T("Всё снова работает","Resolved"),down:T("Сбой","Outage"),maint:T("Работы","Maintenance")}[x.st]||e(x.st))+'</b> <span class="mu">'+fd(x.ts)+"</span>"+(x.t?'<div class="mu">'+e(x.t)+"</div>":"")+"</div>").join("")+"</div>";
$("#c").innerHTML=h;}
load();setInterval(load,60e3);
</script></body></html>`;
// Скрипты страницы встроены в неё: разрешаются только они — по отпечатку (sha256), без 'unsafe-inline'.
// Стили остаются встроенными (style="…" в разметке) — они не выполняют код.
const scriptHashes = (html) => { const h = [], re = /<script>([\s\S]*?)<\/script>/g; let m; while ((m = re.exec(html))) h.push("'sha256-" + crypto.createHash('sha256').update(m[1], 'utf8').digest('base64') + "'"); return h.join(' '); };
const cspFor = (html) => "default-src 'self'; script-src 'self' " + scriptHashes(html) + " https://st.max.ru; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob: https:; connect-src 'self'; base-uri 'none'; form-action 'none'; object-src 'none'";
const STATUS_CSP = cspFor(STATUS_PAGE);

const SRV = http.createServer((req, res) => {
  const url = req.url.split('?')[0];
  if (req.method === 'POST' && url === HOOK) {
    if (!same(req.headers['x-max-bot-api-secret'], SECRET)) { req.resume(); return json(res, 404, {}); }
    return body(req, 1048576, (b) => {
      try { JSON.parse(b); } catch (e) { return json(res, 400, {}); }
      put('in', b);
      json(res, 200, { ok: true });
    });
  }
  if (WEB && url.startsWith(APP)) {
    const rest = url.slice(APP.length);
    if (req.method === 'GET' && (rest === '' || rest === 'index.html')) {
      // Страница больше мегабайта: отдаём сжатой (Brotli, если браузер умеет, — на четверть легче gzip) и с ETag — повторное открытие получает «304, не изменилась»
      let st;
      try { st = fs.statSync(SP + '/app/index.html'); } catch (e) { return text(res, 503, 'Панель ещё не готова'); }
      const bd = brand(), key = st.mtimeMs + ':' + st.size + '|' + BRND.key;
      if (!PAGE || PAGE.key !== key) {
        let html;
        try { html = Buffer.from(brandPage(fs.readFileSync(SP + '/app/index.html', 'utf8'), bd)); } catch (e) { return text(res, 503, 'Панель ещё не готова'); }
        PAGE = { key, html, csp: cspFor(String(html)), etag: '"' + crypto.createHash('sha1').update(html).digest('hex').slice(0, 20) + '"' };
        // Свой адрес панели (https://mail.example.ru/): та же страница с корня, файлы и запросы — по /js-mail-app/
        const rh = Buffer.from(String(html).replace('<head>', '<head><base href="/js-mail-app/">'));
        PAGE.root = { html: rh, etag: PAGE.etag.slice(0, -1) + 'r"' };
      }
      const P = req.headers['x-jsm-root'] === '1' ? PAGE.root : PAGE;
      const hd = { 'Content-Security-Policy': P === PAGE ? PAGE.csp : PAGE.csp.replace("base-uri 'none'", "base-uri 'self'"), 'Cache-Control': 'no-cache', ETag: P.etag, Vary: 'Accept-Encoding' };
      if (String(req.headers['if-none-match'] || '').split(/\s*,\s*/).includes(P.etag)) { res.writeHead(304, Object.assign({}, base, hd)); return res.end(); }
      // Сжимаем один раз, при первом обращении
      const ae = String(req.headers['accept-encoding'] || '');
      if (/\bbr\b/.test(ae)) {
        if (!P.br) P.br = zlib.brotliCompressSync(P.html, { params: { [zlib.constants.BROTLI_PARAM_QUALITY]: 9, [zlib.constants.BROTLI_PARAM_SIZE_HINT]: P.html.length } });
        return send(res, 200, 'text/html; charset=utf-8', P.br, Object.assign(hd, { 'Content-Encoding': 'br' }));
      }
      if (/\bgzip\b/.test(ae)) {
        if (!P.gz) P.gz = zlib.gzipSync(P.html, { level: 9 });
        return send(res, 200, 'text/html; charset=utf-8', P.gz, Object.assign(hd, { 'Content-Encoding': 'gzip' }));
      }
      return send(res, 200, 'text/html; charset=utf-8', P.html, hd);
    }
    if (req.method === 'POST' && rest === 'api') return api(req, res);
    if (req.method === 'POST' && rest === 'up') return upload(req, res);
    if (req.method === 'POST' && rest === 'big') return bigUp(req, res);
    const bg = /^d\/([a-f0-9]{40})(\/get)?$/.exec(rest);
    if (bg && (req.method === 'GET' || req.method === 'HEAD')) return bigGet(req, res, bg[1], !!bg[2]);
    if (req.method === 'GET' && rest.startsWith('f/')) return file(res, rest.slice(2));
    // Значок приложения — свой, если администратор загрузил логотип
    const bi = req.method === 'GET' && /^img\/(icon-(?:192|512|mask|apple)\.png)$/.exec(rest), bb = bi && brand();
    if (bb && bb.img)
      return fs.readFile(BDIR + bi[1], (e, d) => (e ? text(res, 404, 'Not found') : send(res, 200, 'image/png', d, { 'Cache-Control': 'public, max-age=86400' })));
    // Обычный значок JS Mail — для кнопки «Убрать» в разделе «Ваш бренд»
    if (req.method === 'GET' && rest === 'img/std-192.png') return fs.readFile(SP + '/app/img/icon-192.png', (e, d) => (e ? text(res, 404, 'Not found') : send(res, 200, 'image/png', d, { 'Cache-Control': 'public, max-age=86400' })));
    if (req.method === 'GET' && /^img\/[a-z0-9-]{2,40}\.(webp|jpg|png|woff2)$/.test(rest))
      return fs.readFile(SP + '/app/' + rest, (e, d) => (e ? text(res, 404, 'Not found') : send(res, 200, { jpg: 'image/jpeg', png: 'image/png', webp: 'image/webp', woff2: 'font/woff2' }[rest.split('.').pop()], d, { 'Cache-Control': 'public, max-age=86400' })));
    // Страница состояния — без входа; выключена администратором — status.json нет, страница 404
    if (req.method === 'GET' && (rest === 'status' || rest === 'status.json')) {
      return fs.readFile(SP + '/app/status.json', (er, d) => {
        if (er) return text(res, 404, 'Not found');
        if (rest === 'status.json') return send(res, 200, 'application/json; charset=utf-8', d, { 'Cache-Control': 'no-cache' });
        return send(res, 200, 'text/html; charset=utf-8', STATUS_PAGE, { 'Content-Security-Policy': STATUS_CSP, 'Cache-Control': 'no-cache' });
      });
    }
    // security.txt (RFC 9116): контакт для сообщений об уязвимостях; срок — полгода от запроса
    if (req.method === 'GET' && rest === 'security.txt')
      return fs.readFile(SP + '/app/security.txt', (er, d) => (er ? text(res, 404, 'Not found') : send(res, 200, 'text/plain; charset=utf-8', String(d).trimEnd() + '\nExpires: ' + new Date(Date.now() + 180 * 864e5).toISOString().replace(/\.\d+Z$/, 'Z') + '\n', { 'Cache-Control': 'public, max-age=86400' })));
    // Установка как приложения (PWA): описание и фоновый помощник
    if (req.method === 'GET' && rest === 'manifest.webmanifest') {
      const b = brand();
      let m = brandIcons(MANIFEST, b);
      if (b) { m = JSON.parse(m); if (b.name) { m.name = b.name; m.short_name = b.name; } if (b.acc) m.theme_color = b.clr[0]; m = JSON.stringify(m); }
      return send(res, 200, 'application/manifest+json', m, { 'Cache-Control': 'public, max-age=3600' });
    }
    if (req.method === 'GET' && rest === 'sw.js') return send(res, 200, 'text/javascript; charset=utf-8', brandSw(brand()), { 'Cache-Control': 'no-cache', 'Service-Worker-Allowed': '/' });
    // Логотип в подписи письма: открывается у получателей, поэтому без входа и надолго в кэше
    if (req.method === 'GET' && /^sig\/[a-f0-9]{24}\.png$/.test(rest))
      return fs.readFile(SP + '/app/' + rest, (e, d) => (e ? text(res, 404, 'Not found') : send(res, 200, 'image/png', d, { 'Cache-Control': 'public, max-age=31536000, immutable' })));
    // Логотип домена для BIMI: его забирают почтовые службы, поэтому без входа; внутри SVG ничего не выполняется
    if (req.method === 'GET' && /^bimi\/[a-z0-9][a-z0-9.-]{1,250}\.svg$/.test(rest) && !rest.includes('..'))
      return fs.readFile(SP + '/app/' + rest, (e, d) => (e ? text(res, 404, 'Not found') : send(res, 200, 'image/svg+xml', d, { 'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; sandbox", 'Cache-Control': 'public, max-age=3600' })));
    const ic = /^ico\/((?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,24})\.img$/.exec(rest);
    if (req.method === 'GET' && ic && ic[1].length <= 100) return ico(res, ic[1]);
    // Фото профиля из MAX: имя файла случайное, меняется вместе с фото
    const av = /^av\/[a-f0-9]{32}\.(jpg|png|webp)$/.exec(rest);
    if (req.method === 'GET' && av)
      return fs.readFile(SP + '/app/' + rest, (e, d) => (e ? text(res, 404, 'Not found') : send(res, 200, { jpg: 'image/jpeg', png: 'image/png', webp: 'image/webp' }[av[1]], d, { 'Cache-Control': 'private, max-age=604800' })));
  }
  req.resume();
  text(res, 404, 'Not found');
});
// Большой файл по медленной связи грузится дольше пяти минут — обычного предела node
SRV.requestTimeout = 7200e3;
SRV.listen(+process.env.JSM_PORT || 8099);
