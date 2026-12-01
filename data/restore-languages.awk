# Restore only language/locale settings; preserve unrelated current settings.
function section(line, x) { x=line; sub(/\r$/, "", x); return x }
function langkey(line, x, at) {
 at=index(line,"="); if(!at || line ~ /^[#;]/) return ""
 x=substr(line,1,at-1);gsub(/^[ \t]+|[ \t]+$/,"",x)
 return tolower(x) ~ /(language|locale)/ ? x : ""
}
function flush(s, i,id) {
 for(i=1;i<=counts[s];i++) { id=order[s SUBSEP i];if(!emitted[id]){print saved[id];emitted[id]=1} }
}
FILENAME==ARGV[1] {
 if($0 ~ /^\[.*\]\r?$/){sec=section($0); next}
 k=langkey($0); if(k!=""){id=sec SUBSEP k;if(!(id in saved)){counts[sec]++;order[sec SUBSEP counts[sec]]=id};saved[id]=$0}
 next
}
FNR==1 {sec=""; visited[sec]=1}
/^\[.*\]\r?$/ {flush(sec);sec=section($0);visited[sec]=1;print;next}
{
 k=langkey($0)
 if(k==""){print;next}
 id=sec SUBSEP k
 if(id in saved && !emitted[id]){print saved[id];emitted[id]=1}
}
END {
 flush(sec)
 for(s in counts)if(!visited[s]){if(s!="")print s;flush(s)}
}
