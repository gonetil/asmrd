# Administración

**Las cuentas y los dominios se modifican solo con el asistente.** Los archivos de Postfix, Dovecot, postfwd, OpenDKIM y nftables que dependen de ellos se regeneran en cada cambio: si se editan a mano, se pierden.

## Menú

```
ssh mailadmin@relay.example.org
```
- Entra directo al menú, sin consola.
- Solo funciona con clave SSH: las claves autorizadas van en `/home/mailadmin/.ssh/authorized_keys`.
- Como root, el mismo menú se abre con `asmrd`.

Opciones del menú:
- agregar un dominio, ver los registros DNS que faltan y verificarlos;
- dar de alta, ver, suspender o reactivar, cambiar la contraseña, modificar y borrar aplicaciones;
- estado;
- movimientos de una aplicación;
- correo de prueba;
- historial de cambios.

## Línea de comandos (root)

```
asmrd-ctl domain-add DOMINIO          # genera la clave DKIM y muestra qué cargar en el DNS
asmrd-ctl domain-dns DOMINIO [--all] # registros que faltan (--all: incluye el DKIM ya publicado)
asmrd-ctl domain-check DOMINIO        # ✅/❌ DKIM, SPF, DMARC
asmrd-ctl domain-list
asmrd-ctl domain-del DOMINIO          # solo si ninguna cuenta lo usa

asmrd-ctl app-add NOMBRE --type TIPO --ips IP[,IP] --senders dir@dominio[,@dominio] [--limit 200] [--description "..."]
asmrd-ctl app-list | app-show NOMBRE
asmrd-ctl app-suspend NOMBRE | app-resume NOMBRE
asmrd-ctl app-passwd NOMBRE           # contraseña nueva; la anterior deja de valer en el acto
asmrd-ctl app-edit NOMBRE [--ips ...] [--senders ...] [--limit N] [--description ...]
asmrd-ctl app-del NOMBRE

asmrd-ctl status                      # cola + enviados/demorados/rebotados/rechazados de las últimas 24 h por cuenta
asmrd-ctl log [NOMBRE] [--lines N]   # movimientos de las últimas 48 h
asmrd-ctl report [--day AAAA-MM-DD] [--send a@x,b@y]   # resumen de un día (por defecto, ayer en UTC)
asmrd-ctl test REMITENTE DESTINO      # envío de prueba desde el propio gateway
asmrd-ctl audit [--lines N]          # historial de cambios
asmrd-ctl regen                       # regenera y aplica toda la configuración
asmrd-ctl watchdog [--dry-run]        # vigilancia de abuso (la corre cron cada 5 minutos)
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

En `/etc/asmrd/asmrd.conf` (después de cambiar algo, `asmrd-ctl regen`; para `RCPT_PER_MESSAGE`, además `tools/apply-config.sh`):

| Opción | Para qué | Por defecto |
|---|---|---|
| `BLOCKED_EXTENSIONS` | Extensiones de adjuntos rechazadas (`none` desactiva el filtro) | Ejecutables, scripts, imágenes de disco y documentos de Office con macros |
| `RCPT_PER_MESSAGE` | Máximo de destinatarios por mensaje | 50 |
| `WATCHDOG` | Vigilancia: `off`, `notify` (avisa) o `suspend` (avisa y suspende) | `notify` |
| `WATCHDOG_BOUNCES`, `WATCHDOG_REJECTS` | Umbrales por cuenta en la última hora | 50 y 30 |
| `ALERT_TO` | Quién recibe los avisos de la vigilancia | Nadie (solo queda en el historial) |
| `SPAM_FILTER`, `SPAM_REJECT_SCORE`, `SPAM_WARN_SCORE` | Filtro de spam (ver abajo) | `off`, 15 y 6 |
| `LOCAL_RESOLVER` | Resolver DNS propio (unbound) para el filtro y las listas negras | `no` |

### Filtro de spam (opcional)

Rspamd analiza el contenido de lo que mandan las aplicaciones. Se activa con `SPAM_FILTER` en `asmrd.conf`:

| Modo | Qué hace |
|---|---|
| `off` (por defecto) | Sin filtro |
| `monitor` | Puntúa cada mensaje y lo registra, sin rechazar nada. Recomendado las primeras semanas, para ver cómo puntúa el correo real de cada aplicación |
| `enforce` | Rechaza con `554 Spam message rejected` los mensajes con puntaje igual o mayor a `SPAM_REJECT_SCORE` (15) |

Para activarlo en un servidor:
```
apt-get -y install rspamd
tools/apply-config.sh            # instala la configuración de ASMR en /etc/rspamd/local.d/
editor /etc/asmrd/asmrd.conf     # SPAM_FILTER=monitor
asmrd-ctl regen
```

Qué hay que saber:
- **Qué se ve:**
  - `asmrd-ctl status` y el resumen diario muestran, por cuenta, los mensajes escaneados, los sospechosos (puntaje ≥ `SPAM_WARN_SCORE`) y los rechazados, o los que se rechazarían en modo `monitor`;
  - el resumen incluye además las reglas que más se activaron;
  - los rechazos de `enforce` cuentan para la vigilancia.
- **Privacidad:** el log de Rspamd (`/var/log/rspamd/rspamd.log`) guarda la cuenta, el remitente, el puntaje y las reglas, pero no el asunto ni los destinatarios. No se agregan cabeceras a los correos.
- **Si Rspamd no responde, el correo pasa sin escanear.** El filtro nunca frena el envío.
- **Para probar el filtro:** mandar un mensaje con el texto GTUBE (`XJS*C4JDBQADN1.NSBN3*2IDNEN*GTUBE-STANDARD-ANTI-UBE-TEST-EMAIL*C.34X`). Rspamd lo rechaza siempre, también en modo `monitor`.
- **Memoria:** suma entre 150 y 200 MB.
- **Resolver DNS propio (recomendado):** las listas de reputación de dominios y URLs (Spamhaus DBL, SURBL), que son la señal más útil contra el spam saliente, no responden a resolvers públicos ni a los de muchos proveedores de hosting. Sin un resolver propio, esas reglas fallan (aparecen como `DBL_FAIL`) y el filtro detecta mucho menos. Para activarlo:
  ```
  apt-get -y install unbound unbound-anchor
  tools/apply-config.sh            # instala /etc/unbound/unbound.conf.d/asmrd.conf (solo escucha en 127.0.0.1)
  editor /etc/asmrd/asmrd.conf     # LOCAL_RESOLVER=yes
  asmrd-ctl regen
  ```
  unbound ocupa unos 20 a 30 MB y solo lo usan Rspamd y el control de listas negras. **No cambia el resolver del sistema.** El uso gratuito de estas listas tiene límites de volumen, muy por encima de lo que maneja un gateway como este.

Si la vigilancia suspendió una cuenta:
1. revisar qué pasó con `asmrd-ctl log CUENTA`;
2. si era legítimo (por ejemplo, una lista con muchas direcciones viejas), reactivarla con `asmrd-ctl app-resume CUENTA` y, si hace falta, subir los umbrales.

El filtro de adjuntos mira el nombre del archivo, no su contenido. No detecta un ejecutable dentro de un `.zip`: para eso hace falta un antivirus, que está previsto en una fase siguiente.

## Alta de una aplicación

1. Si el dominio no está cargado: `domain-add` y enviarle los registros a quien administra el DNS. Después, `domain-check` hasta que DKIM y SPF estén en ✅. DMARC es recomendado.
2. `app-add` con la IP pública del servidor de la aplicación y el remitente exacto que usa.
3. Cargar en la aplicación los datos que muestra. **El usuario SMTP es el nombre de la cuenta**, no una dirección de correo.
4. Hacer un envío de prueba desde la aplicación.
5. Verificar con `asmrd-ctl log NOMBRE` que salió con `status=sent`. En el correo recibido, SPF, DKIM y DMARC tienen que estar en `pass`.

## Archivos

| Qué | Dónde |
|---|---|
| Backend | `/usr/local/sbin/asmrd-ctl` |
| Menú | `/usr/local/bin/asmrd` |
| Configuración de la instalación | `/etc/asmrd/asmrd.conf` |
| Estado | `/etc/asmrd/apps/*.json`, `/etc/asmrd/domains/*.json` (0600) |
| Claves DKIM | `/etc/opendkim/asmrd/keys/DOMINIO.SELECTOR.{private,txt}`. El selector es `mgwAAAAMM` |
| Backups del estado | `/var/backups/asmrd/state-*.tgz`. Se hace uno antes de cada cambio y se guardan los últimos 60 |
| Historial | `/var/log/asmrd/audit.log`: quién, qué y cuándo, sin contraseñas |
| Log de correo | `/var/log/mail.log` |

## Backups y restauración

```
tar -xzf /var/backups/asmrd/state-AAAAMMDD-HHMMSS.tgz -C /
asmrd-ctl regen
```
El backup incluye `/etc/asmrd`, el `passwd` de Dovecot y las claves DKIM.

**Las claves DKIM son lo único que no se puede regenerar** sin volver a tocar el DNS de cada dominio. Conviene incluir el servidor en un backup externo.

Si un comando falla a mitad de camino, `asmrd-ctl` restaura el estado anterior y regenera solo.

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
- **Avisos de rebote:** cuando un envío falla, el gateway le manda un aviso al remitente de sobre. Si ese remitente no es un buzón real (lo habitual en aplicaciones), el aviso no se puede entregar. Por eso se reintenta solo 1 día (`bounce_queue_lifetime`), y no los 5 del correo normal.
- **Rebotes:** el gateway no los recibe. Vuelven al remitente de sobre de cada aplicación, que tiene que ser un buzón real si interesa leerlos.
