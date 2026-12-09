#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Migrates an installation of the previous version (named "mailgw": /etc/mailgw, mailgw-ctl...) to asmrd.
# Run as root from the new version of the repository (e.g. /opt/asmrd): tools/migrate-from-mailgw.sh
#
# - Makes a backup of everything it touches (/root/asmrd-migration-backup-*.tgz).
# - Moves the state to /etc/asmrd converting the JSON files to the new (English) schema.
# - Keeps the same DKIM keys (no DNS change), passwords and accounts.
# - Moves cron, sudoers, SSH ForceCommand, logrotate, fail2ban and the optional Zabbix add-on (keeping the
#   old mailgw.* agent keys too, so an existing Zabbix template keeps working).
# - Leaves compatibility links: mailgw -> asmrd, mailgw-ctl -> asmrd-ctl, mailgw-zabbix -> asmrd-zabbix.
# - Deletes nothing: old directories are renamed *.migrated-DATE. Remove them once everything works.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
TS=$(date +%Y%m%d-%H%M)
say() { echo "== $*"; }
die() { echo "migrate: $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "must run as root"
[ -d /etc/mailgw/apps ] || die "no previous installation found (/etc/mailgw/apps)"
[ -e /etc/asmrd/asmrd.conf ] && die "/etc/asmrd/asmrd.conf already exists: already migrated?"
[ -r /etc/mailgw/mailgw.conf ] || die "missing /etc/mailgw/mailgw.conf: create it first (see config/asmrd.conf.example)"

# --- 0. Backup
BK=/root/asmrd-migration-backup-$TS.tgz
BKFILES=""
for p in /etc/mailgw /etc/postfix /etc/dovecot /etc/opendkim.conf /etc/opendkim/mailgw /etc/default/postfwd /etc/nftables.conf \
         /etc/mailname /var/log/mailgw /var/lib/mailgw /var/lib/mailgw-zabbix /etc/sudoers.d/mailgw /etc/ssh/sshd_config.d/50-mailgw.conf \
         /etc/logrotate.d/mailgw /etc/fail2ban/jail.d/mailgw.local /etc/zabbix/zabbix_agentd.conf.d/mailgw.conf \
         /usr/local/sbin/mailgw-ctl /usr/local/bin/mailgw /usr/local/bin/mailgw-zabbix /etc/cron.d/mailgw-resumen \
         /etc/cron.d/mailgw-watchdog /etc/cron.d/mailgw-zabbix; do
  [ -e "$p" ] && BKFILES="$BKFILES $p"
done
tar -czpf "$BK" $BKFILES 2>/dev/null; chmod 600 "$BK"
say "backup: $BK"

# --- 1. State and configuration (JSON converted to the English schema)
install -d -m 700 /etc/asmrd /etc/asmrd/apps /etc/asmrd/domains
python3 - <<'PY'
import json, os
APP = {"nombre": "name", "tipo": "type", "ips": "ips", "remitentes": "senders", "limite": "limit", "estado": "state",
       "descripcion": "description", "hash": "hash", "creado": "created", "creado_por": "created_by",
       "modificado": "modified", "modificado_por": "modified_by"}
DOM = {"dominio": "domain", "selector": "selector", "creado": "created", "creado_por": "created_by"}
STATE = {"activa": "active", "suspendida": "suspended"}
TYPE = {"otra": "other"}
for src, dst, keys in (("/etc/mailgw/apps", "/etc/asmrd/apps", APP), ("/etc/mailgw/dominios", "/etc/asmrd/domains", DOM)):
    if not os.path.isdir(src):
        continue
    for fn in sorted(os.listdir(src)):
        if not fn.endswith(".json"):
            continue
        with open(os.path.join(src, fn)) as f:
            o = json.load(f)
        n = {keys.get(k, k): v for k, v in o.items()}
        if "state" in n: n["state"] = STATE.get(n["state"], n["state"])
        if "type" in n: n["type"] = TYPE.get(n["type"], n["type"])
        p = os.path.join(dst, fn)
        with open(p + ".tmp", "w") as f:
            f.write(json.dumps(n, indent=2, ensure_ascii=False) + "\n")
        os.chmod(p + ".tmp", 0o600)
        os.replace(p + ".tmp", p)
        print("   converted", p)
PY
install -m 644 /etc/mailgw/mailgw.conf /etc/asmrd/asmrd.conf
say "state: /etc/asmrd"

# --- 2. DKIM keys (same keys: no DNS change), logs, backups, caches
if [ -d /etc/opendkim/mailgw ]; then
  install -d -m 750 -o root -g opendkim /etc/opendkim/asmrd
  cp -a /etc/opendkim/mailgw/. /etc/opendkim/asmrd/
  sed -i 's|/etc/opendkim/mailgw/|/etc/opendkim/asmrd/|g' /etc/opendkim.conf
fi
install -d -m 750 /var/log/asmrd
[ -f /var/log/mailgw/audit.log ] && cat /var/log/mailgw/audit.log >> /var/log/asmrd/audit.log
install -d -m 700 /var/backups/asmrd
[ -d /var/backups/mailgw ] && { install -d -m 700 /var/backups/asmrd/legacy-mailgw; cp -a /var/backups/mailgw/. /var/backups/asmrd/legacy-mailgw/; }
install -d -m 755 /var/lib/asmrd
[ -f /var/lib/mailgw/watchdog.json ] && cp -a /var/lib/mailgw/watchdog.json /var/lib/asmrd/
[ -f /var/lib/mailgw-zabbix/rbl.json ] && cp -a /var/lib/mailgw-zabbix/rbl.json /var/lib/asmrd/
say "DKIM keys, audit log, backups and caches moved"

# --- 3. Programs, translations and compatibility links
install -m 750 -o root -g root "$ROOT/src/asmrd-ctl" /usr/local/sbin/asmrd-ctl
install -m 755 -o root -g root "$ROOT/src/asmrd" /usr/local/bin/asmrd
if [ -d "$ROOT/build/locale" ]; then
  for l in "$ROOT"/build/locale/*; do install -D -m 644 "$l/LC_MESSAGES/asmrd.mo" "/usr/local/share/locale/$(basename "$l")/LC_MESSAGES/asmrd.mo"; done
else
  "$ROOT/tools/i18n.sh" install
fi
rm -f /usr/local/share/locale/*/LC_MESSAGES/mailgw.mo
ln -sfn /usr/local/sbin/asmrd-ctl /usr/local/sbin/mailgw-ctl
ln -sfn /usr/local/bin/asmrd /usr/local/bin/mailgw
ZBX=no
if [ -e /usr/local/bin/mailgw-zabbix ] || [ -e /etc/zabbix/zabbix_agentd.conf.d/mailgw.conf ]; then
  ZBX=yes
  install -m 755 -o root -g root "$ROOT/contrib/zabbix/asmrd-zabbix" /usr/local/bin/asmrd-zabbix
  ln -sfn /usr/local/bin/asmrd-zabbix /usr/local/bin/mailgw-zabbix
fi
say "programs installed (compatibility links: mailgw, mailgw-ctl$( [ $ZBX = yes ] && echo ', mailgw-zabbix'))"

# --- 4. Fixed configuration (Postfix, Dovecot, OpenDKIM, postfwd) with the new names
for p in mailgw_client_restrictions mailgw_sender_restrictions mailgw_relay_restrictions mailgw_recipient_restrictions mailgw_recipient_limit; do
  postconf -n "$p" 2>/dev/null | grep -q . && postconf -X "$p"
done
"$ROOT/tools/apply-config.sh"

# --- 5. Administration access, cron, logrotate, fail2ban
if [ -d /etc/sudoers.d ] && command -v visudo >/dev/null; then
  install -m 440 "$ROOT/config/sudoers/asmrd" /etc/sudoers.d/asmrd.new
  visudo -cf /etc/sudoers.d/asmrd.new >/dev/null && mv /etc/sudoers.d/asmrd.new /etc/sudoers.d/asmrd
  rm -f /etc/sudoers.d/mailgw
fi
if [ -e /etc/ssh/sshd_config.d/50-mailgw.conf ]; then
  install -m 644 "$ROOT/config/ssh/50-asmrd.conf" /etc/ssh/sshd_config.d/50-asmrd.conf
  rm -f /etc/ssh/sshd_config.d/50-mailgw.conf
  sshd -t
  systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true
fi
[ -e /etc/logrotate.d/mailgw ] && { install -m 644 "$ROOT/config/logrotate/asmrd" /etc/logrotate.d/asmrd; rm -f /etc/logrotate.d/mailgw; }
[ -e /etc/fail2ban/jail.d/mailgw.local ] && mv /etc/fail2ban/jail.d/mailgw.local /etc/fail2ban/jail.d/asmrd.local
if [ -e /etc/cron.d/mailgw-resumen ]; then
  sed -e 's|/usr/local/sbin/mailgw-ctl|/usr/local/sbin/asmrd-ctl|g' -e 's|--enviar|--send|g' -e 's|mailgw-resumen|asmrd-report|g' \
      /etc/cron.d/mailgw-resumen > /etc/cron.d/asmrd-report
  chmod 644 /etc/cron.d/asmrd-report; rm -f /etc/cron.d/mailgw-resumen
fi
[ -e /etc/cron.d/mailgw-watchdog ] && { install -m 644 "$ROOT/config/cron/asmrd-watchdog" /etc/cron.d/asmrd-watchdog; rm -f /etc/cron.d/mailgw-watchdog; }
[ -e /etc/cron.d/mailgw-zabbix ] && { install -m 644 "$ROOT/contrib/zabbix/cron-asmrd-zabbix" /etc/cron.d/asmrd-zabbix; rm -f /etc/cron.d/mailgw-zabbix; }
say "sudoers, SSH, cron, logrotate and fail2ban updated"

# --- 6. Optional Zabbix add-on: new asmrd.* keys plus the old mailgw.* keys (existing template and history)
if [ -e /etc/zabbix/zabbix_agentd.conf.d/mailgw.conf ]; then
  { cat "$ROOT/contrib/zabbix/userparameters-asmrd.conf"
    echo "# Old keys of the previous version (mailgw.*), kept for an already imported template"
    echo "UserParameter=mailgw.queue,/usr/sbin/postqueue -j 2>/dev/null | wc -l"
    echo "UserParameter=mailgw.stats,/usr/local/bin/asmrd-zabbix stats"
    echo "UserParameter=mailgw.cert.days,/usr/local/bin/asmrd-zabbix cert"
    echo "UserParameter=mailgw.rbl,/usr/local/bin/asmrd-zabbix rbl"
  } > /etc/zabbix/zabbix_agentd.conf.d/asmrd.conf
  rm -f /etc/zabbix/zabbix_agentd.conf.d/mailgw.conf
  systemctl is-active --quiet zabbix-agent 2>/dev/null && systemctl restart zabbix-agent
  say "Zabbix agent: asmrd.* and mailgw.* keys"
fi

# --- 7. Generate and apply everything from the migrated state
/usr/local/sbin/asmrd-ctl regen
# regen reloads postfwd, OpenDKIM and Postfix; Dovecot has a new passwd path in dovecot.conf
if [ -d /run/systemd/system ]; then systemctl reload dovecot; else supervisorctl signal HUP dovecot >/dev/null; fi
sleep 2

# --- 8. Old directories: renamed, not deleted
for d in /etc/mailgw /etc/postfix/mailgw /etc/dovecot/mailgw /etc/opendkim/mailgw /var/log/mailgw /var/lib/mailgw /var/lib/mailgw-zabbix /var/backups/mailgw; do
  [ -d "$d" ] || continue
  mv "$d" "$d.migrated-$TS" 2>/dev/null || echo "   could not rename $d (mount point?): leave it or delete it by hand"
done
say "old directories renamed to *.migrated-$TS (delete them once everything works)"
say "done. Backup: $BK"
