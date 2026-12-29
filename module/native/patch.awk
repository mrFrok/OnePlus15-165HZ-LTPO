# Exact byte-preserving patch for qualified stock XML only; no final LF added.
BEGIN {
  if ((profile!="stock-caps" && profile!="all-app-max") ||
      (boost!="0" && boost!="1") || (camera!="0" && camera!="1")) exit 1
}
{
  line=$0
  if (line ~ /^[ \t]*<config[ \t]/) {
    configs++
    defs+=sub(/defaultRateId="1-1-2-3"/,"defaultRateId=\"1-1-2-7\"",line)
    maxes+=sub(/maxrefreshsettings="3"/,"maxrefreshsettings=\"7\"",line)
    if(boost=="1") boosts+=sub(/ maxrefreshsettings=/," defaultMaxRate=\"165\" maxrefreshsettings=",line)
    if(camera=="1") {
      cameras+=sub(/<config /,"<config highLightCameraRate=\"7\" ",line)
      added+=sub(/\/>/,"/><cameraOverride package=\"com.oplus.camera\" /><item package=\"com.oplus.camera\" rateId=\"1-1-2-7\" enableWinOverride=\"false\" />",line)
    }
  }
  if (line ~ /^[ \t]*<item[ \t]/) {
    items++
    if (match(line,/[ \t]rateId="[0-9]-[0-9]-[0-9]-[123]"/)) {
      p=RSTART+RLENGTH-2
      slot=substr(line,p,1)
      if ((profile=="stock-caps" && slot=="3") ||
          (profile=="all-app-max" && line !~ /[ \t](activity|appreqfirst|applowRefreshRate|lowRateWinType)="/)) {
        counts[slot]++
        line=substr(line,1,p-1) "7" substr(line,p+1)
      }
    }
  }
  if(NR>1)printf "\n"
  printf "%s",line
}
END {
  if(configs!=1||defs!=1||maxes!=1||items!=2174||boosts+0!=boost+0 || cameras+0!=camera+0 || added+0!=camera+0 ||
    (profile=="stock-caps" && (counts[1]+0!=0 || counts[2]+0!=0 || counts[3]!=1242)) ||
    (profile=="all-app-max" && (counts[1]!=209 || counts[2]!=528 || counts[3]!=1216))) {
    print "unexpected XML counts" > "/dev/stderr"
    exit 1
  }
}
