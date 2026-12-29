#!/system/bin/sh
# Optional private scan; bounded history, no raw package dump on disk.
MODDIR=${0%/*}
. "${MODDIR%/*}/platform.sh" || exit 1
[ "$(u_route)" = legacy16 ] || { echo "Unsupported route for legacy16." >&2; exit 1; }
u_live "${MODDIR%/*}" || exit 1
u_pin16 "$MODDIR" || { echo "Legacy build changed; reinstall to enroll this Android 16 OTA." >&2; exit 1; }
ROLE=camera-scan
. "$MODDIR/common.sh" || exit 1
load_config && [ "$SCAN_CAMERA_PKGS" = 1 ] || { echo "camera permission scan disabled"; exit 0; }
runtime_init || exit 1
[ ! -L "$CAMERA_LIST" ] && [ ! -L "$RUNTIME/camera.lock" ] || exit 1
exec 8<>"$RUNTIME/camera.lock" || exit 1
flock -n 0 <&8 || exit 1
stop_requested && exit 1
TMP="$CAMERA_LIST.tmp.$$"
trap 'rm -f "$TMP"' EXIT HUP INT TERM
timeout -k 1 15 dumpsys package 2>/dev/null | awk '
  /^[ \t]*Package \[/ {
    pkg=$0; sub(/^.*Package \[/,"",pkg); sub(/\].*$/,"",pkg)
    next
  }
  /android[.]permission[.]CAMERA/ {
    if(pkg ~ /^[A-Za-z0-9_]+([.][A-Za-z0-9_]+)+$/ && length(pkg)<=255 && !(pkg in seen)){
      seen[pkg]=1; if(++n<=256)print pkg
    }
  }' | sort -u > "$TMP"
[ -s "$TMP" ] || { echo "camera scan empty; previous list kept"; exit 1; }
stop_requested && exit 1
chmod 0600 "$TMP" && mv -f "$TMP" "$CAMERA_LIST" || exit 1
echo "private camera package list updated"
