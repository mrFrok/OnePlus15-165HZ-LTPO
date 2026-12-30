# Independent verifier: zip generated XML lines against a SHA-pinned static
# template; normalize only the allowlisted attributes of a selected item.
function die(){failed=1;exit 1}
function attr(s,k,t){if(!match(s," " k "=\"[^\"]*\""))return "";t=substr(s,RSTART,RLENGTH);sub(/^[^=]+="/,"",t);sub(/"$/,"",t);return t}
function normalize(s, isout, iscall, a,b,v) {
 if(isout && (attr(s,"enableWinOverride")!="false" || attr(s,"disableViewOverride")!="true"))die()
 a=gsub(/ enableWinOverride="(true|false)"/,"",s);b=gsub(/ disableViewOverride="(true|false)"/,"",s)
 if(a>1||b>1||(isout&&(a!=1||b!=1)))die()
 v=attr(s,"rateId");if(v!~/^[0-9]-[0-9]-[0-9]-[0-9]$/ || (isout&&substr(v,7)!="7"))die()
 sub(/ rateId="[0-9]-[0-9]-[0-9]-[0-9]"/," rateId=\"" substr(v,1,6) "X\"",s)
 if(attr(s,"appreqfirst")!=""){
    if(isout && attr(s,"appreqfirst")!="false")die()
    if(sub(/ appreqfirst="(true|false)"/," appreqfirst=\"X\"",s)!=1)die()
 }
 if(iscall){
   if(isout){if(attr(s,"lowRateWinType")!=""||attr(s,"applowRefreshRate")!="")die()}
   else if(sub(/ applowRefreshRate="30"/,"",s)!=1 ||sub(/ lowRateWinType="1"/,"",s)!=1)die()
 }
 sub(/[ \t]+\/>/," />",s);return s
}
BEGIN{
 while((z=getline cn<cams)>0){allowed[cn]=1};close(cams);if(z<0)die();while((s=getline p<apps)>0){if(schema=="1"&&p=="com.antutu.benchmark.full")continue;if(p in target||++n>4096)die();target[p]=1};close(apps);if(s<0||(!n&&schema!="1"))die()}
{
 if(finished){if(schema!="1" || (getline orig<base)!=1 || orig!=$0)die();next}
 if(!inserts){if((getline orig<base)!=1)die();if(orig~/^[ \t]*<\/refresh_rate_config>/)inserts=1}
 curr=$0
 if(inserts){
   if(curr==orig){finished=1;next}
   p=attr(curr,"package");if(!(p in target))die()
   eol=(schema=="1"&&orig!~/\r$/?"":"\r")
   if(curr=="  <item package=\"" p "\" rateId=\"1-1-2-7\" enableWinOverride=\"false\" disableViewOverride=\"true\" />" eol){
     if(p in item)die();item[p]=1
   }else if(camera=="1" && p in allowed && curr=="  <cameraOverride package=\"" p "\" />" eol){
     if(p in cam)die();cam[p]=1
   }else die()
   next
 }
 if(orig~/^[ \t]*<config / && camera=="1" && (schema!="1" || index(orig,"<cameraOverride package=\"com.oplus.camera\" />")>0)){
   item["com.oplus.camera"]=cam["com.oplus.camera"]=1
   if("com.oplus.camera" in target){
    if(sub(/ enableWinOverride="false" disableViewOverride="true" \/>/," enableWinOverride=\"false\" />",curr)!=1)die()
   }
 }
 if(orig~/^[ \t]*<cameraOverride /)cam[attr(orig,"package")]=1
 if(orig~/^[ \t]*<item /){
   p=attr(orig,"package");act=attr(orig,"activity");if(!length(act))item[p]=1
   if(p in target){
     call=(camera=="1"&&p in allowed&&p=="com.tencent.mm"&&act=="com.tencent.mm.plugin.voip.ui.VideoActivity" && (schema!="1" || (attr(orig,"applowRefreshRate")=="30" && attr(orig,"lowRateWinType")=="1")))
     if(normalize(orig,0,call)!=normalize(curr,1,call))die()
     next
   }
 }
 if(orig!=curr)die()
}
END{
 if(failed||!finished||(getline extra<base)!=0)exit 1
 for(p in target)if(!(p in item)||(camera=="1"&&p in allowed&&!(p in cam)))exit 1
}
