#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Container start: applies config/ with the values of asmrd.conf, generates the state files and starts supervisord.
set -euo pipefail
CONF=/etc/asmrd/asmrd.conf
val() { sed -n "s/^$1=[\"']\{0,1\}\([^\"']*\)[\"']\{0,1\}[[:space:]]*\$/\1/p" "$CONF" | tail -1; }
[ -r "$CONF" ] || { echo "asmrd: missing $CONF. Copy config/asmrd.conf.example to data/etc-asmrd/asmrd.conf and edit it." >&2; exit 1; }

/opt/asmrd/tools/apply-config.sh

# TLS: until the real certificate exists (certbot), use a temporary self-signed one so Postfix can start
cert=$(postconf -h smtpd_tls_cert_file); key=$(postconf -h smtpd_tls_key_file)
if [ ! -s "$cert" ] || [ ! -s "$key" ]; then
  echo "asmrd: WARNING: no certificate at $cert; using a temporary self-signed one (applications will reject it)." >&2
  install -d -m 700 /etc/asmrd/tls-temporal
  [ -s /etc/asmrd/tls-temporal/cert.pem ] || openssl req -x509 -newkey rsa:2048 -nodes -days 30 \
      -subj "/CN=$(val GW_HOST)" -keyout /etc/asmrd/tls-temporal/key.pem -out /etc/asmrd/tls-temporal/cert.pem 2>/dev/null
  postconf -e "smtpd_tls_cert_file = /etc/asmrd/tls-temporal/cert.pem" "smtpd_tls_key_file = /etc/asmrd/tls-temporal/key.pem"
fi

# Generate Dovecot, Postfix, postfwd and OpenDKIM files from the state (services are not running yet)
/usr/local/sbin/asmrd-ctl regen --no-reload

# Runtime directories, aliases and logs
install -d -o opendkim -g opendkim -m 750 /run/opendkim
install -d -m 755 /run/dovecot
newaliases
touch /var/log/mail.log && chown syslog:adm /var/log/mail.log 2>/dev/null || true; chmod 640 /var/log/mail.log

# cron: same files as a server install
install -m 644 /opt/asmrd/cron/* /etc/cron.d/
# daily summary only if REPORT_TO is set (comma-separated recipients)
RT=$(val REPORT_TO)
if [ -n "$RT" ]; then sed -i "s/--send [^ ]*/--send $RT/" /etc/cron.d/asmrd-report; else rm -f /etc/cron.d/asmrd-report; fi

# Local resolver (unbound): only started if LOCAL_RESOLVER=yes
if [ "$(val LOCAL_RESOLVER)" = yes ]; then
  install -d -o unbound -g unbound /run/unbound
  export UNBOUND_AUTOSTART=true
else
  export UNBOUND_AUTOSTART=false
fi

# Spam filter (Rspamd): only started if SPAM_FILTER is monitor or enforce
case "$(val SPAM_FILTER)" in
  monitor|enforce) install -d -o _rspamd -g _rspamd /run/rspamd /var/log/rspamd /var/lib/rspamd; export RSPAMD_AUTOSTART=true ;;
  *) export RSPAMD_AUTOSTART=false ;;
esac

exec /usr/bin/supervisord -n -c /etc/supervisor/supervisord.conf
