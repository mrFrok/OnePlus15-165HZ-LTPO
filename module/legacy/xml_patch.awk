# Strict, small XML subset used by the known OEM refresh config.
# No entities beyond XML's predefined/numeric references, DTD, CDATA,
# namespace processing, mixed text or ambiguous duplicate attributes.
# Unknown ordinary tags/attributes are retained; unsupported input fails closed.
function fail(msg) { print "XML: " msg > "/dev/stderr"; failed=1; exit 1 }
function ws(s) { sub(/^[ \t\r\n]+/, "", s); return s }
# In a byte locale, verify UTF-8 and XML 1.0 codepoints before tokenization.
function utf8_ok(s, i,a,b,n,k,v,minv) {
  for(i=1;i<=length(s);i++){
    a=bytes[substr(s,i,1)]
    if(a<128){if(!xml_cp(a))return 0;continue}
    if(a>=194&&a<=223){n=1;v=a-192;minv=128}
    else if(a>=224&&a<=239){n=2;v=a-224;minv=2048}
    else if(a>=240&&a<=244){n=3;v=a-240;minv=65536}
    else return 0
    if(i+n>length(s))return 0
    for(k=0;k<n;k++){b=bytes[substr(s,++i,1)];if(b<128||b>191)return 0;v=v*64+b-128}
    if(v<minv||!xml_cp(v))return 0
  }
  return 1
}
function name_ok(s) { return s ~ /^[A-Za-z_][A-Za-z0-9_.-]*$/ }
function val_ok(s, t,e,n,i,c) {
  if (s ~ /</) return 0
  t=s
  while (match(t,/&[^;]*;/)) {
    e=substr(t,RSTART+1,RLENGTH-2)
    if(e ~ /^(amp|lt|gt|apos|quot)$/) { }
    else if(e ~ /^#[0-9]+$/) { n=substr(e,2)+0; if(!xml_cp(n))return 0 }
    else if(e ~ /^#x[0-9A-Fa-f]+$/) {
      n=0
      for(i=3;i<=length(e);i++){c=index("0123456789abcdef",tolower(substr(e,i,1)))-1;n=n*16+c;if(n>1114111)return 0}
      if(!xml_cp(n))return 0
    } else return 0
    t=substr(t,1,RSTART-1) substr(t,RSTART+RLENGTH)
  }
  return index(t,"&")==0
}
function xml_cp(n) { return n==9||n==10||n==13||(n>=32&&n<=55295)||(n>=57344&&n<=65533)||(n>=65536&&n<=1114111) }
function pkg_ok(p) { return p ~ /^[A-Za-z0-9_]+([.][A-Za-z0-9_]+)+$/ && length(p)<=255 && p!="android" }
function rate_ok(v) { return v ~ /^[0-9]-[0-9]-[0-9]-[0-9]$/ }
function rewrite_rate(v, a,b,c,d, high) {
  a=substr(v,1,1); b=substr(v,3,1); c=substr(v,5,1); d=substr(v,7,1)
  if (d==3 || d==7 || d==4) b=3; else b=d
  high=(force || d==3 || d==7)?7:d
  return a "-" b "-" c "-" high
}
function set_attr(k,v, i,exists) {
  for(i=1;i<=na;i++)if(ord[i]==k)exists=1
  if(!exists)ord[++na]=k
  attrs[k]=v; aq[k]="\""
  changed_tag=1
}
function render(tag, closing, i, s,k) {
  s="<" tag
  for(i=1;i<=na;i++){ k=ord[i]; s=s " " k "=" aq[k] attrs[k] aq[k] }
  return s (closing?" />":">")
}
function read_tags(s,    i,q,c) {
  q=""
  for(i=2;i<=length(s);i++){
    c=substr(s,i,1)
    if(q!=""){if(c==q)q="";continue}
    if(c=="\""||c=="\047"){q=c;continue}
    if(c==">")return i
    if(c=="<")fail("nested < in tag")
  }
  fail("unclosed tag")
}
# Package lists are validated, limited and exact-matched. Never interpolate in
# regular expressions, sed scripts or shell commands.
BEGIN {
  for(i=1;i<=255;i++)bytes[sprintf("%c",i)]=i
  if(mode!="patch"&&mode!="check")fail("invalid operation")
  if(camera||mode=="patch"){
    while ((getline p < cams)>0) { if(!pkg_ok(p))fail("invalid camera package"); if(!(p in cam)){cam[p]=++nc; cam_order[nc]=p} }
    close(cams)
    while ((getline p < wins)>0) { if(!pkg_ok(p))fail("invalid window package"); win[p]=1 }
    close(wins)
    if(nc>512)fail("too many camera packages")
  }
}
{ doc=doc $0 "\n" }
function process(raw,    s,tag,closing,self,k,q,v,pre,old,pp,j) {
  if(raw ~ /^<\//){
    s=substr(raw,3,length(raw)-3); sub(/[ \t\r\n]+$/, "", s)
    if(!name_ok(s)||depth<1||stack[depth]!=s)fail("unbalanced closing tag")
    if(depth==1){
      if(mode=="patch" && camera){
        for(j=1;j<=nc;j++){
          pp=cam_order[j]
          if(!(pp in cam_seen)) out=out "  <cameraOverride package=\"" pp "\" />\n"
          if(winmode=="camera" && (pp in win) && !(pp in item_seen))
            out=out "  <item package=\"" pp "\" rateId=\"" def "\" enableWinOverride=\"false\" />\n"
        }
      }
      root_done=1
    }
    delete stack[depth--]
    out=out raw; return
  }
  s=substr(raw,2,length(raw)-2)
  sub(/[ \t\r\n]+$/,"",s)
  self=0
  if(substr(s,length(s),1)=="/"){if(substr(raw,length(raw)-1)!="/>")fail("invalid empty-element close");self=1;s=substr(s,1,length(s)-1)}
  if(!match(s,/^[A-Za-z_][A-Za-z0-9_.-]*/))fail("invalid tag name")
  tag=substr(s,1,RLENGTH); s=substr(s,RLENGTH+1)
  for(k in attrs)delete attrs[k]
  for(k in aq)delete aq[k]
  for(k in ord)delete ord[k]
  na=0; changed_tag=0
  while(length(s)){
    if(s !~ /^[ \t\r\n]/)fail("missing attribute separator in " tag)
    s=ws(s); if(!length(s))break
    if(!match(s,/^[A-Za-z_][A-Za-z0-9_.-]*/))fail("invalid attr in " tag)
    k=substr(s,1,RLENGTH); s=ws(substr(s,RLENGTH+1))
    if(substr(s,1,1)!="=")fail("attribute missing equals")
    s=ws(substr(s,2)); q=substr(s,1,1)
    if(q!="\""&&q!="\047")fail("attribute must be quoted")
    s=substr(s,2); pre=index(s,q)
    if(!pre)fail("attribute unclosed")
    v=substr(s,1,pre-1); s=substr(s,pre+1)
    if(k in attrs)fail("duplicate attribute " k)
    if(!val_ok(v))fail("invalid attribute value")
    attrs[k]=v; aq[k]=q; ord[++na]=k
  }
  if(depth==0){
    if(root_done||tag!="refresh_rate_config"||self)fail("expected one refresh_rate_config root")
    if(attrs["version"] !~ /^[0-9]+$/ || length(attrs["version"])>10)fail("missing or invalid version")
    if(attrs["version"]=="20991231")fail("legacy forced version; stock file required")
    root_version=attrs["version"]; root_seen=1
  } else if(tag=="refresh_rate_config")fail("nested root")
  if(tag=="config"){
    if(depth!=1||!self||++configs!=1)fail("expected one direct self-closing config")
    if(!rate_ok(attrs["defaultRateId"]))fail("invalid defaultRateId")
    old=attrs["defaultRateId"]
    if(substr(old,7,1)=="7")stock7++
    if(mode=="patch"){
      v=rewrite_rate(old); if(v!=old){set_attr("defaultRateId",v); nr_changed++}
      if(attrs["defaultMaxRate"]!="165")set_attr("defaultMaxRate","165")
      if(camera && attrs["highLightCameraRate"]!="7")set_attr("highLightCameraRate","7")
    } else {
      if(attrs["defaultMaxRate"]!="165" || (force && substr(old,7,1)!="7") || (!force && substr(old,7,1)=="3"))fail("unexpected patched config")
      if(camera&&attrs["highLightCameraRate"]!="7")fail("camera config missing")
    }
    def=attrs["defaultRateId"]
  }
  if(tag=="item"){
    if(depth!=1||!self)fail("unsupported item layout")
    if(!rate_ok(attrs["rateId"]))fail("item missing valid rateId")
    items++; old=attrs["rateId"]
    if(substr(old,7,1)=="7")stock7++
    pp=attrs["package"]; if(pp!="")item_seen[pp]=1
    if(mode=="patch"){
      v=rewrite_rate(old); if(v!=old){set_attr("rateId",v); nr_changed++}
      if(winmode=="all"||(camera&&winmode=="camera"&&(pp in win))){
        if(attrs["enableWinOverride"]!="false")set_attr("enableWinOverride","false")
      }
    } else {
      if((force&&substr(old,7,1)!="7")||(!force&&substr(old,7,1)=="3"))fail("unexpected patched item rateId")
      if((winmode=="all"||(camera&&winmode=="camera"&&(pp in win)))&&attrs["enableWinOverride"]!="false")fail("missing window override")
    }
    if(substr(attrs["rateId"],7,1)=="7")high_items++
  }
  if(tag=="cameraOverride"){
    if(depth!=1||!self||!pkg_ok(attrs["package"]))fail("unsupported cameraOverride")
    cam_seen[attrs["package"]]=1
  }
  out=out (changed_tag?render(tag,self):raw)
  if(!self)stack[++depth]=tag
}
END {
  if(failed)exit 1
  if(!length(doc))fail("empty XML")
  # Reject control characters that cannot occur in XML 1.0.
  if(!utf8_ok(doc))fail("invalid UTF-8 or XML codepoint")
  while(length(doc)){
    if(match(doc,/^[ \t\r\n]+/)){out=out substr(doc,1,RLENGTH);doc=substr(doc,RLENGTH+1);continue}
    if(substr(doc,1,4)=="<!--"){
      n=index(doc,"-->"); if(!n)fail("invalid comment")
      comment=substr(doc,5,n-5)
      if(index(comment,"--")||substr(comment,length(comment),1)=="-")fail("invalid comment")
      out=out substr(doc,1,n+2);doc=substr(doc,n+3);continue
    }
    if(substr(doc,1,5)=="<?xml"){
      if(decl||root_seen||length(out))fail("misplaced XML declaration")
      n=index(doc,"?>");if(!n)fail("unclosed declaration")
      tok=substr(doc,1,n+1)
      if(index(tok,sprintf("%c",34))&&index(tok,sprintf("%c",39)))fail("mixed XML declaration quotes")
      gsub(/\047/,sprintf("%c",34),tok)
      if(tok !~ /^<\?xml[ \t]+version[ \t]*=[ \t]*["\047]1[.]0["\047]([ \t]+encoding[ \t]*=[ \t]*["\047][Uu][Tt][Ff]-8["\047])?([ \t]+standalone[ \t]*=[ \t]*["\047](yes|no)["\047])?[ \t]*\?>$/)fail("unsupported XML declaration")
      out=out tok;doc=substr(doc,n+2);decl=1;continue
    }
    if(substr(doc,1,1)!="<"||substr(doc,1,2)=="<!"||substr(doc,1,2)=="<?")fail("unsupported XML construct")
    n=read_tags(doc); tok=substr(doc,1,n); doc=substr(doc,n+1); process(tok)
  }
  if(depth||!root_seen||!root_done||configs!=1||items<10||stock7<1||high_items<1)fail("missing expected structure/rateId 7")
  if(mode=="patch"){
    if(nr_changed<1)fail("no actual rateId changes")
    printf "%s",out
    print "XML: " nr_changed " rateId changes; " high_items " high items; stock version " root_version > "/dev/stderr"
  } else if(mode=="check"){
    if(camera)for(j=1;j<=nc;j++){
      pp=cam_order[j]
      if(!(pp in cam_seen))fail("missing camera override")
      if(winmode=="camera"&&(pp in win)&&!(pp in item_seen))fail("missing camera item")
    }
    print "XML: checked " items " items; " high_items " high items" > "/dev/stderr"
  }
}
