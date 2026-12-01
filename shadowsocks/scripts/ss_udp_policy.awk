# IPv4 RPDB classifier shared by setup, cleanup and the runtime probe.
# The complete selector is the plugin ownership signature, including legacy
# rules whose priority was assigned automatically by iproute2.
function number(s, n,i,c) {
    if (s !~ /^0[xX]/) return s+0
    s=tolower(substr(s,3)); n=0
    for(i=1;i<=length(s);i++) {c=index("0123456789abcdef",substr(s,i,1))-1; n=n*16+c}
    return n
}
function band(a,b, n,p) {
    n=0; p=1
    while(a>0 && b>0) {if(a%2 && b%2) n+=p; a=int(a/2); b=int(b/2); p*=2}
    return n
}
NF {
    owned=($0 ~ /^[0-9]+:[[:space:]]+from all fwmark (0x0*7|7)(\/0xffffffff)? lookup 310[[:space:]]*$/)
    if (operation=="owned") {if(owned) print; next}
    if (owned) next
    # Linux's normal local-table lookup must remain ahead of TPROXY.
    if ($0 ~ /^0:[[:space:]]+from all lookup local[[:space:]]*$/) next
    pref=$1+0; hasmark=0; markmatch=1; negated=0
    for(i=1;i<=NF;i++) {
        if($i=="not") negated=1
        if($i=="fwmark") {
            hasmark=1; count=split($(i+1),parts,"/")
            mask=(count>1 ? number(parts[2]) : 4294967295)
            markmatch=(band(7,mask)==band(number(parts[1]),mask))
        }
    }
    # A negated selector with other constraints can still match mark 7.
    if(negated) markmatch=1
    # Keep the existing table/mark ownership checks at every priority. Earlier
    # source, iif, catch-all and terminal-action rules can also divert LAN UDP.
    conflict=($0 ~ /lookup 310( |$)/ || (hasmark && markmatch) || (pref<=priority && markmatch))
    if(conflict) print
}
