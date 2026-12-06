#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Container start: applies config/ with the values of mailgw.conf, generates the state files and starts supervisord.
set -euo pipefail
CONF=/etc/mailgw/mailgw.conf
val() { sed -n "s/^$1=[\"']\{0,1\}\([^\"']*\)[\"']\{0,1\}[[:space:]]*\$/\1/p" "$CONF" | tail -1; }
[ -r "$CONF" ] || { echo "mailgw: missing $CONF. Copy config/mailgw.conf.example to data/etc-mailgw/mailgw.conf and edit it." >&2; exit 1; }

/opt/mailgw/tools/apply-config.sh

# TLS: until the real certificate exists (certbot), use a temporary self-signed one so Postfix can start
cert=$(postconf -h smtpd_tls_cert_file); key=$(postconf -h smtpd_tls_key_file)
if [ ! -s "$cert" ] || [ ! -s "$key" ]; then
  echo "mailgw: WARNING: no certificate at $cert; using a temporary self-signed one (applications will reject it)." >&2
  install -d -m 700 /etc/mailgw/tls-temporal
  [ -s /etc/mailgw/tls-temporal/cert.pem ] || openssl req -x509 -newkey rsa:2048 -nodes -days 30 \
      -subj "/CN=$(val GW_HOST)" -keyout /etc/mailgw/tls-temporal/key.pem -out /etc/mailgw/tls-temporal/cert.pem 2>/dev/null
  postconf -e "smtpd_tls_cert_file = /etc/mailgw/tls-temporal/cert.pem" "smtpd_tls_key_file = /etc/mailgw/tls-temporal/key.pem"
fi

# Generate Dovecot, Postfix, postfwd and OpenDKIM files from the state (services are not running yet)
/usr/local/sbin/mailgw-ctl regen --no-reload

# Runtime directories, aliases and logs
install -d -o opendkim -g opendkim -m 750 /run/opendkim
install -d -m 755 /run/dovecot
newaliases
touch /var/log/mail.log && chown syslog:adm /var/log/mail.log 2>/dev/null || true; chmod 640 /var/log/mail.log

# cron: same files as a server install
install -m 644 /opt/mailgw/cron/* /etc/cron.d/

# Zabbix agent: only if ZABBIX_SERVER is set
ZBX=$(val ZABBIX_SERVER)
if [ -n "$ZBX" ]; then
  sed -i -E "s/^Server=.*/Server=$ZBX/; s/^ServerActive=.*/ServerActive=$ZBX/; s/^Hostname=.*/Hostname=$(val GW_HOST)/; s/^LogFile=.*/LogType=console/" /etc/zabbix/zabbix_agentd.conf
  grep -q '^Include=/etc/zabbix/zabbix_agentd.conf.d' /etc/zabbix/zabbix_agentd.conf || echo 'Include=/etc/zabbix/zabbix_agentd.conf.d/*.conf' >> /etc/zabbix/zabbix_agentd.conf
  install -d -o zabbix -g zabbix /run/zabbix
  export ZABBIX_AUTOSTART=true
else
  rm -f /etc/cron.d/mailgw-zabbix
  export ZABBIX_AUTOSTART=false
fi

exec /usr/bin/supervisord -n -c /etc/supervisor/supervisord.conf
