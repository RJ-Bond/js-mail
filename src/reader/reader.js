// JS Mail: быстрый читатель почты — первый экран панели, списки писем и открытие письма.
// Отдельный контейнер без сетевых портов: отвечает только через unix-сокет в папке, куда есть доступ у root на сервере.
// Кто и чей ящик может смотреть, решает js-mail ДО обращения сюда; у этого контейнера ключ Stalwart только на чтение.
// Формулы — те же, что в src/web/api.sh, mail.sh и shared.sh (их сравнивает tests/web-api.sh). Любая неудача — код 502,
// и js-mail выполняет запрос прежним способом.
const http = require('http'), fs = require('fs');
const DIR = process.env.JSM_RD || '/rd', URL0 = new URL(process.env.JSM_ST || 'http://stalwart-mail:8080/jmap');
const SOCK = DIR + '/sock/read.sock', agent = new http.Agent({ keepAlive: true, maxSockets: 16, keepAliveMsecs: 30000 });
const USING = ['core', 'mail', 'submission', 'vacationresponse'].map((x) => 'urn:ietf:params:jmap:' + x).concat('urn:stalwart:jmap');
const key = () => fs.readFileSync(DIR + '/key', 'utf8').trim();

// Правила jq: false и null — «пусто», строчные — только латиница, длина и срезы — по символам, а не по половинкам эмодзи
const or = (x, d) => (x === undefined || x === null || x === false ? d : x);
const low = (s) => String(s).replace(/[A-Z]/g, (c) => c.toLowerCase());
const cut = (s, n) => (s.length <= n ? s : Array.from(s).slice(0, n).join(''));
const cmp = (a, b) => { if (a === b) return 0; if (a === undefined || a === null) return -1; if (b === undefined || b === null) return 1; return typeof a === 'string' ? Buffer.compare(Buffer.from(a), Buffer.from(b)) : a < b ? -1 : 1; };
const by = (l, f) => l.map((x) => [f(x), x]).sort((p, q) => { for (let i = 0; i < p[0].length; i++) { const c = cmp(p[0][i], q[0][i]); if (c) return c; } return 0; }).map((x) => x[1]);
const list = (m, i) => (m[i] && Array.isArray(m[i][1].list) ? m[i][1].list : []);
const tag = (m, t) => (m.find((x) => x[2] === t) || [])[1];

function post(calls, cal) {
  return new Promise((ok, no) => {
    const b = Buffer.from(JSON.stringify({ using: cal ? USING.concat('urn:ietf:params:jmap:calendars') : USING, methodCalls: calls }));
    const q = http.request({ agent, host: URL0.hostname, port: URL0.port, path: URL0.pathname, method: 'POST', timeout: 8000,
      headers: { Authorization: 'Bearer ' + key(), 'Content-Type': 'application/json', 'Content-Length': b.length } }, (r) => {
      const p = []; let z = 0;
      r.on('data', (c) => { z += c.length; if (z > 67108864) q.destroy(new Error('ответ слишком большой')); else p.push(c); });
      r.on('end', () => {
        if (r.statusCode !== 200) return no(new Error('Stalwart: код ' + r.statusCode));
        let o; try { o = JSON.parse(Buffer.concat(p)); } catch (e) { return no(new Error('Stalwart: не JSON')); }
        const m = o.methodResponses; if (!Array.isArray(m)) return no(new Error('Stalwart: нет ответов'));
        const e = m.find((x) => x[0] === 'error'); if (e) return no(new Error('Stalwart: ' + e[1].type));
        for (const x of m) if (x[0] === 'Email/get') for (const y of list([x], 0)) fromFix(y);
        ok(m);
      });
      r.on('error', no);
    });
    q.on('timeout', () => q.destroy(new Error('Stalwart не ответил')));
    q.on('error', no); q.end(b);
  });
}
// Соединение, которое Stalwart закрыл, пока оно простаивало, — один повтор: запросы только читают
const jm = (c, cal) => post(c, cal).catch((e) => { if (e.code === 'ECONNRESET' || e.code === 'EPIPE') return post(c, cal); throw e; });

// Имя отправителя по частям в кавычках: лишние пробелы на стыках (см. JQ_FROMFIX в src/mail/mailbox.sh)
function fromFix(m) {
  const raw = or(m['header:From:asRaw'], ''), f = (m.from || [])[0];
  delete m['header:From:asRaw'];
  if (!/^\s*"\s*=\?/.test(raw) || !f || !f.name) return;
  const w = [...raw.matchAll(/=\?([^?\s]+)\?([BbQq])\?([^?]*)\?=(\s*)/g)]; if (w.length < 2) return;
  const len = (x) => { const u = /^utf-?8/.test(low(x[1])); let t = x[3];
    if (low(x[2]) === 'b') return u ? Array.from(Buffer.from(t, 'base64').toString('utf8')).length : Math.floor((t.replace(/=/g, '').length * 3) / 4);
    if (u) t = t.replace(/=[89ABab][0-9A-Fa-f]/g, ''); return Array.from(t.replace(/=[0-9A-Fa-f]{2}/g, 'x')).length; };
  const n = Array.from(f.name); let p = raw.slice(0, w[0].index).replace(/^ /, '').replace(/^"/, '').length;
  for (let i = 0; i < w.length - 1; i++) {
    p += len(w[i]);
    if (w[i][4].length > 0 && w[i].index + w[i][0].length === w[i + 1].index) { if (n[p] !== ' ') return; n.splice(p, 1); }
  }
  f.name = n.join('');
}
const FR = 'header:From:asRaw', LU = 'header:List-Unsubscribe:asURLs', LI = 'header:List-Id:asText', PR = 'header:Precedence:asText', AS = 'header:Auto-Submitted:asText', AR = 'header:Authentication-Results:asText:all';
const bulk = (m) => or(m[LU], []).length > 0 || or(m[LI], '') !== '' || /bulk|list/.test(low(or(m[PR], '')));
const who = (m) => { const f = (m.from || [])[0] || {}; return or(f.name, '') !== '' ? f.name : or(f.email, ''); };
const mail = (m) => low(or(((m.from || [])[0] || {}).email, ''));
const seen = (m) => or((m.keywords || {}).$seen, false);
const iso = (t) => new Date(t).toISOString().replace(/\.\d+Z$/, 'Z');
const q = (id, f, limit, t, x) => ['Email/query', Object.assign({ accountId: id, filter: f, sort: [{ property: 'receivedAt', isAscending: false }], limit }, x), t];
const g = (id, from, t, properties) => ['Email/get', { accountId: id, '#ids': { resultOf: from, name: 'Email/query', path: '/ids' }, properties }, t];
const acc = (a) => (a && typeof a === 'object' && 'name' in a ? a : null);

const CC = /\p{Cc}/gu, str = (x) => (typeof x === 'string' ? x : JSON.stringify(x));
const num = (x) => { const v = typeof x === 'number' ? x : typeof x === 'string' && /^-?\d+(\.\d+)?$/.test(x) ? +x : 0; return Math.floor(v); };
const adr = (l) => (l || []).map((x) => (or(x.name, '') !== '' ? x.name + ' <' + or(x.email, '') + '>' : or(x.email, ''))).join(', ');
const nm = (l) => { const f = (l || [])[0] || {}; return or(f.name, '') !== '' ? f.name : or(f.email, ''); };
const ROW = ['from', FR, 'to', 'subject', 'receivedAt', 'keywords', 'preview', 'hasAttachment', 'threadId', 'mailboxIds', 'size'];
const thr = (id, from) => ['Thread/get', { accountId: id, '#ids': { resultOf: from, name: 'Email/get', path: '/list/*/threadId' } }, 't'];

const OPS = {
  // Страница писем папки, поиска или фильтра (web_mails). x — параметры как прислала панель, dre — признаки отчёта о недоставке
  async mails({ id, x, dre, snz }) {
    const pos = Math.max(0, num(or(x.pos, 0))), box = str(or(x.box, '')), text = cut(str(or(x.q, '')).replace(CC, ' '), 100);
    const f = x.f && typeof x.f === 'object' && !Array.isArray(x.f) ? x.f : {}, all = f.all === true, fl = box === '@flagged';
    const kind = f.p === true ? 'p' : f.n === true ? 'n' : '', flt = {};
    if (box && !fl && !all && !/^[A-Za-z0-9_-]{1,64}$/.test(box)) throw new Error('неверная папка');
    if (box && !fl && !all) flt.inMailbox = box;
    else {
      const b = list(await jm([['Mailbox/get', { accountId: id, properties: ['role'] }, '0']]), 0);
      if (fl || all) { if (!all) flt.hasKeyword = '$flagged'; flt.inMailboxOtherThan = b.filter((y) => y.role === 'trash' || y.role === 'junk').map((y) => y.id); }
      else { flt.inMailbox = (b.find((y) => y.role === 'inbox') || {}).id; if (!flt.inMailbox) throw new Error('нет «Входящих»'); }
    }
    if (f.u === true) flt.notKeyword = '$seen';
    if (f.a === true) flt.hasAttachment = true;
    const fr = cut(str(or(f.fr, '')).replace(CC, ''), 100); if (fr) flt.from = fr;
    const d = num(or(f.d, 0)); if (d > 0) flt.after = iso(Date.now() - Math.min(d, 3650) * 864e5);
    if (f.td === true) { const n = new Date(); flt.after = iso(new Date(n.getFullYear(), n.getMonth(), n.getDate())); }
    if (text) flt.text = text;
    let m, total, at;
    if (kind) {
      // Люди или рассылки: заголовки последних 500 писем разбираем сами, страницу собираем по номерам
      const r = await jm([q(id, flt, 500, 'q'), g(id, 'q', 'g', [LU, LI, PR])]), ok = new Set(list(r, 1).filter((y) => bulk(y) === (kind === 'n')).map((y) => y.id));
      const ids = (r[0][1].ids || []).filter((y) => ok.has(y)); total = ids.length; at = pos;
      m = await jm([['Email/get', { accountId: id, ids: ids.slice(pos, pos + 25), properties: ROW }, 'g'], thr(id, 'g')]);
    } else {
      m = await jm([q(id, flt, 25, 'q', { position: pos, calculateTotal: true }), g(id, 'q', 'g', ROW), thr(id, 'g')]);
      total = or(m[0][1].total, 0); at = or(m[0][1].position, 0);
    }
    const tn = new Map(((tag(m, 't') || {}).list || []).map((y) => [y.id, (y.emailIds || []).length])), re = new RegExp(dre, 'i');
    return { total, pos: at, list: by(((tag(m, 'g') || {}).list || []).map((y) => { const to = y.to || [], att = or(y.hasAttachment, false), fe = or(((y.from || [])[0] || {}).email, '');
      return { id: y.id, from: nm(y.from), to: nm(to), fe: low(fe), te: low(or((to[0] || {}).email, '')), more: to.length > 1, subj: or(y.subject, ''), ts: or(y.receivedAt, ''), seen: seen(y),
        fl: or((y.keywords || {}).$flagged, false), tn: tn.get(y.threadId) || 1, snz: or((snz || {})[y.id], 0), prev: cut(or(y.preview, ''), 140), att, mb: Object.keys(y.mailboxIds || {}).sort(cmp)[0] || '',
        sz: att ? or(y.size, 0) : 0, dsn: /^mailer-daemon@/i.test(fe) || re.test(or(y.subject, '')) }; }), (y) => [y.ts]).reverse() };
  },
  // Одно письмо (web_mail). Ответ: 8 цифр — длина заголовка, сам заголовок (новое ли письмо и картинки из него), затем JSON без cids.
  // Отчёт о недоставке разбирает js-mail — такие письма отдаём ему
  async mail({ id, e, dre }) {
    const r = await jm([['Email/get', { accountId: id, ids: [e], properties: ['from', FR, 'to', 'cc', 'replyTo', 'subject', 'receivedAt', 'textBody', 'htmlBody', 'bodyValues', 'attachments', 'keywords', 'mailboxIds', 'threadId', LU, AR],
      fetchTextBodyValues: true, fetchHTMLBodyValues: true, maxBodyValueBytes: 400000 }, '0'], ['Mailbox/get', { accountId: id, properties: ['role'] }, '1'], thr(id, '0'),
      ['Email/get', { accountId: id, '#ids': { resultOf: 't', name: 'Thread/get', path: '/list/*/emailIds' }, properties: ['from', FR, 'receivedAt', 'keywords', 'preview', 'mailboxIds'] }, 'g']]);
    const m = list(r, 0)[0]; if (!m) throw new Error('письма нет');
    const fe = or(((m.from || [])[0] || {}).email, ''), subj = or(m.subject, '');
    if (/^mailer-daemon@/i.test(fe) || new RegExp(dre, 'i').test(subj)) throw new Error('отчёт о недоставке — прежним способом');
    const bx = list(r, 1), bv = m.bodyValues || {}, val = (l, t) => (l || []).filter((x) => x.type === t).map((x) => or((bv[x.partId] || {}).value, '')).join('\n');
    const skip = new Set(bx.filter((x) => x.role === 'trash' || x.role === 'junk').map((x) => x.id)), html = (m.htmlBody || []).some((x) => x.type === 'text/html');
    const pics = new Map();
    if (html) for (const x of (m.htmlBody || []).concat(m.attachments || [])) if (or(x.cid, '') !== '' && /^image\/(png|jpe?g|gif|webp)$/i.test(or(x.type, '')) && !pics.has(x.cid)) pics.set(x.cid, x);
    const head = [seen(m) ? '1' : '0'].concat([...pics.keys()].sort(cmp).slice(0, 20).map((k) => { const x = pics.get(k); return [k.replace(/^<|>$/g, ''), x.blobId, low(x.type), or(x.size, 0)].join('\t'); })).join('\n');
    if (/[^\t\n\x20-\x7e]|\\/.test(head)) throw new Error('необычные имена картинок — прежним способом');
    const auth = low(or((m[AR] || [])[0], '')), av = (k) => (new RegExp(k + '=([a-z]+)').exec(auth) || [])[1] || '', un = m[LU] || [];
    const out = { from: adr(m.from), to: adr(m.to), cc: adr(m.cc), subj, ts: or(m.receivedAt, ''), text: cut(val(m.textBody, 'text/plain'), 60000), html: val(m.htmlBody, 'text/html'),
      trunc: Object.values(bv).some((x) => or(x.isTruncated, false)),
      att: (m.attachments || []).filter((x) => x.type !== 'message/delivery-status').map((x) => ({ name: or(x.name, x.type === 'message/rfc822' ? 'исходное письмо' : 'без имени'), size: or(x.size, 0), type: or(x.type, '') })),
      fe, rt: (m.replyTo || []).map((x) => or(x.email, '')).join(', '), toe: (m.to || []).map((x) => or(x.email, null)), cce: (m.cc || []).map((x) => or(x.email, null)),
      role: or((bx.find((x) => (m.mailboxIds || {})[x.id] && or(x.role, null) !== null) || {}).role, ''), dsn: null,
      thr: by(((tag(r, 'g') || {}).list || []).filter((x) => x.id !== e && !Object.keys(x.mailboxIds || {}).some((k) => skip.has(k)))
        .map((x) => ({ id: x.id, from: nm(x.from), ts: or(x.receivedAt, ''), seen: seen(x), prev: cut(or(x.preview, ''), 120) })), (x) => [x.ts]).slice(-20),
      auth: { spf: av('spf'), dkim: av('dkim'), dmarc: av('dmarc'), srv: (/^\s*([a-z0-9.-]+)/.exec(auth) || [])[1] || '' }, fl: or((m.keywords || {}).$flagged, false),
      unsub: un.find((x) => /^https:\/\//i.test(x)) || un.find((x) => /^mailto:/i.test(x)) || '' };
    return String(head.length).padStart(8, '0') + head + JSON.stringify(out);
  },
  // «Мой ящик»: дни недели, последние письма, «Ждут ответа», пароли приложений, календарь, вложения (web_box_more)
  async more({ id, a, logins }) {
    const m1 = await jm([['Mailbox/get', { accountId: id, properties: ['role'] }, '0'], ['x:AppPassword/query', { accountId: id }, '1'],
      ['x:AppPassword/get', { accountId: id, '#ids': { resultOf: '1', name: 'x:AppPassword/query', path: '/ids' } }, '2']]);
    const box = (r) => or((list(m1, 0).find((x) => x.role === r) || {}).id, ''), inb = box('inbox'), snt = box('sent');
    const apps = by(list(m1, 2).map((x) => ({ id: x.id, desc: or(x.description, ''), ts: or(x.createdAt, '') })), (x) => [x.ts]);
    const d0 = new Date(), days = [6, 5, 4, 3, 2, 1, 0].map((i) => { const t = new Date(d0.getFullYear(), d0.getMonth(), d0.getDate() - i); return { d: String(t.getDate()).padStart(2, '0') + '.' + String(t.getMonth() + 1).padStart(2, '0'), a: iso(t), b: iso(+t + 864e5) }; });
    let r = [], w = [], cal = [], atts = [];
    if (inb) {
      const now = Date.now(), one = (f, t) => ['Email/query', { accountId: id, filter: f, calculateTotal: true, limit: 1 }, t];
      [r, w, cal, atts] = await Promise.all([
        jm(days.flatMap((x, k) => [one({ inMailbox: inb, after: x.a, before: x.b }, 'i' + k)].concat(snt ? [one({ inMailbox: snt, after: x.a, before: x.b }, 'o' + k)] : []))
          .concat([q(id, { inMailbox: inb }, 25, 'rq'), g(id, 'rq', 'rg', ['from', FR, 'subject', 'receivedAt', 'keywords', 'preview', LU, LI, PR])])),
        jm([q(id, { inMailbox: inb, notKeyword: '$answered', after: iso(now - 14 * 864e5), before: iso(now - 2 * 864e5) }, 60, 'wq'), g(id, 'wq', 'wg', ['from', FR, 'subject', 'receivedAt', 'keywords', LU, LI, AS, PR]),
          q(id, { inMailbox: inb, notKeyword: '$seen' }, 500, 'pq'), g(id, 'pq', 'pg', [LU, LI, PR])]),
        agenda(id).catch(() => []), lastAtt(id, inb).catch(() => [])]);
    }
    const tot = (t) => or((tag(r, t) || {}).total, 0), rg = tag(r, 'rg'), pg = tag(w, 'pg'), wg = tag(w, 'wg');
    return { days: days.map((x, k) => ({ d: x.d, in: tot('i' + k), out: tot('o' + k) })),
      recent: by(((rg && rg.list) || []).map((m) => ({ id: m.id, from: who(m), fe: mail(m), subj: or(m.subject, ''), ts: or(m.receivedAt, ''), seen: seen(m), bulk: bulk(m), prev: cut(or(m.preview, ''), 140) })), (x) => [x.ts]).reverse(),
      ppl: pg && pg.list ? pg.list.filter((m) => !bulk(m)).length : null,
      wait: ((wg && wg.list) || []).filter((m) => { const fe = mail(m);
        return fe !== '' && fe !== a && !/(^|[.+_-])(no-?reply|donotreply|do-not-reply|mailer-daemon|postmaster|notifications?|newsletter|news|info|support|robot|bounce)[@.+_-]|@(noreply|bounce|news)\./i.test(fe)
          && or(m[LU], []).length === 0 && or(m[LI], '') === '' && low(or(m[AS], 'no')).replace(/^ /, '') === 'no' && !/bulk|list|junk|auto/.test(low(or(m[PR], ''))); })
        .map((m) => { const f = m.from[0]; return { id: m.id, from: or(f.name, '') !== '' ? f.name : mail(m), fe: mail(m), subj: or(m.subject, ''), ts: or(m.receivedAt, ''), seen: seen(m) }; }).slice(0, 5),
      logins, apps, cal, atts };
  },
  // Папки с размерами корзины и спама (web_folders)
  async folders({ id }) {
    const b = list(await jm([['Mailbox/get', { accountId: id, properties: ['name', 'role', 'totalEmails', 'unreadEmails', 'sortOrder', 'parentId'] }, '0']]), 0);
    const of = (r) => or((b.find((x) => x.role === r) || {}).id, ''), sz = [['t', of('trash')], ['j', of('junk')]].filter((x) => x[1]);
    const r = sz.length ? await jm(sz.flatMap(([k, i]) => [['Email/query', { accountId: id, filter: { inMailbox: i }, limit: 2000 }, k + 'q'], g(id, k + 'q', k + 'g', ['size'])])) : [];
    const S = (k) => { const l = (tag(r, k + 'g') || {}).list || []; return { n: l.length, size: l.reduce((s, x) => s + or(x.size, 0), 0) }; };
    const O = ['inbox', 'drafts', 'sent', 'archive', 'junk', 'trash'];
    return { folders: by(b.map((x) => ({ id: x.id, name: or(x.name, ''), role: or(x.role, ''), total: or(x.totalEmails, 0), unread: or(x.unreadEmails, 0), sub: x.parentId !== null && x.parentId !== undefined, parent: or(x.parentId, '') })),
      (x) => { const i = O.indexOf(x.role); return [i < 0 ? 50 : i, x.name]; }), trash: S('t'), junk: S('j') };
  },
  // Лента ящиков: числа и последние письма каждого, имена (box_lite, bl_json)
  async lite({ boxes }) {
    const cnt = {}, names = {};
    await Promise.all(boxes.map(async ({ a, id }) => {
      const r = await jm([['Mailbox/get', { accountId: id, properties: ['role', 'unreadEmails'] }, '0'], ['x:Account/get', { ids: [id] }, '1']]);
      const c = acc(list(r, 1)[0]); if (!c) throw new Error('нет учётной записи');
      const b = list(r, 0).find((x) => x.role === 'inbox') || {};
      const m = b.id ? list(await jm([q(id, { inMailbox: b.id }, 3, 'q'), g(id, 'q', 'g', ['receivedAt', 'from', FR, 'subject', 'keywords'])]), 1) : [];
      const lms = by(m.map((x) => ({ id: x.id, ts: or(x.receivedAt, ''), subj: or(x.subject, ''), seen: seen(x), fe: mail(x), from: who(x) })), (x) => [x.ts]).reverse();
      cnt[a] = { un: or(b.unreadEmails, 0), used: or(c.usedDiskQuota, 0), q: or((c.quotas || {}).maxDiskQuota, 0), lms, lm: lms[0] || null };
      names[a] = or(c.description, '');
    }));
    return { cnt, names };
  },
  // Почтовая часть карточки ящика (web_box): строками — учётная запись, поля, логотип подписи, счётчики «Входящих»
  async box({ id, a, rule }) {
    const [m, st] = await Promise.all([jm([['x:MailRule/get', { accountId: id }, '0'], ['VacationResponse/get', { accountId: id }, '1'], ['x:AppPassword/query', { accountId: id }, '2'],
      ['Identity/get', { accountId: id }, '3'], ['x:Account/get', { ids: [id] }, '4']]), stats(id)]);
    const c = acc(list(m, 4)[0]); if (!c) throw new Error('нет учётной записи');
    const I = list(m, 3), ids = I.filter((x) => x.email === a).concat(I), first = (k) => ids.map((x) => or(x[k], '')).find((x) => x.length > 0) || '', v = list(m, 1)[0] || {};
    const bi = { fw: list(m, 0).filter((x) => x.name === rule).flatMap((x) => Object.keys(((x.actions || {}).redirect || {}).addresses || {}).sort(cmp)).join(', '),
      vac: or(v.isEnabled, false), vt: or(v.textBody, '').replace(/\n+$/, ''), n: (m[2][1].ids || []).length, sig: first('textSignature').replace(/\n+$/, '') };
    const logo = /https:\/\/[^"]*\/js-mail-app\/sig\/[a-f0-9]{24}\.png/.exec(first('htmlSignature').replace(/[\r\n]/g, ' '));
    return [JSON.stringify(c), JSON.stringify(bi), logo ? logo[0] : '', st].join('\n');
  },
  // «me»: непрочитанные и имя ящика
  async me({ id }) {
    const m = await jm([['Mailbox/get', { accountId: id, properties: ['role', 'unreadEmails'] }, '0'], ['x:Account/get', { ids: [id] }, '1']]), c = acc(list(m, 1)[0]);
    if (!c) throw new Error('нет учётной записи');
    return or((list(m, 0).find((x) => x.role === 'inbox') || {}).unreadEmails, 0) + '\n' + or(c.description, '').replace(/[\r\n]/g, ' ') + '\n.';
  },
  async ping() { await jm([['x:Domain/query', {}, '0']]); return { ok: true }; },
};
// Непрочитано, всего, время и отправитель последнего письма — через табуляцию (box_stats)
async function stats(id) {
  const b = list(await jm([['Mailbox/get', { accountId: id, properties: ['role', 'unreadEmails', 'totalEmails'] }, '0']]), 0).find((x) => x.role === 'inbox');
  if (!b) return '';
  const m = list(await jm([q(id, { inMailbox: b.id }, 1, 'q'), g(id, 'q', 'g', ['receivedAt', 'from', FR])]), 1)[0];
  return [or(b.unreadEmails, 0), or(b.totalEmails, 0), m ? Math.floor(Date.parse(m.receivedAt) / 1000) || 0 : 0, m ? who(m).replace(/[\t\r\n]/g, ' ') : ''].join('\t');
}
async function agenda(id) {
  const now = Date.now(), t = (x) => iso(x).slice(0, -1);
  const m = await jm([['CalendarEvent/query', { accountId: id, filter: { after: t(now), before: t(now + 7 * 864e5) }, timeZone: 'Etc/UTC', expandRecurrences: true, sort: [{ property: 'start', isAscending: true }], limit: 12 }, 'q'],
    ['CalendarEvent/get', { accountId: id, '#ids': { resultOf: 'q', name: 'CalendarEvent/query', path: '/ids' }, properties: ['title', 'start', 'timeZone', 'showWithoutTime', 'utcStart', 'utcEnd', 'locations', 'status'] }, 'g']], true);
  return by(list(m, 1).filter((x) => or(x.status, '') !== 'cancelled').map((x) => { const f = or(x.timeZone, '') === '';
    return { t: cut(or(x.title, ''), 120), s: or(f ? x.start : x.utcStart, null), e: f ? or(x.utcEnd, '').replace(/Z$/, '') : or(x.utcEnd, null), ad: or(x.showWithoutTime, false),
      l: cut(Object.keys(x.locations || {}).map((k) => or(x.locations[k].name, '')).find((y) => y) || '', 80) }; }), (x) => [x.s]).slice(0, 5);
}
async function lastAtt(id, inb) {
  const m = await jm([q(id, { inMailbox: inb, hasAttachment: true, after: iso(Date.now() - 30 * 864e5) }, 12, 'q'), g(id, 'q', 'g', ['from', FR, 'receivedAt', 'attachments'])]);
  return by(list(m, 1), (x) => [x.receivedAt]).reverse().flatMap((x) => (x.attachments || []).filter((p) => { const n = or(p.name, '');
    return n !== '' && or(p.disposition, 'attachment') === 'attachment' && !/\.(ics|asc|sig|p7s|p7m)$/i.test(n) && !(or(p.type, '').startsWith('image/') && or(p.size, 0) < 20480); })
    .map((p) => ({ id: x.id, n: cut(p.name, 120), z: or(p.size, 0), ts: or(x.receivedAt, ''), from: who(x) }))).slice(0, 4);
}

if (require.main !== module) module.exports = { OPS, fromFix };
else {
  try { fs.unlinkSync(SOCK); } catch (e) { /* не было */ }
  process.umask(0o177);
  http.createServer((req, res) => {
    const p = []; let z = 0;
    req.on('data', (c) => { z += c.length; if (z > 1048576) req.destroy(); else p.push(c); });
    req.on('end', async () => {
      try {
        const o = JSON.parse(Buffer.concat(p)), ID = (x) => /^[A-Za-z0-9]{1,40}$/.test(String(x || ''));
        if (!Object.prototype.hasOwnProperty.call(OPS, o.op)) throw new Error('неизвестный запрос');
        if (o.op === 'lite' ? !Array.isArray(o.boxes) || o.boxes.length > 60 || !o.boxes.every((x) => ID(x.id)) : o.op !== 'ping' && !ID(o.id)) throw new Error('неверный ящик');
        if (o.op === 'mail' && !/^[A-Za-z0-9_-]{1,64}$/.test(String(o.e || ''))) throw new Error('неверное письмо');
        if (o.op === 'mails' && (!o.x || typeof o.x !== 'object')) throw new Error('неверные параметры');
        const r = await OPS[o.op](o); res.writeHead(200); res.end(typeof r === 'string' ? r : JSON.stringify(r));
      } catch (e) { console.error(new Date().toISOString(), e.message); res.writeHead(502); res.end(); }
    });
  }).listen(SOCK, () => console.log('js-mail-read: готов'));
  for (const s of ['SIGTERM', 'SIGINT']) process.on(s, () => process.exit(0));
}
