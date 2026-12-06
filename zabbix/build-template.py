#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
# Genera la plantilla de Zabbix 6.0 (YAML) para el gateway de correo mailgw.
# Uso: python3 build-template.py > template-mailgw-relay.yaml
# UUIDs deterministas (uuid5 con formato v4) para que reimportar actualice en lugar de duplicar.
import uuid, sys

T = "Template Mailgw Relay"
NS = uuid.UUID("6f1c3c3e-5b0a-4c55-9a43-6d61696c6777")
# Zabbix exige UUIDv4: se fuerzan los bits de versión/variante sobre un uuid5 (sigue siendo determinista)
u = lambda s: uuid.UUID(bytes=uuid.uuid5(NS, s).bytes, version=4).hex

def q(s):
    return "'" + s.replace("'", "''") + "'"

items = []   # (key, name, extra_yaml_lines, triggers[(expr, name, prio, desc)])
def item(key, name, extra, triggers=()):
    items.append((key, name, extra, list(triggers)))

E = lambda k: f"/{T}/{k}"

item("mailgw.queue", "Correo: mensajes en cola", ["delay: 1m", "history: 30d"], [
    (f"min({E('mailgw.queue')},15m)>50", "Gateway de correo: más de 50 mensajes en cola hace 15 min", "WARNING",
     "La cola no se vacía: destinos que rechazan o demoran. Revisar con mailgw-ctl status."),
    (f"min({E('mailgw.queue')},15m)>300", "Gateway de correo: más de 300 mensajes en cola", "HIGH",
     "Posible envío masivo o problema de entrega grave. Revisar mailgw-ctl status y suspender la cuenta si es spam."),
    (f"nodata({E('mailgw.queue')},15m)=1", "Gateway de correo: sin datos del agente hace 15 min", "AVERAGE", ""),
])
item("mailgw.stats", "Correo: estadísticas de la última hora (JSON)",
     ["delay: 5m", "history: 1d", "trends: '0'", "value_type: TEXT"])
for k, n, trig in [
    ("sent", "enviados", None),
    ("deferred", "demorados", (30, "WARNING", "Muchos envíos demorados: un destino rechaza temporalmente (¿lista negra? ¿límite del destino?).")),
    ("bounced", "rebotados", (30, "WARNING", "Muchos rebotes: direcciones inexistentes o rechazo por reputación. Revisar mailgw-ctl log.")),
    ("rejected", "rechazados por el gateway", (20, "WARNING", "Una aplicación está mal configurada (remitente, IP) o una cuenta comprometida intenta enviar. Revisar mailgw-ctl status.")),
    ("authfail", "fallas de autenticación", (10, "WARNING", "Contraseña vieja en alguna aplicación o intento de adivinar contraseñas.")),
]:
    trs = []
    if trig:
        lim, prio, desc = trig
        trs.append((f"last({E('mailgw.' + k)})>{lim}", f"Gateway de correo: más de {lim} {n} en la última hora", prio, desc))
    item(f"mailgw.{k}", f"Correo: {n} (última hora)",
         ["type: DEPENDENT", "delay: '0'", "history: 30d",
          "preprocessing:", "  - type: JSONPATH", "    parameters:", f"      - $.{k}",
          "master_item:", "  key: mailgw.stats"], trs)
item("mailgw.cert.days", "Correo: días hasta el vencimiento del certificado", ["delay: 6h", "history: 30d", "units: d"], [
    (f"last({E('mailgw.cert.days')})<15", "Gateway de correo: el certificado vence en menos de 15 días", "WARNING",
     "certbot no está renovando. Probar certbot renew --dry-run (necesita el puerto 80)."),
    (f"last({E('mailgw.cert.days')})<5", "Gateway de correo: el certificado vence en menos de 5 días", "HIGH", ""),
])
item("mailgw.rbl", "Correo: listas negras (JSON)", ["delay: 30m", "history: 7d", "trends: '0'", "value_type: TEXT"])
item("mailgw.rbl.listed", "Correo: listas negras donde figura la IP",
     ["type: DEPENDENT", "delay: '0'", "history: 30d",
      "preprocessing:", "  - type: JSONPATH", "    parameters:", "      - $.listed",
      "master_item:", "  key: mailgw.rbl"], [
    (f"last({E('mailgw.rbl.listed')})>0", "Gateway de correo: la IP del gateway está en una lista negra", "HIGH",
     "Ver qué lista en el último valor de «Correo: listas negras (JSON)» y pedir la baja. Revisar si alguna cuenta mandó spam."),
    (f"last({E('mailgw.rbl.listed')})<0", "Gateway de correo: no se pudo verificar listas negras", "INFO", ""),
])
for port, n in [(587, "submission 587"), (25, "Postfix local 25"), (10040, "postfwd 10040")]:
    item(f"net.tcp.listen[{port}]", f"Correo: escucha {n}", ["delay: 1m", "history: 7d"], [
        (f"max({E(f'net.tcp.listen[{port}]')},3m)=0", f"Gateway de correo: no escucha {n}", "HIGH",
         "Servicio caído: systemctl status postfix postfwd")])
for proc in ["opendkim", "dovecot"]:
    item(f"proc.num[{proc}]", f"Correo: procesos {proc}", ["delay: 1m", "history: 7d"], [
        (f"max({E(f'proc.num[{proc}]')},3m)=0", f"Gateway de correo: {proc} no está corriendo", "HIGH",
         f"Sin {proc} " + ("los correos quedan en espera (no salen sin firmar)." if proc == "opendkim" else "ninguna aplicación puede autenticarse.") +
         f" systemctl restart {proc}")])

out = ["zabbix_export:", "  version: '6.0'", "  groups:", f"    - uuid: {u('group')}", "      name: Templates/Applications",
       "  templates:", f"    - uuid: {u('template')}", f"      template: {q(T)}", f"      name: {q(T)}",
       f"      description: {q('Gateway de correo saliente mailgw (Postfix + postfwd + OpenDKIM). Ver docs/monitoreo.md.')}",
       "      groups:", "        - name: Templates/Applications", "      items:"]
for key, name, extra, trs in items:
    out += [f"        - uuid: {u('item:' + key)}", f"          name: {q(name)}", f"          key: {q(key)}"]
    out += [f"          {l}" for l in extra]
    if trs:
        out.append("          triggers:")
        for expr, tn, prio, desc in trs:
            out += [f"            - uuid: {u('trigger:' + tn)}", f"              expression: {q(expr)}",
                    f"              name: {q(tn)}", f"              priority: {prio}"]
            if desc:
                out.append(f"              description: {q(desc)}")
sys.stdout.write("\n".join(out) + "\n")
