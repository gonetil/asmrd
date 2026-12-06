# mailgw

Gateway de correo **saliente** para aplicaciones (Nextcloud, Moodle, WordPress, CiviCRM, PeerTube, Zabbix…), basado en Postfix, con un asistente de administración pensado para personas sin experiencia en correo.

> Estructura inicial. El contenido se agrega en los próximos commits.

## Estructura

| Directorio | Contenido |
|---|---|
| `src/` | Programas: `mailgw-ctl` (backend), `mailgw` (menú), `mailgw-zabbix` (métricas) |
| `config/` | Plantillas de la configuración fija (Postfix, Dovecot, OpenDKIM, postfwd, SSH, sudo, fail2ban, cron…) |
| `zabbix/` | Generador de la plantilla de Zabbix y plantilla generada |
| `docs/` | Arquitectura, instalación, administración, problemas frecuentes, monitoreo, desarrollo |
