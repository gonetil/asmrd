# Arquitectura

## Componentes

| Componente | Rol |
|---|---|
| **Postfix** | Recibe de las aplicaciones en el 587 y entrega directo al destino. El 25 escucha solo en 127.0.0.1. |
| **Dovecot** (solo `auth`) | Autentica las cuentas con un `passwd-file` propio (BLF-CRYPT). Sin IMAP/POP y sin PAM. |
| **postfwd** | Servicio de políticas en 127.0.0.1:10040. Por cuenta, verifica la IP de origen y el límite por hora. Si una cuenta autenticada no tiene reglas, se rechaza. |
| **OpenDKIM** | Firma con una clave por dominio (KeyTable y SigningTable generados). |
| **Rspamd** (opcional) | Filtro de spam sobre el correo del 587, como milter (127.0.0.1:11332). Modo `monitor` (solo puntúa) o `enforce` (rechaza). Sin Redis. Si no responde, el correo pasa sin escanear. |
| **unbound** (opcional) | Resolver DNS propio en 127.0.0.1, solo para Rspamd y el control de listas negras (`LOCAL_RESOLVER=yes`). Sin él, Spamhaus y SURBL no responden. |
| **nftables** | Firewall (solo en la instalación en servidor). Lo genera el asistente: 22, 80 (certbot), 587 solo para las IPs de las cuentas y los puertos extra de `FIREWALL_ALLOW` (por ejemplo, un agente de monitoreo). |
| **fail2ban** | Bloquea IPs con fallas repetidas de SSH. |
| **certbot** | Certificado del nombre público, en modo standalone por el puerto 80. |
| **asmrd-ctl** | Backend del asistente. Es la única forma de modificar cuentas y dominios. |
| **asmrd** | Menú para el usuario `mailadmin`. Llama a `sudo asmrd-ctl`. |

## Recorrido de un correo

1. **Filtro por IP:**
   - en el servidor, si la IP de origen no pertenece a ninguna cuenta, nftables no deja establecer la conexión al 587;
   - además, en servidor y en Docker, Postfix responde `554` al conectar (`clients.cidr`, con `smtpd_delay_reject=no`), antes de ofrecer AUTH.
2. **STARTTLS obligatorio.** Sin TLS, el servidor no ofrece AUTH.
3. **Dovecot SASL:** si el usuario o la contraseña son incorrectos, responde `535`.
4. **`reject_sender_login_mismatch`** con `smtpd_sender_login_maps`: si el remitente no pertenece a la cuenta, responde `553`.
5. **`check_sasl_access`:** si la cuenta está suspendida, responde `554`.
6. **postfwd:** si la IP no corresponde a *esa* cuenta, responde `554`; si superó el límite por hora, `450`. postfwd se consulta en cada `RCPT TO`, así que **el límite cuenta destinatarios**: un mensaje a 10 personas consume 10.
   - Además, más de `RCPT_PER_MESSAGE` destinatarios en un mismo mensaje reciben `452` (la aplicación los reenvía en otro mensaje).
7. **Adjuntos:** si un adjunto tiene una extensión bloqueada (`BLOCKED_EXTENSIONS`), Postfix rechaza el mensaje con `550` (`mime_header_checks`).
8. **Rspamd** (si `SPAM_FILTER` no es `off`): puntúa el mensaje. En `enforce`, si llega a `SPAM_REJECT_SCORE`, lo rechaza con `554`.
9. **OpenDKIM** firma. Si no responde, `milter_default_action = tempfail` deja el correo en espera.
10. Entrega directa al MX del destino.

## Estado y configuración generada

**Fuente de verdad:**
- `/etc/asmrd/apps/NOMBRE.json`: tipo, IPs, remitentes, límite, estado, descripción, hash de la contraseña y fechas.
- `/etc/asmrd/domains/DOMINIO.json`: dominio y selector DKIM.
- `/etc/asmrd/asmrd.conf`: datos de la instalación (nombre, IP, etc.).

**Generados por `gen_all()` en cada cambio** (no se editan a mano):

| Archivo | Contenido |
|---|---|
| `/etc/dovecot/asmrd/passwd` | usuario:hash |
| `/etc/postfix/asmrd/sender_login` | remitente → cuentas |
| `/etc/postfix/asmrd/sasl_access` | cuentas suspendidas |
| `/etc/postfix/asmrd/clients.cidr` | IPs que pueden conectarse al 587 |
| `/etc/postfix/asmrd/mime_header_checks` | Extensiones de adjuntos rechazadas |
| `/etc/postfix/postfwd.cf` | reglas por cuenta |
| `/etc/opendkim/asmrd/{KeyTable,SigningTable}` | firma |
| `/etc/nftables.conf` | firewall (solo con `FIREWALL=nftables`) |

Cada archivo se escribe de forma atómica. Además, se valida antes de aplicar: `postfwd -C`, `opendkim -n` y `nft -c`.

## Vigilancia

`asmrd-ctl watchdog` corre cada 5 minutos por cron (`/etc/cron.d/asmrd-watchdog`).
- Si una cuenta acumula en la última hora `WATCHDOG_BOUNCES` rebotes o `WATCHDOG_REJECTS` rechazos del gateway (IP, remitente, límite, adjuntos), actúa según `WATCHDOG`:
  - `notify` (por defecto): manda un aviso a `ALERT_TO`, como máximo uno cada 6 horas por cuenta;
  - `suspend`: además suspende la cuenta;
  - `off`: no hace nada.
- Todo queda en el historial (`audit`). Al reactivar una cuenta a mano, se olvida su aviso anterior, así un problema nuevo avisa enseguida.

## Decisiones de diseño

- **Un usuario SMTP por aplicación, no por persona.** El usuario es el nombre de la cuenta, no una dirección de correo. Así se puede suspender o rotar la contraseña de una aplicación sin tocar las demás.
- **IP y remitente atados a la cuenta.** Una contraseña filtrada no sirve desde otro lugar ni para suplantar otros remitentes.
- **No se toca `flush ruleset`.** La plantilla de nftables reemplaza solo `table inet filter`, así no se borran los bloqueos de fail2ban.
- **Verificación de DNS contra los autoritativos.** El resolver local puede tener en caché un «no existe» de antes de que se cargue el registro. DMARC va por el resolver local, porque suele ser un CNAME a otra zona.
- **Solo envío.** Los rebotes vuelven al remitente de sobre (Return-Path) de cada aplicación, no al gateway.

## Limitaciones conocidas

- Solo IPv4.
- No procesa rebotes: tienen que volver a un buzón real de cada aplicación.
- No está pensado para envíos masivos (newsletters, listas). Esos envíos comprometen la reputación de la IP compartida por todas las aplicaciones. Si hace falta, conviene una IP separada.
