#!/bin/sh
set -eu
[ -f /opt/rm-ru/control.sh ] || { echo 'Установленный пакет не найден.';exit 0; }
exec sh /opt/rm-ru/control.sh uninstall
