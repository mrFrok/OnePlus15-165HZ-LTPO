# A completed Android DisplayManager dump must have exactly one unambiguous
# INTERNAL physical display record and a well-formed supportedModes vector.
# Mode IDs are arbitrary Android IDs, not OEM rateId policy numbers.
function parse_modes(s, n,i,t,r,rest,yes,ids,id,ratekey,rate,vs,syn,greater,done) {
  sub(/^.*supportedModes[ 	]*\[/,"",s)
  # Nested alternativeRefreshRates/supportedHdrTypes lists may contain
  # their own ] characters. Consume each complete mode object, then the
  # outer vector closing bracket, not the first bracket on the line.
  n=0
  while(length(s)){
    sub(/^[ 	]*/,"",s)
    if(!match(s,/^\{[^{}]*\}/))return ""
    t=substr(s,2,RLENGTH-2);s=substr(s,RLENGTH+1)
    if(!match(t,/(^|,)[ 	]*id[=:][ 	]*[0-9]+([ 	]*,|$)/))return ""
    id=substr(t,RSTART,RLENGTH);sub(/^.*id[=:][ 	]*/,"",id);sub(/[ 	,]*$/,"",id)
    if(id in ids)return "";ids[id]=1
    if(!match(t,/(^|,)[ 	]*(fps|refreshRate)[=:][ 	]*[0-9]+(\.[0-9]+)?([ 	]*,|$)/))return ""
    rate=substr(t,RSTART,RLENGTH);sub(/^.*[=:][ 	]*/,"",rate);sub(/[ 	,]*$/,"",rate)
    if(rate+0<1 || rate+0>400)return ""
    vs=rate
    if(match(t,/(^|,)[ 	]*(vsync|vsyncRate)[=:][ 	]*[0-9]+(\.[0-9]+)?([ 	]*,|$)/)){
      vs=substr(t,RSTART,RLENGTH);sub(/^.*[=:][ 	]*/,"",vs);sub(/[ 	,]*$/,"",vs)
      if(vs+0<1||vs+0>400)return ""
    }
    syn=(t~/(^|,)[ 	]*synthetic[=:][ 	]*true([ 	]*,|$)/)
    if(!syn&&rate+0>=164.5&&rate+0<=165.5&&vs+0>=164.5&&vs+0<=165.5)yes=1
    if(rate+0>165.5||vs+0>165.5)greater=1
    n++;sub(/^[ 	]*/,"",s)
    if(substr(s,1,1)=="]"){done=1;break}
    if(substr(s,1,1)!=",")return ""
    s=substr(s,2);if(!length(s))return ""
  }
  if(!done||n<1||n>128)return ""
  return yes&&!greater?"yes":"no"
}
/DisplayDeviceInfo\{/ && /(^|,)[ 	]*type INTERNAL([, }]|$)/ {
  if(++found!=1 || length($0)>65536 || $0!~/supportedModes[ 	]*\[/){bad=1;next}
  mode=parse_modes($0)
  if(mode=="")bad=1
}
/^__LTPO_COMPLETE_DISPLAY_DUMP__$/ {complete++}
END {
  if(!bad&&found==1&&complete==1&&mode!="")print mode
  else exit 1
}
