#!/usr/bin/env bash
# JS-MAIL-SCRIPT — маркер, по которому скрипт проверяет свои копии и обновления.
# Файл собирается из src/ командой ./build.sh — правьте исходники в src/, а не его.
#
# js-mail: Nginx Proxy Manager + Nextcloud AIO + Stalwart Mail Server + Fail2ban
#          + оповещения в MAX + зашифрованные бэкапы в S3 для Debian 13 (Trixie).
#
# Запуск:  sudo bash install.sh          (далее просто: sudo js-mail)
# Справка: sudo js-mail help

# Весь скрипт заключён в { }: bash прочитает его целиком до выполнения.
# Без этого при "curl ... | bash" дочерние команды могли бы "съесть" остаток скрипта.
{

set -Eeuo pipefail
umask 027

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin${PATH:+:$PATH}"
export LC_ALL=C.UTF-8 LANG=C.UTF-8

