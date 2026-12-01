#!/bin/sh
# Interactive controller; only runtime.sh is used before /home is mounted.
set -eu
SOURCE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=/opt/rm-ru
STATE=/run/rm-ru
LOCK=/run/rm-ru-control.lock
APP=/usr/bin/xochitl
CONF=/home/root/.config/remarkable/xochitl.conf
UNIT=/etc/systemd/system/remarkable-ru-suite.service
DROP=/etc/systemd/system/xochitl.service.d/90-remarkable-ru-suite.conf
LEGACY=/home/root/remarkable-ru-suite/persistent
BASE=4ab39bdf42503fe8d9e10a31a415b28b9aed6f25bd32788226c02ee23879fd13
MODE=${1:-}
case "$MODE" in
 --version) echo 'remarkable2-ru 0.1.0';exit 0;;
 --help|help|'') echo 'На планшете: sh install.sh check|install|confirm|status|uninstall';echo 'На компьютере: sh install-from-computer.sh [IP]';exit 0;;
esac
die(){ echo "$*" >&2;exit 1; }
hash(){ sha256sum "$1" | awk '{print $1}'; }
owned(){ [ -f "$1" ] && [ ! -L "$1" ] && [ -f "$2" ] && [ "$(hash "$1")" = "$(cat "$2")" ]; }
[ "$(id -u)" = 0 ] || die 'Выполните на планшете в SSH от root.'
case "$MODE" in install|check|confirm|uninstall|status|watchdog) ;; *)die 'install.sh check|install|confirm|status|uninstall';;esac
if [ "$MODE" != install ] && [ "$MODE" != check ] && [ -f "$ROOT/control.sh" ] && [ "$(readlink -f "$SOURCE")" != "$(readlink -f "$ROOT")" ];then exec sh "$ROOT/control.sh" "$@";fi
if [ "$MODE" = watchdog ];then
 TOKEN=${2:-missing};sleep 300
 while [ -f "$ROOT/test.token" ] && [ ! -f "$ROOT/confirmed" ];do
  [ "$(cat "$ROOT/test.token")" = "$TOKEN" ] || exit 0
  sh "$ROOT/control.sh" uninstall "$TOKEN" && exit 0
  sleep 2
 done
 exit 0
fi
if [ "$MODE" = status ];then
 sh "$ROOT/runtime.sh" status
 if [ -f "$ROOT/confirmed" ];then
  owned "$UNIT" "$ROOT/unit.sha256" && owned "$DROP" "$ROOT/drop.sha256" || die 'Файлы автозапуска изменены или отсутствуют.'
  echo 'Автозапуск включён.';systemctl is-active remarkable-ru-suite.service || true
 else echo 'Автозапуск не подтверждён.';fi
 exit 0
fi
mkdir "$LOCK" 2>/dev/null || die 'Другая операция уже выполняется.'
trap 'rmdir "$LOCK"' EXIT
trap 'exit 1' HUP INT TERM
root_ok(){ [ -f "$ROOT/owner" ] && [ "$(cat "$ROOT/owner")" = rm-ru-rootboot-v1 ] && [ ! -L "$ROOT" ] || die 'Чужой каталог /opt/rm-ru.'; }
remove_units(){
 for name in unit drop;do
  if [ "$name" = unit ];then f=$UNIT;else f=$DROP;fi
  if [ -e "$f" ] || [ -L "$f" ];then owned "$f" "$ROOT/$name.sha256" || die "Неизвестный файл службы: $f";fi
 done
 systemctl stop remarkable-ru-suite.service
 [ ! -f "$UNIT" ] || rm "$UNIT"
 [ ! -f "$DROP" ] || rm "$DROP"
 systemctl daemon-reload
}
case "$MODE" in
uninstall)
 root_ok
 if [ -n "${2:-}" ];then
  [ ! -f "$ROOT/confirmed" ] || exit 0
  [ -f "$ROOT/test.token" ] && [ "$(cat "$ROOT/test.token")" = "$2" ] || exit 0
 fi
 if [ -f "$ROOT/uninstalled" ] && [ ! -e "$STATE" ] && [ ! -e "$UNIT" ] && [ ! -e "$DROP" ];then echo 'Пакет уже отключён.';exit 0;fi
 # Validate ownership before stopping any service. Unconfirmed trials have no unit files.
 if [ -e "$UNIT" ] || [ -e "$DROP" ];then remove_units;fi
 systemctl stop xochitl
 sh "$ROOT/runtime.sh" remove
 if [ -f "$ROOT/fallback.languages" ] && [ -f "$CONF" ] && [ ! -L "$CONF" ];then
  awk -f "$ROOT/data/restore-languages.awk" "$ROOT/fallback.languages" "$CONF" > "$ROOT/config.restore"
  chmod 600 "$ROOT/config.restore";mv "$ROOT/config.restore" "$CONF"
 fi
 rm -f "$ROOT/confirmed"
 : > "$ROOT/uninstalled"
 systemctl start xochitl
 echo 'Штатный Xochitl и совместимые языковые настройки восстановлены; автозапуск отключён.'
 ;;
confirm)
 root_ok
 sh "$ROOT/runtime.sh" check
 systemctl is-active --quiet xochitl || die 'Xochitl не работает.'
 [ -d "$STATE" ] || die 'Сначала запустите пробную установку.'
 if [ -f "$ROOT/confirmed" ] && owned "$UNIT" "$ROOT/unit.sha256" && owned "$DROP" "$ROOT/drop.sha256";then echo 'Автозапуск уже включён.';exit 0;fi
 [ ! -e "$UNIT" ] && [ ! -L "$UNIT" ] && [ ! -e "$DROP" ] && [ ! -L "$DROP" ] || die 'Имена unit/drop-in заняты.'
 cat > "$ROOT/unit.new" <<'EOF'
# Managed by rm-ru-rootboot-v1
[Unit]
Description=reMarkable Russian interface and keyboard (root bootstrap)
DefaultDependencies=no
After=var-lib-uboot.mount
Before=xochitl.service shutdown.target
Conflicts=shutdown.target
RequiresMountsFor=/opt/rm-ru
[Service]
Type=oneshot
RemainAfterExit=yes
PrivateMounts=no
ExecStart=/bin/sh /opt/rm-ru/runtime.sh apply
TimeoutStartSec=90
EOF
 cat > "$ROOT/drop.new" <<'EOF'
# Managed by rm-ru-rootboot-v1
[Unit]
Wants=remarkable-ru-suite.service
After=remarkable-ru-suite.service
EOF
 hash "$ROOT/unit.new" > "$ROOT/unit.sha256"
 hash "$ROOT/drop.new" > "$ROOT/drop.sha256"
 TMPUNIT=$UNIT.rm-ru.$$
 TMPDROP=$DROP.rm-ru.$$
 [ ! -e "$TMPUNIT" ] && [ ! -L "$TMPUNIT" ] && [ ! -e "$TMPDROP" ] && [ ! -L "$TMPDROP" ] || die 'Заняты временные имена.'
 cleanup_confirm(){
  rc=$?;trap - EXIT HUP INT TERM
  if [ "$rc" != 0 ];then
   if owned "$DROP" "$ROOT/drop.sha256";then rm "$DROP";fi
   if owned "$UNIT" "$ROOT/unit.sha256";then rm "$UNIT";fi
   rm -f "$ROOT/confirmed";systemctl daemon-reload || true
  fi
  rm -f "$TMPUNIT" "$TMPDROP";rmdir "$LOCK";exit "$rc"
 }
 trap cleanup_confirm EXIT
 mkdir -p /etc/systemd/system/xochitl.service.d
 cp "$ROOT/unit.new" "$TMPUNIT";chmod 644 "$TMPUNIT";mv "$TMPUNIT" "$UNIT"
 cp "$ROOT/drop.new" "$TMPDROP";chmod 644 "$TMPDROP";mv "$TMPDROP" "$DROP"
 : > "$ROOT/confirmed"
 systemctl daemon-reload
 systemctl start remarkable-ru-suite.service
 echo 'Автозапуск без зависимости от /home включён. Теперь можно проверить перезагрузку.'
 ;;
check|install)
 [ "$(hash "$APP")" = "$BASE" ] || die 'Нужен штатный Xochitl после перезагрузки. Сначала снимите прежние временные подмены.'
 [ ! -e "$STATE" ] && [ ! -L "$STATE" ] || die 'Остался активный тест: сначала выполните uninstall.'
 [ -f "$CONF" ] && [ ! -L "$CONF" ] || die 'Настройки недоступны: /home ещё не готов.'
 awk '/^IMG_VERSION=/ {n++; if($0=="IMG_VERSION=\"3.29.1.0\"" || $0=="IMG_VERSION=3.29.1.0")ok++} END{exit !(n==1 && ok==1)}' /etc/os-release || die 'Требуется firmware 3.29.1.0.'
 [ "$(df -Pk / | awk 'END{print $4}')" -ge 5000 ] || die 'Недостаточно места на системном разделе.'
 [ ! -L /opt ] || die '/opt является ссылкой: перенос может снова зависеть от /home.'
 if [ -e /opt ];then
  [ -d /opt ] && [ "$(stat -c '%d' /opt)" = "$(stat -c '%d' /)" ] || die '/opt находится не на системном разделе.'
 fi
 for name in unit drop;do
  if [ "$name" = unit ];then f=$UNIT;else f=$DROP;fi
  if [ -e "$f" ] || [ -L "$f" ];then owned "$f" "$LEGACY/$name.sha256" || die "Неизвестный файл службы: $f";fi
 done
 cd "$SOURCE"
 while IFS= read -r line;do
  expected=${line%% *};file=${line#*  }
  case "$file" in data/*|keys_/*) ;; *)die 'Неверный манифест.';;esac
  case "$file" in *..*|*[!a-zA-Z0-9_./-]*)die 'Неверный путь.';;esac
  [ -f "$file" ] && [ ! -L "$file" ] && [ "$(hash "$file")" = "$expected" ] || die "Неверный файл: $file"
 done < "$SOURCE/data.sha256"
 if [ -e "$ROOT" ];then root_ok;fi
 if [ "$MODE" = check ];then echo 'Проверка пройдена. Полная программа на системный раздел копироваться не будет.';exit 0;fi
 systemctl is-active --quiet xochitl || die 'Перед пробной установкой интерфейс должен работать.'
 umask 077
 mkdir -p "$ROOT";chmod 700 "$ROOT"
 printf '%s\n' rm-ru-rootboot-v1 > "$ROOT/owner"
 if [ "$(readlink -f "$SOURCE")" != "$(readlink -f "$ROOT")" ];then
  cp "$SOURCE/runtime.sh" "$ROOT/runtime.sh.new"
  chmod 500 "$ROOT/runtime.sh.new";mv "$ROOT/runtime.sh.new" "$ROOT/runtime.sh"
  cp "$SOURCE/install.sh" "$ROOT/control.sh.new"
  chmod 500 "$ROOT/control.sh.new";mv "$ROOT/control.sh.new" "$ROOT/control.sh"
  cp "$SOURCE/data.sha256" "$ROOT/data.sha256"
  while IFS= read -r line;do
   file=${line#*  };mkdir -p "$ROOT/$(dirname "$file")";cp "$SOURCE/$file" "$ROOT/$file"
  done < "$SOURCE/data.sha256"
 fi
 chmod 500 "$ROOT/runtime.sh" "$ROOT/control.sh"
 # Keep only language fields; private account information is not copied to the root partition.
 awk '
  /^\[.*\]\r?$/ {section=$0;last="";next}
  /^[#;]/ {next}
  index($0,"=") {
   k=substr($0,1,index($0,"=")-1);gsub(/^[ \t]+|[ \t]+$/,"",k)
   if(tolower(k)!~/(language|locale)/)next
   v=substr($0,index($0,"=")+1);sub(/\r$/,"",v)
   if(v=="ru" || v=="ru_RU")v=(v=="ru"?"en":"en_US")
   if(section!=last){if(section!="")print section;last=section}
   print k "=" v
  }
 ' "$CONF" > "$ROOT/fallback.languages"
 chmod 600 "$ROOT/fallback.languages"
 # Replace only the old boot files whose hashes were recorded by the earlier installer.
 if [ -e "$UNIT" ] || [ -e "$DROP" ];then systemctl stop remarkable-ru-suite.service;fi
 if [ -f "$UNIT" ];then cp "$UNIT" "$ROOT/legacy.unit";rm "$UNIT";fi
 if [ -f "$DROP" ];then cp "$DROP" "$ROOT/legacy.drop";rm "$DROP";fi
 if [ -f "$LEGACY/enabled" ];then rm "$LEGACY/enabled";fi
 systemctl daemon-reload
 rm -f "$ROOT/confirmed" "$ROOT/uninstalled"
 TOKEN="$(date +%s).$$";printf '%s\n' "$TOKEN" > "$ROOT/test.token"
 cleanup_install(){
  rc=$?;trap - EXIT HUP INT TERM;rmdir "$LOCK"
  if [ "$rc" != 0 ];then
   echo "Установка остановлена: этап ${PHASE:-unknown}, код $rc. Выполняется откат." >&2
   sh "$ROOT/control.sh" uninstall || echo 'Автооткат не завершён; сохранено состояние /run/rm-ru.' >&2
  fi
  exit "$rc"
 }
 trap cleanup_install EXIT
 nohup sh "$ROOT/control.sh" watchdog "$TOKEN" > "$ROOT/watchdog.log" 2>&1 < /dev/null &
 PHASE=stop-interface
 systemctl stop xochitl
 PHASE=runtime-check
 sh "$ROOT/runtime.sh" check
 PHASE=runtime-apply
 sh "$ROOT/runtime.sh" apply
 PHASE=start-interface
 systemctl start xochitl
 echo 'Пробный пакет подключён. Через 5 минут без confirm — откат.'
 echo 'После проверки выполните: sh /opt/rm-ru/control.sh confirm'
 ;;
esac
