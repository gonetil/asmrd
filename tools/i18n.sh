#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Translation maintenance for ASMR / asmrd (GNU gettext). The gettext domain stays "mailgw". Requires the "gettext" package.
#   tools/i18n.sh pot            extract the strings from the code into po/mailgw.pot
#   tools/i18n.sh update         merge po/mailgw.pot into every po/LANG.po
#   tools/i18n.sh new LANG       start a new language (po/LANG.po)
#   tools/i18n.sh compile        compile po/*.po into build/locale/LANG/LC_MESSAGES/mailgw.mo
#   tools/i18n.sh install [DIR]  compile and install the .mo files (default DIR: /usr/local/share/locale)
#   tools/i18n.sh check          report untranslated or fuzzy strings
set -euo pipefail
export TZ=UTC   # no local timezone in the .pot headers
cd "$(dirname "$0")/.."
DOMAIN=mailgw
POT=po/$DOMAIN.pot
langs() { for f in po/*.po; do [ -e "$f" ] && basename "$f" .po; done; }

pot() {
  local tmp; tmp=$(mktemp -d)
  xgettext -L Python --from-code=UTF-8 --keyword=_ --add-comments=TRANSLATORS \
    -o "$tmp/py.pot" src/mailgw-ctl contrib/zabbix/build-template.py
  xgettext -L Shell --from-code=UTF-8 --keyword=t --flag=t:1:c-format --add-comments=TRANSLATORS \
    -o "$tmp/sh.pot" src/mailgw
  msgcat --use-first "$tmp/py.pot" "$tmp/sh.pot" | sed -e 's/charset=CHARSET/charset=UTF-8/' \
    -e 's/^"Project-Id-Version: PACKAGE VERSION/"Project-Id-Version: asmrd/' > "$POT"
  rm -rf "$tmp"
  echo "$POT: $(grep -c '^msgid ' "$POT") strings"
}

update() {
  for l in $(langs); do msgmerge --quiet --update --backup=none --no-fuzzy-matching "po/$l.po" "$POT"; msgattrib --no-obsolete -o "po/$l.po" "po/$l.po"; echo "po/$l.po updated"; done
}

new() {
  [ -n "${1:-}" ] || { echo "usage: $0 new LANG" >&2; exit 2; }
  [ -e "po/$1.po" ] && { echo "po/$1.po already exists" >&2; exit 1; }
  msginit --no-translator --locale="$1.UTF-8" -i "$POT" -o "po/$1.po"
}

compile() {
  for l in $(langs); do
    install -d "build/locale/$l/LC_MESSAGES"
    msgfmt --check -o "build/locale/$l/LC_MESSAGES/$DOMAIN.mo" "po/$l.po"
    echo "build/locale/$l/LC_MESSAGES/$DOMAIN.mo"
  done
}

install_mo() {
  local dir="${1:-/usr/local/share/locale}"
  compile >/dev/null
  for l in $(langs); do install -D -m 644 "build/locale/$l/LC_MESSAGES/$DOMAIN.mo" "$dir/$l/LC_MESSAGES/$DOMAIN.mo"; echo "$dir/$l/LC_MESSAGES/$DOMAIN.mo"; done
}

check() {
  for l in $(langs); do printf '%s: ' "$l"; msgfmt --check --statistics -o /dev/null "po/$l.po"; done
}

case "${1:-}" in
  pot) pot ;; update) update ;; new) new "${2:-}" ;; compile) compile ;; install) install_mo "${2:-}" ;; check) check ;;
  *) sed -n '3,9p' "$0"; exit 2 ;;
esac
