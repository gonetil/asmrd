# Monitoreo

## Resumen diario

`mailgw-ctl report --send destino@example.org` manda un resumen del día anterior (UTC) con:
- el estado de los servicios, la cola y el certificado (y las listas negras, si está instalado el complemento de Zabbix);
- los envíos por cuenta: enviados, demorados, rebotados, rechazados y fallas de contraseña;
- los motivos más frecuentes de los problemas;
- los cambios hechos en el gateway;
- el detalle de pflogsumm.

Si hay algo para revisar, el asunto termina en «⚠ N a revisar».

El cron está en `config/cron/mailgw-resumen`. El remitente se define en `REPORT_FROM` (`/etc/mailgw/mailgw.conf`) y tiene que ser de un dominio cargado.

## Certificado y estado

- `mailgw-ctl status` muestra la cola y los envíos de las últimas 24 horas por cuenta, y avisa si algún servicio está caído.
- El resumen diario incluye los días que le quedan al certificado y lo marca «a revisar» cuando faltan menos de 15.

## Zabbix (opcional)

mailgw no incluye un agente de monitoreo. Para quienes usan Zabbix hay un complemento opcional en [`contrib/zabbix/`](../contrib/zabbix/README.md), con una plantilla lista para importar y el script de métricas que usa.
