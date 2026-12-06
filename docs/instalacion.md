# Instalación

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
| `bind9-dnsutils` | `dig` (consultas a listas negras) |
| `pflogsumm` | Detalle en el resumen diario |
| `swaks` | Pruebas (opcional) |
| `fail2ban`, `python3-systemd` | Protección de SSH |
| `unattended-upgrades` | Parches de seguridad automáticos |
| `zabbix-agent` | Monitoreo (opcional) |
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
  certbot pflogsumm swaks nftables whiptail bind9-dnsutils python3-spf python3-dnspython \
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

### 4. Directorios
```
install -d -m 755 /etc/postfix/mailgw
install -d -m 750 -o root -g dovecot /etc/dovecot/mailgw
install -d -m 750 -o root -g opendkim /etc/opendkim/mailgw /etc/opendkim/mailgw/keys
install -d -m 700 /etc/mailgw /etc/mailgw/apps /etc/mailgw/dominios /var/backups/mailgw
install -d -m 750 /var/log/mailgw
: > /etc/postfix/mailgw/sender_login; : > /etc/postfix/mailgw/sasl_access
install -m 640 -o root -g dovecot /dev/null /etc/dovecot/mailgw/passwd
install -m 640 -o root -g opendkim /dev/null /etc/opendkim/mailgw/KeyTable
install -m 640 -o root -g opendkim /dev/null /etc/opendkim/mailgw/SigningTable
```

### 5. Configuración de la instalación
```
install -m 644 config/mailgw.conf.example /etc/mailgw/mailgw.conf
editor /etc/mailgw/mailgw.conf        # LANGUAGE, GW_HOST, GW_IP, REPORT_FROM, DMARC_RUA, ZABBIX_SERVER
```

### 6. Dovecot (solo SASL)
```
cp -a /etc/dovecot/dovecot.conf /etc/dovecot/dovecot.conf.orig
install -m 644 config/dovecot/dovecot.conf /etc/dovecot/dovecot.conf
doveconf -n
```

### 7. OpenDKIM
```
cat config/opendkim/opendkim.conf.fragment >> /etc/opendkim.conf
usermod -aG opendkim postfix
opendkim -n
```

### 8. postfwd
```
cp config/postfwd/postfwd.default /etc/default/postfwd
```
El archivo de reglas lo genera el asistente en el paso 11.

### 9. Postfix
- Aplicar cada línea de `config/postfix/main.cf.fragment` con `postconf -e 'clave = valor'`, con tus valores.
- Editar `/etc/postfix/master.cf` según `config/postfix/master.cf.fragment`: comentar el `smtp inet` original y agregar el 25 en loopback y el `submission`.

```
postfix check
```

### 10. Programas, traducciones y acceso de administración
```
install -m 750 src/mailgw-ctl /usr/local/sbin/
install -m 755 src/mailgw /usr/local/bin/
tools/i18n.sh install          # compila po/*.po en /usr/local/share/locale
cp config/logrotate/mailgw /etc/logrotate.d/

useradd -m -s /bin/bash -c "Administrador del gateway de correo" mailadmin && passwd -l mailadmin
install -d -m 700 -o mailadmin -g mailadmin /home/mailadmin/.ssh
install -m 600 -o mailadmin -g mailadmin /dev/null /home/mailadmin/.ssh/authorized_keys
install -m 440 config/sudoers/mailgw /etc/sudoers.d/mailgw && visudo -cf /etc/sudoers.d/mailgw
cp config/ssh/50-mailgw.conf config/ssh/10-endurecimiento.conf /etc/ssh/sshd_config.d/
sshd -t && systemctl reload ssh
```
Antes de recargar SSH, cargá tu clave pública en `/root/.ssh/authorized_keys`: el endurecimiento desactiva las contraseñas.

### 11. Primera generación y arranque
```
sed -i 's/^STARTUP=.*/STARTUP=1/' /etc/default/postfwd
systemctl enable --now postfwd nftables
mailgw-ctl regen          # genera passwd, tablas, postfwd.cf y nftables.conf, y los aplica
systemctl restart dovecot opendkim postfix
```

### 12. fail2ban
```
cp config/fail2ban/mailgw.local /etc/fail2ban/jail.d/   # agregar tus redes de administración en ignoreip
fail2ban-client -t && systemctl enable --now fail2ban && systemctl restart fail2ban
```

### 13. Resumen diario y monitoreo (opcionales)
```
cp config/cron/mailgw-resumen /etc/cron.d/     # cambiar el destinatario
```
Monitoreo con Zabbix: ver [monitoreo.md](monitoreo.md).

## Primer dominio y primera aplicación

```
mailgw-ctl domain-add example.org        # genera la clave DKIM y muestra los registros DNS
mailgw-ctl domain-check example.org      # repetir hasta que DKIM y SPF estén en ✅
mailgw-ctl app-add nextcloud-ejemplo --type nextcloud --ips 203.0.113.20 \
    --senders nextcloud@example.org --limit 200
mailgw-ctl test relay@example.org tu-cuenta@gmail.com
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
