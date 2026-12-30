# Input = already verified, immutable rc1 XML. Selected normal app IDs only.
# Both window/view controls occur together in the factory's own 165 Hz entries.
# Keep all other preferences, including lower user-selectable slots, intact.
function die(){bad=1; exit 1}
function valid(p){return length(p)<=255 && p ~ /^[A-Za-z][A-Za-z0-9_]*([.][A-Za-z][A-Za-z0-9_]*)+$/}
function field(s,key, z,i){i=index(s," " key "=\"");if(!i)return "";z=substr(s,i+length(key)+3);return substr(z,1,index(z,"\"")-1)}
function flag(s,name,val, i,k,endp){k=" " name "=\"";i=index(s,k);if(i){endp=index(substr(s,i+length(k)),"\"");if(!endp)die();return substr(s,1,i-1) k val "\"" substr(s,i+length(k)+endp)}i=index(s,"/>");if(!i)die();return substr(s,1,i-1) " " name "=\"" val "\" " substr(s,i)}
# Put a newline before all except the first record, just like original AWK.
function emit(x){if(emitted++)printf "\n";printf "%s",x}
BEGIN{
 while((z=getline cn<cams)>0){allowed[cn]=1};close(cams);if(z<0)die()
 if(camera!="0" && camera!="1")die()
 while((s=getline p < apps)>0){if(!valid(p)||p in selected)die();if(schema=="1"&&p=="com.antutu.benchmark.full")continue;if(++num>4096)die();selected[p]=1;order[num]=p}
 close(apps);if(s<0||(!num&&schema!="1"))die()
}
{
 line=$0
 # rc1's injected single OEM-camera item sits after <config/> on the same line.
 if(line~/^[ \t]*<config / && camera=="1"){
   if(index(line,"<cameraOverride package=\"com.oplus.camera\" />")<1){if(schema!="1")die()}else{
   cs["com.oplus.camera"]=1; ps["com.oplus.camera"]=1
   # Only this known camera tag/entry is inline in the exact template.
   if("com.oplus.camera" in selected)sub(/rateId="1-1-2-7" enableWinOverride="false" \/>/,"rateId=\"1-1-2-7\" enableWinOverride=\"false\" disableViewOverride=\"true\" />",line)
   }
 }
 if(line~/^[ \t]*<cameraOverride /)cs[field(line,"package")]=1
 if(line~/^[ \t]*<item /){
   p=field(line,"package"); r=field(line,"rateId"); act=field(line,"activity")
   if(act=="")ps[p]=1
   if(p in selected){
    if(r!~/^[0-9]-[0-9]-[0-9]-[0-9]$/)die()
    i=index(line," rateId=\"" r "\"")+length(" rateId=\"")+6
    line=substr(line,1,i-1) "7" substr(line,i+1)
    line=flag(line,"enableWinOverride","false");line=flag(line,"disableViewOverride","true")
    if(field(line,"appreqfirst")=="true")line=flag(line,"appreqfirst","false")
    if(camera=="1" && p in allowed && p=="com.tencent.mm" && act=="com.tencent.mm.plugin.voip.ui.VideoActivity" && (schema!="1" || (field(line,"applowRefreshRate")=="30" && field(line,"lowRateWinType")=="1"))){
      r1=sub(/ applowRefreshRate="30"/,"",line);r2=sub(/ lowRateWinType="1"/,"",line);if(r1!=1||r2!=1)die()
    }
   }
 }
 if(line~/^[ \t]*<\/refresh_rate_config>[\r]?$/ || (schema=="1" && line~/^[ \t]*<\/refresh_rate_config>[ \t\r]*$/)){
  if(++rootend!=1)die()
  eol=(schema=="1"&&line!~/\r$/?"":"\r")
  for(i=1;i<=num;i++){
   p=order[i]
   if(!(p in ps))emit("  <item package=\"" p "\" rateId=\"1-1-2-7\" enableWinOverride=\"false\" disableViewOverride=\"true\" />" eol)
   if(camera=="1" && p in allowed && !(p in cs))emit("  <cameraOverride package=\"" p "\" />" eol)
  }
 }
 emit(line)
}
END{if(bad || rootend!=1)exit 1}
