#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
# Generates the Zabbix 6.0 template (YAML) for asmrd (ASMR - Application Simple Mail Relay).
# Usage: build-template.py [--lang es] [--localedir build/locale] > template-asmrd.yaml
#   (tools/i18n.sh compile builds the .mo files into build/locale at the repository root)
# Deterministic UUIDs (uuid5 in v4 format) based on stable ids, not on the (translated) names:
# re-importing updates the template instead of duplicating it, whatever the language.
import argparse, gettext, os, sys, uuid

ap = argparse.ArgumentParser()
ap.add_argument("--lang", default="en")
ap.add_argument("--localedir", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build", "locale"))
args = ap.parse_args()
_ = gettext.translation("mailgw", args.localedir, languages=[args.lang], fallback=True).gettext

T = "Template ASMR"
NS = uuid.UUID("6f1c3c3e-5b0a-4c55-9a43-6d61696c6777")
# Zabbix requires UUIDv4: version/variant bits are forced on a uuid5 (still deterministic)
u = lambda s: uuid.UUID(bytes=uuid.uuid5(NS, s).bytes, version=4).hex


def q(s):
    return "'" + s.replace("'", "''") + "'"


items = []   # (key, name, extra_yaml_lines, triggers[(id, expr, name, prio, desc)])


def item(key, name, extra, triggers=()):
    items.append((key, name, extra, list(triggers)))


E = lambda k: f"/{T}/{k}"
GW = _("Mail gateway")

item("mailgw.queue", _("Mail: messages in queue"), ["delay: 1m", "history: 30d"], [
    ("queue50", f"min({E('mailgw.queue')},15m)>50", GW + ": " + _("more than 50 messages in queue for 15 min"), "WARNING",
     _("The queue is not emptying: destinations rejecting or delaying. Check with mailgw-ctl status.")),
    ("queue300", f"min({E('mailgw.queue')},15m)>300", GW + ": " + _("more than 300 messages in queue"), "HIGH",
     _("Possible mass sending or a serious delivery problem. Check mailgw-ctl status and suspend the account if it is spam.")),
    ("nodata", f"nodata({E('mailgw.queue')},15m)=1", GW + ": " + _("no data from the agent for 15 min"), "AVERAGE", ""),
])
item("mailgw.stats", _("Mail: statistics for the last hour (JSON)"),
     ["delay: 5m", "history: 1d", "trends: '0'", "value_type: TEXT"])
for k, n, trig in [
    ("sent", _("sent"), None),
    ("deferred", _("deferred"), (30, "WARNING", _("Many deferred messages: a destination is temporarily rejecting (blocklist? destination limit?)."))),
    ("bounced", _("bounced"), (30, "WARNING", _("Many bounces: nonexistent addresses or rejection due to reputation. Check mailgw-ctl log."))),
    ("rejected", _("rejected by the gateway"), (20, "WARNING", _("An application is misconfigured (sender, IP) or a compromised account is trying to send. Check mailgw-ctl status."))),
    ("authfail", _("authentication failures"), (10, "WARNING", _("Old password in some application, or password guessing attempts."))),
]:
    trs = []
    if trig:
        lim, prio, desc = trig
        trs.append((k, f"last({E('mailgw.' + k)})>{lim}",
                    GW + ": " + _("more than {n} {what} in the last hour").format(n=lim, what=n), prio, desc))
    item(f"mailgw.{k}", _("Mail: {what} (last hour)").format(what=n),
         ["type: DEPENDENT", "delay: '0'", "history: 30d",
          "preprocessing:", "  - type: JSONPATH", "    parameters:", f"      - $.{k}",
          "master_item:", "  key: mailgw.stats"], trs)
item("mailgw.cert.days", _("Mail: days until the certificate expires"), ["delay: 6h", "history: 30d", "units: d"], [
    ("cert15", f"last({E('mailgw.cert.days')})<15", GW + ": " + _("the certificate expires in less than 15 days"), "WARNING",
     _("certbot is not renewing. Try certbot renew --dry-run (it needs port 80).")),
    ("cert5", f"last({E('mailgw.cert.days')})<5", GW + ": " + _("the certificate expires in less than 5 days"), "HIGH", ""),
])
item("mailgw.rbl", _("Mail: blocklists (JSON)"), ["delay: 30m", "history: 7d", "trends: '0'", "value_type: TEXT"])
item("mailgw.rbl.listed", _("Mail: blocklists the IP is on"),
     ["type: DEPENDENT", "delay: '0'", "history: 30d",
      "preprocessing:", "  - type: JSONPATH", "    parameters:", "      - $.listed",
      "master_item:", "  key: mailgw.rbl"], [
    ("rbl", f"last({E('mailgw.rbl.listed')})>0", GW + ": " + _("the gateway IP is on a blocklist"), "HIGH",
     _("See which list in the last value of «Mail: blocklists (JSON)» and request removal. Check whether some account sent spam.")),
    ("rblerr", f"last({E('mailgw.rbl.listed')})<0", GW + ": " + _("blocklists could not be checked"), "INFO", ""),
])
for port, n in [(587, "submission 587"), (25, "Postfix local 25"), (10040, "postfwd 10040")]:
    item(f"net.tcp.listen[{port}]", _("Mail: listening on {what}").format(what=n), ["delay: 1m", "history: 7d"], [
        (f"listen{port}", f"max({E(f'net.tcp.listen[{port}]')},3m)=0", GW + ": " + _("not listening on {what}").format(what=n), "HIGH",
         _("Service down: systemctl status postfix postfwd"))])
for proc in ["opendkim", "dovecot"]:
    why = (_("mail stays on hold (it is never sent unsigned).") if proc == "opendkim"
           else _("no application can authenticate."))
    item(f"proc.num[{proc}]", _("Mail: {name} processes").format(name=proc), ["delay: 1m", "history: 7d"], [
        (f"proc-{proc}", f"max({E(f'proc.num[{proc}]')},3m)=0", GW + ": " + _("{name} is not running").format(name=proc), "HIGH",
         _("Without {name}, {consequence}").format(name=proc, consequence=why) + f" systemctl restart {proc}")])

DESCRIPTION = _("ASMR (Application Simple Mail Relay): outgoing mail gateway (Postfix + postfwd + OpenDKIM). See contrib/zabbix/README.md in the asmrd repository.")
out = ["zabbix_export:", "  version: '6.0'", "  groups:", f"    - uuid: {u('group')}", "      name: Templates/Applications",
       "  templates:", f"    - uuid: {u('template')}", f"      template: {q(T)}", f"      name: {q(T)}",
       f"      description: {q(DESCRIPTION)}",
       "      groups:", "        - name: Templates/Applications", "      items:"]
for key, name, extra, trs in items:
    out += [f"        - uuid: {u('item:' + key)}", f"          name: {q(name)}", f"          key: {q(key)}"]
    out += [f"          {l}" for l in extra]
    if trs:
        out.append("          triggers:")
        for tid, expr, tn, prio, desc in trs:
            out += [f"            - uuid: {u('trigger:' + tid)}", f"              expression: {q(expr)}",
                    f"              name: {q(tn)}", f"              priority: {prio}"]
            if desc:
                out.append(f"              description: {q(desc)}")
sys.stdout.write("\n".join(out) + "\n")
