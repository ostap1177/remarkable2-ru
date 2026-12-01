#!/bin/sh
# macOS: double click this file after extracting the complete release archive.
DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
sh "$DIR/install-from-computer.sh" "$@"
rc=$?
printf '\nНажмите Enter, чтобы закрыть окно. '
read -r unused || true
exit "$rc"
