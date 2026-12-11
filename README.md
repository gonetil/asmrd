# ASMR — Application Simple Mail Relay

**asmrd** es un gateway de correo **saliente** para aplicaciones web (Nextcloud, Moodle, WordPress, CiviCRM, PeerTube, Zabbix…), basado en Postfix, con un asistente de administración pensado para personas sin experiencia en correo.

En lugar de que cada servidor de aplicación mande correo por su cuenta (sin DKIM, con SPF a medias, desde IPs sin reputación), todas envían por un único gateway que autentica, controla y firma.

## Características

- **Solo envío.** No recibe correo de internet y no es un relay abierto: el puerto 25 escucha solo en loopback.
- **Una cuenta por aplicación**, con:
  - las IPs desde las que puede enviar (desde otra IP se rechaza, aunque la contraseña sea correcta);
  - los remitentes permitidos (direcciones exactas o `@dominio`);
  - un límite de envíos por hora (cada destinatario cuenta como un envío);
  - estado activa o suspendida.
- **Envío por el 587** con STARTTLS y usuario y contraseña obligatorios.
- **DKIM** por dominio, con claves de 2048 bits. Si la firma no está disponible, el correo queda en espera: nunca sale sin firmar.
- **Verificación de DNS:** SPF, DKIM y DMARC, consultando directo a los DNS autoritativos. Indica exactamente qué registro cargar.
- **El 587 solo acepta conexiones de las IPs de las cuentas cargadas.** Postfix las rechaza al conectar, antes de la autenticación. En el servidor, además, se genera un firewall nftables.
- **Asistente:**
  - un menú (whiptail) para un usuario sin consola ni sudo general;
  - una línea de comandos para root.
- **Seguridad de los cambios:** cada cambio valida la configuración, hace un backup del estado y, si algo falla, vuelve atrás solo. Queda registrado quién hizo qué.
- **Configuración lista para copiar** para cada tipo de aplicación.
- **Protección contra abuso:**
  - rechazo de adjuntos peligrosos (ejecutables, scripts, documentos con macros…);
  - tope de destinatarios por mensaje;
  - una vigilancia que, si una cuenta acumula rebotes o rechazos en una hora, avisa o la suspende sola;
  - un filtro de spam opcional (Rspamd), en modo observación o rechazando los mensajes con puntaje alto.
- **Resumen diario** por correo: estado, envíos por cuenta, rebotes, rechazos, motivos y vencimiento del certificado.
- **Complemento opcional para Zabbix** ([`contrib/zabbix/`](contrib/zabbix/README.md)): una plantilla lista para importar, con su script de métricas.

## Cómo funciona

```
aplicación ──587 STARTTLS + usuario/contraseña──▶ Postfix
   nftables      ¿la IP de origen es de alguna cuenta?
   Dovecot SASL  ¿usuario y contraseña correctos?
   Postfix       ¿el remitente pertenece a la cuenta?  ¿la cuenta está suspendida?
   postfwd       ¿la IP es de ESTA cuenta?  ¿superó su límite por hora?
   OpenDKIM      firma
   ──▶ entrega directa al destino
```

El estado (cuentas y dominios) vive en archivos JSON en `/etc/asmrd`. `asmrd-ctl` genera a partir de ellos la configuración de Dovecot, Postfix, postfwd, OpenDKIM y nftables, la valida y la aplica.

## Nombres

El proyecto se llama **ASMR** (Application Simple Mail Relay). El repositorio, la imagen Docker, los comandos (`asmrd`, `asmrd-ctl`) y las rutas (`/etc/asmrd`, `/var/log/asmrd`…) se llaman **asmrd**.

Las instalaciones anteriores, de cuando el asistente se llamaba *mailgw*, se migran con `tools/migrate-from-mailgw.sh`. Ver [docs/instalacion.md](docs/instalacion.md#migrar-desde-mailgw).

## Estructura del repositorio

| Ruta | Contenido |
|---|---|
| `src/asmrd-ctl` | Backend (Python). Se instala en `/usr/local/sbin/` |
| `src/asmrd` | Menú (bash + whiptail). Se instala en `/usr/local/bin/` |
| `config/` | Configuración fija de cada componente, con valores de ejemplo |
| `contrib/zabbix/` | Complemento opcional: plantilla de Zabbix y script de métricas |
| `po/` | Traducciones: plantilla `asmrd.pot` y un `.po` por idioma |
| `tools/i18n.sh` | Mantenimiento de las traducciones (extraer, actualizar, compilar, instalar) |
| `tools/apply-config.sh` | Aplica `config/` con los valores de `asmrd.conf` (servidor y Docker) |
| `docker/`, `compose.yaml` | Imagen y servicios para la instalación con Docker |
| `docs/` | Documentación |

## Instalación

Hay dos formas, que usan los mismos archivos de configuración (`config/` y `asmrd.conf`):
- **en el servidor**, con los paquetes de Ubuntu: [docs/instalacion.md](docs/instalacion.md);
- **con Docker** (`compose.yaml`): [docs/docker.md](docs/docker.md).

## Instalación con un asistente de IA

Si le pedís a un asistente de IA (Claude Code, Codex, Gemini CLI…) que instale el gateway, va a encontrar instrucciones para él en [AGENTS.md](AGENTS.md): qué datos preguntarte, qué verificar, qué cuidar y cómo avisarte cuando esté listo. Por ejemplo: «Quiero correr este mail gateway en mi servidor. No uses Docker. Avisame cuando esté listo.»

## Documentación

- [Arquitectura](docs/arquitectura.md)
- [Instalación y dependencias](docs/instalacion.md)
- [Docker](docs/docker.md)
- [Administración](docs/administracion.md)
- [Problemas frecuentes](docs/problemas-frecuentes.md)
- [Monitoreo](docs/monitoreo.md)
- [Desarrollo](docs/desarrollo.md)

## Estado

En uso en producción en Ubuntu 26.04 LTS (Postfix 3.10, Dovecot 2.4). La instalación en servidor es manual, guiada por [docs/instalacion.md](docs/instalacion.md). Falta un script de instalación completa.

La interfaz, los mensajes y el resumen diario están disponibles en **inglés y castellano**. El idioma se elige en `/etc/asmrd/asmrd.conf` (`LANGUAGE`), con traducciones de GNU gettext en `po/`. Ver [desarrollo](docs/desarrollo.md#traducciones-gettext) para agregar un idioma.

## Licencia

Copyright (C) 2026 los autores de ASMR.

Este programa es software libre: podés redistribuirlo y modificarlo bajo los términos de la [Licencia Pública General de GNU](LICENSE), publicada por la Free Software Foundation, en su versión 3 o (a tu elección) cualquier versión posterior. Se distribuye con la esperanza de que sea útil, pero **sin ninguna garantía**. Ver el archivo `LICENSE`.
