#!/bin/sh
# EARLY BOOT: no /home paths, no configuration reads, no start/stop of Xochitl.
set -eu
ROOT=/opt/rm-ru
STATE=/run/rm-ru
LOCK=/run/rm-ru.lock
APP=/usr/bin/xochitl
TRANS=/usr/share/remarkable/xochitl/translations
BASE=4ab39bdf42503fe8d9e10a31a415b28b9aed6f25bd32788226c02ee23879fd13
RESULT=a593cd0cdccacd68837d807bcd4275a8695d564d1377978e4b9dfb4a72fd78fe
SIZE=23354920
MODE=${1:-}
die(){ echo "$*" >&2; exit 1; }
hash(){ sha256sum "$1" | awk '{print $1}'; }
inode(){ stat -c '%d:%i' "$1"; }
same(){ [ "$(inode "$1")" = "$(inode "$2")" ]; }
mounted(){ awk -v t="$1" '$5==t {yes=1} END {exit !yes}' /proc/self/mountinfo; }
[ "$(id -u)" = 0 ] || die 'Требуется root на планшете.'
case "$MODE" in apply|remove|check|status) ;; *) die 'runtime.sh apply|remove|check|status';; esac
verify(){
 awk '/^IMG_VERSION=/ {n++; if($0=="IMG_VERSION=\"3.29.1.0\"" || $0=="IMG_VERSION=3.29.1.0")ok++} END{exit !(n==1 && ok==1)}' /etc/os-release || die 'Другая прошивка: загрузочный патч пропущен.'
 cd "$ROOT"
 while IFS= read -r line; do
  expected=${line%% *};file=${line#*  }
  case "$file" in data/*|keys_/*) ;; *) die 'Неверный манифест.';; esac
  case "$file" in *..*|*[!a-zA-Z0-9_./-]*) die 'Неверный путь в манифесте.';; esac
  [ -f "$file" ] && [ ! -L "$file" ] && [ "$(hash "$file")" = "$expected" ] || die "Повреждён файл: $file"
 done < "$ROOT/data.sha256"
}
state_ok(){
 [ -d "$STATE" ] && [ ! -L "$STATE" ] && [ "$(stat -c '%u:%a' "$STATE")" = '0:700' ] || die 'Неверное состояние загрузочного пакета.'
 for f in app.before dir.before fr.before; do [ -f "$STATE/$f" ] && [ ! -L "$STATE/$f" ] || die "Нет состояния: $f"; done
}
check_layers(){
 if [ "$(inode "$APP")" != "$(cat "$STATE/app.before")" ]; then
  same "$APP" "$STATE/xochitl" && [ "$(hash "$APP")" = "$RESULT" ] || die 'На Xochitl чужой mount.'
 fi
 if [ "$(inode "$TRANS")" != "$(cat "$STATE/dir.before")" ]; then
  same "$TRANS" "$STATE/translations" || die 'На переводах чужой mount.'
 fi
}
remove_layers(){
 [ -e "$STATE" ] || return 0
 state_ok;check_layers
 if [ -f "$STATE/xochitl" ] && same "$APP" "$STATE/xochitl"; then umount "$APP"; fi
 if [ -d "$STATE/translations" ] && same "$TRANS" "$STATE/translations"; then umount "$TRANS"; fi
 [ "$(hash "$APP")" = "$BASE" ] && [ "$(inode "$APP")" = "$(cat "$STATE/app.before")" ] || die 'Исходный Xochitl не восстановлен.'
 [ "$(inode "$TRANS")" = "$(cat "$STATE/dir.before")" ] && [ "$(hash "$TRANS/reMarkable_fr.qm")" = "$(cat "$STATE/fr.before")" ] || die 'Исходные переводы не восстановлены.'
 for f in "$STATE/translations/"*; do [ ! -f "$f" ] || rm "$f"; done
 rmdir "$STATE/translations"
 rm -f "$STATE/xochitl" "$STATE/xochitl.new" "$STATE/app.before" "$STATE/dir.before" "$STATE/fr.before" "$STATE/dd.log"
 rmdir "$STATE"
}
if [ "$MODE" = status ]; then
 echo "Xochitl SHA-256: $(hash "$APP")"
 if [ -d "$STATE" ]; then
  state_ok;check_layers
  same "$APP" "$STATE/xochitl" && same "$TRANS" "$STATE/translations" || die 'Пакет подключён не полностью.'
  echo 'Русификация подключена из /run; загрузочные данные — на системном разделе.'
 else echo 'Загрузочный пакет не подключён.'; fi
 exit 0
fi
mkdir "$LOCK" 2>/dev/null || die 'Другая операция загрузочного пакета уже выполняется.'
trap 'rmdir "$LOCK"' EXIT
trap 'exit 1' HUP INT TERM
if [ "$MODE" = remove ]; then
 if systemctl is-active --quiet xochitl; then die 'Сначала остановите Xochitl через установщик.'; fi
 remove_layers;exit 0
fi
verify
if [ -d "$STATE" ]; then
 state_ok;check_layers
 same "$APP" "$STATE/xochitl" && same "$TRANS" "$STATE/translations" || die 'Неполное состояние.'
 echo 'Загрузочный пакет уже подключён.';exit 0
fi
[ ! -e "$STATE" ] && [ ! -L "$STATE" ] || die 'Занят путь состояния.'
[ "$(hash "$APP")" = "$BASE" ] || die 'Исходный Xochitl неизвестен: патч пропущен.'
mounted "$APP" && die 'На Xochitl уже есть другой mount.'
mounted "$TRANS" && die 'На переводах уже есть другой mount.'
mounted "$TRANS/reMarkable_fr.qm" && die 'Есть старая подмена французского.'
[ "$(df -Pk /run | awk 'END{print $4}')" -ge 40000 ] || die 'Недостаточно места в /run для временной копии.'
[ "$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)" -ge 50000 ] || die 'Недостаточно доступной памяти.'
if [ "$MODE" = check ]; then echo 'Загрузочные данные, firmware, исходный Xochitl и свободное место проверены.';exit 0;fi
if systemctl is-active --quiet xochitl; then die 'Нельзя подключать новый бинарник поверх работающего Xochitl.';fi
umask 077
mkdir "$STATE";chmod 700 "$STATE"
inode "$APP" > "$STATE/app.before"
inode "$TRANS" > "$STATE/dir.before"
hash "$TRANS/reMarkable_fr.qm" > "$STATE/fr.before"
mkdir "$STATE/translations"
cleanup(){
 rc=$?;trap - EXIT HUP INT TERM
 if [ "$rc" != 0 ]; then remove_layers || echo 'Нужна проверка состояния /run/rm-ru.' >&2;fi
 rmdir "$LOCK";exit "$rc"
}
trap cleanup EXIT
# Reconstruct by appending source spans and replacement bytes. This needs only
# basic dd if/bs/skip/count, not optional BusyBox seek/conv=notrunc support.
read_span(){
 pos=$1;left=$2
 head=$(((4096-pos%4096)%4096))
 if [ "$head" -gt "$left" ];then head=$left;fi
 if [ "$head" -gt 0 ];then
  if ! dd if="$APP" bs=1 skip="$pos" count="$head" 2> "$STATE/dd.log";then cat "$STATE/dd.log" >&2;die 'Не удалось прочитать начальный фрагмент Xochitl.';fi
  pos=$((pos+head));left=$((left-head))
 fi
 blocks=$((left/4096))
 if [ "$blocks" -gt 0 ];then
  if ! dd if="$APP" bs=4096 skip="$((pos/4096))" count="$blocks" 2> "$STATE/dd.log";then cat "$STATE/dd.log" >&2;die 'Не удалось прочитать блоки Xochitl.';fi
  pos=$((pos+blocks*4096));left=$((left-blocks*4096))
 fi
 if [ "$left" -gt 0 ];then
  if ! dd if="$APP" bs=1 skip="$pos" count="$left" 2> "$STATE/dd.log";then cat "$STATE/dd.log" >&2;die 'Не удалось прочитать последний фрагмент Xochitl.';fi
 fi
 return 0
}
build_candidate(){
 cursor=0
 while read -r offset length file extra;do
  case "$offset:$length" in *[!0-9:]*|:*)die 'Неверный диапазон патча.';;esac
  [ "$length" -gt 0 ] && [ "$offset" -ge "$cursor" ] && [ "$((offset+length))" -le "$SIZE" ] || die 'Неверный порядок или границы патча.'
  case "$file" in data/patches/*.bin) ;; *)die 'Неверный путь патча.';;esac
  [ "$(wc -c < "$ROOT/$file")" -eq "$length" ] || die 'Неверный размер патча.'
  read_span "$cursor" "$((offset-cursor))"
  cat "$ROOT/$file"
  cursor=$((offset+length))
 done < "$ROOT/data/patch-map.txt"
 read_span "$cursor" "$((SIZE-cursor))"
}
echo 'Подготавливается временная копия Xochitl.'
build_candidate > "$STATE/xochitl.new"
rm -f "$STATE/dd.log"
[ "$(hash "$STATE/xochitl.new")" = "$RESULT" ] || die 'Результат сборки Xochitl не совпал.'
chmod 500 "$STATE/xochitl.new";mv "$STATE/xochitl.new" "$STATE/xochitl"
for f in "$TRANS/"*; do
 [ -f "$f" ] && [ ! -L "$f" ] || die 'Неожиданный объект в каталоге переводов.'
 cp "$f" "$STATE/translations/"
done
[ ! -e "$STATE/translations/reMarkable_ru.qm" ] || die 'Русский QM уже существовал.'
cp "$ROOT/data/reMarkable_ru.qm" "$STATE/translations/reMarkable_ru.qm"
mount --bind "$STATE/translations" "$TRANS"
same "$TRANS" "$STATE/translations" || die 'Проверка каталога переводов не пройдена.'
mount --bind "$STATE/xochitl" "$APP"
same "$APP" "$STATE/xochitl" && [ "$(hash "$APP")" = "$RESULT" ] || die 'Проверка Xochitl не пройдена.'
echo 'Русский интерфейс, почерк и клавиатура подключены без зависимости от /home.'
