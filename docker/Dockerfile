# SPDX-License-Identifier: GPL-3.0-or-later
# Image of the mailgw outgoing mail gateway: Postfix + Dovecot (SASL only) + OpenDKIM + postfwd + mailgw-ctl,
# supervised by supervisord. Build from the repository root: docker compose build

# --- translations (.po -> .mo) ---
FROM ubuntu:26.04 AS i18n
RUN apt-get update && apt-get install -y --no-install-recommends gettext && rm -rf /var/lib/apt/lists/*
COPY po /src/po
COPY tools/i18n.sh /src/tools/i18n.sh
RUN cd /src && tools/i18n.sh install /out/locale

# --- gateway ---
FROM ubuntu:26.04
ARG DEBIAN_FRONTEND=noninteractive
RUN echo "postfix postfix/main_mailer_type select Internet Site" | debconf-set-selections \
 && echo "postfix postfix/mailname string localhost" | debconf-set-selections \
 && apt-get update && apt-get install -y --no-install-recommends \
      postfix dovecot-core opendkim opendkim-tools postfwd \
      python3 python3-spf python3-dnspython whiptail \
      rsyslog logrotate supervisor cron ca-certificates openssl \
      bind9-dnsutils pflogsumm swaks zabbix-agent \
 && rm -rf /var/lib/apt/lists/* \
 && usermod -aG adm zabbix

COPY --from=i18n /out/locale /usr/local/share/locale
COPY src/mailgw-ctl /usr/local/sbin/mailgw-ctl
COPY src/mailgw src/mailgw-zabbix /usr/local/bin/
COPY config /opt/mailgw/config
COPY tools /opt/mailgw/tools
COPY docker/supervisord.conf /etc/supervisor/supervisord.conf
COPY docker/rsyslog.conf /etc/rsyslog.conf
COPY docker/logrotate-mail /etc/logrotate.d/mail
COPY docker/postfwd-run docker/entrypoint.sh /opt/mailgw/docker/
# Same cron files as a server install, plus a daily Postfix reload to pick up renewed certificates
COPY config/cron/mailgw-resumen config/cron/mailgw-zabbix docker/cron-docker /opt/mailgw/cron/
COPY config/zabbix/mailgw.conf /etc/zabbix/zabbix_agentd.conf.d/mailgw.conf
RUN chmod 750 /usr/local/sbin/mailgw-ctl && chmod 755 /usr/local/bin/mailgw /usr/local/bin/mailgw-zabbix \
      /opt/mailgw/docker/postfwd-run /opt/mailgw/docker/entrypoint.sh \
 && rm -f /etc/logrotate.d/rsyslog

EXPOSE 587
VOLUME ["/etc/mailgw", "/etc/opendkim/mailgw", "/var/spool/postfix", "/var/backups/mailgw", "/var/log"]
ENTRYPOINT ["/opt/mailgw/docker/entrypoint.sh"]
