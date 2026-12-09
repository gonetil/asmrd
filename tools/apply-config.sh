#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Applies the fixed configuration in config/ to this system, with the values of /etc/asmrd/asmrd.conf.
# The same files are used by a server install and by the Docker image (which runs this at every start).
# Idempotent: it can be run again at any time. Does not touch accounts or domains (that is asmrd-ctl).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
CFG=$ROOT/config
CONF=${ASMRD_CONF:-/etc/asmrd/asmrd.conf}
die() { echo "apply-config: $*" >&2; exit 1; }
[ -r "$CONF" ] || die "missing $CONF (see config/asmrd.conf.example)"
val() { sed -n "s/^$1=[\"']\{0,1\}\([^\"']*\)[\"']\{0,1\}[[:space:]]*\$/\1/p" "$CONF" | tail -1; }

GW_HOST=$(val GW_HOST); [ -n "$GW_HOST" ] || die "GW_HOST is not set in $CONF"
MYDOMAIN=$(val MYDOMAIN); MYDOMAIN=${MYDOMAIN:-${GW_HOST#*.}}
TLS_CERT=$(val TLS_CERT); TLS_CERT=${TLS_CERT:-/etc/letsencrypt/live/$GW_HOST/fullchain.pem}
TLS_KEY=$(val TLS_KEY); TLS_KEY=${TLS_KEY:-/etc/letsencrypt/live/$GW_HOST/privkey.pem}
RCPT_PER_MESSAGE=$(val RCPT_PER_MESSAGE); RCPT_PER_MESSAGE=${RCPT_PER_MESSAGE:-50}
case "$RCPT_PER_MESSAGE" in ''|*[!0-9]*) die "RCPT_PER_MESSAGE must be a number";; esac
subst() { sed -e "s|@GW_HOST@|$GW_HOST|g" -e "s|@MYDOMAIN@|$MYDOMAIN|g" -e "s|@TLS_CERT@|$TLS_CERT|g" -e "s|@TLS_KEY@|$TLS_KEY|g" -e "s|@RCPT_PER_MESSAGE@|$RCPT_PER_MESSAGE|g" "$1"; }
keep_orig() { [ -e "$1" ] && [ ! -e "$1.asmrd-orig" ] && cp -a "$1" "$1.asmrd-orig" || true; }

# 1. Directories and empty tables (asmrd-ctl fills them)
install -d -m 755 /etc/postfix/asmrd
install -d -m 750 -o root -g dovecot /etc/dovecot/asmrd
install -d -m 750 -o root -g opendkim /etc/opendkim/asmrd /etc/opendkim/asmrd/keys
install -d -m 700 /etc/asmrd/apps /etc/asmrd/domains /var/backups/asmrd
install -d -m 750 /var/log/asmrd
for f in sender_login sasl_access; do [ -e /etc/postfix/asmrd/$f ] || : > /etc/postfix/asmrd/$f; done
[ -e /etc/postfix/asmrd/clients.cidr ] || echo "127.0.0.1 OK" > /etc/postfix/asmrd/clients.cidr
[ -e /etc/postfix/asmrd/mime_header_checks ] || : > /etc/postfix/asmrd/mime_header_checks
[ -e /etc/dovecot/asmrd/passwd ] || install -m 640 -o root -g dovecot /dev/null /etc/dovecot/asmrd/passwd
for f in KeyTable SigningTable; do [ -e /etc/opendkim/asmrd/$f ] || install -m 640 -o root -g opendkim /dev/null /etc/opendkim/asmrd/$f; done
[ -e /etc/postfix/postfwd.cf ] || echo 'id=SINREGLAS ; sasl_username=^.+$ ; action=REJECT Account without configuration in the gateway' > /etc/postfix/postfwd.cf

# 2. Postfix: main.cf (one "key = value" per line) and master.cf (services and their -o options)
keep_orig /etc/postfix/main.cf; keep_orig /etc/postfix/master.cf
echo "$GW_HOST" > /etc/mailname
subst "$CFG/postfix/main.cf.fragment" | grep -vE '^[[:space:]]*(#|$)' | while IFS= read -r line; do postconf -e "$line"; done
postconf -M smtp/inet >/dev/null 2>&1 && postconf -M# smtp/inet     # port 25 is NOT published on the public IP
svc=""
while IFS= read -r line; do
  case "$line" in
    ''|'#'*) ;;
    [[:space:]]*-o*) opt=$(echo "$line" | sed -E 's/^[[:space:]]*-o[[:space:]]+//'); postconf -P "$svc/$opt" ;;
    *) set -- $line; svc="$1/$2"; postconf -M "$svc = $line" ;;
  esac
done < "$CFG/postfix/master.cf.fragment"
for map in sender_login sasl_access; do postmap /etc/postfix/asmrd/$map; done

# 3. Dovecot (SASL only), OpenDKIM, postfwd
keep_orig /etc/dovecot/dovecot.conf
install -m 644 "$CFG/dovecot/dovecot.conf" /etc/dovecot/dovecot.conf
grep -q 'refile:/etc/opendkim/asmrd/KeyTable' /etc/opendkim.conf || { keep_orig /etc/opendkim.conf; grep -vE '^#' "$CFG/opendkim/opendkim.conf.fragment" >> /etc/opendkim.conf; }
usermod -aG opendkim postfix
install -m 644 "$CFG/postfwd/postfwd.default" /etc/default/postfwd

# 4. Validate
postfix check
doveconf -n >/dev/null
opendkim -n
echo "apply-config: configuration applied for $GW_HOST"
