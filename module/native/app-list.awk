# AOSP Settings.writePackageListLPrInternal: package name and uid are the
# first two fields. Never print data paths, GIDs, installers or raw rows.
# No permission grant, audio/camera access, run-time service or polling.
function okname(p) { return length(p)<=255 && p ~ /^[A-Za-z][A-Za-z0-9_]*([.][A-Za-z][A-Za-z0-9_]*)+$/ }
function reserved(p) { return p=="android" || p ~ /^android[.]/ || p ~ /^com[.]android[.](systemui|server|shell|permissioncontroller)([.]|$)/ || p ~ /(^|[.])(aod|thermal|thermalcontrol|fingerprint|fod|biometrics|keyguard|faceunlock|cts)([.]|$)/ }
function die(){failed=1; exit 1}
function platform(p){return p ~ /^(com[.](android|oplus|coloros|oneplus|oppo|qualcomm|qti|mediatek)|org[.]codeaurora|vendor)[.]/}
BEGIN {
 if(known!=""){
   while((kk=getline kp<known)>0){if(++cn>256||!okname(kp))die();explicit[kp]=1}
   close(known);if(kk<0)die()
 }
}

{
 if(NR>16384 || length($0)>16384 || NF<6 || length($1)>255 || $2!~/^[0-9]+$/ || length($2)>9 || $3!~/^[01]$/) die()
 # Exclude non-application Linux IDs, shared system UID, platform services.
 # com.oplus.camera is handled explicitly by the verified base XML.
 id=($2+0)%100000
 if(id<10000 || id>19999 || reserved($1))next
 # UID alone does not distinguish an ordinary app from a privileged OEM UI.
 # AOSP writes explicit @system / @product flags into field 10. Only the
 # shipped, known user-facing clients are eligible among preloads. Also keep
 # reserved platform namespaces out on older/atypical packages.list layouts.
 if(($10=="@system" || $10=="@product" || platform($1)) && !($1 in explicit))next
 if(!okname($1))next # unusual name not safe as an XML identifier
 if(!($1 in seen)){seen[$1]=1; if(++n>4096)die(); v=(NF>=8&&$8~/^[0-9]+$/&&length($8)<=20)?$8:"-"; print $1 " " $2 " " v}
}
END{if(failed || !NR || !n)exit 1}
