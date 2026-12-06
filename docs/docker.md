# Docker

Alternativa opcional a la [instalación en el servidor](instalacion.md). Las dos formas usan **los mismos archivos de `config/` y el mismo `mailgw.conf`**: el contenedor los aplica con `tools/apply-config.sh`, igual que en un servidor.

## Qué se levanta

| Servicio | Imagen | Para qué |
|---|---|---|
| `mailgw` | se construye desde `docker/Dockerfile` (Ubuntu 26.04) | Postfix, Dovecot (solo SASL), OpenDKIM, postfwd, rsyslog, cron y, opcionalmente, el agente de Zabbix, supervisados por supervisord. Incluye `mailgw-ctl`, el menú y las traducciones |
| `certbot` | `certbot/certbot` (perfil `certbot`) | Obtiene y renueva el certificado por el puerto 80 |

Los servicios de correo van **en un solo contenedor** a propósito:
- `mailgw-ctl` genera la configuración de los cuatro servicios y los recarga en cada cambio;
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
git clone … mailgw && cd mailgw
mkdir -p data/etc-mailgw
cp config/mailgw.conf.example data/etc-mailgw/mailgw.conf
editor data/etc-mailgw/mailgw.conf          # LANGUAGE, GW_HOST, GW_IP, REPORT_FROM, DMARC_RUA

# primer certificado (usa el puerto 80)
docker compose --profile certbot run --rm --entrypoint certbot certbot certonly --standalone \
    -d relay.example.org --non-interactive --agree-tos --register-unsafely-without-email

docker compose --profile certbot up -d --build
docker compose logs -f mailgw                # mail.log en vivo
```
Mientras no exista el certificado, el contenedor arranca con uno **autofirmado temporal**, así Postfix funciona y se puede probar. Las aplicaciones lo van a rechazar: hay que obtener el real.

## Administración

```
docker compose exec mailgw mailgw                     # menú
docker compose exec mailgw mailgw-ctl app-list        # cualquier comando de mailgw-ctl
docker compose exec mailgw mailgw-ctl domain-add example.org
```
Todo lo de [administracion.md](administracion.md) vale igual, anteponiendo `docker compose exec mailgw`.

Para dar a otras personas acceso solo al menú, sin acceso a Docker, se puede usar un usuario SSH en el servidor:
- con `ForceCommand` apuntando a un script que ejecute el menú;
- con un `sudo` limitado exactamente a ese script.

Tené en cuenta que pertenecer al grupo `docker` equivale a ser root.

## Datos

| En el servidor | En el contenedor | Contenido |
|---|---|---|
| `data/etc-mailgw/` | `/etc/mailgw` | `mailgw.conf` y el estado (cuentas y dominios) |
| `data/dkim/` | `/etc/opendkim/mailgw` | Claves DKIM: **lo más importante para respaldar** |
| `data/backups/` | `/var/backups/mailgw` | Backups del estado, uno antes de cada cambio |
| `data/log/` | `/var/log` | `mail.log` y `mailgw/audit.log` |
| `data/letsencrypt/` | `/etc/letsencrypt` | Certificado (lo escribe `certbot`; `mailgw` lo lee) |
| volumen `spool` | `/var/spool/postfix` | Cola de correo |

En cada arranque, el contenedor:
1. vuelve a aplicar `config/`;
2. regenera los archivos de Dovecot, Postfix, postfwd y OpenDKIM desde el estado.

Por eso no hace falta guardar nada más.

## Diferencias con la instalación en servidor

| | Servidor | Docker |
|---|---|---|
| Servicios | systemd | supervisord (`mailgw-ctl` los recarga con `supervisorctl signal`) |
| Filtro del 587 por IP | Postfix (`clients.cidr`) + nftables | Solo Postfix (`clients.cidr`): rechaza al conectar, antes de AUTH. `FIREWALL=none` por defecto |
| SSH, fail2ban | En el servidor | Fuera del alcance del contenedor (son del servidor que corre Docker) |
| Certificado | certbot + hook que recarga Postfix | Contenedor `certbot`; Postfix se recarga todos los días por cron |
| Logs | rsyslog del sistema | rsyslog dentro del contenedor, en `data/log`, y en `docker compose logs` |

Los dos modos se distinguen solos: `mailgw-ctl` detecta si hay systemd. Se puede forzar con `SERVICE_MANAGER` y `FIREWALL` en `mailgw.conf`.

**Filtro por IP con Docker:** Docker conserva la IP de origen de las conexiones que llegan por el puerto publicado, así que `clients.cidr` ve la IP real de cada aplicación.
- Si además querés filtrar en el firewall del servidor, hay que hacerlo en la cadena `DOCKER-USER` de iptables o nftables: Docker no respeta las reglas comunes de `INPUT`.
- `mailgw-ctl` no gestiona ese firewall en modo Docker.

## Zabbix

1. Poner `ZABBIX_SERVER=IP` en `mailgw.conf`.
2. Levantar con el puerto del agente publicado:
   ```
   docker compose -f compose.yaml -f compose.zabbix.yaml --profile certbot up -d
   ```

El agente corre dentro del mismo contenedor, porque necesita leer `mail.log` y la cola. Se usa la misma plantilla que en servidor (ver [monitoreo.md](monitoreo.md)).

## Actualizar

```
git pull
docker compose --profile certbot up -d --build
```
El estado, las claves y la cola se conservan en `data/` y en el volumen `spool`.
