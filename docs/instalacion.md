# Instalación

> ¿Preferís Docker? Ver [docker.md](docker.md). Las dos formas usan los mismos archivos de `config/`.

Guía manual para Ubuntu 26.04 LTS (también aplica a 24.04, salvo la sintaxis de Dovecot 2.4). En los ejemplos se usa `relay.example.org` y `192.0.2.10`: reemplazalos por los tuyos.

## Requisitos

### Servidor
- Ubuntu Server 26.04 LTS. Alcanza con 1 vCPU, 1 GB de RAM y 8 GB de disco.
- Una **IPv4 pública fija** con:
  - **salida al puerto 25 permitida** (muchos proveedores de nube la bloquean por defecto);
  - **PTR** (DNS inverso) apuntando al nombre del gateway;
  - una reputación limpia (verificar en https://check.spamhaus.org antes de empezar).
- Un nombre, por ejemplo `relay.example.org`, con su **registro A**.
- Puerto 80 accesible desde internet, para emitir y renovar el certificado.

### Contenedores LXC (Proxmox)
- Funciona en un contenedor unprivileged.
- Con Ubuntu 26.04 (systemd 259) hace falta **`nesting=1`**. Sin eso, la red y los servicios básicos no arrancan (error `243/CREDENTIALS`).
- AppArmor no puede cargar perfiles dentro del contenedor: `systemctl mask apparmor.service`.

## Dependencias

| Paquete | Para qué |
|---|---|
| `postfix` | MTA |
| `dovecot-core` | Autenticación SASL (no hacen falta `dovecot-imapd` ni `dovecot-pop3d`) |
| `opendkim`, `opendkim-tools` | Firma DKIM y generación de claves |
| `postfwd` | Políticas por cuenta (IP y límite) |
| `nftables` | Firewall |
| `certbot` | Certificado TLS |
| `whiptail` | Menú |
| `python3`, `python3-spf`, `python3-dnspython` | Backend y verificación de SPF/DNS |
| `pflogsumm` | Detalle en el resumen diario |
| `swaks` | Pruebas (opcional) |
| `fail2ban`, `python3-systemd` | Protección de SSH |
| `unattended-upgrades` | Parches de seguridad automáticos |
| `unbound`, `unbound-anchor` | Resolver propio para el filtro de spam (opcional, recomendado con Rspamd) |
| `rspamd` | Filtro de spam (opcional, ver [administracion.md](administracion.md#filtro-de-spam-opcional)) |
| `gettext` | Compilar las traducciones (`msgfmt`); se puede desinstalar después |

## Pasos

### 1. Sistema base
```
apt-get update && apt-get -y full-upgrade
apt-get -y install unattended-upgrades
cp config/apt/20auto-upgrades /etc/apt/apt.conf.d/
```

### 2. Paquetes
Al instalar Postfix, elegir «Internet Site» y como nombre el del gateway.
```
apt-get -y install --no-install-recommends postfix dovecot-core opendkim opendkim-tools postfwd \
  certbot pflogsumm swaks nftables whiptail python3-spf python3-dnspython \
  fail2ban python3-systemd gettext
echo relay.example.org > /etc/mailname
```

### 3. Certificado
```
certbot certonly --standalone --non-interactive --agree-tos --register-unsafely-without-email -d relay.example.org
install -d /etc/letsencrypt/renewal-hooks/deploy
install -m 755 config/certbot/reload-postfix.sh /etc/letsencrypt/renewal-hooks/deploy/
certbot renew --dry-run
```

### 4. Configuración de la instalación
```
install -d -m 700 /etc/asmrd
install -m 644 config/asmrd.conf.example /etc/asmrd/asmrd.conf
editor /etc/asmrd/asmrd.conf        # LANGUAGE, GW_HOST, GW_IP, REPORT_FROM, DMARC_RUA
```

### 5. Configuración de Postfix, Dovecot, OpenDKIM y postfwd
```
tools/apply-config.sh
```
Es el mismo script que usa la imagen de Docker. Aplica los archivos de `config/` con los valores de `asmrd.conf`:
- crea los directorios y las tablas vacías;
- aplica `config/postfix/main.cf.fragment` (reemplazando `@GW_HOST@`, `@MYDOMAIN@`, `@TLS_CERT@` y `@TLS_KEY@`) y `config/postfix/master.cf.fragment`, y desactiva el `smtp inet` original;
- instala `config/dovecot/dovecot.conf`, agrega `config/opendkim/opendkim.conf.fragment` a `/etc/opendkim.conf` y copia `config/postfwd/postfwd.default`;
- valida con `postfix check`, `doveconf -n` y `opendkim -n`.

La primera vez guarda una copia de cada archivo original con la extensión `.asmrd-orig`. Se puede volver a correr cuando cambie algo en `config/`.

### 6. Programas, traducciones y acceso de administración
```
install -m 750 src/asmrd-ctl /usr/local/sbin/
install -m 755 src/asmrd /usr/local/bin/
tools/i18n.sh install          # compila po/*.po en /usr/local/share/locale
cp config/logrotate/asmrd /etc/logrotate.d/

useradd -m -s /bin/bash -c "Administrador del gateway de correo" mailadmin && passwd -l mailadmin
install -d -m 700 -o mailadmin -g mailadmin /home/mailadmin/.ssh
install -m 600 -o mailadmin -g mailadmin /dev/null /home/mailadmin/.ssh/authorized_keys
install -m 440 config/sudoers/asmrd /etc/sudoers.d/asmrd && visudo -cf /etc/sudoers.d/asmrd
cp config/ssh/50-asmrd.conf config/ssh/10-endurecimiento.conf /etc/ssh/sshd_config.d/
sshd -t && systemctl reload ssh
```
Antes de recargar SSH, cargá tu clave pública en `/root/.ssh/authorized_keys`: el endurecimiento desactiva las contraseñas.

### 7. Primera generación y arranque
```
sed -i 's/^STARTUP=.*/STARTUP=1/' /etc/default/postfwd
systemctl enable --now postfwd nftables
asmrd-ctl regen          # genera passwd, tablas, postfwd.cf y nftables.conf, y los aplica
systemctl restart dovecot opendkim postfix
```

### 8. fail2ban
```
cp config/fail2ban/asmrd.local /etc/fail2ban/jail.d/   # agregar tus redes de administración en ignoreip
fail2ban-client -t && systemctl enable --now fail2ban && systemctl restart fail2ban
```

### 9. Resumen diario y vigilancia
```
cp config/cron/asmrd-watchdog /etc/cron.d/    # vigilancia de abuso cada 5 minutos (WATCHDOG y ALERT_TO en asmrd.conf)
cp config/cron/asmrd-report /etc/cron.d/     # opcional: resumen diario (cambiar el destinatario)
```
Monitoreo: ver [monitoreo.md](monitoreo.md). Para Zabbix hay un complemento opcional en `contrib/zabbix/`.

## Primer dominio y primera aplicación

```
asmrd-ctl domain-add example.org        # genera la clave DKIM y muestra los registros DNS
asmrd-ctl domain-check example.org      # repetir hasta que DKIM y SPF estén en ✅
asmrd-ctl app-add nextcloud-ejemplo --type nextcloud --ips 203.0.113.20 \
    --senders nextcloud@example.org --limit 200
asmrd-ctl test relay@example.org tu-cuenta@gmail.com
```
En el correo recibido, «Mostrar original» tiene que mostrar SPF, DKIM y DMARC en `PASS`.

## Verificación

```
systemctl is-active postfix dovecot opendkim postfwd nftables fail2ban
ss -ltnp | grep -E ':(25|587|10040) '     # 25 solo en 127.0.0.1
nft list ruleset
```
Pruebas con swaks desde una IP autorizada (no envían nada, cortan en RCPT):
```
swaks --quit-after RCPT -s relay.example.org -p 587 -tls -a PLAIN -au CUENTA -ap CONTRASEÑA -f remitente@example.org --to postmaster@example.org
```

## Migrar desde mailgw

Hasta diciembre de 2026, el asistente se llamaba *mailgw*: comandos `mailgw` y `mailgw-ctl` y rutas `/etc/mailgw`, `/etc/postfix/mailgw`, etc. Para pasar una instalación así a asmrd:

```
git clone https://github.com/gonetil/asmrd /opt/asmrd     # o actualizar la copia existente
cd /opt/asmrd
tools/i18n.sh compile                                      # si el servidor tiene gettext; si no, se usa build/ si existe
tools/migrate-from-mailgw.sh
```

El script:
- hace un backup de todo lo que toca (`/root/asmrd-migration-backup-*.tgz`);
- mueve el estado a `/etc/asmrd` y convierte los JSON al esquema nuevo (en inglés);
- conserva las mismas claves DKIM, así que no hay que tocar ningún DNS, y las mismas contraseñas;
- mueve el cron, el `sudoers`, el `ForceCommand` de SSH, el `logrotate`, fail2ban y, si está, el complemento de Zabbix. En ese caso conserva también las claves viejas `mailgw.*`, para que la plantilla ya importada y su historial sigan funcionando;
- deja alias con los nombres viejos (`mailgw`, `mailgw-ctl`, `mailgw-zabbix`);
- no borra nada: renombra los directorios viejos a `*.migrated-FECHA`. Borralos cuando confirmes que todo funciona.

Los backups de estado anteriores quedan en `/var/backups/asmrd/legacy-mailgw/`, con las rutas viejas: no se restauran con el procedimiento normal.

Si la migración falla a mitad de camino, se puede volver atrás con el backup:

```
tar -xzpf /root/asmrd-migration-backup-FECHA.tgz -C /
rm -rf /etc/asmrd
```

Después hay que reiniciar Postfix, Dovecot, OpenDKIM y postfwd. Lo más seguro es tener además un snapshot del servidor.

