# Desarrollo

## Mapa de `mailgw-ctl`

| Parte | Para qué |
|---|---|
| `_read_conf()`, `GW_HOST`, `GW_IP`, `REPORT_FROM`, `DMARC_RUA`, `ZABBIX_SERVER` | Datos de la instalación, leídos de `/etc/mailgw/mailgw.conf` |
| Constantes de rutas | Al principio del archivo |
| `TIPOS`, `config_text()` | Tipos de aplicación y el texto de configuración que se muestra para cada uno |
| `v_name`, `v_domain`, `v_ips`, `v_from`, `v_limit`, `v_tipo` | Validación de todas las entradas |
| `gen_all()` | Genera toda la configuración desde los JSON, la valida y la aplica |
| `NFT_TEMPLATE` | Firewall completo. Para abrir otro puerto, se edita acá y no en `/etc/nftables.conf` |
| `check_domain()`, `dns_txt_auth()` | Verificación de DKIM, SPF (autoritativos) y DMARC (resolver local) |
| `cmd_*` | Un comando por función |
| `main()` | Los comandos que escriben toman un lock, hacen backup y guardan una instantánea. Si fallan, restauran y regeneran |
| `read_log()`, `stats()`, `report_text()` | Lectura de `/var/log/mail.log`, que tiene que usar timestamps ISO (el formato por defecto de rsyslog en Ubuntu reciente) |

## Agregar un tipo de aplicación

1. Sumarlo a `TIPOS` en `mailgw-ctl`.
2. Agregar su `elif` en `config_text()`.
3. Agregarlo al menú de tipos en `alta_app()` de `src/mailgw`.

## Antes de instalar un cambio

```
python3 -I -m py_compile src/mailgw-ctl src/mailgw-zabbix
bash -n src/mailgw
```

En el servidor:
- hacer backup del programa instalado antes de reemplazarlo;
- después, correr `mailgw-ctl app-list` y `mailgw-ctl domain-check DOMINIO`.

## Convenciones

- `mailgw-ctl` corre siempre como root y **valida toda entrada**: el menú solo pasa argumentos.
- **Nada sensible en el historial ni en la salida:**
  - la contraseña se muestra una vez y nunca se registra;
  - los JSON guardan solo el hash.
- Todo archivo generado se escribe de forma atómica (`write_atomic`) y se valida antes de aplicarse.
- Los mensajes para quien administra están en castellano y dicen qué hacer, no solo qué falló.
