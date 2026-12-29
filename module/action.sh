#!/system/bin/sh
ROOT=${0%/*}
. "$ROOT/platform.sh" || exit 1
u_live "$ROOT" || { echo "Unified disabled, removing or competing module present."; exit 1; }
case "$(u_route)" in
 native17) exec sh "$ROOT/native/action.sh" ;;
 legacy16)
  u_pin16 "$ROOT/legacy" || { echo "OS16 firmware changed. No daemon. Reinstall after an OTA to enroll its XML."; exit 1; }
  exec sh "$ROOT/legacy/diag.sh" ;;
 *) echo "Unsupported firmware. No overlay or daemon."; exit 1 ;;
esac
