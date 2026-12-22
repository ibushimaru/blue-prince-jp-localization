#!/bin/sh
set -eu
cd -- "$(dirname -- "$0")"
if ! command -v python3 >/dev/null; then
    msg="Python 3 が見つかりません。SteamOS のデスクトップモードで実行してください。"
    echo "$msg" >&2
    if command -v kdialog >/dev/null; then kdialog --error "$msg"
    elif command -v zenity >/dev/null; then zenity --error --text="$msg"; fi
    exit 1
fi
if [ ! -t 0 ] && [ "$#" -eq 0 ] && ! command -v kdialog >/dev/null && ! command -v zenity >/dev/null && command -v konsole >/dev/null; then
    exec konsole --noclose -e python3 -I -B "$PWD/vendor/steamdeck.py" --terminal
fi
exec python3 -I -B "$PWD/vendor/steamdeck.py" "$@"
