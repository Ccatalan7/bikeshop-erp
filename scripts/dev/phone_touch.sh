#!/bin/bash
# Drag and pinch on the Android phone connected by USB, for the gestures the
# stock `adb shell input` cannot make: a two-finger pinch, and a drag that
# pauses before lifting so the thing dragged does not coast.
#
#   phone_touch.sh drag X1 Y1 X2 Y2 [ms] [holdStartMs holdEndMs]
#   phone_touch.sh pinch CX CY D0 D1 [angleDeg] [ms]   # fingers D0 px apart -> D1 px apart
#   phone_touch.sh stickers     # bounds of the stickers in Instagram's story editor
#   phone_touch.sh tap REGEX    # tap the first node whose text, description or id matches
#   phone_touch.sh build        # compile only
#   phone_touch.sh clean        # remove the helper from the phone
#
# Coordinates are screen pixels (`adb shell wm size`). Read «El teléfono del
# dueño por adb» in docs/development/AGENT_MACOS_APP_CONTROL.md first: it has
# the measured slop of each gesture and the Instagram story procedure.
#
# Boundaries that must stay:
#   - It is the owner's personal phone. Touch only the app the task needs, and
#     stop as soon as the screen changes on its own: he is using it.
#   - Publishing, deleting or sending anything from it needs his word each
#     time, and so does every system permission prompt.
#   - Nothing is installed: the helper is one file in /data/local/tmp, and
#     `clean` removes it. Remove pushed images too when the job is done.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="$REPO_ROOT/.tmp/dev-tools/phone-touch"
SDK="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
ADB="${ADB:-$SDK/platform-tools/adb}"
REMOTE=/data/local/tmp/vb-touch.dex

build() {
  local src="$REPO_ROOT/scripts/dev/PhoneTouch.java"
  if [[ -f "$OUT/classes.dex" && "$OUT/classes.dex" -nt "$src" ]]; then return; fi
  local jar tools javac
  jar="$(ls -d "$SDK"/platforms/android-* | sort -V | tail -1)/android.jar"
  tools="$(ls -d "$SDK"/build-tools/* | sort -V | tail -1)"
  javac="/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/javac"
  [[ -x "$javac" ]] || javac="$(command -v javac)"
  mkdir -p "$OUT/classes"
  "$javac" --release 11 -cp "$jar" -d "$OUT/classes" "$src"
  JAVA_HOME="$(dirname "$(dirname "$javac")")" "$tools/d8" --min-api 26 --lib "$jar" \
    --output "$OUT" "$OUT/classes/PhoneTouch.class"
}

push() {
  build
  local here there
  here="$(wc -c < "$OUT/classes.dex" | tr -d ' ')"
  there="$("$ADB" shell "[ -f $REMOTE ] && wc -c < $REMOTE || echo 0" | tr -d ' \r')"
  [[ "$here" == "$there" ]] || "$ADB" push "$OUT/classes.dex" "$REMOTE" >/dev/null
}

case "${1:-}" in
  build) build; echo "$OUT/classes.dex" ;;
  clean) "$ADB" shell rm -f "$REMOTE" /sdcard/window_dump.xml ;;
  drag)
    [[ $# -ge 5 ]] || { echo "drag X1 Y1 X2 Y2 [ms] [holdStartMs holdEndMs]" >&2; exit 2; }
    push
    "$ADB" shell CLASSPATH="$REMOTE" app_process / PhoneTouch drag "$2" "$3" "$4" "$5" "${6:-700}" "${7:-120}" "${8:-250}"
    ;;
  pinch)
    [[ $# -ge 5 ]] || { echo "pinch CX CY D0 D1 [angleDeg] [ms]" >&2; exit 2; }
    push
    "$ADB" shell CLASSPATH="$REMOTE" app_process / PhoneTouch pinch "$2" "$3" "$4" "$5" "${6:-0}" "${7:-600}"
    ;;
  tap)
    # Never tap a remembered coordinate on the owner's phone: the screen may not
    # be the one expected (a tray that did not open, a prompt, him using it).
    # This reads the screen and taps only what it finds by name.
    [[ $# -ge 2 ]] || { echo "tap REGEX" >&2; exit 2; }
    found="$("$ADB" shell 'rm -f /sdcard/window_dump.xml; uiautomator dump /sdcard/window_dump.xml >/dev/null 2>&1; cat /sdcard/window_dump.xml 2>/dev/null' \
      | /usr/bin/python3 -c '
import html, re, sys
pattern = re.compile(sys.argv[1])
screen = sys.stdin.read()
if not screen.strip():
    sys.exit("no dump (a video on screen keeps the phone from going idle)")
for node in re.findall(r"<node[^>]*>", screen):
    get = lambda name: html.unescape(re.search(name + "=\"([^\"]*)\"", node).group(1))
    text, desc, rid = get("text"), get("content-desc"), get("resource-id").split("/")[-1]
    if pattern.search(text) or pattern.search(desc) or pattern.search(rid):
        x0, y0, x1, y1 = map(int, re.search(r"bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"", node).groups())
        print((x0 + x1) // 2, (y0 + y1) // 2, "|", text[:40], "|", desc[:50], "|", rid)
        break
else:
    sys.exit("not on screen: " + sys.argv[1])
' "$2")"
    echo "tap $found"
    read -r px py _ <<<"$found"
    "$ADB" shell input tap "$px" "$py"
    ;;
  stickers)
    # The story editor exposes each sticker as a node whose description starts
    # with «Sticker. Touch and hold to reposition»: its bounds are exact.
    "$ADB" shell 'rm -f /sdcard/window_dump.xml; uiautomator dump /sdcard/window_dump.xml >/dev/null 2>&1; cat /sdcard/window_dump.xml 2>/dev/null' \
      | /usr/bin/python3 -c '
import html, re, sys
nodes = re.findall(r"<node[^>]*content-desc=\"([^\"]*)\"[^>]*bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"", sys.stdin.read())
found = [(html.unescape(d), *map(int, b)) for d, *b in nodes if "Touch and hold to reposition" in d]
for i, (_, x0, y0, x1, y1) in enumerate(found, 1):
    print(f"sticker {i}: {x0},{y0} - {x1},{y1}  {x1 - x0}x{y1 - y0}  centre {(x0 + x1) / 2},{(y0 + y1) / 2}")
if not found:
    print("no stickers on screen (is the story editor open, with nothing animating?)", file=sys.stderr)
    sys.exit(1)
'
    ;;
  *) sed -n '2,13p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2; exit 2 ;;
esac
