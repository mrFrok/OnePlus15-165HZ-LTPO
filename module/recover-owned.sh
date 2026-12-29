#!/system/bin/sh
# One-shot OTA migration only; guarded compare-and-restore, never a daemon.
ROOT=${0%/*}
. "$ROOT/platform.sh" || exit 1
case "$(u_route)" in legacy16|native17) ;; *) exit 1 ;; esac
u_conflicts_clear && [ "$(u_oneline "$ROOT/.legacy-owner")" = owned-v1 ] || exit 1
u_regular /data/adb/oneplus15_vrr/settings.state || exit 0
MODDIR="$ROOT/legacy"; ROLE=migration; . "$MODDIR/common.sh" || exit 1
runtime_init || exit 1
i=0
while [ "$(getprop sys.boot_completed)" != 1 ] && [ "$i" -lt 60 ]; do sleep 2; i=$((i+1)); done
[ "$(getprop sys.boot_completed)" = 1 ] || { say "rollback deferred; provider not ready"; exit 1; }
lock_try || { say "rollback journal busy; retained"; exit 1; }
rc=0
restore_owned || rc=1
lock_release
exit "$rc"
