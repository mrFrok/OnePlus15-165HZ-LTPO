#!/system/bin/sh
# Read-only capability gates (except the private booted-display observation).
# No Android release number, model string, app policy ID or sysfs minimum is
# evidence by itself that the internal panel implements a 165-Hz timing.
# Exact component reference: stock AA601 overlay FDT index 0, CPH2747 .301:
# 165/55/33/15/11/5/1 mapping; original base/HPWM commands exist.
CAP_FDT_SHA=b2bbf3fff79a340f393d39dd548507750ed13416ef256e0f026ab6e93f9f8b4f
CAP_FDT_LEN=1502177
# .201 selected DTBO independently decoded: all AA601 panel/timing and
# supply properties identical .301; GPIO targeting/fixups unchanged.
CAP_FDT201_SHA=216fd83079f36c4db81602c97a1ab25f9bc76b294cd99b876268817d32525edf
CAP_FDT201_LEN=1502102
# .201: 99 ADFR/PWM/min-fps functions and verified direct dependencies
# match .301; remaining known display changes are reset/atomic validation and
# command-queue flags. Both reviewed native component sets qualify.
CAP_DRIVER201_SHA=8c1589700eecfcb04d901b2287ee9e52f14b634736dcdacabfdd681b1f2c3212
CAP_OBSERVATION="$MODDIR/.display-capability"

cap_panel() {
  # Only known OEM panel-family tokens; do not infer one from a list of
  # possible panel DT nodes, and never print the complete boot command line.
  local panels
  panels=$({
    cat /proc/cmdline 2>/dev/null
    [ ! -r /proc/bootconfig ] || cat /proc/bootconfig 2>/dev/null
  } | LC_ALL=C awk '
    {s=$0;while(match(s,/(AA601|AD296|AC180)/)){
      p=substr(s,RSTART,RLENGTH);before=substr(s,RSTART-1,1);after=substr(s,RSTART+RLENGTH,1)
      if((RSTART==1||before!~/[A-Za-z0-9]/)&&after!~/[A-Za-z0-9]/)seen[p]=1
      s=substr(s,RSTART+RLENGTH)
    }}END{for(p in seen){n++;name=p}if(n==1)print name;else exit 1}') || return 1
  case "$panels" in AA601|AD296|AC180) printf '%s\n' "$panels" ;; *) return 1 ;; esac
}

cap_slot() {
  local s
  s=$(getprop ro.boot.slot_suffix)
  case "$s" in _a|_b) printf '%s\n' "$s" ;; *) return 1 ;; esac
}

# Read only the bounded DT table metadata and selected FDT payload.
# Big-endian integers are parsed from individual octets; never interpret
# arbitrary text as shell arithmetic. An unrelated overlay table/build change
# is acceptable when the selected FDT is still byte-identical.
cap_words() {
  local p="$1" off="$2"
  LC_ALL=C od -An -v -tu1 -N32 -j "$off" "$p" 2>/dev/null | LC_ALL=C awk '
    {for(i=1;i<=NF;i++){
      if($i!~/^[0-9]+$/||$i>255||++n>32){bad=1;exit}
      v=v*256+$i
      if(n%4==0){if(n>4)printf " ";printf "%.0f",v;v=0}
    }}END{if(bad||n!=32)exit 1;printf "\n"}'
}
cap_dtbo() {
  local slot idx p values total count etab row len off digest expected
  slot=$(cap_slot) || return 1
  idx=$(getprop ro.boot.dtbo_idx)
  case "$idx" in [0-9]|[1-9][0-9]) ;; *) return 1 ;; esac
  p="/dev/block/by-name/dtbo$slot"
  [ -r "$p" ] || return 1
  values=$(cap_words "$p" 0) || return 1
  set -- $values
  # Android DT table v0, standard 32-byte table and entries, bounded image.
  [ "$#" = 8 ] && [ "$1" = 3619138334 ] && [ "$3" = 32 ] &&
    [ "$4" = 32 ] && [ "$5" -ge 1 ] && [ "$5" -le 128 ] &&
    [ "$6" -ge 32 ] && [ "$6" -le 16384 ] &&
    [ "$2" -ge 64 ] && [ "$2" -le 67108864 ] && [ "$8" = 0 ] || return 1
  total=$2 count=$5 etab=$6
  [ "$idx" -lt "$count" ] && [ $((etab+count*32)) -le "$total" ] || return 1
  row=$((etab+idx*32))
  values=$(cap_words "$p" "$row") || return 1
  set -- $values
  [ "$#" = 8 ] && [ "$2" -ge $((etab+count*32)) ] &&
    [ "$2" -le "$total" ] || return 1
  case "$1" in
    "$CAP_FDT_LEN") expected=$CAP_FDT_SHA ;;
    "$CAP_FDT201_LEN") expected=$CAP_FDT201_SHA ;;
    *) return 1 ;;
  esac
  len=$1 off=$2
  [ $((off+len)) -le "$total" ] || return 1
  values=$(cap_words "$p" "$off") || return 1
  set -- $values
  [ "$#" = 8 ] && [ "$1" = 3490578157 ] && [ "$2" = "$len" ] || return 1
  # Unaligned FDT entries. tail +offset either seeks or streams at most
  # the validated prefix before head closes the bounded pipe. This also
  # works with Android Toybox 0.8.9, where dd may not be an applet.
  # Short/failed reads cannot match SHA-256.
  digest=$(tail -c "+$((off+1))" "$p" 2>/dev/null | head -c "$len" | sha256sum) || return 1
  [ "${digest%% *}" = "$expected" ]
}

cap_dt165() {
  local panel nodes node t bytes rate found=0
  panel=$(cap_panel) || return 1
  # Linux exposes the *applied* tree, not unused alternative overlay files.
  # Exact selected-family node and a direct, big-endian 165 Hz timing.
  nodes=$(find /sys/firmware/devicetree/base -type d -name "qcom,mdss_dsi_panel_${panel}_*" 2>/dev/null) || return 1
  [ -n "$nodes" ] || return 1
  # Reject multiple same-family variants (e.g. EVT + retail): no assumption
  # they carry identical panel programs. A late booted-display probe can
  # still independently attest logical 165 for app-policy use.
  case "$nodes" in *"
"*) return 1 ;; esac
  node=$nodes
  cap_enabled_node "$node" || return 1
  for t in "$node"/qcom,mdss-dsi-display-timings/*/qcom,mdss-dsi-panel-framerate; do
    [ -r "$t" ] || continue
    cap_enabled_node "${t%/*}" || continue
    bytes=$(cap_hex "$t" 5) || return 1
    case "$bytes" in [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ;; *) return 1 ;; esac
    rate=$((0x$bytes))
    [ "$rate" -gt 0 ] && [ "$rate" -le 165 ] || return 1
    [ "$rate" = 165 ] && found=1
  done
  [ "$found" = 1 ]
}

cap_key() {
  local k val data=
  [ "$(u_route)" = native17 ] || return 1
  for k in ro.product.model ro.product.device ro.build.fingerprint ro.build.version.ota ro.build.version.incremental ro.boot.dtbo_idx ro.boot.slot_suffix; do
    val=$(getprop "$k") || return 1
    case "$k" in ro.boot.dtbo_idx|ro.boot.slot_suffix) : ;; *) [ -n "$val" ] || return 1 ;; esac
    [ "${#val}" -le 256 ] || return 1
    data="$data|$k=$val"
  done
  val=$(uname -r) && [ -n "$val" ] || return 1
  data="$data|kernel=$val|panel=$(cap_panel || echo unknown)"
  # Invalidate the cached observation after a changed display-driver file.
  # The observed hash is an identity key, not qualification of unknown code.
  val=$(u_hash "$DRIVER") || val=unavailable
  val=$(printf '%s\n' "$data|driver=$val" | sha256sum) || return 1
  val=${val%% *}
  valid_sha "$val" || return 1
  printf '%s\n' "$val"
}

cap_cached() {
  local key mode saved extra
  u_regular "$CAP_OBSERVATION" || return 1
  [ "$(stat -Lc '%u:%a' "$CAP_OBSERVATION")" = 0:600 ] || return 1
  key=$(cap_key) || return 1
  { IFS= read -r saved && IFS= read -r mode && ! IFS= read -r extra && [ -z "$extra" ]; } < "$CAP_OBSERVATION" || return 1
  [ "$saved" = "$key" ] || return 1
  case "$mode" in yes|no) printf '%s\n' "$mode" ;; *) return 1 ;; esac
}

cap_detect() {
  command -v timeout >/dev/null 2>&1 || return 1
  # Pipe only to a numeric/boolean filter, never store the raw display dump.
  # Sentinel is emitted only after dumpsys succeeded (including no timeout).
  { timeout 6 dumpsys display 2>/dev/null && printf '\n__LTPO_COMPLETE_DISPLAY_DUMP__\n'; } |
    LC_ALL=C awk -f "$MODDIR/display-modes.awk"
}

cap_capture() {
  local key mode
  key=$(cap_key) || return 1
  mode=$(cap_detect) || return 1
  case "$mode" in yes|no) ;; *) return 1 ;; esac
  [ "$(cap_key)" = "$key" ] || return 1
  # Root-only atomic marker; not a script, no personal/display identifiers.
  u_atomic "$CAP_OBSERVATION" "$(printf '%s\n%s' "$key" "$mode")"
}

# Static recognizer never executes firmware code or writes sysfs. It verifies
# relevant implementation fingerprints and ABI dependencies, rather than a
# complete file hash. Known, fully examined components use fast-path hashes.
cap_semantic() {
  u_regular "$MODDIR/driver-abi" && [ -x "$MODDIR/driver-abi" ] &&
    command -v timeout >/dev/null 2>&1 &&
    timeout 6 "$MODDIR/driver-abi" verify "$1" "$2" >/dev/null 2>&1
}
cap_driver() {
  local sum
  sum=$(u_hash "$DRIVER") || return 1
  case "$sum" in "$DRIVER_SHA"|"$CAP_DRIVER201_SHA") return 0 ;; esac
  cap_semantic driver "$DRIVER"
}
cap_app() {
  local observed
  observed=$(cap_cached)
  case "$observed" in yes) return 0 ;; no) return 1 ;; esac
  cap_dt165 && return 0
  # A known AA601 FDT + audited driver also establishes 165 when userspace
  # dumpsys and the Linux flattened tree are not yet available at early boot.
  [ "$(cap_panel)" = AA601 ] &&
    cap_driver &&
    cap_dtbo
}

# Optional surgical equivalence for a changed DTBO. These digests were
# computed directly from the qualified .301 overlay, not from firmware labels.
# Canonical records: every directory path + every property's SHA-256/path,
# sorted bytewise, and a completion marker. Preserve all six panel timing
# subtrees, every command/state (including absent BigDC commands at 165),
# PWM, display geometry, OFP, brightness, and panel calibration properties.
CAP_PANEL_TREE_SHA=c77238452773165a33054cc4df5a52033171f097ece5e1cd33229d9daf702edc
CAP_SUPPLY_TREE_SHA=1a51b1805ca599e8d009f2f37ebeb2d873e604bd21570c33050b55cb6e3c80cf
CAP_DTROOT=/sys/firmware/devicetree/base
cap_hex() {
  local data
  data=$(LC_ALL=C od -An -v -tx1 -N "$2" "$1" 2>/dev/null) || return 1
  printf '%s' "$data" | tr -d '[:space:]'
}
cap_sym() {
  local name path
  name="$1"
  [ -r "$CAP_DTROOT/__symbols__/$name" ] || return 1
  path=$(tr -d '\000' < "$CAP_DTROOT/__symbols__/$name") || return 1
  case "$path" in /*) ;; *) return 1 ;; esac
  case "$path" in */../*|*/..|*/./*|*/.|*[!A-Za-z0-9_+,@./-]*) return 1 ;; esac
  [ -d "$CAP_DTROOT$path" ] && printf '%s\n' "$CAP_DTROOT$path"
}
cap_enabled_node() {
  local got
  [ ! -e "$1/status" ] && return 0
  got=$(cap_hex "$1/status" 8) || return 1
  case "$got" in 6f6b617900|6f6b00) return 0 ;; *) return 1 ;; esac
}
cap_handle() {
  local value alias
  value=$(cap_hex "$1/phandle" 5) || return 1
  case "$value" in 00000000|ffffffff) return 1 ;; esac
  [ "${#value}" = 8 ] || return 1
  if [ -e "$1/linux,phandle" ]; then
    alias=$(cap_hex "$1/linux,phandle" 5) && [ "$alias" = "$value" ] || return 1
  fi
  printf '%s\n' "$value"
}
cap_ref() {
  # Only the first cell is relocated by the loader, and only for the six
  # properties explicitly listed in the source overlay's fixup metadata.
  # Verify that cell points to the expected applied-tree symbol; check every
  # remaining byte (GPIO number/flags or no trailing data for a supply ref).
  local handle got n
  handle=$(cap_handle "$2") || return 1
  n=$((5+${#3}/2))
  got=$(cap_hex "$1" "$n") && [ "$got" = "$handle$3" ]
}
cap_gpio() {
  local compat
  cap_enabled_node "$1" && [ -f "$1/gpio-controller" ] &&
    [ "$(cap_hex "$1/#gpio-cells" 5)" = 00000002 ] || return 1
  compat=$(tr -d '\000' < "$1/compatible") || return 1
  if [ "$2" = tlmm ]; then
    case "$compat" in qcom,*-tlmm) return 0 ;; *) return 1 ;; esac
  fi
  [ "$compat" = "$2" ]
}
cap_names() {
  # Linux synthesizes DT node name properties on unflattening. Their
  # optional presence does not alter anything except the node's basename,
  # which is independently part of the digest; verify each if present.
  local names f b got
  names=$(find . -type f -name name 2>/dev/null) || return 1
  [ -n "$names" ] || return 0
  printf '%s\n' "$names" | while IFS= read -r f; do
    b=${f%/name}; b=${b##*/}; [ "$b" != . ] || b=${1##*/}
    b=${b%%@*}
    got=$(tr -d '\000' < "$f") && [ "$got" = "$b" ] || exit 1
  done
}
cap_tree_hash() (
  local node="$1" kind="$2" digest
  cd "$node" || exit 1
  cap_enabled_node . && cap_handle . >/dev/null && cap_names "$node" || exit 1
  digest=$({
    # Both find operations are checked. Truncated/error input, unsupported
    # applets or extra/missing properties cannot qualify the stock digest.
    find . -type d -print &&
    if [ "$kind" = panel ]; then
      find . -type f ! -name name ! -path './phandle' ! -path './linux,phandle' ! -path './status' \
        ! -path './qcom,panel-supply-entries' ! -path './oplus,panel-gpio1' ! -path './oplus,panel-gpio2' \
        ! -path './qcom,platform-te-gpio' ! -path './qcom,platform-reset-gpio' ! -path './oplus,adfr-test-te-gpio' \
        -exec sha256sum {} +
    else
      find . -type f ! -name name ! -path './phandle' ! -path './linux,phandle' ! -path './status' -exec sha256sum {} +
    fi && printf '!complete\n'
  } | LC_ALL=C sort | sha256sum) || exit 1
  digest=${digest%% *}
  valid_sha "$digest" && printf '%s\n' "$digest"
)
cap_live_floor() {
  local panel supply gpio1 gpio2 tlmm mdss soc
  panel=$(cap_sym dsi_panel_AA601_P_7_A0020_dsc_cmd) &&
    supply=$(cap_sym oplus_dsi_panel_custom_pwr_supply) &&
    gpio1=$(cap_sym pmk8850_gpios) && gpio2=$(cap_sym pmh0101_gpios) &&
    tlmm=$(cap_sym tlmm) && mdss=$(cap_sym mdss_mdp) && soc=$(cap_sym soc) || return 1
  [ "$panel" = "$mdss/qcom,mdss_dsi_panel_AA601_P_7_A0020_dsc_cmd" ] &&
  [ "$supply" = "$soc/oplus_dsi_panel_custom_pwr_supply" ] &&
  [ "$(cap_hex "$gpio1/reg" 5)" = 0000b800 ] &&
  [ "$(cap_hex "$gpio2/reg" 5)" = 00008800 ] &&
    cap_gpio "$gpio1" qcom,pmk8850-gpio &&
    cap_gpio "$gpio2" qcom,pmh0101-gpio &&
    cap_gpio "$tlmm" tlmm &&
    cap_ref "$panel/qcom,panel-supply-entries" "$supply" "" &&
    cap_ref "$panel/oplus,panel-gpio1" "$gpio1" 0000000100000000 &&
    cap_ref "$panel/oplus,panel-gpio2" "$gpio2" 0000000400000000 &&
    cap_ref "$panel/qcom,platform-te-gpio" "$tlmm" 0000005600000000 &&
    cap_ref "$panel/qcom,platform-reset-gpio" "$tlmm" 000000ab00000000 &&
    cap_ref "$panel/oplus,adfr-test-te-gpio" "$tlmm" 0000005500000000 &&
    [ "$(cap_tree_hash "$supply" supply)" = "$CAP_SUPPLY_TREE_SHA" ] &&
    [ "$(cap_tree_hash "$panel" panel)" = "$CAP_PANEL_TREE_SHA" ]
}

# Independently compared ADFR2 ELF implementations: same executable
# classifier/guard/parcel behavior; differences in .201 are logging fixes
# (%d -> %zu and a source line number) plus relocated literal addresses.
cap_hal() {
  local sum
  sum=$(u_hash "$HAL") || return 1
  case "$sum" in "$HAL_SHA"|74f6ed32b4d8d0aae1c6e02ae581322ad9a1546db0a17a266d465de33bab482c) return 0 ;; esac
  cap_semantic hal "$HAL"
}
# SurfaceFlinger .201's ADFR mode selection and QSync minimum/guard
# methods match the reference implementation; unrelated SF methods need not.
cap_sf() {
  local sum
  sum=$(u_hash "$SF") || return 1
  case "$sum" in "$SF_SHA"|aba1a55bd7e84b307d5658f156b49341649559fa4d1a130d4339a3e71211606e) return 0 ;; esac
  cap_semantic sf "$SF"
}
cap_vrr() {
  hash_matches "$VRR" "$VRR_SHA" || cap_semantic vrr "$VRR"
}
cap_floor_panel() {
  local observed
  observed=$(cap_cached)
  [ "$observed" != no ] || return 1
  # Know the actual native 165→1/15 command ladder, not a min_fps counter.
  [ "$(cap_panel)" = AA601 ] && { cap_dtbo || cap_live_floor; }
}
cap_floor() {
  cap_driver && cap_hal && cap_floor_panel
}
