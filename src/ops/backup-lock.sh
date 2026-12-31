# ============================================================================
# Защита копий от удаления (S3 Object Lock)
# ============================================================================
# Взломанный сервер знает ключи хранилища и может стереть бэкапы. Поэтому у каждого файла бэкапа ставится
# запрет на удаление (режим COMPLIANCE): до срока его не снимет никто, даже с ключом сервера.
# Как устроено:
#   — в бакете включаются версии и Object Lock; restic работает как прежде: его «удаление» лишь прячет файл,
#     а сама версия остаётся до конца срока;
#   — после каждого бэкапа срок у всех нужных файлов продлевается: снимок опирается и на старые файлы,
#     и без продления они остались бы без защиты раньше самого снимка;
#   — спрятанные версии хранилище стирает само через срок + 7 дней (правило жизненного цикла, только наша папка);
#   — стёрли или испортили — «js-mail backup-lock recover ДАТА» возвращает бэкапы на эту дату.
# Правило по умолчанию для всего бакета не ставим: в нём могут лежать чужие файлы.
BLOCK_ENV="$BASE_DIR/backup-lock.env"      # LOCK_DAYS=N — защита включена
BLOCK_STATE="$BASE_DIR/backup-lock.json"   # {ts, st: ok|fail, msg, n, days, until}
block_days() { local d=""; [[ -r "$BLOCK_ENV" ]] && d=$(sed -n 's/^LOCK_DAYS=\([0-9]*\)$/\1/p' "$BLOCK_ENV" | head -n 1); printf '%s' "${d:-0}"; }

# s3x КОМАНДА [аргументы] — запросы к S3, которых нет в restic; ключи — только в окружении
s3x() {
  local ep="${S3_ENDPOINT%/}" p="${S3_PREFIX#/}"
  p="${p%/}"; [[ -n "$ep" ]] || ep="https://s3.amazonaws.com"
  [[ "$ep" == http://* || "$ep" == https://* ]] || ep="https://$ep"
  X_EP="$ep" X_BUCKET="$S3_BUCKET" X_PREFIX="${p:+$p/}restic/" X_REGION="${S3_REGION:-us-east-1}" X_KEY="$S3_ACCESS_KEY" X_SECRET="$S3_SECRET_KEY" \
    python3 -c "$S3X_PY" "$@"
}
read -r -d '' S3X_PY <<'PY' || true
import base64, datetime as dt, hashlib, hmac, http.client, os, ssl, sys, threading, time, urllib.parse as up
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor

E = os.environ
U = up.urlsplit(E["X_EP"])
BUCKET, PREFIX, REGION, KEY, SECRET = (E[k] for k in ("X_BUCKET", "X_PREFIX", "X_REGION", "X_KEY", "X_SECRET"))
NS = "http://s3.amazonaws.com/doc/2006-03-01/"
RULE = "js-mail-backup-lock"
loc = threading.local()


class S3Err(Exception):
    def __init__(self, st, code, msg):
        super().__init__(msg or code or "HTTP %s" % st)
        self.st, self.code = st, code


def strip(root):
    for x in root.iter():
        x.tag = x.tag.split("}")[-1]
    return root


def conn():
    c = getattr(loc, "c", None)
    if c is None:
        if U.scheme == "https":
            c = http.client.HTTPSConnection(U.netloc, timeout=60, context=ssl.create_default_context())
        else:
            c = http.client.HTTPConnection(U.netloc, timeout=60)
        loc.c = c
    return c


def req(method, key="", q=None, body=b"", hdr=None):
    q = q or {}
    enc = lambda s: up.quote(str(s), safe="-_.~")
    path = up.quote(U.path.rstrip("/") + "/" + BUCKET + ("/" + key if key else ""), safe="/-_.~")
    qs = "&".join(enc(k) + "=" + enc(v) for k, v in sorted(q.items()))
    h = {"host": U.netloc}
    h.update({k.lower(): v for k, v in (hdr or {}).items()})
    if body:
        h["content-md5"] = base64.b64encode(hashlib.md5(body).digest()).decode()
    ph = hashlib.sha256(body).hexdigest()
    h["x-amz-content-sha256"] = ph
    last = None
    for attempt in range(4):
        now = dt.datetime.now(dt.timezone.utc)
        ad, day = now.strftime("%Y%m%dT%H%M%SZ"), now.strftime("%Y%m%d")
        h["x-amz-date"] = ad
        names = sorted(h)
        can = "\n".join([method, path, qs, "".join("%s:%s\n" % (k, h[k].strip()) for k in names), ";".join(names), ph])
        scope = "%s/%s/s3/aws4_request" % (day, REGION)
        sts = "\n".join(["AWS4-HMAC-SHA256", ad, scope, hashlib.sha256(can.encode()).hexdigest()])
        k = ("AWS4" + SECRET).encode()
        for part in (day, REGION, "s3", "aws4_request"):
            k = hmac.new(k, part.encode(), hashlib.sha256).digest()
        sig = hmac.new(k, sts.encode(), hashlib.sha256).hexdigest()
        out = {n: v for n, v in h.items() if n != "host"}
        out["Authorization"] = "AWS4-HMAC-SHA256 Credential=%s/%s, SignedHeaders=%s, Signature=%s" % (KEY, scope, ";".join(names), sig)
        try:
            c = conn()
            c.request(method, path + ("?" + qs if qs else ""), body=body or None, headers=out)
            r = c.getresponse()
            data = r.read()
        except (OSError, http.client.HTTPException) as x:
            loc.c = None
            last = S3Err(0, "Network", "нет связи с хранилищем: %s" % x)
            time.sleep(attempt + 1)
            continue
        if r.status < 300:
            return data
        code = msg = ""
        try:
            x = strip(ET.fromstring(data))
            code, msg = x.findtext("Code") or "", x.findtext("Message") or ""
        except ET.ParseError:
            pass
        last = S3Err(r.status, code, msg)
        if r.status not in (429, 500, 502, 503, 504):
            raise last
        time.sleep(attempt + 1)
    raise last


def versions():
    """Все версии нашей папки: (ключ, версия, время, последняя?, метка удаления?)"""
    km = vm = None
    while True:
        q = {"versions": "", "prefix": PREFIX, "max-keys": "1000", "encoding-type": "url"}
        if km is not None:
            q["key-marker"] = km
            if vm:
                q["version-id-marker"] = vm
        r = strip(ET.fromstring(req("GET", q=q)))
        for x in r:
            if x.tag in ("Version", "DeleteMarker"):
                yield (up.unquote_plus(x.findtext("Key")), x.findtext("VersionId"), when(x.findtext("LastModified")),
                       x.findtext("IsLatest") == "true", x.tag == "DeleteMarker")
        if r.findtext("IsTruncated") != "true":
            return
        km, vm = up.unquote_plus(r.findtext("NextKeyMarker") or ""), r.findtext("NextVersionIdMarker")


def when(s):
    return dt.datetime.fromisoformat(s.replace("Z", "+00:00")).timestamp()


def status():
    """on — версии и Object Lock включены; off — нет; no — хранилище не умеет"""
    v = strip(ET.fromstring(req("GET", q={"versioning": ""}))).findtext("Status") or ""
    try:
        lk = strip(ET.fromstring(req("GET", q={"object-lock": ""}))).findtext("ObjectLockEnabled") or ""
    except S3Err as x:
        if x.st == 501 or x.code == "NotImplemented":
            return "no"
        if x.st not in (400, 404, 409):
            raise
        lk = ""
    return "on" if v == "Enabled" and lk == "Enabled" else "off"


def lifecycle(days):
    """Своё правило добавляем к чужим: запрос заменяет весь список правил бакета"""
    try:
        root = strip(ET.fromstring(req("GET", q={"lifecycle": ""})))
    except S3Err as x:
        if x.st != 404:
            raise
        root = ET.Element("LifecycleConfiguration")
    for r in [r for r in root.findall("Rule") if r.findtext("ID") == RULE]:
        root.remove(r)
    if days:
        r = ET.SubElement(root, "Rule")
        ET.SubElement(r, "ID").text = RULE
        ET.SubElement(ET.SubElement(r, "Filter"), "Prefix").text = PREFIX
        ET.SubElement(r, "Status").text = "Enabled"
        ET.SubElement(ET.SubElement(r, "NoncurrentVersionExpiration"), "NoncurrentDays").text = str(days)
    root.set("xmlns", NS)
    if root.findall("Rule"):
        req("PUT", q={"lifecycle": ""}, body=ET.tostring(root))
    else:
        req("DELETE", q={"lifecycle": ""})


def enable(days):
    if status() != "on":
        req("PUT", q={"versioning": ""}, body=b'<VersioningConfiguration xmlns="%s"><Status>Enabled</Status></VersioningConfiguration>' % NS.encode())
        req("PUT", q={"object-lock": ""}, body=b'<ObjectLockConfiguration xmlns="%s"><ObjectLockEnabled>Enabled</ObjectLockEnabled></ObjectLockConfiguration>' % NS.encode())
        if status() != "on":
            raise S3Err(0, "", "хранилище приняло настройки, но Object Lock не включился")
    lifecycle(days + 7)


def protect(days, cache):
    """Продлить запрет у всех действующих файлов. Срок — days + 7, чтобы продлевать раз в неделю, а не каждый день"""
    now = time.time()
    old = {}
    try:
        with open(cache, encoding="utf-8") as f:
            for l in f:
                k, _, t = l.rstrip("\n").rpartition("\t")
                old[k] = int(t)
    except (OSError, ValueError):
        old = {}
    until = int(now + (days + 7) * 86400)
    iso = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(until))
    body = ('<Retention xmlns="%s"><Mode>COMPLIANCE</Mode><RetainUntilDate>%s</RetainUntilDate></Retention>' % (NS, iso)).encode()
    have, todo, bad = {}, [], []
    for k, v, _, last, mark in versions():
        if not last or mark or k.startswith(PREFIX + "locks/"):
            continue
        c = k + "\t" + v
        if old.get(c, 0) >= now + days * 86400:
            have[c] = old[c]
        else:
            todo.append((k, v))

    def one(x):
        try:
            req("PUT", key=x[0], q={"retention": "", "versionId": x[1]}, body=body)
            have[x[0] + "\t" + x[1]] = until
        except S3Err as z:
            bad.append(z)

    with ThreadPoolExecutor(8) as ex:
        list(ex.map(one, todo))
    with open(cache + ".tmp", "w", encoding="utf-8") as f:
        f.writelines("%s\t%d\n" % x for x in have.items())
    os.replace(cache + ".tmp", cache)
    if bad:
        raise S3Err(bad[0].st, bad[0].code, "без защиты осталось файлов: %d (%s)" % (len(bad), bad[0]))
    print(len(have), min(have.values(), default=until))


def recover(ts):
    """Вернуть папку к виду на момент ts: нужная версия копируется поверх, ничего не удаляется"""
    best, top = {}, {}
    for k, v, t, last, mark in versions():
        if k.startswith(PREFIX + "locks/"):
            continue
        if last:
            top[k] = (v, mark)
        if t <= ts and (k not in best or t > best[k][1]):
            best[k] = (v, t, mark)
    todo = [(k, b[0]) for k, b in best.items() if not b[2] and top.get(k, ("", True))[0] != b[0]]
    bad = []

    def one(x):
        try:
            d = req("PUT", key=x[0], hdr={"x-amz-copy-source": up.quote("/" + BUCKET + "/" + x[0], safe="/-_.~") + "?versionId=" + up.quote(x[1], safe="")})
            if b"<Error>" in d:
                raise S3Err(0, "", "копирование прервалось")
        except S3Err as z:
            bad.append(z)

    with ThreadPoolExecutor(8) as ex:
        list(ex.map(one, todo))
    if bad:
        raise S3Err(bad[0].st, bad[0].code, "не вернулось файлов: %d (%s)" % (len(bad), bad[0]))
    print(len(todo), sum(1 for b in best.values() if not b[2]))


try:
    a = sys.argv[1:]
    if a[0] == "status":
        print(status())
    elif a[0] == "enable":
        enable(int(a[1]))
    elif a[0] == "lifecycle":
        lifecycle(int(a[1]))
    elif a[0] == "protect":
        protect(int(a[1]), a[2])
    elif a[0] == "recover":
        recover(float(a[1]))
except S3Err as x:
    if x.code in ("SignatureDoesNotMatch", "InvalidAccessKeyId"):
        print("ключ хранилища не подошёл — проверьте js-mail backup-setup", file=sys.stderr)
    elif x.st == 403:
        print("у ключа хранилища нет прав (%s). Нужны права на настройки бакета и блокировку файлов — в Yandex Cloud это роль storage.admin" % (x.code or "403"), file=sys.stderr)
    elif x.st == 501 or x.code == "NotImplemented":
        print("хранилище не умеет запрещать удаление (Object Lock)", file=sys.stderr)
    else:
        print(x, file=sys.stderr)
    sys.exit(1)
PY

block_state() { # СТАТУС СООБЩЕНИЕ ЧИСЛО_ФАЙЛОВ ДО_КАКОГО
  jq -cn --arg s "$1" --arg m "$2" --arg n "${3:-0}" --arg u "${4:-0}" --arg d "$(block_days)" --arg t "$(date +%s)" \
    '{ts: ($t | tonumber), st: $s, msg: $m, n: ($n | tonumber? // 0), until: ($u | tonumber? // 0), days: ($d | tonumber)}' >"$BLOCK_STATE.tmp" \
    && chmod 600 "$BLOCK_STATE.tmp" && mv -f "$BLOCK_STATE.tmp" "$BLOCK_STATE"
}
# Продлить защиту — после каждого бэкапа. Выключена — ничего не делает
block_protect() {
  local d out
  d=$(block_days); (( d > 0 )) || return 0
  if out=$(s3x protect "$d" "$BASE_DIR/backup-lock.cache" 2>&1); then
    block_state ok "" "${out%% *}" "${out##* }"
    ok "🔒 Защищено от удаления файлов: ${out%% *}, не меньше чем на $d $(plural "$d" день дня дней)."
  else
    out=$(tail -n 1 <<<"$out"); block_state fail "$out"
    warn "Защита копий от удаления не продлена: $out"
    notify "$(mx_msg "⚠️" "Бэкап сделан, но от удаления не защищён" "$(h "$out")" "" "🔁 Повторить: <code>js-mail backup-lock</code>")"
    return 1
  fi
}
block_on() { # ДНЕЙ — 0 получилось; причина отказа в stdout
  local out st
  st=$(s3x status 2>&1) || { tail -n 1 <<<"$st"; return 1; }
  [[ "$st" != no ]] || { echo "Хранилище не умеет запрещать удаление (Object Lock)"; return 1; }
  out=$(s3x enable "$1" 2>&1) || { tail -n 1 <<<"$out"; return 1; }
  ( umask 077; printf 'LOCK_DAYS=%s\n' "$1" >"$BLOCK_ENV" )
}
do_backup_lock() (
  require_root
  s3_configured || die "Сначала настройте S3: js-mail backup-setup"
  local d cur out ts
  cur=$(block_days)
  case "${1:-status}" in
    status)
      out=$(s3x status 2>&1) || die "Хранилище: $(tail -n 1 <<<"$out")"
      if [[ "$out" == no ]]; then warn "Хранилище не умеет запрещать удаление (Object Lock)."; return 0; fi
      if (( cur == 0 )); then
        kv "🔓" "Защита копий" "выключена"
        note "Включить: js-mail backup-lock on 30 — взломанный сервер не сможет стереть копии за последние 30 дней."
        return 0
      fi
      kv "🔒" "Защита копий" "$cur $(plural "$cur" день дня дней)"
      block_protect ;;
    on)
      d="${2:-30}"
      [[ "$d" =~ ^[0-9]{1,3}$ ]] && (( 10#$d >= 7 && 10#$d <= 180 )) || die "Срок — от 7 до 180 дней."
      d=$((10#$d))
      if has_tty && [[ "${ASSUME_YES:-0}" != 1 ]]; then
        warn "До конца срока файлы бэкапа не удалит никто: ни вы, ни поддержка хранилища. Места уйдёт больше: удалённое хранится ещё $((d + 7)) дней."
        confirm "Запретить удаление на $d дней?" || { log "Отменено."; return 0; }
      fi
      out=$(block_on "$d") || die "Не включилось: $out"
      ok "Защита копий включена: $d $(plural "$d" день дня дней)."
      block_protect ;;
    off)
      rm -f "$BLOCK_ENV" "$BLOCK_STATE"
      ok "Продлевать защиту больше не будем. Уже поставленные запреты закончатся сами — раньше срока их не снять." ;;
    recover)
      [[ -n "${2:-}" ]] && ts=$(date -d "$2" +%s 2>/dev/null) || die "Укажите дату до взлома: js-mail backup-lock recover \"2026-12-20 03:00\""
      (( ts < $(date +%s) )) || die "Дата в будущем."
      if has_tty && [[ "${ASSUME_YES:-0}" != 1 ]]; then
        confirm "Вернуть бэкапы к виду на $(date -d "@$ts" '+%d.%m.%Y %H:%M')? Ничего не удаляется" || { log "Отменено."; return 0; }
      fi
      out=$(s3x recover "$ts" 2>&1) || die "Не получилось: $(tail -n 1 <<<"$out")"
      rm -rf "${RESTIC_CACHE:?}" 2>/dev/null || true
      ok "Возвращено файлов: ${out%% *} из ${out##* }. Дальше: js-mail backup-check, затем js-mail restore." ;;
    *) die "Использование: js-mail backup-lock [status | on ДНЕЙ | off | recover ДАТА]" ;;
  esac
)
