#!/bin/sh
# Системная часть на телефоне (от root): служба naomid, правило шины, яркость, кнопка питания.
# Зовётся tools/phone install; файлы лежат рядом, сборка — в ~/naomi/build.
set -eu
HERE=$(dirname "$0")
BUILD=${1:?каталог сборки}
[ -x "$BUILD/naomid/naomid" ] || { echo "нет $BUILD/naomid/naomid — сначала tools/phone build" >&2; exit 1; }
# Пользователь телефона (чья оболочка и сборка): в файлах ниже он записан как @NAOMI_USER@ и подставляется здесь.
OWNER=${NAOMI_USER:-${SUDO_USER:-$(stat -c %U "$BUILD")}}
[ -n "$OWNER" ] && [ "$OWNER" != root ] && id "$OWNER" >/dev/null 2>&1 || { echo "не понял, кто пользователь телефона: задайте NAOMI_USER=имя" >&2; exit 1; }
put() { # put права откуда куда — поставить файл, подставив имя пользователя
    sed "s/@NAOMI_USER@/$OWNER/g" "$2" > "$3.new" && chmod "$1" "$3.new" && chown root:root "$3.new" && mv "$3.new" "$3"
}
systemctl stop naomid.service 2>/dev/null || true
mkdir -p /usr/local/lib/naomi
install -D -m 755 "$BUILD/naomid/naomid" /usr/local/lib/naomi/naomid
put 755 "$HERE/naomi-update" /usr/local/lib/naomi/naomi-update
install -D -m 644 "$HERE/naomi-update-check.service" /etc/systemd/system/naomi-update-check.service
put 644 "$HERE/org.naomi.Phone.conf" /etc/dbus-1/system.d/org.naomi.Phone.conf
put 644 "$HERE/naomid.service" /etc/systemd/system/naomid.service
install -D -m 644 "$HERE/90-naomi-backlight.rules" /etc/udev/rules.d/90-naomi-backlight.rules
install -D -m 644 "$HERE/90-naomi-panel.conf" /etc/tmpfiles.d/90-naomi-panel.conf
systemd-tmpfiles --create /etc/tmpfiles.d/90-naomi-panel.conf 2>/dev/null || true
install -D -m 644 "$HERE/90-naomi-logind.conf" /etc/systemd/logind.conf.d/90-naomi.conf
udevadm control --reload
udevadm trigger --action=add --subsystem-match=backlight
systemctl daemon-reload
systemctl reload dbus 2>/dev/null || systemctl reload dbus-broker 2>/dev/null || true
systemctl kill -s HUP systemd-logind 2>/dev/null || true
systemctl enable naomid.service naomi-update-check.service >/dev/null 2>&1
systemctl restart naomid.service
echo "naomid: $(systemctl is-active naomid)"
