#!/bin/bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

log() { printf '\n==> %s\n' "$*"; }

SECRET_DIR=/var/lib/zabbix-install
SERVER_NAME="Pavel Podzimek · Debian 13 · Zabbix 8"

log "Repozitar Zabbix 8.0 LTS pro Debian 13"
apt-get update
apt-get install -y wget ca-certificates openssl curl jq
if ! dpkg-query -W -f='${Version}' zabbix-release 2>/dev/null | grep -q '8\.0'; then
  cd /tmp
  for u in \
    https://repo.zabbix.com/zabbix/8.0/release/debian/pool/main/z/zabbix-release/zabbix-release_latest_8.0+debian13_all.deb \
    https://repo.zabbix.com/zabbix/8.0/debian/pool/main/z/zabbix-release/zabbix-release_latest_8.0+debian13_all.deb ; do
    wget -qO zabbix-release.deb "$u" && break
  done
  dpkg -i zabbix-release.deb
  rm -f zabbix-release.deb
fi
apt-get update

log "Balicky: MariaDB, Zabbix server, web, agent 2"
apt-get install -y mariadb-server zabbix-server-mysql zabbix-frontend-php zabbix-apache-conf zabbix-sql-scripts zabbix-agent2

ver=$(dpkg-query -W -f='${Version}' zabbix-server-mysql)
case "$ver" in
  *:8.0*|8.0*) echo "zabbix-server-mysql $ver" ;;
  *) echo "Neocekavana verze Zabbix serveru: $ver" >&2; exit 1 ;;
esac

log "Hesla"
install -d -m 700 "$SECRET_DIR"
if [ ! -s "$SECRET_DIR/db-password" ]; then
  (umask 077; openssl rand -hex 24 > "$SECRET_DIR/db-password")
fi
DB_PASSWORD=$(cat "$SECRET_DIR/db-password")

log "MariaDB"
systemctl enable --now mariadb
mysql <<SQL
CREATE DATABASE IF NOT EXISTS zabbix CHARACTER SET utf8mb4 COLLATE utf8mb4_bin;
CREATE USER IF NOT EXISTS 'zabbix'@'localhost' IDENTIFIED BY '${DB_PASSWORD}';
ALTER USER 'zabbix'@'localhost' IDENTIFIED BY '${DB_PASSWORD}';
GRANT ALL PRIVILEGES ON zabbix.* TO 'zabbix'@'localhost';
FLUSH PRIVILEGES;
SQL

if ! mysql -N -e "SELECT 1 FROM information_schema.tables WHERE table_schema='zabbix' AND table_name='dbversion'" | grep -q 1; then
  log "Prvni import schematu"
  mysql -e "SET GLOBAL log_bin_trust_function_creators = 1;"
  zcat /usr/share/zabbix/sql-scripts/mysql/server.sql.gz | mysql --default-character-set=utf8mb4 zabbix
  mysql -e "SET GLOBAL log_bin_trust_function_creators = 0;"
else
  echo "Databaze uz existuje, import preskakuji."
fi

log "Zabbix server"
SERVER_CONF=/etc/zabbix/zabbix_server.conf
[ -f "$SERVER_CONF.orig" ] || cp -p "$SERVER_CONF" "$SERVER_CONF.orig"
sed -i -E '/^[[:space:]#]*(DBHost|DBName|DBUser|DBPassword)=/d' "$SERVER_CONF"
cat >> "$SERVER_CONF" <<CONF

DBHost=localhost
DBName=zabbix
DBUser=zabbix
DBPassword=${DB_PASSWORD}
CONF
chown root:zabbix "$SERVER_CONF"
chmod 640 "$SERVER_CONF"

log "Zabbix agent 2"
AGENT_CONF=/etc/zabbix/zabbix_agent2.conf
[ -f "$AGENT_CONF.orig" ] || cp -p "$AGENT_CONF" "$AGENT_CONF.orig"
sed -i -E '/^[[:space:]#]*(Server|ServerActive|Hostname)=/d' "$AGENT_CONF"
cat >> "$AGENT_CONF" <<CONF

Server=127.0.0.1
ServerActive=127.0.0.1
Hostname=debian13-podzimek
CONF

log "Webove rozhrani"
cat > /etc/php/8.4/apache2/conf.d/99-zabbix.ini <<INI
date.timezone = Europe/Prague
INI
cat > /etc/zabbix/web/zabbix.conf.php <<PHP
<?php
\$DB['TYPE']       = 'MYSQL';
\$DB['SERVER']     = 'localhost';
\$DB['PORT']       = '0';
\$DB['DATABASE']   = 'zabbix';
\$DB['USER']       = 'zabbix';
\$DB['PASSWORD']   = '${DB_PASSWORD}';
\$DB['SCHEMA']     = '';
\$DB['ENCRYPTION'] = false;
\$DB['KEY_FILE']   = '';
\$DB['CERT_FILE']  = '';
\$DB['CA_FILE']    = '';
\$DB['VERIFY_HOST'] = false;
\$DB['CIPHER_LIST'] = '';
\$DB['VAULT']      = '';
\$DB['VAULT_URL']  = '';
\$DB['VAULT_PREFIX'] = '';
\$DB['VAULT_DB_PATH'] = '';
\$DB['VAULT_TOKEN'] = '';
\$DB['VAULT_CERT_FILE'] = '';
\$DB['VAULT_KEY_FILE'] = '';
\$ZBX_SERVER      = 'localhost';
\$ZBX_SERVER_PORT = '10051';
\$ZBX_SERVER_NAME = '${SERVER_NAME}';
\$IMAGE_FORMAT_DEFAULT = IMAGE_FORMAT_PNG;
PHP
chown root:www-data /etc/zabbix/web/zabbix.conf.php
chmod 640 /etc/zabbix/web/zabbix.conf.php

cat > /var/www/html/index.html <<'HTML'
<!DOCTYPE html><meta http-equiv="refresh" content="0; url=/zabbix/">
HTML

log "Sluzby"
systemctl enable mariadb zabbix-server zabbix-agent2 apache2
systemctl restart zabbix-server zabbix-agent2 apache2
systemctl is-active mariadb zabbix-server zabbix-agent2 apache2

zabbix_server -V | sed -n 1p
zabbix_agent2 -V | sed -n 1p