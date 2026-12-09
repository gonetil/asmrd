# Administración

**Las cuentas y los dominios se modifican solo con el asistente.** Los archivos de Postfix, Dovecot, postfwd, OpenDKIM y nftables que dependen de ellos se regeneran en cada cambio: si se editan a mano, se pierden.

## Menú

```
ssh mailadmin@relay.example.org
```
- Entra directo al menú, sin consola.
- Solo funciona con clave SSH: las claves autorizadas van en `/home/mailadmin/.ssh/authorized_keys`.
- Como root, el mismo menú se abre con `mailgw`.

Opciones del menú:
- agregar un dominio, ver los registros DNS que faltan y verificarlos;
- dar de alta, ver, suspender o reactivar, cambiar la contraseña, modificar y borrar aplicaciones;
- estado;
- movimientos de una aplicación;
- correo de prueba;
- historial de cambios.

## Línea de comandos (root)

```
mailgw-ctl domain-add DOMINIO          # genera la clave DKIM y muestra qué cargar en el DNS
mailgw-ctl domain-dns DOMINIO [--all] # registros que faltan (--all: incluye el DKIM ya publicado)
mailgw-ctl domain-check DOMINIO        # ✅/❌ DKIM, SPF, DMARC
mailgw-ctl domain-list
mailgw-ctl domain-del DOMINIO          # solo si ninguna cuenta lo usa

mailgw-ctl app-add NOMBRE --type TIPO --ips IP[,IP] --senders dir@dominio[,@dominio] [--limit 200] [--description "..."]
mailgw-ctl app-list | app-show NOMBRE
mailgw-ctl app-suspend NOMBRE | app-resume NOMBRE
mailgw-ctl app-passwd NOMBRE           # contraseña nueva; la anterior deja de valer en el acto
mailgw-ctl app-edit NOMBRE [--ips ...] [--senders ...] [--limit N] [--description ...]
mailgw-ctl app-del NOMBRE

mailgw-ctl status                      # cola + enviados/demorados/rebotados/rechazados de las últimas 24 h por cuenta
mailgw-ctl log [NOMBRE] [--lines N]   # movimientos de las últimas 48 h
mailgw-ctl report [--day AAAA-MM-DD] [--send a@x,b@y]   # resumen de un día (por defecto, ayer en UTC)
mailgw-ctl test REMITENTE DESTINO      # envío de prueba desde el propio gateway
mailgw-ctl audit [--lines N]          # historial de cambios
mailgw-ctl regen                       # regenera y aplica toda la configuración
mailgw-ctl watchdog [--dry-run]        # vigilancia de abuso (la corre cron cada 5 minutos)
```

- Las opciones en castellano de versiones anteriores (`--tipo`, `--remitentes`, `--limite`, `--descripcion`, `--dia`, `--enviar`, `--lineas`, `--todos`) se siguen aceptando.
- **Tipos de aplicación:** `nextcloud`, `moodle`, `wordpress`, `drupal`, `civicrm`, `peertube`, `zabbix`, `other`. Al dar de alta una aplicación se muestra la configuración lista para ese tipo.
- **Validaciones:**
  - nombres de 3 a 31 caracteres, en minúsculas, con números y guiones;
  - solo IPv4, con redes de /24 como máximo;
  - el dominio de cada remitente tiene que estar cargado;
  - el límite va de 1 a 20000 por hora, y **cuenta destinatarios**: un mensaje a 10 personas consume 10.
- **La contraseña se muestra una sola vez.** Solo se guarda su hash (BLF-CRYPT).

## Protección contra abuso

En `/etc/mailgw/mailgw.conf` (después de cambiar algo, `mailgw-ctl regen`; para `RCPT_PER_MESSAGE`, además `tools/apply-config.sh`):

| Opción | Para qué | Por defecto |
|---|---|---|
| `BLOCKED_EXTENSIONS` | Extensiones de adjuntos rechazadas (`none` desactiva el filtro) | Ejecutables, scripts, imágenes de disco y documentos de Office con macros |
| `RCPT_PER_MESSAGE` | Máximo de destinatarios por mensaje | 50 |
| `WATCHDOG` | Vigilancia: `off`, `notify` (avisa) o `suspend` (avisa y suspende) | `notify` |
| `WATCHDOG_BOUNCES`, `WATCHDOG_REJECTS` | Umbrales por cuenta en la última hora | 50 y 30 |
| `ALERT_TO` | Quién recibe los avisos de la vigilancia | Nadie (solo queda en el historial) |

Si la vigilancia suspendió una cuenta:
1. revisar qué pasó con `mailgw-ctl log CUENTA`;
2. si era legítimo (por ejemplo, una lista con muchas direcciones viejas), reactivarla con `mailgw-ctl app-resume CUENTA` y, si hace falta, subir los umbrales.

El filtro de adjuntos mira el nombre del archivo, no su contenido. No detecta un ejecutable dentro de un `.zip`: para eso hace falta un antivirus, que está previsto en una fase siguiente.

## Alta de una aplicación

1. Si el dominio no está cargado: `domain-add` y enviarle los registros a quien administra el DNS. Después, `domain-check` hasta que DKIM y SPF estén en ✅. DMARC es recomendado.
2. `app-add` con la IP pública del servidor de la aplicación y el remitente exacto que usa.
3. Cargar en la aplicación los datos que muestra. **El usuario SMTP es el nombre de la cuenta**, no una dirección de correo.
4. Hacer un envío de prueba desde la aplicación.
5. Verificar con `mailgw-ctl log NOMBRE` que salió con `status=sent`. En el correo recibido, SPF, DKIM y DMARC tienen que estar en `pass`.

## Archivos

| Qué | Dónde |
|---|---|
| Backend | `/usr/local/sbin/mailgw-ctl` |
| Menú | `/usr/local/bin/mailgw` |
| Configuración de la instalación | `/etc/mailgw/mailgw.conf` |
| Estado | `/etc/mailgw/apps/*.json`, `/etc/mailgw/dominios/*.json` (0600) |
| Claves DKIM | `/etc/opendkim/mailgw/keys/DOMINIO.SELECTOR.{private,txt}`. El selector es `mgwAAAAMM` |
| Backups del estado | `/var/backups/mailgw/estado-*.tgz`. Se hace uno antes de cada cambio y se guardan los últimos 60 |
| Historial | `/var/log/mailgw/audit.log`: quién, qué y cuándo, sin contraseñas |
| Log de correo | `/var/log/mail.log` |

## Backups y restauración

```
tar -xzf /var/backups/mailgw/estado-AAAAMMDD-HHMMSS.tgz -C /
mailgw-ctl regen
```
El backup incluye `/etc/mailgw`, el `passwd` de Dovecot y las claves DKIM.

**Las claves DKIM son lo único que no se puede regenerar** sin volver a tocar el DNS de cada dominio. Conviene incluir el servidor en un backup externo.

Si un comando falla a mitad de camino, `mailgw-ctl` restaura el estado anterior y regenera solo.

## Cola de correo

| Tarea | Comando |
|---|---|
| Ver la cola | `postqueue -p` |
| Reintentar todo | `postqueue -f` |
| Borrar un mensaje | `postsuper -d ID` |
| Rastrear un envío | `grep 'to=<destino@x>' /var/log/mail.log`, y después `grep ID /var/log/mail.log` |

## Mantenimiento

- **Actualizaciones:** unattended-upgrades instala los parches de seguridad sin reiniciar. Si existe `/var/run/reboot-required`, hay que reiniciar.
- **Certificado:** se renueva solo, por el puerto 80. Para probarlo: `certbot renew --dry-run`.
- **SSH bloqueado por fail2ban:**
  - ver los bloqueos: `fail2ban-client status sshd`;
  - desbloquear una IP: `fail2ban-client set sshd unbanip IP`.

## Entregabilidad

- Lo mínimo es que **SPF, DKIM y DMARC estén en `pass`**.
- Una IP nueva no tiene reputación: al principio algunos correos pueden ir a spam. Mejora con envíos legítimos y con que los destinatarios marquen «no es spam».
- Antes de subir el DMARC de un dominio a `quarantine` o `reject`, hay que verificar que **todo** lo que envía con ese dominio pase por un servidor autorizado.
- **Rebotes:** el gateway no los recibe. Vuelven al remitente de sobre de cada aplicación, que tiene que ser un buzón real si interesa leerlos.
