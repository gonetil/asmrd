# SPDX-License-Identifier: GPL-3.0-or-later
# Image of asmrd (ASMR - Application Simple Mail Relay), the outgoing mail gateway: Postfix + Dovecot (SASL only) + OpenDKIM + postfwd + asmrd-ctl,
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
      pflogsumm swaks rspamd unbound unbound-anchor \
 && rm -rf /var/lib/apt/lists/*

COPY --from=i18n /out/locale /usr/local/share/locale
COPY src/asmrd-ctl /usr/local/sbin/asmrd-ctl
COPY src/asmrd /usr/local/bin/
COPY config /opt/asmrd/config
COPY tools /opt/asmrd/tools
COPY docker/supervisord.conf /etc/supervisor/supervisord.conf
COPY docker/rsyslog.conf /etc/rsyslog.conf
COPY docker/logrotate-mail /etc/logrotate.d/mail
COPY docker/postfwd-run docker/entrypoint.sh /opt/asmrd/docker/
# Same cron files as a server install, plus a daily Postfix reload to pick up renewed certificates
COPY config/cron/asmrd-report config/cron/asmrd-watchdog docker/cron-docker /opt/asmrd/cron/
RUN chmod 750 /usr/local/sbin/asmrd-ctl && chmod 755 /usr/local/bin/asmrd \
      /opt/asmrd/docker/postfwd-run /opt/asmrd/docker/entrypoint.sh \
 && rm -f /etc/logrotate.d/rsyslog

EXPOSE 587
VOLUME ["/etc/asmrd", "/etc/opendkim/asmrd", "/var/spool/postfix", "/var/backups/asmrd", "/var/log"]
ENTRYPOINT ["/opt/asmrd/docker/entrypoint.sh"]
