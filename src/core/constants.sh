# ============================================================================
# Константы
# ============================================================================
JS_VERSION="1.39.0"
# Открытые ключи подписи обновлений (Ed25519, DER в base64, через пробел — при смене ключа здесь на время два).
# Закрытый ключ есть только у автора и в репозиторий не попадает: взломанный GitHub не подсунет чужой код
SIGN_PUBS="MCowBQYDK2VwAyEAc+15d9lv9NrqP3P3Sv7DzZ0QRKK6cQZQOAksKk8SIf4="
# При форке замените RJ-Bond на свой ник GitHub. Можно переопределить переменной окружения
# или строкой GITHUB_REPO_URL=... в /opt/js-mail/cluster.env
DEFAULT_REPO_URL="https://raw.githubusercontent.com/RJ-Bond/js-mail/main/install.sh"

BASE_DIR="/opt/js-mail"
SELF_PATH="$BASE_DIR/install.sh"
LINK_PATH="/usr/local/bin/js-mail"
CLUSTER_ENV="$BASE_DIR/cluster.env"
NOTIFY_ENV="$BASE_DIR/notify.env"
BACKUP_ENV="$BASE_DIR/backup.env"
# SMTP-релей для исходящей почты и автообновление DNS в reg.ru
RELAY_ENV="$BASE_DIR/relay.env"
DDNS_ENV="$BASE_DIR/ddns.env"
# Последний IP, успешно записанный в DNS reg.ru
DDNS_STATE="$BASE_DIR/ddns-ip"
# Зоны DNS почтовых доменов из Stalwart (<домен>.zone) и файлы для импорта (import-<зона>.zone)
DNS_DIR="$BASE_DIR/dns"
# Файлы версий до 1.2 (удаляются при обновлении)
LEGACY_DNS_FILES=("$BASE_DIR/dns-zone.txt" "$BASE_DIR/dns-import.zone")
HEALTH_STATE="$BASE_DIR/health.state"
# Итог последней проверки для шапки меню: "время число_проблем очередь<TAB>первая проблема"
HEALTH_LAST="$BASE_DIR/health-last"
# Последняя версия js-mail на GitHub: "время_проверки версия"
LATEST_STATE="$BASE_DIR/latest-version"
BACKUP_CHECK_STATE="$BASE_DIR/last-backup-check"
INSTALL_LOG="/var/log/js-mail-install.log"
FW_SCRIPT="/usr/local/sbin/js-mail-docker-fw"
FW_UNIT="/etc/systemd/system/js-mail-docker-fw.service"
LOCK_FILE="/run/js-mail.lock"

NPM_DIR="/opt/npm"
STALWART_DIR="/opt/stalwart"
AIO_DIR="/opt/nextcloud-aio"
# Лёгкая веб-почта вместо Nextcloud (WEBMAIL=roundcube)
RC_DIR="/opt/roundcube"
RC_NAME="js-mail-roundcube"

# Тег "2" — последние версии ветки 2.x; защищает от несовместимого перехода на v3
NPM_IMAGE="jc21/nginx-proxy-manager:2"
STALWART_IMAGE="stalwartlabs/stalwart:v1"
STALWART_CLI_IMAGE="ghcr.io/stalwartlabs/cli:2"
AIO_IMAGE="ghcr.io/nextcloud-releases/all-in-one:latest"
RC_IMAGE="roundcube/roundcubemail:latest-apache"
IMAPSYNC_IMAGE="gilleslamiral/imapsync:latest"

# Локальные теги образов, к которым откатывается «js-mail rollback»
ROLLBACK_NPM="js-mail-rollback:npm"
ROLLBACK_STALWART="js-mail-rollback:stalwart"

# Порты, которые снаружи могут достучаться до контейнеров (остальное режет js-mail-docker-fw)
PUBLIC_CONTAINER_PORTS="80 443 25 465 587 2465 993 4190 8080 3478"
# Запасной порт отправки (ведёт на тот же 465, SSL/TLS): VPN и некоторые сети режут 25, 465 и 587
SMTP_ALT_PORT=2465
# UDP-порты контейнеров (3478 — звонки Nextcloud Talk)
PUBLIC_UDP_PORTS="3478"

NPM_API="http://127.0.0.1:81/api"
MAX_API="${JS_MAX_API:-https://platform-api2.max.ru}"

# SHA-256 отпечаток корневого сертификата Минцифры (Russian Trusted Root CA)
RU_ROOT_FP="D2:6D:2D:02:31:B7:C3:9F:92:CC:73:85:12:BA:54:10:35:19:E4:40:5D:68:B5:BD:70:3E:97:88:CA:8E:CF:31"
RU_ROOT_URL="https://gu-st.ru/content/lending/russian_trusted_root_ca_pem.crt"
RU_SUB_URL="https://gu-st.ru/content/lending/russian_trusted_sub_ca_pem.crt"

# Переменные, которые можно передать через окружение (приоритетнее файлов .env)
ENV_KEYS=(NC_DOMAIN WEBMAIL MAIL_DOMAIN MAIL_HOSTNAME NPM_DOMAIN ADMIN_EMAIL ADMIN_PASSWORD
  EXTRA_DOMAINS APACHE_IP_BINDING GITHUB_REPO_URL MAX_BOT_TOKEN MAX_CHAT_ID
  S3_ENDPOINT S3_REGION S3_BUCKET S3_PREFIX S3_ACCESS_KEY S3_SECRET_KEY
  BACKUP_KEY BACKUP_KEEP BACKUP_KEEP_WEEKLY BACKUP_KEEP_MONTHLY BACKUP_TIME
  RELAY_HOST RELAY_PORT RELAY_USER RELAY_PASS RELAY_SPF REGRU_USER REGRU_PASS MONITOR_URL)
declare -A ENV_OVERRIDE=()
for _k in "${ENV_KEYS[@]}"; do
  if [[ -n "${!_k:-}" ]]; then ENV_OVERRIDE[$_k]="${!_k}"; fi
done
unset _k

PUBLIC_IP_CACHE=""
# Почтовые домены, удалённые из Stalwart в этом запуске (их прокси-хосты убирает setup_npm)
REMOVED_DOMAINS=""

