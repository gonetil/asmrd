# Desarrollo

## Mapa de `mailgw-ctl`

| Parte | Para qué |
|---|---|
| `_read_conf()`, `GW_HOST`, `GW_IP`, `REPORT_FROM`, `DMARC_RUA`, `LANGUAGE`, `FIREWALL`, `FIREWALL_ALLOW`, `SERVICE_MANAGER` | Datos de la instalación, leídos de `/etc/mailgw/mailgw.conf` |
| Constantes de rutas | Al principio del archivo |
| `TYPES`, `config_text()` | Tipos de aplicación y el texto de configuración que se muestra para cada uno |
| `v_name`, `v_domain`, `v_ips`, `v_from`, `v_limit`, `v_type` | Validación de todas las entradas |
| `gen_all()` | Genera toda la configuración desde los JSON, la valida y la aplica |
| `NFT_TEMPLATE` | Firewall completo. Para abrir otro puerto, se edita acá y no en `/etc/nftables.conf` |
| `check_domain()`, `dns_txt_auth()` | Verificación de DKIM, SPF (autoritativos) y DMARC (resolver local) |
| `cmd_*` | Un comando por función |
| `main()` | Los comandos que escriben toman un lock, hacen backup y guardan una instantánea. Si fallan, restauran y regeneran |
| `read_log()`, `stats()`, `report_text()` | Lectura de `/var/log/mail.log`, que tiene que usar timestamps ISO (el formato por defecto de rsyslog en Ubuntu reciente) |

## Traducciones (gettext)

- Los textos del código están en **inglés** y se marcan para traducir:
  - en Python, con `_("...")`. Para insertar datos se usan marcadores con nombre y `.format()`, por ejemplo `_("Account {name} created.").format(name=n)`; no se usan f-strings dentro de `_()`, porque `xgettext` no las extrae;
  - en el menú de bash, con `t "..."`. Si lleva datos, `t` funciona como `printf`, por ejemplo `t "Add the domain %s?" "$d"`.
- **Archivos:**
  - `po/mailgw.pot`: la plantilla con todos los textos;
  - `po/LANG.po`: un archivo por idioma (hoy `es.po`).
- **El idioma activo** es `LANGUAGE` en `/etc/mailgw/mailgw.conf`. Si falta una traducción, se muestra el texto en inglés.
- **El menú no usa el `gettext` de bash**, porque ignora `LANGUAGE` cuando el locale del sistema es `C`. Al arrancar, le pide el catálogo activo a `mailgw-ctl i18n`.
- **Los textos que van a las aplicaciones** (las respuestas SMTP de rechazo) tienen que ser ASCII, sin acentos. En el `.pot` están marcados con un comentario `TRANSLATORS`.

| Tarea | Comando |
|---|---|
| Extraer los textos después de cambiar el código | `tools/i18n.sh pot` |
| Llevar los cambios a cada idioma | `tools/i18n.sh update` |
| Ver qué falta traducir | `tools/i18n.sh check` |
| Compilar (en `build/locale`) | `tools/i18n.sh compile` |
| Instalar en el servidor | `tools/i18n.sh install` |
| Agregar un idioma (por ejemplo, portugués) | `tools/i18n.sh new pt`, traducir `po/pt.po` (con Poedit, por ejemplo), `tools/i18n.sh compile` (y, si se usa el complemento de Zabbix, generar su plantilla) |

## Agregar un tipo de aplicación

1. Sumarlo a `TYPES` en `mailgw-ctl`.
2. Agregar su `elif` en `config_text()`.
3. Agregarlo al menú de tipos en `add_app()` de `src/mailgw`.
4. `tools/i18n.sh pot && tools/i18n.sh update` y traducir los textos nuevos.

## Antes de instalar un cambio

```
python3 -I -m py_compile src/mailgw-ctl
bash -n src/mailgw
tools/i18n.sh pot && tools/i18n.sh update && tools/i18n.sh check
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
- Los mensajes para quien administra dicen qué hacer, no solo qué falló.
