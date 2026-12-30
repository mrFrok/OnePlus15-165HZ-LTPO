# ADFR2 adapter for the qualified HAL/driver/AA601 only (checked by caller).
# This parser accepts the known single-mode wire schema, independent of OTA
# version, comments, whitespace and game blacklist membership. All numeric
# controls must retain the previously audited values and order: no assumptions
# about changed thresholds, additional modes, switches or vector layouts.
# Output is staged by caller; on failure its partial contents MUST be discarded.
# Caller MUST reject NUL bytes before parsing (some AWKs treat NUL as newline).
function die(msg) {
    bad=1
    print "ADFR2 schema: " msg " (line " NR ")" > "/dev/stderr"
    exit 1
}
function trim(s) {
    sub(/^[ \t\r]+/,"",s)
    sub(/[ \t\r]+$/,"",s)
    return s
}
function require(s) { if (text != s) die("unexpected structure") }
# Normalize paired single/double quoted attributes without accepting mismatched
# quotes. The recognized attributes never contain quote characters as data.
function quotes(s, i,ch,q,out) {
    for(i=1;i<=length(s);i++) {
        ch=substr(s,i,1)
        if (ch=="'" || ch=="\"") {
            if (q=="") q=ch
            else if(q==ch) q=""
            else die("mismatched attribute quotes")
            out=out "\""
        } else out=out ch
    }
    if (q!="") die("unclosed attribute")
    return out
}

function add(k,v) { key[++total]=k; val[total]=v }
# Standalone comments only; reject malformed XML comments rather than
# ignoring apparent config fields inside arbitrary markup.
function comment(s, e,body) {
    if (!incomment && substr(s,1,4)!="<!--") return 0
    if (!incomment) s=substr(s,5)
    e=index(s,"-->")
    if (e) {
        body=substr(s,1,e-1)
        if (body ~ /--/ || body ~ /-$/ || trim(substr(s,e+3))!="")
            die("malformed comment")
        incomment=0
    } else {
        if (s ~ /--/) die("malformed multiline comment")
        incomment=1
    }
    return 1
}
function leaf(k, s,a,b) {
    a="<" k ">"; b="</" k ">"
    if (substr(text,1,length(a))!=a || length(text)<length(a)+length(b) ||
        substr(text,length(text)-length(b)+1)!=b) die("expected " k)
    s=trim(substr(text,length(a)+1,length(text)-length(a)-length(b)))
    if (s ~ /[<>]/) die("nested content")
    return s
}
BEGIN {
    if (high !~ /^[01]$/ || dim !~ /^[01]$/ ||
        (trial!="off" && (high!=1 || trial !~ /^(T15|T1)$/)))
        die("invalid floor profile")
    # Qualified wire ABI; version is XML release metadata only.
    add("enable","1")
    add("debug_enable","0")
    add("sensor_enable","0")
    add("panelnit_enable","1")
    add("gray_enable","1")
    add("tracking_switch","1")
    add("gray_cal","0")
    add("sampleInterval","0")
    add("sensor_inlux","15")
    add("sensor_outlux","40")
    add("sensor_gaptime","10")
    add("fullscreen_aod","15")
    add("reserve_mode","165")
    add("panelnit_level","50 30 20 10")
    add("Y_l_level","0 0 0 0")
    add("Y_h_level","5 5 9 12")
    add("sum_level","70 70 50 20")
    add("max_level","70 70 25 10")
    add("minfps120_level","1 1 30 1 120 1 120 10 120 10")
    add("minfps90_level","1 1 30 1 90 1 90 10 90 10")
    add("minfps60_level","1 1 30 1 60 1 60 10 60 10")
    add("aod_panelnit_level","50 30 20")
    add("aod_Y_l_level","0 0 0")
    add("aod_Y_h_level","4 4 4")
    add("aod_sum_level","70 70 70")
    add("aod_max_level","70 70 70")
    add("aod_minfps120_level","1 1 30 1 120 1 120 10")
    add("aod_minfps90_level","1 1 30 1 90 1 90 10")
    add("aod_minfps60_level","1 1 30 1 60 1 60 10")
    add("reserve_panelnit_level","50 30 20 10")
    add("reserve_Y_l_level","0 0 0 0")
    add("reserve_Y_h_level","7 11 12 12")
    add("reserve_sum_level","70 70 50 20")
    add("reserve_max_level","70 70 25 10")
    add("reserve_minfps_level1","33 33 165 33 165 33 165 33 165 33")
    add("reserve_minfps_level2","1 1 1 1 1 1 1 1 1 1")
    add("reserve_minfps_level3","1 1 1 1 1 1 1 1 1 1")
    h=(high==1 ? "1" : "33"); d=(dim==1 ? "15" : "33"); dark=165
    if (trial=="T15") dark=d=15
    if (trial=="T1") dark=d=1
    replacement=h " " h
    for(i=0;i<4;i++) replacement=replacement " " dark " " d
    state=0
}
{
    if (NR>16384 || length($0)>16384 || (bytes+=length($0)+1)>1048576)
        die("input too large")
    line=$0
    # Reject embedded control characters, except known line whitespace.
    scan=line; gsub(/[\t\r]/,"",scan)
    if (scan ~ /[[:cntrl:]]/ || line ~ /\r./) die("unexpected control byte")
    text=trim(line)
    if (comment(text) || text=="") { print line; next }
    if (state==0 && substr(text,1,5)=="<?xml") {
        # XML declaration is optional but must be first and familiar UTF-8.
        if (NR!=1) die("misplaced XML declaration")
        decl=quotes(text)
        if (decl !~ /^<\?xml[ \t]+version[ \t]*=[ \t]*"1\.0"([ \t]+encoding[ \t]*=[ \t]*"[Uu][Tt][Ff]-8")?([ \t]+standalone[ \t]*=[ \t]*"(yes|no)")?[ \t]*\?>$/)
            die("unsupported XML declaration")
        print line; next
    }
    if (state==0) { require("<root>"); state=1 }
    else if (state==1) { require("<oplsadfrCfg>"); state=2 }
    else if (state==2) {
        version=leaf("version")
        if (version !~ /^[0-9]+$/ || length(version)!=8 ||
            substr(version,1,4)+0<2000 || substr(version,5,2)+0<1 ||
            substr(version,5,2)+0>12 || substr(version,7,2)+0<1 ||
            substr(version,7,2)+0>31) die("unrecognized version")
        state=3
    }
    else if (state==3) {
        q=quotes(text)
        if (q !~ /^<mode[ \t]+name[ \t]*=[ \t]*"adfr2minfps_config"[ \t]*>$/)
            die("unexpected mode")
        state=4
    }
    else if (state==4) {
        k=key[++idx]
        s=leaf(k); gsub(/[ \t]+/," ",s)
        if (s !~ /^[0-9]+( [0-9]+)*$/ || ("!" s)!=("!" val[idx]))
            die("unexpected wire value: " k)
        if (k=="reserve_minfps_level1") {
            # No global text replacement: replace only the validated leaf data.
            a=index(line,">")+1
            b=index(line,"</reserve_minfps_level1>")
            line=substr(line,1,a-1) replacement substr(line,b)
            changed++
        }
        if (idx==total) state=5
    }
    else if (state==5) { require("</mode>"); state=6 }
    else if (state==6) { require("<app_list>"); state=7 }
    else if (state==7) {
        q=quotes(text)
        if (q !~ /^<type[ \t]+id[ \t]*=[ \t]*"1"[ \t]+name[ \t]*=[ \t]*"game"[ \t]*>$/ &&
            q !~ /^<type[ \t]+name[ \t]*=[ \t]*"game"[ \t]+id[ \t]*=[ \t]*"1"[ \t]*>$/)
            die("unexpected app-list type")
        state=8
    }
    else if (state==8) {
        if (text=="</type>") state=9
        else {
            s=leaf("app")
            if (s !~ /^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$/ || length(s)>255 ||
                (s in apps) || ++appcount>8192) die("invalid app-list entry")
            apps[s]=1
        }
    }
    else if (state==9) { require("</app_list>"); state=10 }
    else if (state==10) { require("</oplsadfrCfg>"); state=11 }
    else if (state==11) { require("</root>"); state=12 }
    else die("trailing XML content")
    print line
}
END {
    if (bad) exit 1
    if (incomment || state!=12 || idx!=total || changed!=1)
        die("incomplete schema")
}
