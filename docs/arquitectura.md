# Arquitectura

## Componentes

| Componente | Rol |
|---|---|
| **Postfix** | Recibe de las aplicaciones en el 587 y entrega directo al destino. El 25 escucha solo en 127.0.0.1. |
| **Dovecot** (solo `auth`) | Autentica las cuentas con un `passwd-file` propio (BLF-CRYPT). Sin IMAP/POP y sin PAM. |
| **postfwd** | Servicio de políticas en 127.0.0.1:10040. Por cuenta, verifica la IP de origen y el límite por hora. Si una cuenta autenticada no tiene reglas, se rechaza. |
| **OpenDKIM** | Firma con una clave por dominio (KeyTable y SigningTable generados). |
| **nftables** | Firewall (solo en la instalación en servidor). Lo genera el asistente: 22, 80 (certbot), 587 solo para las IPs de las cuentas y, opcional, 10050 para Zabbix. |
| **fail2ban** | Bloquea IPs con fallas repetidas de SSH. |
| **certbot** | Certificado del nombre público, en modo standalone por el puerto 80. |
| **mailgw-ctl** | Backend del asistente. Es la única forma de modificar cuentas y dominios. |
| **mailgw** | Menú para el usuario `mailadmin`. Llama a `sudo mailgw-ctl`. |
| **mailgw-zabbix** | Métricas para el agente de Zabbix. |

## Recorrido de un correo

1. **Filtro por IP:**
   - en el servidor, si la IP de origen no pertenece a ninguna cuenta, nftables no deja establecer la conexión al 587;
   - además, en servidor y en Docker, Postfix responde `554` al conectar (`clients.cidr`, con `smtpd_delay_reject=no`), antes de ofrecer AUTH.
2. **STARTTLS obligatorio.** Sin TLS, el servidor no ofrece AUTH.
3. **Dovecot SASL:** si el usuario o la contraseña son incorrectos, responde `535`.
4. **`reject_sender_login_mismatch`** con `smtpd_sender_login_maps`: si el remitente no pertenece a la cuenta, responde `553`.
5. **`check_sasl_access`:** si la cuenta está suspendida, responde `554`.
6. **postfwd:** si la IP no corresponde a *esa* cuenta, responde `554`; si superó el límite por hora, `450`.
7. **OpenDKIM** firma. Si no responde, `milter_default_action = tempfail` deja el correo en espera.
8. Entrega directa al MX del destino.

## Estado y configuración generada

**Fuente de verdad:**
- `/etc/mailgw/apps/NOMBRE.json`: tipo, IPs, remitentes, límite, estado, descripción, hash de la contraseña y fechas.
- `/etc/mailgw/dominios/DOMINIO.json`: dominio y selector DKIM.
- `/etc/mailgw/mailgw.conf`: datos de la instalación (nombre, IP, etc.).

**Generados por `gen_all()` en cada cambio** (no se editan a mano):

| Archivo | Contenido |
|---|---|
| `/etc/dovecot/mailgw/passwd` | usuario:hash |
| `/etc/postfix/mailgw/sender_login` | remitente → cuentas |
| `/etc/postfix/mailgw/sasl_access` | cuentas suspendidas |
| `/etc/postfix/mailgw/clients.cidr` | IPs que pueden conectarse al 587 |
| `/etc/postfix/postfwd.cf` | reglas por cuenta |
| `/etc/opendkim/mailgw/{KeyTable,SigningTable}` | firma |
| `/etc/nftables.conf` | firewall (solo con `FIREWALL=nftables`) |

Cada archivo se escribe de forma atómica. Además, se valida antes de aplicar: `postfwd -C`, `opendkim -n` y `nft -c`.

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
