# Guía para asistentes de IA: instalar ASMR (asmrd)

Este archivo es para un **asistente de IA** (Claude Code, Codex, Gemini CLI, etc.) al que una persona le pide algo como:

> «Quiero correr este mail gateway en mi servidor. No uses Docker. Avisame cuando esté listo.»

Esa persona probablemente **no tiene experiencia en correo**. Tu trabajo:
1. averiguar lo que no se puede deducir;
2. verificar los requisitos;
3. instalar siguiendo la guía oficial;
4. dejar el gateway funcionando;
5. al final, explicarle qué tiene que hacer ella (sobre todo en el DNS).

Hablale en su idioma y sin jerga. Cuando un término técnico sea inevitable (DKIM, PTR, SPF), explicalo en una frase la primera vez.

La guía canónica es [docs/instalacion.md](docs/instalacion.md) (servidor) o [docs/docker.md](docs/docker.md) (Docker). Este archivo **no la reemplaza**: dice cómo ejecutarla bien, qué preguntar y qué cuidar. Si algo de acá contradice esas guías, avisá a la persona en lugar de elegir por tu cuenta.

---

## 1. Qué es (para que entiendas lo que instalás)

- **Gateway de correo saliente para aplicaciones:** Nextcloud, Moodle, WordPress, etc. mandan su correo por acá en lugar de enviarlo directo.
- **No recibe correo de internet:** el puerto 25 escucha solo en loopback.
- Las aplicaciones entran por el **587** con STARTTLS y usuario y contraseña.
- **Cada aplicación es una cuenta**, atada a sus IPs, a sus remitentes y a un límite por hora.
- **Componentes:**
  - Postfix;
  - Dovecot (solo para autenticar);
  - OpenDKIM (firma);
  - postfwd (IP y límite por cuenta);
  - nftables (firewall generado);
  - fail2ban.
- **Las cuentas y los dominios se administran solo con `asmrd-ctl`** (o el menú `asmrd`). Nunca edites a mano los archivos que ese programa genera: se pisan en el próximo cambio.
- **Nombres:** el proyecto se llama ASMR. Los comandos y las rutas se llaman `asmrd` (`asmrd`, `asmrd-ctl`, `/etc/asmrd`). Si encontrás una instalación vieja con `/etc/mailgw`, es la versión anterior: se migra con `tools/migrate-from-mailgw.sh`.

## 2. Antes de preguntar: detectá lo que puedas

Corré esto (solo lectura) y usá los resultados para no preguntar lo que ya sabés:

```
. /etc/os-release; echo "$PRETTY_NAME"                 # tiene que ser Ubuntu 26.04
systemd-detect-virt                                   # "lxc" => ver §6 (LXC)
hostname -f; hostname -I
curl -4 -s https://ifconfig.me; echo                  # IP pública de salida
timeout 6 bash -c '</dev/tcp/gmail-smtp-in.l.google.com/25' && echo "25 saliente OK" || echo "25 saliente BLOQUEADO"
ss -ltnp | grep -E ':(25|80|443|587) '                # ¿hay otros servicios usando estos puertos?
dpkg -l | grep -E '^ii +(postfix|exim4|sendmail|nginx|apache2) '
id; sudo -n true && echo "sudo sin contraseña OK"
```

**Frená y avisá a la persona, sin instalar nada, si:**

| Situación | Qué decirle |
|---|---|
| **El sistema no es Ubuntu 26.04** | El proyecto está probado ahí. En 24.04, Dovecot es 2.3 y `config/dovecot/dovecot.conf` (sintaxis 2.4) no funciona. No improvises una adaptación sin su acuerdo. |
| **El puerto 25 saliente está bloqueado** | Muchos proveedores de nube lo bloquean y hay que pedir que lo habiliten. Sin eso el gateway no puede entregar nada. |
| **Ya hay un servidor de correo en uso (Postfix con configuración propia, Exim)** | La instalación reescribe la configuración de Postfix. `tools/apply-config.sh` guarda una copia `.asmrd-orig`, pero confirmá antes de seguir. |
| **No tenés root o `sudo`** | Hace falta para instalar. |

## 3. Qué preguntarle (todo junto, en un solo mensaje)

Hacé **una sola ronda de preguntas**, numeradas, explicando en pocas palabras para qué sirve cada dato. Proponé un valor por defecto cuando lo haya, así puede contestar «sí» o «el que vos digas». No preguntes lo que ya detectaste: mostralo y pedí confirmación.

| # | Dato | Para qué / cómo usarlo | Por defecto |
|---|---|---|---|
| 1 | **Nombre del gateway** (ej. `relay.su-dominio.org`) | Va en `GW_HOST`. Tiene que tener un **registro A** que apunte a la IP del servidor. Verificalo con `dig +short NOMBRE`. Si no existe, decile que lo cree y esperalo. | — |
| 2 | **IP pública** desde la que sale el correo | `GW_IP`. Confirmá la que detectaste. Si el servidor tiene varias, preguntá cuál. | La detectada |
| 3 | **¿El servidor es solo para el gateway?** | **Importante:** el firewall que genera el gateway deja abiertos *solo* el 22, el 80 y el 587. Si el servidor tiene otros servicios (web en el 443, etc.), los cortaría. Ver §5. | — |
| 4 | **Usuario con el que administra por SSH**, y si entra **con clave** (no contraseña) | El endurecimiento de SSH desactiva las contraseñas y limita los usuarios (`AllowUsers`). Hay que incluir su usuario para no dejarlo afuera. Ver §5. | — |
| 5 | **Redes o IPs desde las que administra** (opcional) | Van en `ignoreip` de fail2ban, para que nunca lo bloquee. | Solo loopback |
| 6 | **Idioma** de los mensajes del gateway y del resumen diario | `LANGUAGE` (`es` o `en`). | El idioma en que te habla |
| 7 | **Primer dominio** desde el que se va a enviar (ej. `su-dominio.org`) y **quién maneja su DNS** | Para generar la clave DKIM y decirle exactamente qué registros cargar. | El dominio del nombre del gateway |
| 8 | **Primera aplicación** (opcional ahora): tipo (Nextcloud, Moodle, WordPress, Drupal, CiviCRM, PeerTube, Zabbix u otra), **IP pública** del servidor de la aplicación, **dirección de remitente** que usa y envíos por hora | Para crear la cuenta. Si no la tiene clara, se agrega después con el menú. | Límite 200/h |
| 9 | **A quién mandar el resumen diario** (opcional) | Cron de `asmrd-ctl report --send`. El remitente (`REPORT_FROM`) tiene que ser del dominio de la pregunta 7. | Sin resumen |
| 9b | **A quién avisar si una cuenta parece abusar** y si, además de avisar, la cuenta se tiene que **suspender sola** | `ALERT_TO` y `WATCHDOG` (`notify` o `suspend`). Explicá que `suspend` frena un abuso enseguida pero puede cortar una aplicación legítima con muchos rebotes. | `notify`, avisos al mismo destinatario que el resumen |
| 9c | **¿Activar el filtro de spam?** (opcional) | Instala Rspamd y unbound (suman entre 180 y 230 MB de RAM) y pone `SPAM_FILTER=monitor` y `LOCAL_RESOLVER=yes`: solo registra, sin rechazar. Proponé pasar a `enforce` después de unas semanas, mirando el resumen diario. Ver docs/administracion.md. | No |
| 10 | **Buzón para reportes DMARC** (opcional) | `DMARC_RUA`, que sugiere el registro DMARC. | Vacío |
| 11 | **Claves SSH públicas de quienes van a usar el menú** (opcional) | Van en `/home/mailadmin/.ssh/authorized_keys`, para el acceso `ssh mailadmin@GATEWAY`. | Ninguna (lo puede agregar después) |

**El PTR (DNS inverso) no lo podés configurar vos:** se pide al proveedor de la IP. Verificalo con `dig +short -x IP` y, si no coincide con el nombre del gateway, incluilo entre las tareas pendientes para la persona. No bloquea la instalación, pero sin él muchos destinos rechazan o mandan a spam.

## 4. Instalación (sin Docker)

1. **Bajá el proyecto** en el servidor:
   ```
   git clone https://github.com/gonetil/asmrd /opt/asmrd
   cd /opt/asmrd
   ```
   Todos los comandos de la guía se corren desde esa carpeta, como root.
2. **Seguí [docs/instalacion.md](docs/instalacion.md) paso a paso**, con estas precisiones:
   - **Paso 2 (paquetes): no interactivo.** Antes de `apt-get install`:
     ```
     export DEBIAN_FRONTEND=noninteractive
     echo "postfix postfix/main_mailer_type select Internet Site" | debconf-set-selections
     echo "postfix postfix/mailname string NOMBRE_DEL_GATEWAY" | debconf-set-selections
     ```
   - **Paso 3 (certificado):** certbot usa el puerto 80. Si hay un servidor web escuchando ahí, no lo detengas sin preguntar: ofrecé usar `--webroot` con su carpeta o pararlo un momento.
   - **Paso 4:** completá `/etc/asmrd/asmrd.conf` con las respuestas. No dejes valores de ejemplo (`example.org`, `192.0.2.10`).
   - **Paso 6 (SSH): no dejes a la persona sin acceso.** Ver §5 antes de recargar `ssh`.
   - **Paso 7:** con `FIREWALL=nftables` (por defecto en servidor), `asmrd-ctl regen` aplica el firewall generado. Ver §5 si el servidor no es dedicado.
   - **Paso 8 (fail2ban):** poné en `ignoreip` las redes de la pregunta 5.
   - **Paso 9:** el cron de vigilancia siempre. El del resumen, solo si respondió la pregunta 9: cambiá el destinatario en el archivo.
3. **Primer dominio:** `asmrd-ctl domain-add DOMINIO`. La salida trae los registros DNS (DKIM, SPF y DMARC) que la persona tiene que cargar. **Vos no los podés cargar.**
   - Pasáselos tal cual, en un bloque fácil de copiar, y explicale que los tiene que cargar quien administra el DNS de ese dominio.
   - Después, `asmrd-ctl domain-check DOMINIO`. Si todavía no los cargó, **no esperes indefinidamente**: terminá el resto y dejalo como pendiente.
4. **Primera aplicación** (si respondió la pregunta 8):
   ```
   asmrd-ctl app-add NOMBRE --type TIPO --ips IP --senders REMITENTE --limit N
   ```
   La salida trae **la contraseña, que se muestra una sola vez**, y la configuración para cargar en la aplicación. Mostrásela a la persona y pedile que la guarde. **No la escribas en ningún archivo, log ni commit.**

## 5. Cuidados que no podés saltear

- **SSH (riesgo de dejar a la persona sin acceso):**
  - `config/ssh/10-endurecimiento.conf` tiene `PasswordAuthentication no` y `AllowUsers root mailadmin`. Si la persona administra con otro usuario, **agregalo a `AllowUsers`** antes de copiar el archivo.
  - Antes de `systemctl reload ssh`, confirmá que tiene una clave pública cargada para ese usuario. Si no la tiene, no apliques el endurecimiento y dejalo como pendiente.
  - Si podés, verificá con `sshd -t` y pedile que pruebe entrar en otra sesión antes de cerrar la actual.
- **Firewall (riesgo de cortar otros servicios):**
  - El firewall generado tiene política *drop* y abre solo 22, 80 y 587 (más el 587 restringido a las IPs de las cuentas).
  - Si el servidor tiene otros servicios, hay dos opciones:
    - abrir sus puertos con `FIREWALL_ALLOW` en `asmrd.conf`, por ejemplo `FIREWALL_ALLOW=443/0.0.0.0/0,10050/192.0.2.5` (`PUERTO/IP_O_RED`);
    - o poner `FIREWALL=none` y dejar el firewall a cargo de la persona. Aun así, Postfix rechaza al conectar las IPs que no son de una cuenta.

    Explicale las dos opciones y que elija ella.
- **Contraseñas y claves:** nunca muestres ni copies a archivos el contenido de `/etc/opendkim/asmrd/keys/*.private` ni de `/etc/dovecot/asmrd/passwd`.
- **No toques** el DMARC de dominios existentes, por ejemplo para subirlo a `reject`: eso afecta todo el correo del dominio.
- **No abras el puerto 25 al público** ni agregues redes enteras de internet a una cuenta. Las IPs de las cuentas pueden ser como máximo una /24.
- **Si un paso falla**, mostrá el error, no sigas «a ver qué pasa» y consultá [docs/problemas-frecuentes.md](docs/problemas-frecuentes.md).

## 6. Casos particulares

- **LXC (Proxmox):**
  - si `systemd-detect-virt` dice `lxc`, el contenedor necesita `nesting=1`. Eso se configura en el host Proxmox y no lo podés hacer desde adentro. Si la red o los servicios no arrancan (error `243/CREDENTIALS`), pedile a la persona que lo active;
  - además, corré `systemctl mask apparmor.service`.
- **Docker:** si la persona lo pide, seguí [docs/docker.md](docs/docker.md). Las preguntas son las mismas, salvo la 3, la 4 y la 5: el firewall, SSH y fail2ban quedan a cargo del servidor que corre Docker.

## 7. Verificación (antes de decir «listo»)

Todo esto tiene que dar bien:
```
systemctl is-active postfix dovecot opendkim postfwd nftables fail2ban   # todos "active"
ss -ltnp | grep -E ':(25|587|10040) '        # 25 y 10040 SOLO en 127.0.0.1; 587 en todas
asmrd-ctl status                            # sin servicios caídos
asmrd-ctl domain-check DOMINIO              # DKIM y SPF en ✅ (si la persona ya cargó el DNS)
```
Si el DNS ya está cargado, mandá una prueba:
```
asmrd-ctl test REMITENTE@DOMINIO una-cuenta-de-la-persona@gmail.com
```
Pedile a la persona que confirme que llegó y que, en «Mostrar original», SPF, DKIM y DMARC digan `PASS`.

## 8. Cómo avisar que está listo

Cuando termines, mandale un resumen corto, con este formato:

1. **Qué quedó funcionando:** nombre del gateway, servicios activos, dominio y cuentas creadas.
2. **Lo que tiene que hacer ella**, en orden y con los valores exactos:
   - registros DNS pendientes (DKIM, SPF y DMARC, si faltan);
   - pedir el PTR al proveedor, si falta;
   - cargar la configuración en la aplicación (sin repetir la contraseña si ya se la mostraste).
3. **Cómo administrarlo de ahora en adelante:**
   - el menú: `ssh mailadmin@GATEWAY`, o `asmrd` como root;
   - un enlace a [docs/administracion.md](docs/administracion.md).
4. **Qué no pudiste verificar**, por ejemplo la llegada del correo de prueba si el DNS todavía no está cargado.

No digas que está «listo» si los servicios no están activos o si alguna verificación de §7 falló: en ese caso, decí qué falta.
