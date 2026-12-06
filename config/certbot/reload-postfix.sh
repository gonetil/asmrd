#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# /etc/letsencrypt/renewal-hooks/deploy/reload-postfix.sh — recargar Postfix al renovar el certificado
systemctl reload postfix
