#!/usr/bin/env bash
set -euo pipefail
previous=$1
apk=$2
package=br.app.orbita.orbita
activity="$package/.MainActivity"

tap_matching_text() {
  local label=$1
  adb shell uiautomator dump /sdcard/orbita-window.xml >/dev/null
  adb pull /sdcard/orbita-window.xml window.xml >/dev/null
  local center
  center=$(python3 - "$label" <<'PY'
import re
import sys
from xml.etree import ElementTree

match = sys.argv[1]
for node in ElementTree.parse('window.xml').iter('node'):
    if match in [node.get('text'), node.get('content-desc')]:
        left, top, right, bottom = map(int, re.findall(r'\d+', node.get('bounds')))
        print((left + right) // 2, (top + bottom) // 2)
        break
else:
    raise SystemExit(f'Elemento não encontrado: {match}')
PY
)
  # shellcheck disable=SC2086
  adb shell input tap $center
}

open_app() {
  adb shell am start -W -n "$activity"
  sleep 4
  adb shell pidof "$package" >/dev/null
}

adb install "$previous"
open_app
tap_matching_text 'Experimentar com dados de exemplo'
sleep 3
adb shell am force-stop "$package"
adb install -r "$apk"
open_app
adb shell uiautomator dump /sdcard/orbita-window.xml >/dev/null
adb pull /sdcard/orbita-window.xml window.xml >/dev/null
grep -F 'Progresso do dia' window.xml >/dev/null
rm window.xml
