# Docker

Alternativa opcional a la [instalación en el servidor](instalacion.md). Las dos formas usan **los mismos archivos de `config/` y el mismo `asmrd.conf`**: el contenedor los aplica con `tools/apply-config.sh`, igual que en un servidor.

## Qué se levanta

| Servicio | Imagen | Para qué |
|---|---|---|
| `asmrd` | se construye desde `docker/Dockerfile` (Ubuntu 26.04) | Postfix, Dovecot (solo SASL), OpenDKIM, postfwd, rsyslog y cron, supervisados por supervisord. Incluye `asmrd-ctl`, el menú y las traducciones |
| `certbot` | `certbot/certbot` (perfil `certbot`) | Obtiene y renueva el certificado por el puerto 80 |

Los servicios de correo van **en un solo contenedor** a propósito:
- `asmrd-ctl` genera la configuración de los cuatro servicios y los recarga en cada cambio;
- si estuvieran en contenedores separados, el asistente necesitaría acceso al socket de Docker, lo que equivale a dar acceso de root sobre el servidor.

## Requisitos

- Lo mismo que para la instalación en servidor ([instalacion.md](instalacion.md#requisitos)):
  - IPv4 fija con salida al puerto 25;
  - PTR;
  - registro A;
  - puerto 80 para el certificado.
- Docker con el plugin `compose`.
- **El correo sale con la IP del servidor que corre Docker.** Si el servidor tiene varias IPs, la que se use para salir tiene que ser `GW_IP`, la que tiene el PTR y está en el SPF.

## Puesta en marcha

```
git clone … asmrd && cd asmrd
mkdir -p data/etc-asmrd
cp config/asmrd.conf.example data/etc-asmrd/asmrd.conf
editor data/etc-asmrd/asmrd.conf          # LANGUAGE, GW_HOST, GW_IP, REPORT_FROM, DMARC_RUA

# primer certificado (usa el puerto 80)
docker compose --profile certbot run --rm --entrypoint certbot certbot certonly --standalone \
    -d relay.example.org --non-interactive --agree-tos --register-unsafely-without-email

docker compose --profile certbot up -d --build
docker compose logs -f asmrd                # mail.log en vivo
```
Mientras no exista el certificado, el contenedor arranca con uno **autofirmado temporal**, así Postfix funciona y se puede probar. Las aplicaciones lo van a rechazar: hay que obtener el real.

## Administración

```
docker compose exec asmrd asmrd                       # menú
docker compose exec asmrd asmrd-ctl app-list        # cualquier comando de asmrd-ctl
docker compose exec asmrd asmrd-ctl domain-add example.org
```
Todo lo de [administracion.md](administracion.md) vale igual, anteponiendo `docker compose exec asmrd`.

Para dar a otras personas acceso solo al menú, sin acceso a Docker, se puede usar un usuario SSH en el servidor:
- con `ForceCommand` apuntando a un script que ejecute el menú;
- con un `sudo` limitado exactamente a ese script.

Tené en cuenta que pertenecer al grupo `docker` equivale a ser root.

## Datos

| En el servidor | En el contenedor | Contenido |
|---|---|---|
| `data/etc-asmrd/` | `/etc/asmrd` | `asmrd.conf` y el estado (cuentas y dominios) |
| `data/dkim/` | `/etc/opendkim/asmrd` | Claves DKIM: **lo más importante para respaldar** |
| `data/backups/` | `/var/backups/asmrd` | Backups del estado, uno antes de cada cambio |
| `data/log/` | `/var/log` | `mail.log` y `asmrd/audit.log` |
| `data/letsencrypt/` | `/etc/letsencrypt` | Certificado (lo escribe `certbot`; `asmrd` lo lee) |
| volumen `spool` | `/var/spool/postfix` | Cola de correo |

En cada arranque, el contenedor:
1. vuelve a aplicar `config/`;
2. regenera los archivos de Dovecot, Postfix, postfwd y OpenDKIM desde el estado.

Por eso no hace falta guardar nada más.

El filtro de spam (Rspamd) y el resolver propio (unbound) vienen en la imagen. Rspamd arranca si `SPAM_FILTER` es `monitor` o `enforce`, y unbound si `LOCAL_RESOLVER=yes`.

La vigilancia de abuso ya viene en el cron del contenedor (avisos a `ALERT_TO`). El resumen diario se activa poniendo los destinatarios en `REPORT_TO` en `asmrd.conf`.

## Diferencias con la instalación en servidor

| | Servidor | Docker |
|---|---|---|
| Servicios | systemd | supervisord (`asmrd-ctl` los recarga con `supervisorctl signal`) |
| Filtro del 587 por IP | Postfix (`clients.cidr`) + nftables | Solo Postfix (`clients.cidr`): rechaza al conectar, antes de AUTH. `FIREWALL=none` por defecto |
| SSH, fail2ban | En el servidor | Fuera del alcance del contenedor (son del servidor que corre Docker) |
| Certificado | certbot + hook que recarga Postfix | Contenedor `certbot`; Postfix se recarga todos los días por cron |
| Logs | rsyslog del sistema | rsyslog dentro del contenedor, en `data/log`, y en `docker compose logs` |

Los dos modos se distinguen solos: `asmrd-ctl` detecta si hay systemd. Se puede forzar con `SERVICE_MANAGER` y `FIREWALL` en `asmrd.conf`.

**Filtro por IP con Docker:** Docker conserva la IP de origen de las conexiones que llegan por el puerto publicado, así que `clients.cidr` ve la IP real de cada aplicación.
- Si además querés filtrar en el firewall del servidor, hay que hacerlo en la cadena `DOCKER-USER` de iptables o nftables: Docker no respeta las reglas comunes de `INPUT`.
- `asmrd-ctl` no gestiona ese firewall en modo Docker.

## Actualizar

```
git pull
docker compose --profile certbot up -d --build
```
El estado, las claves y la cola se conservan en `data/` y en el volumen `spool`.
