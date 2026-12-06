#!/bin/sh
# /etc/letsencrypt/renewal-hooks/deploy/reload-postfix.sh — recargar Postfix al renovar el certificado
systemctl reload postfix
