#!/system/bin/sh
MODDIR=${0%/*}
. "${MODDIR%/*}/platform.sh" || exit 1
[ "$(u_route)" = legacy16 ] || { echo "Unsupported route for legacy16." >&2; exit 1; }
u_live "${MODDIR%/*}" || exit 1
u_pin16 "$MODDIR" || { echo "Legacy build changed; reinstall to enroll this Android 16 OTA." >&2; exit 1; }
ROLE=vrrd
. "$MODDIR/common.sh" || exit 1
load_config && [ "$DAEMON" = 1 ] || exit 1
policy_available || exit 1
runtime_init || { say "private state/locking unavailable"; exit 1; }
lock_try || exit 0
stop_requested && exit 0
restore_owned || exit 1
identity_write || { say "process identity unavailable"; exit 1; }

cleanup() {
  trap '' TERM INT HUP
  restore_owned || say "rollback pending; retained for next service or uninstall"
  rm -f "$IDENTITY" "$IDENTITY.tmp"
  lock_release
  exit 0
}
trap cleanup TERM INT HUP

find_touch() {
  local d
  for d in /dev/input/event*; do
    stop_requested && return 1
    [ -e "$d" ] || continue
    if timeout -k 1 2 getevent -pl "$d" 2>/dev/null | grep -q ABS_MT_POSITION_X; then printf '%s\n' "$d"; return 0; fi
  done
  return 1
}
# Do not leave a reader behind after exit. All readers have a finite
# timeout; the daemon cooperatively stops even with no touchscreen input.
# This costs one idle wakeup per 10 s, not a tight poll or dumpsys loop.
wait_event() {
  timeout -k 1 "$1" getevent -c 1 "$DEV" >/dev/null 2>&1 9>&-
}
camera_in_use() {
  [ "$KEEP_ACTIVE_CAMERA" = 1 ] || return 1
  local clients c
  # Cache positive answers; avoid repeated dumpsys while held active.
  now=$(monotonic_s) || return 1
  [ "$now" -ge "$CAM_UNTIL" ] || return 0
  clients=$(timeout -k 1 3 dumpsys media.camera 2>/dev/null | grep -A6 "Active Camera Clients:" |
    grep -oE 'Client Package Name: [A-Za-z0-9_.]+' | sed 's/.*: //')
  [ -n "$clients" ] || return 1
  CAM_UNTIL=$((now + 10))
  debug "staying active: camera in use"
  if [ "$LEARN_CAMERA_USERS" = 1 ]; then
    # History is private, opt-in and capped; do not log client names.
    [ ! -L "$CAMERA_USED" ] || return 0
    touch "$CAMERA_USED" && chmod 0600 "$CAMERA_USED" || return 0
    for c in $clients; do
      valid_pkg "$c" || continue
      [ "$(wc -l < "$CAMERA_USED")" -lt 256 ] || break
      grep -Fxq "$c" "$CAMERA_USED" || printf '%s\n' "$c" >> "$CAMERA_USED"
    done
  fi
  return 0
}
keep_active_pkg() {
  [ -n "$KEEP_ACTIVE_PKGS" ] || return 1
  local cur p
  now=$(monotonic_s) || return 1
  [ "$now" -ge "$KEEP_UNTIL" ] || return 0
  cur=$(timeout -k 1 3 dumpsys window 2>/dev/null | grep -m1 'mCurrentFocus=' | tr ' ' '\n' | grep -m1 '/' | cut -d/ -f1)
  [ -n "$cur" ] || return 1
  for p in $KEEP_ACTIVE_PKGS; do
    if [ "$p" = "$cur" ]; then KEEP_UNTIL=$((now + 30)); debug "staying active: configured foreground app"; return 0; fi
  done
  return 1
}

USER_ID="" ORIGINAL="" state="" PAUSED=0 FAILURES=0 RETRY_AT=0
CAM_UNTIL=0 KEEP_UNTIL=0
select_user() {
  local u
  u=$(current_user) || return 1
  [ "$u" != "$USER_ID" ] || return 0
  if [ -n "$USER_ID" ]; then restore_owned || return 1; fi
  ORIGINAL=$(read_setting "$u") || return 1
  USER_ID="$u" state="" PAUSED=0 FAILURES=0 RETRY_AT=0
  CAM_UNTIL=0 KEEP_UNTIL=0
  return 0
}
# Update state only on confirmed settings success. A transient failure
# retries on a bounded exponential backoff; repeated failures suspend until
# reboot/user change, allowing conditional rollback rather than busy-looping.
set_state() {
  local desired="$1" target rc now delay
  [ "$PAUSED" = 0 ] || return 1
  [ "$desired" != "$state" ] || return 0
  now=$(monotonic_s) || return 1
  [ "$now" -ge "$RETRY_AT" ] || return 1
  if [ "$desired" = idle ] && { camera_in_use || keep_active_pkg; }; then return 1; fi
  stop_requested && return 1
  if ! policy_available; then say "policy mount no longer verified; stopping"; cleanup; fi
  case "$desired" in active) target="$ACTIVE_MODE" ;; idle) target="$IDLE_MODE" ;; *) return 1 ;; esac
  transition "$USER_ID" "$target"; rc=$?
  if [ "$rc" = 0 ]; then
    state="$desired" FAILURES=0 RETRY_AT=0
    debug "verified -> $state ($target)"
    return 0
  fi
  if [ "$rc" = 2 ]; then PAUSED=1; return 1; fi
  FAILURES=$((FAILURES + 1))
  case "$FAILURES" in 1) delay=1 ;; 2) delay=2 ;; 3) delay=4 ;; *)
    PAUSED=1; say "setting retry limit reached; switching suspended"
    restore_owned || :
    return 1 ;;
  esac
  RETRY_AT=$((now + delay))
  say "setting transition not verified; retry delayed"
  return 1
}
DEV=$(find_touch)
[ -n "$DEV" ] || { say "touchscreen not found"; cleanup; }
say "daemon running; idle threshold ${IDLE_TIMEOUT}s; fast experiment=$FAST_IDLE"
# Initial behavior matches the original active-at-start policy.
select_user && set_state active
desired=active
while :; do
  stop_requested && cleanup
  if ! select_user; then sleep 2; continue; fi
  if [ ! -e "$DEV" ]; then
    sleep 2
    NEW=$(find_touch)
    [ -n "$NEW" ] && DEV="$NEW"
    continue
  fi
  if [ "$PAUSED" = 1 ]; then
    sleep 10
    continue
  fi
  if [ "$desired" = idle ] && [ "$state" = idle ]; then
    if wait_event 10; then
      desired=active; set_state active; sleep "$DEBOUNCE"
    else
      rc=$?
      case "$rc" in 124|143) policy_available || cleanup ;; *) sleep 2 ;; esac
    fi
  else
    if wait_event "$IDLE_TIMEOUT"; then
      desired=active; set_state active; sleep "$DEBOUNCE"
    else
      # timeout returns 124 in GNU and modern Toybox, or 143 in BusyBox.
      # Do not mistake a failed getevent/open for a genuine inactivity interval.
      rc=$?
      case "$rc" in 124|143) desired=idle; set_state idle ;; *) sleep 1 ;; esac
    fi
  fi
done
