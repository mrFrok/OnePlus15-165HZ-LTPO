# Exact stock ADFR2 only; independent high-lum/experimental light-gray edits.
# Defaults preserve v1.3. T15/T1 intentionally relax dark slots ONLY on opt-in.
BEGIN {
  if (high == "") high=1
  if (dim == "") dim=0
  if (high !~ /^[01]$/ || dim !~ /^[01]$/) exit 1
  h=(high==1 ? "1" : "33")
  d=(dim==1 ? "15" : "33")
  if (trial == "") trial="off"
  if (trial != "off" && (high!=1 || (trial!="T15" && trial!="T1"))) exit 1
  dark=165
  if (trial=="T15") dark=d=15
  if (trial=="T1") dark=d=1
  out="<reserve_minfps_level1>" h " " h
  for (i=0;i<4;i++) out=out " " dark " " d
  out=out "</reserve_minfps_level1>"
}
{
 line=$0
 if (line ~ /^[ \t]*<reserve_mode>165<\/reserve_mode>$/) modes++
 if (line ~ /^[ \t]*<version>20250925<\/version>$/) versions++
 if (line ~ /^[ \t]*<sensor_enable>0<\/sensor_enable>$/) sensors++
 changed+=sub(/<reserve_minfps_level1>33 33 165 33 165 33 165 33 165 33<\/reserve_minfps_level1>/,out,line)
 print line
}
END {
 if (modes!=1 || versions!=1 || sensors!=1 || changed!=1 || NR!=167) {
   print "unexpected ADFR2 XML counts" > "/dev/stderr"
   exit 1
 }
}
