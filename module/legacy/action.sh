#!/system/bin/sh
# The framework reads the config at boot. Do not live-unmount a file whose
# display policy is already cached, or restart a daemon against another policy.
MODDIR=${0%/*}
. "${MODDIR%/*}/platform.sh" || exit 1
[ "$(u_route)" = legacy16 ] || { echo "Unsupported route for legacy16." >&2; exit 1; }
ROLE=action
. "$MODDIR/common.sh" || exit 1
load_config || { echo "Invalid vrr.conf; no change"; exit 1; }
echo "OnePlus15-165HZ-LTPO"
if [ "$SCAN_CAMERA_PKGS" = 1 ]; then sh "$MODDIR/scan_camera_pkgs.sh"; else echo "Camera scan disabled (privacy default)."; fi
if mounted_path >/dev/null; then echo "Current boot: verified module mount."; else echo "Current boot: module mount not verified."; fi
echo "Reboot to rebuild and validate the policy from stock XML."
echo "This action deliberately does not unmount live display policy."
