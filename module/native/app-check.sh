#!/system/bin/sh
# Read only. The only app name we print is the sampled foreground package.
MODDIR=${0%/*}
ROOT=${MODDIR%/*}
. "$ROOT/platform.sh" && [ "$(u_route)" = native17 ] && u_live "$ROOT" || exit 1
. "$MODDIR/common.sh" || exit 1
verified_mount && [ "$ACTIVE_REFRESH" != off ] || { echo "No verified app policy this boot; see ltpo.sh status."; exit 1; }
ss=$(pidof system_server 2>/dev/null)
case "$ss" in ''|*[!0-9]*) echo "system_server=unavailable"; exit 1 ;; esac
live="/proc/$ss/root$SRC"
hash_matches "$live" "$ACTIVE_SHA" || { echo "system_server_policy=not_visible"; exit 1; }
echo "system_server_policy=verified; installed_app_rules=$ACTIVE_APPS"
echo "Open the target app within 5s, then interact lightly."
sleep 5
focus_pkg() {
  timeout 3 dumpsys window windows 2>/dev/null | LC_ALL=C awk '
   /mCurrentFocus=Window\{/ && match($0,/u[0-9]+ [A-Za-z][A-Za-z0-9_]*([.][A-Za-z][A-Za-z0-9_]*)+\//){t=substr($0,RSTART,RLENGTH);sub(/^u[0-9]+ /,"",t);sub(/\/$/,"",t);if(length(t)<=255){print t;exit}}'
}
pkg=$(focus_pkg)
if [ -n "$pkg" ]; then
 printf 'foreground=%s\n' "$pkg"
 LC_ALL=C awk -v p="$pkg" '
  function field(s,k, t){if(!match(s," " k "=\"[^\"]*\""))return "";t=substr(s,RSTART,RLENGTH);sub(/^[^=]+="/,"",t);sub(/"$/,"",t);return t}
  {l=$0;while(match(l,/<(item|cameraOverride) [^>]+\/>/)){t=substr(l,RSTART,RLENGTH);l=substr(l,RSTART+RLENGTH)
   if(field(t,"package")!=p)continue
   if(t~/^<cameraOverride /)cam=1
   else if(field(t,"activity")==""){rate=field(t,"rateId");w=field(t,"enableWinOverride");v=field(t,"disableViewOverride")}
  }}
  END{print "high_slot="(rate!=""?substr(rate,7,1):"default")"; window_vote_block="(w=="false")"; view_vote_block="(v=="true")"; camera_override="cam+0}' "$live"
else echo "foreground=unavailable";fi
select=$(timeout 3 cmd settings --user current get secure oplus_customize_screen_refresh_rate 2>/dev/null)
case "$select" in [0-9]|[0-9][0-9]|null) echo "refresh_setting=$select";; *) echo "refresh_setting=unavailable";; esac
# DisplayManager ids need not equal SurfaceFlinger ids. Match the *active* tuple
# of the internal physical display; never print all supported rates as active.
timeout 5 dumpsys display 2>/dev/null | LC_ALL=C awk '
 function num(s,k, t){if(!match(s,k "[ :=]+[0-9]+([.][0-9]+)?"))return "";t=substr(s,RSTART,RLENGTH);sub("^" k "[ :=]+","",t);return t}
 /DisplayDeviceInfo\{/ && /type INTERNAL/ && !seen && length($0)<65536 {
   id=num($0,"modeId");r=num($0,"renderFrameRate");hz=""
   s=$0;sub(/^.*supportedModes \[/,"",s);sub(/, colorMode .*$/,"",s)
   while(match(s,/\{[^{}]*\}/)){one=substr(s,RSTART,RLENGTH);s=substr(s,RSTART+RLENGTH)
     if(id!=""&&num(one,"id")==id){hz=num(one,"fps");if(hz=="")hz=num(one,"refreshRate");break}
   }
   print "display_mode_id="(id!=""?id:"unavailable")"; active_mode_hz="(hz!=""?hz:"unavailable")"; render_rate="(r!=""?r:"unavailable");seen=1
 }END{if(!seen)print "active_mode_hz=unavailable; render_rate=unavailable"}'
t=$(timeout 3 dumpsys thermalservice 2>/dev/null | LC_ALL=C awk '/^[ \t]*Thermal Status: [0-6][ \t\r]*$/{print $3;exit}')
case "$t" in [0-6]) echo "android_thermal_status=$t";; *) echo "android_thermal_status=unavailable";; esac
[ -z "$pkg" ] || [ "$(focus_pkg)" = "$pkg" ] || echo "foreground_changed_during_sample=1 (repeat)"
