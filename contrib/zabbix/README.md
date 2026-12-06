# Complemento opcional: monitoreo con Zabbix

**No es parte de mailgw.** Es un agregado para quienes ya usan Zabbix y quieren sumar el gateway como un host monitoreado. mailgw funciona igual sin esto.

Incluye:

| Archivo | Para qué |
|---|---|
| `template-mailgw-relay.yaml` / `template-mailgw-relay.es.yaml` | Plantilla para Zabbix 6.0 o posterior, en inglés y en castellano |
| `mailgw-zabbix` | Script que calcula las métricas que usa la plantilla |
| `userparameters-mailgw.conf` | Claves del agente que llaman al script |
| `cron-mailgw-zabbix` | Consulta de listas negras cada 30 minutos (con caché) |
| `build-template.py` | Generador de las plantillas |

El agente de Zabbix lo ponés vos. Está pensado para la instalación en servidor: en Docker habría que agregar el agente a la imagen, y eso no está incluido.

## Qué monitorea

- **Ítems:**
  - mensajes en cola;
  - enviados, demorados, rebotados, rechazados por el gateway y fallas de autenticación en la última hora;
  - días hasta el vencimiento del certificado;
  - listas negras donde figura la IP;
  - puertos 587, 25 local y 10040 (postfwd) escuchando;
  - procesos de OpenDKIM y Dovecot.
- **Alertas:**
  - cola alta;
  - muchos demorados, rebotes, rechazos o fallas de autenticación;
  - IP en lista negra;
  - certificado por vencer;
  - servicios caídos;
  - agente sin datos.

## Instalación (en el servidor del gateway)

1. Instalar el agente y configurar `Server`, `ServerActive` y `Hostname` en `/etc/zabbix/zabbix_agentd.conf`:
   ```
   apt-get -y install --no-install-recommends zabbix-agent bind9-dnsutils
   ```
2. Instalar el script, las claves y el cron:
   ```
   install -m 755 contrib/zabbix/mailgw-zabbix /usr/local/bin/
   install -d /etc/zabbix/zabbix_agentd.conf.d
   cp contrib/zabbix/userparameters-mailgw.conf /etc/zabbix/zabbix_agentd.conf.d/mailgw.conf
   cp contrib/zabbix/cron-mailgw-zabbix /etc/cron.d/mailgw-zabbix
   usermod -aG adm zabbix                       # para leer /var/log/mail.log
   /usr/local/bin/mailgw-zabbix rbl-update
   systemctl restart zabbix-agent
   ```
3. Abrir el puerto del agente solo para tu servidor Zabbix. En `/etc/mailgw/mailgw.conf`:
   ```
   FIREWALL_ALLOW=10050/IP_DEL_SERVIDOR_ZABBIX
   ```
   Después, correr `mailgw-ctl regen`.
4. En Zabbix:
   - importar la plantilla en *Configuración → Plantillas → Importar*;
   - crear el host con la interfaz de agente apuntando al gateway;
   - vincularle la plantilla «Template Mailgw Relay».

Para probar desde el servidor:
```
zabbix_agentd -t mailgw.stats
zabbix_agentd -t mailgw.cert.days
```

Con la caché de listas negras instalada, el resumen diario de `mailgw-ctl report` también muestra las listas negras.

## Regenerar las plantillas

Desde la raíz del repositorio:
```
tools/i18n.sh compile
python3 contrib/zabbix/build-template.py > contrib/zabbix/template-mailgw-relay.yaml
python3 contrib/zabbix/build-template.py --lang es > contrib/zabbix/template-mailgw-relay.es.yaml
```
Los UUID son deterministas y no dependen del idioma. Si se reimporta una plantilla, aunque sea en otro idioma, actualiza la existente en lugar de duplicarla.

**Spamhaus** no está entre las listas consultadas: no responde a las consultas que llegan desde resolvers públicos ni desde los de muchos proveedores de hosting. Si tu resolver lo permite, se puede agregar `zen.spamhaus.org` a `RBLS` en `mailgw-zabbix`.
