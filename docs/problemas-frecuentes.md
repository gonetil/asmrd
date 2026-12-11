# Problemas frecuentes

## Lo que ve la aplicación

Los textos de los rechazos dependen del idioma configurado. Acá figuran en castellano (`LANGUAGE=es`); en inglés son, por ejemplo, `IP not authorized for this account`, `Account suspended in the mail gateway` o `Hourly sending limit exceeded for this account`.

| Error | Causa | Qué hacer |
|---|---|---|
| No conecta, o timeout en el 587 | La IP de la aplicación no pertenece a ninguna cuenta (firewall) | `app-show` y `app-edit --ips` |
| `554 Client host rejected: Access denied` al conectar | La IP de la aplicación no pertenece a ninguna cuenta (`clients.cidr`; en Docker es el único filtro) | `app-show` y `app-edit --ips` |
| `535 authentication failed` | Usuario o contraseña incorrectos. **El usuario es el nombre de la cuenta**, no una dirección | Corregirlo en la aplicación, o `app-passwd` |
| `553 Sender address rejected: not owned by user X` | El remitente no está permitido para esa cuenta | Corregir el remitente en la aplicación, o `app-edit --senders`. Ojo: muchas aplicaciones usan un `noreply@` distinto del remitente principal |
| `554 IP no autorizada para esta cuenta` | Credenciales correctas usadas desde otra IP | Si es legítimo, `app-edit --ips`. Si no, **`app-passwd` ya**: la contraseña se filtró |
| `554 Cuenta suspendida` | La cuenta está suspendida | `app-resume` |
| `554 Cuenta sin configuracion en el gateway` | Hay usuario en Dovecot pero no reglas en postfwd (estado incoherente) | `asmrd-ctl regen` |
| `450 Limite de envios por hora superado` | La cuenta superó su límite | Revisar con `log`. Si es legítimo, `app-edit --limit`; si es spam, suspender |
| `550 Attachment type not allowed in the mail gateway: ARCHIVO` | El adjunto tiene una extensión bloqueada | Mandarlo de otra forma (por ejemplo, un enlace de Nextcloud) o, si es legítimo, sacar la extensión de `BLOCKED_EXTENSIONS` |
| `554 Spam message rejected` | El filtro de spam (`SPAM_FILTER=enforce`) puntuó el mensaje por encima de `SPAM_REJECT_SCORE` | Ver las reglas en `/var/log/rspamd/rspamd.log` (por la cuenta). Si es un falso positivo, subir el umbral o volver a `monitor` |
| `554 Gtube pattern` | El mensaje tenía el texto de prueba GTUBE | Normal en una prueba del filtro |
| `452 too many recipients` | Más destinatarios por mensaje que `RCPT_PER_MESSAGE` | Normal: la aplicación reenvía el resto. Si molesta, subir `RCPT_PER_MESSAGE` |
| La cuenta pasó a «suspendida» sola | La vigilancia (`WATCHDOG=suspend`) detectó muchos rebotes o rechazos | `asmrd-ctl log CUENTA` y `asmrd-ctl audit`. Si era legítimo, `app-resume` |
| `451 Server configuration problem` | postfwd no responde | `systemctl restart postfwd` |
| Correos demorados con error de milter | OpenDKIM caído | `systemctl restart opendkim` y después `postqueue -f` |
| Llega a spam con SPF, DKIM y DMARC en `pass` | Reputación de la IP o del remitente, o contenido | Revisar listas negras y esperar a que la IP gane reputación |

## Del lado del servidor

- **`postfwd -C` sale con código 1 aunque la configuración esté bien.** Por eso se valida contando las reglas que muestra.
- **nftables:** después de cambiar `/etc/nftables.conf` hay que hacer `nft -f`. `asmrd-ctl` ya lo hace.
- **Un registro DNS recién cargado aparece como ausente.** El resolver local puede tener en caché la respuesta anterior. `domain-check` consulta a los autoritativos y avisa si el registro ya está publicado pero otros todavía no lo ven.
- **Dovecot 2.4** cambió mucho la sintaxis respecto de 2.3: las guías viejas no sirven tal cual.
- **Aplicaciones que no mandan Message-ID** (por ejemplo, Zabbix): Postfix lo agrega gracias a `local_header_rewrite_clients = ... permit_sasl_authenticated`. Sin Message-ID, los correos suelen ir a spam.
- **Spamhaus** no responde a consultas que llegan desde resolvers públicos o de muchos proveedores de hosting. Para verificar la IP, usar https://check.spamhaus.org.
- **LXC con Ubuntu 26.04:** sin `nesting=1`, systemd no levanta la red.
- **Docker, postfwd:** tiene que correr como daemon. Con `--nodaemon` no existe su proceso de caché y el límite por hora (`rate()`) no funciona. `docker/postfwd-run` lo arranca como daemon y lo vigila.
- **Docker, certificado:** mientras no exista el de Let's Encrypt, el contenedor usa uno autofirmado temporal y las aplicaciones lo rechazan. Ver [docker.md](docker.md#puesta-en-marcha).
