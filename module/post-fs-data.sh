#!/system/bin/sh
ROOT=${0%/*}
. "$ROOT/platform.sh" || exit 0
u_live "$ROOT" || exit 0
case "$(u_route)" in
 native17) exec sh "$ROOT/native/post-fs-data.sh" ;;
 legacy16) u_pin16 "$ROOT/legacy" && exec sh "$ROOT/legacy/post-fs-data.sh"; echo "Legacy build pin mismatch; stock unchanged." >&2 ;;
 *) echo "Unsupported build. No display patch or fallback." >&2 ;;
esac
exit 0
