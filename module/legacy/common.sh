#!/system/bin/sh
# Shared code. Sourced only by module scripts. All persistent state is private.
umask 077
RUNTIME=/data/adb/oneplus15_vrr
LOG="$MODDIR/vrrd.log"
MARK="$MODDIR/.mounted"
PATCH="$MODDIR/patched/refresh_rate_config.xml"
KEY=oplus_customize_screen_refresh_rate
JOURNAL="$RUNTIME/settings.state"
STOP="$RUNTIME/stop.request"
IDENTITY="$RUNTIME/daemon.identity"
LOCK="$RUNTIME/daemon.lock"
CAMERA_LIST=/data/adb/vrr_camera_pkgs
CAMERA_USED=/data/adb/vrr_camera_used
BOOT=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
case "$BOOT" in ""|*[!0-9a-f-]*) BOOT="" ;; esac

# No unbounded log; no package names or raw settings samples in normal logging.
say() {
  local n
  n=0
  [ ! -f "$LOG" ] || n=$(wc -c < "$LOG" 2>/dev/null) || n=0
  [ "${n:-0}" -lt 131072 ] || : > "$LOG"
  printf '[%s] %s: %s\n' "$(date '+%m-%d %H:%M:%S')" "${ROLE:-module}" "$*" >> "$LOG"
}
debug() { [ "$DEBUG" != 1 ] || say "$*"; }

# Defaults before loading trusted root-owned configuration. Never use config to
# override state/lock paths; only the named settings are supported.
load_config() {
  FORCE_ALL=1 DAEMON=1 ACTIVE_MODE=7 IDLE_MODE=1 IDLE_TIMEOUT=2 DEBOUNCE=0.5
  FAST_IDLE=0 FAST_IDLE_TIMEOUT=1.2
  KEEP_ACTIVE_PKGS="" WIN_OVERRIDE=camera CAMERA_165=1 CAMERA_PKGS=com.oplus.camera
  KEEP_ACTIVE_CAMERA=1 SCAN_CAMERA_PKGS=0 LEARN_CAMERA_USERS=0 DEBUG=0
  # Data-only configuration. Never execute shell fragments from an old module.
  local cf="${1:-$MODDIR/vrr.conf}" line key value seen='|'
  [ -f "$cf" ] && [ ! -L "$cf" ] && [ "$(wc -c < "$cf")" -le 16384 ] || return 1
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in ''|'#'*) continue ;; *=*) ;; *) return 1 ;; esac
    key=${line%%=*}; value=${line#*=}
    case "$seen" in *"|$key|"*) return 1 ;; esac
    seen="$seen$key|"
    case "$value" in \"*\") value=${value#\"}; value=${value%\"} ;; esac
    case "$value" in *[!A-Za-z0-9_.' '-]*) return 1 ;; esac
    case "$key" in
      FORCE_ALL) FORCE_ALL=$value ;;
      DAEMON) DAEMON=$value ;;
      ACTIVE_MODE) ACTIVE_MODE=$value ;;
      IDLE_MODE) IDLE_MODE=$value ;;
      IDLE_TIMEOUT) IDLE_TIMEOUT=$value ;;
      DEBOUNCE) DEBOUNCE=$value ;;
      FAST_IDLE) FAST_IDLE=$value ;;
      FAST_IDLE_TIMEOUT) FAST_IDLE_TIMEOUT=$value ;;
      KEEP_ACTIVE_PKGS) KEEP_ACTIVE_PKGS=$value ;;
      WIN_OVERRIDE) WIN_OVERRIDE=$value ;;
      CAMERA_165) CAMERA_165=$value ;;
      CAMERA_PKGS) CAMERA_PKGS=$value ;;
      KEEP_ACTIVE_CAMERA) KEEP_ACTIVE_CAMERA=$value ;;
      SCAN_CAMERA_PKGS) SCAN_CAMERA_PKGS=$value ;;
      LEARN_CAMERA_USERS) LEARN_CAMERA_USERS=$value ;;
      DEBUG) DEBUG=$value ;;
      *) return 1 ;;
    esac
  done < "$cf"
  case "$ACTIVE_MODE:$IDLE_MODE" in 7:1) ;; *) return 1 ;; esac
  for value in $CAMERA_PKGS $KEEP_ACTIVE_PKGS; do valid_pkg "$value" || return 1; done
  CAMERA_LIST=/data/adb/vrr_camera_pkgs CAMERA_USED=/data/adb/vrr_camera_used
  case "$ACTIVE_MODE:$IDLE_MODE" in 7:1) ;; *) return 1 ;; esac
  case "$WIN_OVERRIDE" in all|camera|off) ;; *) return 1 ;; esac
  for v in "$FORCE_ALL" "$DAEMON" "$FAST_IDLE" "$CAMERA_165" "$KEEP_ACTIVE_CAMERA" "$SCAN_CAMERA_PKGS" "$LEARN_CAMERA_USERS" "$DEBUG"; do
    case "$v" in 0|1) ;; *) return 1 ;; esac
  done
  # The fast experiment changes only local inactivity timing, never vendor guards.
  if [ "$FAST_IDLE" = 1 ]; then IDLE_TIMEOUT="$FAST_IDLE_TIMEOUT"; fi
  awk -v t="$IDLE_TIMEOUT" -v d="$DEBOUNCE" 'BEGIN {
    if (t !~ /^[0-9]+([.][0-9]+)?$/ || d !~ /^[0-9]+([.][0-9]+)?$/ ||
        t+0 < 1 || t+0 > 10 || d+0 < 0.1 || d+0 > 2) exit 1
  }'
}

runtime_init() {
  [ -n "$BOOT" ] || return 1
  [ ! -L "$RUNTIME" ] || return 1
  mkdir -p "$RUNTIME" || return 1
  [ -d "$RUNTIME" ] && [ "$(stat -c %u "$RUNTIME" 2>/dev/null)" = 0 ] || return 1
  chmod 0700 "$RUNTIME" || return 1
  [ ! -L "$LOCK" ] || return 1
  # Magisk and KernelSU boot scripts normally provide BusyBox. No lock means
  # no daemon and no setting changes, not a racy fallback.
  command -v flock >/dev/null 2>&1 || return 1
  command -v timeout >/dev/null 2>&1 || return 1
}

# Every writer of settings and the journal holds this descriptor for its
# entire lifetime. Never unlink the lock file: another process may hold it.
lock_try() { exec 9<>"$LOCK" || return 1; flock -n 0 <&9 || { exec 9>&-; return 1; }; }
lock_wait() {
  local i=0
  exec 9<>"$LOCK" || return 1
  while ! flock -n 0 <&9; do
    [ "$i" -lt "${1:-35}" ] || return 1
    i=$((i + 1))
    sleep 1
  done
}
lock_release() { flock -u 0 <&9 2>/dev/null; exec 9>&-; }

# Process identity is diagnostic only. Shutdown is cooperative under flock,
# so we never signal a PID loaded from disk (including v1.8 PID files).
proc_start() {
  local p="$1"
  case "$p" in ""|*[!0-9]*) return 1 ;; esac
  sed 's/^.*) //' "/proc/$p/stat" 2>/dev/null | awk '{ if ($20 ~ /^[0-9]+$/) print $20; else exit 1 }'
}
identity_write() {
  local start
  start=$(proc_start "$$") || return 1
  [ -n "$start" ] || return 1
  printf '%s\n%s\n%s\n' "$BOOT" "$$" "$start" > "$IDENTITY.tmp" &&
    mv -f "$IDENTITY.tmp" "$IDENTITY"
}
identity_valid() {
  local b p s rest now
  [ -r "$IDENTITY" ] || return 1
  { IFS= read -r b && IFS= read -r p && IFS= read -r s && ! IFS= read -r rest; } < "$IDENTITY" || return 1
  [ "$b" = "$BOOT" ] || return 1
  case "$p:$s" in *[!0-9:]*|:*|*:) return 1 ;; esac
  now=$(proc_start "$p") || return 1
  [ "$now" = "$s" ] || return 1
  tr '\000' '\n' < "/proc/$p/cmdline" 2>/dev/null | grep -Fxq "$MODDIR/vrrd.sh" || return 1
  printf '%s\n' "$p"
}

known_source() {
  case "$1" in
    /my_product/etc/refresh_rate_config.xml|/my_stock/etc/refresh_rate_config.xml|/product/etc/refresh_rate_config.xml|/system/etc/refresh_rate_config.xml|/vendor/etc/refresh_rate_config.xml) return 0 ;;
    *) return 1 ;;
  esac
}
same_file() {
  local a b
  a=$(stat -Lc '%d:%i' "$1" 2>/dev/null) || return 1
  b=$(stat -Lc '%d:%i' "$2" 2>/dev/null) || return 1
  [ -n "$a" ] && [ "$a" = "$b" ]
}
mounted_path() {
  local b p rest
  [ -r "$MARK" ] || return 1
  { IFS= read -r b && IFS= read -r p && ! IFS= read -r rest; } < "$MARK" || return 1
  [ -n "$BOOT" ] && [ "$b" = "$BOOT" ] && known_source "$p" || return 1
  [ -f "$PATCH" ] && same_file "$p" "$PATCH" || return 1
  awk -v p="$p" '$5 == p { found=1 } END { exit !found }' /proc/self/mountinfo || return 1
  printf '%s\n' "$p"
}
policy_available() {
  [ ! -e /data/system/refresh_rate_config.xml ] && [ ! -L /data/system/refresh_rate_config.xml ] && mounted_path >/dev/null
}
monotonic_s() {
  local up unused
  IFS=' ' read -r up unused < /proc/uptime || return 1
  up=${up%%.*}
  case "$up" in ""|*[!0-9]*) return 1 ;; esac
  printf '%s\n' "$up"
}
request_stop() {
  printf '%s\n' "$BOOT" > "$STOP.tmp.$$" && mv -f "$STOP.tmp.$$" "$STOP"
}
stop_requested() {
  [ -e "$STOP" ] || [ ! -f "${MODDIR%/*}/module.prop" ] || [ -e "${MODDIR%/*}/disable" ] || [ -e "${MODDIR%/*}/remove" ] || [ -e "$MODDIR/stop" ]
}
# Bounded calls: prevent SettingsProvider or service hangs from locking
# uninstall indefinitely. Never fall back to a different implicit Android user.
current_user() {
  local u
  u=$(timeout -k 1 3 cmd activity get-current-user 2>/dev/null) ||
    u=$(timeout -k 1 3 am get-current-user 2>/dev/null) || return 1
  case "$u" in ""|*[!0-9]*) return 1 ;; esac
  [ "${#u}" -le 8 ] || return 1
  printf '%s\n' "$u"
}
valid_value() {
  case "$1" in ABSENT) return 0 ;; ""|*[!0-9]*) return 1 ;; esac
  [ "${#1}" -le 10 ]
}
settings_call() {
  # Reads may fall back to the wrapper. Mutations use cmd exactly once;
  # a lost response must not trigger an unchecked duplicate write.
  if [ "$2" = get ]; then
    timeout -k 1 3 cmd settings --user "$1" "$2" secure "$KEY" 2>/dev/null ||
      timeout -k 1 3 settings --user "$1" "$2" secure "$KEY" 2>/dev/null
  else
    timeout -k 1 3 cmd settings --user "$1" "$2" secure "$KEY" ${3:+"$3"} 2>/dev/null
  fi
}
# Explicitly distinguish an absent row from a stored string "null". Values
# outside the OEM's decimal IDs are intentionally not modified.
read_setting() {
  local u="$1" v all count
  v=$(settings_call "$u" get) || return 1
  if [ "$v" = null ]; then
    all=$(timeout -k 1 3 cmd settings --user "$u" list secure 2>/dev/null) ||
      all=$(timeout -k 1 3 settings --user "$u" list secure 2>/dev/null) || return 1
    # Require plausible successful SettingsProvider listing, not an empty or
    # error-string response; a live Android secure table is nonempty.
    printf '%s\n' "$all" | grep -qE '^[A-Za-z0-9_.-]+=' || return 1
    count=$(printf '%s\n' "$all" | awk -v k="$KEY=" 'index($0,k)==1{n++} END{print n+0}')
    [ "$count" = 0 ] || return 1
    printf '%s\n' ABSENT
    return 0
  fi
  valid_value "$v" && [ "$v" != ABSENT ] || return 1
  printf '%s\n' "$v"
}
write_setting() {
  local u="$1" v="$2" got
  valid_value "$v" || return 1
  if [ "$v" = ABSENT ]; then settings_call "$u" delete >/dev/null || :; else settings_call "$u" put "$v" >/dev/null || :; fi
  got=$(read_setting "$u") || return 1
  [ "$got" = "$v" ]
}

# Atomic write-ahead journal fields: Android user, original value (ABSENT
# allowed), previously owned value, pending value (NONE for a verified write).
# A failed or interrupted put can then be recovered without overwriting a
# divergent value. No source/eval of journal content. Caller holds flock.
journal_write() {
  printf '%s\n%s\n%s\n%s\n' "$1" "$2" "$3" "$4" > "$JOURNAL.tmp" &&
    mv -f "$JOURNAL.tmp" "$JOURNAL"
}
journal_read() {
  local extra
  [ -f "$JOURNAL" ] && [ ! -L "$JOURNAL" ] && [ "$(stat -c %u "$JOURNAL" 2>/dev/null)" = 0 ] || return 1
  { IFS= read -r J_USER && IFS= read -r J_ORIG && IFS= read -r J_LAST &&
    IFS= read -r J_PENDING && ! IFS= read -r extra && [ -z "$extra" ]; } < "$JOURNAL" || return 1
  case "$J_USER" in ""|*[!0-9]*) return 1 ;; esac
  [ "${#J_USER}" -le 8 ] && valid_value "$J_ORIG" && valid_value "$J_LAST" || return 1
  [ "$J_PENDING" = NONE ] || valid_value "$J_PENDING"
}
journal_clear() { rm -f "$JOURNAL" "$JOURNAL.tmp"; }
# Return 0 when clean/relinquished, 1 when unavailable; leave journal on
# failure. Do not repair unknown/corrupt state by guessing a setting.
restore_owned() {
  local cur actual
  [ -e "$JOURNAL" ] || return 0
  journal_read || { say "invalid rollback journal; no setting changed"; return 1; }
  cur=$(read_setting "$J_USER") || { say "rollback read unavailable; journal retained"; return 1; }
  if [ "$cur" = "$J_ORIG" ]; then journal_clear; return $?; fi
  if [ "$cur" != "$J_LAST" ] && [ "$cur" != "$J_PENDING" ]; then
    say "setting changed externally; relinquishing ownership"
    journal_clear
    return $?
  fi
  # Preserve intent if rollback is interrupted.
  journal_write "$J_USER" "$J_ORIG" "$cur" "$J_ORIG" || return 1
  actual=$(read_setting "$J_USER") || return 1
  if [ "$actual" != "$cur" ]; then
    say "setting changed before rollback; relinquishing ownership"
    journal_clear
    return $?
  fi
  if write_setting "$J_USER" "$J_ORIG"; then
    journal_clear || return 1
    say "original setting restored (Android user $J_USER)"
    return 0
  fi
  say "rollback not verified; journal retained"
  return 1
}

# Return 0 only after readback matches, 1 on transient failure, 2 on external
# override. ORIGINAL must be captured before the first write for this user.
transition() {
  local user="$1" target="$2" cur original last pending actual
  cur=$(read_setting "$user") || return 1
  if [ -e "$JOURNAL" ]; then
    journal_read || return 1
    [ "$J_USER" = "$user" ] || return 1
    original="$J_ORIG" last="$J_LAST" pending="$J_PENDING"
    if [ "$cur" != "$last" ] && [ "$cur" != "$pending" ]; then
      say "setting changed externally; automatic switching paused"
      journal_clear || return 1
      return 2
    fi
  else
    # If the user changes the setting before our first write, do not claim it.
    [ "$cur" = "$ORIGINAL" ] || { say "setting changed externally; automatic switching paused"; return 2; }
    original="$ORIGINAL"
  fi
  if [ "$cur" = "$target" ]; then
    if [ -e "$JOURNAL" ]; then journal_write "$user" "$original" "$target" NONE || return 1; fi
    return 0
  fi
  # Sync the first ownership record before any settings mutation. Later
  # transitions use atomic rename; we do not flush the whole data filesystem
  # on every touch. Interrupted/unverified records are conservative.
  if [ ! -e "$JOURNAL" ]; then
    journal_write "$user" "$original" "$cur" "$target" || return 1
    # Use file+directory fsync where available; syncfs is a fallback.
    fsync "$JOURNAL" "$RUNTIME" 2>/dev/null || sync -f "$JOURNAL" 2>/dev/null ||
      { say "cannot persist rollback journal"; journal_clear; return 1; }
  else
    journal_write "$user" "$original" "$cur" "$target" || return 1
  fi
  # Check the same explicit user immediately before the write.
  actual=$(current_user) || return 1
  [ "$actual" = "$user" ] || return 1
  actual=$(read_setting "$user") || return 1
  if [ "$actual" != "$cur" ]; then
    say "setting changed before write; automatic switching paused"
    # If we already owned the previous state, the external update supersedes
    # it. Never overwrite the newly observed value.
    journal_clear || return 1
    return 2
  fi
  write_setting "$user" "$target" || return 1
  journal_write "$user" "$original" "$target" NONE
}

valid_pkg() {
  case "$1" in ""|android|*[!A-Za-z0-9_.]*|.*|*..*|*.) return 1 ;; esac
  [ "${#1}" -le 255 ] && case "$1" in *.*) return 0 ;; *) return 1 ;; esac
}
