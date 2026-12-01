#!/bin/sh
# Run on a Mac/Linux computer. The device installer is install.sh.
set -eu
DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
HOST=${1:-10.11.99.1}
die(){ echo "$*" >&2;exit 1; }
case "$HOST" in -*|''|*[!a-zA-Z0-9._-]*)die 'Укажите IP-адрес или имя планшета, например 10.11.99.1.';;esac
[ ! -f /usr/bin/xochitl ] || die 'Этот файл запускается на компьютере. На планшете используйте: sh install.sh install'
for cmd in ssh scp mktemp;do command -v "$cmd" >/dev/null 2>&1 || die "Не найдена программа: $cmd";done
for f in install.sh runtime.sh data.sha256;do [ -f "$DIR/$f" ] || die "Нет файла пакета: $f";done
[ -d "$DIR/data" ] && [ -d "$DIR/keys_" ] || die 'Распакуйте полный архив перед запуском.'
ssh_work=$(mktemp -d "${TMPDIR:-/tmp}/remarkable2-ru.XXXXXX")
ssh_call(){ ssh -o ControlMaster=auto -o ControlPersist=600 -o "ControlPath=$ssh_work/socket" -o ConnectTimeout=15 "root@$HOST" "$@"; }
cleanup(){
 rc=$?;trap - EXIT HUP INT TERM
 ssh -o "ControlPath=$ssh_work/socket" -O exit "root@$HOST" >/dev/null 2>&1 || true
 rm -f "$ssh_work/socket";rmdir "$ssh_work" 2>/dev/null || true
 exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
echo 'reMarkable 2 RU — firmware 3.29.1.0'
echo 'Подключите планшет по USB и сохраните открытые заметки.'
echo 'Введите SSH-пароль планшета, если он будет запрошен. Пароль не сохраняется.'
# A confirmed and currently active installation is left untouched.
if ssh_call 'test -f /opt/rm-ru/confirmed && test "$(sha256sum /usr/bin/xochitl | awk '\''{print $1}'\'')" = a593cd0cdccacd68837d807bcd4275a8695d564d1377978e4b9dfb4a72fd78fe && systemctl is-active --quiet remarkable-ru-suite.service';then
 ssh_call 'sh /opt/rm-ru/control.sh status'
 echo 'Эта версия уже установлена и работает. Повторная установка не требуется.'
 exit 0
fi
ssh_call 'mkdir -p /home/root/remarkable2-ru'
# -O requests legacy SCP for BusyBox; older OpenSSH already uses that protocol.
SCP_MODE=-O
if scp -O 2>&1 | grep -qiE 'illegal option|invalid option|unknown option';then SCP_MODE=;fi
# Deliberate word splitting only for the fixed optional -O flag.
scp $SCP_MODE -r -o ControlMaster=auto -o ControlPersist=600 -o "ControlPath=$ssh_work/socket" \
 "$DIR/install.sh" "$DIR/runtime.sh" "$DIR/data.sha256" "$DIR/data" "$DIR/keys_" \
 "root@$HOST:/home/root/remarkable2-ru/"
ssh_call 'cd /home/root/remarkable2-ru && sh install.sh check && sh install.sh install'
echo ''
echo 'Проверьте на планшете русский интерфейс, клавиатуру и английскую раскладку.'
echo 'Есть 5 минут до автоматического отката неподтверждённого теста.'
echo '1 — Всё работает: подтвердить и включить автозапуск'
echo '2 — Откатить установку'
echo '3 — Пока не подтверждать (сработает таймер)'
if [ ! -t 0 ];then
 echo "Для подтверждения: ssh root@$HOST 'sh /opt/rm-ru/control.sh confirm'"
 exit 0
fi
printf 'Ваш выбор [1/2/3]: '
read -r answer || answer=3
case "$answer" in
 1) ssh_call 'sh /opt/rm-ru/control.sh confirm';echo 'Автозапуск включён. После сохранения работы можно перезагрузить планшет.';;
 2) ssh_call 'sh /opt/rm-ru/control.sh uninstall';;
 *) echo 'Подтверждение не выполнено. Если таймер не истёк, его ещё можно выполнить через SSH.';;
esac
