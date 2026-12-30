# Version-independent parser for the *flat* OEM refresh-rate policy grammar.
# Output is staged and discarded unless the whole input passes. Do not infer
# hardware mode availability from this XML: the caller checks panel capability.
# A record is a single physical XML line, optionally followed by a comment.
function die(msg) {
 failed=1; print "refresh schema rejected at line " NR ": " msg > "/dev/stderr"; exit 1
}
function trim(s) {sub(/^[ \t\r]+/,"",s);sub(/[ \t\r]+$/,"",s);return s}
function tuple(x) {return x ~ /^[0-9]-[0-9]-[0-9]-[0-9]$/}
function boolean(x){return x=="true"||x=="false"}
function package(x){return length(x)<=255 && x ~ /^[A-Za-z0-9_][A-Za-z0-9_.$:\/-]*$/}
# No namespace, entity references, duplicate attributes, multiline attributes,
# nested XML or arbitrary markup. Attribute order/row count are not pinned.
function attrs(s,   a,k,v,n) {
 for(k in fields)delete fields[k]
 while(length(s)){
  if(s~/^[ \t]+$/)break
  if(s !~ /^ +[A-Za-z][A-Za-z0-9_]*="[^"<>\&]*"/)die("unrecognized attribute syntax")
  match(s,/^ +[A-Za-z][A-Za-z0-9_]*="[^"<>\&]*"/)
  a=substr(s,1,RLENGTH);s=substr(s,RLENGTH+1);sub(/^ +/,"",a)
  k=a;sub(/=.*/,"",k)
  v=substr(a,length(k)+3,length(a)-length(k)-3)
  if(k in fields || v ~ /[[:cntrl:]]/)die("duplicate or invalid attribute")
  fields[k]=v
  if(++n>32)die("attribute count")
  if(s~/^ +$/){break}
 }
 return n+0
}
function allow(k,allowed){return index(" " allowed " "," " k " ")>0}
function setfield(s,k,v,   i,j,p) {
 p=" " k "=\""
 i=index(s,p)
 if(i){
  j=index(substr(s,i+length(p)),"\"")
  if(!j)die("attribute boundary")
  return substr(s,1,i-1) p v "\"" substr(s,i+length(p)+j)
 }
 return substr(s,1,index(s,"/>")-1) " " k "=\"" v "\" " substr(s,index(s,"/>"))
}
function slot(s,k,  v){v=fields[k];return setfield(s,k,substr(v,1,6) "7")}
function emit(s){if(written++)printf "\n";printf "%s",s}
BEGIN {
 if((profile!="all-app-max"&&profile!="stock-caps") || (boost!="0"&&boost!="1") || (camera!="0"&&camera!="1"))die("options")
}
{
 if(NR>16384||length($0)>8192)die("size bound")
 check=$0;gsub(/[\t\r]/,"",check);if(check~/[[:cntrl:]]/)die("control character")
 raw[NR]=$0
 line=trim($0)
 if(comment){
  i=index(line,"-->")
  if(i){
   tail=substr(line,i+3);head=substr(line,1,i-1)
   if(trim(tail)!=""||head~/--|</)die("malformed comment")
   comment=0
  }else if(line~/--|</)die("multiline comment")
  next
 }
 if(line=="")next
 if(line~/^<!--/){
  line=substr(line,5);i=index(line,"-->")
  if(i){
   if(trim(substr(line,i+3))!=""||substr(line,1,i-1)~/--|</)die("comment")
  }else{if(line~/--|</)die("comment");comment=1}
  next
 }
 if(line~/^<\?xml /){
  if(NR!=1 || line !~ /^<\?xml version=('1[.]0'|"1[.]0")( encoding=('[Uu][Tt][Ff]-8'|"[Uu][Tt][Ff]-8"))?( standalone=('(yes|no)'|"(yes|no)"))? *\?>$/)die("prolog")
  next
 }
 if(line~/^<refresh_rate_config /){
  if(root || done || substr(line,length(line))!=">")die("root")
  s=substr(line,length("<refresh_rate_config")+1,length(line)-length("<refresh_rate_config")-1)
  if(attrs(s)!=1 || fields["version"]!~/^[0-9]+$/ || length(fields["version"])>20)die("root attributes")
  root=1;next
 }
 if(line=="</refresh_rate_config>"){
  if(!root||done)die("root close")
  done=1;next
 }
 if(!root || done)die("unexpected content")
 # Optional same-line OEM comment. Never allow markup or quoted attributes in
 # the suffix: downstream policy verifiers are intentionally line based.
 i=index(line,"<!--")
 if(i){
  t=substr(line,i+4)
  if(t!~/-->$/ || substr(t,1,length(t)-3)~/--|[<>"]/)die("inline comment")
  line=trim(substr(line,1,i-1))
 }
 if(line !~ /^<[A-Za-z][A-Za-z0-9_]* +[^<>]*\/>$/)die("unknown/nested element")
 match(line,/^<[A-Za-z][A-Za-z0-9_]*/)
 tag=substr(line,2,RLENGTH-1)
 s=substr(line,RLENGTH+1,length(line)-RLENGTH-2)
 nattrs=attrs(s)
 if(tag=="config"){
  if(++configs!=1)die("multiple config")
  cf=NR
  for(k in fields){
   v=fields[k]
   if(allow(k,"disableViewOverrideDefault enableAppSwitchBoost inputMethodLowRate enableFodHighRate extremeHighEnable")){
    if(!boolean(v))die("boolean config")
   }else if(allow(k,"appSwitchBoostType appSwitchBoostMaxTemperature maxrefreshsettings defaultMaxRate highLightCameraRate")){
    if(v!~/^[0-9]+$/||length(v)>3)die("numeric config")
   }else if(k!="defaultRateId")die("unknown config attribute")
  }
  if(!tuple(fields["defaultRateId"])|| fields["extremeHighEnable"]!="true" ||
      fields["maxrefreshsettings"]!~/^[37]$/||fields["defaultRateId"]!~/[37]$/)die("unsupported high slot")
  if(boost=="1" && "defaultMaxRate" in fields && fields["defaultMaxRate"]!~/^(120|165)$/)die("unknown boost semantics")
  if(camera=="1" && "highLightCameraRate" in fields && fields["highLightCameraRate"]!~/^[1237]$/)die("unknown camera mode")
  raw[NR]=slot(raw[NR],"defaultRateId")
  raw[NR]=setfield(raw[NR],"maxrefreshsettings","7")
  if(boost=="1") raw[NR]=setfield(raw[NR],"defaultMaxRate","165")
  if(camera=="1")raw[NR]=setfield(raw[NR],"highLightCameraRate","7")
  if(i && camera=="1")die("config comment not compatible with camera insertion")
  next
 }
 p=fields["package"]
 if(!package(p))die("package identity")
 if(tag=="extremeHighRate"){
  if(!("rateId" in fields) || fields["rateId"]!="7" || nattrs!=2 || (p in extreme))die("ambiguous extreme mode")
  extreme[p]=1;extremes++;next
 }
 if(tag=="cameraOverride"||tag=="enableAwlaysOriginal"||tag=="record"){
  if(nattrs!=1 || ((tag SUBSEP p) in seen))die("duplicate or unknown special rule")
  seen[tag SUBSEP p]=1
  if(tag=="cameraOverride"&&p=="com.oplus.camera")cam_override=1
  next
 }
 if(tag!="item")die("unknown element")
 for(k in fields){
  v=fields[k]
  if(allow(k,"enableWinOverride disableViewOverride appreqfirst")){if(!boolean(v))die("boolean item")}
  else if(allow(k,"floatWinRateId applowRefreshRate lowRateWinType")){if(v!~/^[0-9]+$/||length(v)>3)die("numeric item")}
  else if(k=="activity"){if(v!~/^[A-Za-z0-9_.$\/]+$/||length(v)>512)die("activity")}
  else if(!allow(k,"package rateId"))die("unknown item attribute")
 }
 if(!tuple(fields["rateId"]))die("rateId")
 a=("activity" in fields?fields["activity"]:"");key=p SUBSEP a
 # Only documented stock benchmark ambiguity is tolerated; both rows retain
 # their original bytes for this profile. Other duplicate policy keys fail.
 if(key in itemrow){
  if(p!="com.antutu.benchmark.full"||a!=""||ambig || itemrate[key]!="3-1-2-3"|| fields["rateId"]!="8-8-8-8")die("duplicate item")
  raw[itemrow[key]]=untouched
  ambig=1;next
 }
 itemrow[key]=NR;itemrate[key]=fields["rateId"];items++
 if(p=="com.antutu.benchmark.full"&&a=="")untouched=$0
 if(p=="com.oplus.camera"&&a==""){
  cam_item=1
  if(camera=="1"){
   if(fields["rateId"] !~ /[1237]$/)die("unknown OEM camera slot")
   raw[NR]=setfield(slot(raw[NR],"rateId"),"enableWinOverride","false");next
  }
 }
 # Keep lower modes and any OEM activity/window special restrictions intact.
 if(p=="com.antutu.benchmark.full")next
 r=substr(fields["rateId"],7)
 if((profile=="stock-caps"&&r=="3")||
    (profile=="all-app-max"&&r~/^[123]$/ &&
     !("activity" in fields)&&!("appreqfirst" in fields)&&!("applowRefreshRate" in fields)&&!("lowRateWinType" in fields)))
  raw[NR]=slot(raw[NR],"rateId")
}
END{
 if(failed)exit 1
 if(comment||!root||!done||configs!=1||!items||!extremes)die("incomplete or no 165 slot evidence")
 if(camera=="1"){
  if(cam_override!=cam_item)die("partial OEM camera rules")
  if(!cam_override)sub(/\/>/,"/><cameraOverride package=\"com.oplus.camera\" /><item package=\"com.oplus.camera\" rateId=\"1-1-2-7\" enableWinOverride=\"false\" />",raw[cf])
 }
 for(n=1;n<=NR;n++)emit(raw[n])
}
