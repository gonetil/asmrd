# Monitoreo

## Resumen diario

`mailgw-ctl report --send destino@example.org` manda un resumen del día anterior (UTC) con:
- el estado de los servicios, la cola, el certificado y las listas negras;
- los envíos por cuenta: enviados, demorados, rebotados, rechazados y fallas de contraseña;
- los motivos más frecuentes de los problemas;
- los cambios hechos en el gateway;
- el detalle de pflogsumm.

Si hay algo para revisar, el asunto termina en «⚠ N a revisar».

El cron está en `config/cron/mailgw-resumen`. El remitente se define en `REPORT_FROM` (`/etc/mailgw/mailgw.conf`) y tiene que ser de un dominio cargado.

## Zabbix

### Agente
```
apt-get -y install --no-install-recommends zabbix-agent
# en /etc/zabbix/zabbix_agentd.conf: Server, ServerActive y Hostname
install -m 755 src/mailgw-zabbix /usr/local/bin/
cp config/zabbix/mailgw.conf /etc/zabbix/zabbix_agentd.conf.d/
cp config/cron/mailgw-zabbix /etc/cron.d/
usermod -aG adm zabbix            # leer /var/log/mail.log
/usr/local/bin/mailgw-zabbix rbl-update
systemctl restart zabbix-agent
```
En `/etc/mailgw/mailgw.conf`, poner la IP del servidor Zabbix en `ZABBIX_SERVER` y correr `mailgw-ctl regen`: eso abre el 10050 solo para esa IP.

### Métricas de `mailgw-zabbix`

| Subcomando | Devuelve |
|---|---|
| `stats` | JSON con lo de la última hora: `sent`, `deferred`, `bounced`, `rejected`, `authfail` |
| `cert` | Días hasta el vencimiento del certificado que presenta el 587 |
| `rbl` | JSON (desde caché) con las listas negras donde figura la IP |
| `rbl-update` | Consulta las listas y actualiza la caché. Lo corre el cron cada 30 minutos |

### Plantilla
Hay una plantilla por idioma (Zabbix 6.0): `zabbix/template-mailgw-relay.yaml` en inglés y `zabbix/template-mailgw-relay.es.yaml` en castellano. Se importa en *Configuración → Plantillas → Importar*. Para regenerarlas:
```
tools/i18n.sh compile
python3 zabbix/build-template.py > zabbix/template-mailgw-relay.yaml
python3 zabbix/build-template.py --lang es > zabbix/template-mailgw-relay.es.yaml
```
Los UUID son deterministas y no dependen del idioma: si se reimporta (incluso en otro idioma), se actualiza la plantilla existente en lugar de duplicarla.

**Alertas incluidas:**
- cola alta;
- muchos demorados, rebotados, rechazados o fallas de autenticación en la última hora;
- IP en lista negra;
- certificado por vencer;
- 587, 25 local o postfwd sin escuchar;
- OpenDKIM o Dovecot caídos;
- agente sin datos.

Si Zabbix manda sus alertas por el mismo gateway, conviene darle una cuenta propia, de tipo `zabbix`.
